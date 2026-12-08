import 'dart:convert';
import 'dart:io';

import 'package:file_sync_pro/features/sync/application/sync_backup.dart';
import 'package:file_sync_pro/features/sync/application/sync_engine.dart';
import 'package:file_sync_pro/features/sync/data/snapshot_manager.dart';
import 'package:file_sync_pro/features/sync/domain/sync_cancel.dart';
import 'package:file_sync_pro/features/sync/domain/sync_plan.dart';
import 'package:file_sync_pro/features/sync/domain/sync_snapshot.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory temp;
  late Directory alice;
  late Directory bob;
  late String snapshotBackupDir;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('filesync-local-');
    alice = Directory(p.join(temp.path, 'alice'));
    bob = Directory(p.join(temp.path, 'bob'));
    await alice.create();
    await bob.create();
    snapshotBackupDir = p.join(temp.path, 'chore');
  });

  tearDown(() async {
    await temp.delete(recursive: true);
  });

  Future<T> withEngine<T>(Future<T> Function(SyncEngine engine) run) async {
    final engine = SyncEngine.local(
      rootA: alice.path,
      rootB: bob.path,
      conflictRoot: p.join(temp.path, 'conflicts'),
      snapshotBackupDir: snapshotBackupDir,
      labelA: 'alice',
      labelB: 'bob',
    );
    try {
      return await run(engine);
    } finally {
      await engine.dispose();
    }
  }

  Future<({SideSnapshot a, SideSnapshot b})> scanBoth(SyncEngine engine) {
    return engine.scanBoth(createIfMissing: true);
  }

  Future<SyncPreview> planNow(SyncEngine engine, {String? subPath}) async {
    final loaded = await engine.loadSnapshots();
    return engine.planFromSnapshots(
      loaded.a.snapshot!,
      loaded.b.snapshot!,
      subPath: subPath,
    );
  }

  Future<SyncReport> syncNow(
    SyncEngine engine, {
    SyncDirection direction = SyncDirection.both,
    String? subPath,
  }) async {
    final loaded = await engine.loadSnapshots();
    return engine.execute(
      engine.planFromSnapshots(
        loaded.a.snapshot!,
        loaded.b.snapshot!,
        subPath: subPath,
      ),
      aSnapshot: loaded.a.snapshot!,
      bSnapshot: loaded.b.snapshot!,
      direction: direction,
      subPath: subPath,
    );
  }

  /// Scans and syncs two arbitrary roots, used to stage a third device.
  Future<void> syncRoots(Directory left, Directory right) async {
    final engine = SyncEngine.local(
      rootA: left.path,
      rootB: right.path,
      conflictRoot: p.join(temp.path, 'conflicts'),
      snapshotBackupDir: snapshotBackupDir,
      labelA: p.basename(left.path),
      labelB: p.basename(right.path),
    );
    try {
      await engine.scanBoth(createIfMissing: true);
      final loaded = await engine.loadSnapshots();
      await engine.execute(
        engine.planFromSnapshots(loaded.a.snapshot!, loaded.b.snapshot!),
        aSnapshot: loaded.a.snapshot!,
        bSnapshot: loaded.b.snapshot!,
      );
    } finally {
      await engine.dispose();
    }
  }

  test('initial scan writes current with an empty base', () async {
    await _file(alice, 'docs/readme.md').writeAsString('hello\n');
    await _file(bob, 'notes.txt').writeAsString('bob\n');

    await withEngine((engine) async {
      final snapshots = await scanBoth(engine);
      expect(snapshots.a.base.isEmpty, isTrue);
      expect(snapshots.b.base.isEmpty, isTrue);
      expect(
        snapshots.a.current.entries['.']!.files.containsKey('readme.md'),
        isFalse,
      );
      expect(
        snapshots.a.current.entries['docs']!.files.keys,
        contains('readme.md'),
      );
      expect(snapshots.a.current.key, isNotEmpty);
      expect(snapshots.b.current.key, isNotEmpty);
    });

    final json = jsonDecode(
      await _file(alice, '.file_sync_shot.json').readAsString(),
    ) as Map<String, Object?>;
    expect(json.keys, containsAll(['base', 'current']));
    final base = json['base']! as Map<String, Object?>;
    expect((base['entries']! as Map), isEmpty);
    final current = json['current']! as Map<String, Object?>;
    expect(current['key'], isA<String>());
    expect(current['updated_at'], isA<int>());
    final entries = current['entries']! as Map<String, Object?>;
    expect(entries.keys, containsAll(['.', 'docs']));
    expect(
      ((entries['docs']! as Map)['files']! as Map).keys,
      contains('readme.md'),
    );
    expect(entries.containsKey('.file_sync_shot.json'), isFalse);
  });

  test('first sync merges both sides and settles the snapshots', () async {
    await _file(alice, 'alice-only.txt').writeAsString('a\n');
    await _file(bob, 'bob-only.txt').writeAsString('b\n');
    await _file(alice, 'shared.txt').writeAsString('same\n');
    await _file(bob, 'shared.txt').writeAsString('same\n');

    final report = await withEngine((engine) async {
      await scanBoth(engine);
      return syncNow(engine);
    });

    expect(report.hasConflicts, isFalse);
    expect(await _exists(bob, 'alice-only.txt'), isTrue);
    expect(await _exists(alice, 'bob-only.txt'), isTrue);
    expect(await _read(bob, 'shared.txt'), 'same\n');

    final next = await withEngine(planNow);
    expect(next.plan.isEmpty, isTrue);
  });

  test('downloads files a peer created while syncing with a third one', () async {
    final carol = Directory(p.join(temp.path, 'carol'));
    await carol.create();

    await _file(alice, 'old.txt').writeAsString('old\n');
    await withEngine((engine) async {
      await scanBoth(engine);
      await syncNow(engine);
    });

    // B gains a file, then syncs with C. B's base now knows the new file while
    // A's base does not, so the two bases disagree.
    await _file(bob, 'new.txt').writeAsString('new\n');
    await syncRoots(bob, carol);

    final preview = await withEngine((engine) async {
      await engine.scanSide(left: false);
      return planNow(engine);
    });

    final action = preview.plan.actions.singleWhere(
      (action) => action.path == 'new.txt',
    );
    expect(action.kind, SyncActionKind.createLeft);
    expect(preview.plan.actions.any((action) => action.isDelete), isFalse);
  });

  test('propagates a deletion made before a sync with a third one', () async {
    final carol = Directory(p.join(temp.path, 'carol'));
    await carol.create();

    await _file(alice, 'doomed.txt').writeAsString('bye\n');
    await withEngine((engine) async {
      await scanBoth(engine);
      await syncNow(engine);
    });

    // B deletes the file, then syncs with C, which records a new base for B.
    await _file(bob, 'doomed.txt').delete();
    await syncRoots(bob, carol);

    final preview = await withEngine((engine) async {
      await engine.scanSide(left: false);
      return planNow(engine);
    });

    final action = preview.plan.actions.singleWhere(
      (action) => action.path == 'doomed.txt',
    );
    expect(action.kind, SyncActionKind.deleteLeft);
  });

  test('never deletes when neither base was recorded with the peer', () async {
    final carol = Directory(p.join(temp.path, 'carol'));
    await carol.create();

    await _file(alice, 'keep.txt').writeAsString('keep\n');
    await _file(bob, 'keep.txt').writeAsString('keep\n');
    await syncRoots(alice, carol);
    await syncRoots(bob, carol);

    // B deletes it locally, but neither snapshot remembers a shared base with
    // A, so the difference must not be read as a deletion on A.
    await _file(bob, 'keep.txt').delete();

    final preview = await withEngine((engine) async {
      await engine.scanSide(left: false);
      return planNow(engine);
    });

    final action = preview.plan.actions.singleWhere(
      (action) => action.path == 'keep.txt',
    );
    expect(action.kind, SyncActionKind.createRight);
    expect(preview.plan.actions.any((action) => action.isDelete), isFalse);
  });

  test('sync never scans: edits stay invisible until refreshed', () async {
    await _file(alice, 'doc.txt').writeAsString('v1\n');
    await withEngine((engine) async {
      await scanBoth(engine);
      await syncNow(engine);
    });

    await _file(alice, 'doc.txt').writeAsString('v2\n');

    final stale = await withEngine(planNow);
    expect(stale.plan.isEmpty, isTrue, reason: 'current is still v1');

    await withEngine((engine) => engine.scanSide(left: true));
    final refreshed = await withEngine(planNow);
    expect(
      refreshed.plan.actions.map((action) => action.path),
      contains('doc.txt'),
    );

    await withEngine(syncNow);
    expect(await _read(bob, 'doc.txt'), 'v2\n');
  });

  test('refreshes only the selected folder', () async {
    await _file(alice, 'docs/readme.md').writeAsString('docs v1\n');
    await _file(alice, 'media/photo.txt').writeAsString('media v1\n');
    await withEngine((engine) async {
      await scanBoth(engine);
      await syncNow(engine);
    });

    await _file(alice, 'docs/readme.md').writeAsString('docs v2\n');
    await _file(alice, 'media/photo.txt').writeAsString('media v2\n');

    await withEngine((engine) => engine.scanSide(left: true, subPath: 'docs'));

    final preview = await withEngine(planNow);
    expect(preview.plan.actions.map((action) => action.path), [
      'docs/readme.md',
    ]);

    await withEngine((engine) => syncNow(engine, subPath: 'docs'));
    expect(await _read(bob, 'docs/readme.md'), 'docs v2\n');
    expect(await _read(bob, 'media/photo.txt'), 'media v1\n');
  });

  test('propagates deletions after the side is refreshed', () async {
    await _file(alice, 'keep.txt').writeAsString('keep\n');
    await _file(bob, 'remove.txt').writeAsString('bye\n');
    await withEngine((engine) async {
      await scanBoth(engine);
      await syncNow(engine);
    });

    await _file(bob, 'remove.txt').delete();
    await withEngine((engine) => engine.scanSide(left: false));
    await withEngine(syncNow);

    expect(await _exists(alice, 'remove.txt'), isFalse);
    expect(await _exists(alice, 'keep.txt'), isTrue);
  });

  test('resolves conflicts locally and archives the remote copy', () async {
    await _file(alice, 'doc.txt').writeAsString('base\n');
    await withEngine((engine) async {
      await scanBoth(engine);
      await syncNow(engine);
    });

    await _file(alice, 'doc.txt').writeAsString('alice\n');
    await _file(bob, 'doc.txt').writeAsString('bob\n');
    final report = await withEngine((engine) async {
      await engine.scanSide(left: true);
      await engine.scanSide(left: false);
      return syncNow(engine);
    });

    expect(report.conflictCount, 1);
    expect(await _read(alice, 'doc.txt'), 'alice\n');
    expect(await _read(bob, 'doc.txt'), 'alice\n');
    expect(report.conflictArchiveRoot, isNotNull);
    expect(report.conflictArchives, hasLength(1));
    final archive = report.conflictArchives.single;
    expect(archive.path, 'doc.txt');
    expect(archive.localExisted, isTrue);
    expect(archive.remoteExisted, isTrue);
    expect(archive.archivedRemotePath, isNotNull);
    expect(File(archive.archivedRemotePath!).readAsStringSync(), 'bob\n');

    final next = await withEngine(planNow);
    expect(next.plan.conflicts, isEmpty);
  });

  test('local deletion wins over a remote modification', () async {
    await _file(alice, 'doc.txt').writeAsString('base\n');
    await withEngine((engine) async {
      await scanBoth(engine);
      await syncNow(engine);
    });

    await _file(alice, 'doc.txt').delete();
    await _file(bob, 'doc.txt').writeAsString('bob edit\n');
    final report = await withEngine((engine) async {
      await engine.scanSide(left: true);
      await engine.scanSide(left: false);
      return syncNow(engine);
    });

    expect(report.conflictCount, 1);
    expect(
      report.plan.conflicts.single.reason,
      ConflictReason.modifiedVsDeleted,
    );
    expect(await _exists(alice, 'doc.txt'), isFalse);
    expect(await _exists(bob, 'doc.txt'), isFalse);
    final archive = report.conflictArchives.single;
    expect(archive.localExisted, isFalse);
    expect(archive.remoteExisted, isTrue);
    expect(File(archive.archivedRemotePath!).readAsStringSync(), 'bob edit\n');
  });

  test('local modification wins over a remote deletion', () async {
    await _file(alice, 'doc.txt').writeAsString('base\n');
    await withEngine((engine) async {
      await scanBoth(engine);
      await syncNow(engine);
    });

    await _file(alice, 'doc.txt').writeAsString('alice edit\n');
    await _file(bob, 'doc.txt').delete();
    final report = await withEngine((engine) async {
      await engine.scanSide(left: true);
      await engine.scanSide(left: false);
      return syncNow(engine);
    });

    expect(report.conflictCount, 1);
    expect(await _read(alice, 'doc.txt'), 'alice edit\n');
    expect(await _read(bob, 'doc.txt'), 'alice edit\n');
    final archive = report.conflictArchives.single;
    expect(archive.remoteExisted, isFalse);
    expect(archive.archivedRemotePath, isNull);
  });

  test('resolves a conflict from the selected side', () async {
    await _file(alice, 'doc.txt').writeAsString('base\n');
    await withEngine((engine) async {
      await scanBoth(engine);
      await syncNow(engine);
    });

    await _file(alice, 'doc.txt').writeAsString('alice\n');
    await _file(bob, 'doc.txt').writeAsString('bob\n');
    final result = await withEngine((engine) async {
      await engine.scanSide(left: true);
      await engine.scanSide(left: false);
      final loaded = await engine.loadSnapshots();
      final preview = engine.planFromSnapshots(
        loaded.a.snapshot!,
        loaded.b.snapshot!,
      );
      return engine.resolveConflicts(
        preview,
        aSnapshot: loaded.a.snapshot!,
        bSnapshot: loaded.b.snapshot!,
        choices: {'doc.txt': ConflictSide.left},
      );
    });

    expect(result.resolved, 1);
    expect(result.remaining, 0);
    expect(await _read(bob, 'doc.txt'), 'alice\n');

    final next = await withEngine(planNow);
    expect(next.plan.conflicts, isEmpty);
    expect(next.plan.actions, isEmpty);
  });

  test('one-way push and pull copy only the selected subtree', () async {
    await _file(alice, 'docs/readme.md').writeAsString('alice docs\n');
    await _file(bob, 'shared/common.txt').writeAsString('bob shared\n');
    await withEngine((engine) async {
      await scanBoth(engine);
      await syncNow(engine);
    });

    await _file(alice, 'docs/readme.md').writeAsString('alice docs v2\n');
    await _file(bob, 'shared/common.txt').writeAsString('bob shared v2\n');

    await withEngine((engine) async {
      await engine.scanSide(left: true, subPath: 'docs');
      await syncNow(engine, direction: SyncDirection.push, subPath: 'docs');
    });
    expect(await _read(bob, 'docs/readme.md'), 'alice docs v2\n');
    expect(await _read(bob, 'shared/common.txt'), 'bob shared v2\n');

    await withEngine((engine) async {
      await engine.scanSide(left: false, subPath: 'docs');
      await syncNow(engine, direction: SyncDirection.pull, subPath: 'docs');
    });
    expect(await _read(alice, 'docs/readme.md'), 'alice docs v2\n');
  });

  test('push keeps files that only the remote side has', () async {
    await _file(alice, 'docs/readme.md').writeAsString('alice\n');
    await withEngine((engine) async {
      await scanBoth(engine);
      await syncNow(engine);
    });

    // The peer gained files while syncing with a third device, like the phone
    // receiving photos from a Windows PC.
    await _file(bob, 'docs/photo.png').writeAsString('png\n');
    await withEngine((engine) async {
      await engine.scanSide(left: false);
      await syncNow(engine, direction: SyncDirection.push);
    });

    expect(await _read(bob, 'docs/photo.png'), 'png\n');
    expect(File(p.join(alice.path, 'docs', 'photo.png')).existsSync(), isFalse);
  });

  test('push propagates a local deletion', () async {
    await _file(alice, 'docs/old.txt').writeAsString('old\n');
    await withEngine((engine) async {
      await scanBoth(engine);
      await syncNow(engine);
    });

    await File(p.join(alice.path, 'docs', 'old.txt')).delete();
    await withEngine((engine) async {
      await engine.scanSide(left: true);
      await syncNow(engine, direction: SyncDirection.push);
    });

    expect(File(p.join(bob.path, 'docs', 'old.txt')).existsSync(), isFalse);
  });

  test('pull copies remote changes and keeps local-only files', () async {
    await _file(alice, 'docs/readme.md').writeAsString('v1\n');
    await withEngine((engine) async {
      await scanBoth(engine);
      await syncNow(engine);
    });

    await _file(alice, 'docs/draft.md').writeAsString('local only\n');
    await _file(bob, 'docs/readme.md').writeAsString('v2\n');
    await withEngine((engine) async {
      await engine.scanSide(left: true);
      await engine.scanSide(left: false);
      await syncNow(engine, direction: SyncDirection.pull);
    });

    expect(await _read(alice, 'docs/readme.md'), 'v2\n');
    expect(await _read(alice, 'docs/draft.md'), 'local only\n');
    expect(File(p.join(bob.path, 'docs', 'draft.md')).existsSync(), isFalse);
  });

  test('refreshes and syncs empty directories', () async {
    await withEngine((engine) async {
      await scanBoth(engine);
      await syncNow(engine);
    });

    await Directory(p.join(alice.path, 'empty', 'nested'))
        .create(recursive: true);
    await withEngine((engine) => engine.scanSide(left: true));
    await withEngine(syncNow);
    expect(Directory(p.join(bob.path, 'empty', 'nested')).existsSync(), isTrue);

    await Directory(p.join(alice.path, 'empty')).delete(recursive: true);
    await withEngine((engine) => engine.scanSide(left: true));
    await withEngine(syncNow);
    expect(Directory(p.join(bob.path, 'empty')).existsSync(), isFalse);
  });

  test(
    'folder refresh fails without touching the snapshot when it is gone',
    () async {
      await _file(alice, 'docs/readme.md').writeAsString('v1\n');
      final before = await withEngine((engine) async {
        await scanBoth(engine);
        final loaded = await engine.loadSnapshots();
        return loaded.a.snapshot!.current.key;
      });

      await Directory(p.join(alice.path, 'docs')).delete(recursive: true);

      await withEngine((engine) async {
        await expectLater(
          engine.scanSide(left: true, subPath: 'docs'),
          throwsA(isA<SnapshotPathException>()),
        );
        final loaded = await engine.loadSnapshots();
        expect(loaded.a.snapshot!.current.key, before);
      });
    },
  );

  test('rejects refresh before an initial scan', () async {
    await withEngine((engine) async {
      await expectLater(
        engine.scanSide(left: true),
        throwsA(isA<SnapshotMissingException>()),
      );
    });
  });

  test('a no-op sync still advances base to current', () async {
    await _file(alice, 'doc.txt').writeAsString('v1\n');
    await withEngine((engine) async {
      await scanBoth(engine);
      await syncNow(engine);
    });

    final report = await withEngine(syncNow);
    expect(report.plan.isEmpty, isTrue);
    expect(report.aSnapshot!.base.key, report.aSnapshot!.current.key);
    expect(report.bSnapshot!.base.key, report.bSnapshot!.current.key);
  });

  test('scoped sync adds a new folder to both bases', () async {
    await withEngine((engine) async {
      await scanBoth(engine);
      await syncNow(engine);
    });

    await _file(alice, 'newdir/a.txt').writeAsString('a\n');
    final report = await withEngine((engine) async {
      await engine.scanSide(left: true, subPath: 'newdir');
      final loaded = await engine.loadSnapshots();
      final preview = engine.planFromSnapshots(
        loaded.a.snapshot!,
        loaded.b.snapshot!,
        subPath: 'newdir',
      );
      return engine.execute(
        preview,
        aSnapshot: loaded.a.snapshot!,
        bSnapshot: loaded.b.snapshot!,
        subPath: 'newdir',
      );
    });

    expect(report.aSnapshot!.base.entries['.']!.dirs, contains('newdir'));
    expect(report.bSnapshot!.base.entries['.']!.dirs, contains('newdir'));
    expect(
      report.aSnapshot!.base.entries['newdir']!.files.keys,
      contains('a.txt'),
    );
    expect(await _read(bob, 'newdir/a.txt'), 'a\n');
  });

  test('scoped sync of a single file updates both bases', () async {
    await _file(alice, 'doc.txt').writeAsString('v1\n');
    await withEngine((engine) async {
      await scanBoth(engine);
      await syncNow(engine);
    });

    await _file(alice, 'doc.txt').writeAsString('v2\n');
    final report = await withEngine((engine) async {
      await engine.scanSide(left: true);
      final loaded = await engine.loadSnapshots();
      final preview = engine.planFromSnapshots(
        loaded.a.snapshot!,
        loaded.b.snapshot!,
        subPath: 'doc.txt',
      );
      return engine.execute(
        preview,
        aSnapshot: loaded.a.snapshot!,
        bSnapshot: loaded.b.snapshot!,
        subPath: 'doc.txt',
      );
    });

    expect(
      report.aSnapshot!.base.entries['.']!.files['doc.txt']!.hash,
      report.aSnapshot!.current.entries['.']!.files['doc.txt']!.hash,
    );
    expect(
      report.bSnapshot!.base.entries['.']!.files['doc.txt']!.hash,
      report.bSnapshot!.current.entries['.']!.files['doc.txt']!.hash,
    );
    expect(await _read(bob, 'doc.txt'), 'v2\n');
  });

  test('aligning to one side mirrors it onto the other', () async {
    await _file(alice, 'left-only.txt').writeAsString('left\n');
    await _file(alice, 'shared.txt').writeAsString('local\n');
    await _file(bob, 'right-only.txt').writeAsString('right\n');
    await _file(bob, 'shared.txt').writeAsString('remote\n');
    await _file(bob, 'right-dir/keep.txt').writeAsString('x\n');

    await withEngine((engine) async {
      final scanned = await engine.scanBoth(createIfMissing: true);
      final preview = engine.planFromSnapshots(
        scanned.a,
        scanned.b,
        alignment: SyncAlignment.right,
      );

      final kinds = {
        for (final action in preview.plan.actions) action.path: action.kind,
      };
      expect(kinds['left-only.txt'], SyncActionKind.deleteLeft);
      expect(kinds['right-only.txt'], SyncActionKind.createLeft);
      expect(kinds['shared.txt'], SyncActionKind.updateLeft);
      expect(kinds['right-dir'], SyncActionKind.createLeft);
      expect(preview.plan.conflicts, isEmpty);

      await engine.execute(preview, aSnapshot: scanned.a, bSnapshot: scanned.b);
    });

    expect(await _exists(alice, 'left-only.txt'), isFalse);
    expect(await _read(alice, 'right-only.txt'), 'right\n');
    expect(await _read(alice, 'shared.txt'), 'remote\n');
    expect(await _read(alice, 'right-dir/keep.txt'), 'x\n');
  });

  test('backup archives the side an alignment will change', () async {
    final deleteMe = _file(alice, 'delete-me.txt')..writeAsStringSync('bye\n');
    final nested = _file(alice, 'nested/gone.txt')..writeAsStringSync('gone\n');
    final overwrite = _file(alice, 'overwrite.txt')
      ..writeAsStringSync('local\n');
    await deleteMe.setLastModified(DateTime(2020, 1, 2, 3, 4, 5));
    await nested.setLastModified(DateTime(2020, 1, 2, 3, 4, 6));
    await overwrite.setLastModified(DateTime(2020, 1, 2, 3, 4, 7));

    await _file(alice, 'keep.txt').writeAsString('same\n');
    await _file(bob, 'keep.txt').writeAsString('same\n');
    await _file(bob, 'overwrite.txt').writeAsString('remote\n');
    await _file(bob, 'new.txt').writeAsString('new\n');

    final backupRoot = p.join(temp.path, 'data', 'conflicts', 'backup-test');

    final report = await withEngine((engine) async {
      final scanned = await engine.scanBoth(createIfMissing: true);
      final preview = engine.planFromSnapshots(
        scanned.a,
        scanned.b,
        alignment: SyncAlignment.right,
      );
      return SyncBackup.run(
        preview: preview,
        store: engine.a.store,
        alignment: SyncAlignment.right,
        root: backupRoot,
        pairName: 'test',
      );
    });

    // Two files and the now-empty `nested` directory.
    expect(report.deleted, 3);
    expect(report.overwritten, 1);
    expect(report.missing, 0);

    // Deleted files are gone from the root, overwritten ones stay for now.
    expect(await _exists(alice, 'delete-me.txt'), isFalse);
    expect(await _exists(alice, 'nested/gone.txt'), isFalse);
    expect(await _exists(alice, 'overwrite.txt'), isTrue);
    expect(await _read(alice, 'keep.txt'), 'same\n');

    expect(
      await File(p.join(backupRoot, 'tobe_deleted', 'delete-me.txt'))
          .readAsString(),
      'bye\n',
    );
    expect(
      await File(p.join(backupRoot, 'tobe_deleted', 'nested', 'gone.txt'))
          .readAsString(),
      'gone\n',
    );
    expect(
      await File(p.join(backupRoot, 'tobe_overwritten', 'overwrite.txt'))
          .readAsString(),
      'local\n',
    );

    final deletedMtime = (await File(
      p.join(backupRoot, 'tobe_deleted', 'delete-me.txt'),
    ).stat()).modified;
    expect(
      deletedMtime.difference(DateTime(2020, 1, 2, 3, 4, 5)).inSeconds.abs(),
      lessThanOrEqualTo(1),
    );
    final overwrittenMtime = (await File(
      p.join(backupRoot, 'tobe_overwritten', 'overwrite.txt'),
    ).stat()).modified;
    expect(
      overwrittenMtime
          .difference(DateTime(2020, 1, 2, 3, 4, 7))
          .inSeconds
          .abs(),
      lessThanOrEqualTo(1),
    );

    final details = jsonDecode(
      await File(p.join(backupRoot, 'details.json')).readAsString(),
    ) as Map<String, dynamic>;
    expect(details['alignment'], 'right');
    expect(details['summary']['deleteLeft'], 3);
    expect(details['summary']['updateLeft'], 1);
    expect(details['summary']['createLeft'], 1);
    expect(details['symbols']['<-'], 3);
    expect((details['actions'] as List), hasLength(5));

    // The old snapshot still lists the moved files, so applying the plan
    // afterwards treats their deletion as a no-op.
    await withEngine((engine) async {
      final loaded = await engine.loadSnapshots();
      final preview = engine.planFromSnapshots(
        loaded.a.snapshot!,
        loaded.b.snapshot!,
        alignment: SyncAlignment.right,
      );
      await engine.execute(
        preview,
        aSnapshot: loaded.a.snapshot!,
        bSnapshot: loaded.b.snapshot!,
      );
    });
    expect(await _read(alice, 'new.txt'), 'new\n');
    expect(await _read(alice, 'overwrite.txt'), 'remote\n');
  });

  test('uses the ignores stored in the snapshot', () async {
    await _file(alice, '.file_sync_shot.json').writeAsString(
      jsonEncode({
        'ignores': {
          'id': 'test',
          'time': 1,
          'list': ['/skip/'],
        },
        'base': {'key': '', 'updated_at': 0, 'entries': {}},
        'current': {'key': '', 'updated_at': 0, 'entries': {}},
      }),
    );
    await _file(alice, 'skip/hidden.txt').writeAsString('hidden\n');
    await _file(alice, 'keep.txt').writeAsString('keep\n');

    final snapshot = await withEngine((engine) => engine.scanSide(left: true));

    expect(snapshot.current.entries.containsKey('skip'), isFalse);
    expect(snapshot.current.entries['.']!.files.keys, contains('keep.txt'));
    expect(snapshot.ignores!.lines, ['/skip/']);
  });

  test('keeps comments and blank lines in the ignores list', () async {
    await _file(alice, '.file_sync_shot.json').writeAsString(
      jsonEncode({
        'ignores': {
          'id': 'test',
          'time': 1,
          'list': ['# note', '', '/skip/'],
        },
        'base': {'key': '', 'updated_at': 0, 'entries': {}},
        'current': {'key': '', 'updated_at': 0, 'entries': {}},
      }),
    );
    await _file(alice, 'skip/hidden.txt').writeAsString('hidden\n');
    await _file(alice, 'keep.txt').writeAsString('keep\n');

    final snapshot = await withEngine((engine) => engine.scanSide(left: true));

    expect(snapshot.current.entries.containsKey('skip'), isFalse);
    expect(snapshot.ignores!.lines, ['# note', '', '/skip/']);
  });

  test('the retired \$gitignore marker means no ignores', () async {
    await _file(alice, '.gitignore').writeAsString('/skip/\n');
    await _file(alice, '.file_sync_shot.json').writeAsString(
      jsonEncode({
        'ignores': r'$gitignore',
        'base': {'key': '', 'updated_at': 0, 'entries': {}},
        'current': {'key': '', 'updated_at': 0, 'entries': {}},
      }),
    );
    await _file(alice, 'skip/hidden.txt').writeAsString('hidden\n');
    await _file(alice, 'keep.txt').writeAsString('keep\n');

    final snapshot = await withEngine((engine) => engine.scanSide(left: true));

    expect(snapshot.current.entries.containsKey('skip'), isTrue);
    expect(snapshot.ignores, isNull);
  });

  test('new snapshots start without ignores', () async {
    await _file(alice, '.gitignore').writeAsString('/skip/\n');
    await _file(alice, 'skip/hidden.txt').writeAsString('hidden\n');
    await _file(alice, 'keep.txt').writeAsString('keep\n');

    final snapshot = await withEngine(
      (engine) => engine.scanSide(left: true, createIfMissing: true),
    );

    expect(snapshot.ignores, isNull);
    expect(snapshot.current.entries.containsKey('skip'), isTrue);
    expect(snapshot.current.entries['.']!.files.keys, contains('keep.txt'));
  });

  test(
    'stopping a run keeps copied files and skips snapshot updates',
    () async {
      // More files than copy lanes, so a stop leaves queued work behind.
      for (var i = 0; i < 10; i++) {
        await _file(alice, 'f$i.txt').writeAsString('$i\n');
      }

      var stoppedOn = '';
      await withEngine((engine) async {
        final scanned = await engine.scanBoth(createIfMissing: true);
        final preview = engine.planFromSnapshots(scanned.a, scanned.b);
        final token = SyncCancelToken();
        await expectLater(
          engine.execute(
            preview,
            aSnapshot: scanned.a,
            bSnapshot: scanned.b,
            cancelToken: token,
            onAction: (action) {
              stoppedOn = action.path;
              token.cancel();
            },
          ),
          throwsA(isA<SyncCanceledException>()),
        );
      });

      // The action that was reported as done is on disk; queued ones are not.
      expect(await _exists(bob, stoppedOn), isTrue);
      expect(bob.listSync().whereType<File>().length, lessThan(10));
      final leftovers = bob
          .listSync(recursive: true)
          .whereType<File>()
          .where((file) => file.path.contains('.filesync-'));
      expect(leftovers, isEmpty, reason: 'partial temp files were cleaned up');

      // Snapshots were not saved by the canceled run, so the next run plans the
      // same files again and finishes normally.
      final report = await withEngine(syncNow);
      expect(report.applyReport!.created, 10);
      expect(await _read(bob, 'f9.txt'), '9\n');
    },
  );

  test('refreshFile updates only the selected file', () async {
    await _file(alice, 'a.txt').writeAsString('a1\n');
    await _file(alice, 'b.txt').writeAsString('b1\n');
    await withEngine((engine) async {
      await scanBoth(engine);
      await syncNow(engine);
    });
    final before = await withEngine((engine) => engine.loadSnapshots());
    final bHash = before.a.snapshot!.current.entries['.']!.files['b.txt']!.hash;

    await _file(alice, 'a.txt').writeAsString('a2\n');
    final snapshot = await withEngine(
      (engine) => engine.refreshFile(left: true, path: 'a.txt'),
    );

    expect(snapshot.current.entries['.']!.files['a.txt']!.size, 3);
    expect(
      snapshot.current.entries['.']!.files['b.txt']!.hash,
      bHash,
      reason: 'b.txt was not refreshed',
    );
    final preview = await withEngine(planNow);
    expect(preview.plan.actions.map((action) => action.path), ['a.txt']);
  });

  test('pushes only the selected resolved paths', () async {
    await _file(alice, 'a.txt').writeAsString('a1\n');
    await _file(alice, 'b.txt').writeAsString('b1\n');
    await withEngine((engine) async {
      await scanBoth(engine);
      await syncNow(engine);
    });

    await _file(alice, 'a.txt').writeAsString('a2\n');
    await _file(alice, 'b.txt').writeAsString('b2\n');
    await withEngine((engine) async {
      await engine.refreshFile(left: true, path: 'a.txt');
      await engine.refreshFile(left: true, path: 'b.txt');
      final loaded = await engine.loadSnapshots();
      final preview = engine.planFromSnapshots(
        loaded.a.snapshot!,
        loaded.b.snapshot!,
      );
      final report = await engine.execute(
        preview,
        aSnapshot: loaded.a.snapshot!,
        bSnapshot: loaded.b.snapshot!,
        direction: SyncDirection.push,
        subPaths: {'a.txt'},
      );
      expect(report.plan.actions.map((action) => action.path), ['a.txt']);
    });

    expect(await _read(bob, 'a.txt'), 'a2\n');
    expect(await _read(bob, 'b.txt'), 'b1\n');
    final next = await withEngine(planNow);
    expect(next.plan.actions.map((action) => action.path), ['b.txt']);
  });

  test('silently ignores snapshot files during a scan', () async {
    await _file(alice, 'doc.txt').writeAsString('v1\n');
    await withEngine((engine) async {
      await scanBoth(engine);
      await syncNow(engine);
    });

    final loaded = await withEngine((engine) => engine.loadSnapshots());
    expect(
      loaded.a.snapshot!.current.entries['.']!.files.containsKey(
        '.file_sync_shot.json',
      ),
      isFalse,
    );
    expect(
      loaded.b.snapshot!.current.entries['.']!.files.containsKey(
        '.file_sync_shot.json',
      ),
      isFalse,
    );
  });
}

File _file(Directory root, String relPath) {
  final file = File(p.joinAll([root.path, ...relPath.split('/')]));
  file.parent.createSync(recursive: true);
  return file;
}

Future<String> _read(Directory root, String relPath) {
  return File(p.joinAll([root.path, ...relPath.split('/')])).readAsString();
}

Future<bool> _exists(Directory root, String relPath) {
  return File(p.joinAll([root.path, ...relPath.split('/')])).exists();
}

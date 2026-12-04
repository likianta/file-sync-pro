import 'dart:io';

import 'package:file_sync_pro/features/sync/application/pair_ignores.dart';
import 'package:file_sync_pro/features/sync/data/file_store.dart';
import 'package:file_sync_pro/features/sync/data/snapshot_store.dart';
import 'package:file_sync_pro/features/sync/domain/sync_snapshot.dart';
import 'package:file_sync_pro/features/transport/server/file_server.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  const token = 'test-token';

  late Directory temp;
  late Directory localDir;
  late Directory remoteDir;
  late FileServer server;
  late String remoteUrl;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('filesync-ignores-');
    localDir = Directory(p.join(temp.path, 'local'));
    remoteDir = Directory(p.join(temp.path, 'remote'));
    await localDir.create();
    await remoteDir.create();
    server = FileServer(
      mounts: [FileServerMount(name: 'pair', root: remoteDir.path)],
      token: token,
      quiet: true,
    );
    await server.start(port: 0);
    remoteUrl = 'http://127.0.0.1:${server.port}/pair/';
  });

  tearDown(() async {
    await server.close(force: true);
    await temp.delete(recursive: true);
  });

  PairIgnoresStore createStore() {
    return PairIgnoresStore(
      localRoot: localDir.path,
      remoteUrl: remoteUrl,
      token: token,
      pairName: 'pair',
    );
  }

  Map<String, FolderSnapshot> entries() {
    return {
      '.': FolderSnapshot(
        mtimeMs: 1,
        files: {
          'keep.txt': const FileSnapshot(size: 1, mtimeMs: 1, hash: 'x64:1'),
        },
      ),
    };
  }

  Future<void> writeIgnores(Directory root, SnapshotIgnores? ignores) {
    return SnapshotStore(LocalFileStore(root.path)).save(
      SideSnapshot(
        base: SnapshotState.empty(),
        current: SnapshotState.fromEntries(entries(), updatedAt: 1),
        ignores: ignores,
      ),
    );
  }

  Future<SideSnapshot> readSnapshot(Directory root) async {
    return (await SnapshotStore(LocalFileStore(root.path)).load()).snapshot!;
  }

  test('prefers the newer timestamp', () async {
    await writeIgnores(
      localDir,
      const SnapshotIgnores(id: 'a', time: 10, lines: ['local-rule']),
    );
    await writeIgnores(
      remoteDir,
      const SnapshotIgnores(id: 'b', time: 20, lines: ['remote-rule']),
    );

    final loaded = await createStore().load();

    expect(loaded.local!.lines, ['local-rule']);
    expect(loaded.remote!.lines, ['remote-rule']);
    expect(loaded.effective!.lines, ['remote-rule']);
    expect(loaded.defaultSource, IgnoresSource.remoteList);
    expect(loaded.availableSources, [
      IgnoresSource.manual,
      IgnoresSource.localList,
      IgnoresSource.remoteList,
    ]);
    expect(loaded.warning, isNull);
  });

  test('prefers local when timestamps tie', () async {
    await writeIgnores(
      localDir,
      const SnapshotIgnores(id: 'a', time: 20, lines: ['local-rule']),
    );
    await writeIgnores(
      remoteDir,
      const SnapshotIgnores(id: 'b', time: 20, lines: ['remote-rule']),
    );

    final loaded = await createStore().load();

    expect(loaded.effective!.lines, ['local-rule']);
    expect(loaded.defaultSource, IgnoresSource.localList);
  });

  test('uses the only configured side', () async {
    await writeIgnores(
      localDir,
      const SnapshotIgnores(id: 'a', time: 5, lines: ['only-local']),
    );

    final loaded = await createStore().load();

    expect(loaded.remote, isNull);
    expect(loaded.effective!.lines, ['only-local']);
    expect(loaded.defaultSource, IgnoresSource.localList);
    expect(loaded.availableSources, [
      IgnoresSource.manual,
      IgnoresSource.localList,
    ]);
  });

  test('starts the manual editor empty when neither side has rules', () async {
    await File(p.join(localDir.path, PairIgnoresStore.gitignoreFile))
        .writeAsString('# local\n*.log\n');
    await File(p.join(remoteDir.path, PairIgnoresStore.gitignoreFile))
        .writeAsString('/tmp/\n');

    final loaded = await createStore().load();

    expect(loaded.effective, isNull);
    expect(loaded.defaultSource, IgnoresSource.manual);
    expect(loaded.textFor(loaded.defaultSource), isEmpty);
    expect(loaded.availableSources, [
      IgnoresSource.manual,
      IgnoresSource.localGitignore,
      IgnoresSource.remoteGitignore,
    ]);
    expect(loaded.textFor(IgnoresSource.localGitignore), '# local\n*.log');
    expect(loaded.textFor(IgnoresSource.remoteGitignore), '/tmp/');
  });

  test(
    'saves the same rules to both sides and keeps current entries',
    () async {
      await writeIgnores(localDir, null);
      await writeIgnores(remoteDir, null);
      const ignores = SnapshotIgnores(
        id: 'saved',
        time: 123,
        lines: ['/skip/', '', '# comment', '!**/.gitkeep'],
      );

      await createStore().save(ignores);

      final local = await readSnapshot(localDir);
      final remote = await readSnapshot(remoteDir);
      for (final snapshot in [local, remote]) {
        expect(snapshot.ignores!.id, 'saved');
        expect(snapshot.ignores!.time, 123);
        expect(snapshot.ignores!.lines, [
          '/skip/',
          '',
          '# comment',
          '!**/.gitkeep',
        ]);
      }
      expect(local.current.entries['.']!.files.keys, ['keep.txt']);
      expect(remote.current.entries['.']!.files.keys, ['keep.txt']);
    },
  );

  test('creates seed snapshots when neither side has one', () async {
    await createStore().save(SnapshotIgnores.create(const ['a', 'b'], time: 7));

    final local = await readSnapshot(localDir);
    final remote = await readSnapshot(remoteDir);
    expect(local.ignores!.lines, ['a', 'b']);
    expect(remote.ignores!.lines, ['a', 'b']);
    expect(local.ignores!.id, remote.ignores!.id);
    expect(local.current.isEmpty, isTrue);
    expect(remote.current.isEmpty, isTrue);
  });

  test('splitLines keeps comments and drops one trailing newline', () {
    expect(PairIgnoresStore.splitLines('/a/\n\n# note\n!b\n'), [
      '/a/',
      '',
      '# note',
      '!b',
    ]);
    expect(PairIgnoresStore.splitLines(''), isEmpty);
    expect(PairIgnoresStore.splitLines('/a/\r\n/b/\r\n'), ['/a/', '/b/']);
  });
}

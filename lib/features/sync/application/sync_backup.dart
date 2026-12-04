/// Backs up the files that a one-side alignment is about to delete or
/// overwrite.
///
/// The GUI has no backup step; this is used by `tool/sync_cli.dart` before a
/// destructive alignment. The layout is:
///
/// ```
/// <root>/tobe_deleted/...        moved files, original mtime preserved
/// <root>/tobe_overwritten/...    copied files, original mtime preserved
/// <root>/details.json            plan summary and per-action records
/// ```
library;

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../data/file_store.dart';
import '../domain/sync_plan.dart';
import 'sync_engine.dart';

/// One action recorded in `details.json`.
final class SyncBackupEntry {
  const SyncBackupEntry({
    required this.path,
    required this.kind,
    required this.directory,
    this.archivedPath,
    this.missing = false,
  });

  final String path;
  final SyncActionKind kind;
  final bool directory;

  /// POSIX path relative to the backup root, e.g. `tobe_deleted/a/b.jpg`.
  final String? archivedPath;

  /// The file was already gone when the backup ran.
  final bool missing;

  Map<String, Object?> toJson() => {
    'path': path,
    'kind': kind.name,
    'symbol': SyncBackup.symbolOf(kind),
    'directory': directory,
    if (archivedPath != null) 'archivedPath': archivedPath,
    if (missing) 'missing': true,
  };
}

final class SyncBackupReport {
  const SyncBackupReport({
    required this.root,
    required this.detailsPath,
    required this.deleted,
    required this.overwritten,
    required this.missing,
  });

  final String root;
  final String detailsPath;

  /// Files moved to `tobe_deleted` (directories included).
  final int deleted;

  /// Files copied to `tobe_overwritten`.
  final int overwritten;

  /// Actions whose source file no longer exists on disk.
  final int missing;
}

final class SyncBackup {
  const SyncBackup._();

  static const deletedFolder = 'tobe_deleted';
  static const overwrittenFolder = 'tobe_overwritten';

  static const _symbols = {
    SyncActionKind.deleteLeft: '<-',
    SyncActionKind.updateLeft: '<=',
    SyncActionKind.createLeft: '<+',
    SyncActionKind.deleteRight: '->',
    SyncActionKind.updateRight: '=>',
    SyncActionKind.createRight: '+>',
  };

  static String symbolOf(SyncActionKind kind) => _symbols[kind]!;

  /// Archives the side that [alignment] will change.
  ///
  /// [alignment] must not be [SyncAlignment.base]. Files owned by the other
  /// side or created on the target side are only recorded in `details.json`.
  static Future<SyncBackupReport> run({
    required SyncPreview preview,
    required FileStore store,
    required SyncAlignment alignment,
    required String root,
    String? pairName,
    void Function(String message)? onProgress,
  }) async {
    if (alignment == SyncAlignment.base) {
      throw ArgumentError.value(
        alignment,
        'alignment',
        'Backups are only supported for a one-side alignment.',
      );
    }

    final targetIsRight = alignment == SyncAlignment.left;
    final targetManifest = targetIsRight ? preview.b : preview.a;
    final archiveRoot = p.normalize(p.absolute(root));
    final entries = <SyncBackupEntry>[];
    var deleted = 0;
    var overwritten = 0;
    var missing = 0;

    for (final action in preview.plan.actions) {
      final targetEntry = targetManifest.entries[action.path];
      final isUpdate =
          action.kind == SyncActionKind.updateLeft ||
          action.kind == SyncActionKind.updateRight;
      final needsBackup =
          action.targetsRight == targetIsRight && (action.isDelete || isUpdate);

      if (!needsBackup) {
        entries.add(
          SyncBackupEntry(
            path: action.path,
            kind: action.kind,
            directory: targetEntry?.isDirectory ?? action.isDirectory,
          ),
        );
        continue;
      }

      if (targetEntry == null || !await store.exists(action.path)) {
        missing++;
        entries.add(
          SyncBackupEntry(
            path: action.path,
            kind: action.kind,
            directory: targetEntry?.isDirectory ?? false,
            missing: true,
          ),
        );
        onProgress?.call('missing ${action.path}');
        continue;
      }

      final folder = action.isDelete ? deletedFolder : overwrittenFolder;
      final targetPath = p.joinAll([
        archiveRoot,
        folder,
        ...action.path.split('/'),
      ]);

      if (targetEntry.isDirectory) {
        if (action.isDelete) {
          await Directory(targetPath).create(recursive: true);
          deleted++;
        }
        entries.add(
          SyncBackupEntry(
            path: action.path,
            kind: action.kind,
            directory: true,
            archivedPath: '$folder/${action.path}',
          ),
        );
        continue;
      }

      final modified = DateTime.fromMillisecondsSinceEpoch(targetEntry.mtimeMs);
      if (action.isDelete) {
        await _move(store, action.path, targetPath, modified);
        deleted++;
        onProgress?.call('moved ${action.path}');
      } else {
        await _copy(store, action.path, targetPath, modified);
        overwritten++;
        onProgress?.call('copied ${action.path}');
      }
      entries.add(
        SyncBackupEntry(
          path: action.path,
          kind: action.kind,
          directory: false,
          archivedPath: '$folder/${action.path}',
        ),
      );
    }

    final counts = {for (final kind in _symbols.keys) kind: 0};
    for (final action in preview.plan.actions) {
      counts[action.kind] = counts[action.kind]! + 1;
    }

    final details = {
      'pair': pairName,
      'alignment': alignment.name,
      'target': targetIsRight ? 'right' : 'left',
      'createdAt': DateTime.now().toIso8601String(),
      'root': store.root,
      'summary': {
        for (final entry in _symbols.entries) entry.key.name: counts[entry.key],
      },
      'symbols': {
        for (final entry in _symbols.entries) entry.value: counts[entry.key],
      },
      'actions': [for (final entry in entries) entry.toJson()],
    };

    await Directory(archiveRoot).create(recursive: true);
    final detailsPath = p.join(archiveRoot, 'details.json');
    await File(detailsPath)
        .writeAsString(const JsonEncoder.withIndent('  ').convert(details));

    return SyncBackupReport(
      root: archiveRoot,
      detailsPath: detailsPath,
      deleted: deleted,
      overwritten: overwritten,
      missing: missing,
    );
  }

  /// Moves a file out of the target root. Local files are renamed when
  /// possible so a multi-gigabyte backup stays cheap; everything else is
  /// streamed then deleted.
  static Future<void> _move(
    FileStore store,
    String relPath,
    String targetPath,
    DateTime modified,
  ) async {
    if (store is LocalFileStore) {
      final source = File(_pathIn(store, relPath));
      final target = File(targetPath);
      await target.parent.create(recursive: true);
      try {
        await source.rename(targetPath);
        await target.setLastModified(modified);
        return;
      } on FileSystemException {
        // The backup folder may live on another volume.
      }
      await target.parent.create(recursive: true);
      await source.copy(targetPath);
      await target.setLastModified(modified);
      await source.delete();
      return;
    }

    await _copy(store, relPath, targetPath, modified);
    await store.deleteFile(relPath);
  }

  /// Copies a file out of the target root via a temp file.
  static Future<void> _copy(
    FileStore store,
    String relPath,
    String targetPath,
    DateTime modified,
  ) async {
    final target = File(targetPath);
    await target.parent.create(recursive: true);
    final temp = File(
      '$targetPath.${DateTime.now().microsecondsSinceEpoch}.tmp',
    );
    try {
      final sink = temp.openWrite();
      try {
        await sink.addStream(store.openRead(relPath));
        await sink.flush();
      } finally {
        await sink.close();
      }
      await temp.rename(targetPath);
      await target.setLastModified(modified);
    } finally {
      if (await temp.exists()) {
        await temp.delete();
      }
    }
  }

  static String _pathIn(LocalFileStore store, String relPath) {
    return p.joinAll([store.root, ...relPath.split('/')]);
  }
}

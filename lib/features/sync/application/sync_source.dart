/// A sync participant: a local folder or a remote mount.
library;

import 'package:path/path.dart' as p;

import '../../transport/http_file_store.dart';
import '../../transport/http_transport.dart';
import '../../transport/protocol.dart';
import '../data/file_store.dart';
import '../data/snapshot_manager.dart';
import '../data/snapshot_store.dart';
import '../domain/sync_snapshot.dart';

abstract interface class SyncSource {
  /// Stable identity used to validate the saved base manifest.
  String get id;

  FileStore get store;

  /// Reads this side's `.file_sync_shot.json`.
  Future<SnapshotLoadResult> loadSnapshot();

  /// Scans one folder and merges it into this side's `current` snapshot.
  Future<SideSnapshot> scanSnapshot({
    String? subPath,
    bool createIfMissing = false,
    void Function(int scanned, int? total)? onProgress,
  });

  /// Writes this side's `.file_sync_shot.json`.
  Future<void> saveSnapshot(SideSnapshot snapshot);

  /// Refreshes one file's entry in `current`, without scanning its folder.
  Future<SideSnapshot> refreshFile(String relPath);

  Future<void> close();
}

final class LocalSyncSource implements SyncSource {
  LocalSyncSource(
    String root, {
    String? snapshotBackupDir,
    String snapshotLabel = 'local',
  }) : id = p.normalize(p.absolute(root)),
       _store = LocalFileStore(root) {
    _snapshotStore = SnapshotStore(
      _store,
      backupDir: snapshotBackupDir,
      label: snapshotLabel,
    );
    _snapshots = LocalSnapshotManager(root: id, store: _snapshotStore);
  }

  @override
  final String id;

  final LocalFileStore _store;
  late final SnapshotStore _snapshotStore;
  late final LocalSnapshotManager _snapshots;

  @override
  FileStore get store => _store;

  @override
  Future<SnapshotLoadResult> loadSnapshot() => _snapshots.load();

  @override
  Future<SideSnapshot> scanSnapshot({
    String? subPath,
    bool createIfMissing = false,
    void Function(int scanned, int? total)? onProgress,
  }) {
    return _snapshots.scan(
      subPath: subPath,
      createIfMissing: createIfMissing,
      onProgress: onProgress,
    );
  }

  @override
  Future<void> saveSnapshot(SideSnapshot snapshot) => _snapshots.save(snapshot);

  @override
  Future<SideSnapshot> refreshFile(String relPath) {
    return _snapshots.refreshFile(relPath);
  }

  @override
  Future<void> close() async {}
}

final class RemoteSyncSource implements SyncSource {
  factory RemoteSyncSource({
    required String baseUrl,
    String token = '',
    Duration timeout = const Duration(minutes: 5),
    String? snapshotBackupDir,
    String snapshotLabel = 'remote',
  }) {
    final base = RemoteBase.parse(baseUrl);
    return RemoteSyncSource._(
      transport: HttpTransport(
        baseUrl: base.mountUrl,
        token: token,
        timeout: timeout,
      ),
      basePath: base.subPath,
      snapshotBackupDir: snapshotBackupDir,
      snapshotLabel: snapshotLabel,
    );
  }

  RemoteSyncSource._({
    required this._transport,
    required String basePath,
    required String? snapshotBackupDir,
    required String snapshotLabel,
  }) : _basePath = basePath {
    _store = HttpFileStore(_transport, basePath: basePath);
    _snapshotStore = SnapshotStore(
      _store,
      backupDir: snapshotBackupDir,
      label: snapshotLabel,
    );
  }

  final HttpTransport _transport;
  final String _basePath;
  late final HttpFileStore _store;
  late final SnapshotStore _snapshotStore;

  @override
  String get id => _store.root;

  @override
  FileStore get store => _store;

  HttpTransport get transport => _transport;

  @override
  Future<SnapshotLoadResult> loadSnapshot() => _snapshotStore.load();

  @override
  Future<SideSnapshot> scanSnapshot({
    String? subPath,
    bool createIfMissing = false,
    void Function(int scanned, int? total)? onProgress,
  }) async {
    final scope = normalizeScope(subPath);
    onProgress?.call(0, null);
    // `path` is the pair root and `scope` is the folder inside it, so the
    // server keeps the snapshot at the pair root while scanning one subtree.
    final json = await _transport.postJson(
      ServerRoute.snapshot,
      query: {
        if (_basePath.isNotEmpty) 'path': _basePath,
        if (scope.isNotEmpty) 'scope': scope,
        'mode': createIfMissing ? 'init' : 'refresh',
      },
    );
    final snapshot = SideSnapshot.fromJson(json);
    final fileCount = snapshot.current.entries.values.fold<int>(
      0,
      (sum, folder) => sum + folder.files.length,
    );
    onProgress?.call(fileCount, fileCount);
    return snapshot;
  }

  @override
  Future<void> saveSnapshot(SideSnapshot snapshot) async {
    await _snapshotStore.save(snapshot);
  }

  @override
  Future<SideSnapshot> refreshFile(String relPath) async {
    throw UnsupportedError('Refreshing a single remote file is not supported.');
  }

  @override
  Future<void> close() async {
    await _transport.close();
  }
}

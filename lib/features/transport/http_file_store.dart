/// [FileStore] implementation against the LAN file server.
library;

import '../sync/data/file_store.dart';
import 'http_transport.dart';
import 'protocol.dart';

/// The mount root URL plus the relative sub path encoded in a pair's URL.
///
/// A pair may point at `<mount>/<sub/dir>`; the server only accepts
/// `<mount>/<operation>`, so operations target [mountUrl] while [subPath] is
/// prepended to every relative path.
final class RemoteBase {
  const RemoteBase._(this.mountUrl, this.subPath);

  factory RemoteBase.parse(String url) {
    final uri = Uri.tryParse(url);
    if (uri == null) return RemoteBase._(url, '');
    final segments = uri.pathSegments
        .where((segment) => segment.isNotEmpty)
        .toList();
    if (segments.length <= 1) return RemoteBase._(url, '');
    return RemoteBase._(
      uri.replace(pathSegments: [segments.first]).toString(),
      segments.skip(1).join('/'),
    );
  }

  final String mountUrl;
  final String subPath;
}

final class HttpFileStore implements FileStore {
  HttpFileStore(this._transport, {this.basePath = ''});

  final HttpTransport _transport;

  /// Sub path inside the mount that prefixes every relative path.
  final String basePath;

  @override
  String get root =>
      basePath.isEmpty ? _transport.baseUrl : '${_transport.baseUrl}$basePath';

  HttpTransport get transport => _transport;

  String resolve(String relPath) {
    if (basePath.isEmpty) return relPath;
    if (relPath.isEmpty || relPath == '.') return basePath;
    return '$basePath/$relPath';
  }

  @override
  Future<bool> exists(String relPath) async {
    try {
      await stat(relPath);
      return true;
    } on RemoteException catch (error) {
      if (error.isNotFound) return false;
      rethrow;
    }
  }

  @override
  Future<FileInfo> stat(String relPath) async {
    final json = await _transport.getJson(
      ServerRoute.stat,
      query: {'path': resolve(relPath)},
    );
    return FileInfo(
      isDirectory: json['kind'] == 'dir',
      size: (json['size'] as num?)?.toInt() ?? 0,
      mtimeMs: (json['mtime'] as num?)?.toInt() ?? 0,
    );
  }

  @override
  Stream<List<int>> openRead(String relPath) async* {
    final response = await _transport.getStream(
      ServerRoute.file,
      query: {'path': resolve(relPath)},
    );
    yield* response;
  }

  @override
  Future<void> writeAtomically(
    String relPath,
    Stream<List<int>> data, {
    required DateTime modified,
  }) async {
    await _transport.putStream(
      ServerRoute.file,
      data,
      query: {
        'path': resolve(relPath),
        'mtime': modified.millisecondsSinceEpoch.toString(),
      },
    );
  }

  @override
  Future<void> deleteFile(String relPath) async {
    final status = await _transport.delete(
      ServerRoute.file,
      query: {'path': resolve(relPath)},
    );
    if (status == 409) {
      throw RemoteException(409, 'Target is a directory: $relPath');
    }
  }

  @override
  Future<void> ensureDirectory(String relPath) async {
    if (relPath.isEmpty || relPath == '.') return;
    await _transport.post(
      ServerRoute.directory,
      query: {'path': resolve(relPath)},
    );
  }

  @override
  Future<bool> deleteDirectoryIfEmpty(String relPath) async {
    final status = await _transport.delete(
      ServerRoute.directory,
      query: {'path': resolve(relPath)},
    );
    return status == 204;
  }
}

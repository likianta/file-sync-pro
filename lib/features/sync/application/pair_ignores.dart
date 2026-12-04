/// Reads and updates the ignore rules used by one sync pair.
///
/// Both sides store the rules in `.file_sync_shot.json` under `ignores`.
/// The editor may also import either side's `.gitignore` as a starting point,
/// but scans only use the snapshot list.
///
/// When the two sides disagree, the newer `time` wins and the local side
/// breaks time ties. Saving writes the same value to both sides.
library;

import 'dart:convert';
import 'dart:typed_data';

import '../../transport/http_file_store.dart';
import '../../transport/http_transport.dart';
import '../data/file_store.dart';
import '../data/snapshot_store.dart';
import '../domain/sync_snapshot.dart';

/// Where the editor's text came from.
enum IgnoresSource {
  manual('Manual edit'),
  localList('Local list'),
  remoteList('Remote list'),
  localGitignore('Local .gitignore'),
  remoteGitignore('Remote .gitignore');

  const IgnoresSource(this.label);

  final String label;
}

/// Ignore rules read from both sides of one pair.
final class PairIgnoresLoadResult {
  const PairIgnoresLoadResult({
    required this.local,
    required this.remote,
    required this.localGitignore,
    required this.remoteGitignore,
    this.warning,
  });

  final SnapshotIgnores? local;
  final SnapshotIgnores? remote;

  /// Raw `.gitignore` text, or null when the file does not exist.
  final String? localGitignore;
  final String? remoteGitignore;

  /// Non-fatal problem such as an unreachable peer.
  final String? warning;

  /// The rules that win: a stored value beats null, the newer `time` wins
  /// when both sides have one, and the local side breaks time ties.
  SnapshotIgnores? get effective {
    final a = local;
    final b = remote;
    if (a == null) return b;
    if (b == null) return a;
    if (a.id == b.id) return a;
    return a.time >= b.time ? a : b;
  }

  /// Source to select first: the stored winner, or Manual edit when neither
  /// side has rules yet.
  IgnoresSource get defaultSource {
    final a = local;
    final b = remote;
    if (a == null && b == null) return IgnoresSource.manual;
    if (a == null) return IgnoresSource.remoteList;
    if (b == null) return IgnoresSource.localList;
    return a.id == b.id || a.time >= b.time
        ? IgnoresSource.localList
        : IgnoresSource.remoteList;
  }

  /// Sources the editor may offer. Manual edit is always available.
  List<IgnoresSource> get availableSources {
    return [
      IgnoresSource.manual,
      if (local != null) IgnoresSource.localList,
      if (remote != null) IgnoresSource.remoteList,
      if (localGitignore != null) IgnoresSource.localGitignore,
      if (remoteGitignore != null) IgnoresSource.remoteGitignore,
    ];
  }

  /// Editor content for [source].
  String textFor(IgnoresSource source) {
    return switch (source) {
      IgnoresSource.manual => _trimTrailingNewline(
        effective?.lines.join('\n') ?? '',
      ),
      IgnoresSource.localList => local?.lines.join('\n') ?? '',
      IgnoresSource.remoteList => remote?.lines.join('\n') ?? '',
      IgnoresSource.localGitignore => _trimTrailingNewline(
        localGitignore ?? '',
      ),
      IgnoresSource.remoteGitignore => _trimTrailingNewline(
        remoteGitignore ?? '',
      ),
    };
  }

  static String _trimTrailingNewline(String text) {
    final normalized = text.replaceAll('\r\n', '\n');
    return normalized.endsWith('\n')
        ? normalized.substring(0, normalized.length - 1)
        : normalized;
  }
}

final class IgnoresSaveException implements Exception {
  const IgnoresSaveException(this.side, this.cause);

  /// `local` or `remote`.
  final String side;
  final Object cause;

  @override
  String toString() => 'Cannot update the $side ignores: $cause';
}

/// Loads and saves one pair's ignore rules without scanning any folder.
final class PairIgnoresStore {
  PairIgnoresStore({
    required this.localRoot,
    required this.remoteUrl,
    required this.token,
    this.pairName = 'pair',
    this.timeout = const Duration(seconds: 20),
  });

  static const gitignoreFile = '.gitignore';

  final String localRoot;

  /// Empty while the dialog has no remote mount yet.
  final String remoteUrl;
  final String token;
  final String pairName;
  final Duration timeout;

  /// Reads both sides. Problems are collected in [PairIgnoresLoadResult.warning]
  /// so the editor can open even when the peer is unreachable.
  Future<PairIgnoresLoadResult> load() async {
    final problems = <String>[];
    final localStore = LocalFileStore(localRoot);

    SnapshotIgnores? local;
    try {
      local = await _readIgnores(localStore);
    } catch (error) {
      problems.add('Cannot read the local snapshot: $error');
    }

    String? localGitignore;
    try {
      localGitignore = await _readText(localStore, gitignoreFile);
    } catch (error) {
      problems.add('Cannot read the local $gitignoreFile: $error');
    }

    SnapshotIgnores? remote;
    String? remoteGitignore;
    if (remoteUrl.isNotEmpty) {
      final transport = _transport();
      try {
        final store = HttpFileStore(transport, basePath: _remoteBase.subPath);
        try {
          remote = await _readIgnores(store);
        } catch (error) {
          problems.add('Cannot read the remote snapshot: $error');
        }
        try {
          remoteGitignore = await _readText(store, gitignoreFile);
        } catch (error) {
          problems.add('Cannot read the remote $gitignoreFile: $error');
        }
      } finally {
        await transport.close();
      }
    }

    return PairIgnoresLoadResult(
      local: local,
      remote: remote,
      localGitignore: localGitignore,
      remoteGitignore: remoteGitignore,
      warning: problems.isEmpty ? null : problems.join('\n'),
    );
  }

  /// Splits editor text the way Python's `splitlines` does: CRLF is
  /// normalized and one trailing newline adds no blank line.
  static List<String> splitLines(String text) {
    return const LineSplitter().convert(text);
  }

  /// Writes [ignores] to both snapshots, creating empty seeds when a side has
  /// no snapshot yet.
  Future<void> save(SnapshotIgnores ignores) async {
    final backupDir = defaultSnapshotBackupDir();

    try {
      final store = LocalFileStore(localRoot);
      await _writeSnapshot(
        SnapshotStore(store, backupDir: backupDir, label: '$pairName-local'),
        ignores,
      );
    } catch (error) {
      throw IgnoresSaveException('local', error);
    }

    if (remoteUrl.isEmpty) return;
    final transport = _transport();
    try {
      final store = HttpFileStore(transport, basePath: _remoteBase.subPath);
      await _writeSnapshot(
        SnapshotStore(store, backupDir: backupDir, label: '$pairName-remote'),
        ignores,
      );
    } catch (error) {
      throw IgnoresSaveException('remote', error);
    } finally {
      await transport.close();
    }
  }

  RemoteBase get _remoteBase => RemoteBase.parse(remoteUrl);

  HttpTransport _transport() {
    return HttpTransport(
      baseUrl: _remoteBase.mountUrl,
      token: token,
      timeout: timeout,
    );
  }

  static Future<void> _writeSnapshot(
    SnapshotStore store,
    SnapshotIgnores ignores,
  ) async {
    final loaded = await store.load();
    final existing = loaded.snapshot;
    final next = existing == null
        ? SideSnapshot(
            base: SnapshotState.empty(),
            current: SnapshotState.empty(),
            ignores: ignores,
          )
        : existing.copyWith(ignores: ignores);
    await store.save(next);
  }

  static Future<SnapshotIgnores?> _readIgnores(FileStore store) async {
    final text = await _readText(store, SnapshotStore.defaultFileName);
    if (text == null || text.trim().isEmpty) return null;
    final decoded = jsonDecode(text);
    if (decoded is! Map) return null;
    return SnapshotIgnores.fromJson(decoded['ignores']);
  }

  static Future<String?> _readText(FileStore store, String relPath) async {
    if (!await store.exists(relPath)) return null;
    final builder = BytesBuilder(copy: false);
    await for (final chunk in store.openRead(relPath)) {
      builder.add(chunk);
    }
    final bytes = builder.takeBytes();
    return bytes.isEmpty ? '' : utf8.decode(bytes);
  }
}

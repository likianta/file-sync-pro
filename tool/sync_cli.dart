// ignore_for_file: avoid_print

import 'dart:io';

import 'package:file_sync_pro/features/sync/application/sync_backup.dart';
import 'package:file_sync_pro/features/sync/application/sync_client_config.dart';
import 'package:file_sync_pro/features/sync/application/sync_engine.dart';
import 'package:file_sync_pro/features/sync/application/sync_pair_config.dart';
import 'package:file_sync_pro/features/sync/application/sync_source.dart';
import 'package:file_sync_pro/features/sync/data/snapshot_store.dart';
import 'package:file_sync_pro/features/sync/domain/manifest.dart';
import 'package:file_sync_pro/features/sync/domain/sync_plan.dart';
import 'package:file_sync_pro/features/sync/domain/sync_snapshot.dart';
import 'package:file_sync_pro/features/transport/http_transport.dart';
import 'package:path/path.dart' as p;

/// Command-line companion for the desktop app.
///
/// Usage:
///   dart run tool/sync_cli.dart check  --pair pictures --align right
///   dart run tool/sync_cli.dart backup --pair pictures --align right
///   dart run tool/sync_cli.dart sync   --pair pictures --align right
///
/// A local config file is loaded automatically when present:
///   tool/sync.config.json
Future<void> main(List<String> args) async {
  final projectRoot = _projectRoot();
  late final _SyncOptions options;
  try {
    options = _SyncOptions.parse(args, projectRoot);
  } catch (error) {
    stderr.writeln('Invalid arguments or config: $error');
    stderr.writeln('Run with --help for usage.');
    exitCode = 1;
    return;
  }

  if (options.showHelp) {
    _printHelp();
    return;
  }

  final config = options.config!;
  final localDir = Directory(config.localRoot);
  if (!await localDir.exists()) {
    print('Creating local folder: ${localDir.path}');
    await localDir.create(recursive: true);
  }

  final backupDir = defaultSnapshotBackupDir();
  final local = LocalSyncSource(
    config.localRoot,
    snapshotBackupDir: backupDir,
    snapshotLabel: '${config.pairName}-local',
  );
  final remote = RemoteSyncSource(
    baseUrl: config.remoteUrl,
    token: config.token,
    timeout: Duration(seconds: config.timeoutSeconds),
    snapshotBackupDir: backupDir,
    snapshotLabel: '${config.pairName}-remote',
  );
  final engine = SyncEngine(
    a: local,
    b: remote,
    conflictRoot: config.conflictRoot,
  );

  try {
    print('Command: ${options.command.name} (${options.alignment.name})');
    print('Local : ${local.id}');
    print('Remote: ${remote.id}');
    print('');

    if (options.scan) {
      // Load once first so legacy snapshots are migrated before the server
      // refuses to scan over an old format.
      await engine.loadSnapshots();
      stdout.write('Scanning both roots...');
      await engine.scanBoth(createIfMissing: true);
      stdout.writeln(' done.');
    }

    final loaded = await engine.loadSnapshots();
    final aSnapshot = loaded.a.snapshot;
    final bSnapshot = loaded.b.snapshot;
    if (aSnapshot == null || bSnapshot == null) {
      stderr.writeln(
        'No snapshot on the ${aSnapshot == null ? 'local' : 'remote'} side. '
        'Run once with --scan to create the initial snapshots.',
      );
      exitCode = 1;
      return;
    }

    final preview = engine.planFromSnapshots(
      aSnapshot,
      bSnapshot,
      subPath: options.subPath,
      alignment: options.alignment,
    );
    _printPreviewSummary(preview);
    _printSymbolCounts(preview.plan);
    if (options.subPath != null) {
      print('Scope : ${options.subPath}');
    }

    switch (options.command) {
      case _Command.check:
        if (preview.plan.isEmpty) {
          print('Nothing to check.');
          return;
        }
        if (options.verbose) {
          _printActions(preview.plan.actions);
        }
        _printConflicts(preview.plan.conflicts);
        print('');
        print('Check only; nothing was changed.');
        return;

      case _Command.backup:
        await _runBackup(options, engine, preview);
        return;

      case _Command.sync:
        await _runSync(options, engine, preview, aSnapshot, bSnapshot);
        return;
    }
  } on RemoteException catch (error) {
    stderr.writeln('Remote error: ${_describeRemoteError(error)}');
    exitCode = 1;
  } on SocketException catch (error) {
    stderr.writeln(
      'Cannot reach ${config.remoteUrl}: ${error.message}\n'
      'Check that the Windows server is running, and that the tunnel '
      'forwards the public port to it.',
    );
    exitCode = 1;
  } catch (error) {
    stderr.writeln('Failed: $error');
    exitCode = 1;
  } finally {
    await engine.dispose();
  }
}

Future<void> _runBackup(
  _SyncOptions options,
  SyncEngine engine,
  SyncPreview preview,
) async {
  final alignment = options.alignment;
  if (alignment == SyncAlignment.base) {
    stderr.writeln(
      'backup requires --align left or --align right. '
      'A regular three-way plan is non-destructive on both sides.',
    );
    exitCode = 1;
    return;
  }

  final targetIsRight = alignment == SyncAlignment.left;
  final plan = preview.plan;
  final deletes = plan.actions
      .where(
        (action) => action.isDelete && action.targetsRight == targetIsRight,
      )
      .length;
  final updates = plan.actions
      .where(
        (action) =>
            (action.kind == SyncActionKind.updateLeft ||
                action.kind == SyncActionKind.updateRight) &&
            action.targetsRight == targetIsRight,
      )
      .length;

  if (deletes == 0 && updates == 0) {
    print('Nothing to back up.');
    return;
  }

  final root = p.join(options.config!.conflictRoot, 'backup-${_timestamp()}');
  if (options.dryRun) {
    print('Backup root: $root');
    print('  ${SyncBackup.deletedFolder}: $deletes');
    print('  ${SyncBackup.overwrittenFolder}: $updates');
    print('');
    print('Dry run only; nothing was changed.');
    return;
  }

  final report = await SyncBackup.run(
    preview: preview,
    store: alignment == SyncAlignment.right ? engine.a.store : engine.b.store,
    alignment: alignment,
    root: root,
    pairName: options.config!.name,
    onProgress: options.verbose ? print : null,
  );

  print('');
  print('Backup root: ${report.root}');
  print('  moved to ${SyncBackup.deletedFolder}: ${report.deleted}');
  print('  copied to ${SyncBackup.overwrittenFolder}: ${report.overwritten}');
  if (report.missing > 0) {
    print('  missing on disk: ${report.missing}');
  }
  print('Details: ${report.detailsPath}');
  if (report.missing > 0) {
    print('');
    print(
      'Some files were already gone; refresh the snapshots with --scan '
      'before syncing.',
    );
  }
}

Future<void> _runSync(
  _SyncOptions options,
  SyncEngine engine,
  SyncPreview preview,
  SideSnapshot aSnapshot,
  SideSnapshot bSnapshot,
) async {
  if (options.alignment != SyncAlignment.base &&
      options.direction != SyncDirection.both) {
    stderr.writeln('--pull/--push cannot be combined with --align.');
    exitCode = 1;
    return;
  }

  final plan = preview.plan;
  if (plan.isEmpty) {
    print('Nothing to sync.');
    return;
  }

  if (options.dryRun) {
    _printActions(plan.actions);
    _printConflicts(plan.conflicts);
    print('');
    print('Dry run only; nothing was changed.');
    return;
  }

  print('');
  print('Applying...');
  final report = await engine.execute(
    preview,
    aSnapshot: aSnapshot,
    bSnapshot: bSnapshot,
    direction: options.direction,
    subPath: options.subPath,
    onAction: options.verbose ? _printAction : null,
  );
  final apply = report.applyReport!;

  print('');
  print(
    'Done: ${apply.created} uploaded/created, '
    '${apply.updated} updated, '
    '${apply.deleted} deleted, '
    '${apply.removedDirectories} dirs removed.',
  );
  _printConflicts(report.plan.conflicts);
  if (report.conflictArchiveRoot != null) {
    print('Conflict copies: ${report.conflictArchiveRoot}');
  }
  if (report.hasConflicts) {
    print('');
    print('${report.conflictCount} conflict(s) resolved with local wins.');
  }
}

void _printPreviewSummary(SyncPreview preview) {
  print('Local : ${_describeManifest(preview.a)}');
  print('Remote: ${_describeManifest(preview.b)}');
  print('Base A: ${_describeManifest(preview.baseA)}');
  print('Base B: ${_describeManifest(preview.baseB)}');
  print(
    'Plan  : ${preview.plan.actions.length} actions, '
    '${preview.plan.conflicts.length} conflicts.',
  );
}

String _describeManifest(Manifest manifest) {
  return '${manifest.fileCount} files, ${manifest.directoryCount} dirs';
}

const _symbolOrder = [
  SyncActionKind.deleteLeft,
  SyncActionKind.updateLeft,
  SyncActionKind.createLeft,
  SyncActionKind.deleteRight,
  SyncActionKind.updateRight,
  SyncActionKind.createRight,
];

void _printSymbolCounts(SyncPlan plan) {
  final counts = <SyncActionKind, int>{
    for (final kind in _symbolOrder) kind: 0,
  };
  for (final action in plan.actions) {
    counts[action.kind] = counts[action.kind]! + 1;
  }
  print(
    'Symbols: ${_symbolOrder.map((kind) => '${SyncBackup.symbolOf(kind)} ${counts[kind]}').join(', ')}',
  );
}

void _printActions(List<SyncAction> actions) {
  if (actions.isEmpty) return;
  print('');
  print('Actions:');
  for (final action in actions) {
    _printAction(action);
  }
}

void _printAction(SyncAction action) {
  final symbol = SyncBackup.symbolOf(action.kind);
  final verb = switch (action.kind) {
    SyncActionKind.createRight => 'upload  ',
    SyncActionKind.updateRight => 'upload  ',
    SyncActionKind.deleteRight => 'del-remote',
    SyncActionKind.createLeft => 'download',
    SyncActionKind.updateLeft => 'download',
    SyncActionKind.deleteLeft => 'del-local ',
  };
  print('  $symbol $verb  ${action.path}');
}

void _printConflicts(List<SyncConflict> conflicts) {
  if (conflicts.isEmpty) return;
  print('');
  print('Conflicts (${conflicts.length}):');
  for (final conflict in conflicts) {
    print('  ! ${conflict.path}  (${conflict.reason.name})');
  }
}

String _describeRemoteError(RemoteException error) {
  final hint = switch (error.statusCode) {
    401 =>
      'Authentication failed. Set the same token on both sides '
          '(FILE_SYNC_TOKEN or --token).',
    404 =>
      'Mount or path not found. The remote URL must include the mount '
          'name, for example http://host:2160/photolens.',
    409 =>
      'The server refused the operation because the target is a non-empty '
          'directory or a different kind of entry.',
    _ => 'The server returned an error.',
  };
  return '${error.statusCode} ${error.message}\n$hint';
}

void _printHelp() {
  print('''
Plan, back up and apply a sync pair.

Usage:
  dart run tool/sync_cli.dart <command> [options]

Commands:
  check              Print the plan without changing anything (default)
  backup             Move/copy the files an alignment will delete/overwrite
  sync               Apply the plan

Options:
  --pair <name>      Sync pair from the config file
  --local <path>     Local folder (default: from the pair)
  --remote <url>     Remote mount URL
  --token <token>    Shared token (or FILE_SYNC_TOKEN)
  --timeout <sec>    HTTP timeout in seconds (default: 300)
  --path <subpath>   Only handle this folder or file inside the pair
  --align <mode>     base | left | right (default: base)
                     left/right mirror that side onto the other and skip
                     the three-way base comparison
  --pull             Sync command only: copy from the peer to this machine
  --push             Sync command only: copy from this machine to the peer
  --scan             Scan both roots before planning (writes snapshots)
  --dry-run          Print what would happen without changing anything
  --verbose          Print every action
  --config <path>    Config file (default: tool/sync.config.json)
  -h, --help         Show this help

Backup layout:
  <conflicts>/backup-<timestamp>/tobe_deleted/...
  <conflicts>/backup-<timestamp>/tobe_overwritten/...
  <conflicts>/backup-<timestamp>/details.json
''');
}

enum _Command { check, backup, sync }

final class _SyncOptions {
  const _SyncOptions({
    required this.config,
    required this.command,
    required this.alignment,
    required this.dryRun,
    required this.scan,
    required this.verbose,
    required this.showHelp,
    this.subPath,
    this.direction = SyncDirection.both,
  });

  factory _SyncOptions.parse(List<String> args, String projectRoot) {
    String? localArg;
    String? remoteArg;
    String? tokenArg;
    String? pairArg;
    String? subPath;
    int? timeoutArg;
    var command = _Command.check;
    var alignment = SyncAlignment.base;
    var dryRun = false;
    var scan = false;
    var verbose = false;
    var showHelp = false;
    var direction = SyncDirection.both;
    String? configPath;

    var start = 0;
    if (args.isNotEmpty && !args.first.startsWith('-')) {
      command = switch (args.first) {
        'check' => _Command.check,
        'backup' => _Command.backup,
        'sync' => _Command.sync,
        final value => throw ArgumentError('Unknown command: $value'),
      };
      start = 1;
    }

    for (var i = start; i < args.length; i++) {
      final arg = args[i];
      String next(String name) {
        if (i + 1 >= args.length) {
          throw ArgumentError('Missing value for $name');
        }
        return args[++i];
      }

      switch (arg) {
        case '-h':
        case '--help':
          showHelp = true;
        case '--pair':
          pairArg = next(arg);
        case '--path':
          subPath = next(arg);
        case '--pull':
          direction = SyncDirection.pull;
        case '--push':
          direction = SyncDirection.push;
        case '--align':
          alignment = switch (next(arg).toLowerCase()) {
            'base' => SyncAlignment.base,
            'left' => SyncAlignment.left,
            'right' => SyncAlignment.right,
            final value => throw ArgumentError('Unknown --align value: $value'),
          };
        case '--local':
          localArg = next(arg);
        case '--remote':
          remoteArg = next(arg);
        case '--token':
          tokenArg = next(arg);
        case '--timeout':
          timeoutArg = int.parse(next(arg));
        case '--dry-run':
          dryRun = true;
        case '--scan':
          scan = true;
        case '--verbose':
          verbose = true;
        case '--config':
          configPath = next(arg);
        default:
          throw ArgumentError('Unknown argument: $arg');
      }
    }

    if (showHelp) {
      return _SyncOptions(
        config: null,
        command: command,
        alignment: alignment,
        dryRun: dryRun,
        scan: scan,
        verbose: verbose,
        showHelp: true,
      );
    }

    final client = SyncClientConfig.load(
      path: configPath ?? p.join(projectRoot, 'tool', 'sync.config.json'),
      projectRoot: projectRoot,
    );
    if (client.pairs.isEmpty) {
      throw ArgumentError(
        'No sync pairs configured. Add one via the desktop UI, or run the '
        'legacy --remote option.',
      );
    }

    SyncPairEntry? entry;
    for (final candidate in client.pairs) {
      if (pairArg == null ||
          candidate.name == pairArg ||
          candidate.id == pairArg) {
        entry = candidate;
        break;
      }
    }
    if (entry == null) {
      throw ArgumentError('Unknown pair: $pairArg');
    }

    final runtime = client.runtimeFor(entry.deviceId, entry.name);
    if (runtime == null) {
      throw ArgumentError('Cannot resolve pair: ${entry.name}');
    }

    final config = SyncPairConfig(
      name: entry.name,
      deviceId: entry.deviceId,
      pairId: entry.id,
      localRoot: localArg == null
          ? entry.localRoot
          : _resolvePath(projectRoot, _expandUser(localArg)),
      remoteUrl: remoteArg ?? runtime.remoteUrl,
      token:
          tokenArg ??
          Platform.environment['FILE_SYNC_TOKEN'] ??
          client.deviceById(entry.deviceId)?.token.trim() ??
          '',
      conflictRoot: p.join(
        projectRoot,
        'data',
        'conflicts',
        entry.deviceId,
        entry.id,
      ),
      timeoutSeconds: timeoutArg ?? client.timeoutSeconds,
    );

    if (config.remoteUrl.trim().isEmpty) {
      throw ArgumentError('The selected pair has no remote URL.');
    }

    return _SyncOptions(
      config: config,
      command: command,
      alignment: alignment,
      dryRun: dryRun,
      scan: scan,
      verbose: verbose,
      showHelp: false,
      subPath: subPath,
      direction: direction,
    );
  }

  final SyncPairConfig? config;
  final _Command command;
  final SyncAlignment alignment;
  final bool dryRun;
  final bool scan;
  final bool verbose;
  final bool showHelp;
  final String? subPath;
  final SyncDirection direction;
}

String _projectRoot() {
  final script = Platform.script.toFilePath();
  return p.normalize(p.dirname(p.dirname(script)));
}

String _resolvePath(String projectRoot, String path) {
  return p.normalize(p.isAbsolute(path) ? path : p.join(projectRoot, path));
}

String _expandUser(String path) {
  if (path == '~') return Platform.environment['HOME'] ?? path;
  if (path.startsWith('~/')) {
    final home = Platform.environment['HOME'] ?? '';
    return p.join(home, path.substring(2));
  }
  return path;
}

String _timestamp() {
  final now = DateTime.now();
  String two(int value) => value.toString().padLeft(2, '0');
  return '${now.year}${two(now.month)}${two(now.day)}-'
      '${two(now.hour)}${two(now.minute)}${two(now.second)}';
}

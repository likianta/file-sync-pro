import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:forui/forui.dart';
import 'package:hugeicons/hugeicons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../../../app/debug_mode.dart';
import '../../../app/ui.dart';
import '../application/sync_client_config.dart';
import '../application/sync_config_store.dart';
import '../application/sync_engine.dart';
import '../application/sync_pair_config.dart';
import 'conflict_review_dialog.dart';
import 'diff_sheet.dart';
import 'sync_dashboard_controller.dart';
import 'sync_tree.dart';
import 'tree_panel.dart';

class SyncWorkspacePage extends StatefulWidget {
  const SyncWorkspacePage({super.key, required this.store});

  final SyncConfigStore store;

  @override
  State<SyncWorkspacePage> createState() => _SyncWorkspacePageState();
}

class _SyncWorkspacePageState extends State<SyncWorkspacePage> {
  String? _deviceId;
  String? _pairName;
  SyncDashboardController? _controller;
  String? _controllerKey;

  SyncTree? _leftTree;
  SyncTree? _rightTree;
  SyncPreview? _lastPreview;

  String _leftSelection = '';
  String _rightSelection = '';
  String _activePath = '';
  bool _autoLocate = true;
  SyncAlignment _alignment = SyncAlignment.base;
  bool _logExpanded = false;
  bool _initialScanDialogOpen = false;

  @override
  void initState() {
    super.initState();
    widget.store.addListener(_syncSelection);
    _syncSelection();
  }

  @override
  void dispose() {
    widget.store.removeListener(_syncSelection);
    _detachController();
    super.dispose();
  }

  void _syncSelection() {
    if (!widget.store.loaded) return;

    final devices = widget.store.devices;
    var deviceId = _deviceId;
    if (deviceId == null || !devices.any((device) => device.id == deviceId)) {
      deviceId = devices.isEmpty ? null : devices.first.id;
    }

    final pairs = deviceId == null
        ? const <SyncPairEntry>[]
        : widget.store.config.pairsForDevice(deviceId);
    var pairName = _pairName;
    if (pairName == null || !pairs.any((pair) => pair.name == pairName)) {
      pairName = pairs.isEmpty ? null : pairs.first.name;
    }

    final runtime = pairName == null || deviceId == null
        ? null
        : widget.store.config.runtimeFor(deviceId, pairName);
    final key = runtime == null ? null : _keyOf(runtime);

    var changed = deviceId != _deviceId || pairName != _pairName;
    _deviceId = deviceId;
    _pairName = pairName;

    if (key != _controllerKey) {
      _detachController();
      _controller = runtime == null
          ? null
          : SyncDashboardController(config: runtime);
      _controllerKey = key;
      _leftTree = null;
      _rightTree = null;
      _lastPreview = null;
      _leftSelection = '';
      _rightSelection = '';
      _activePath = '';
      // A one-side alignment is destructive, so never carry it to another pair.
      _alignment = SyncAlignment.base;
      final controller = _controller;
      if (controller != null) {
        controller.addListener(_onControllerChanged);
        WidgetsBinding.instance.addPostFrameCallback((_) async {
          if (!mounted || controller != _controller) return;
          await controller.load();
          if (!mounted || controller != _controller) return;
          await _promptInitialScanIfNeeded(controller);
        });
      }
      changed = true;
    }

    if (changed && mounted) setState(() {});
  }

  Future<bool> _ensureSnapshots(SyncDashboardController controller) async {
    if (!controller.needsInitialScan) return true;
    await _promptInitialScanIfNeeded(controller);
    return !controller.needsInitialScan && controller.preview != null;
  }

  Future<void> _promptInitialScanIfNeeded(
    SyncDashboardController controller,
  ) async {
    if (_initialScanDialogOpen || !controller.needsInitialScan) return;
    _initialScanDialogOpen = true;
    final pairName = _currentPair?.name ?? 'this pair';
    final scan = await showFDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (context, style, animation) => FDialog(
        key: const ValueKey<String>('sync.initial_scan.dialog'),
        builder: (context, style) => Padding(
          padding: const EdgeInsets.all(22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const _DialogTitle(
                icon: HugeIcons.strokeRoundedDatabase01,
                title: 'Snapshots required',
              ),
              const SizedBox(height: 10),
              Text(
                '$pairName has no usable snapshot on one or both sides. '
                'Scan both roots now to build the initial tree?',
                style: FTheme.of(context).typography.body.sm
                    .copyWith(color: FTheme.of(context).colors.mutedForeground),
              ),
              const SizedBox(height: 20),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  AppButton(
                    key: const ValueKey<String>('sync.initial_scan.cancel'),
                    onPress: () => Navigator.of(context).pop(false),
                    variant: FButtonVariant.ghost,
                    child: const Text('Cancel'),
                  ),
                  const SizedBox(width: 8),
                  AppButton(
                    key: const ValueKey<String>('sync.initial_scan.confirm'),
                    onPress: () => Navigator.of(context).pop(true),
                    child: const Text('Scan both roots'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    _initialScanDialogOpen = false;
    if (!mounted || controller != _controller) return;
    if (scan == true) {
      await controller.initializeSnapshots();
    }
    if (mounted) setState(() {});
  }

  Future<void> _refreshSide(bool left) async {
    final controller = _controller;
    if (controller == null || controller.busy) return;
    if (!await _ensureSnapshots(controller)) return;

    final tree = left ? _leftTree : _rightTree;
    final selected = left ? _leftSelection : _rightSelection;
    String? scope;
    if (selected.isNotEmpty) {
      final node = tree?.byPath[selected];
      scope = node != null && !node.isDirectory
          ? _parentPath(node.path)
          : selected;
    }
    await controller.refreshSide(left: left, subPath: scope);
  }

  Future<void> _refreshBoth() async {
    final controller = _controller;
    if (controller == null || controller.busy) return;
    if (!await _ensureSnapshots(controller)) return;

    final path = _activePath;
    String? scope;
    if (path.isNotEmpty) {
      final node = _leftTree?.byPath[path] ?? _rightTree?.byPath[path];
      scope = node != null && !node.isDirectory ? _parentPath(node.path) : path;
    }
    await controller.refreshBoth(subPath: scope);
  }

  static String _parentPath(String path) {
    final index = path.lastIndexOf('/');
    return index < 0 ? '' : path.substring(0, index);
  }

  static String _keyOf(SyncPairConfig config) {
    return [
      config.localRoot,
      config.remoteUrl,
      config.token,
      config.timeoutSeconds,
    ].join('\u0001');
  }

  void _detachController() {
    _controller?.removeListener(_onControllerChanged);
    _controller?.dispose();
    _controller = null;
  }

  void _onControllerChanged() {
    _syncTrees();
    if (mounted) setState(() {});
  }

  void _syncTrees() {
    final preview = _controller?.preview;
    if (preview == null || identical(preview, _lastPreview)) return;

    final expandedLeft = _expandedPaths(_leftTree);
    final expandedRight = _expandedPaths(_rightTree);
    final rootName = _currentPair?.name ?? 'root';
    final left = buildSyncTree(preview.a, rootName: rootName);
    final right = buildSyncTree(preview.b, rootName: rootName);
    for (final path in expandedLeft) {
      left.byPath[path]?.expanded = true;
    }
    for (final path in expandedRight) {
      right.byPath[path]?.expanded = true;
    }
    _leftTree = left;
    _rightTree = right;
    _lastPreview = preview;
    left.reveal(_leftSelection);
    right.reveal(_rightSelection);
  }

  static Set<String> _expandedPaths(SyncTree? tree) {
    if (tree == null) return const {};
    return {
      for (final entry in tree.byPath.entries)
        if (entry.value.expanded) entry.key,
    };
  }

  SyncPairEntry? get _currentPair {
    final name = _pairName;
    final deviceId = _deviceId;
    if (name == null || deviceId == null) return null;
    for (final pair in widget.store.config.pairsForDevice(deviceId)) {
      if (pair.name == name) return pair;
    }
    return null;
  }

  SyncDeviceEntry? get _currentDevice {
    final id = _deviceId;
    return id == null ? null : widget.store.config.deviceById(id);
  }

  void _selectDevice(String deviceId) {
    if (deviceId == _deviceId) return;
    _deviceId = deviceId;
    _pairName = null;
    _syncSelection();
  }

  void _selectPair(String name) {
    if (name == _pairName) return;
    _pairName = name;
    _syncSelection();
  }

  void _selectNode({required bool left, required SyncTreeNode node}) {
    setState(() {
      _activePath = node.path;
      final tree = left ? _leftTree : _rightTree;
      tree?.reveal(node.path);
      if (left) {
        _leftSelection = node.path;
      } else {
        _rightSelection = node.path;
      }
      if (_autoLocate) {
        final other = left ? _rightTree : _leftTree;
        if (other?.byPath[node.path] != null) {
          other!.reveal(node.path);
          if (left) {
            _rightSelection = node.path;
          } else {
            _leftSelection = node.path;
          }
        }
      }
    });
  }

  void _toggleNode(SyncTreeNode node) {
    setState(() => node.expanded = !node.expanded);
  }

  void _toggleAutoLocate() {
    setState(() {
      _autoLocate = !_autoLocate;
      if (!_autoLocate) return;
      final path = _activePath;
      if (_leftTree?.byPath[path] != null) {
        _leftTree!.reveal(path);
        _leftSelection = path;
      }
      if (_rightTree?.byPath[path] != null) {
        _rightTree!.reveal(path);
        _rightSelection = path;
      }
    });
  }

  void _setAlignment(SyncAlignment value) {
    if (value == _alignment) return;
    setState(() => _alignment = value);
  }

  Future<void> _browseLocalRoot() async {
    final pair = _currentPair;
    if (pair == null) return;
    final path = await getDirectoryPath(
      initialDirectory: pair.localRoot,
      confirmButtonText: 'Select folder',
    );
    if (path == null || !mounted) return;
    widget.store.upsertPair(
      pair.copyWith(localRoot: p.normalize(path)),
      previousName: pair.name,
    );
  }

  Future<void> _check() async {
    final controller = _controller;
    if (controller == null || controller.busy) return;
    if (!await _ensureSnapshots(controller)) return;
    await controller.check(
      subPath: _activePath.isEmpty ? null : _activePath,
      alignment: _alignment,
    );
    if (!mounted || controller.diffPreview == null) return;
    await showSyncDiffSheet(context, controller);
  }

  Future<void> _run(SyncDirection direction) async {
    final controller = _controller;
    if (controller == null || controller.busy) return;
    // Debug runs are simulated, so they do not need snapshots.
    if (!appDebugMode.value && !await _ensureSnapshots(controller)) return;
    await controller.run(
      direction: direction,
      subPath: _activePath.isEmpty ? null : _activePath,
      alignment: _alignment,
    );
    if (!mounted || !controller.hasConflictReview) return;
    await showConflictReviewDialog(
      context,
      controller,
      controller.lastConflictArchives,
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.store,
      builder: (context, _) {
        if (!widget.store.loaded) {
          return const Center(
            child: FCircularProgress.loader(
              size: FCircularProgressSizeVariant.sm,
            ),
          );
        }
        if (widget.store.error != null) {
          return Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: AppErrorBanner(
                  message: 'Cannot read sync config: ${widget.store.error}',
                ),
              ),
            ),
          );
        }

        final controller = _controller;
        final busy = controller?.busy ?? false;
        final scanning =
            controller?.status == SyncDashboardStatus.scanning ||
            controller?.status == SyncDashboardStatus.loading;
        final canRun = controller != null && !busy;

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _Toolbar(
              hostname: Platform.localHostname,
              devices: widget.store.devices,
              selectedDeviceId: _deviceId,
              pairs: _deviceId == null
                  ? const []
                  : widget.store.config.pairsForDevice(_deviceId!),
              selectedPair: _pairName,
              autoLocate: _autoLocate,
              alignment: _alignment,
              busy: busy,
              running: controller?.status == SyncDashboardStatus.applying,
              canRun: canRun,
              onSelectDevice: _selectDevice,
              onSelectPair: _selectPair,
              onSelectAlignment: _setAlignment,
              onReconnect: controller?.reconnect,
              onToggleAutoLocate: _toggleAutoLocate,
              onRefreshBoth: _refreshBoth,
              onCheck: _check,
              onPull: () => _run(SyncDirection.pull),
              onPush: () => _run(SyncDirection.push),
              onSync: () => _run(SyncDirection.both),
              onStop: (controller?.canStop ?? false) ? controller!.stop : null,
            ),
            if (controller?.errorMessage != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 140),
                  child: SingleChildScrollView(
                    child: AppErrorBanner(
                      message: controller!.errorMessage!,
                      onDismiss: controller.clearError,
                    ),
                  ),
                ),
              ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                child: FResizable(
                  axis: Axis.horizontal,
                  divider: FResizableDivider.dividerWithThumb,
                  children: [
                    FResizableRegion.flex(
                      builder: (context, data, child) => Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: SyncTreePanel(
                          key: const ValueKey<String>('sync.tree.left'),
                          idPrefix: 'left',
                          title: Platform.localHostname.isEmpty
                              ? 'This machine'
                              : Platform.localHostname,
                          subtitle:
                              _currentPair?.localRoot ?? 'Choose a sync pair.',
                          icon: HugeIcons.strokeRoundedComputer,
                          rootLabel: _currentPair?.name ?? 'root',
                          tree: _leftTree,
                          loading: scanning,
                          selectedPath: _leftSelection,
                          onSelect: (node) =>
                              _selectNode(left: true, node: node),
                          onToggle: _toggleNode,
                          onBrowse: _currentPair == null
                              ? null
                              : _browseLocalRoot,
                          onRefresh: controller == null
                              ? null
                              : () => _refreshSide(true),
                        ),
                      ),
                    ),
                    FResizableRegion.flex(
                      builder: (context, data, child) => Padding(
                        padding: const EdgeInsets.only(left: 6),
                        child: SyncTreePanel(
                          key: const ValueKey<String>('sync.tree.right'),
                          idPrefix: 'right',
                          title: _currentDevice?.name ?? 'Peer device',
                          subtitle:
                              controller?.config.remoteUrl ??
                              'Choose a sync pair.',
                          icon: HugeIcons.strokeRoundedCloud,
                          rootLabel: _currentPair?.name ?? 'root',
                          tree: _rightTree,
                          loading: scanning,
                          selectedPath: _rightSelection,
                          onSelect: (node) =>
                              _selectNode(left: false, node: node),
                          onToggle: _toggleNode,
                          onRefresh: controller == null
                              ? null
                              : () => _refreshSide(false),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (controller?.isSyncing ?? false)
              _SyncProgressBar(controller: controller!),
            _ActivityPanel(
              controller: controller,
              expanded: _logExpanded,
              onToggle: () => setState(() => _logExpanded = !_logExpanded),
              onClear: controller?.clearLog,
            ),
          ],
        );
      },
    );
  }
}

class _Toolbar extends StatelessWidget {
  const _Toolbar({
    required this.hostname,
    required this.devices,
    required this.selectedDeviceId,
    required this.pairs,
    required this.selectedPair,
    required this.autoLocate,
    required this.alignment,
    required this.busy,
    required this.running,
    required this.canRun,
    required this.onSelectDevice,
    required this.onSelectPair,
    required this.onSelectAlignment,
    required this.onReconnect,
    required this.onToggleAutoLocate,
    required this.onRefreshBoth,
    required this.onCheck,
    required this.onPull,
    required this.onPush,
    required this.onSync,
    required this.onStop,
  });

  final String hostname;
  final List<SyncDeviceEntry> devices;
  final String? selectedDeviceId;
  final List<SyncPairEntry> pairs;
  final String? selectedPair;
  final bool autoLocate;
  final SyncAlignment alignment;
  final bool busy;
  final bool running;
  final bool canRun;
  final ValueChanged<String> onSelectDevice;
  final ValueChanged<String> onSelectPair;
  final ValueChanged<SyncAlignment> onSelectAlignment;
  final VoidCallback? onReconnect;
  final VoidCallback onToggleAutoLocate;
  final VoidCallback onRefreshBoth;
  final VoidCallback onCheck;
  final VoidCallback onPull;
  final VoidCallback onPush;
  final VoidCallback onSync;
  final VoidCallback? onStop;

  @override
  Widget build(BuildContext context) {
    final theme = FTheme.of(context);

    final machine = Row(
      children: [
        Container(
          width: 30,
          height: 30,
          decoration: BoxDecoration(
            color: theme.colors.primary.withValues(alpha: 0.1),
            borderRadius: theme.style.borderRadius.xs,
          ),
          child: Center(
            child: AppIcon(
              HugeIcons.strokeRoundedComputer,
              size: 16,
              color: theme.colors.primary,
            ),
          ),
        ),
        const SizedBox(width: 9),
        Flexible(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'THIS MACHINE',
                style: theme.typography.body.xs3.copyWith(
                  color: theme.colors.mutedForeground,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 0.9,
                ),
              ),
              Text(
                hostname.isEmpty ? 'This machine' : hostname,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.typography.body.sm.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ],
    );

    final pairSelect = SizedBox(
      width: 190,
      child: AppSelect<String>(
        key: const ValueKey<String>('sync.pair.select'),
        control: FSelectControl<String>.lifted(
          value: selectedPair,
          onChange: (value) {
            if (value != null) onSelectPair(value);
          },
        ),
        items: {for (final pair in pairs) pair.name: pair.name},
        label: const Text('Sync pair'),
        hint: pairs.isEmpty ? 'No pairs' : 'Select a pair',
        enabled: pairs.isNotEmpty,
      ),
    );

    final peerSelect = SizedBox(
      width: 220,
      child: AppSelect<String>(
        key: const ValueKey<String>('sync.device.select'),
        control: FSelectControl<String>.lifted(
          value: devices.any((device) => device.id == selectedDeviceId)
              ? selectedDeviceId
              : null,
          onChange: (value) {
            if (value != null) onSelectDevice(value);
          },
        ),
        items: {for (final device in devices) device.name: device.id},
        label: const Text('Peer device'),
        hint: devices.isEmpty ? 'No devices' : 'Select a device',
        enabled: devices.isNotEmpty,
      ),
    );

    final actions = <Widget>[
      if (running) ...[
        AppButton(
          key: const ValueKey<String>('sync.stop'),
          onPress: onStop,
          variant: FButtonVariant.destructive,
          prefix: AppIcon(
            HugeIcons.strokeRoundedStop,
            size: 14,
            color: theme.colors.errorForeground,
          ),
          child: Text(onStop == null ? 'Stopping...' : 'Stop'),
        ),
        const SizedBox(width: 8),
      ],
      _ToolbarButton(
        key: const ValueKey<String>('sync.check'),
        icon: HugeIcons.strokeRoundedCheckmarkBadge01,
        label: 'Check',
        foreground: alignment == SyncAlignment.base ? null : theme.colors.error,
        onPress: busy ? null : onCheck,
      ),
      const SizedBox(width: 8),
      _ToolbarButton(
        key: const ValueKey<String>('sync.pull'),
        icon: HugeIcons.strokeRoundedArrowLeft01,
        label: 'Pull',
        onPress: canRun && alignment == SyncAlignment.base ? onPull : null,
      ),
      const SizedBox(width: 8),
      _ToolbarButton(
        key: const ValueKey<String>('sync.push'),
        icon: HugeIcons.strokeRoundedArrowRight01,
        label: 'Push',
        onPress: canRun && alignment == SyncAlignment.base ? onPush : null,
      ),
      const SizedBox(width: 8),
      AppButton(
        key: const ValueKey<String>('sync.run'),
        onPress: canRun ? onSync : null,
        // A one-side alignment is destructive, so the action turns solid red.
        style: alignment == SyncAlignment.base
            ? null
            : appDangerButtonStyle(context),
        prefix: AppIcon(
          HugeIcons.strokeRoundedReload,
          size: 14,
          // Match FButton's disabled text color instead of staying full white.
          color: canRun
              ? theme.colors.primaryForeground
              : theme.colors.disable(theme.colors.primaryForeground),
        ),
        child: const Text('Sync'),
      ),
      const SizedBox(width: 8),
      AppButton(
        key: const ValueKey<String>('sync.autoLocate'),
        onPress: onToggleAutoLocate,
        variant: autoLocate ? FButtonVariant.primary : FButtonVariant.outline,
        prefix: AppIcon(
          HugeIcons.strokeRoundedLink01,
          size: 14,
          color: autoLocate ? Colors.white : theme.colors.mutedForeground,
        ),
        child: Text(
          'Auto locate',
          style: TextStyle(
            color: autoLocate ? Colors.white : theme.colors.foreground,
          ),
        ),
      ),
      const SizedBox(width: 8),
      AppButton(
        key: const ValueKey<String>('sync.refreshBoth'),
        onPress: canRun ? onRefreshBoth : null,
        variant: FButtonVariant.outline,
        prefix: AppIcon(HugeIcons.strokeRoundedRefresh, size: 14),
        child: const Text('Refresh'),
      ),
    ];

    return Container(
      padding: const EdgeInsets.fromLTRB(16, 10, 12, 10),
      decoration: BoxDecoration(
        color: theme.colors.card,
        border: Border(bottom: BorderSide(color: theme.colors.border)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(child: machine),
              const SizedBox(width: 12),
              // Pings the peer /health endpoint, then reloads snapshots.
              // The top padding lines the button up with the select triggers.
              Padding(
                padding: const EdgeInsets.only(top: 20),
                child: AppIconButton(
                  key: const ValueKey<String>('sync.reconnect'),
                  onPress: busy ? null : onReconnect,
                  tooltip: 'Reconnect',
                  icon: HugeIcons.strokeRoundedPlugZap,
                  variant: FButtonVariant.outline,
                  iconSize: 15,
                ),
              ),
              const SizedBox(width: 8),
              pairSelect,
              const SizedBox(width: 8),
              peerSelect,
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: LayoutBuilder(
                  builder: (context, constraints) => SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        minWidth: constraints.maxWidth,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        mainAxisAlignment: MainAxisAlignment.start,
                        children: actions,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              SizedBox(
                width: 168,
                child: AppSelect<SyncAlignment>(
                  key: const ValueKey<String>('sync.alignment'),
                  control: FSelectControl<SyncAlignment>.lifted(
                    value: alignment,
                    onChange: (value) {
                      if (value != null) onSelectAlignment(value);
                    },
                  ),
                  items: {
                    for (final option in SyncAlignment.values)
                      option.label: option,
                  },
                  hint: 'Alignment',
                  enabled: !busy,
                  foreground: alignment == SyncAlignment.base
                      ? null
                      : theme.colors.error,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ToolbarButton extends StatelessWidget {
  const _ToolbarButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onPress,
    this.foreground,
  });

  final List<List<dynamic>> icon;
  final String label;
  final VoidCallback? onPress;

  /// Optional text and icon color, used to flag a destructive mode.
  final Color? foreground;

  @override
  Widget build(BuildContext context) {
    return AppButton(
      onPress: onPress,
      variant: FButtonVariant.outline,
      prefix: AppIcon(icon, size: 14, color: foreground),
      child: Text(label, style: TextStyle(color: foreground)),
    );
  }
}

class _SyncProgressBar extends StatelessWidget {
  const _SyncProgressBar({required this.controller});

  final SyncDashboardController controller;

  @override
  Widget build(BuildContext context) {
    final theme = FTheme.of(context);
    final progress = controller.progress;
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      color: theme.colors.background,
      child: progress == null
          ? const FProgress()
          : FDeterminateProgress(
              key: const ValueKey<String>('sync.progress'),
              value: progress,
            ),
    );
  }
}

class _ActivityPanel extends StatelessWidget {
  const _ActivityPanel({
    required this.controller,
    required this.expanded,
    required this.onToggle,
    required this.onClear,
  });

  final SyncDashboardController? controller;
  final bool expanded;
  final VoidCallback onToggle;
  final VoidCallback? onClear;

  @override
  Widget build(BuildContext context) {
    final theme = FTheme.of(context);
    final lines = controller?.log ?? const <String>[];
    return Container(
      decoration: BoxDecoration(
        color: theme.colors.background,
        border: Border(top: BorderSide(color: theme.colors.border)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          FTappable(
            key: const ValueKey<String>('sync.log.toggle'),
            onPress: onToggle,
            builder: (context, variants, _) => ColoredBox(
              color: variants.contains(FTappableVariant.hovered)
                  ? theme.colors.muted.withValues(alpha: 0.6)
                  : Colors.transparent,
              child: SizedBox(
                height: 36,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Row(
                    children: [
                      AppIcon(
                        HugeIcons.strokeRoundedTerminal,
                        size: 15,
                        color: theme.colors.mutedForeground,
                      ),
                      const SizedBox(width: 8),
                      Text(
                        'Activity',
                        style: theme.typography.body.sm.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        '${controller?.logLineCount ?? 0} lines',
                        style: theme.typography.body.xs2.copyWith(
                          color: theme.colors.mutedForeground,
                        ),
                      ),
                      const Spacer(),
                      if (controller?.hasConflictReview == true)
                        AppButton(
                          key: const ValueKey<String>('sync.reviewConflicts'),
                          onPress: () => showConflictReviewDialog(
                            context,
                            controller!,
                            controller!.lastConflictArchives,
                          ),
                          variant: FButtonVariant.ghost,
                          prefix: AppIcon(
                            HugeIcons.strokeRoundedGitCompare,
                            size: 13,
                            color: theme.colors.primary,
                          ),
                          child: Text(
                            'Review conflicts '
                            '(${controller!.lastConflictArchives.length})',
                          ),
                        ),
                      const SizedBox(width: 6),
                      AppIconButton(
                        key: const ValueKey<String>('sync.log.clear'),
                        onPress: onClear,
                        tooltip: 'Clear activity',
                        icon: HugeIcons.strokeRoundedDelete02,
                        iconSize: 15,
                      ),
                      const SizedBox(width: 2),
                      AnimatedRotation(
                        turns: expanded ? 0.5 : 0,
                        duration: const Duration(milliseconds: 160),
                        curve: Curves.easeOutCubic,
                        child: AppIcon(
                          HugeIcons.strokeRoundedArrowUp01,
                          size: 15,
                          color: theme.colors.mutedForeground,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          AnimatedSize(
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeOut,
            alignment: Alignment.topCenter,
            child: expanded
                ? SizedBox(
                    height: 168,
                    child: lines.isEmpty
                        ? Center(
                            child: Text(
                              'No activity yet.',
                              style: theme.typography.body.sm.copyWith(
                                color: theme.colors.mutedForeground,
                              ),
                            ),
                          )
                        : ListView.builder(
                            reverse: true,
                            padding: const EdgeInsets.fromLTRB(16, 2, 16, 10),
                            itemCount: lines.length,
                            itemBuilder: (context, index) {
                              final line = lines[lines.length - 1 - index];
                              return Padding(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 2,
                                ),
                                child: Text(
                                  line,
                                  style: appMonoStyle(
                                    context,
                                    size: 11,
                                    color: line.contains('ERROR')
                                        ? theme.colors.error
                                        : theme.colors.mutedForeground,
                                  ),
                                ),
                              );
                            },
                          ),
                  )
                : const SizedBox.shrink(),
          ),
        ],
      ),
    );
  }
}

class _DialogTitle extends StatelessWidget {
  const _DialogTitle({required this.icon, required this.title});

  final List<List<dynamic>> icon;
  final String title;

  @override
  Widget build(BuildContext context) {
    final theme = FTheme.of(context);
    return Row(
      children: [
        Container(
          width: 32,
          height: 32,
          decoration: BoxDecoration(
            color: theme.colors.primary.withValues(alpha: 0.1),
            borderRadius: theme.style.borderRadius.xs,
          ),
          child: Center(
            child: AppIcon(icon, size: 17, color: theme.colors.primary),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            title,
            style: theme.typography.body.md.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    );
  }
}

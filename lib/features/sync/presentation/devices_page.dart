import 'dart:io';
import 'dart:math' as math;

import 'package:forui/forui.dart';
import 'package:hugeicons/hugeicons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/ui.dart';
import '../../transport/http_transport.dart';
import '../application/sync_client_config.dart';
import '../application/sync_config_store.dart';
import 'device_advanced_dialog.dart';
import 'device_editor_dialog.dart';
import 'pair_editor_dialog.dart';

class DevicesPage extends StatefulWidget {
  const DevicesPage({super.key, required this.store});

  final SyncConfigStore store;

  @override
  State<DevicesPage> createState() => _DevicesPageState();
}

class _DevicesPageState extends State<DevicesPage> {
  Future<void> _openAddDeviceDialog() async {
    final store = widget.store;
    final result = await showDeviceEditorDialog(
      context: context,
      existingNames: store.devices.map((d) => d.name).toSet(),
    );
    if (result == null) return;
    store.addDeviceFromInput(
      name: result.name,
      host: result.host,
      port: result.port,
      hostType: result.hostType,
      token: result.token,
      type: result.platform ?? SyncDeviceType.unknown,
      platform: result.platform,
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.store,
      builder: (context, _) {
        final theme = FTheme.of(context);
        if (!widget.store.loaded) {
          return Center(
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const FCircularProgress.loader(
                  size: FCircularProgressSizeVariant.xs,
                ),
                const SizedBox(width: 10),
                Text(
                  'Loading devices...',
                  style: theme.typography.body.sm.copyWith(
                    color: theme.colors.mutedForeground,
                  ),
                ),
              ],
            ),
          );
        }
        final devices = widget.store.devices;
        return Column(
          children: [
            AppPageHeader(
              title: 'Devices',
              subtitle:
                  'Peer devices are stored as cards below. Online status is '
                  'checked on demand before pairing or syncing.',
              icon: HugeIcons.strokeRoundedComputer,
              actions: [
                AppButton(
                  key: const ValueKey<String>('devices.add'),
                  onPress: _openAddDeviceDialog,
                  variant: FButtonVariant.outline,
                  prefix: AppIcon(HugeIcons.strokeRoundedAdd01, size: 14),
                  child: const Text('Add device'),
                ),
              ],
            ),
            Expanded(
              child: devices.isEmpty
                  ? _EmptyDevices(onAdd: _openAddDeviceDialog)
                  : LayoutBuilder(
                      builder: (context, constraints) {
                        const spacing = 16.0;
                        const minCardWidth = 300.0;
                        const maxCardWidth = 420.0;
                        final available = math.max(
                          0.0,
                          constraints.maxWidth - 40,
                        );
                        final columnCount = math.max(
                          1,
                          ((available + spacing) / (minCardWidth + spacing))
                              .floor(),
                        );
                        var cardWidth =
                            (available - spacing * (columnCount - 1)) /
                            columnCount;
                        if (cardWidth > maxCardWidth) cardWidth = maxCardWidth;

                        return SingleChildScrollView(
                          padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
                          child: _MasonryFlow(
                            crossAxisCount: columnCount,
                            spacing: spacing,
                            cardWidth: cardWidth,
                            children: [
                              for (final device in devices)
                                _DeviceCardSlot(
                                  key: ValueKey<String>(
                                    'devices.card.${device.id}',
                                  ),
                                  store: widget.store,
                                  device: device,
                                  cardWidth: cardWidth,
                                ),
                            ],
                          ),
                        );
                      },
                    ),
            ),
          ],
        );
      },
    );
  }
}

/// A drop target that highlights while another device card is dragged over it.
class _DeviceCardSlot extends StatelessWidget {
  const _DeviceCardSlot({
    super.key,
    required this.store,
    required this.device,
    required this.cardWidth,
  });

  final SyncConfigStore store;
  final SyncDeviceEntry device;
  final double cardWidth;

  @override
  Widget build(BuildContext context) {
    final theme = FTheme.of(context);
    return DragTarget<String>(
      onWillAcceptWithDetails: (details) => details.data != device.id,
      onAcceptWithDetails: (details) =>
          store.moveDevice(details.data, device.id),
      builder: (context, candidates, rejected) {
        final active = candidates.isNotEmpty;
        return AnimatedContainer(
          duration: const Duration(milliseconds: 120),
          decoration: BoxDecoration(
            borderRadius: theme.style.borderRadius.md,
            boxShadow: [
              if (active)
                BoxShadow(
                  color: theme.colors.primary.withValues(alpha: 0.5),
                  blurRadius: 0,
                  spreadRadius: 2,
                ),
            ],
          ),
          child: _DeviceCard(
            store: store,
            device: device,
            cardWidth: cardWidth,
          ),
        );
      },
    );
  }
}

class _DeviceCard extends StatefulWidget {
  const _DeviceCard({
    required this.store,
    required this.device,
    required this.cardWidth,
  });

  final SyncConfigStore store;
  final SyncDeviceEntry device;
  final double cardWidth;

  @override
  State<_DeviceCard> createState() => _DeviceCardState();
}

class _DeviceCardState extends State<_DeviceCard> {
  late final TextEditingController _name;
  late final TextEditingController _address;
  late final FocusNode _nameFocus;
  late final FocusNode _addressFocus;

  bool _testing = false;
  bool? _online;
  String? _testDetail;

  SyncDeviceEntry get _device => widget.device;

  @override
  void initState() {
    super.initState();
    _name = TextEditingController(text: widget.device.name);
    _address = TextEditingController(text: _addressText(widget.device));
    _nameFocus = FocusNode()..addListener(_onNameFocusChanged);
    _addressFocus = FocusNode()..addListener(_onAddressFocusChanged);
  }

  @override
  void didUpdateWidget(covariant _DeviceCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_nameFocus.hasFocus && _name.text != widget.device.name) {
      _name.text = widget.device.name;
    }
    final address = _addressText(widget.device);
    if (!_addressFocus.hasFocus && _address.text != address) {
      _address.text = address;
    }
  }

  @override
  void dispose() {
    _nameFocus.dispose();
    _addressFocus.dispose();
    _name.dispose();
    _address.dispose();
    super.dispose();
  }

  static String _addressText(SyncDeviceEntry device) {
    return '${device.resolvedHost}:${device.port}';
  }

  static List<String> _rememberAddress(List<String> history, String address) {
    final next = [address, ...history.where((item) => item != address)];
    if (next.length > 8) next.removeRange(8, next.length);
    return next;
  }

  void _onNameFocusChanged() {
    if (!_nameFocus.hasFocus) _commitName();
  }

  void _onAddressFocusChanged() {
    if (!_addressFocus.hasFocus) _commitAddress();
  }

  void _commitName() {
    final value = _name.text.trim();
    final device = _latestDevice;
    if (value.isEmpty) {
      _name.text = device.name;
      return;
    }
    if (value == device.name) return;
    widget.store.updateDevice(device.copyWith(name: value));
  }

  void _commitAddress() {
    final raw = _address.text.trim();
    final device = _latestDevice;
    if (raw.isEmpty) {
      _address.text = _addressText(device);
      return;
    }
    final (host, port) = SyncDeviceEntry.parseAddress(raw);
    if (host.isEmpty) {
      _address.text = _addressText(device);
      return;
    }
    final address = '$host:$port';
    if (_address.text != address) _address.text = address;
    if (host == device.host && port == device.port) return;
    setState(() {
      _online = null;
      _testDetail = null;
    });
    _applyAddress(device: device, host: host, port: port);
  }

  void _applyAddress({
    required SyncDeviceEntry device,
    required String host,
    required int port,
    SyncDeviceType? platform,
  }) {
    final address = '$host:$port';
    widget.store.updateDevice(
      device.copyWith(
        host: host,
        port: port,
        type: platform,
        platform: platform,
        addresses: _rememberAddress(device.addresses, address),
      ),
    );
  }

  void _selectAddress(String address) {
    _address.text = address;
    _commitAddress();
  }

  Future<void> _testReachability() async {
    if (_testing) return;
    final (host, port) = SyncDeviceEntry.parseAddress(_address.text);
    if (host.isEmpty) {
      _toast('Enter an address first.');
      return;
    }
    final address = '$host:$port';
    _address.text = address;

    setState(() {
      _testing = true;
      _testDetail = null;
    });
    final transport = HttpTransport(
      baseUrl: 'http://$address',
      token: _latestDevice.token.trim(),
      timeout: const Duration(seconds: 10),
    );
    try {
      final json = await transport.getJson('');
      final mounts = json['mounts'] is List
          ? (json['mounts'] as List).whereType<String>().toList()
          : const <String>[];
      var platform = SyncDeviceType.tryParse(json['platform']);
      if (platform == null && mounts.isNotEmpty) {
        final info = await transport.getJson('/${mounts.first}');
        platform = SyncDeviceType.tryParse(info['platform']);
      }
      if (!mounted) return;
      final detail = [
        'Online',
        if (platform != null) platform.label,
        '${mounts.length} mount${mounts.length == 1 ? '' : 's'}',
      ].join(' · ');
      setState(() {
        _online = true;
        _testDetail = detail;
      });
      _applyAddress(
        device: _latestDevice,
        host: host,
        port: port,
        platform: platform,
      );
      _toast('${_device.name}: $detail');
    } catch (error) {
      if (!mounted) return;
      final detail = error is RemoteException
          ? '${error.statusCode}: ${error.message}'
          : error.toString();
      setState(() {
        _online = false;
        _testDetail = detail;
      });
      _toast('Cannot reach $address: $detail');
    } finally {
      await transport.close();
      if (mounted) setState(() => _testing = false);
    }
  }

  SyncDeviceEntry get _latestDevice {
    for (final device in widget.store.config.devices) {
      if (device.id == _device.id) return device;
    }
    return _device;
  }

  /// Applies pending inline edits before opening another surface, so dialogs
  /// never operate on stale name or address values.
  SyncDeviceEntry _commitInlineEdits() {
    _commitName();
    _commitAddress();
    return _latestDevice;
  }

  Future<void> _openAdvancedSettings() async {
    final device = _commitInlineEdits();
    await showDeviceAdvancedDialog(
      context: context,
      store: widget.store,
      device: device,
    );
  }

  Future<void> _addPair() async {
    final device = _commitInlineEdits();
    final result = await showPairEditorDialog(
      context: context,
      projectRoot: widget.store.projectRoot,
      device: device,
      token: device.token.trim(),
    );
    if (result == null || !mounted) return;
    if (widget.store.config
        .pairsForDevice(device.id)
        .any((pair) => pair.name == result.entry.name)) {
      _toast('A pair named "${result.entry.name}" already exists.');
      return;
    }
    widget.store.upsertPair(result.entry);
  }

  Future<void> _editPair(SyncPairEntry pair) async {
    final device = _commitInlineEdits();
    final result = await showPairEditorDialog(
      context: context,
      projectRoot: widget.store.projectRoot,
      device: device,
      token: device.token.trim(),
      entry: pair,
    );
    if (result == null || !mounted) return;
    if (result.entry.name != pair.name &&
        widget.store.config
            .pairsForDevice(device.id)
            .any((entry) => entry.name == result.entry.name)) {
      _toast('A pair named "${result.entry.name}" already exists.');
      return;
    }
    widget.store.upsertPair(result.entry, previousName: pair.name);
  }

  Future<void> _deletePair(SyncPairEntry pair) async {
    final confirmed = await _confirm(
      context,
      title: 'Delete sync pair?',
      message:
          'Remove "${pair.name}" from this device. Files are not deleted; '
          'only the pair configuration and its state are removed.',
      confirmLabel: 'Delete',
      confirmKey: ValueKey<String>('devices.pair.deleteConfirm.${pair.name}'),
    );
    if (confirmed) {
      widget.store.removePair(_device.id, pair.id);
    }
  }

  void _toast(String message) {
    showFToast(
      context: context,
      title: Text(message),
      duration: const Duration(seconds: 4),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = FTheme.of(context);
    final device = _device;
    final pairs = [...widget.store.config.pairsForDevice(device.id)]
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    final history = [
      for (final address in device.addresses)
        if (address != '${device.resolvedHost}:${device.port}') address,
    ];

    return FCard(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 12, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Container(
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(
                    color: theme.colors.primary.withValues(alpha: 0.1),
                    borderRadius: theme.style.borderRadius.xs,
                  ),
                  child: Center(
                    child: AppIcon(
                      HugeIcons.strokeRoundedComputer,
                      size: 17,
                      color: theme.colors.primary,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: FTextField(
                    key: ValueKey<String>('devices.name.${device.id}'),
                    control: FTextFieldControl.managed(controller: _name),
                    focusNode: _nameFocus,
                    size: appFieldSize,
                    hint: 'Device name',
                    onSubmit: (_) => _commitName(),
                  ),
                ),
                const SizedBox(width: 4),
                _IconAction(
                  key: ValueKey<String>('devices.advanced.${device.id}'),
                  tooltip: 'Advanced settings',
                  icon: HugeIcons.strokeRoundedSettings02,
                  onPress: _openAdvancedSettings,
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                const SizedBox(width: 40),
                Expanded(
                  child: FTextField(
                    key: ValueKey<String>('devices.address.${device.id}'),
                    control: FTextFieldControl.managed(controller: _address),
                    focusNode: _addressFocus,
                    size: appFieldSize,
                    keyboardType: TextInputType.url,
                    hint: 'host:port',
                    onSubmit: (_) => _commitAddress(),
                  ),
                ),
                const SizedBox(width: 2),
                FPopoverMenu(
                  key: ValueKey<String>('devices.address.history.${device.id}'),
                  menu: [
                    FItemGroup(
                      children: [
                        if (history.isEmpty)
                          FItem(
                            title: const Text('No recent addresses'),
                            enabled: false,
                          )
                        else
                          for (final address in history)
                            FItem(
                              title: Text(
                                address,
                                style: appMonoStyle(context, size: 11.5),
                              ),
                              onPress: () => _selectAddress(address),
                            ),
                      ],
                    ),
                  ],
                  builder: (context, controller, child) => AppIconButton(
                    onPress: controller.toggle,
                    tooltip: 'Recent addresses',
                    icon: HugeIcons.strokeRoundedUnfoldMore,
                    iconSize: 15,
                  ),
                ),
                const SizedBox(width: 2),
                _IconAction(
                  key: ValueKey<String>('devices.test.${device.id}'),
                  tooltip: _testDetail ?? 'Test reachability',
                  icon: _testing
                      ? HugeIcons.strokeRoundedLoading03
                      : _online == null
                      ? HugeIcons.strokeRoundedWifi01
                      : _online!
                      ? HugeIcons.strokeRoundedCheckmarkCircle02
                      : HugeIcons.strokeRoundedAlertCircle,
                  color: _online == null
                      ? theme.colors.mutedForeground
                      : _online!
                      ? const Color(0xFF2EA121)
                      : theme.colors.error,
                  onPress: _testing ? null : _testReachability,
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                FBadge(
                  variant: device.isLocal
                      ? FBadgeVariant.primary
                      : FBadgeVariant.secondary,
                  child: Text(device.isLocal ? 'Local' : 'Remote'),
                ),
                const SizedBox(width: 6),
                FBadge(
                  variant: FBadgeVariant.outline,
                  child: Text(_platformLabel(device)),
                ),
                if (_testDetail != null) ...[
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _testDetail!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.typography.body.xs2.copyWith(
                        color: _online == true
                            ? const Color(0xFF2EA121)
                            : theme.colors.error,
                      ),
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 10),
            Container(height: 1, color: theme.colors.border),
            const SizedBox(height: 8),
            if (pairs.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Text(
                  'No pairs yet.',
                  style: theme.typography.body.sm.copyWith(
                    color: theme.colors.mutedForeground,
                  ),
                ),
              )
            else
              for (final pair in pairs)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: _PairRow(
                    key: ValueKey<String>(
                      'devices.pair.${device.id}.${pair.name}',
                    ),
                    deviceId: device.id,
                    pair: pair,
                    onEdit: () => _editPair(pair),
                    onDelete: () => _deletePair(pair),
                  ),
                ),
            Row(
              children: [
                Expanded(
                  child: AppButton(
                    key: ValueKey<String>('devices.pair.add.${device.id}'),
                    onPress: _addPair,
                    variant: FButtonVariant.secondary,
                    prefix: AppIcon(
                      HugeIcons.strokeRoundedAdd01,
                      size: 14,
                      color: theme.colors.foreground,
                    ),
                    child: const Text('Add pair'),
                  ),
                ),
                const SizedBox(width: 8),
                _buildDragHandle(context, theme),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDragHandle(BuildContext context, FThemeData theme) {
    final handle = SizedBox(
      width: 32,
      height: 32,
      child: Center(
        child: AppIcon(
          HugeIcons.strokeRoundedDragDropVertical,
          size: 18,
          color: theme.colors.mutedForeground,
        ),
      ),
    );
    final feedback = Container(
      width: widget.cardWidth,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: theme.colors.card,
        borderRadius: theme.style.borderRadius.sm,
        border: Border.all(color: theme.colors.primary),
        boxShadow: const [
          BoxShadow(
            color: Color(0x33000000),
            blurRadius: 16,
            offset: Offset(0, 6),
          ),
        ],
      ),
      child: DefaultTextStyle(
        style: theme.typography.body.sm.copyWith(
          color: theme.colors.foreground,
          fontWeight: FontWeight.w600,
        ),
        child: Row(
          children: [
            AppIcon(
              HugeIcons.strokeRoundedComputer,
              size: 16,
              color: theme.colors.primary,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                _device.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
      ),
    );

    return FTooltip(
      tipBuilder: (context, _) => const Text('Long press and drag to reorder'),
      child: LongPressDraggable<String>(
        data: _device.id,
        delay: const Duration(milliseconds: 200),
        feedback: feedback,
        childWhenDragging: Opacity(opacity: 0.35, child: handle),
        child: MouseRegion(cursor: SystemMouseCursors.grab, child: handle),
      ),
    );
  }

  static String _platformLabel(SyncDeviceEntry device) {
    if (device.isLocal) {
      final current = SyncDeviceType.tryParse(Platform.operatingSystem);
      return (current ?? SyncDeviceType.unknown).label;
    }
    return (device.platform ?? device.type).label;
  }
}

class _IconAction extends StatelessWidget {
  const _IconAction({
    super.key,
    required this.tooltip,
    required this.icon,
    required this.onPress,
    this.color,
  });

  final String tooltip;
  final List<List<dynamic>> icon;
  final VoidCallback? onPress;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return AppIconButton(
      onPress: onPress,
      tooltip: tooltip,
      icon: icon,
      iconSize: 16,
      color: color,
    );
  }
}

class _PairRow extends StatelessWidget {
  const _PairRow({
    super.key,
    required this.deviceId,
    required this.pair,
    required this.onEdit,
    required this.onDelete,
  });

  final String deviceId;
  final SyncPairEntry pair;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final theme = FTheme.of(context);
    return Container(
      padding: const EdgeInsets.fromLTRB(9, 2, 2, 2),
      decoration: ShapeDecoration(
        color: theme.colors.muted.withValues(alpha: 0.55),
        // Match the Add pair button, which uses the button size's radius.
        shape: RoundedSuperellipseBorder(
          borderRadius: theme.style.borderRadius.md,
        ),
      ),
      child: Row(
        children: [
          AppIcon(
            HugeIcons.strokeRoundedFolder01,
            size: 14,
            color: theme.colors.primary,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              pair.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.typography.body.sm.copyWith(
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          _IconAction(
            key: ValueKey<String>('devices.pair.edit.$deviceId.${pair.name}'),
            tooltip: 'Edit pair',
            icon: HugeIcons.strokeRoundedPencilEdit02,
            onPress: onEdit,
          ),
          _IconAction(
            key: ValueKey<String>('devices.pair.delete.$deviceId.${pair.name}'),
            tooltip: 'Delete pair',
            icon: HugeIcons.strokeRoundedDelete02,
            color: theme.colors.error,
            onPress: onDelete,
          ),
        ],
      ),
    );
  }
}

class _EmptyDevices extends StatelessWidget {
  const _EmptyDevices({required this.onAdd});

  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    return AppEmptyState(
      icon: HugeIcons.strokeRoundedComputer,
      title: 'No peer devices yet',
      message: 'Add a device to describe the peer and the mounts it shares.',
      action: AppButton(
        key: const ValueKey<String>('devices.emptyAdd'),
        onPress: onAdd,
        mainAxisSize: MainAxisSize.min,
        prefix: AppIcon(
          HugeIcons.strokeRoundedAdd01,
          size: 14,
          color: FTheme.of(context).colors.primaryForeground,
        ),
        child: const Text('Add device'),
      ),
    );
  }
}

/// Shows a Forui confirmation dialog.
Future<bool> _confirm(
  BuildContext context, {
  required String title,
  required String message,
  required String confirmLabel,
  Key? confirmKey,
}) async {
  final result = await showFDialog<bool>(
    context: context,
    builder: (context, style, animation) => FDialog(
      builder: (context, style) => Padding(
        padding: const EdgeInsets.all(22),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              title,
              style: FTheme.of(context).typography.body.md
                  .copyWith(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            Text(
              message,
              style: FTheme.of(context).typography.body.sm
                  .copyWith(color: FTheme.of(context).colors.mutedForeground),
            ),
            const SizedBox(height: 20),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                AppButton(
                  onPress: () => Navigator.of(context).pop(false),
                  variant: FButtonVariant.ghost,
                  child: const Text('Cancel'),
                ),
                const SizedBox(width: 8),
                AppButton(
                  key: confirmKey,
                  onPress: () => Navigator.of(context).pop(true),
                  variant: FButtonVariant.destructive,
                  child: Text(confirmLabel),
                ),
              ],
            ),
          ],
        ),
      ),
    ),
  );
  return result == true;
}

/// Zero-dependency masonry (Pinterest-style) layout.
/// Each child is placed at the bottom of the shortest column.
class _MasonryFlow extends StatefulWidget {
  const _MasonryFlow({
    required this.crossAxisCount,
    required this.spacing,
    required this.cardWidth,
    required this.children,
  });

  final int crossAxisCount;
  final double spacing;
  final double cardWidth;
  final List<Widget> children;

  @override
  State<_MasonryFlow> createState() => _MasonryFlowState();
}

class _MasonryFlowState extends State<_MasonryFlow> {
  double _totalHeight = 0;

  @override
  Widget build(BuildContext context) {
    if (widget.children.isEmpty) return const SizedBox.shrink();
    return Flow(
      delegate: _MasonryFlowDelegate(
        crossAxisCount: widget.crossAxisCount,
        spacing: widget.spacing,
        cardWidth: widget.cardWidth,
        cachedHeight: _totalHeight,
        onHeightChanged: (h) {
          if ((h - _totalHeight).abs() <= 0.5) return;
          // The height is measured while painting. Updating state here would
          // schedule a build during paint, so wait for the next frame.
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted || (h - _totalHeight).abs() <= 0.5) return;
            setState(() => _totalHeight = h);
          });
        },
      ),
      children: widget.children,
    );
  }
}

class _MasonryFlowDelegate extends FlowDelegate {
  _MasonryFlowDelegate({
    required this.crossAxisCount,
    required this.spacing,
    required this.cardWidth,
    required this.cachedHeight,
    required this.onHeightChanged,
  });

  final int crossAxisCount;
  final double spacing;
  final double cardWidth;
  final double cachedHeight;
  final ValueChanged<double> onHeightChanged;

  @override
  BoxConstraints getConstraintsForChild(int i, BoxConstraints constraints) {
    return BoxConstraints(
      minWidth: cardWidth,
      maxWidth: cardWidth,
      minHeight: 0,
      maxHeight: double.infinity,
    );
  }

  @override
  Size getSize(BoxConstraints constraints) {
    final totalWidth =
        crossAxisCount * cardWidth + (crossAxisCount - 1) * spacing;
    return Size(totalWidth, cachedHeight);
  }

  @override
  void paintChildren(FlowPaintingContext context) {
    final colTops = List<double>.filled(crossAxisCount, 0.0);

    for (var i = 0; i < context.childCount; i++) {
      final childSize = context.getChildSize(i) ?? Size.zero;

      var shortestCol = 0;
      for (var c = 1; c < crossAxisCount; c++) {
        if (colTops[c] < colTops[shortestCol]) shortestCol = c;
      }

      final x = shortestCol * (cardWidth + spacing);
      final y = colTops[shortestCol];
      context.paintChild(i, transform: Matrix4.translationValues(x, y, 0));
      colTops[shortestCol] += childSize.height + spacing;
    }

    var maxHeight = 0.0;
    for (final top in colTops) {
      if (top > maxHeight) maxHeight = top;
    }
    if (maxHeight > spacing) maxHeight -= spacing;
    onHeightChanged(maxHeight);
  }

  @override
  bool shouldRelayout(covariant _MasonryFlowDelegate oldDelegate) {
    // The size comes from [cachedHeight], which is measured during paint, so a
    // changed height must trigger a layout pass. Otherwise the Flow keeps its
    // initial zero height and cannot be hit tested.
    return crossAxisCount != oldDelegate.crossAxisCount ||
        spacing != oldDelegate.spacing ||
        cardWidth != oldDelegate.cardWidth ||
        cachedHeight != oldDelegate.cachedHeight;
  }

  @override
  bool shouldRepaint(covariant _MasonryFlowDelegate oldDelegate) {
    return crossAxisCount != oldDelegate.crossAxisCount ||
        spacing != oldDelegate.spacing ||
        cardWidth != oldDelegate.cardWidth ||
        cachedHeight != oldDelegate.cachedHeight;
  }
}

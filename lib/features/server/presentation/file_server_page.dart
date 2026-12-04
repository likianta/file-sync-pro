import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:forui/forui.dart';
import 'package:flutter/services.dart';
import 'package:hugeicons/hugeicons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../../../app/ui.dart';
import '../../transport/server/file_server_config.dart';
import 'file_server_controller.dart';

class FileServerPage extends StatefulWidget {
  const FileServerPage({
    super.key,
    required this.configPath,
    required this.projectRoot,
  });

  final String configPath;

  final String projectRoot;

  @override
  State<FileServerPage> createState() => _FileServerPageState();
}

class _FileServerPageState extends State<FileServerPage> {
  late final FileServerController _controller;
  final TextEditingController _tokenController = TextEditingController();
  final TextEditingController _portController = TextEditingController();
  final TextEditingController _ipController = TextEditingController();
  bool _showDraftMount = false;
  bool _obscureToken = true;
  String? _loadError;

  @override
  void initState() {
    super.initState();
    _controller = FileServerController(
      configPath: widget.configPath,
      projectRoot: widget.projectRoot,
    );
    _load();
  }

  Future<void> _load() async {
    try {
      await _controller.load();
      _tokenController.text = _controller.config.token;
      _portController.text = _controller.config.port.toString();
      _ipController.text = _controller.selectedIp ?? '';
    } catch (error) {
      if (mounted) {
        setState(() => _loadError = error.toString());
      }
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    _tokenController.dispose();
    _portController.dispose();
    _ipController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final theme = FTheme.of(context);
        if (_loadError != null) {
          return Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: AppErrorBanner(
                  message: 'Cannot read server config: $_loadError',
                ),
              ),
            ),
          );
        }
        if (!_controller.loaded) {
          return Center(
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const FCircularProgress.loader(
                  size: FCircularProgressSizeVariant.xs,
                ),
                const SizedBox(width: 10),
                Text(
                  'Loading settings...',
                  style: theme.typography.body.sm.copyWith(
                    color: theme.colors.mutedForeground,
                  ),
                ),
              ],
            ),
          );
        }
        return Column(
          children: [
            _buildHeader(context),
            Expanded(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1080),
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _buildConnectionCard(context),
                        if (_controller.errorMessage != null) ...[
                          const SizedBox(height: 12),
                          AppErrorBanner(
                            message:
                                'File server error: '
                                '${_controller.errorMessage}',
                            onDismiss: _controller.clearError,
                          ),
                        ],
                        const SizedBox(height: 14),
                        _buildMountsCard(context),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildHeader(BuildContext context) {
    final theme = FTheme.of(context);
    final running = _controller.status == FileServerStatus.running;
    final color = _controller.status == FileServerStatus.error
        ? theme.colors.error
        : running
        ? const Color(0xFF2EA121)
        : theme.colors.mutedForeground;

    return AppPageHeader(
      title: 'File server',
      subtitle: 'Share folders with other devices over HTTP on the LAN.',
      icon: HugeIcons.strokeRoundedServerStack01,
      actions: [
        Container(
          width: 7,
          height: 7,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 7),
        Padding(
          padding: const EdgeInsets.only(right: 12),
          child: Text(
            _controller.statusLabel,
            style: theme.typography.body.sm.copyWith(
              color: color,
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
        FButton(
          key: const ValueKey<String>('server.run'),
          onPress: _controller.isRunning ? _controller.stop : _controller.start,
          variant: _controller.isRunning
              ? FButtonVariant.destructive
              : FButtonVariant.primary,
          prefix: AppIcon(
            _controller.isRunning
                ? HugeIcons.strokeRoundedStop
                : HugeIcons.strokeRoundedPlay,
            size: 14,
            color: _controller.isRunning
                ? theme.colors.errorForeground
                : theme.colors.primaryForeground,
          ),
          child: Text(
            _controller.isRunning ? 'Stop server' : 'Run file server',
          ),
        ),
      ],
    );
  }

  Widget _buildConnectionCard(BuildContext context) {
    final theme = FTheme.of(context);
    final addresses = _controller.addresses;
    final selected = addresses.contains(_controller.selectedIp)
        ? _controller.selectedIp
        : null;

    return AppSection(
      title: 'Connection',
      subtitle: 'Bind address and the token every client must send.',
      contentPadding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: FTextField(
                  key: const ValueKey<String>('server.token'),
                  control: FTextFieldControl.managed(
                    controller: _tokenController,
                    onChange: (value) => _controller.updateToken(value.text),
                  ),
                  enabled: !_controller.isRunning,
                  obscureText: _obscureToken,
                  label: const Text('Input token'),
                  description: const Text(
                    'Clients must use the same token. It is required before '
                    'the server starts.',
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: FTooltip(
                  tipBuilder: (context, _) =>
                      Text(_obscureToken ? 'Show token' : 'Hide token'),
                  child: FButton.icon(
                    onPress: () =>
                        setState(() => _obscureToken = !_obscureToken),
                    variant: FButtonVariant.ghost,
                    size: FButtonSizeVariant.sm,
                    child: AppIcon(
                      _obscureToken
                          ? HugeIcons.strokeRoundedView
                          : HugeIcons.strokeRoundedViewOff,
                      size: 15,
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                flex: 3,
                child: FSelect<String>(
                  control: FSelectControl<String>.lifted(
                    value: selected,
                    onChange: (value) {
                      if (value == null) return;
                      _controller.selectAddress(value);
                      _ipController.text = value;
                    },
                  ),
                  items: {for (final address in addresses) address: address},
                  enabled: !_controller.isRunning,
                  label: const Text('Local IPv4'),
                  hint: 'No IPv4 address found',
                  description: const Text(
                    'Shown for reference; binding uses 0.0.0.0.',
                  ),
                  size: FTextFieldSizeVariant.sm,
                ),
              ),
              const SizedBox(width: 12),
              SizedBox(
                width: 120,
                child: FTextField(
                  key: const ValueKey<String>('server.port'),
                  control: FTextFieldControl.managed(
                    controller: _portController,
                    onChange: (value) {
                      final port = int.tryParse(value.text);
                      if (port != null && port > 0 && port < 65536) {
                        _controller.updatePort(port);
                      }
                    },
                  ),
                  enabled: !_controller.isRunning,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  label: const Text('Port'),
                  size: FTextFieldSizeVariant.sm,
                ),
              ),
              const SizedBox(width: 12),
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: FButton(
                  key: const ValueKey<String>('server.refreshIp'),
                  onPress: _controller.isRunning
                      ? null
                      : () async {
                          await _controller.refreshAddresses();
                          _ipController.text = _controller.selectedIp ?? '';
                        },
                  variant: FButtonVariant.outline,
                  prefix: AppIcon(HugeIcons.strokeRoundedRefresh, size: 14),
                  child: const Text('Refresh IP'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            'The server listens on 0.0.0.0:${_controller.config.port}. '
            'Expose this port with your own frp/tunnel. Do not expose it '
            'without a token.',
            style: theme.typography.body.sm.copyWith(
              color: theme.colors.mutedForeground,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMountsCard(BuildContext context) {
    final theme = FTheme.of(context);
    return AppSection(
      title: 'Shared folders',
      subtitle: 'Each folder is exposed as a named mount.',
      actions: [
        FButton(
          key: const ValueKey<String>('server.sortMounts'),
          onPress: _controller.config.mounts.length > 1 ? _sortMounts : null,
          variant: FButtonVariant.ghost,
          size: FButtonSizeVariant.sm,
          prefix: AppIcon(HugeIcons.strokeRoundedSortingAZ01, size: 14),
          child: const Text('Sort by name'),
        ),
        const SizedBox(width: 4),
        FButton(
          key: const ValueKey<String>('server.addMount'),
          onPress: _controller.isRunning || _showDraftMount
              ? null
              : _startDraftMount,
          variant: FButtonVariant.outline,
          prefix: AppIcon(HugeIcons.strokeRoundedAdd01, size: 14),
          child: const Text('Add folder'),
        ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_controller.config.mounts.isEmpty && !_showDraftMount)
            Padding(
              padding: const EdgeInsets.all(28),
              child: Center(
                child: Text(
                  'No folders yet. Click "Add folder" to share one.',
                  style: theme.typography.body.sm.copyWith(
                    color: theme.colors.mutedForeground,
                  ),
                ),
              ),
            )
          else
            Column(
              children: [
                for (
                  var index = 0;
                  index < _controller.config.mounts.length;
                  index++
                )
                  _MountRow(
                    key: ValueKey<String>(
                      'server.mount.row.'
                      '${_controller.config.mounts[index].name}',
                    ),
                    index: index,
                    mount: _controller.config.mounts[index],
                    enabled: !_controller.isRunning,
                    onRename: (name) => _renameMount(index, name),
                    onChangePath: (path) => _changeMountPath(index, path),
                    onBrowse: () => _browseMount(index),
                    onDelete: () => _controller.removeMount(index),
                  ),
                if (_showDraftMount)
                  _NewMountRow(
                    key: const ValueKey<String>('server.mount.newRow'),
                    enabled: !_controller.isRunning,
                    onCreate: _createMount,
                    onCancel: () => setState(() => _showDraftMount = false),
                    pickFolder: _pickFolder,
                  ),
              ],
            ),
        ],
      ),
    );
  }

  void _startDraftMount() {
    setState(() => _showDraftMount = true);
  }

  Future<void> _sortMounts() async {
    await _controller.sortMountsByName();
  }

  Future<String?> _renameMount(int index, String name) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return 'Name is required.';
    final mounts = _controller.config.mounts;
    if (index < 0 || index >= mounts.length) return null;
    if (mounts[index].name == trimmed) return null;
    if (mounts.any((mount) => mount.name == trimmed)) {
      return 'This name is already used.';
    }
    await _controller.renameMount(index, trimmed);
    return null;
  }

  Future<String?> _changeMountPath(int index, String path) async {
    final normalized = _normalizeFolderPath(path);
    if (normalized.isEmpty) return 'Choose a folder.';
    final problem = await _folderPathProblem(normalized);
    if (problem != null) return problem;
    final mounts = _controller.config.mounts;
    if (index < 0 || index >= mounts.length) return null;
    if (mounts[index].path == normalized) return null;
    await _controller.updateMountPath(index, normalized);
    return null;
  }

  Future<String?> _createMount(String name, String path) async {
    final normalized = _normalizeFolderPath(path);
    final problem = await _folderPathProblem(normalized);
    if (problem != null) return problem;
    final error = await _controller.addMount(name: name, path: normalized);
    if (error != null) return error;
    if (mounted) setState(() => _showDraftMount = false);
    return null;
  }

  Future<void> _browseMount(int index) async {
    final current = _controller.config.mounts[index].path;
    final path = await _pickFolder(current);
    if (path == null) return;
    await _controller.updateMountPath(index, path);
  }

  Future<String?> _pickFolder(String current) async {
    final initial = current.isNotEmpty && Directory(current).existsSync()
        ? current
        : widget.projectRoot;
    final path = await getDirectoryPath(
      initialDirectory: initial,
      confirmButtonText: 'Select folder',
    );
    return path == null ? null : _normalizeFolderPath(path);
  }
}

/// Normalizes a user-typed folder path to forward slashes.
String _normalizeFolderPath(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return '';
  return p.normalize(trimmed).replaceAll(r'\', '/');
}

/// Returns a message when [path] is not an existing folder.
Future<String?> _folderPathProblem(String path) async {
  if (path.isEmpty) return 'Choose a folder.';
  final type = await FileSystemEntity.type(path);
  return switch (type) {
    FileSystemEntityType.notFound => 'Folder not found.',
    FileSystemEntityType.file => 'This is a file, not a folder.',
    _ => null,
  };
}

/// One created shared folder: both fields stay editable in place.
class _MountRow extends StatefulWidget {
  const _MountRow({
    super.key,
    required this.index,
    required this.mount,
    required this.enabled,
    required this.onRename,
    required this.onChangePath,
    required this.onBrowse,
    required this.onDelete,
  });

  final int index;
  final FileServerMountConfig mount;
  final bool enabled;
  final Future<String?> Function(String name) onRename;
  final Future<String?> Function(String path) onChangePath;
  final Future<void> Function() onBrowse;
  final VoidCallback onDelete;

  @override
  State<_MountRow> createState() => _MountRowState();
}

class _MountRowState extends State<_MountRow> {
  late final TextEditingController _name;
  late final TextEditingController _path;
  late final FocusNode _nameFocus;
  late final FocusNode _pathFocus;
  String? _error;
  bool _committing = false;

  @override
  void initState() {
    super.initState();
    _name = TextEditingController(text: widget.mount.name);
    _path = TextEditingController(text: widget.mount.path);
    _nameFocus = FocusNode()..addListener(_handleFocusChange);
    _pathFocus = FocusNode()..addListener(_handleFocusChange);
  }

  @override
  void dispose() {
    _name.dispose();
    _path.dispose();
    _nameFocus.dispose();
    _pathFocus.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant _MountRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_nameFocus.hasFocus && _name.text != widget.mount.name) {
      _name.text = widget.mount.name;
    }
    if (!_pathFocus.hasFocus && _path.text != widget.mount.path) {
      _path.text = widget.mount.path;
    }
  }

  void _handleFocusChange() {
    if (!_nameFocus.hasFocus && !_pathFocus.hasFocus) {
      _commit();
    }
  }

  Future<void> _commit() async {
    if (_committing || !widget.enabled) return;
    final name = _name.text.trim();
    final path = _normalizeFolderPath(_path.text);
    if (name == widget.mount.name && path == widget.mount.path) {
      if (_error != null && mounted) setState(() => _error = null);
      return;
    }

    _committing = true;
    try {
      var error = name == widget.mount.name
          ? null
          : await widget.onRename(name);
      if (error == null && path != widget.mount.path) {
        error = await widget.onChangePath(path);
      }
      if (!mounted) return;
      if (error == null) {
        _name.text = name;
        _path.text = path;
      }
      setState(() => _error = error);
    } finally {
      _committing = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = FTheme.of(context);
    return Container(
      key: ValueKey<String>('server.mount.${widget.index}'),
      padding: const EdgeInsets.fromLTRB(16, 10, 8, 10),
      decoration: BoxDecoration(
        border: Border(
          top: widget.index == 0
              ? BorderSide.none
              : BorderSide(color: theme.colors.border),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: FTextField(
                        key: ValueKey<String>(
                          'server.mount.name.${widget.index}',
                        ),
                        control: FTextFieldControl.managed(controller: _name),
                        focusNode: _nameFocus,
                        enabled: widget.enabled,
                        size: FTextFieldSizeVariant.sm,
                        hint: 'Folder name',
                        onSubmit: (_) => _commit(),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      flex: 2,
                      child: FTextField(
                        key: ValueKey<String>(
                          'server.mount.path.${widget.index}',
                        ),
                        control: FTextFieldControl.managed(controller: _path),
                        focusNode: _pathFocus,
                        enabled: widget.enabled,
                        size: FTextFieldSizeVariant.sm,
                        hint: '/path/to/folder',
                        onSubmit: (_) => _commit(),
                      ),
                    ),
                  ],
                ),
                if (_error != null) ...[
                  const SizedBox(height: 6),
                  Text(
                    _error!,
                    style: theme.typography.body.xs2.copyWith(
                      color: theme.colors.error,
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 4),
          _MountAction(
            key: ValueKey<String>('server.mount.browse.${widget.index}'),
            tooltip: 'Browse',
            icon: HugeIcons.strokeRoundedFolderOpen,
            onPress: widget.enabled ? widget.onBrowse : null,
          ),
          _MountAction(
            key: ValueKey<String>('server.mount.delete.${widget.index}'),
            tooltip: 'Remove',
            icon: HugeIcons.strokeRoundedDelete02,
            color: theme.colors.error,
            onPress: widget.enabled ? widget.onDelete : null,
          ),
        ],
      ),
    );
  }
}

/// Draft row shown after "Add folder". The path field starts focused and the
/// name follows the folder name until the user edits it.
class _NewMountRow extends StatefulWidget {
  const _NewMountRow({
    super.key,
    required this.enabled,
    required this.onCreate,
    required this.onCancel,
    required this.pickFolder,
  });

  final bool enabled;
  final Future<String?> Function(String name, String path) onCreate;
  final VoidCallback onCancel;
  final Future<String?> Function(String currentPath) pickFolder;

  @override
  State<_NewMountRow> createState() => _NewMountRowState();
}

class _NewMountRowState extends State<_NewMountRow> {
  final TextEditingController _name = TextEditingController();
  final TextEditingController _path = TextEditingController();
  final FocusNode _nameFocus = FocusNode();
  final FocusNode _pathFocus = FocusNode();
  bool _nameTouched = false;
  bool _submitting = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _pathFocus.requestFocus();
    });
  }

  @override
  void dispose() {
    _name.dispose();
    _path.dispose();
    _nameFocus.dispose();
    _pathFocus.dispose();
    super.dispose();
  }

  void _syncNameFromPath(String rawPath) {
    if (_nameTouched) return;
    final normalized = _normalizeFolderPath(rawPath);
    if (normalized.isEmpty) return;
    final name = p.basename(normalized);
    if (name.isEmpty) return;
    _name.text = name;
  }

  Future<void> _browse() async {
    final picked = await widget.pickFolder(_path.text.trim());
    if (picked == null || !mounted) return;
    setState(() => _path.text = picked);
    _syncNameFromPath(picked);
  }

  Future<void> _submit() async {
    if (!widget.enabled || _submitting) return;

    final path = _normalizeFolderPath(_path.text);
    if (path.isEmpty) {
      setState(() => _error = 'Choose a folder first.');
      _pathFocus.requestFocus();
      return;
    }
    final problem = await _folderPathProblem(path);
    if (!mounted) return;
    if (problem != null) {
      setState(() => _error = problem);
      _pathFocus.requestFocus();
      return;
    }

    var name = _name.text.trim();
    if (name.isEmpty) {
      name = 'Untitled';
      _name.text = name;
    }

    setState(() {
      _submitting = true;
      _error = null;
      _path.text = path;
    });
    final error = await widget.onCreate(name, path);
    if (!mounted || error == null) return;
    setState(() {
      _submitting = false;
      _error = error;
    });
    _nameFocus.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final theme = FTheme.of(context);
    final editable = widget.enabled && !_submitting;
    return Container(
      key: const ValueKey<String>('server.mount.new'),
      padding: const EdgeInsets.fromLTRB(16, 10, 8, 10),
      decoration: BoxDecoration(
        color: theme.colors.primary.withValues(alpha: 0.04),
        border: Border(top: BorderSide(color: theme.colors.border)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                FTextField(
                  key: const ValueKey<String>('server.mount.new.name'),
                  control: FTextFieldControl.managed(
                    controller: _name,
                    onChange: (_) => _nameTouched = true,
                  ),
                  focusNode: _nameFocus,
                  enabled: editable,
                  size: FTextFieldSizeVariant.sm,
                  hint: 'Folder name',
                  description: const Text('Auto-filled from the folder path'),
                  onSubmit: (_) => _pathFocus.requestFocus(),
                ),
                const SizedBox(height: 6),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: FTextField(
                        key: const ValueKey<String>('server.mount.new.path'),
                        control: FTextFieldControl.managed(controller: _path),
                        focusNode: _pathFocus,
                        enabled: editable,
                        size: FTextFieldSizeVariant.sm,
                        hint: '/path/to/folder',
                        description: const Text(
                          'Press Enter to add; a file path is rejected',
                        ),
                        onSubmit: (_) => _submit(),
                      ),
                    ),
                    const SizedBox(width: 4),
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: _MountAction(
                        key: const ValueKey<String>('server.mount.new.browse'),
                        tooltip: 'Browse',
                        icon: HugeIcons.strokeRoundedFolderOpen,
                        onPress: editable ? _browse : null,
                      ),
                    ),
                  ],
                ),
                if (_error != null) ...[
                  const SizedBox(height: 6),
                  Text(
                    _error!,
                    style: theme.typography.body.xs2.copyWith(
                      color: theme.colors.error,
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 4),
          _MountAction(
            key: const ValueKey<String>('server.mount.new.cancel'),
            tooltip: 'Cancel',
            icon: HugeIcons.strokeRoundedCancel01,
            onPress: _submitting ? null : widget.onCancel,
          ),
        ],
      ),
    );
  }
}

class _MountAction extends StatelessWidget {
  const _MountAction({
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
    return FTooltip(
      tipBuilder: (context, _) => Text(tooltip),
      child: FButton.icon(
        onPress: onPress,
        variant: FButtonVariant.ghost,
        size: FButtonSizeVariant.xs,
        child: AppIcon(icon, size: 15, color: color),
      ),
    );
  }
}

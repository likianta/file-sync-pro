import 'package:file_selector/file_selector.dart';
import 'package:forui/forui.dart';
import 'package:hugeicons/hugeicons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../../../app/ui.dart';
import '../../transport/http_transport.dart';
import '../application/pair_ignores.dart';
import '../application/sync_client_config.dart';

final class PairEditorResult {
  const PairEditorResult({required this.entry});

  final SyncPairEntry entry;
}

Future<PairEditorResult?> showPairEditorDialog({
  required BuildContext context,
  required String projectRoot,
  required SyncDeviceEntry device,
  required String token,
  SyncPairEntry? entry,
}) {
  return showFDialog<PairEditorResult>(
    context: context,
    barrierDismissible: false,
    builder: (context, style, animation) => FDialog(
      constraints: const BoxConstraints(
        minWidth: 320,
        maxWidth: 680,
        maxHeight: 760,
      ),
      builder: (context, style) => _PairEditorDialog(
        projectRoot: projectRoot,
        device: device,
        token: token,
        entry: entry,
      ),
    ),
  );
}

/// A folder the peer exposes as a mount.
final class _PeerNode {
  const _PeerNode({required this.root, required this.label});

  final String root;
  final String label;
}

class _PairEditorDialog extends StatefulWidget {
  const _PairEditorDialog({
    required this.projectRoot,
    required this.device,
    required this.token,
    this.entry,
  });

  final String projectRoot;
  final SyncDeviceEntry device;
  final String token;
  final SyncPairEntry? entry;

  @override
  State<_PairEditorDialog> createState() => _PairEditorDialogState();
}

class _PairEditorDialogState extends State<_PairEditorDialog> {
  final TextEditingController _name = TextEditingController();
  final TextEditingController _localRoot = TextEditingController();
  final TextEditingController _remoteMount = TextEditingController();
  final TextEditingController _remoteSubfolder = TextEditingController();
  final TextEditingController _ignores = TextEditingController();
  final FocusNode _localRootFocus = FocusNode();
  final FocusNode _subfolderFocus = FocusNode();

  List<String> _mounts = const [];
  bool _loadingMounts = false;
  String? _mountError;

  /// Remote mount of the selected peer folder, e.g. `/pictures`.
  String _selectedRoot = '';
  bool _nameTouched = false;

  bool _remoteSplitApplied = false;
  bool _checkingSubfolder = false;
  bool? _subfolderExists;
  String? _subfolderError;

  bool _loadingIgnores = false;
  bool _saving = false;
  String? _ignoresWarning;
  String? _saveError;
  IgnoresForm _ignoresForm = IgnoresForm.builtinList;
  IgnoresSource? _ignoresSource;
  String _loadedIgnoresText = '';
  int _ignoresRequest = 0;
  bool _disposed = false;

  @override
  void initState() {
    super.initState();
    final entry = widget.entry;
    if (entry != null) {
      _name.text = entry.name;
      _localRoot.text = entry.localRoot;
      _selectedRoot = entry.remoteRoot;
      _remoteMount.text = entry.remoteRoot;
      _nameTouched = true;
    } else {
      final defaultLocal = p.normalize(
        p.join(widget.projectRoot, '..', 'photolens'),
      );
      _localRoot.text = defaultLocal;
      _name.text = p.basename(defaultLocal);
    }
    _localRootFocus.addListener(() {
      if (!_localRootFocus.hasFocus) {
        _loadIgnores();
      }
    });
    _subfolderFocus.addListener(() {
      if (!_subfolderFocus.hasFocus) {
        _normalizeSubfolder();
        _loadIgnores();
      }
    });
    _fetchMounts();
    _loadIgnores();
  }

  @override
  void dispose() {
    _disposed = true;
    _name.dispose();
    _localRoot.dispose();
    _remoteMount.dispose();
    _remoteSubfolder.dispose();
    _ignores.dispose();
    _localRootFocus.dispose();
    _subfolderFocus.dispose();
    super.dispose();
  }

  Future<void> _fetchMounts() async {
    setState(() {
      _loadingMounts = true;
      _mountError = null;
    });
    final transport = HttpTransport(
      baseUrl: widget.device.baseUrl,
      token: widget.token,
      timeout: const Duration(seconds: 20),
    );
    try {
      final json = await transport.getJson('');
      final mounts = json['mounts'];
      if (!mounted) return;
      final names = mounts is List
          ? mounts.whereType<String>().toList(growable: false)
          : const <String>[];
      setState(() {
        _mounts = names;
        if (!_remoteSplitApplied && widget.entry != null) {
          _remoteSplitApplied = true;
          final mount = _mountFor(_selectedRoot, names);
          if (mount != null) {
            _remoteSubfolder.text = _subfolderOf(_selectedRoot, mount);
            _selectedRoot = mount;
            _remoteMount.text = mount;
          }
        }
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _mountError = error.toString());
    } finally {
      await transport.close();
      if (mounted) {
        setState(() => _loadingMounts = false);
      }
    }
  }

  /// Peer folders plus the current remote root when the peer no longer
  /// advertises it (an old pair may point at a subfolder).
  List<_PeerNode> get _peerNodes {
    final nodes = <_PeerNode>[
      for (final mount in _mounts) _PeerNode(root: '/$mount', label: mount),
    ];
    if (_selectedRoot.isNotEmpty &&
        !nodes.any((node) => node.root == _selectedRoot)) {
      nodes.insert(
        0,
        _PeerNode(root: _selectedRoot, label: _selectedRoot.substring(1)),
      );
    }
    return nodes;
  }

  static String? _mountFor(String remoteRoot, List<String> mounts) {
    String? best;
    for (final mount in mounts) {
      final root = '/$mount';
      if (remoteRoot == root || remoteRoot.startsWith('$root/')) {
        if (best == null || root.length > best.length) best = root;
      }
    }
    return best;
  }

  static String _subfolderOf(String remoteRoot, String mountRoot) {
    if (remoteRoot.length <= mountRoot.length) return '';
    return remoteRoot.substring(mountRoot.length + 1);
  }

  String get _subfolderNormalized {
    final value = _remoteSubfolder.text
        .trim()
        .replaceAll(r'\', '/')
        .replaceAll(RegExp(r'^/+'), '')
        .replaceAll(RegExp(r'/+$'), '');
    return value
        .split('/')
        .where((segment) => segment.isNotEmpty && segment != '.')
        .join('/');
  }

  String get _effectiveRemoteRoot {
    if (_selectedRoot.isEmpty) return '';
    final subfolder = _subfolderNormalized;
    return subfolder.isEmpty ? _selectedRoot : '$_selectedRoot/$subfolder';
  }

  void _normalizeSubfolder() {
    final normalized = _subfolderNormalized;
    if (_remoteSubfolder.text == normalized) return;
    setState(() => _remoteSubfolder.text = normalized);
  }

  Future<void> _checkSubfolder() async {
    final subfolder = _subfolderNormalized;
    if (_selectedRoot.isEmpty || subfolder.isEmpty || _checkingSubfolder) {
      return;
    }
    setState(() {
      _checkingSubfolder = true;
      _subfolderExists = null;
      _subfolderError = null;
    });
    final transport = HttpTransport(
      baseUrl: widget.device.baseUrl,
      token: widget.token,
      timeout: const Duration(seconds: 15),
    );
    try {
      final json = await transport.getJson(
        '$_selectedRoot/stat',
        query: {'path': subfolder},
      );
      if (!mounted) return;
      final exists = json['kind'] == 'dir';
      setState(() {
        _subfolderExists = exists;
        _subfolderError = exists
            ? null
            : 'The remote subfolder does not exist or is not a directory.';
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _subfolderExists = false;
        _subfolderError = error is RemoteException && error.statusCode == 404
            ? 'The remote subfolder was not found.'
            : error is RemoteException
            ? '${error.statusCode}: ${error.message}'
            : error.toString();
      });
    } finally {
      await transport.close();
      if (mounted) setState(() => _checkingSubfolder = false);
    }
  }

  void _selectNode(_PeerNode node) {
    if (_selectedRoot == node.root) return;
    final label = p.posix.basename(node.root);
    setState(() {
      _selectedRoot = node.root;
      _remoteMount.text = node.root;
      _remoteSubfolder.clear();
      _subfolderExists = null;
      _subfolderError = null;
      if (!_nameTouched || _name.text.trim().isEmpty) {
        _name.text = label;
      }
    });
    _loadIgnores();
  }

  Future<void> _browseLocalRoot() async {
    final path = await getDirectoryPath(
      initialDirectory: _localRoot.text.isEmpty
          ? widget.projectRoot
          : _localRoot.text,
      confirmButtonText: 'Select folder',
    );
    if (path == null) return;
    setState(() {
      _localRoot.text = path;
      if (!_nameTouched && _name.text.trim().isEmpty) {
        _name.text = p.basename(path);
      }
    });
    _loadIgnores();
  }

  /// Loads the ignore rules for the selected folder.
  ///
  /// Reloads are skipped once the editor has unsaved edits, so switching
  /// folders never discards typed patterns.
  Future<void> _loadIgnores() async {
    final localRoot = _localRoot.text.trim();
    if (localRoot.isEmpty) return;
    if (!_ignoresUnchanged) return;
    final request = ++_ignoresRequest;
    setState(() {
      _loadingIgnores = true;
      _ignoresWarning = null;
    });
    final remoteRoot = _effectiveRemoteRoot;
    final store = PairIgnoresStore(
      localRoot: p.normalize(localRoot),
      remoteUrl: remoteRoot.isEmpty
          ? ''
          : '${widget.device.baseUrl}$remoteRoot',
      token: widget.token,
      pairName: _name.text.trim().isEmpty ? 'pair' : _name.text.trim(),
    );
    final result = await store.load();
    if (_disposed || !mounted || request != _ignoresRequest) return;
    setState(() {
      _loadingIgnores = false;
      _ignoresForm = result.form;
      _ignoresSource = result.source;
      _loadedIgnoresText = result.text;
      _ignores.text = result.text;
      _ignoresWarning = result.warning;
    });
  }

  static String _normalizedList(String text) {
    return text
        .split('\n')
        .map((line) => line.trim())
        .where((line) => line.isNotEmpty)
        .join('\n');
  }

  static String _trimTrailingNewline(String text) {
    return text.endsWith('\n') ? text.substring(0, text.length - 1) : text;
  }

  bool get _ignoresUnchanged {
    if (_ignoresForm == IgnoresForm.gitignore) {
      return _trimTrailingNewline(_ignores.text) ==
          _trimTrailingNewline(_loadedIgnoresText);
    }
    return _normalizedList(_ignores.text) ==
        _normalizedList(_loadedIgnoresText);
  }

  /// Writes the current editor content in the opposite storage form and keeps
  /// the dialog open so the badges and hints update in place.
  Future<void> _saveAsOtherForm() async {
    if (!_canSave || _saving || _loadingIgnores) return;
    final target = _ignoresForm == IgnoresForm.gitignore
        ? IgnoresForm.builtinList
        : IgnoresForm.gitignore;
    final entry = _buildEntry();

    setState(() {
      _saving = true;
      _saveError = null;
    });
    try {
      await PairIgnoresStore(
        localRoot: entry.localRoot,
        remoteUrl: entry.remoteUrlFor(widget.device),
        token: widget.token,
        pairName: entry.name,
      ).save(form: target, text: _ignores.text);
      if (!mounted) return;
      setState(() {
        _saving = false;
        _ignoresForm = target;
        _loadedIgnoresText = target == IgnoresForm.gitignore
            ? (_ignores.text.isEmpty || _ignores.text.endsWith('\n')
                  ? _ignores.text
                  : '${_ignores.text}\n')
            : _normalizedList(_ignores.text);
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _saveError = error.toString();
      });
    }
  }

  SyncPairEntry _buildEntry() {
    return SyncPairEntry(
      id: widget.entry?.id ?? SyncClientConfig.newPairId(),
      name: _name.text.trim(),
      deviceId: widget.device.id,
      localRoot: p.normalize(_localRoot.text.trim()),
      remoteRoot: _effectiveRemoteRoot,
    );
  }

  Future<void> _save() async {
    if (!_canSave || _saving) return;
    final entry = _buildEntry();

    if (_ignoresUnchanged) {
      Navigator.of(context).pop(PairEditorResult(entry: entry));
      return;
    }

    setState(() {
      _saving = true;
      _saveError = null;
    });
    try {
      await PairIgnoresStore(
        localRoot: entry.localRoot,
        remoteUrl: entry.remoteUrlFor(widget.device),
        token: widget.token,
        pairName: entry.name,
      ).save(form: _ignoresForm, text: _ignores.text);
      if (!mounted) return;
      Navigator.of(context).pop(PairEditorResult(entry: entry));
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _saveError = error.toString();
      });
    }
  }

  bool get _canSave {
    return _name.text.trim().isNotEmpty &&
        _localRoot.text.trim().isNotEmpty &&
        _selectedRoot.isNotEmpty;
  }

  @override
  Widget build(BuildContext context) {
    final theme = FTheme.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(22, 22, 22, 0),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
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
                          HugeIcons.strokeRoundedExchange01,
                          size: 17,
                          color: theme.colors.primary,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Text(
                      widget.entry == null ? 'Add sync pair' : 'Edit sync pair',
                      style: theme.typography.body.md.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  'Peer device: ${widget.device.name} · '
                  '${widget.device.baseUrl}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: appMonoStyle(context, size: 11),
                ),
                const SizedBox(height: 18),
                _buildPeerFolders(theme),
                const SizedBox(height: 18),
                FTextField(
                  key: const ValueKey<String>('sync.pair.name'),
                  control: FTextFieldControl.managed(
                    controller: _name,
                    onChange: (_) {
                      _nameTouched = true;
                      setState(() {});
                    },
                  ),
                  size: appFieldSize,
                  label: const Text('Pair name'),
                  hint: 'asa-gui',
                  description: const Text(
                    'Defaults to the selected peer folder',
                  ),
                ),
                const SizedBox(height: 14),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Expanded(
                      child: FTextField(
                        key: const ValueKey<String>('sync.pair.localRoot'),
                        control: FTextFieldControl.managed(
                          controller: _localRoot,
                          onChange: (_) => setState(() {}),
                        ),
                        focusNode: _localRootFocus,
                        size: appFieldSize,
                        label: const Text('Local folder'),
                        onSubmit: (_) => _loadIgnores(),
                      ),
                    ),
                    const SizedBox(width: 8),
                    AppButton(
                      key: const ValueKey<String>('sync.pair.browseLocal'),
                      onPress: _browseLocalRoot,
                      variant: FButtonVariant.outline,
                      mainAxisSize: MainAxisSize.min,
                      prefix: AppIcon(
                        HugeIcons.strokeRoundedFolderOpen,
                        size: 14,
                      ),
                      child: const Text('Browse'),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Expanded(
                      child: FTextField(
                        key: const ValueKey<String>('sync.pair.remoteRoot'),
                        control: FTextFieldControl.managed(
                          controller: _remoteMount,
                        ),
                        readOnly: true,
                        size: appFieldSize,
                        label: const Text('Remote folder'),
                        hint: 'Select a peer folder',
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: FTextField(
                        key: const ValueKey<String>(
                          'sync.pair.remoteSubfolder',
                        ),
                        control: FTextFieldControl.managed(
                          controller: _remoteSubfolder,
                          onChange: (_) => setState(() {
                            _subfolderExists = null;
                            _subfolderError = null;
                          }),
                        ),
                        focusNode: _subfolderFocus,
                        enabled: _selectedRoot.isNotEmpty,
                        size: appFieldSize,
                        label: const Text('Subfolder (optional)'),
                        hint: '收集',
                        onSubmit: (_) {
                          _normalizeSubfolder();
                          _checkSubfolder();
                          _loadIgnores();
                        },
                      ),
                    ),
                    const SizedBox(width: 8),
                    AppIconButton(
                      key: const ValueKey<String>('sync.pair.checkSubfolder'),
                      onPress:
                          _selectedRoot.isNotEmpty &&
                              _subfolderNormalized.isNotEmpty &&
                              !_checkingSubfolder
                          ? _checkSubfolder
                          : null,
                      tooltip: 'Check the remote subfolder exists',
                      icon: _checkingSubfolder
                          ? HugeIcons.strokeRoundedLoading03
                          : _subfolderExists == true
                          ? HugeIcons.strokeRoundedCheckmarkCircle02
                          : _subfolderExists == false
                          ? HugeIcons.strokeRoundedAlertCircle
                          : HugeIcons.strokeRoundedLink01,
                      color: _subfolderExists == true
                          ? const Color(0xFF2EA121)
                          : _subfolderExists == false
                          ? theme.colors.error
                          : null,
                    ),
                  ],
                ),
                if (_subfolderError != null) ...[
                  const SizedBox(height: 6),
                  Text(
                    _subfolderError!,
                    style: theme.typography.body.xs2.copyWith(
                      color: theme.colors.error,
                    ),
                  ),
                ] else if (_subfolderExists == true) ...[
                  const SizedBox(height: 6),
                  Text(
                    'Subfolder exists on the peer.',
                    style: theme.typography.body.xs2.copyWith(
                      color: const Color(0xFF2EA121),
                    ),
                  ),
                ],
                const SizedBox(height: 18),
                Row(
                  children: [
                    Text(
                      'Ignore rules',
                      style: theme.typography.body.md.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (_loadingIgnores) ...[
                      const SizedBox(width: 8),
                      const FCircularProgress.loader(
                        size: FCircularProgressSizeVariant.xs,
                      ),
                    ],
                    const SizedBox(width: 12),
                    Expanded(
                      child: Wrap(
                        alignment: WrapAlignment.end,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 6,
                        runSpacing: 4,
                        children: [
                          if (_ignoresSource != null)
                            FBadge(
                              key: const ValueKey<String>(
                                'sync.pair.ignores.side',
                              ),
                              variant: _ignoresSource == IgnoresSource.local
                                  ? FBadgeVariant.primary
                                  : FBadgeVariant.secondary,
                              child: Text(
                                _ignoresSource == IgnoresSource.local
                                    ? 'Local'
                                    : 'Remote',
                              ),
                            ),
                          FBadge(
                            key: const ValueKey<String>(
                              'sync.pair.ignores.form',
                            ),
                            variant: FBadgeVariant.outline,
                            child: Text(
                              _ignoresForm == IgnoresForm.gitignore
                                  ? 'Gitignore'
                                  : 'BuiltinList',
                            ),
                          ),
                          AppButton(
                            key: const ValueKey<String>(
                              'sync.pair.ignores.switchForm',
                            ),
                            onPress: _canSave && !_saving && !_loadingIgnores
                                ? _saveAsOtherForm
                                : null,
                            variant: FButtonVariant.ghost,
                            mainAxisSize: MainAxisSize.min,
                            tooltip:
                                'Rewrite the rules in the other storage form',
                            child: Text(
                              _ignoresForm == IgnoresForm.gitignore
                                  ? 'Save as list'
                                  : 'Save as .gitignore',
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                FTextField(
                  key: const ValueKey<String>('sync.pair.ignores'),
                  control: FTextFieldControl.managed(controller: _ignores),
                  enabled: !_loadingIgnores && !_saving,
                  size: appFieldSize,
                  minLines: 4,
                  maxLines: 6,
                  style: appMonoFieldStyle(context, size: 12),
                  label: const Text('Patterns'),
                  hint: '/node_modules/\n*.tmp',
                  description: Text(
                    _ignoresForm == IgnoresForm.gitignore
                        ? 'Loaded from <root>/.gitignore and saved to both '
                              'sides; the next scan applies them.'
                        : 'One pattern per line. Stored in '
                              '<root>/.file_sync_shot.json on both sides; '
                              'the next scan applies them.',
                  ),
                ),
                if (_ignoresWarning != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    _ignoresWarning!,
                    style: theme.typography.body.sm.copyWith(
                      color: theme.colors.error,
                    ),
                  ),
                ],
                if (_saveError != null) ...[
                  const SizedBox(height: 10),
                  AppErrorBanner(message: _saveError!),
                ],
                const SizedBox(height: 10),
                Text(
                  'Remote URL: ${widget.device.baseUrl}'
                  '${_effectiveRemoteRoot.isEmpty ? '/' : _effectiveRemoteRoot}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: appMonoStyle(context, size: 11),
                ),
                const SizedBox(height: 8),
              ],
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(22, 12, 22, 18),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              AppButton(
                key: const ValueKey<String>('sync.pair.cancel'),
                onPress: _saving ? null : () => Navigator.of(context).pop(),
                variant: FButtonVariant.ghost,
                child: const Text('Cancel'),
              ),
              const SizedBox(width: 8),
              AppButton(
                key: const ValueKey<String>('sync.pair.save'),
                onPress: _canSave && !_saving ? _save : null,
                prefix: _saving
                    ? const FCircularProgress.loader(
                        size: FCircularProgressSizeVariant.xs,
                      )
                    : null,
                child: const Text('Save pair'),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildPeerFolders(FThemeData theme) {
    final nodes = _peerNodes;
    return Column(
      key: const ValueKey<String>('sync.pair.mount'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Text(
              'Peer folders',
              style: theme.typography.body.md.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                _loadingMounts ? 'Loading...' : 'Click one to use its mount',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.typography.body.sm.copyWith(
                  color: theme.colors.mutedForeground,
                ),
              ),
            ),
            if (_loadingMounts)
              const SizedBox(
                width: 32,
                height: 32,
                child: Center(
                  child: FCircularProgress.loader(
                    size: FCircularProgressSizeVariant.xs,
                  ),
                ),
              )
            else
              AppIconButton(
                key: const ValueKey<String>('sync.pair.refreshMounts'),
                onPress: _fetchMounts,
                tooltip: 'Refresh peer folders',
                icon: HugeIcons.strokeRoundedRefresh,
                iconSize: 16,
              ),
          ],
        ),
        if (nodes.isEmpty && !_loadingMounts)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              _mountError == null
                  ? 'The peer shares no folders.'
                  : 'Cannot list peer folders: $_mountError',
              style: theme.typography.body.sm.copyWith(
                color: _mountError == null
                    ? theme.colors.mutedForeground
                    : theme.colors.error,
              ),
            ),
          )
        else
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final node in nodes)
                  _PeerNodeCard(
                    node: node,
                    selected: node.root == _selectedRoot,
                    onTap: () => _selectNode(node),
                  ),
              ],
            ),
          ),
        if (_mountError != null && nodes.isNotEmpty) ...[
          const SizedBox(height: 6),
          Text(
            'Cannot refresh peer folders: $_mountError',
            style: theme.typography.body.sm.copyWith(color: theme.colors.error),
          ),
        ],
      ],
    );
  }
}

class _PeerNodeCard extends StatelessWidget {
  const _PeerNodeCard({
    required this.node,
    required this.selected,
    required this.onTap,
  });

  final _PeerNode node;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = FTheme.of(context);
    return FTappable(
      key: ValueKey<String>('sync.pair.node.${node.root}'),
      selected: selected,
      onPress: onTap,
      builder: (context, variants, _) {
        final hovered = variants.contains(FTappableVariant.hovered);
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          decoration: BoxDecoration(
            color: selected
                ? theme.colors.primary.withValues(alpha: 0.1)
                : hovered
                ? theme.colors.muted
                : Colors.transparent,
            border: Border.all(
              color: selected ? theme.colors.primary : theme.colors.border,
            ),
            borderRadius: theme.style.borderRadius.sm,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              AppIcon(
                selected
                    ? HugeIcons.strokeRoundedFolder02
                    : HugeIcons.strokeRoundedFolder01,
                size: 14,
                color: selected
                    ? theme.colors.primary
                    : theme.colors.mutedForeground,
              ),
              const SizedBox(width: 6),
              Text(
                node.label,
                style: theme.typography.body.sm.copyWith(
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                  color: selected
                      ? theme.colors.primary
                      : theme.colors.foreground,
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

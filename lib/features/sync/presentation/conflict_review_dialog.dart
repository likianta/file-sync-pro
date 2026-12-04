import 'dart:convert';
import 'dart:io';

import 'package:forui/forui.dart';
import 'package:flutter/services.dart';
import 'package:hugeicons/hugeicons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../../../app/ui.dart';
import '../application/sync_engine.dart';
import 'sync_dashboard_controller.dart';

/// Shows the post-sync conflict review dialog.
///
/// The left side edits the local winner. The right side shows the archived
/// remote copy, highlighting lines that differ from the local version.
Future<void> showConflictReviewDialog(
  BuildContext context,
  SyncDashboardController controller,
  List<ConflictArchiveEntry> entries,
) {
  return showFDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (context, style, animation) {
      final size = MediaQuery.sizeOf(context);
      final width = (size.width - 72).clamp(720.0, 1200.0);
      final height = (size.height - 72).clamp(480.0, 780.0);
      return FDialog(
        key: const ValueKey<String>('conflicts.dialog'),
        constraints: BoxConstraints.tightFor(width: width, height: height),
        builder: (context, style) =>
            _ConflictReviewDialog(controller: controller, entries: entries),
      );
    },
  );
}

class _ConflictReviewDialog extends StatefulWidget {
  const _ConflictReviewDialog({
    required this.controller,
    required this.entries,
  });

  final SyncDashboardController controller;
  final List<ConflictArchiveEntry> entries;

  @override
  State<_ConflictReviewDialog> createState() => _ConflictReviewDialogState();
}

class _ConflictReviewDialogState extends State<_ConflictReviewDialog> {
  final TextEditingController _editor = TextEditingController();
  int _selected = 0;
  bool _loading = true;
  bool _saving = false;
  bool _binary = false;
  bool _remoteBinary = false;
  bool _localMissing = false;
  String? _error;
  String? _savedNote;
  String _localBaseline = '';
  String? _remoteText;
  int _remoteBytes = 0;
  final Set<String> _resolved = {};
  final Set<String> _changed = {};
  String _savedText = '';
  bool _processingAll = false;
  String? _reviewNote;

  ConflictArchiveEntry get _entry => widget.entries[_selected];

  String get _localPath {
    final entry = _entry;
    return entry.localPath ??
        p.joinAll([
          widget.controller.config.localRoot,
          ...entry.path.split('/'),
        ]);
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _editor.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
      _savedNote = null;
      _binary = false;
      _remoteBinary = false;
      _localMissing = false;
      _remoteText = null;
      _remoteBytes = 0;
      _localBaseline = '';
    });

    final localFile = File(_localPath);
    var localText = '';
    var localMissing = false;
    var binary = false;
    try {
      if (await localFile.exists()) {
        final bytes = await localFile.readAsBytes();
        binary = _looksBinary(bytes);
        if (!binary) {
          localText = utf8.decode(bytes, allowMalformed: true);
        }
      } else {
        localMissing = true;
      }
    } catch (error) {
      _error = 'Cannot read the local file: $error';
    }

    String? remoteText;
    var remoteBinary = false;
    var remoteBytes = 0;
    final archivePath = _entry.archivedRemotePath;
    if (archivePath != null) {
      try {
        final archive = File(archivePath);
        if (await archive.exists()) {
          final bytes = await archive.readAsBytes();
          remoteBytes = bytes.length;
          remoteBinary = _looksBinary(bytes);
          if (!remoteBinary) {
            remoteText = utf8.decode(bytes, allowMalformed: true);
          }
        }
      } catch (error) {
        _error = 'Cannot read the archived remote file: $error';
      }
    }

    if (!mounted) return;
    setState(() {
      _loading = false;
      _binary = binary;
      _localMissing = localMissing;
      _remoteBinary = remoteBinary;
      _remoteText = remoteText;
      _remoteBytes = remoteBytes;
      _localBaseline = localText;
      _savedText = localText;
      _editor.text = localText;
    });
  }

  Future<void> _select(int index) async {
    if (index == _selected) return;
    setState(() => _selected = index);
    await _load();
  }

  Future<void> _save() async {
    if (_saving || _binary) return;
    setState(() {
      _saving = true;
      _error = null;
      _savedNote = null;
    });
    try {
      final file = File(_localPath);
      await file.parent.create(recursive: true);
      await file.writeAsString(_editor.text, flush: true);
      _changed.add(_entry.path);
      await widget.controller.refreshFile(left: true, path: _entry.path);
      if (!mounted) return;
      setState(() {
        _localBaseline = _editor.text;
        _savedText = _editor.text;
        _localMissing = false;
        _savedNote = widget.controller.errorMessage == null
            ? 'Saved locally and refreshed this file in the snapshot.'
            : 'Saved locally, but refreshing the snapshot failed.';
        _error = widget.controller.errorMessage;
      });
    } catch (error) {
      if (mounted) {
        setState(() => _error = 'Cannot save the local file: $error');
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _resolve() async {
    if (_resolved.contains(_entry.path)) return;
    if (_editor.text != _savedText) {
      await _save();
      if (_error != null) return;
    }
    if (!mounted) return;
    setState(() {
      _resolved.add(_entry.path);
      _savedNote = 'Marked as resolved.';
    });
  }

  Future<void> _allResolved() async {
    if (_processingAll) return;
    setState(() {
      _processingAll = true;
      _error = null;
      _reviewNote = null;
    });
    try {
      // Never drop the visible editor text without saving it first.
      if (!_binary && _editor.text != _savedText) {
        await _save();
        if (_error != null) return;
      }
      if (!mounted) return;

      final toSync = <String>[];
      final oneSideChanged = <String>[];
      for (final entry in widget.entries) {
        final path = entry.path;
        final resolved = _resolved.contains(path);
        final changed = _changed.contains(path);
        if (resolved) {
          if (changed) toSync.add(path);
        } else if (changed) {
          oneSideChanged.add(path);
        } else {
          _resolved.add(path);
        }
      }

      if (toSync.isNotEmpty) {
        final ok = await widget.controller.syncResolvedPaths(toSync);
        if (!ok) {
          if (mounted) {
            setState(() => _error = widget.controller.errorMessage);
          }
          return;
        }
        for (final path in toSync) {
          _changed.remove(path);
          _resolved.add(path);
        }
      }

      if (oneSideChanged.isNotEmpty) {
        if (mounted) {
          setState(() {
            _reviewNote =
                '${oneSideChanged.length} file(s) have local edits but are '
                'still unresolved. Resolve them, then run All resolved again.';
          });
        }
        return;
      }

      widget.controller.clearConflictReview();
      if (mounted) Navigator.of(context).pop();
    } finally {
      if (mounted) setState(() => _processingAll = false);
    }
  }

  Future<void> _copyRemote() async {
    final text = _remoteText;
    if (text == null) return;
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    showFToast(
      context: context,
      title: const Text('Remote copy copied to the clipboard.'),
    );
  }

  static bool _looksBinary(List<int> bytes) {
    return bytes.take(8192).contains(0);
  }

  @override
  Widget build(BuildContext context) {
    final theme = FTheme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _header(theme),
        Container(height: 1, color: theme.colors.border),
        Expanded(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(width: 250, child: _sidebar(theme)),
              Container(width: 1, color: theme.colors.border),
              Expanded(
                child: _loading
                    ? const Center(
                        child: FCircularProgress.loader(
                          size: FCircularProgressSizeVariant.sm,
                        ),
                      )
                    : Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Expanded(child: _editorPane(theme)),
                          Container(width: 1, color: theme.colors.border),
                          Expanded(child: _diffPane(theme)),
                        ],
                      ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _header(FThemeData theme) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 12, 10, 12),
      child: Row(
        children: [
          AppIcon(
            HugeIcons.strokeRoundedGitCompare,
            size: 17,
            color: theme.colors.primary,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Conflicts resolved locally (${widget.entries.length})',
                  style: theme.typography.body.md.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'Remote copies were archived before the local files '
                  'overwrote them.',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.typography.body.sm.copyWith(
                    color: theme.colors.mutedForeground,
                  ),
                ),
              ],
            ),
          ),
          FTooltip(
            tipBuilder: (context, _) => const Text('Close'),
            child: FButton.icon(
              key: const ValueKey<String>('conflicts.close'),
              onPress: () => Navigator.of(context).pop(),
              variant: FButtonVariant.ghost,
              size: FButtonSizeVariant.xs,
              child: AppIcon(HugeIcons.strokeRoundedCancel01, size: 15),
            ),
          ),
        ],
      ),
    );
  }

  Widget _sidebar(FThemeData theme) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: ListView.builder(
            key: const ValueKey<String>('conflicts.sidebar'),
            padding: const EdgeInsets.symmetric(vertical: 8),
            itemCount: widget.entries.length,
            itemBuilder: (context, index) {
              final entry = widget.entries[index];
              final selected = index == _selected;
              final resolved = _resolved.contains(entry.path);
              return FTappable(
                key: ValueKey<String>('conflicts.item.${entry.path}'),
                selected: selected,
                onPress: () => _select(index),
                builder: (context, variants, _) {
                  final hovered = variants.contains(FTappableVariant.hovered);
                  return ColoredBox(
                    color: selected
                        ? theme.colors.primary.withValues(alpha: 0.1)
                        : hovered
                        ? theme.colors.muted.withValues(alpha: 0.6)
                        : Colors.transparent,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(12, 8, 10, 8),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  entry.path,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: appMonoStyle(
                                    context,
                                    size: 11.5,
                                    color: selected
                                        ? theme.colors.primary
                                        : theme.colors.foreground,
                                    weight: selected
                                        ? FontWeight.w600
                                        : FontWeight.w400,
                                  ),
                                ),
                              ),
                              if (resolved) ...[
                                const SizedBox(width: 4),
                                const AppIcon(
                                  HugeIcons.strokeRoundedCheckmarkCircle02,
                                  size: 15,
                                  color: Color(0xFF2EA121),
                                ),
                              ],
                            ],
                          ),
                          const SizedBox(height: 4),
                          Wrap(
                            spacing: 6,
                            runSpacing: 3,
                            children: [
                              if (!entry.localExisted)
                                _chip(
                                  theme,
                                  'local deleted',
                                  theme.colors.error,
                                ),
                              if (!entry.remoteExisted)
                                _chip(
                                  theme,
                                  'remote deleted',
                                  theme.colors.primary,
                                ),
                              if (entry.archivedRemotePath == null &&
                                  entry.remoteExisted)
                                _chip(
                                  theme,
                                  'remote not archived',
                                  theme.colors.mutedForeground,
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  );
                },
              );
            },
          ),
        ),
        if (_reviewNote != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 4, 10, 0),
            child: Text(
              _reviewNote!,
              style: theme.typography.body.xs2.copyWith(
                color: theme.colors.primary,
              ),
            ),
          ),
        Container(height: 1, color: theme.colors.border),
        Padding(
          padding: const EdgeInsets.all(10),
          child: FButton(
            key: const ValueKey<String>('conflicts.allResolved'),
            onPress: _processingAll ? null : _allResolved,
            prefix: _processingAll
                ? const FCircularProgress.loader(
                    size: FCircularProgressSizeVariant.xs,
                  )
                : AppIcon(
                    HugeIcons.strokeRoundedTick02,
                    size: 14,
                    color: theme.colors.primaryForeground,
                  ),
            child: const Text('All resolved'),
          ),
        ),
      ],
    );
  }

  Widget _chip(FThemeData theme, String label, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: theme.style.borderRadius.pill,
      ),
      child: Text(
        label,
        style: theme.typography.body.xs3.copyWith(
          color: color,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }

  Widget _editorPane(FThemeData theme) {
    final entry = _entry;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _paneHeader(
          theme,
          icon: HugeIcons.strokeRoundedPencilEdit02,
          title: 'Local winner',
          subtitle: _localPath,
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              FButton(
                key: const ValueKey<String>('conflicts.save'),
                onPress: _saving || _binary || _loading || _processingAll
                    ? null
                    : _save,
                prefix: _saving
                    ? const FCircularProgress.loader(
                        size: FCircularProgressSizeVariant.xs,
                      )
                    : AppIcon(
                        HugeIcons.strokeRoundedClipboard,
                        size: 13,
                        color: theme.colors.primaryForeground,
                      ),
                child: const Text('Save'),
              ),
              const SizedBox(width: 6),
              FButton(
                key: const ValueKey<String>('conflicts.resolve'),
                onPress:
                    _saving ||
                        _loading ||
                        _processingAll ||
                        _resolved.contains(entry.path)
                    ? null
                    : _resolve,
                variant: FButtonVariant.outline,
                size: FButtonSizeVariant.sm,
                prefix: AppIcon(
                  _resolved.contains(entry.path)
                      ? HugeIcons.strokeRoundedTick02
                      : HugeIcons.strokeRoundedCheckmarkBadge01,
                  size: 13,
                ),
                child: Text(
                  _resolved.contains(entry.path) ? 'Resolved' : 'Resolve',
                ),
              ),
            ],
          ),
        ),
        if (_localMissing)
          _banner(
            theme,
            icon: HugeIcons.strokeRoundedInformationCircle,
            text: 'The local file was missing. Saving recreates it.',
            color: theme.colors.primary,
          ),
        if (_error != null)
          _banner(
            theme,
            icon: HugeIcons.strokeRoundedAlertCircle,
            text: _error!,
            color: theme.colors.error,
          ),
        if (_savedNote != null)
          _banner(
            theme,
            icon: HugeIcons.strokeRoundedCheckmarkCircle02,
            text: _savedNote!,
            color: const Color(0xFF2EA121),
          ),
        Expanded(
          child: _binary
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(18),
                    child: Text(
                      'Binary file. Edit it with an external editor; the '
                      'remote copy is still archived.',
                      textAlign: TextAlign.center,
                      style: theme.typography.body.sm.copyWith(
                        color: theme.colors.mutedForeground,
                      ),
                    ),
                  ),
                )
              : Padding(
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
                  child: FTextField(
                    key: const ValueKey<String>('conflicts.editor'),
                    control: FTextFieldControl.managed(controller: _editor),
                    expands: true,
                    minLines: null,
                    maxLines: null,
                    size: FTextFieldSizeVariant.sm,
                    textAlignVertical: TextAlignVertical.top,
                  ),
                ),
        ),
        if (entry.localExisted)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
            child: Text(
              'Saving writes the local file and refreshes its folder in the '
              'snapshot. Sync again to publish the edit.',
              style: theme.typography.body.xs2.copyWith(
                color: theme.colors.mutedForeground,
              ),
            ),
          ),
      ],
    );
  }

  Widget _diffPane(FThemeData theme) {
    final entry = _entry;
    final remote = _remoteText;
    final dark = theme.colors.brightness == Brightness.dark;
    final changedBg = dark ? const Color(0xFF4A3A00) : const Color(0xFFFFF1B8);
    final changedFg = dark ? const Color(0xFFFFE08A) : const Color(0xFF3A2F00);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _paneHeader(
          theme,
          icon: HugeIcons.strokeRoundedGitCompare,
          title: 'Remote version (archived)',
          subtitle: entry.archivedRemotePath ?? 'No remote copy',
          trailing: FTooltip(
            tipBuilder: (context, _) => const Text('Copy remote text'),
            child: FButton.icon(
              key: const ValueKey<String>('conflicts.copyRemote'),
              onPress: remote == null ? null : _copyRemote,
              variant: FButtonVariant.ghost,
              size: FButtonSizeVariant.xs,
              child: AppIcon(HugeIcons.strokeRoundedCopy01, size: 14),
            ),
          ),
        ),
        Expanded(
          child: remote == null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(18),
                    child: Text(
                      _remoteBinary
                          ? 'Binary file ($_remoteBytes bytes). Cannot '
                                'display it here.'
                          : 'The remote file was missing or deleted before '
                                'the sync.',
                      textAlign: TextAlign.center,
                      style: theme.typography.body.sm.copyWith(
                        color: theme.colors.mutedForeground,
                      ),
                    ),
                  ),
                )
              : SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 16),
                  child: SelectableText.rich(
                    TextSpan(
                      style: appMonoStyle(
                        context,
                        size: 12.5,
                        color: theme.colors.foreground,
                        height: 1.45,
                      ),
                      children: _diffSpans(
                        _localBaseline,
                        remote,
                        changedBackground: changedBg,
                        changedForeground: changedFg,
                      ),
                    ),
                    key: const ValueKey<String>('conflicts.diff'),
                  ),
                ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
          child: Row(
            children: [
              Container(width: 10, height: 10, color: changedBg),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'Highlighted lines differ from the local winner. '
                  'This pane is read-only; select or copy freely.',
                  style: theme.typography.body.xs2.copyWith(
                    color: theme.colors.mutedForeground,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _paneHeader(
    FThemeData theme, {
    required List<List<dynamic>> icon,
    required String title,
    required String subtitle,
    Widget? trailing,
  }) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 9, 8, 9),
      child: Row(
        children: [
          AppIcon(icon, size: 15, color: theme.colors.primary),
          const SizedBox(width: 7),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  title,
                  style: theme.typography.body.sm.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 1),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: appMonoStyle(context, size: 10.5),
                ),
              ],
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }

  Widget _banner(
    FThemeData theme, {
    required List<List<dynamic>> icon,
    required String text,
    required Color color,
  }) {
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 4, 12, 0),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: theme.style.borderRadius.xs,
      ),
      child: Row(
        children: [
          AppIcon(icon, size: 14, color: color),
          const SizedBox(width: 7),
          Expanded(
            child: Text(
              text,
              style: theme.typography.body.xs2.copyWith(color: color),
            ),
          ),
        ],
      ),
    );
  }

  List<InlineSpan> _diffSpans(
    String local,
    String remote, {
    required Color changedBackground,
    required Color changedForeground,
  }) {
    final counts = <String, int>{};
    for (final line in local.split('\n')) {
      counts[line] = (counts[line] ?? 0) + 1;
    }
    final remoteLines = remote.split('\n');
    final spans = <InlineSpan>[];
    for (var i = 0; i < remoteLines.length; i++) {
      final line = remoteLines[i];
      final remaining = counts[line] ?? 0;
      final changed = remaining == 0;
      if (remaining > 0) {
        counts[line] = remaining - 1;
      }
      spans.add(
        TextSpan(
          text: line,
          style: changed
              ? TextStyle(
                  backgroundColor: changedBackground,
                  color: changedForeground,
                )
              : null,
        ),
      );
      if (i < remoteLines.length - 1) {
        spans.add(const TextSpan(text: '\n'));
      }
    }
    return spans;
  }
}

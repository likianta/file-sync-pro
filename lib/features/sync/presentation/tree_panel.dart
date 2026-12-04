import 'dart:async';

import 'package:forui/forui.dart';
import 'package:hugeicons/hugeicons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/ui.dart';
import 'sync_tree.dart';

/// One side of the two-pane tree view.
class SyncTreePanel extends StatefulWidget {
  const SyncTreePanel({
    super.key,
    required this.idPrefix,
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.tree,
    required this.selectedPath,
    required this.onSelect,
    required this.onToggle,
    this.loading = false,
    this.onBrowse,
    this.onRefresh,
    this.rootLabel = 'root',
  });

  final String idPrefix;
  final String title;
  final String subtitle;
  final List<List<dynamic>> icon;
  final SyncTree? tree;
  final bool loading;
  final String? selectedPath;
  final ValueChanged<SyncTreeNode> onSelect;
  final ValueChanged<SyncTreeNode> onToggle;
  final VoidCallback? onBrowse;
  final VoidCallback? onRefresh;
  final String rootLabel;

  @override
  State<SyncTreePanel> createState() => _SyncTreePanelState();
}

class _SyncTreePanelState extends State<SyncTreePanel> {
  final ScrollController _scroll = ScrollController();

  static const _rowExtent = 32.0;

  @override
  void didUpdateWidget(covariant SyncTreePanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.selectedPath != oldWidget.selectedPath) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _revealSelected());
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _revealSelected() {
    final tree = widget.tree;
    final selected = widget.selectedPath;
    if (!mounted || tree == null || selected == null || !_scroll.hasClients) {
      return;
    }
    final rows = tree.visibleRows();
    final index = rows.indexWhere((row) => row.node.path == selected);
    if (index < 0) return;

    final top = index * _rowExtent;
    final bottom = top + _rowExtent;
    final position = _scroll.position;
    if (top >= position.pixels &&
        bottom <= position.pixels + position.viewportDimension) {
      return;
    }
    final target = (top - position.viewportDimension / 2 + _rowExtent / 2)
        .clamp(0.0, position.maxScrollExtent)
        .toDouble();
    unawaited(
      _scroll.animateTo(
        target,
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOut,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = FTheme.of(context);
    return FCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _header(context),
          Container(height: 1, color: theme.colors.border),
          Expanded(child: _body(context)),
        ],
      ),
    );
  }

  Widget _header(BuildContext context) {
    final theme = FTheme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 9, 6, 9),
      child: Row(
        children: [
          AppIcon(widget.icon, size: 17, color: theme.colors.primary),
          const SizedBox(width: 9),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  widget.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.typography.body.sm.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 1),
                Text(
                  widget.subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: appMonoStyle(
                    context,
                    size: 10.5,
                    color: theme.colors.mutedForeground,
                  ),
                ),
              ],
            ),
          ),
          if (widget.loading)
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 8),
              child: FCircularProgress.loader(
                size: FCircularProgressSizeVariant.xs,
              ),
            ),
          if (widget.onBrowse != null)
            _HeaderAction(
              key: ValueKey<String>('${widget.idPrefix}.browse'),
              tooltip: 'Browse folder',
              icon: HugeIcons.strokeRoundedFolderOpen,
              onPress: widget.onBrowse!,
            ),
          if (widget.onRefresh != null)
            _HeaderAction(
              key: ValueKey<String>('${widget.idPrefix}.refresh'),
              tooltip: 'Refresh',
              icon: HugeIcons.strokeRoundedRefresh,
              onPress: widget.loading ? null : widget.onRefresh!,
            ),
        ],
      ),
    );
  }

  Widget _body(BuildContext context) {
    final theme = FTheme.of(context);
    final tree = widget.tree;
    if (tree == null) {
      if (widget.loading) {
        return const Center(
          child: FCircularProgress.loader(
            size: FCircularProgressSizeVariant.sm,
          ),
        );
      }
      return Center(
        child: Text(
          'Waiting for folder data...',
          style: theme.typography.body.sm.copyWith(
            color: theme.colors.mutedForeground,
          ),
        ),
      );
    }

    final rows = tree.visibleRows();
    if (rows.length == 1 && tree.root.children.isEmpty) {
      return Center(
        child: Text(
          'This folder is empty.',
          style: theme.typography.body.sm.copyWith(
            color: theme.colors.mutedForeground,
          ),
        ),
      );
    }

    return Scrollbar(
      controller: _scroll,
      child: ListView.builder(
        controller: _scroll,
        padding: const EdgeInsets.symmetric(vertical: 6),
        itemExtent: _rowExtent,
        itemCount: rows.length,
        itemBuilder: (context, index) {
          final row = rows[index];
          return _row(context, row.node, row.depth);
        },
      ),
    );
  }

  Widget _row(BuildContext context, SyncTreeNode node, int depth) {
    final theme = FTheme.of(context);
    final selected = widget.selectedPath == node.path;
    final keyPath = node.path.isEmpty ? '__root__' : node.path;
    final trailing = node.isDirectory
        ? '${node.children.length}'
        : formatBytes(node.entry?.size ?? 0);
    final folderIcon = node.expanded
        ? HugeIcons.strokeRoundedFolderOpen
        : HugeIcons.strokeRoundedFolder01;

    return FTappable(
      key: ValueKey<String>('${widget.idPrefix}.node.$keyPath'),
      selected: selected,
      onPress: () => widget.onSelect(node),
      builder: (context, variants, _) {
        final hovered = variants.contains(FTappableVariant.hovered);
        final pressed = variants.contains(FTappableVariant.pressed);
        final background = selected
            ? theme.colors.primary.withValues(alpha: 0.1)
            : pressed
            ? theme.colors.muted
            : hovered
            ? theme.colors.muted.withValues(alpha: 0.65)
            : Colors.transparent;

        return ColoredBox(
          color: background,
          child: Padding(
            padding: EdgeInsets.only(left: 6 + depth * 16.0, right: 12),
            child: Row(
              children: [
                SizedBox(
                  width: 20,
                  height: _rowExtent,
                  child: node.isDirectory
                      ? GestureDetector(
                          key: ValueKey<String>(
                            '${widget.idPrefix}.toggle.$keyPath',
                          ),
                          behavior: HitTestBehavior.opaque,
                          onTap: () => widget.onToggle(node),
                          child: AnimatedRotation(
                            turns: node.expanded ? 0.25 : 0,
                            duration: const Duration(milliseconds: 160),
                            curve: Curves.easeOutCubic,
                            child: HugeIcon(
                              icon: HugeIcons.strokeRoundedArrowRight01,
                              size: 14,
                              color: theme.colors.mutedForeground,
                              strokeWidth: 2,
                            ),
                          ),
                        )
                      : null,
                ),
                const SizedBox(width: 2),
                SizedBox(
                  width: 20,
                  height: _rowExtent,
                  child: Center(
                    child: AppIcon(
                      node.isDirectory
                          ? folderIcon
                          : HugeIcons.strokeRoundedFile01,
                      size: 16,
                      color: node.isDirectory
                          ? theme.colors.primary
                          : theme.colors.mutedForeground,
                    ),
                  ),
                ),
                const SizedBox(width: 7),
                Expanded(
                  child: Text(
                    node.path.isEmpty ? widget.rootLabel : node.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.typography.body.sm.copyWith(
                      fontWeight: node.isDirectory
                          ? FontWeight.w500
                          : FontWeight.w400,
                      color: selected
                          ? theme.colors.primary
                          : theme.colors.foreground,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  trailing,
                  style: appMonoStyle(
                    context,
                    size: 10.5,
                    color: theme.colors.mutedForeground,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _HeaderAction extends StatelessWidget {
  const _HeaderAction({
    super.key,
    required this.tooltip,
    required this.icon,
    required this.onPress,
  });

  final String tooltip;
  final List<List<dynamic>> icon;
  final VoidCallback? onPress;

  @override
  Widget build(BuildContext context) {
    return FTooltip(
      tipBuilder: (context, _) => Text(tooltip),
      child: FButton.icon(
        onPress: onPress,
        variant: FButtonVariant.ghost,
        size: FButtonSizeVariant.xs,
        child: AppIcon(icon, size: 15),
      ),
    );
  }
}

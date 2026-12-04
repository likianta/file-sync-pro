import 'package:forui/forui.dart';
import 'package:hugeicons/hugeicons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/ui.dart';
import '../domain/sync_plan.dart';
import 'sync_dashboard_controller.dart';

/// Opens the diff table in an animated bottom sheet.
Future<void> showSyncDiffSheet(
  BuildContext context,
  SyncDashboardController controller,
) {
  return showFSheet<void>(
    context: context,
    side: FLayout.btt,
    useSafeArea: true,
    draggable: true,
    builder: (context) => AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        final theme = FTheme.of(context);
        return Container(
          height: 460,
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: theme.colors.card,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(16)),
            border: Border(top: BorderSide(color: theme.colors.border)),
          ),
          child: _DiffSheetBody(controller: controller),
        );
      },
    ),
  );
}

class _DiffSheetBody extends StatelessWidget {
  const _DiffSheetBody({required this.controller});

  final SyncDashboardController controller;

  @override
  Widget build(BuildContext context) {
    final theme = FTheme.of(context);
    final plan = controller.diffPlan;
    final scope = controller.diffSubPath;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 10, 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  AppIcon(
                    HugeIcons.strokeRoundedCheckmarkBadge01,
                    size: 17,
                    color: theme.colors.primary,
                  ),
                  const SizedBox(width: 8),
                  Text(
                    'Changes',
                    style: theme.typography.body.md.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const Spacer(),
                  if (controller.busy)
                    const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 8),
                      child: FCircularProgress.loader(
                        size: FCircularProgressSizeVariant.xs,
                      ),
                    ),
                  AppIconButton(
                    onPress: () => Navigator.of(context).pop(),
                    tooltip: 'Close',
                    icon: HugeIcons.strokeRoundedCancel01,
                    iconSize: 16,
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 16,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    plan == null
                        ? 'Run Check to compare both sides.'
                        : '${scope ?? 'Whole tree'} · '
                              '${plan.actions.length} actions · '
                              '${plan.conflicts.length} conflicts',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.typography.body.sm.copyWith(
                      color: theme.colors.mutedForeground,
                    ),
                  ),
                  if (plan != null) _DiffStats(plan: plan),
                ],
              ),
            ],
          ),
        ),
        Container(height: 1, color: theme.colors.border),
        Expanded(
          child: plan == null
              ? Center(
                  child: Text(
                    'Nothing to compare yet.',
                    style: theme.typography.body.sm.copyWith(
                      color: theme.colors.mutedForeground,
                    ),
                  ),
                )
              : _DiffTable(plan: plan),
        ),
      ],
    );
  }
}

/// One row of the Left / Action / Right table.
final class _DiffItem {
  const _DiffItem({
    required this.path,
    required this.kind,
    required this.isDirectory,
    this.leftExists = false,
    this.rightExists = false,
    this.detail,
  });

  factory _DiffItem.fromAction(SyncAction action) {
    return _DiffItem(
      path: action.path,
      kind: _DiffItemKind.fromAction(action.kind),
      isDirectory: action.isDirectory,
    );
  }

  factory _DiffItem.fromConflict(SyncConflict conflict) {
    return _DiffItem(
      path: conflict.path,
      kind: _DiffItemKind.conflict,
      isDirectory: conflict.isDirectory,
      leftExists: conflict.aEntry != null,
      rightExists: conflict.bEntry != null,
      detail: '${conflict.reason.name} · keeps the local copy',
    );
  }

  final String path;
  final _DiffItemKind kind;
  final bool isDirectory;
  final bool leftExists;
  final bool rightExists;
  final String? detail;

  /// The side that already holds the path; the action moves it to the other
  /// side. Deletes name the side that loses the file.
  bool get showsLeft => switch (kind) {
    _DiffItemKind.createRight ||
    _DiffItemKind.updateRight ||
    _DiffItemKind.deleteLeft => true,
    _DiffItemKind.conflict => leftExists,
    _ => false,
  };

  bool get showsRight => switch (kind) {
    _DiffItemKind.createLeft ||
    _DiffItemKind.updateLeft ||
    _DiffItemKind.deleteRight => true,
    _DiffItemKind.conflict => rightExists,
    _ => false,
  };

  String get label => isDirectory ? '$path/' : path;
}

enum _DiffItemKind {
  createLeft(
    'Create left',
    HugeIcons.strokeRoundedArrowLeft01,
    Color(0xFF2EA121),
  ),
  updateLeft(
    'Update left',
    HugeIcons.strokeRoundedArrowLeft01,
    Color(0xFF0969DA),
  ),
  deleteLeft(
    'Delete left',
    HugeIcons.strokeRoundedArrowLeft01,
    Color(0xFFD83931),
  ),
  createRight(
    'Create right',
    HugeIcons.strokeRoundedArrowRight01,
    Color(0xFF2EA121),
  ),
  updateRight(
    'Update right',
    HugeIcons.strokeRoundedArrowRight01,
    Color(0xFF0969DA),
  ),
  deleteRight(
    'Delete right',
    HugeIcons.strokeRoundedArrowRight01,
    Color(0xFFD83931),
  ),
  conflict('Conflict', HugeIcons.strokeRoundedAlert02, Color(0xFFD4A106));

  const _DiffItemKind(this.label, this.icon, this.color);

  final String label;
  final List<List<dynamic>> icon;
  final Color color;

  /// Order used by the header statistics: left deletes first, right creates
  /// last.
  static const statsOrder = [
    deleteLeft,
    updateLeft,
    createLeft,
    deleteRight,
    updateRight,
    createRight,
  ];

  static _DiffItemKind fromAction(SyncActionKind kind) {
    return switch (kind) {
      SyncActionKind.createLeft => createLeft,
      SyncActionKind.updateLeft => updateLeft,
      SyncActionKind.deleteLeft => deleteLeft,
      SyncActionKind.createRight => createRight,
      SyncActionKind.updateRight => updateRight,
      SyncActionKind.deleteRight => deleteRight,
    };
  }
}

/// Per-action counters shown next to the sheet summary.
class _DiffStats extends StatelessWidget {
  const _DiffStats({required this.plan});

  final SyncPlan plan;

  @override
  Widget build(BuildContext context) {
    final counts = {for (final kind in _DiffItemKind.statsOrder) kind: 0};
    for (final action in plan.actions) {
      final kind = _DiffItemKind.fromAction(action.kind);
      counts[kind] = counts[kind]! + 1;
    }
    final style = FTheme.of(context).typography.body.sm;
    return Wrap(
      spacing: 12,
      runSpacing: 4,
      children: [
        for (final entry in counts.entries)
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              AppIcon(entry.key.icon, size: 14, color: entry.key.color),
              const SizedBox(width: 4),
              Text(
                '${entry.value}',
                style: style.copyWith(
                  color: entry.key.color,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
      ],
    );
  }
}

class _DiffTable extends StatelessWidget {
  const _DiffTable({required this.plan});

  final SyncPlan plan;

  static const _limit = 500;

  @override
  Widget build(BuildContext context) {
    final theme = FTheme.of(context);
    final items = <_DiffItem>[
      for (final action in plan.actions) _DiffItem.fromAction(action),
      for (final conflict in plan.conflicts) _DiffItem.fromConflict(conflict),
    ]..sort((x, y) => x.path.compareTo(y.path));

    if (items.isEmpty) {
      return Center(
        child: Text(
          'Both sides are already in sync.',
          style: theme.typography.body.sm.copyWith(
            color: theme.colors.mutedForeground,
          ),
        ),
      );
    }

    final visible = items.take(_limit).toList();
    final truncated = items.length > _limit;

    return Column(
      children: [
        const _DiffTableHeader(),
        Expanded(
          child: ListView.builder(
            padding: const EdgeInsets.only(bottom: 24),
            itemCount: visible.length + (truncated ? 1 : 0),
            itemBuilder: (context, index) {
              if (index >= visible.length) {
                return Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text(
                    'Only the first $_limit actions are shown.',
                    style: theme.typography.body.sm.copyWith(
                      color: theme.colors.mutedForeground,
                    ),
                  ),
                );
              }
              return _DiffRow(item: visible[index]);
            },
          ),
        ),
      ],
    );
  }
}

class _DiffTableHeader extends StatelessWidget {
  const _DiffTableHeader();

  @override
  Widget build(BuildContext context) {
    final theme = FTheme.of(context);
    final style = theme.typography.body.sm.copyWith(
      fontWeight: FontWeight.w600,
      color: theme.colors.mutedForeground,
    );
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      decoration: BoxDecoration(
        color: theme.colors.muted.withValues(alpha: 0.6),
        border: Border(bottom: BorderSide(color: theme.colors.border)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text('Left', textAlign: TextAlign.right, style: style),
          ),
          SizedBox(
            width: _DiffRow.actionWidth,
            child: Center(child: Text('Action', style: style)),
          ),
          Expanded(child: Text('Right', style: style)),
        ],
      ),
    );
  }
}

class _DiffRow extends StatelessWidget {
  const _DiffRow({required this.item});

  static const actionWidth = 56.0;

  final _DiffItem item;

  @override
  Widget build(BuildContext context) {
    final theme = FTheme.of(context);
    final isDelete =
        item.kind == _DiffItemKind.deleteLeft ||
        item.kind == _DiffItemKind.deleteRight;
    final row = Container(
      height: 30,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(color: theme.colors.border.withValues(alpha: 0.6)),
        ),
      ),
      child: Row(
        children: [
          Expanded(
            child: _PathCell(
              text: item.showsLeft ? item.label : '',
              color: item.kind.color,
              strikethrough: isDelete && item.showsLeft,
              textAlign: TextAlign.right,
            ),
          ),
          SizedBox(
            width: actionWidth,
            child: Center(
              child: AppIcon(item.kind.icon, size: 16, color: item.kind.color),
            ),
          ),
          Expanded(
            child: _PathCell(
              text: item.showsRight ? item.label : '',
              color: item.kind.color,
              strikethrough: isDelete && item.showsRight,
            ),
          ),
        ],
      ),
    );

    final detail = item.detail;
    if (detail == null) return row;
    return FTooltip(tipBuilder: (context, _) => Text(detail), child: row);
  }
}

class _PathCell extends StatelessWidget {
  const _PathCell({
    required this.text,
    required this.color,
    required this.strikethrough,
    this.textAlign = TextAlign.left,
  });

  final String text;
  final Color color;
  final bool strikethrough;
  final TextAlign textAlign;

  @override
  Widget build(BuildContext context) {
    if (text.isEmpty) return const SizedBox.shrink();
    return Text(
      text,
      maxLines: 1,
      textAlign: textAlign,
      overflow: TextOverflow.ellipsis,
      style: appMonoStyle(context, size: 11.5, color: color).copyWith(
        decoration: strikethrough
            ? TextDecoration.lineThrough
            : TextDecoration.none,
        decorationColor: color,
      ),
    );
  }
}

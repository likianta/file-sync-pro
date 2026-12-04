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
          child: Row(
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
              const SizedBox(width: 10),
              Expanded(
                child: Text(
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
              ),
              if (controller.busy)
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 8),
                  child: FCircularProgress.loader(
                    size: FCircularProgressSizeVariant.xs,
                  ),
                ),
              FTooltip(
                tipBuilder: (context, _) => const Text('Close'),
                child: FButton.icon(
                  onPress: () => Navigator.of(context).pop(),
                  variant: FButtonVariant.ghost,
                  size: FButtonSizeVariant.xs,
                  child: AppIcon(HugeIcons.strokeRoundedCancel01, size: 15),
                ),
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
      kind: switch (action.kind) {
        SyncActionKind.createLeft => _DiffItemKind.createLeft,
        SyncActionKind.updateLeft => _DiffItemKind.updateLeft,
        SyncActionKind.deleteLeft => _DiffItemKind.deleteLeft,
        SyncActionKind.createRight => _DiffItemKind.createRight,
        SyncActionKind.updateRight => _DiffItemKind.updateRight,
        SyncActionKind.deleteRight => _DiffItemKind.deleteRight,
      },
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
  createLeft('<+', Color(0xFF2EA121)),
  updateLeft('<=', Color(0xFF0969DA)),
  deleteLeft('<-', Color(0xFFD83931)),
  createRight('+>', Color(0xFF2EA121)),
  updateRight('=>', Color(0xFF0969DA)),
  deleteRight('->', Color(0xFFD83931)),
  conflict('!=', Color(0xFFD4A106));

  const _DiffItemKind(this.symbol, this.color);

  final String symbol;
  final Color color;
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
    final style = theme.typography.body.xs3.copyWith(
      fontWeight: FontWeight.w600,
      letterSpacing: 0.6,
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
          Expanded(child: Text('Left', style: style)),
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
            ),
          ),
          SizedBox(
            width: actionWidth,
            child: Center(
              child: Text(
                item.kind.symbol,
                style: appMonoStyle(
                  context,
                  size: 12,
                  color: item.kind.color,
                  weight: FontWeight.w700,
                ),
              ),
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
  });

  final String text;
  final Color color;
  final bool strikethrough;

  @override
  Widget build(BuildContext context) {
    if (text.isEmpty) return const SizedBox.shrink();
    return Text(
      text,
      maxLines: 1,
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

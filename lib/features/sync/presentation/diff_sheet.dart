import 'package:material_ui/material_ui.dart';

import '../domain/sync_plan.dart';
import 'sync_dashboard_controller.dart';

/// Opens the diff table in an animated bottom sheet.
Future<void> showSyncDiffSheet(
  BuildContext context,
  SyncDashboardController controller,
) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    constraints: const BoxConstraints(maxWidth: double.infinity),
    builder: (context) => AnimatedBuilder(
      animation: controller,
      builder: (context, _) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.55,
        minChildSize: 0.3,
        maxChildSize: 0.92,
        builder: (context, scrollController) => _DiffSheetBody(
          controller: controller,
          scrollController: scrollController,
        ),
      ),
    ),
  );
}

class _DiffSheetBody extends StatelessWidget {
  const _DiffSheetBody({
    required this.controller,
    required this.scrollController,
  });

  final SyncDashboardController controller;
  final ScrollController scrollController;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final plan = controller.diffPlan;
    final scope = controller.diffSubPath;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 10, 10),
          child: Row(
            children: [
              Icon(
                Icons.fact_check_outlined,
                size: 18,
                color: theme.colorScheme.primary,
              ),
              const SizedBox(width: 8),
              Text(
                'Changes',
                style: theme.textTheme.titleSmall?.copyWith(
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
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
              if (controller.busy)
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 8),
                  child: SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                ),
              IconButton(
                tooltip: 'Close',
                onPressed: () => Navigator.of(context).pop(),
                icon: const Icon(Icons.close, size: 18),
              ),
            ],
          ),
        ),
        Divider(height: 1, color: theme.colorScheme.outlineVariant),
        Expanded(
          child: plan == null
              ? const Center(child: Text('Nothing to compare yet.'))
              : _DiffTable(plan: plan, scrollController: scrollController),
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
  updateLeft('<=', Color(0xFF3370FF)),
  deleteLeft('<-', Color(0xFFD83931)),
  createRight('+>', Color(0xFF2EA121)),
  updateRight('=>', Color(0xFF3370FF)),
  deleteRight('->', Color(0xFFD83931)),
  conflict('!=', Color(0xFFD4A106));

  const _DiffItemKind(this.symbol, this.color);

  final String symbol;
  final Color color;
}

class _DiffTable extends StatelessWidget {
  const _DiffTable({required this.plan, required this.scrollController});

  final SyncPlan plan;
  final ScrollController scrollController;

  static const _limit = 500;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final items = <_DiffItem>[
      for (final action in plan.actions) _DiffItem.fromAction(action),
      for (final conflict in plan.conflicts) _DiffItem.fromConflict(conflict),
    ]..sort((x, y) => x.path.compareTo(y.path));

    if (items.isEmpty) {
      return Center(
        child: Text(
          'Both sides are already in sync.',
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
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
            controller: scrollController,
            padding: const EdgeInsets.only(bottom: 24),
            itemCount: visible.length + (truncated ? 1 : 0),
            itemBuilder: (context, index) {
              if (index >= visible.length) {
                return Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text(
                    'Only the first $_limit actions are shown.',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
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
    final theme = Theme.of(context);
    final style = theme.textTheme.bodySmall?.copyWith(
      fontSize: 10,
      fontWeight: FontWeight.w600,
      letterSpacing: 0.6,
      color: theme.colorScheme.onSurfaceVariant,
    );
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest.withValues(
          alpha: 0.35,
        ),
        border: Border(
          bottom: BorderSide(color: theme.colorScheme.outlineVariant),
        ),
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
    final theme = Theme.of(context);
    final isDelete =
        item.kind == _DiffItemKind.deleteLeft ||
        item.kind == _DiffItemKind.deleteRight;
    final row = Container(
      height: 30,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(
            color: theme.colorScheme.outlineVariant.withValues(alpha: 0.4),
          ),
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
                style: TextStyle(
                  fontFamily: 'monospace',
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: item.kind.color,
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
    return Tooltip(
      message: detail,
      waitDuration: const Duration(milliseconds: 500),
      child: row,
    );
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
      style: TextStyle(
        fontFamily: 'monospace',
        fontSize: 11.5,
        color: color,
        decoration: strikethrough
            ? TextDecoration.lineThrough
            : TextDecoration.none,
        decorationColor: color,
      ),
    );
  }
}

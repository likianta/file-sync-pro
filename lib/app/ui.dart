import 'package:forui/forui.dart';
import 'package:hugeicons/hugeicons.dart';
import 'package:material_ui/material_ui.dart';

import 'gui_config.dart';

/// An icon from the Hugeicons set, tinted with the current theme.
class AppIcon extends StatelessWidget {
  const AppIcon(
    this.icon, {
    super.key,
    this.size = 16,
    this.color,
    this.strokeWidth = 1.8,
  });

  final List<List<dynamic>> icon;
  final double size;
  final Color? color;
  final double strokeWidth;

  @override
  Widget build(BuildContext context) {
    return HugeIcon(
      icon: icon,
      size: size,
      color: color ?? FTheme.of(context).colors.mutedForeground,
      strokeWidth: strokeWidth,
    );
  }
}

/// The monospaced style used for paths, logs, diffs and ids.
TextStyle appMonoStyle(
  BuildContext context, {
  double size = 12,
  Color? color,
  FontWeight? weight,
  double? height,
}) {
  return TextStyle(
    fontFamily: AppFonts.codeFamily,
    fontFamilyFallback: AppFonts.codeFallback,
    fontSize: size,
    color: color ?? FTheme.of(context).colors.mutedForeground,
    fontWeight: weight,
    height: height,
  );
}

/// A page title row with an optional action area.
class AppPageHeader extends StatelessWidget {
  const AppPageHeader({
    super.key,
    required this.title,
    required this.subtitle,
    this.icon,
    this.actions = const [],
  });

  final String title;
  final String subtitle;
  final List<List<dynamic>>? icon;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final theme = FTheme.of(context);
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 14),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: theme.colors.border)),
      ),
      child: Row(
        children: [
          if (icon != null) ...[
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                color: theme.colors.primary.withValues(alpha: 0.1),
                borderRadius: theme.style.borderRadius.sm,
              ),
              child: Center(
                child: AppIcon(icon!, size: 18, color: theme.colors.primary),
              ),
            ),
            const SizedBox(width: 12),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  title,
                  style: theme.typography.body.lg.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.typography.body.sm.copyWith(
                    color: theme.colors.mutedForeground,
                  ),
                ),
              ],
            ),
          ),
          if (actions.isNotEmpty) ...[
            const SizedBox(width: 16),
            Row(mainAxisSize: MainAxisSize.min, children: actions),
          ],
        ],
      ),
    );
  }
}

/// A card with a title header, an optional trailing action row and a divider.
class AppSection extends StatelessWidget {
  const AppSection({
    super.key,
    required this.title,
    required this.child,
    this.subtitle,
    this.actions = const [],
    this.contentPadding = EdgeInsets.zero,
  });

  final String title;
  final String? subtitle;
  final List<Widget> actions;
  final EdgeInsetsGeometry contentPadding;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = FTheme.of(context);
    return FCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 14, 14, 14),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        title,
                        style: theme.typography.body.md.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (subtitle != null) ...[
                        const SizedBox(height: 2),
                        Text(
                          subtitle!,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.typography.body.sm.copyWith(
                            color: theme.colors.mutedForeground,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                if (actions.isNotEmpty) ...[
                  const SizedBox(width: 12),
                  Row(mainAxisSize: MainAxisSize.min, children: actions),
                ],
              ],
            ),
          ),
          Container(height: 1, color: theme.colors.border),
          Padding(padding: contentPadding, child: child),
        ],
      ),
    );
  }
}

class AppEmptyState extends StatelessWidget {
  const AppEmptyState({
    super.key,
    required this.icon,
    required this.title,
    this.message,
    this.action,
  });

  final List<List<dynamic>> icon;
  final String title;
  final String? message;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final theme = FTheme.of(context);
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 54,
            height: 54,
            decoration: BoxDecoration(
              color: theme.colors.muted,
              borderRadius: theme.style.borderRadius.md,
            ),
            child: Center(
              child: AppIcon(
                icon,
                size: 24,
                color: theme.colors.mutedForeground,
              ),
            ),
          ),
          const SizedBox(height: 14),
          Text(
            title,
            style: theme.typography.body.md.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
          if (message != null) ...[
            const SizedBox(height: 4),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Text(
                message!,
                textAlign: TextAlign.center,
                style: theme.typography.body.sm.copyWith(
                  color: theme.colors.mutedForeground,
                ),
              ),
            ),
          ],
          if (action != null) ...[const SizedBox(height: 18), action!],
        ],
      ),
    );
  }
}

class AppErrorBanner extends StatelessWidget {
  const AppErrorBanner({super.key, required this.message, this.onDismiss});

  final String message;
  final VoidCallback? onDismiss;

  @override
  Widget build(BuildContext context) {
    final theme = FTheme.of(context);
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
      decoration: BoxDecoration(
        color: theme.colors.error.withValues(alpha: 0.08),
        borderRadius: theme.style.borderRadius.sm,
        border: Border.all(color: theme.colors.error.withValues(alpha: 0.35)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: AppIcon(
              HugeIcons.strokeRoundedAlertCircle,
              size: 16,
              color: theme.colors.error,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: theme.typography.body.sm.copyWith(
                color: theme.colors.error,
              ),
            ),
          ),
          if (onDismiss != null)
            FTooltip(
              tipBuilder: (context, _) => const Text('Dismiss'),
              child: FButton.icon(
                onPress: onDismiss,
                variant: FButtonVariant.ghost,
                size: FButtonSizeVariant.xs,
                child: AppIcon(
                  HugeIcons.strokeRoundedCancel01,
                  size: 14,
                  color: theme.colors.error,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

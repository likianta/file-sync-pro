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
    // Fira Code ligatures merge sequences such as `<=` into one glyph, which
    // makes paths and log lines ambiguous.
    fontFeatures: const [
      FontFeature.disable('liga'),
      FontFeature.disable('calt'),
    ],
  );
}

/// The default height for buttons, selects, inputs and similar controls.
const appControlHeight = 32.0;

/// The default text field size, which is exactly [appControlHeight] high.
const appFieldSize = FTextFieldSizeVariant.sm;

/// Shared button metrics: 32pt high and 16pt horizontal padding.
const appButtonStyle = FButtonStyleDelta.delta(
  contentStyle: FButtonContentStyleDelta.delta(
    padding: EdgeInsetsGeometryDelta.value(
      EdgeInsets.symmetric(horizontal: 16, vertical: 8),
    ),
    constraints: BoxConstraints(minHeight: appControlHeight),
  ),
  iconContentStyle: FButtonIconContentStyleDelta.delta(
    padding: EdgeInsetsGeometryDelta.value(EdgeInsets.all(8)),
    constraints: BoxConstraints(
      minWidth: appControlHeight,
      maxWidth: appControlHeight,
      minHeight: appControlHeight,
      maxHeight: appControlHeight,
    ),
  ),
);

/// A [FButton] using the app-wide 32pt metrics.
class AppButton extends StatelessWidget {
  const AppButton({
    super.key,
    required this.onPress,
    this.variant = FButtonVariant.primary,
    this.prefix,
    this.suffix,
    this.child,
    this.mainAxisSize = MainAxisSize.max,
    this.mainAxisAlignment = MainAxisAlignment.center,
    this.tooltip,
    this.style,
  });

  final VoidCallback? onPress;
  final FButtonVariant variant;
  final Widget? prefix;
  final Widget? suffix;
  final Widget? child;
  final MainAxisSize mainAxisSize;
  final MainAxisAlignment mainAxisAlignment;
  final String? tooltip;

  /// Extra style applied after the app metrics, e.g. a solid danger fill.
  final FButtonStyleDelta? style;

  @override
  Widget build(BuildContext context) {
    final button = FButton(
      onPress: onPress,
      variant: variant,
      size: FButtonSizeVariant.md,
      style: style == null ? appButtonStyle : _AppButtonStyle(style!),
      prefix: prefix,
      suffix: suffix,
      mainAxisSize: mainAxisSize,
      mainAxisAlignment: mainAxisAlignment,
      child: child,
    );
    if (tooltip == null) return button;
    return FTooltip(tipBuilder: (context, _) => Text(tooltip!), child: button);
  }
}

/// Applies [extra] on top of the shared [appButtonStyle] metrics.
final class _AppButtonStyle implements FButtonStyleDelta {
  const _AppButtonStyle(this.extra);

  final FButtonStyleDelta extra;

  @override
  FButtonStyle call(FButtonStyle value) => extra(appButtonStyle(value));
}

/// A solid red button used for destructive confirmations.
FButtonStyleDelta appDangerButtonStyle(BuildContext context) {
  final theme = FTheme.of(context);
  final colors = theme.colors;
  final radius = theme.style.borderRadius.md;

  Decoration decoration(Color color) => ShapeDecoration(
    shape: RoundedSuperellipseBorder(borderRadius: radius),
    color: color,
  );

  return FButtonStyleDelta.delta(
    decoration: FVariants(
      decoration(colors.error),
      variants: {
        [FTappableVariant.hovered, FTappableVariant.pressed]: decoration(
          colors.hover(colors.error),
        ),
        [FTappableVariant.disabled]: decoration(colors.disable(colors.error)),
      },
    ),
  );
}

/// A 32x32 icon-only [FButton] using the app-wide metrics.
class AppIconButton extends StatelessWidget {
  const AppIconButton({
    super.key,
    required this.onPress,
    required this.icon,
    this.tooltip,
    this.variant = FButtonVariant.ghost,
    this.iconSize = 16,
    this.color,
    this.selected = false,
  });

  final VoidCallback? onPress;
  final List<List<dynamic>> icon;
  final String? tooltip;
  final FButtonVariant variant;
  final double iconSize;
  final Color? color;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final button = FButton.icon(
      onPress: onPress,
      variant: variant,
      size: FButtonSizeVariant.md,
      style: appButtonStyle,
      selected: selected,
      child: AppIcon(icon, size: iconSize, color: color),
    );
    if (tooltip == null) return button;
    return FTooltip(tipBuilder: (context, _) => Text(tooltip!), child: button);
  }
}

/// A text field style that renders its content in the monospaced font.
FTextFieldStyleDelta appMonoFieldStyle(
  BuildContext context, {
  double size = 12,
}) {
  return FTextFieldStyleDelta.delta(
    contentTextStyle: FVariantsDelta.delta([
      FVariantOperation.all(
        TextStyleDelta.delta(
          fontFamily: AppFonts.codeFamily,
          fontFamilyFallback: AppFonts.codeFallback,
          fontSize: size,
          color: FTheme.of(context).colors.foreground,
          fontFeatures: const [
            FontFeature.disable('liga'),
            FontFeature.disable('calt'),
          ],
        ),
      ),
    ]),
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
        color: theme.colors.card,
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
            AppIconButton(
              onPress: onDismiss,
              tooltip: 'Dismiss',
              icon: HugeIcons.strokeRoundedCancel01,
              iconSize: 14,
              color: theme.colors.error,
            ),
        ],
      ),
    );
  }
}

/// A select whose trigger reflects hover and press like the toolbar buttons.
///
/// Forui's default trigger only reacts to focus, so the background feedback is
/// added here for every select in the app.
class AppSelect<T> extends StatefulWidget {
  const AppSelect({
    super.key,
    required this.items,
    required this.control,
    this.label,
    this.description,
    this.hint,
    this.enabled = true,
    this.size = appFieldSize,
    this.foreground,
  });

  final Map<String, T> items;
  final FSelectControl<T> control;
  final Widget? label;
  final Widget? description;
  final String? hint;
  final bool enabled;
  final FTextFieldSizeVariant size;

  /// Optional color for the selected value, e.g. a destructive mode.
  final Color? foreground;

  @override
  State<AppSelect<T>> createState() => _AppSelectState<T>();
}

class _AppSelectState<T> extends State<AppSelect<T>> {
  bool _open = false;

  late final FPopoverControl _popoverControl = FPopoverControl.managed(
    onChange: (open) {
      if (open == _open || !mounted) return;
      setState(() => _open = open);
    },
  );

  @override
  Widget build(BuildContext context) {
    return FSelect<T>(
      items: widget.items,
      control: widget.control,
      label: widget.label,
      description: widget.description,
      hint: widget.hint,
      enabled: widget.enabled,
      size: widget.size,
      popoverControl: _popoverControl,
      suffixBuilder: (context, style, variants) => Padding(
        padding: const EdgeInsetsDirectional.only(end: 8),
        child: AnimatedRotation(
          turns: _open ? 0.5 : 0,
          duration: const Duration(milliseconds: 150),
          curve: Curves.easeOutCubic,
          child: IconTheme(
            data: style.iconStyle.resolve(variants),
            child: FTheme.of(context).icons.chevronDown(context),
          ),
        ),
      ),
      style: appSelectStyle(
        context,
        foreground: widget.foreground,
        open: _open,
      ),
    );
  }
}

/// Trigger style for [AppSelect].
///
/// [open] keeps the secondary fill while the menu is shown, since the trigger
/// itself no longer reports a pressed state once the pointer is released.
FSelectStyle appSelectStyle(
  BuildContext context, {
  Color? foreground,
  bool open = false,
}) {
  final theme = FTheme.of(context);
  final colors = theme.colors;
  final fill =
      FVariants<FTextFieldVariantConstraint, FTextFieldVariant, Color?, Delta>(
        open ? colors.secondary : colors.card,
        variants: {
          [FTextFieldVariant.disabled]: colors.disable(colors.card),
          [FTextFieldVariant.hovered]: colors.secondary,
          [FTextFieldVariant.pressed]: colors.secondary,
        },
      );

  final sizes = theme.selectStyle.fieldStyles;
  FTextFieldStyle transform(FTextFieldStyle field) {
    final next = field.copyWith(color: fill);
    if (foreground == null) return next;
    return next.copyWith(
      contentTextStyle: next.contentTextStyle.apply([
        FVariantOperation.all(TextStyleDelta.delta(color: foreground)),
      ]),
    );
  }

  return theme.selectStyle.copyWith(
    fieldStyles:
        FVariants<
          FTextFieldSizeVariantConstraint,
          FTextFieldSizeVariant,
          FTextFieldStyle,
          FTextFieldStyleDelta
        >.raw(transform(sizes.base), {
          for (final entry in sizes.variants.entries)
            entry.key: transform(entry.value),
        }),
  );
}

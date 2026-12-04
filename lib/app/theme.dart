import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';

import '../theme/theme.dart';
import 'gui_config.dart';

/// Theme entry points shared by the Forui UI and the remaining Material bits
/// (scrollbars, selection handles, platform menus).
abstract final class AppTheme {
  static FThemeData get light => lightTheme;

  static FThemeData get dark => darkTheme;

  static final ThemeData materialLight = _material(lightColors);

  static final ThemeData materialDark = _material(darkColors);

  /// Builds a Material theme that mirrors the Forui tokens, so the few
  /// Material widgets still in use blend in with the Forui surface.
  static ThemeData _material(FColors colors) {
    final brightness = colors.brightness;
    final scheme =
        ColorScheme.fromSeed(
          seedColor: colors.primary,
          brightness: brightness,
        ).copyWith(
          primary: colors.primary,
          onPrimary: colors.primaryForeground,
          secondary: colors.secondary,
          onSecondary: colors.secondaryForeground,
          surface: colors.background,
          onSurface: colors.foreground,
          surfaceContainerHighest: colors.muted,
          onSurfaceVariant: colors.mutedForeground,
          outlineVariant: colors.border,
          error: colors.error,
          onError: colors.errorForeground,
        );

    final base = ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
      fontFamily: AppFonts.uiFamily,
      fontFamilyFallback: AppFonts.uiFallback,
      scaffoldBackgroundColor: colors.background,
      canvasColor: colors.background,
      dividerColor: colors.border,
      splashFactory: NoSplash.splashFactory,
      highlightColor: Colors.transparent,
      hoverColor: colors.muted,
      focusColor: Colors.transparent,
    );

    return base.copyWith(
      textTheme: base.textTheme.apply(
        bodyColor: colors.foreground,
        displayColor: colors.foreground,
        fontFamily: AppFonts.uiFamily,
        fontFamilyFallback: AppFonts.uiFallback,
      ),
      tooltipTheme: TooltipThemeData(
        waitDuration: const Duration(milliseconds: 350),
        textStyle: TextStyle(fontSize: 11, color: colors.primaryForeground),
        decoration: BoxDecoration(
          color: colors.foreground.withValues(alpha: 0.92),
          borderRadius: BorderRadius.circular(6),
        ),
      ),
      scrollbarTheme: ScrollbarThemeData(
        thickness: const WidgetStatePropertyAll(6),
        radius: const Radius.circular(3),
        thumbColor: WidgetStatePropertyAll(
          colors.mutedForeground.withValues(alpha: 0.35),
        ),
      ),
      textSelectionTheme: TextSelectionThemeData(
        cursorColor: colors.primary,
        selectionColor: colors.primary.withValues(alpha: 0.22),
        selectionHandleColor: colors.primary,
      ),
    );
  }
}

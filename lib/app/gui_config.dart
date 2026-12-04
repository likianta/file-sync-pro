import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

/// User-editable GUI settings, loaded from `tool/gui.config.json` at startup.
///
/// Every field is optional. A missing field falls back to [defaults] for the
/// current platform.
@immutable
final class GuiConfig {
  const GuiConfig({this.fontFamily, this.codeFontFamily});

  /// Font used for all UI text. Null means the platform's system default.
  final String? fontFamily;

  /// Font used for paths, logs, diffs and other monospaced text.
  final String? codeFontFamily;

  static GuiConfig get defaults => switch (defaultTargetPlatform) {
    TargetPlatform.windows => const GuiConfig(
      fontFamily: 'HarmonyOS Sans SC Medium',
      codeFontFamily: 'Fira Code Retina',
    ),
    _ => const GuiConfig(),
  };

  Map<String, Object?> toJson() => {
    if (fontFamily != null) 'fontFamily': fontFamily,
    if (codeFontFamily != null) 'codeFontFamily': codeFontFamily,
  };

  static GuiConfig? _parse(Map<String, Object?> json) {
    String? read(String key) {
      final value = json[key];
      if (value is! String) return null;
      final trimmed = value.trim();
      return trimmed.isEmpty ? null : trimmed;
    }

    return GuiConfig(
      fontFamily: read('fontFamily'),
      codeFontFamily: read('codeFontFamily'),
    );
  }

  /// Reads [path], creating it with the platform defaults when missing.
  ///
  /// A malformed file never blocks startup; the defaults are used instead and
  /// the file is left untouched so the user can fix it.
  static Future<GuiConfig> load(String path) async {
    final file = File(path);
    try {
      if (await file.exists()) {
        final decoded = jsonDecode(await file.readAsString());
        if (decoded is Map<String, Object?>) {
          return _parse(decoded) ?? defaults;
        }
        return defaults;
      }
    } catch (error) {
      debugPrint('Cannot read $path: $error');
      return defaults;
    }

    final config = defaults;
    if (config.fontFamily == null && config.codeFontFamily == null) {
      return config;
    }
    try {
      await file.parent.create(recursive: true);
      await file.writeAsString(
        '${const JsonEncoder.withIndent('  ').convert(config.toJson())}\n',
        flush: true,
      );
    } catch (error) {
      debugPrint('Cannot write $path: $error');
    }
    return config;
  }
}

/// Resolved font families used by the Forui theme and monospaced text.
///
/// [configure] must run before the first theme access.
abstract final class AppFonts {
  static String _uiFamily = _platformUiFamily;
  static String _codeFamily = _platformCodeFamily;
  static List<String> _uiFallback = _platformUiFallback;
  static List<String> _codeFallback = _platformCodeFallback;

  static void configure(GuiConfig config) {
    final ui = config.fontFamily;
    if (ui != null) {
      _uiFamily = ui;
      _uiFallback = [
        if (ui != 'HarmonyOS Sans SC') 'HarmonyOS Sans SC',
        ..._platformUiFallback.where((family) => family != ui),
      ];
    }

    final code = config.codeFontFamily;
    if (code != null) {
      _codeFamily = code;
      _codeFallback = [
        if (code != 'Fira Code') 'Fira Code',
        ..._platformCodeFallback.where((family) => family != code),
      ];
    }
  }

  static String get uiFamily => _uiFamily;

  static List<String> get uiFallback => _uiFallback;

  static String get codeFamily => _codeFamily;

  static List<String> get codeFallback => _codeFallback;

  static String get _platformUiFamily => switch (defaultTargetPlatform) {
    TargetPlatform.windows => 'Segoe UI',
    TargetPlatform.macOS => '.AppleSystemUIFont',
    TargetPlatform.iOS => '.SF UI Text',
    TargetPlatform.android => 'Roboto',
    _ => 'Noto Sans',
  };

  static String get _platformCodeFamily => switch (defaultTargetPlatform) {
    TargetPlatform.windows => 'Consolas',
    TargetPlatform.macOS => 'Menlo',
    TargetPlatform.iOS => 'Menlo',
    TargetPlatform.android => 'monospace',
    _ => 'Noto Sans Mono',
  };

  /// Families appended after the UI font so CJK glyphs never fall back to
  /// tofu boxes.
  static List<String> get _platformUiFallback =>
      switch (defaultTargetPlatform) {
        TargetPlatform.windows => const [
          'Microsoft YaHei UI',
          'Microsoft YaHei',
          'Noto Sans SC',
        ],
        TargetPlatform.macOS => const [
          'PingFang SC',
          'Helvetica Neue',
          'Noto Sans SC',
        ],
        TargetPlatform.iOS => const ['PingFang SC', 'Noto Sans SC'],
        TargetPlatform.android => const ['Noto Sans CJK SC', 'Noto Sans SC'],
        _ => const ['Noto Sans CJK SC', 'Noto Sans SC', 'DejaVu Sans'],
      };

  static List<String> get _platformCodeFallback =>
      switch (defaultTargetPlatform) {
        TargetPlatform.windows => const [
          'Cascadia Mono',
          'Consolas',
          'Microsoft YaHei UI',
        ],
        TargetPlatform.macOS => const ['SF Mono', 'Menlo', 'PingFang SC'],
        TargetPlatform.iOS => const ['Menlo', 'PingFang SC'],
        TargetPlatform.android => const ['Roboto Mono', 'Noto Sans CJK SC'],
        _ => const [
          'Noto Sans Mono',
          'Noto Sans Mono CJK SC',
          'DejaVu Sans Mono',
          'Noto Sans CJK SC',
        ],
      };
}

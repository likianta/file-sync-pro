import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';

import 'home_shell.dart';
import 'theme.dart';

class FileSyncProApp extends StatefulWidget {
  const FileSyncProApp({
    super.key,
    required this.projectRoot,
    required this.clientConfigPath,
    required this.serverConfigPath,
  });

  final String projectRoot;
  final String clientConfigPath;
  final String serverConfigPath;

  @override
  State<FileSyncProApp> createState() => _FileSyncProAppState();
}

class _FileSyncProAppState extends State<FileSyncProApp> {
  late ThemeMode _mode =
      WidgetsBinding.instance.platformDispatcher.platformBrightness ==
          Brightness.dark
      ? ThemeMode.dark
      : ThemeMode.light;

  void _toggleTheme() {
    setState(() {
      _mode = _mode == ThemeMode.dark ? ThemeMode.light : ThemeMode.dark;
    });
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'File Sync Pro',
      debugShowCheckedModeBanner: false,
      themeMode: _mode,
      theme: AppTheme.materialLight,
      darkTheme: AppTheme.materialDark,
      builder: (context, child) => FTheme(
        data: _mode == ThemeMode.dark ? AppTheme.dark : AppTheme.light,
        child: FToaster(
          child: FTooltipGroup(child: child ?? const SizedBox.shrink()),
        ),
      ),
      home: HomeShell(
        projectRoot: widget.projectRoot,
        clientConfigPath: widget.clientConfigPath,
        serverConfigPath: widget.serverConfigPath,
        isDark: _mode == ThemeMode.dark,
        onToggleTheme: _toggleTheme,
      ),
    );
  }
}

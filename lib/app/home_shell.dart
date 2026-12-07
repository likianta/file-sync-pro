import 'package:flutter/foundation.dart';
import 'package:forui/forui.dart';
import 'package:hugeicons/hugeicons.dart';
import 'package:material_ui/material_ui.dart';

import '../features/server/presentation/file_server_page.dart';
import '../features/sync/application/sync_config_store.dart';
import '../features/sync/presentation/devices_page.dart';
import '../features/sync/presentation/sync_workspace_page.dart';
import 'debug_mode.dart';
import 'ui.dart';

class HomeShell extends StatefulWidget {
  const HomeShell({
    super.key,
    required this.projectRoot,
    required this.clientConfigPath,
    required this.serverConfigPath,
    required this.isDark,
    required this.onToggleTheme,
  });

  final String projectRoot;
  final String clientConfigPath;
  final String serverConfigPath;
  final bool isDark;
  final VoidCallback onToggleTheme;

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  late int _index;
  late final SyncConfigStore _store;

  static const _destinations = [
    (label: 'Sync', icon: HugeIcons.strokeRoundedFolderSync),
    (label: 'Devices', icon: HugeIcons.strokeRoundedComputer),
    (label: 'File server', icon: HugeIcons.strokeRoundedServerStack01),
  ];

  @override
  void initState() {
    super.initState();
    _index = defaultTargetPlatform == TargetPlatform.windows ? 2 : 0;
    _store = SyncConfigStore(
      path: widget.clientConfigPath,
      projectRoot: widget.projectRoot,
    );
    _store.load();
  }

  @override
  void dispose() {
    _store.dispose();
    super.dispose();
  }

  void _toggleDebug() {
    appDebugMode.value = !appDebugMode.value;
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    return FScaffold(
      childPad: false,
      child: Column(
        children: [
          _TopBar(
            destinations: _destinations,
            index: _index,
            onSelect: (index) => setState(() => _index = index),
            isDark: widget.isDark,
            onToggleTheme: widget.onToggleTheme,
            debug: appDebugMode.value,
            onToggleDebug: _toggleDebug,
          ),
          Expanded(
            child: IndexedStack(
              index: _index,
              children: [
                SyncWorkspacePage(store: _store),
                DevicesPage(store: _store),
                FileServerPage(
                  configPath: widget.serverConfigPath,
                  projectRoot: widget.projectRoot,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// App bar with the page tabs and the theme toggle.
class _TopBar extends StatelessWidget {
  const _TopBar({
    required this.destinations,
    required this.index,
    required this.onSelect,
    required this.isDark,
    required this.onToggleTheme,
    required this.debug,
    required this.onToggleDebug,
  });

  final List<({String label, List<List<dynamic>> icon})> destinations;
  final int index;
  final ValueChanged<int> onSelect;
  final bool isDark;
  final VoidCallback onToggleTheme;
  final bool debug;
  final VoidCallback onToggleDebug;

  @override
  Widget build(BuildContext context) {
    final theme = FTheme.of(context);
    return Container(
      height: 56,
      padding: const EdgeInsets.only(left: 16, right: 12),
      decoration: BoxDecoration(
        color: theme.colors.card,
        border: Border(bottom: BorderSide(color: theme.colors.border)),
      ),
      child: Row(
        children: [
          for (var i = 0; i < destinations.length; i++)
            _TabItem(
              key: ValueKey<String>('nav.${destinations[i].label}'),
              label: destinations[i].label,
              icon: destinations[i].icon,
              selected: index == i,
              onPress: () => onSelect(i),
            ),
          const Spacer(),
          Container(
            width: 6,
            height: 6,
            decoration: const BoxDecoration(
              color: Color(0xFF2EA121),
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 6),
          Text(
            'v0.3.0 · desktop',
            style: theme.typography.body.xs2.copyWith(
              color: theme.colors.mutedForeground,
            ),
          ),
          const SizedBox(width: 8),
          AppIconButton(
            key: const ValueKey<String>('nav.toggleDebug'),
            onPress: onToggleDebug,
            tooltip: debug ? 'Disable debug mode' : 'Enable debug mode',
            icon: HugeIcons.strokeRoundedBug01,
            iconSize: 16,
            variant: debug ? FButtonVariant.primary : FButtonVariant.ghost,
            color: debug ? theme.colors.primaryForeground : null,
          ),
          const SizedBox(width: 8),
          AppIconButton(
            key: const ValueKey<String>('nav.toggleTheme'),
            onPress: onToggleTheme,
            tooltip: isDark ? 'Light mode' : 'Dark mode',
            icon: isDark
                ? HugeIcons.strokeRoundedSun01
                : HugeIcons.strokeRoundedMoon02,
            iconSize: 16,
          ),
        ],
      ),
    );
  }
}

class _TabItem extends StatelessWidget {
  const _TabItem({
    super.key,
    required this.label,
    required this.icon,
    required this.selected,
    required this.onPress,
  });

  final String label;
  final List<List<dynamic>> icon;
  final bool selected;
  final VoidCallback onPress;

  @override
  Widget build(BuildContext context) {
    final theme = FTheme.of(context);
    return FTappable(
      selected: selected,
      onPress: onPress,
      builder: (context, variants, _) {
        final hovered = variants.contains(FTappableVariant.hovered);
        final pressed = variants.contains(FTappableVariant.pressed);
        final foreground = selected
            ? theme.colors.primary
            : theme.colors.mutedForeground;

        return Container(
          height: 56,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          decoration: BoxDecoration(
            color: pressed
                ? theme.colors.secondary
                : hovered
                ? theme.colors.secondary.withValues(alpha: 0.6)
                : Colors.transparent,
            border: Border(
              bottom: BorderSide(
                color: selected ? theme.colors.primary : Colors.transparent,
                width: 2,
              ),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              AppIcon(icon, size: 15, color: foreground),
              const SizedBox(width: 7),
              Text(
                label,
                style: theme.typography.body.sm.copyWith(
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                  color: foreground,
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

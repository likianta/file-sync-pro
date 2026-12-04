import 'package:flutter/foundation.dart';
import 'package:forui/forui.dart';
import 'package:hugeicons/hugeicons.dart';
import 'package:material_ui/material_ui.dart';

import '../features/server/presentation/file_server_page.dart';
import '../features/sync/application/sync_config_store.dart';
import '../features/sync/presentation/devices_page.dart';
import '../features/sync/presentation/sync_workspace_page.dart';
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

  @override
  Widget build(BuildContext context) {
    final theme = FTheme.of(context);
    return FScaffold(
      childPad: false,
      sidebar: FSidebar(
        style: FSidebarStyleDelta.delta(
          constraints: const BoxConstraints.tightFor(width: 232),
          decoration: DecorationDelta.shapeDelta(color: theme.colors.card),
          // Items sit on the white sidebar; hover and selection use Mist so
          // they stay visible.
          groupStyle: FSidebarGroupStyleDelta.delta(
            itemStyle: FSidebarItemStyleDelta.delta(
              backgroundColor:
                  FVariants<
                    FTappableVariantConstraint,
                    FTappableVariant,
                    Color,
                    Delta
                  >(
                    theme.colors.card,
                    variants: {
                      [
                        FTappableVariant.selected,
                        FTappableVariant.hovered,
                        FTappableVariant.pressed,
                      ]: theme.colors.secondary,
                      [FTappableVariant.disabled]: theme.colors.card,
                    },
                  ),
            ),
          ),
          headerPadding: const EdgeInsetsGeometryDelta.value(
            EdgeInsets.fromLTRB(16, 18, 16, 10),
          ),
          contentPadding: const EdgeInsetsGeometryDelta.value(
            EdgeInsets.fromLTRB(10, 0, 10, 0),
          ),
          footerPadding: const EdgeInsetsGeometryDelta.value(
            EdgeInsets.fromLTRB(12, 8, 12, 14),
          ),
        ),
        header: const _Brand(),
        footer: _SidebarFooter(
          isDark: widget.isDark,
          onToggleTheme: widget.onToggleTheme,
        ),
        children: [
          FSidebarGroup(
            label: Text(
              'WORKSPACE',
              style: theme.typography.body.xs2.copyWith(
                fontWeight: FontWeight.w600,
                letterSpacing: 1.1,
                color: theme.colors.mutedForeground,
              ),
            ),
            children: [
              for (var i = 0; i < _destinations.length; i++)
                FSidebarItem(
                  key: ValueKey<String>('nav.${_destinations[i].label}'),
                  icon: AppIcon(
                    _destinations[i].icon,
                    size: 18,
                    color: _index == i
                        ? theme.colors.primary
                        : theme.colors.mutedForeground,
                  ),
                  label: Text(_destinations[i].label),
                  selected: _index == i,
                  onPress: () => setState(() => _index = i),
                ),
            ],
          ),
        ],
      ),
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
    );
  }
}

class _Brand extends StatelessWidget {
  const _Brand();

  @override
  Widget build(BuildContext context) {
    final theme = FTheme.of(context);
    return Row(
      children: [
        Container(
          width: 32,
          height: 32,
          decoration: BoxDecoration(
            color: theme.colors.primary,
            borderRadius: BorderRadius.circular(9),
          ),
          child: Center(
            child: HugeIcon(
              icon: HugeIcons.strokeRoundedExchange01,
              size: 18,
              color: theme.colors.primaryForeground,
              strokeWidth: 1.9,
            ),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'File Sync Pro',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.typography.body.sm.copyWith(
                  fontWeight: FontWeight.w600,
                  letterSpacing: -0.2,
                ),
              ),
              Text(
                'LAN file sync',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.typography.body.xs2.copyWith(
                  color: theme.colors.mutedForeground,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _SidebarFooter extends StatelessWidget {
  const _SidebarFooter({required this.isDark, required this.onToggleTheme});

  final bool isDark;
  final VoidCallback onToggleTheme;

  @override
  Widget build(BuildContext context) {
    final theme = FTheme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        AppButton(
          key: const ValueKey<String>('nav.toggleTheme'),
          onPress: onToggleTheme,
          variant: FButtonVariant.ghost,
          mainAxisAlignment: MainAxisAlignment.start,
          prefix: AppIcon(
            isDark
                ? HugeIcons.strokeRoundedSun01
                : HugeIcons.strokeRoundedMoon02,
            size: 16,
          ),
          child: Text(isDark ? 'Light mode' : 'Dark mode'),
        ),
        const SizedBox(height: 8),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Row(
            children: [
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
            ],
          ),
        ),
      ],
    );
  }
}

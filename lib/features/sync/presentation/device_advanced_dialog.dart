import 'package:forui/forui.dart';
import 'package:hugeicons/hugeicons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/ui.dart';
import '../application/sync_client_config.dart';
import '../application/sync_config_store.dart';

/// Full settings for one device. Name and address live on the card; this
/// dialog holds the rarely used fields and the remove action.
Future<void> showDeviceAdvancedDialog({
  required BuildContext context,
  required SyncConfigStore store,
  required SyncDeviceEntry device,
}) {
  return showFDialog<void>(
    context: context,
    builder: (context, style, animation) => FDialog(
      key: const ValueKey<String>('devices.advanced.dialog'),
      builder: (context, style) =>
          _DeviceAdvancedDialog(store: store, device: device),
    ),
  );
}

class _DeviceAdvancedDialog extends StatefulWidget {
  const _DeviceAdvancedDialog({required this.store, required this.device});

  final SyncConfigStore store;
  final SyncDeviceEntry device;

  @override
  State<_DeviceAdvancedDialog> createState() => _DeviceAdvancedDialogState();
}

class _DeviceAdvancedDialogState extends State<_DeviceAdvancedDialog> {
  late SyncDeviceType _type = widget.device.type;
  late final TextEditingController _token = TextEditingController(
    text: widget.device.token,
  );

  @override
  void dispose() {
    _token.dispose();
    super.dispose();
  }

  void _save() {
    widget.store.updateDevice(
      widget.device.copyWith(type: _type, token: _token.text.trim()),
    );
    Navigator.of(context).pop();
  }

  Future<void> _remove() async {
    final confirmed = await showFDialog<bool>(
      context: context,
      builder: (context, style, animation) => FDialog(
        builder: (context, style) => Padding(
          padding: const EdgeInsets.all(22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Remove device?',
                style: FTheme.of(context).typography.body.md
                    .copyWith(fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 8),
              Text(
                '${widget.device.name} and its '
                '${widget.device.pairs.length} pair(s) will be removed from '
                'this config. Files are untouched.',
                style: FTheme.of(context).typography.body.sm
                    .copyWith(color: FTheme.of(context).colors.mutedForeground),
              ),
              const SizedBox(height: 20),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  AppButton(
                    onPress: () => Navigator.of(context).pop(false),
                    variant: FButtonVariant.ghost,
                    child: const Text('Cancel'),
                  ),
                  const SizedBox(width: 8),
                  AppButton(
                    key: const ValueKey<String>(
                      'devices.advanced.remove.confirm',
                    ),
                    onPress: () => Navigator.of(context).pop(true),
                    variant: FButtonVariant.destructive,
                    child: const Text('Remove'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    if (confirmed != true || !mounted) return;
    widget.store.removeDevice(widget.device.id);
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final theme = FTheme.of(context);
    final device = widget.device;
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 460),
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(22),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(
                    color: theme.colors.primary.withValues(alpha: 0.1),
                    borderRadius: theme.style.borderRadius.xs,
                  ),
                  child: Center(
                    child: AppIcon(
                      HugeIcons.strokeRoundedSettings02,
                      size: 17,
                      color: theme.colors.primary,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Text(
                  'Advanced settings',
                  style: theme.typography.body.md.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              'Device name and address are edited on the card. The type is '
              'only a fallback; the access token is required when the peer '
              'enforces one.',
              style: theme.typography.body.sm.copyWith(
                color: theme.colors.mutedForeground,
              ),
            ),
            const SizedBox(height: 18),
            FSelect<SyncDeviceType>(
              key: const ValueKey<String>('devices.advanced.type'),
              control: FSelectControl<SyncDeviceType>.lifted(
                value: _type,
                onChange: (value) {
                  if (value == null) return;
                  setState(() => _type = value);
                },
              ),
              items: {
                for (final type in SyncDeviceType.values) type.label: type,
              },
              label: const Text('Device type (fallback)'),
              size: appFieldSize,
            ),
            const SizedBox(height: 14),
            FTextField(
              key: const ValueKey<String>('devices.advanced.token'),
              control: FTextFieldControl.managed(controller: _token),
              size: appFieldSize,
              obscureText: true,
              label: const Text('Access token'),
              description: const Text(
                'Used for reachability checks and syncing.',
              ),
            ),
            const SizedBox(height: 14),
            _ReadOnlyField(label: 'Device id', value: device.id),
            if (device.platform != null) ...[
              const SizedBox(height: 10),
              _ReadOnlyField(
                label: 'Reported platform',
                value: device.platform!.label,
              ),
            ],
            const SizedBox(height: 10),
            _ReadOnlyField(
              label: 'Host type',
              value: device.isLocal ? 'Local' : 'Remote',
            ),
            const SizedBox(height: 22),
            Row(
              children: [
                AppButton(
                  key: const ValueKey<String>('devices.advanced.remove'),
                  onPress: _remove,
                  variant: FButtonVariant.ghost,
                  prefix: AppIcon(
                    HugeIcons.strokeRoundedDelete02,
                    size: 14,
                    color: theme.colors.error,
                  ),
                  child: Text(
                    'Remove device',
                    style: TextStyle(color: theme.colors.error),
                  ),
                ),
                const Spacer(),
                AppButton(
                  key: const ValueKey<String>('devices.advanced.cancel'),
                  onPress: () => Navigator.of(context).pop(),
                  variant: FButtonVariant.ghost,
                  child: const Text('Cancel'),
                ),
                const SizedBox(width: 8),
                AppButton(
                  key: const ValueKey<String>('devices.advanced.save'),
                  onPress: _save,
                  child: const Text('Save'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _ReadOnlyField extends StatelessWidget {
  const _ReadOnlyField({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = FTheme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: theme.colors.muted.withValues(alpha: 0.55),
        borderRadius: theme.style.borderRadius.xs,
      ),
      child: Row(
        children: [
          Text(
            label,
            style: theme.typography.body.sm.copyWith(
              color: theme.colors.mutedForeground,
            ),
          ),
          const Spacer(),
          Flexible(
            child: Text(
              value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: appMonoStyle(context, size: 11),
            ),
          ),
        ],
      ),
    );
  }
}

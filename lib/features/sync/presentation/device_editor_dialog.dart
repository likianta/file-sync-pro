import 'package:forui/forui.dart';
import 'package:hugeicons/hugeicons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/ui.dart';
import '../../transport/http_transport.dart';
import '../application/sync_client_config.dart';

final class DeviceEditorResult {
  const DeviceEditorResult({
    required this.name,
    required this.host,
    required this.port,
    required this.hostType,
    this.token = '',
    this.platform,
  });

  final String name;
  final String host;
  final int port;
  final SyncHostType hostType;

  /// Access token the peer requires; stored per device.
  final String token;

  /// Platform reported by the peer while detecting access, if any.
  final SyncDeviceType? platform;
}

Future<DeviceEditorResult?> showDeviceEditorDialog({
  required BuildContext context,
  required Set<String> existingNames,
}) {
  return showFDialog<DeviceEditorResult>(
    context: context,
    barrierDismissible: false,
    builder: (context, style, animation) => FDialog(
      builder: (context, style) =>
          _DeviceEditorDialog(existingNames: existingNames),
    ),
  );
}

class _DeviceEditorDialog extends StatefulWidget {
  const _DeviceEditorDialog({required this.existingNames});

  final Set<String> existingNames;

  @override
  State<_DeviceEditorDialog> createState() => _DeviceEditorDialogState();
}

class _DeviceEditorDialogState extends State<_DeviceEditorDialog> {
  final TextEditingController _name = TextEditingController();
  final TextEditingController _address = TextEditingController();
  final TextEditingController _token = TextEditingController();

  List<String> _mounts = const [];
  SyncDeviceType? _platform;
  bool _detecting = false;
  String? _detectError;

  @override
  void dispose() {
    _name.dispose();
    _address.dispose();
    _token.dispose();
    super.dispose();
  }

  String? get _nameError {
    final value = _name.text.trim();
    if (value.isEmpty) return 'Device name is required.';
    if (widget.existingNames.contains(value)) {
      return 'A device with this name already exists.';
    }
    return null;
  }

  String? get _addressError {
    final value = _address.text.trim();
    if (value.isEmpty) return 'Address is required.';
    final (host, port) = SyncDeviceEntry.parseAddress(value);
    if (host.isEmpty) return 'Invalid address.';
    if (port <= 0 || port > 65535) return 'Port must be between 1 and 65535.';
    return null;
  }

  bool get _canConfirm => _nameError == null && _addressError == null;

  Future<void> _detectAccess() async {
    if (_detecting) return;
    if (_addressError != null) {
      setState(() => _detectError = _addressError);
      return;
    }

    final (host, port) = SyncDeviceEntry.parseAddress(_address.text);
    final transport = HttpTransport(
      baseUrl: 'http://$host:$port',
      token: _token.text.trim(),
      timeout: const Duration(seconds: 15),
    );

    setState(() {
      _detecting = true;
      _detectError = null;
    });

    try {
      final json = await transport.getJson('');
      if (!mounted) return;
      final mounts = json['mounts'];
      final names = mounts is List
          ? mounts.whereType<String>().toList(growable: false)
          : const <String>[];
      var platform = SyncDeviceType.tryParse(json['platform']);
      if (platform == null && names.isNotEmpty) {
        final info = await transport.getJson('/${names.first}');
        platform = SyncDeviceType.tryParse(info['platform']);
      }
      if (!mounted) return;
      setState(() {
        _platform = platform;
        _mounts = names;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _detectError = error is RemoteException
            ? '${error.statusCode}: ${error.message}'
            : error.toString();
        _mounts = const [];
        _platform = null;
      });
    } finally {
      await transport.close();
      if (mounted) {
        setState(() => _detecting = false);
      }
    }
  }

  void _confirm() {
    final (host, port) = SyncDeviceEntry.parseAddress(_address.text);
    final hostType = host == '127.0.0.1' || host == 'localhost' || host == '::1'
        ? SyncHostType.local
        : SyncHostType.remote;
    Navigator.of(context).pop(
      DeviceEditorResult(
        name: _name.text.trim(),
        host: host,
        port: port,
        hostType: hostType,
        token: _token.text.trim(),
        platform: _platform,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = FTheme.of(context);
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 540),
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
                      HugeIcons.strokeRoundedRouter,
                      size: 17,
                      color: theme.colors.primary,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Text(
                  'Add device',
                  style: theme.typography.body.md.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              'Enter the peer device address and its access token. "Detect '
              'access" verifies the connection and lists its mounts.',
              style: theme.typography.body.sm.copyWith(
                color: theme.colors.mutedForeground,
              ),
            ),
            const SizedBox(height: 18),
            FTextField(
              key: const ValueKey<String>('device.name'),
              control: FTextFieldControl.managed(
                controller: _name,
                onChange: (_) => setState(() {}),
              ),
              size: appFieldSize,
              autofocus: true,
              label: const Text('Device name'),
              hint: "Likianta's Windows Computer in Office",
              error: _nameError == null ? null : Text(_nameError!),
            ),
            const SizedBox(height: 14),
            FTextField(
              key: const ValueKey<String>('device.address'),
              control: FTextFieldControl.managed(
                controller: _address,
                onChange: (_) {
                  setState(() {
                    _mounts = const [];
                    _detectError = null;
                  });
                },
              ),
              size: appFieldSize,
              label: const Text('Address'),
              hint: '47.102.108.149:2160',
              error: _addressError == null ? null : Text(_addressError!),
            ),
            const SizedBox(height: 14),
            FTextField(
              key: const ValueKey<String>('device.token'),
              control: FTextFieldControl.managed(controller: _token),
              size: appFieldSize,
              obscureText: true,
              label: const Text('Access token'),
              hint: '24a3f252df3f151002dd7261036bbbcb54c3efbf214ad04d',
              description: const Text('The token shown on the peer device.'),
            ),
            AnimatedSize(
              duration: const Duration(milliseconds: 200),
              curve: Curves.easeOut,
              alignment: Alignment.topCenter,
              child: _mounts.isEmpty && _detectError == null
                  ? const SizedBox.shrink()
                  : Padding(
                      padding: const EdgeInsets.only(top: 14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (_detectError != null)
                            AppErrorBanner(
                              message: 'Cannot reach device: $_detectError',
                            ),
                          if (_mounts.isNotEmpty) ...[
                            Row(
                              children: [
                                AppIcon(
                                  HugeIcons.strokeRoundedHardDrive,
                                  size: 14,
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  'Available mounts (${_mounts.length})',
                                  style: theme.typography.body.xs2.copyWith(
                                    fontWeight: FontWeight.w600,
                                    color: theme.colors.mutedForeground,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Container(
                              constraints: const BoxConstraints(maxHeight: 112),
                              decoration: BoxDecoration(
                                border: Border.all(color: theme.colors.border),
                                borderRadius: theme.style.borderRadius.sm,
                              ),
                              child: ListView(
                                shrinkWrap: true,
                                padding: const EdgeInsets.all(6),
                                children: [
                                  for (final mount in _mounts)
                                    Padding(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 6,
                                        vertical: 4,
                                      ),
                                      child: Row(
                                        children: [
                                          AppIcon(
                                            HugeIcons.strokeRoundedFolder01,
                                            size: 14,
                                            color: theme.colors.primary,
                                          ),
                                          const SizedBox(width: 7),
                                          Text(
                                            mount,
                                            style: appMonoStyle(
                                              context,
                                              size: 11,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
            ),
            const SizedBox(height: 20),
            Row(
              children: [
                AppButton(
                  key: const ValueKey<String>('device.detect'),
                  onPress: _detecting ? null : _detectAccess,
                  variant: FButtonVariant.outline,
                  prefix: _detecting
                      ? const FCircularProgress.loader(
                          size: FCircularProgressSizeVariant.xs,
                        )
                      : AppIcon(HugeIcons.strokeRoundedWifi01, size: 14),
                  child: Text(_detecting ? 'Detecting...' : 'Detect access'),
                ),
                const Spacer(),
                AppButton(
                  key: const ValueKey<String>('device.cancel'),
                  onPress: () => Navigator.of(context).pop(),
                  variant: FButtonVariant.ghost,
                  child: const Text('Cancel'),
                ),
                const SizedBox(width: 8),
                AppButton(
                  key: const ValueKey<String>('device.confirm'),
                  onPress: _canConfirm ? _confirm : null,
                  child: const Text('Add device'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

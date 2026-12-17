import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/providers.dart';
import '../../../core/services/ble/ble_models.dart';
import '../../../core/services/ble/esp_wifi_transport.dart';
import '../../../shared/widgets/app_snackbar.dart';
import '../../../shared/widgets/page_frame.dart';
import '../../../shared/widgets/text_input_dialog.dart';
import '../../../shared/widgets/ui_components.dart';
import '../../device_onboarding/domain/device_identity.dart';
import '../application/device_connection_controller.dart';
import 'ble_wifi_provision_screen.dart';
import 'iot_wifi_setup_screen.dart';
import 'widgets/gatt_service_card.dart';

class DeviceScreen extends ConsumerWidget {
  const DeviceScreen({
    super.key,
    required this.id,
    required this.name,
    this.hint,
  });

  final String id;
  final String name;
  final DeviceIdentity? hint;

  Future<void> _promptAndWrite(
    BuildContext context,
    DeviceConnectionController controller,
    BluetoothCharacteristic characteristic,
    bool withResponse,
  ) async {
    final result = await showDialog<({String value, bool isUtf8})>(
      context: context,
      builder: (_) => const _WriteCharacteristicDialog(),
    );
    if (result == null) return;
    if (result.isUtf8) {
      await controller.writeUtf8(
        characteristic,
        result.value,
        withResponse: withResponse,
      );
    } else {
      await controller.writeHex(
        characteristic,
        result.value,
        withResponse: withResponse,
      );
    }
  }

  Future<void> _promptAndConfigure(
    BuildContext context,
    WidgetRef ref,
    DeviceConnectionController controller,
  ) async {
    if (ref.read(deviceProtocolProvider) == null) {
      await controller.configure('');
      return;
    }
    final raw = await showDialog<String>(
      context: context,
      builder: (_) => const TextInputDialog(
        title: 'Device configuration',
        label: 'JSON matching the firmware schema',
        multiline: true,
      ),
    );
    if (raw == null) return;
    await controller.configure(raw);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(deviceConnectionProvider(id));
    final controller = ref.read(deviceConnectionProvider(id).notifier);
    final theme = Theme.of(context);

    final canPair =
        state.connected &&
        !state.pairingCompleted &&
        !kIsWeb &&
        defaultTargetPlatform == TargetPlatform.android;
    final canSetUpWifi =
        state.connected &&
        EspWifiTransport.maySupportProvisioning(state.services);
    final showActivity =
        state.connected && state.stage == null && state.message != 'Connected';

    void openWifiSetup() => Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => IotWifiSetupScreen(
          deviceId: id,
          deviceName: name,
          services: state.services,
        ),
      ),
    );

    void openManualWifiSetup() => Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => BleWifiProvisionScreen(
          deviceId: id,
          deviceName: name,
          services: state.services,
        ),
      ),
    );

    return PageFrame(
      title: 'Device details',
      children: [
        SurfacePanel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: theme.colorScheme.primaryContainer,
                      borderRadius: BorderRadius.circular(18),
                    ),
                    child: Icon(
                      Icons.memory_rounded,
                      size: 30,
                      color: theme.colorScheme.primary,
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          name.isEmpty ? 'BLE Device' : name,
                          style: theme.textTheme.titleLarge,
                        ),
                        const SizedBox(height: 8),
                        StatusPill(
                          label: switch (state.stage) {
                            BleConnectionStage.connecting => 'Connecting',
                            BleConnectionStage.pairing => 'Pairing',
                            BleConnectionStage.discovering =>
                              'Loading services',
                            null =>
                              state.connected ? 'Connected' : 'Not connected',
                          },
                          positive: state.connected && state.stage == null,
                        ),
                      ],
                    ),
                  ),
                  if (state.connected && state.stage == null) ...[
                    const SizedBox(width: 8),
                    IconButton.outlined(
                      tooltip: 'Disconnect',
                      onPressed: state.busy
                          ? null
                          : controller.toggleConnection,
                      icon: const Icon(Icons.link_off_rounded),
                    ),
                  ],
                ],
              ),
              if (!state.connected || state.stage != null || canSetUpWifi)
                const SizedBox(height: 20),
              if (state.stage == BleConnectionStage.pairing)
                const Text('Follow the pairing prompt on your phone.')
              else if (state.stage == null && !state.connected)
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: state.busy ? null : controller.toggleConnection,
                    icon: const Icon(Icons.bluetooth_connected_rounded),
                    label: Text(state.hasError ? 'Try again' : 'Connect'),
                  ),
                )
              else if (state.stage == null && canSetUpWifi)
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: state.busy ? null : openWifiSetup,
                    icon: const Icon(Icons.wifi_rounded),
                    label: const Text('Set up Wi-Fi'),
                  ),
                ),
              if (state.busy) ...[
                const SizedBox(height: 16),
                const LinearProgressIndicator(),
              ],
            ],
          ),
        ),
        if (state.hasError || showActivity)
          InfoNotice(
            message: state.message,
            isError: state.hasError,
          ),
        Card(
          child: ExpansionTile(
            shape: const Border(),
            collapsedShape: const Border(),
            leading: const Icon(Icons.info_outline_rounded),
            title: const Text('Device information'),
            childrenPadding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
            children: [
              DetailRow(label: 'Transport ID', value: id),
              const DetailRow(label: 'Identity', value: 'Not authenticated'),
              const Divider(),
              const Text(
                'Pairing and bonding are managed by the OS. A connection alone '
                'does not verify device identity.',
              ),
              if (canPair) ...[
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: state.busy ? null : controller.createBond,
                  icon: const Icon(Icons.bluetooth_rounded),
                  label: const Text('Pair via Bluetooth'),
                ),
              ],
            ],
          ),
        ),
        if (state.connected) ...[
          Card(
            child: ExpansionTile(
              title: const Text('Bluetooth diagnostics'),
              leading: const Icon(Icons.build_outlined),
              childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              children: [
                SectionTitle(
                  'Services & characteristics',
                  trailing: IconButton(
                    tooltip: 'Refresh GATT',
                    onPressed: state.busy || !state.connected
                        ? null
                        : controller.refreshServices,
                    icon: const Icon(Icons.refresh_rounded),
                  ),
                ),
                if (state.services.isEmpty)
                  const EmptyState(
                    icon: Icons.account_tree_outlined,
                    title: 'No GATT services available',
                    message:
                        'Connect first, then refresh if services are missing.',
                  ),
                for (final service in state.services)
                  GattServiceCard(
                    service: service,
                    busy: state.busy,
                    onRead: controller.readCharacteristic,
                    onWrite: (characteristic, withResponse) => _promptAndWrite(
                      context,
                      controller,
                      characteristic,
                      withResponse,
                    ),
                    onSubscribe: controller.subscribe,
                  ),
                if (state.subscribed) ...[
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    onPressed: state.busy ? null : controller.unsubscribe,
                    icon: const Icon(
                      Icons.notifications_off_outlined,
                      size: 18,
                    ),
                    label: const Text('Unsubscribe'),
                  ),
                ],
                if (state.logs.isNotEmpty)
                  SurfacePanel(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        SectionTitle(
                          'GATT log (${state.logs.length})',
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            spacing: 8,
                            children: [
                              IconButton(
                                tooltip: 'Copy GATT log',
                                icon: const Icon(Icons.copy_rounded, size: 18),
                                onPressed: () async {
                                  final text = state.logs
                                      .map(
                                        (e) =>
                                            '[${_formatTime(e.timestamp)}] ${e.directionLabel} '
                                            '${e.characteristicUuid}: ${e.hex}'
                                            '${e.text == null ? '' : ' ("${e.text}")'}',
                                      )
                                      .join('\n');
                                  await Clipboard.setData(
                                    ClipboardData(text: text),
                                  );
                                  if (context.mounted) {
                                    AppSnackBar.success(
                                      context,
                                      'Copied GATT log',
                                    );
                                  }
                                },
                              ),
                              IconButton(
                                tooltip: 'Clear GATT log',
                                icon: const Icon(
                                  Icons.delete_outline,
                                  size: 18,
                                ),
                                onPressed: controller.clearLogs,
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 8),
                        for (final entry in state.logs.take(15))
                          Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '${_formatTime(entry.timestamp)} • ${entry.directionLabel} • ${entry.characteristicUuid}',
                                  style: theme.textTheme.labelSmall,
                                ),
                                SelectableText(
                                  entry.text == null
                                      ? entry.hex
                                      : '${entry.hex}  ("${entry.text}")',
                                  style: const TextStyle(
                                    fontFamily: 'monospace',
                                    fontSize: 12,
                                  ),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: state.busy ? null : controller.checkMtu,
                  icon: const Icon(Icons.swap_horiz_rounded),
                  label: const Text('Check MTU'),
                ),
              ],
            ),
          ),
          Card(
            child: ExpansionTile(
              title: const Text('Advanced setup'),
              leading: const Icon(Icons.tune_rounded),
              childrenPadding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
              children: [
                OutlinedButton(
                  onPressed: state.busy ? null : openManualWifiSetup,
                  child: const Text('Manual Wi-Fi setup'),
                ),
                const SizedBox(height: 8),
                OutlinedButton(
                  onPressed: state.busy
                      ? null
                      : () => _promptAndConfigure(context, ref, controller),
                  child: const Text('Configure device'),
                ),
                const SizedBox(height: 8),
                OutlinedButton(
                  onPressed: state.busy
                      ? null
                      : () => controller.registerDevice(hint: hint),
                  child: const Text('Authenticate & register device'),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

String _formatTime(DateTime t) {
  final local = t.toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(local.hour)}:${two(local.minute)}:${two(local.second)}';
}

class _WriteCharacteristicDialog extends StatefulWidget {
  const _WriteCharacteristicDialog();

  @override
  State<_WriteCharacteristicDialog> createState() =>
      _WriteCharacteristicDialogState();
}

class _WriteCharacteristicDialogState
    extends State<_WriteCharacteristicDialog> {
  final _controller = TextEditingController();
  bool _utf8 = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Write characteristic'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SegmentedButton<bool>(
          segments: const [
            ButtonSegment(value: false, label: Text('HEX')),
            ButtonSegment(value: true, label: Text('UTF-8 Text')),
          ],
          selected: {_utf8},
          onSelectionChanged: (v) => setState(() => _utf8 = v.single),
          showSelectedIcon: false,
        ),
        const SizedBox(height: 14),
        TextField(
          controller: _controller,
          autofocus: true,
          autocorrect: false,
          decoration: InputDecoration(
            labelText: _utf8
                ? 'UTF-8 text, for example AT+VER'
                : 'Hex bytes, for example 01 ff',
          ),
        ),
      ],
    ),
    actionsOverflowButtonSpacing: 8,
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: () => Navigator.pop(context, (
          value: _controller.text,
          isUtf8: _utf8,
        )),
        child: const Text('Write'),
      ),
    ],
  );
}

import 'package:flutter/material.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../../app/providers.dart';
import '../../../shared/widgets/nodelink_logo.dart';
import '../../../shared/widgets/page_frame.dart';
import '../../../shared/widgets/ui_components.dart';

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final mode = ref.watch(themeProvider);
    final adapter = ref.watch(adapterProvider);
    final bluetooth = adapter.asData?.value;
    final backendStatus = ref.watch(backendDiagnosticsProvider);
    final mqttStatus = ref.watch(mqttDiagnosticsProvider);

    return PageFrame(
      title: 'Settings',
      navigationIndex: 2,
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Make it feel like you.',
              style: theme.textTheme.headlineMedium,
            ),
            const SizedBox(height: 8),
            const Text('A few preferences. A smoother connection.'),
          ],
        ),
        const SectionTitle('Appearance'),
        SurfacePanel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    Icons.palette_outlined,
                    color: theme.colorScheme.primary,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Your preferred look',
                      style: theme.textTheme.titleMedium,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              const Text('Follow your device, or choose a theme.'),
              const SizedBox(height: 18),
              SegmentedButton<ThemeMode>(
                segments: const [
                  ButtonSegment(value: ThemeMode.system, label: Text('Auto')),
                  ButtonSegment(value: ThemeMode.light, label: Text('Light')),
                  ButtonSegment(value: ThemeMode.dark, label: Text('Dark')),
                ],
                selected: {mode},
                onSelectionChanged: (values) =>
                    ref.read(themeProvider.notifier).set(values.single),
                showSelectedIcon: false,
                style: SegmentedButton.styleFrom(
                  minimumSize: const Size(0, 48),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SectionTitle('Connections'),
        SurfacePanel(
          child: Column(
            children: [
              Row(
                children: [
                  Icon(
                    Icons.bluetooth_rounded,
                    color: theme.colorScheme.primary,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      'Bluetooth',
                      style: theme.textTheme.titleMedium,
                    ),
                  ),
                  StatusPill(
                    label: bluetooth == BluetoothAdapterState.on
                        ? 'Ready'
                        : adapter.isLoading
                        ? 'Checking'
                        : 'Not ready',
                    positive: bluetooth == BluetoothAdapterState.on,
                  ),
                ],
              ),
              const SizedBox(height: 16),
              const Divider(),
              const ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(Icons.admin_panel_settings_outlined),
                title: Text('App permissions'),
                subtitle: Text('Manage Bluetooth and device access'),
                trailing: Icon(Icons.open_in_new_rounded, size: 18),
                onTap: openAppSettings,
              ),
            ],
          ),
        ),
        const InfoNotice(
          title: 'Built for nearby connections',
          message: 'BLE and NFC work without internet. Keep the app open while connecting or scanning a tag.',
        ),
        Card(
          child: ExpansionTile(
            shape: const Border(),
            collapsedShape: const Border(),
            leading: const Icon(Icons.monitor_heart_outlined),
            title: const Text('Connection diagnostics'),
            subtitle: const Text('Technical details and troubleshooting'),
            childrenPadding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
            children: [
              DetailRow(
                label: 'Bluetooth',
                value: bluetooth?.name ?? 'unavailable',
              ),
              const DetailRow(
                label: 'Environment',
                value: development ? 'Development (in-memory)' : 'Production',
              ),
              DetailRow(label: 'Backend', value: backendStatus),
              DetailRow(label: 'MQTT', value: mqttStatus),
              const Divider(),
              const Text(
                'If a connection fails, check Bluetooth permissions, distance, battery, '
                'and advertising. NFC requires a physical NFC-capable device.',
              ),
            ],
          ),
        ),
        Column(
          children: [
            const NodelinkLogo(size: 44),
            const SizedBox(height: 8),
            Text('NodeLink', style: theme.textTheme.bodySmall),
          ],
        ),
      ],
    );
  }
}

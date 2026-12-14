import 'package:flutter/material.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/providers.dart';
import '../../../shared/widgets/nodelink_logo.dart';
import '../../../shared/widgets/page_frame.dart';
import '../../../shared/widgets/ui_components.dart';

class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final adapter = ref.watch(adapterProvider);
    final ready = adapter.asData?.value == BluetoothAdapterState.on;
    final status = adapter.when(
      data: (state) => switch (state) {
        BluetoothAdapterState.on => 'Bluetooth ready',
        BluetoothAdapterState.off => 'Bluetooth is off',
        BluetoothAdapterState.unauthorized => 'Permission required',
        BluetoothAdapterState.turningOn => 'Bluetooth starting',
        BluetoothAdapterState.turningOff => 'Bluetooth stopping',
        BluetoothAdapterState.unknown => 'Checking Bluetooth',
        BluetoothAdapterState.unavailable => 'Bluetooth unavailable',
      },
      loading: () => 'Checking Bluetooth',
      error: (_, _) => 'Bluetooth unavailable',
    );

    return PageFrame(
      title: 'NodeLink',
      titleLeading: const NodelinkLogo(),
      navigationIndex: 0,
      actions: [
        IconButton(
          tooltip: 'Settings & diagnostics',
          onPressed: () => context.go('/settings'),
          icon: const Icon(Icons.tune_rounded),
        ),
      ],
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Your devices,\nwithin reach.',
              style: theme.textTheme.displaySmall,
            ),
            const SizedBox(height: 10),
            const Text(
              'Discover devices, inspect tags and work with QR codes.',
            ),
          ],
        ),
        Row(
          children: [
            Icon(
              ready
                  ? Icons.bluetooth_connected_rounded
                  : Icons.bluetooth_rounded,
              size: 20,
              color: theme.colorScheme.primary,
            ),
            const SizedBox(width: 8),
            Expanded(child: Text(status, style: theme.textTheme.bodySmall)),
          ],
        ),
        const SectionTitle('Explore nearby'),
        Row(
          key: const ValueKey('home-technologies'),
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: _TechnologyAction(
                key: const ValueKey('home-ble'),
                icon: Icons.bluetooth_rounded,
                label: 'BLE',
                description: 'Add a BLE device',
                onTap: () => context.push('/scan'),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _TechnologyAction(
                key: const ValueKey('home-nfc'),
                icon: Icons.nfc_rounded,
                label: 'NFC',
                description: 'Scan NFC',
                onTap: () => context.push('/nfc'),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _TechnologyAction(
                key: const ValueKey('home-qr'),
                icon: Icons.qr_code_2_rounded,
                label: 'QR',
                description: 'QR Studio',
                onTap: () => context.push('/qr'),
              ),
            ),
          ],
        ),
        const SectionTitle('Your workspace'),
        Card(
          key: const ValueKey('home-devices'),
          clipBehavior: Clip.antiAlias,
          child: ListTile(
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 18,
              vertical: 10,
            ),
            leading: Icon(
              Icons.devices_other_rounded,
              color: theme.colorScheme.primary,
            ),
            title: const Text('My devices'),
            subtitle: const Text('Manage your registered devices'),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () => context.go('/devices'),
          ),
        ),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.wifi_off_rounded,
              size: 15,
              color: theme.colorScheme.onSurfaceVariant,
            ),
            const SizedBox(width: 7),
            Flexible(
              child: Text(
                'BLE, NFC & QR work offline',
                style: theme.textTheme.bodySmall,
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _TechnologyAction extends StatelessWidget {
  const _TechnologyAction({
    super.key,
    required this.icon,
    required this.label,
    required this.description,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final String description;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Semantics(
      label: description,
      button: true,
      child: Tooltip(
        message: description,
        excludeFromSemantics: true,
        child: Card(
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icon, size: 30, color: theme.colorScheme.primary),
                  const SizedBox(height: 12),
                  Text(
                    label,
                    textAlign: TextAlign.center,
                    style: theme.textTheme.titleSmall,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

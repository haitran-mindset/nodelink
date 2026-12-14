import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/providers.dart';
import '../../../shared/widgets/page_frame.dart';
import '../../../shared/widgets/text_input_dialog.dart';
import '../../../shared/widgets/ui_components.dart';
import '../data/device_repository.dart';

class DevicesScreen extends ConsumerWidget {
  const DevicesScreen({super.key});

  void _showError(BuildContext context, Object error) {
    if (!context.mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(error.toString())),
    );
  }

  Future<void> _showDetails(BuildContext context, ManagedDevice device) {
    final identity = device.identity;

    return showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(device.name),
        content: SizedBox(
          width: 400,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DetailRow(label: 'Device ID', value: identity.deviceId),
                DetailRow(label: 'Type', value: identity.deviceType),
                DetailRow(label: 'Serial', value: identity.serialNumber),
                DetailRow(label: 'BLE service', value: identity.bleServiceUuid),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  Future<void> _rename(
    BuildContext context,
    WidgetRef ref,
    ManagedDevice device,
  ) async {
    final name = await showDialog<String>(
      context: context,
      builder: (_) => TextInputDialog(
        title: 'Rename device',
        label: 'Name',
        initialValue: device.name,
      ),
    );
    if (name == null || !context.mounted) return;

    try {
      await ref.read(repositoryProvider).rename(device.identity.deviceId, name);
      if (context.mounted) ref.invalidate(devicesProvider);
    } catch (error) {
      if (context.mounted) _showError(context, error);
    }
  }

  Future<void> _remove(
    BuildContext context,
    WidgetRef ref,
    ManagedDevice device,
  ) async {
    try {
      await ref.read(repositoryProvider).remove(device.identity.deviceId);
      if (context.mounted) ref.invalidate(devicesProvider);
    } catch (error) {
      if (context.mounted) _showError(context, error);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final devices = ref.watch(devicesProvider);
    final theme = Theme.of(context);

    return PageFrame(
      title: 'My devices',
      navigationIndex: 1,
      actions: [
        IconButton(
          tooltip: 'Refresh devices',
          onPressed: () => ref.invalidate(devicesProvider),
          icon: const Icon(Icons.refresh_rounded),
        ),
      ],
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'All together.\nAll yours.',
              style: theme.textTheme.headlineMedium,
            ),
            const SizedBox(height: 8),
            const Text('A home for your registered devices.'),
          ],
        ),
        SizedBox(
          width: double.infinity,
          child: FilledButton.icon(
            onPressed: () => context.push('/scan'),
            icon: const Icon(Icons.add_rounded),
            label: const Text('Add a device'),
          ),
        ),
        devices.when(
          loading: () => const SurfacePanel(
            child: Padding(
              padding: EdgeInsets.symmetric(vertical: 32),
              child: Column(
                children: [
                  CircularProgressIndicator(),
                  SizedBox(height: 16),
                  Text('Loading your devices…'),
                ],
              ),
            ),
          ),
          error: (error, _) => Column(
            children: [
              EmptyState(
                icon: Icons.cloud_off_rounded,
                title: 'Device list unavailable',
                message:
                    'We could not load your devices. Try refreshing the list.',
                action: OutlinedButton.icon(
                  onPressed: () => ref.invalidate(devicesProvider),
                  icon: const Icon(Icons.refresh_rounded),
                  label: const Text('Try again'),
                ),
              ),
              const SizedBox(height: 12),
              ExpansionTile(
                title: const Text('Connection details'),
                children: [
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: SelectableText(error.toString()),
                  ),
                ],
              ),
            ],
          ),
          data: (devices) {
            if (devices.isEmpty) {
              return const EmptyState(
                icon: Icons.devices_other_rounded,
                title: 'Make your first connection',
                message: 'Once a device is registered, you will find it here.',
              );
            }

            return Column(
              children: [
                SectionTitle(
                  'Registered devices',
                  trailing: Text('${devices.length} total'),
                ),
                const SizedBox(height: 14),
                for (final device in devices) ...[
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(8),
                      child: Column(
                        children: [
                          ListTile(
                            leading: CircleAvatar(
                              backgroundColor:
                                  theme.colorScheme.primaryContainer,
                              child: Icon(
                                Icons.memory_rounded,
                                color: theme.colorScheme.primary,
                              ),
                            ),
                            title: Text(
                              device.name,
                              style: theme.textTheme.titleMedium,
                            ),
                            subtitle: Text(device.identity.deviceType),
                            trailing: const Icon(Icons.chevron_right_rounded),
                            onTap: () => _showDetails(context, device),
                          ),
                          const Divider(indent: 16, endIndent: 16),
                          Wrap(
                            alignment: WrapAlignment.end,
                            children: [
                              TextButton.icon(
                                onPressed: () => _rename(context, ref, device),
                                icon: const Icon(Icons.edit_outlined, size: 18),
                                label: const Text('Rename'),
                              ),
                              TextButton.icon(
                                onPressed: () => _remove(context, ref, device),
                                icon: const Icon(
                                  Icons.delete_outline_rounded,
                                  size: 18,
                                ),
                                label: const Text('Remove'),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                ],
              ],
            );
          },
        ),
      ],
    );
  }
}

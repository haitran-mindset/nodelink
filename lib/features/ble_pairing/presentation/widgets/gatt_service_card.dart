import 'package:flutter/material.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';

import '../../../../core/services/ble/ble_gatt_catalog.dart';

class GattServiceCard extends StatelessWidget {
  const GattServiceCard({
    super.key,
    required this.service,
    required this.busy,
    required this.onRead,
    required this.onWrite,
    required this.onSubscribe,
  });

  final BluetoothService service;
  final bool busy;
  final ValueChanged<BluetoothCharacteristic> onRead;
  final void Function(BluetoothCharacteristic, bool) onWrite;
  final ValueChanged<BluetoothCharacteristic> onSubscribe;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final serviceUuid = service.uuid.toString();
    final serviceName = BleGattCatalog.lookup(serviceUuid) ?? 'GATT service';

    return Card(
      child: ExpansionTile(
        shape: const Border(),
        collapsedShape: const Border(),
        tilePadding: const EdgeInsets.all(16),
        leading: Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: theme.colorScheme.primaryContainer,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Icon(
            Icons.account_tree_outlined,
            size: 20,
            color: theme.colorScheme.primary,
          ),
        ),
        title: Text(serviceName, style: theme.textTheme.titleMedium),
        subtitle: Text(
          '$serviceUuid\n${service.characteristics.length} characteristics',
          style: theme.textTheme.bodySmall,
        ),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        children: [
          for (final characteristic in service.characteristics) ...[
            const Divider(height: 24),
            Builder(
              builder: (context) {
                final charUuid = characteristic.uuid.toString();
                final charName = BleGattCatalog.lookup(charUuid);
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (charName != null) ...[
                      Text(charName, style: theme.textTheme.titleSmall),
                      const SizedBox(height: 2),
                    ],
                    SelectableText(
                      charUuid,
                      style: charName != null
                          ? theme.textTheme.bodySmall
                          : theme.textTheme.bodyMedium,
                    ),
                  ],
                );
              },
            ),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerLeft,
              child: Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  if (characteristic.properties.read)
                    TextButton.icon(
                      onPressed: busy ? null : () => onRead(characteristic),
                      icon: const Icon(Icons.download_rounded, size: 16),
                      label: const Text('Read'),
                    ),
                  if (characteristic.properties.write)
                    TextButton.icon(
                      onPressed: busy
                          ? null
                          : () => onWrite(characteristic, true),
                      icon: const Icon(Icons.edit_outlined, size: 16),
                      label: const Text('Write'),
                    ),
                  if (characteristic.properties.writeWithoutResponse)
                    TextButton(
                      onPressed: busy
                          ? null
                          : () => onWrite(characteristic, false),
                      child: const Text('Write without response'),
                    ),
                  if (characteristic.properties.notify ||
                      characteristic.properties.indicate)
                    TextButton.icon(
                      onPressed: busy
                          ? null
                          : () => onSubscribe(characteristic),
                      icon: const Icon(
                        Icons.notifications_active_outlined,
                        size: 16,
                      ),
                      label: const Text('Subscribe'),
                    ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nodelink/app/providers.dart';
import 'package:nodelink/core/services/ble/ble_models.dart';
import 'package:nodelink/core/services/ble/ble_service.dart';

import 'support/mock_ble_adapter.dart';

void main() {
  for (final prefix in [' ESP_ ', '']) {
    test(
      'Scan prefix "$prefix" matches only name starts, case insensitive; empty accepts all',
      () async {
        final adapter = MockBleAdapter();
        final service = BleService(adapter);
        final container = ProviderContainer(
          overrides: [bleProvider.overrideWithValue(service)],
        );
        try {
          final scanner = container.read(scannerProvider.notifier);
          final starting = scanner.start(namePrefix: prefix);
          await Future<void>.delayed(Duration.zero);
          adapter.statuses.add(BluetoothAdapterState.on);
          await starting;
          for (final device in const [
            BleDevice(id: '1', name: 'ESP_Sensor', rssi: -40),
            BleDevice(id: '2', name: 'esp_Lamp', rssi: -50),
            BleDevice(id: '3', name: 'Other_ESP_Sensor', rssi: -60),
            BleDevice(id: '4', name: '', rssi: -70),
          ]) {
            adapter.discoveries.add(device);
          }
          await Future<void>.delayed(Duration.zero);
          expect(
            container.read(scannerProvider).devices.map((device) => device.id),
            prefix.isEmpty ? ['1', '2', '3', '4'] : ['1', '2'],
          );
          await scanner.stop();
          expect(
            container.read(scannerProvider).devices.length,
            prefix.isEmpty ? 4 : 2,
          );
          expect(adapter.scanCalls, 1);
        } finally {
          container.dispose();
          await service.dispose();
          await adapter.dispose();
        }
      },
    );
  }
}

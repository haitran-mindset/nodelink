import 'package:flutter/material.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nodelink/app/providers.dart';
import 'package:nodelink/core/services/ble/ble_gatt_catalog.dart';
import 'package:nodelink/core/services/ble/ble_models.dart';
import 'package:nodelink/core/services/ble/ble_service.dart';
import 'package:nodelink/features/ble_pairing/presentation/scan_screen.dart';

import 'support/mock_ble_adapter.dart';

void main() {
  group('BleGattCatalog', () {
    test('resolves 16-bit, 128-bit Bluetooth SIG, and Nordic UART UUIDs', () {
      expect(BleGattCatalog.lookup('180f'), 'Battery Service');
      expect(
        BleGattCatalog.lookup('00002a19-0000-1000-8000-00805f9b34fb'),
        'Battery Level',
      );
      expect(
        BleGattCatalog.lookup('6e400001-b5a3-f393-e0a9-e50e24dcca9e'),
        'Nordic UART Service (NUS)',
      );
      expect(BleGattCatalog.lookup('deadbeef'), isNull);
    });

    test('formats HEX and printable UTF-8 text cleanly', () {
      expect(BleGattCatalog.formatHex([0x48, 0x69, 0x0a]), '48 69 0A');
      expect(BleGattCatalog.formatPrintableText([0x48, 0x69]), 'Hi');
      expect(BleGattCatalog.formatPrintableText([0x00, 0xFF, 0x01]), isNull);
    });
  });

  group('ScanScreen Hide unnamed & RSSI signal strength', () {
    testWidgets('hides unnamed devices on toggle and shows signal strength', (
      tester,
    ) async {
      final adapter = MockBleAdapter();
      final service = BleService(adapter);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [bleProvider.overrideWithValue(service)],
          child: const MaterialApp(home: ScanScreen()),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Scan · 30 sec'));
      await tester.pump();
      adapter.statuses.add(BluetoothAdapterState.on);
      await tester.pump();

      adapter.discoveries.add(
        const BleDevice(id: 'AA:11', name: 'SmartLock', rssi: -55),
      );
      adapter.discoveries.add(
        const BleDevice(id: 'BB:22', name: '', rssi: -88),
      );
      await tester.pump();
      await tester.pump();

      await tester.scrollUntilVisible(
        find.text('Unnamed device'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('SmartLock'), findsOneWidget);
      expect(find.text('Unnamed device'), findsOneWidget);
      expect(find.text('Strong signal'), findsOneWidget);
      expect(find.text('Weak signal'), findsOneWidget);

      expect(find.byTooltip('-55 dBm'), findsOneWidget);
      expect(find.text('AA:11'), findsNothing);
      final hideUnnamed = find.widgetWithText(SwitchListTile, 'Hide unnamed');
      await tester.scrollUntilVisible(
        hideUnnamed,
        -200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(tester.widget<SwitchListTile>(hideUnnamed).value, isFalse);
      await tester.tap(hideUnnamed);
      await tester.pump(const Duration(milliseconds: 250));

      expect(tester.widget<SwitchListTile>(hideUnnamed).value, isTrue);
      expect(find.text('SmartLock'), findsOneWidget);
      expect(find.text('Unnamed device'), findsNothing);

      await tester.tap(hideUnnamed);
      await tester.pump(const Duration(milliseconds: 250));
      expect(tester.widget<SwitchListTile>(hideUnnamed).value, isFalse);
      await tester.scrollUntilVisible(
        find.text('Unnamed device'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Unnamed device'), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      await service.dispose();
      await adapter.dispose();
    });
  });
}

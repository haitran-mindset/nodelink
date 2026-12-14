import 'package:flutter/material.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:nodelink/app/providers.dart';
import 'package:nodelink/core/services/ble/ble_service.dart';
import 'package:nodelink/core/services/ble/ble_models.dart';
import 'package:nodelink/features/ble_pairing/presentation/scan_screen.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/mock_ble_adapter.dart';

void main() {
  testWidgets('BLE primary button changes to Cancel without a progress bar', (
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
    final start = find.widgetWithText(FilledButton, 'Scan for 30 seconds');
    await tester.ensureVisible(start);
    await tester.tap(start);
    await tester.pump();
    adapter.statuses.add(BluetoothAdapterState.on);
    await tester.pump();
    expect(adapter.scanCalls, 1);
    expect(find.byType(LinearProgressIndicator), findsNothing);
    await tester.tap(find.widgetWithText(FilledButton, 'Cancel scan'));
    await tester.pump();
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pumpAndSettle();
    expect(find.text('Scan for 30 seconds'), findsOneWidget);
    expect(adapter.discoveries.hasListener, isFalse);
    await tester.pumpWidget(const SizedBox.shrink());
    await service.dispose();
    await adapter.dispose();
  });
  testWidgets(
    'BLE result search works live and after stopping without rescanning or discarding devices',
    (tester) async {
      final adapter = MockBleAdapter();
      final service = BleService(adapter);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [bleProvider.overrideWithValue(service)],
          child: const MaterialApp(home: ScanScreen()),
        ),
      );
      await tester.pump(const Duration(milliseconds: 200));
      final search = find.byWidgetPredicate(
        (widget) =>
            widget is TextField &&
            widget.decoration?.labelText == 'Search scanned devices',
      );
      await tester.scrollUntilVisible(
        search,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.enterText(search, 'sensor');
      tester.testTextInput.hide();
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pump(const Duration(milliseconds: 200));
      tester
          .state<ScrollableState>(find.byType(Scrollable).first)
          .position
          .jumpTo(0);
      await tester.pump(const Duration(milliseconds: 200));
      final start = find.widgetWithText(FilledButton, 'Scan for 30 seconds');
      await tester.scrollUntilVisible(
        start,
        -200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(start);
      await tester.pump(const Duration(milliseconds: 200));
      await tester.tap(start);
      await tester.pump();
      adapter.statuses.add(BluetoothAdapterState.on);
      await tester.pump();
      adapter.discoveries.add(
        const BleDevice(id: 'AA:01', name: 'Sensor One', rssi: -40),
      );
      adapter.discoveries.add(
        const BleDevice(id: 'BB:02', name: 'Desk lamp', rssi: -50),
      );
      await tester.pump();
      final container = ProviderScope.containerOf(
        tester.element(find.byType(ScanScreen)),
      );

      expect(container.read(scannerProvider).devices.length, 2);
      expect(adapter.scanCalls, 1);
      await tester.scrollUntilVisible(
        search,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(tester.widget<TextField>(search).enabled, isNot(false));

      await tester.enterText(search, ' LAMP ');
      await tester.pump();
      expect(find.text('Desk lamp'), findsOneWidget);
      expect(find.text('Sensor One'), findsNothing);
      expect(adapter.scanCalls, 1);
      adapter.discoveries.add(
        const BleDevice(id: 'CC:03', name: 'Floor lamp', rssi: -60),
      );
      await tester.pump();
      expect(container.read(scannerProvider).devices.length, 3);
      expect(find.text('Floor lamp'), findsOneWidget);

      FocusManager.instance.primaryFocus?.unfocus();
      tester
          .state<ScrollableState>(find.byType(Scrollable).first)
          .position
          .jumpTo(0);
      await tester.pump(const Duration(milliseconds: 200));
      await tester.tap(find.widgetWithText(FilledButton, 'Cancel scan'));
      await tester.pump();
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pump(const Duration(milliseconds: 200));
      expect(container.read(scannerProvider).scanning, isFalse);
      await tester.scrollUntilVisible(
        search,
        200,
        scrollable: find.byType(Scrollable).first,
      );

      await tester.pump(const Duration(milliseconds: 200));

      await tester.enterText(search, 'aA:01');

      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('Sensor One'), findsOneWidget);
      expect(find.text('Desk lamp'), findsNothing);

      await tester.enterText(search, 'missing');
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('No matching devices'), findsOneWidget);

      await tester.tap(find.byTooltip('Clear device search'));
      await tester.pump(const Duration(milliseconds: 200));
      expect(container.read(scannerProvider).devices.length, 3);
      expect(find.text('Sensor One'), findsOneWidget);
      expect(find.text('Desk lamp'), findsOneWidget);
      expect(adapter.scanCalls, 1);
      await tester.pumpWidget(const SizedBox.shrink());

      await service.dispose();

      await adapter.dispose();
    },
  );
  testWidgets(
    'User prefix is applied to the scan and locked only while scanning',
    (tester) async {
      final adapter = MockBleAdapter();
      final service = BleService(adapter);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [bleProvider.overrideWithValue(service)],
          child: const MaterialApp(home: ScanScreen()),
        ),
      );
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Scan filters'),
        160,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('Scan filters'));
      await tester.pumpAndSettle();
      final prefix = find.byWidgetPredicate(
        (widget) =>
            widget is TextField &&
            widget.decoration?.labelText == 'Device name prefix (optional)',
      );
      await tester.ensureVisible(prefix);
      await tester.enterText(prefix, 'ESP_');
      FocusManager.instance.primaryFocus?.unfocus();
      tester.testTextInput.hide();
      await tester.pumpAndSettle();
      final start = find.widgetWithText(FilledButton, 'Scan for 30 seconds');
      await tester.scrollUntilVisible(
        start,
        -160,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(start);
      await tester.pumpAndSettle();
      await tester.tap(start);
      await tester.pump();
      adapter.statuses.add(BluetoothAdapterState.on);
      await tester.pump();
      adapter.discoveries.add(
        const BleDevice(id: '1', name: 'esp_Sensor', rssi: -40),
      );
      adapter.discoveries.add(
        const BleDevice(id: '2', name: 'Other_ESP_', rssi: -50),
      );
      await tester.pump();
      final container = ProviderScope.containerOf(
        tester.element(find.byType(ScanScreen)),
      );
      expect(
        container.read(scannerProvider).devices.map((device) => device.id),
        ['1'],
      );
      expect(tester.widget<TextField>(prefix).enabled, isFalse);
      await tester.tap(find.widgetWithText(FilledButton, 'Cancel scan'));
      await tester.pump();
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(prefix).enabled, isTrue);
      expect(tester.widget<TextField>(prefix).controller!.text, 'ESP_');
      await tester.pumpWidget(const SizedBox.shrink());
      await service.dispose();
      await adapter.dispose();
    },
  );
}

import 'package:flutter/material.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:nodelink/app/app.dart';
import 'package:nodelink/shared/widgets/nodelink_logo.dart';
import 'package:nodelink/app/providers.dart';
import 'package:nodelink/core/services/ble/ble_service.dart';
import 'package:nodelink/features/ble_pairing/presentation/device_screen.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/mock_ble_adapter.dart';

void main() {
  testWidgets(
    'Leaving a device screen cancels a pending connection and retry',
    (tester) async {
      final adapter = MockBleAdapter();
      final service = BleService(adapter);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [bleProvider.overrideWithValue(service)],
          child: const MaterialApp(
            home: DeviceScreen(id: 'test', name: 'Test device'),
          ),
        ),
      );
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, 'Connect'));
      await tester.pump();

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 1));

      expect(adapter.cancelled, isTrue);
      expect(adapter.connectCalls, 1);

      await service.dispose();
      await adapter.dispose();
    },
  );

  testWidgets('Dashboard groups BLE NFC QR on one row and separates devices', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          adapterProvider.overrideWith(
            (ref) => Stream.value(BluetoothAdapterState.on),
          ),
        ],
        child: const NodeLinkApp(),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('NodeLink'), findsOneWidget);
    expect(find.byType(NodelinkLogo), findsOneWidget);
    final ble = find.byKey(const ValueKey('home-ble'));
    final nfc = find.byKey(const ValueKey('home-nfc'));
    final qr = find.byKey(const ValueKey('home-qr'));
    await tester.ensureVisible(ble);
    expect(find.text('BLE'), findsOneWidget);
    expect(find.text('NFC'), findsOneWidget);
    expect(find.text('QR'), findsOneWidget);
    expect(tester.getTopLeft(ble).dy, tester.getTopLeft(nfc).dy);
    expect(tester.getTopLeft(nfc).dy, tester.getTopLeft(qr).dy);
    expect(tester.getTopLeft(ble).dx, lessThan(tester.getTopLeft(nfc).dx));
    expect(tester.getTopLeft(nfc).dx, lessThan(tester.getTopLeft(qr).dx));
    final logoImage = tester.widget<Image>(
      find.descendant(
        of: find.byType(NodelinkLogo),
        matching: find.byType(Image),
      ),
    );
    expect(
      (logoImage.image as AssetImage).assetName,
      'assets/branding/nodelink.png',
    );
    expect(find.textContaining('DEVELOPMENT'), findsNothing);
    expect(find.byType(NavigationBar), findsOneWidget);
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('home-devices')),
      120,
    );
    expect(find.text('My devices'), findsOneWidget);
    expect(
      tester.getTopLeft(find.byKey(const ValueKey('home-devices'))).dy,
      greaterThan(tester.getBottomLeft(ble).dy),
    );
  });
}

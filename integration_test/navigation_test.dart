import 'package:flutter/material.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:nodelink/app/app.dart';
import 'package:nodelink/app/providers.dart';
import 'package:nodelink/features/device_management/data/device_repository.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'Navigation preserves QR, BLE, NFC, devices and theme flows',
    (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            adapterProvider.overrideWith(
              (ref) => Stream.value(BluetoothAdapterState.on),
            ),
            repositoryProvider.overrideWith(
              (ref) => DevelopmentDeviceRepository(),
            ),
          ],
          child: const NodeLinkApp(),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('DEVELOPMENT'), findsNothing);

      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('home-qr')),
        160,
      );
      await tester.tap(find.byKey(const ValueKey('home-qr')));
      await tester.pumpAndSettle();
      expect(find.text('Scan QR code'), findsOneWidget);
      await tester.tap(find.text('Create'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.byType(TextField),
        160,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.enterText(find.byType(TextField), 'Offline QR integration');
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Generate QR code'),
        160,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('Generate QR code'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Save PNG'),
        160,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Share PNG'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('home-ble')),
        -160,
      );
      await tester.ensureVisible(find.byKey(const ValueKey('home-ble')));
      await tester.tap(find.byKey(const ValueKey('home-ble')));
      await tester.pumpAndSettle();
      expect(find.text('BLE Discovery'), findsOneWidget);
      expect(
        find.widgetWithText(FilledButton, 'Scan for 30 seconds'),
        findsOneWidget,
      );

      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('home-nfc')),
        180,
      );
      await tester.tap(find.byKey(const ValueKey('home-nfc')));
      await tester.pumpAndSettle();
      expect(find.text('NFC Studio'), findsOneWidget);

      await tester.tap(find.text('Write tag'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Text content'),
        180,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.byType(TextField), findsOneWidget);

      await tester.scrollUntilVisible(
        find.text('Offline data tools'),
        180,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('Offline data tools'));
      await tester.pumpAndSettle();
      expect(find.text('NFC Data Tools'), findsOneWidget);
      await tester.enterText(
        find.byType(TextField),
        'D1 01 05 54 02 65 6E 48 69',
      );
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Analyze NDEF'),
        180,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('Analyze NDEF'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Hi'),
        180,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Hi'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('NFC Studio'), findsOneWidget);

      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Devices'));
      await tester.pumpAndSettle();
      expect(find.text('My devices'), findsOneWidget);
      expect(find.text('Make your first connection'), findsOneWidget);

      await tester.tap(find.text('Settings'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Dark'));
      await tester.pumpAndSettle();
      expect(
        Theme.of(tester.element(find.text('Appearance'))).brightness,
        Brightness.dark,
      );

      await tester.tap(find.text('Light'));
      await tester.pumpAndSettle();
      expect(
        Theme.of(tester.element(find.text('Appearance'))).brightness,
        Brightness.light,
      );

      await tester.tap(find.text('Overview'));
      await tester.pumpAndSettle();
      expect(find.text('NodeLink'), findsOneWidget);
      expect(find.textContaining('DEVELOPMENT'), findsNothing);
    },
  );
}

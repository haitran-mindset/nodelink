import 'package:flutter/material.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:nodelink/app/providers.dart';
import 'package:nodelink/app/theme/app_theme.dart';
import 'package:nodelink/features/ble_pairing/presentation/scan_screen.dart';
import 'package:nodelink/features/dashboard/presentation/home_screen.dart';
import 'package:nodelink/features/device_management/data/device_repository.dart';
import 'package:nodelink/features/device_management/presentation/devices_screen.dart';
import 'package:nodelink/features/nfc_scanning/presentation/nfc_screen.dart';
import 'package:nodelink/features/settings/presentation/settings_screen.dart';
import 'package:nodelink/features/device_onboarding/domain/device_identity.dart';
import 'package:nodelink/shared/widgets/connection_visual.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

Widget testApp(
  Widget screen, {
  Brightness brightness = Brightness.light,
  double textScale = 1,
  DeviceRepository? repository,
}) {
  return ProviderScope(
    overrides: [
      adapterProvider.overrideWith(
        (ref) => Stream.value(BluetoothAdapterState.on),
      ),
      repositoryProvider.overrideWith(
        (ref) => repository ?? DevelopmentDeviceRepository(),
      ),
    ],
    child: MaterialApp(
      theme: AppTheme.create(brightness),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      ),
      home: screen,
    ),
  );
}

void main() {
  final screens = <String, Widget>{
    'overview': const HomeScreen(),
    'scanner': const ScanScreen(),
    'nfc': const NfcScreen(),
    'devices': const DevicesScreen(),
    'settings': const SettingsScreen(),
  };

  for (final entry in screens.entries) {
    for (final brightness in Brightness.values) {
      testWidgets(
        '${entry.key} supports narrow screens and large text in ${brightness.name}',
        (tester) async {
          tester.view.physicalSize = const Size(320, 740);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);

          await tester.pumpWidget(
            testApp(entry.value, brightness: brightness, textScale: 1.6),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          expect(find.textContaining('DEVELOPMENT'), findsNothing);

          for (var index = 0; index < 4; index++) {
            await tester.drag(
              find.byType(Scrollable).first,
              const Offset(0, -300),
            );
            await tester.pumpAndSettle();
            expect(tester.takeException(), isNull);
          }
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pumpAndSettle();
        },
      );
    }
  }

  testWidgets('Registered device actions wrap at large text sizes', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final repository = DevelopmentDeviceRepository();
    await repository.register(
      const DeviceIdentity(
        deviceId: 'NODE-1',
        deviceType: 'NODE',
        serialNumber: 'SN-1',
        bleServiceUuid: '0000180a-0000-1000-8000-00805f9b34fb',
      ),
    );
    await tester.pumpWidget(
      testApp(const DevicesScreen(), textScale: 2, repository: repository),
    );
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Rename'), 180);
    expect(tester.takeException(), isNull);
    expect(find.text('Remove'), findsOneWidget);
  });

  testWidgets(
    'NFC writer reveals the payload form without starting a session',
    (tester) async {
      await tester.pumpWidget(testApp(const NfcScreen()));
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsNothing);

      await tester.tap(find.text('Write tag'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Text content'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.byType(TextField), findsOneWidget);
      expect(find.text('Write NDEF to tag'), findsOneWidget);
    },
  );

  testWidgets('Theme selection changes the Riverpod preference', (
    tester,
  ) async {
    await tester.pumpWidget(testApp(const SettingsScreen()));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Dark'));
    await tester.pumpAndSettle();

    final container = ProviderScope.containerOf(
      tester.element(find.byType(SettingsScreen)),
    );
    expect(container.read(themeProvider), ThemeMode.dark);
  });

  testWidgets('Active signal visual respects reduced motion', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(disableAnimations: true),
          child: Center(child: ConnectionVisual(active: true)),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.binding.hasScheduledFrame, isFalse);
  });
  for (final brightness in Brightness.values) {
    testWidgets(
      'NFC writer supports narrow screens and large text in ${brightness.name}',
      (tester) async {
        tester.view.physicalSize = const Size(320, 740);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        await tester.pumpWidget(
          testApp(const NfcScreen(), brightness: brightness, textScale: 1.6),
        );
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(
          find.text('Write tag'),
          180,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(find.text('Write tag'));
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(
          find.text('Write NDEF to tag'),
          180,
          scrollable: find.byType(Scrollable).first,
        );
        expect(tester.takeException(), isNull);
      },
    );
  }
}

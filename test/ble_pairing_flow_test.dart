import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nodelink/app/providers.dart';
import 'package:nodelink/core/services/ble/ble_models.dart';
import 'package:nodelink/core/services/ble/ble_service.dart';
import 'package:nodelink/features/ble_pairing/presentation/device_screen.dart';

import 'support/mock_ble_adapter.dart';

void connected(MockBleAdapter adapter) => adapter.updates.add(
  const BleConnectionUpdate(
    deviceId: 'test',
    connectionState: BleConnectionState.connected,
  ),
);

Future<void> tick() => Future<void>.delayed(Duration.zero);

void main() {
  for (final policy in BlePairingPolicy.values) {
    test(
      'Connect setup ${policy.name} pairs only when required, before discovery',
      () async {
        final adapter = MockBleAdapter()..bondGate = Completer<void>();
        final service = BleService(adapter);
        final stages = <BleConnectionStage>[];
        final pending = service.connectAndDiscover(
          'test',
          pairingPolicy: policy,
          onStage: stages.add,
        );
        await tick();
        connected(adapter);
        await tick();
        if (policy == BlePairingPolicy.required) {
          expect(adapter.bondCalls, 1);
          expect(adapter.serviceCalls, 0);
          adapter.bondGate!.complete();
        }
        await pending;
        expect(adapter.bondCalls, policy == BlePairingPolicy.required ? 1 : 0);
        expect(stages, [
          BleConnectionStage.connecting,
          if (policy == BlePairingPolicy.required) BleConnectionStage.pairing,
          BleConnectionStage.discovering,
        ]);
        expect(adapter.serviceCalls, 1);
        await service.dispose();
        await adapter.dispose();
      },
    );
  }

  test(
    'Pairing rejection disconnects and never discovers or retries pairing',
    () async {
      final adapter = MockBleAdapter()
        ..bondError = StateError('Pairing rejected');
      final service = BleService(adapter);
      final pending = service.connectAndDiscover(
        'test',
        pairingPolicy: BlePairingPolicy.required,
      );
      final checked = expectLater(pending, throwsStateError);
      await tick();
      connected(adapter);
      await checked;
      expect(adapter.bondCalls, 1);
      expect(adapter.serviceCalls, 0);
      expect(adapter.connectCalls, 1);
      expect(adapter.cancelled, isTrue);
      await service.dispose();
      await adapter.dispose();
    },
  );

  test('Disconnect while pairing blocks late discovery', () async {
    final adapter = MockBleAdapter()..bondGate = Completer<void>();
    final service = BleService(adapter);
    final pending = service.connectAndDiscover(
      'test',
      pairingPolicy: BlePairingPolicy.required,
    );
    final checked = expectLater(pending, throwsStateError);
    await tick();
    connected(adapter);
    await tick();
    await service.disconnect('test');
    adapter.bondGate!.complete();
    await checked;
    expect(adapter.serviceCalls, 0);
    expect(adapter.connectCalls, 1);
    await service.dispose();
    await adapter.dispose();
  });

  test(
    'Native disconnect while pairing cannot become a successful setup',
    () async {
      final adapter = MockBleAdapter()..bondGate = Completer<void>();
      final service = BleService(adapter);
      final pending = service.connectAndDiscover(
        'test',
        pairingPolicy: BlePairingPolicy.required,
      );
      final checked = expectLater(pending, throwsStateError);
      await tick();
      connected(adapter);
      await tick();
      adapter.updates.add(
        const BleConnectionUpdate(
          deviceId: 'test',
          connectionState: BleConnectionState.disconnected,
        ),
      );
      await tick();
      adapter.bondGate!.complete();
      await checked;
      expect(adapter.serviceCalls, 0);
      await service.dispose();
      await adapter.dispose();
    },
  );

  test('Discovery failure cleans the transport connection', () async {
    final adapter = MockBleAdapter()..discovery = Completer<void>();
    final service = BleService(adapter);
    final pending = service.connectAndDiscover('test');
    final checked = expectLater(pending, throwsStateError);
    await tick();
    connected(adapter);
    await tick();
    adapter.discovery!.completeError(StateError('Discovery failed'));
    await checked;
    expect(adapter.cancelled, isTrue);
    await service.dispose();
    await adapter.dispose();
  });

  testWidgets(
    'Required pairing runs during Connect and is not offered again',
    (tester) async {
      final adapter = MockBleAdapter()..bondGate = Completer<void>();
      final service = BleService(adapter);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            bleProvider.overrideWithValue(service),
            blePairingPolicyProvider.overrideWith(
              (ref, id) => BlePairingPolicy.required,
            ),
          ],
          child: const MaterialApp(
            home: DeviceScreen(id: 'test', name: 'Device'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Create Android bond'), findsNothing);
      expect(find.text('Pair via Bluetooth'), findsNothing);
      await tester.tap(find.widgetWithText(FilledButton, 'Connect'));
      await tester.pump();
      connected(adapter);
      await tester.pump();
      expect(
        find.text('Follow the pairing prompt on your phone.'),
        findsOneWidget,
      );
      expect(adapter.serviceCalls, 0);
      adapter.bondGate!.complete();
      await tester.pumpAndSettle();
      expect(find.byTooltip('Disconnect'), findsOneWidget);
      expect(adapter.serviceCalls, 1);
      expect(find.text('Connected'), findsOneWidget);
      expect(find.text('Pair via Bluetooth'), findsNothing);
      expect(find.text('Check MTU'), findsNothing);
      await tester.scrollUntilVisible(
        find.text('Bluetooth diagnostics'),
        180,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('Bluetooth diagnostics'));
      await tester.pumpAndSettle();
      expect(find.text('Check MTU'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(() => tick());
      await service.dispose();
      await adapter.dispose();
    },
  );
  testWidgets('Android manual pairing is available under Device information', (
    tester,
  ) async {
    final adapter = MockBleAdapter();
    final service = BleService(adapter);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [bleProvider.overrideWithValue(service)],
        child: const MaterialApp(
          home: DeviceScreen(id: 'test', name: 'Device'),
        ),
      ),
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Connect'));
    await tester.pump();
    connected(adapter);
    await tester.pumpAndSettle();
    expect(adapter.bondCalls, 0);
    final pair = find.widgetWithText(OutlinedButton, 'Pair via Bluetooth');
    expect(pair, findsNothing);
    await tester.tap(find.text('Device information'));
    await tester.pumpAndSettle();
    expect(pair, findsOneWidget);
    await tester.ensureVisible(pair);
    await tester.tap(pair);
    await tester.pumpAndSettle();
    expect(adapter.bondCalls, 1);
    expect(pair, findsNothing);
    expect(find.text('Device paired.'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.runAsync(() => tick());
    await service.dispose();
    await adapter.dispose();
  });

  test('A late older pairing cannot disconnect a newer session for the same device', () async {
    final adapter = MockBleAdapter()..bondGate = Completer<void>();
    final service = BleService(adapter);
    final old = service.connectAndDiscover(
      'test',
      pairingPolicy: BlePairingPolicy.required,
    );
    final checkedOld = expectLater(old, throwsStateError);
    await tick();
    connected(adapter);
    await tick();
    expect(adapter.bondCalls, 1);
    final newer = service.connectAndDiscover('test');
    await tick();
    connected(adapter);
    await newer;
    expect(adapter.updates.hasListener, isTrue);
    adapter.bondGate!.complete();
    await checkedOld;
    expect(adapter.updates.hasListener, isTrue);
    expect(adapter.serviceCalls, 1);
    await service.dispose();
    await adapter.dispose();
  });

  test(
    'Disconnect during discovery never returns a ready connection',
    () async {
      final adapter = MockBleAdapter()..discovery = Completer<void>();
      final service = BleService(adapter);
      final pending = service.connectAndDiscover('test');
      final checked = expectLater(pending, throwsStateError);
      await tick();
      connected(adapter);
      await tick();
      expect(adapter.serviceCalls, 1);
      await service.disconnect('test');
      adapter.discovery!.complete();
      await checked;
      expect(adapter.updates.hasListener, isFalse);
      await service.dispose();
      await adapter.dispose();
    },
  );

  testWidgets(
    'Pairing refusal keeps Connect retry available and never claims Connected',
    (tester) async {
      final adapter = MockBleAdapter()
        ..bondError = StateError('Pairing rejected');
      final service = BleService(adapter);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            bleProvider.overrideWithValue(service),
            blePairingPolicyProvider.overrideWith(
              (ref, id) => BlePairingPolicy.required,
            ),
          ],
          child: const MaterialApp(
            home: DeviceScreen(id: 'test', name: 'Device'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Connect'));
      await tester.pump();
      connected(adapter);
      await tester.pump();
      await tester.runAsync(() => tick());
      await tester.pumpAndSettle();
      expect(find.widgetWithText(FilledButton, 'Try again'), findsOneWidget);
      expect(find.text('Connected'), findsNothing);
      expect(find.textContaining('Pairing rejected'), findsOneWidget);
      expect(adapter.serviceCalls, 0);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(() => tick());
      await service.dispose();
      await adapter.dispose();
    },
  );
}

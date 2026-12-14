import 'dart:async';

import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:nodelink/app/providers.dart';
import 'package:nodelink/core/services/ble/ble_models.dart';
import 'package:nodelink/core/services/ble/ble_service.dart';
import 'package:nodelink/core/services/nfc/nfc_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nfc_manager/nfc_manager.dart';

import 'support/mock_ble_adapter.dart';
import 'support/mock_nfc_manager.dart';

import 'package:nodelink/core/services/nfc/nfc_models.dart';

void main() {
  test('Explicit disconnect cancels reconnect without a later retry', () async {
    final adapter = MockBleAdapter();
    final service = BleService(adapter);
    final attempt = service.reconnect('test');
    final checked = expectLater(attempt, throwsStateError);

    await Future<void>.delayed(Duration.zero);
    await service.disconnect('test');
    await checked;
    await Future<void>.delayed(const Duration(milliseconds: 450));

    expect(adapter.connectCalls, 1);
    expect(adapter.cancelled, isTrue);

    await service.dispose();
    await adapter.dispose();
  });

  test('Discovery result cannot escape after service disposal', () async {
    final adapter = MockBleAdapter()..discovery = Completer<void>();
    final service = BleService(adapter);
    final discovery = service.services('test');
    final checked = expectLater(discovery, throwsStateError);
    await service.dispose();
    adapter.discovery!.complete();
    await checked;
  });
  test(
    'Stopping while adapter readiness is pending never starts a late scan',
    () async {
      final adapter = MockBleAdapter();
      final service = BleService(adapter);
      final container = ProviderContainer(
        overrides: [bleProvider.overrideWithValue(service)],
      );
      final scanner = container.read(scannerProvider.notifier);
      final starting = scanner.start();
      await Future<void>.delayed(Duration.zero);
      await scanner.stop();
      adapter.statuses.add(BluetoothAdapterState.on);
      await starting;
      expect(adapter.scanCalls, 0);
      expect(container.read(scannerProvider).scanning, isFalse);
      container.dispose();
      await service.dispose();
      await adapter.statuses.close();
    },
  );
  test(
    'Disposal cancels a pending BLE connection and emits disconnected',
    () async {
      final adapter = MockBleAdapter();
      final service = BleService(adapter);
      final states = service.connections.toList();
      final connecting = service.connect('test');
      final checked = expectLater(connecting, throwsStateError);
      await Future<void>.delayed(Duration.zero);
      await service.dispose();
      await checked;
      expect(
        (await states).last.connectionState,
        BleConnectionState.disconnected,
      );
      await service.dispose();
      await adapter.updates.close();
    },
  );
  test(
    'BLE connection waits for connected event and disposes subscription',
    () async {
      final adapter = MockBleAdapter();
      final service = BleService(adapter);
      final connection = service.connect('test');
      await Future<void>.delayed(Duration.zero);
      adapter.updates.add(
        const BleConnectionUpdate(
          deviceId: 'test',
          connectionState: BleConnectionState.connecting,
        ),
      );
      adapter.updates.add(
        const BleConnectionUpdate(
          deviceId: 'test',
          connectionState: BleConnectionState.connected,
        ),
      );
      await connection;
      await service.dispose();
      expect(adapter.cancelled, isTrue);
      await adapter.updates.close();
    },
  );
  test('BLE disconnect before ready fails and releases connection', () async {
    final adapter = MockBleAdapter();
    final service = BleService(adapter);
    final attempt = service.connect('test');
    final checked = expectLater(attempt, throwsStateError);
    await Future<void>.delayed(Duration.zero);
    adapter.updates.add(
      const BleConnectionUpdate(
        deviceId: 'test',
        connectionState: BleConnectionState.disconnected,
      ),
    );
    await checked;
    expect(adapter.cancelled, isTrue);
    await service.dispose();
    await adapter.updates.close();
  });
  test('NFC timeout always stops native session', () async {
    final adapter = MockNfcAdapter();
    final service = NfcService(
      manager: adapter,
      timeout: const Duration(milliseconds: 5),
    );
    await expectLater(service.session(), throwsA(isA<NfcReadException>()));
    expect(adapter.stopped, isTrue);
  });
  test(
    'NFC user cancellation stops session and rejects overlapping sessions',
    () async {
      final adapter = MockNfcAdapter();
      final service = NfcService(manager: adapter);
      final pending = service.session();
      final checked = expectLater(pending, throwsA(isA<NfcReadException>()));
      await adapter.started.future;
      await expectLater(service.session(), throwsA(isA<NfcReadException>()));
      await service.cancel();
      await checked;
      expect(adapter.stopped, isTrue);
    },
  );
  test(
    'Unsupported NFC produces recoverable failure without session',
    () async {
      final adapter = MockNfcAdapter()
        ..availability = NfcAvailability.unsupported;
      await expectLater(
        NfcService(manager: adapter).session(),
        throwsA(isA<NfcReadException>()),
      );
      expect(adapter.started.isCompleted, isFalse);
    },
  );
  testWidgets('BLE scanning stops at 30 seconds, not the old 12-second limit', (
    tester,
  ) async {
    final adapter = MockBleAdapter();
    final service = BleService(adapter);
    final container = ProviderContainer(
      overrides: [bleProvider.overrideWithValue(service)],
    );
    final scanner = container.read(scannerProvider.notifier);
    final pending = scanner.start();
    await tester.pump();
    adapter.statuses.add(BluetoothAdapterState.on);
    await tester.pump();
    await pending;
    expect(adapter.scanCalls, 1);
    await tester.pump(const Duration(seconds: 29));
    expect(container.read(scannerProvider).scanning, isTrue);
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(milliseconds: 1));
    expect(adapter.discoveries.hasListener, isFalse);
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pump();
    expect(container.read(scannerProvider).scanning, isFalse);
    container.dispose();
    await service.dispose();
    await adapter.dispose();
  });
}

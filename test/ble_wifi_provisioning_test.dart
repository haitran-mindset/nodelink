import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nodelink/app/providers.dart';
import 'package:nodelink/core/services/ble/ble_service.dart';
import 'package:nodelink/core/services/ble/ble_wifi_provisioning.dart';
import 'package:nodelink/features/ble_pairing/presentation/ble_wifi_provision_screen.dart';

import 'support/mock_ble_adapter.dart';

class _ProvisionMockBleAdapter extends MockBleAdapter {
  final List<List<int>> writtenChunks = [];
  final StreamController<List<int>> notifyStream =
      StreamController<List<int>>.broadcast();
  int negotiatedMtu = 23;
  List<int>? autoReplyOnWrite;

  @override
  Future<int> mtu(String id, int size) async => negotiatedMtu;

  @override
  Future<void> write(
    BluetoothCharacteristic characteristic,
    List<int> bytes, {
    bool withResponse = true,
  }) async {
    writtenChunks.add(List<int>.from(bytes));
    if (autoReplyOnWrite != null) {
      scheduleMicrotask(() {
        if (!notifyStream.isClosed) notifyStream.add(autoReplyOnWrite!);
      });
    }
  }

  @override
  Stream<List<int>> notifications(BluetoothCharacteristic characteristic) =>
      notifyStream.stream;

  @override
  Future<void> dispose() async {
    await notifyStream.close();
    await super.dispose();
  }
}

class _FakeCharacteristic extends BluetoothCharacteristic {
  _FakeCharacteristic({
    required super.serviceUuid,
    required super.characteristicUuid,
    required this.props,
  }) : super(remoteId: const DeviceIdentifier('esp32-1'));

  final CharacteristicProperties props;

  @override
  CharacteristicProperties get properties => props;
}

class _FakeService implements BluetoothService {
  _FakeService({required this.serviceUuid, required this.characteristics});

  @override
  final Guid serviceUuid;

  @override
  Guid get uuid => serviceUuid;

  @override
  final List<BluetoothCharacteristic> characteristics;

  @override
  DeviceIdentifier get remoteId => const DeviceIdentifier('esp32-1');

  @override
  Guid? get primaryServiceUuid => null;

  @override
  bool get isPrimary => true;

  @override
  bool get isSecondary => false;

  @override
  BluetoothService? get primaryService => null;

  @override
  List<BluetoothService> get includedServices => const [];

  @override
  DeviceIdentifier get deviceId => remoteId;
}

BluetoothService _fakeNusService() {
  final serviceUuid = Guid('6e400001-b5a3-f393-e0a9-e50e24dcca9e');
  final rx = _FakeCharacteristic(
    serviceUuid: serviceUuid,
    characteristicUuid: Guid('6e400002-b5a3-f393-e0a9-e50e24dcca9e'),
    props: const CharacteristicProperties(
      write: true,
      writeWithoutResponse: true,
    ),
  );
  final tx = _FakeCharacteristic(
    serviceUuid: serviceUuid,
    characteristicUuid: Guid('6e400003-b5a3-f393-e0a9-e50e24dcca9e'),
    props: const CharacteristicProperties(notify: true),
  );
  return _FakeService(serviceUuid: serviceUuid, characteristics: [rx, tx]);
}

void main() {
  group('BleWifiPayloadCodec', () {
    test('validates SSID and password lengths', () {
      expect(
        () => BleWifiPayloadCodec.validate(ssid: '', password: ''),
        throwsFormatException,
      );
      expect(
        () => BleWifiPayloadCodec.validate(ssid: 'a' * 33, password: ''),
        throwsFormatException,
      );
      expect(
        () => BleWifiPayloadCodec.validate(ssid: 'Home', password: '1234'),
        throwsFormatException,
      );
      BleWifiPayloadCodec.validate(ssid: 'Home', password: '');
      BleWifiPayloadCodec.validate(ssid: 'Home', password: 'password123');
    });

    test('encodes JSON and line-text payloads and masks preview password', () {
      final jsonBytes = BleWifiPayloadCodec.encodeSinglePayload(
        format: WifiProvisionFormat.json,
        ssid: 'Office_2.4G',
        password: 'supersecret',
        pop: '1234',
      );
      expect(jsonDecode(utf8.decode(jsonBytes)), {
        'ssid': 'Office_2.4G',
        'password': 'supersecret',
        'pop': '1234',
      });

      final linesBytes = BleWifiPayloadCodec.encodeSinglePayload(
        format: WifiProvisionFormat.keyValueLines,
        ssid: 'Lab',
        password: 'password123',
      );
      expect(utf8.decode(linesBytes), contains('SSID:Lab\nPASS:password123'));

      final preview = BleWifiPayloadCodec.maskedPreview(
        format: WifiProvisionFormat.json,
        ssid: 'Office_2.4G',
        password: 'supersecret',
      );
      expect(preview, isNot(contains('supersecret')));
    });

    test('chunks payloads according to negotiated MTU', () {
      final data = List<int>.generate(45, (i) => i);
      final chunks23 = BleWifiPayloadCodec.chunk(data, mtu: 23);
      expect(chunks23.map((c) => c.length), [20, 20, 5]);

      final chunks185 = BleWifiPayloadCodec.chunk(data, mtu: 185);
      expect(chunks185, hasLength(1));
      expect(chunks185.single, data);
    });
  });

  group('BleWifiProvisioningService', () {
    test(
      'detects NUS RX/TX, chunks writes, and captures ESP32 reply',
      () async {
        final adapter = _ProvisionMockBleAdapter()..negotiatedMtu = 23;
        final ble = BleService(adapter);
        final nus = _fakeNusService();
        final cmd = BleWifiProvisioningService.detectCommandCharacteristic([
          nus,
        ]);
        final status = BleWifiProvisioningService.detectStatusCharacteristic([
          nus,
        ]);
        expect(cmd, isNotNull);
        expect(status, isNotNull);

        final provisioner = BleWifiProvisioningService(ble);
        final stages = <WifiProvisionStage>[];
        final future = provisioner.provision(
          deviceId: 'esp32-1',
          format: WifiProvisionFormat.json,
          ssid: 'SmartHome_2.4G',
          password: 'mysecretpassword',
          commandCharacteristic: cmd!,
          statusCharacteristic: status,
          negotiateMtu: true,
          confirmationTimeout: const Duration(seconds: 2),
          onStage: stages.add,
        );

        await Future<void>.delayed(Duration.zero);
        adapter.notifyStream.add(
          utf8.encode('{"status":"connected","ip":"192.168.1.50"}'),
        );
        final result = await future;

        expect(result.confirmedByDevice, isTrue);
        expect(result.deviceResponseText, contains('192.168.1.50'));
        expect(result.chunksSent, greaterThan(1));
        final reassembled = adapter.writtenChunks.expand((e) => e).toList();
        expect(jsonDecode(utf8.decode(reassembled)), {
          'ssid': 'SmartHome_2.4G',
          'password': 'mysecretpassword',
        });
        expect(stages, contains(WifiProvisionStage.completed));

        await ble.dispose();
        await adapter.dispose();
      },
    );
  });

  group('BleWifiProvisionScreen UI', () {
    testWidgets('provisions ESP32 over BLE and displays device reply', (
      tester,
    ) async {
      final adapter = _ProvisionMockBleAdapter()
        ..negotiatedMtu = 185
        ..autoReplyOnWrite = utf8.encode('OK:192.168.1.99');
      final ble = BleService(adapter);
      final nus = _fakeNusService();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [bleProvider.overrideWithValue(ble)],
          child: MaterialApp(
            home: BleWifiProvisionScreen(
              deviceId: 'esp32-1',
              deviceName: 'ESP32_Node',
              services: [nus],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.text('Wi-Fi network name (SSID)'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'Wi-Fi network name (SSID)'),
        'Workshop_WiFi',
      );
      await tester.enterText(
        find.widgetWithText(
          TextField,
          'Wi-Fi password (leave blank if open)',
        ),
        '12345678',
      );
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.text('Send Wi-Fi to device'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(find.text('Send Wi-Fi to device'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Send Wi-Fi to device'));
      await tester.pump();
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pumpAndSettle();
      expect(adapter.writtenChunks, isNotEmpty);

      await tester.scrollUntilVisible(
        find.text('Device replied'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Device replied'), findsOneWidget);
      expect(find.text('OK:192.168.1.99'), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      await ble.dispose();
      await adapter.dispose();
    });
  });
}

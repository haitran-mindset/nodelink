import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nodelink/app/providers.dart';
import 'package:nodelink/core/services/ble/ble_models.dart';
import 'package:nodelink/core/services/ble/ble_service.dart';
import 'package:nodelink/core/services/ble/ble_wifi_provisioning.dart';
import 'package:nodelink/core/services/ble/esp_wifi_device_info.dart';
import 'package:nodelink/core/services/ble/esp_wifi_transport.dart';
import 'package:nodelink/features/ble_pairing/presentation/ble_wifi_provision_screen.dart';
import 'package:nodelink/features/ble_pairing/presentation/device_screen.dart';
import 'package:nodelink/features/ble_pairing/presentation/iot_wifi_setup_screen.dart';

import 'support/mock_ble_adapter.dart';

class _ProvisionMockBleAdapter extends MockBleAdapter {
  final List<List<int>> writtenChunks = [];
  final StreamController<List<int>> notifyStream =
      StreamController<List<int>>.broadcast();
  int negotiatedMtu = 23;
  List<int>? autoReplyOnWrite;
  List<BluetoothService> deviceServices = [];
  int securityVersion = 1;
  bool failHandshakeTransport = false;

  @override
  Future<List<int>> read(BluetoothCharacteristic characteristic) async {
    if (characteristic.uuid == Guid('ff50')) {
      return utf8.encode(
        jsonEncode({
          'prov': {
            'ver': 'v1.1',
            'sec_ver': securityVersion,
            'cap': ['wifi_scan'],
          },
        }),
      );
    }
    return super.read(characteristic);
  }

  @override
  Future<List<BluetoothService>> services(String id) async => deviceServices;

  @override
  Future<int> mtu(String id, int size) async => negotiatedMtu;

  @override
  Future<void> write(
    BluetoothCharacteristic characteristic,
    List<int> bytes, {
    bool withResponse = true,
  }) async {
    if (failHandshakeTransport && characteristic.uuid == Guid('ff51')) {
      throw Exception('Simulated GATT write failure');
    }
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
    this.endpoint,
  }) : super(remoteId: const DeviceIdentifier('esp32-1'));

  final CharacteristicProperties props;
  final String? endpoint;

  @override
  List<BluetoothDescriptor> get descriptors => [
    if (endpoint case final name?) _EndpointDescriptor(this, name),
  ];

  @override
  CharacteristicProperties get properties => props;
}

class _EndpointDescriptor extends BluetoothDescriptor {
  _EndpointDescriptor(BluetoothCharacteristic characteristic, this.endpoint)
    : super(
        remoteId: characteristic.remoteId,
        serviceUuid: characteristic.serviceUuid,
        characteristicUuid: characteristic.uuid,
        descriptorUuid: Guid('2901'),
      );

  final String endpoint;

  @override
  Future<List<int>> read({int timeout = 15}) async => utf8.encode(endpoint);
}

BluetoothService _fakeEspService() {
  final serviceUuid = Guid('021a9004-0382-4aea-bff4-6b3f1c5adfb4');
  return _FakeService(
    serviceUuid: serviceUuid,
    characteristics: [
      for (final (uuid, endpoint) in [
        ('ff50', 'proto-ver'),
        ('ff51', 'prov-session'),
        ('ff52', 'prov-config'),
        ('ff53', 'prov-scan'),
        ('ff54', 'custom-info'),
      ])
        _FakeCharacteristic(
          serviceUuid: serviceUuid,
          characteristicUuid: Guid(uuid),
          props: const CharacteristicProperties(read: true, write: true),
          endpoint: endpoint,
        ),
    ],
  );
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
  test(
    'ESP-IDF discovery exposes optional device information endpoint',
    () async {
      final adapter = _ProvisionMockBleAdapter();
      final ble = BleService(adapter);
      addTearDown(() async {
        await ble.dispose();
        await adapter.dispose();
      });

      final transport = await EspWifiTransport.discover(
        ble,
        'esp32-1',
        [_fakeEspService()],
      );
      expect(transport.endpoints, contains(EspWifiDeviceInfo.endpoint));
      expect(adapter.writtenChunks, isEmpty);
      await transport.disconnect();
    },
  );

  test(
    'ESP-IDF device information preserves field names and hides credentials',
    () {
      final info = EspWifiDeviceInfo.parse(
        utf8.encode(
          jsonEncode({
            'model': ' Smart Hub ',
            'firmware_version': '1.4.2',
            'serialNumber': 'AB1234',
            'hardware_version': 'rev B',
            'password': 'ignored',
          }),
        ),
      );
      expect(info?.details, [
        (label: 'model', value: ' Smart Hub '),
        (label: 'firmware_version', value: '1.4.2'),
        (label: 'serialNumber', value: 'AB1234'),
        (label: 'hardware_version', value: 'rev B'),
      ]);
    },
  );

  test('ESP-IDF device information displays firmware-specific fields', () {
    final info = EspWifiDeviceInfo.parse(
      utf8.encode(
        jsonEncode({
          'board': 'ESP32-C3',
          'uptime': 60,
          'capabilities': {
            'wifi': true,
            'ports': ['USB', 'UART'],
            'apiToken': 'hidden',
          },
          'credentials': {'username': 'hidden'},
        }),
      ),
    );

    expect(info?.details, [
      (label: 'board', value: 'ESP32-C3'),
      (label: 'uptime', value: '60'),
      (label: 'capabilities · wifi', value: 'true'),
      (label: 'capabilities · ports · 1', value: 'USB'),
      (label: 'capabilities · ports · 2', value: 'UART'),
    ]);
  });

  test('ESP-IDF device information accepts a C string terminator', () {
    final payload = utf8.encode('{"model":"Smart Hub"}');
    expect(EspWifiDeviceInfo.parse([...payload, 0])?.details, [
      (label: 'model', value: 'Smart Hub'),
    ]);
    expect(
      EspWifiDeviceInfo.parse([...payload.take(4), 0, ...payload.skip(4)]),
      isNull,
    );
  });

  test(
    'ESP-IDF device information is optional and ignores unusable replies',
    () {
      expect(EspWifiDeviceInfo.parse(utf8.encode('not JSON')), isNull);
      expect(EspWifiDeviceInfo.parse([255]), isNull);
      expect(EspWifiDeviceInfo.parse(utf8.encode('[]')), isNull);
      expect(
        EspWifiDeviceInfo.parse(
          utf8.encode(
            jsonEncode({
              'model': ' ',
              'firmwareVersion': null,
              'serialNumber': ' ',
            }),
          ),
        ),
        isNull,
      );
    },
  );

  testWidgets(
    'UART Wi-Fi configuration remains under Advanced setup',
    (
      tester,
    ) async {
      final adapter = _ProvisionMockBleAdapter()
        ..deviceServices = [_fakeNusService()];
      final service = BleService(adapter);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [bleProvider.overrideWithValue(service)],
          child: const MaterialApp(
            home: DeviceScreen(id: 'esp32-1', name: 'ESP32'),
          ),
        ),
      );
      expect(find.text('Set up Wi-Fi'), findsNothing);
      await tester.tap(find.text('Connect'));
      await tester.pump();
      adapter.updates.add(
        const BleConnectionUpdate(
          deviceId: 'esp32-1',
          connectionState: BleConnectionState.connected,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Set up Wi-Fi'), findsNothing);
      await tester.scrollUntilVisible(
        find.text('Advanced setup'),
        160,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('Advanced setup'));
      await tester.pumpAndSettle();
      final manual = find.text('Manual Wi-Fi setup');
      await tester.ensureVisible(manual);
      await tester.tap(manual);
      await tester.pumpAndSettle();
      expect(find.byType(BleWifiProvisionScreen), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await service.dispose();
      await adapter.dispose();
    },
  );

  for (final security in [0, 1, 2]) {
    testWidgets('ESP-IDF setup gates Wi-Fi behind security $security', (
      tester,
    ) async {
      final adapter = _ProvisionMockBleAdapter()
        ..deviceServices = [_fakeEspService()]
        ..securityVersion = security;
      final service = BleService(adapter);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [bleProvider.overrideWithValue(service)],
          child: const MaterialApp(
            home: DeviceScreen(id: 'esp32-1', name: 'ESP32'),
          ),
        ),
      );
      await tester.tap(find.text('Connect'));
      await tester.pump();
      adapter.updates.add(
        const BleConnectionUpdate(
          deviceId: 'esp32-1',
          connectionState: BleConnectionState.connected,
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Set up Wi-Fi'));
      await tester.pumpAndSettle();
      expect(find.byType(IotWifiSetupScreen), findsOneWidget);
      expect(adapter.bondCalls, 0);
      expect(find.text('Scan Wi-Fi networks'), findsNothing);
      expect(find.text('Wi-Fi network name'), findsNothing);
      expect(adapter.writtenChunks, [utf8.encode('---')]);
      if (security == 0) {
        expect(
          find.textContaining('supported encrypted setup session'),
          findsOneWidget,
        );
      } else {
        final code = find.widgetWithText(TextField, 'Setup code (PoP)');
        expect(tester.widget<TextField>(code).obscureText, isTrue);
        await tester.tap(find.byTooltip('Show PoP code'));
        await tester.pump();
        expect(tester.widget<TextField>(code).obscureText, isFalse);
        await tester.tap(find.byTooltip('Hide PoP code'));
        await tester.pump();
        expect(tester.widget<TextField>(code).obscureText, isTrue);
        expect(
          find.text('Setup username'),
          security == 2 ? findsOneWidget : findsNothing,
        );
        final verify = find.widgetWithText(FilledButton, 'Verify setup code');
        expect(tester.widget<FilledButton>(verify).onPressed, isNull);
        if (security == 1) {
          adapter.failHandshakeTransport = true;
          await tester.enterText(code, 'test-code');
          await tester.pump();
          await tester.tap(verify);
          await tester.pumpAndSettle();
          expect(
            find.textContaining('Bluetooth could not exchange setup data'),
            findsOneWidget,
          );
        }
      }
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await service.dispose();
      await adapter.dispose();
    });
  }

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

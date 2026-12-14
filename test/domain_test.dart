import 'dart:convert';
import 'dart:typed_data';

import 'package:nodelink/core/services/ble/ble_service.dart';
import 'package:nodelink/core/services/mqtt/mqtt_service.dart';
import 'package:nodelink/core/services/nfc/ndef_codec.dart';
import 'package:nodelink/features/device_management/data/device_repository.dart';
import 'package:nodelink/features/device_onboarding/application/onboarding.dart';
import 'package:nodelink/features/device_onboarding/domain/device_identity.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ndef_record/ndef_record.dart';

const identity = DeviceIdentity(
  deviceId: 'NODE-1',
  deviceType: 'NODE',
  serialNumber: 'SN-1',
  bleServiceUuid: '0000180a-0000-1000-8000-00805f9b34fb',
);

class FakeProtocol implements DeviceProtocol {
  bool trusted = true;

  @override
  Future<DeviceIdentity> identify(String id) async => identity;

  @override
  Future<bool> authenticate(String id, DeviceIdentity identity) async =>
      trusted;

  @override
  Future<void> configure(String id, Map<String, Object> configuration) async {}
}

void main() {
  test('MQTT parser bounds input and requires a JSON object', () {
    expect(MqttService.parseJson(utf8.encode('{"value":42}'))['value'], 42);
    expect(
      () => MqttService.parseJson(utf8.encode('[]')),
      throwsFormatException,
    );
    expect(
      () => MqttService.parseJson(List.filled(65537, 0)),
      throwsFormatException,
    );
    expect(() => MqttService.parseJson([255]), throwsFormatException);
  });
  test('Payload roundtrip and strict version, UUID and field validation', () {
    expect(
      DeviceIdentity.parse(jsonEncode(identity.toJson())).deviceId,
      'NODE-1',
    );
    for (final payload in [
      {...identity.toJson(), 'version': 2},
      {...identity.toJson(), 'bleServiceUuid': 'SERVICE_UUID'},
      {...identity.toJson(), 'deviceId': ''},
      {...identity.toJson(), 'serialNumber': 12},
    ]) {
      expect(
        () => DeviceIdentity.parse(jsonEncode(payload)),
        throwsFormatException,
      );
    }
    expect(() => DeviceIdentity.parse('[]'), throwsFormatException);
    expect(() => DeviceIdentity.parse('x' * 5000), throwsFormatException);
  });
  test('Queue preserves ordering and recovers from command failure', () async {
    final queue = CommandQueue();
    final order = <int>[];
    final first = queue.run(() async {
      order.add(1);
      throw StateError('failed');
    });
    final checked = expectLater(first, throwsStateError);
    final second = queue.run(() async {
      order.add(2);
      return 42;
    });
    await checked;
    expect(await second, 42);
    expect(order, [1, 2]);
  });
  test(
    'Onboarding rejects untrusted firmware and mismatched NFC identity',
    () async {
      final protocol = FakeProtocol()..trusted = false;
      final repo = DevelopmentDeviceRepository();
      final onboarding = Onboarding(protocol, repo);
      await expectLater(onboarding.register('transport'), throwsStateError);
      expect(await repo.list(), isEmpty);
      protocol.trusted = true;
      await expectLater(
        onboarding.register(
          'transport',
          hint: const DeviceIdentity(
            deviceId: 'OTHER',
            deviceType: 'NODE',
            serialNumber: 'SN-1',
            bleServiceUuid: '0000180a-0000-1000-8000-00805f9b34fb',
          ),
        ),
        throwsStateError,
      );
      expect(await repo.list(), isEmpty);
      await onboarding.register('transport');
      expect((await repo.list()).single.identity.deviceId, 'NODE-1');
    },
  );
  test(
    'Production backend absence never reports successful registration',
    () async {
      await expectLater(
        UnconfiguredDeviceRepository().register(identity),
        throwsStateError,
      );
    },
  );
  test('NDEF UTF8 Text parsing rejects malformed length', () {
    NdefRecord text(List<int> payload) => NdefRecord(
      typeNameFormat: TypeNameFormat.wellKnown,
      type: Uint8List.fromList([84]),
      identifier: Uint8List(0),
      payload: Uint8List.fromList(payload),
    );
    expect(
      NdefCodec.decodeText(text([2, 101, 110, ...utf8.encode('Hello')])),
      'Hello',
    );
    expect(() => NdefCodec.decodeText(text([63])), throwsFormatException);
    expect(() => NdefCodec.decodeText(text([])), throwsFormatException);
    expect(() => NdefCodec.decodeText(text([128])), throwsFormatException);
  });
}

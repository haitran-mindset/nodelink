import 'dart:async';

import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:nodelink/core/services/ble/ble_adapter.dart';
import 'package:flutter_test/flutter_test.dart';

class ConnectedTestDevice extends BluetoothDevice {
  ConnectedTestDevice()
    : super(remoteId: const DeviceIdentifier('test-device'));

  @override
  bool get isConnected => true;
}

class RecordingCharacteristic extends BluetoothCharacteristic {
  RecordingCharacteristic()
    : super(
        remoteId: const DeviceIdentifier('test-device'),
        serviceUuid: Guid('180a'),
        characteristicUuid: Guid('2a29'),
      );

  final values = StreamController<List<int>>.broadcast();
  final notificationRequests = <bool>[];
  final writes = <({List<int> bytes, bool withoutResponse})>[];
  Completer<bool>? enabling;
  bool notifying = false;

  @override
  BluetoothDevice get device => ConnectedTestDevice();

  @override
  bool get isNotifying => notifying;

  @override
  Stream<List<int>> get onValueReceived => values.stream;

  @override
  Future<List<int>> read({int timeout = 15}) async => [1, 2, 3];

  @override
  Future<void> write(
    List<int> value, {
    bool withoutResponse = false,
    bool allowLongWrite = false,
    int timeout = 15,
  }) async {
    writes.add((bytes: List.of(value), withoutResponse: withoutResponse));
  }

  @override
  Future<bool> setNotifyValue(
    bool notify, {
    int timeout = 15,
    bool forceIndications = false,
  }) async {
    notificationRequests.add(notify);
    if (notify && enabling != null) await enabling!.future;
    notifying = notify;
    return true;
  }
}

void main() {
  const adapter = FlutterBluePlusAdapter(license: License.commercial);

  test(
    'GATT adapter preserves read bytes and both write response modes',
    () async {
      final characteristic = RecordingCharacteristic();

      expect(await adapter.read(characteristic), [1, 2, 3]);
      await adapter.write(characteristic, [10], withResponse: true);
      await adapter.write(characteristic, [20], withResponse: false);

      expect(characteristic.writes.map((write) => write.bytes), [
        [10],
        [20],
      ]);
      expect(
        characteristic.writes.map((write) => write.withoutResponse),
        [false, true],
      );

      await characteristic.values.close();
    },
  );

  test(
    'Notifications forward values and disable CCCD on cancellation',
    () async {
      final characteristic = RecordingCharacteristic();
      final received = <List<int>>[];
      final subscription = adapter
          .notifications(characteristic)
          .listen(received.add);

      await Future<void>.delayed(Duration.zero);
      characteristic.values.add([42]);
      await Future<void>.delayed(Duration.zero);
      await subscription.cancel();

      expect(received, [
        [42],
      ]);
      expect(characteristic.notificationRequests, [true, false]);
      expect(characteristic.notifying, isFalse);

      await characteristic.values.close();
    },
  );

  test(
    'Cancelling during notification setup still disables notifications',
    () async {
      final characteristic = RecordingCharacteristic()
        ..enabling = Completer<bool>();
      final subscription = adapter.notifications(characteristic).listen((_) {});
      final cancelling = subscription.cancel();

      expect(characteristic.notificationRequests, [true]);
      characteristic.enabling!.complete(true);
      await cancelling;

      expect(characteristic.notificationRequests, [true, false]);
      expect(characteristic.notifying, isFalse);

      await characteristic.values.close();
    },
  );

  test('Notification setup errors reach the subscriber', () async {
    final characteristic = RecordingCharacteristic()
      ..enabling = Completer<bool>();
    final errorReceived = Completer<Object>();
    final subscription = adapter
        .notifications(characteristic)
        .listen(
          (_) {},
          onError: (Object error) => errorReceived.complete(error),
        );

    characteristic.enabling!.completeError(StateError('CCCD rejected'));
    expect(await errorReceived.future, isA<StateError>());
    await subscription.cancel();
    await characteristic.values.close();
  });
}

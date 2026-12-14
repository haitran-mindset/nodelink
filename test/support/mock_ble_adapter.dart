import 'dart:async';

import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:nodelink/core/services/ble/ble_adapter.dart';
import 'package:nodelink/core/services/ble/ble_models.dart';

class MockBleAdapter implements BleAdapter {
  final updates = StreamController<BleConnectionUpdate>.broadcast();

  final statuses = StreamController<BluetoothAdapterState>.broadcast();

  final discoveries = StreamController<BleDevice>.broadcast();

  bool cancelled = false;
  int scanCalls = 0;
  int connectCalls = 0;
  int bondCalls = 0;
  int serviceCalls = 0;
  Completer<void>? bondGate;
  Object? bondError;
  Completer<void>? discovery;

  @override
  Stream<BluetoothAdapterState> get status => statuses.stream;

  @override
  Stream<BleDevice> scan({List<Guid> services = const []}) {
    scanCalls++;
    return discoveries.stream;
  }

  @override
  Stream<BleConnectionUpdate> connectToDevice(String id) {
    connectCalls++;
    updates.onCancel = () => cancelled = true;
    return updates.stream;
  }

  @override
  Future<List<BluetoothService>> services(String id) async {
    serviceCalls++;
    await discovery?.future;
    return [];
  }

  @override
  Future<List<int>> read(BluetoothCharacteristic characteristic) async => [
    1,
    2,
  ];

  @override
  Future<void> write(
    BluetoothCharacteristic characteristic,
    List<int> bytes, {
    required bool withResponse,
  }) async {}

  @override
  Stream<List<int>> notifications(BluetoothCharacteristic characteristic) =>
      const Stream.empty();

  @override
  Future<int> mtu(String id, int size) async => size;

  @override
  Future<void> bond(String id) async {
    bondCalls++;
    await bondGate?.future;
    if (bondError case final error?) throw error;
  }

  Future<void> dispose() async {
    await updates.close();
    await statuses.close();
    await discoveries.close();
  }
}

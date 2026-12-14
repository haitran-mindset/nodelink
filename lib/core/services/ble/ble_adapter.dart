import 'dart:async';
import 'dart:io';

import 'package:flutter_blue_plus/flutter_blue_plus.dart';

import 'ble_models.dart';

/// Isolates the plugin's static entry points so transport lifecycles are testable.
abstract interface class BleAdapter {
  Stream<BluetoothAdapterState> get status;

  Stream<BleDevice> scan({List<Guid> services = const []});

  Stream<BleConnectionUpdate> connectToDevice(String id);

  Future<List<BluetoothService>> services(String id);

  Future<List<int>> read(BluetoothCharacteristic characteristic);

  Future<void> write(
    BluetoothCharacteristic characteristic,
    List<int> bytes, {
    required bool withResponse,
  });

  Stream<List<int>> notifications(BluetoothCharacteristic characteristic);

  Future<int> mtu(String id, int size);

  Future<void> bond(String id);
}

class FlutterBluePlusAdapter implements BleAdapter {
  const FlutterBluePlusAdapter({required this.license});

  final License license;

  @override
  Stream<BluetoothAdapterState> get status async* {
    if (!await FlutterBluePlus.isSupported) {
      yield BluetoothAdapterState.unavailable;
      return;
    }

    yield* FlutterBluePlus.adapterState;
  }

  @override
  Stream<BleDevice> scan({List<Guid> services = const []}) {
    late final StreamController<BleDevice> controller;
    StreamSubscription<List<ScanResult>>? subscription;
    Future<void>? starting;
    var cancelled = false;

    controller = StreamController<BleDevice>(
      onListen: () {
        subscription = FlutterBluePlus.onScanResults.listen(
          (results) {
            if (cancelled) return;

            for (final result in results) {
              final advertisement = result.advertisementData;
              final manufacturerData = <int>[
                for (final entry in advertisement.manufacturerData.entries) ...[
                  entry.key & 0xff,
                  (entry.key >> 8) & 0xff,
                  ...entry.value,
                ],
              ];

              controller.add(
                BleDevice(
                  id: result.device.remoteId.str,
                  name: advertisement.advName.isNotEmpty
                      ? advertisement.advName
                      : result.device.platformName,
                  rssi: result.rssi,
                  manufacturerData: List.unmodifiable(manufacturerData),
                ),
              );
            }
          },
          onError: (Object error, StackTrace stack) {
            if (!cancelled) controller.addError(error, stack);
          },
        );

        starting = FlutterBluePlus.startScan(
          withServices: services,
          continuousUpdates: true,
          timeout: bleScanDuration,
        );

        unawaited(
          starting!.catchError((Object error, StackTrace stack) {
            if (!cancelled) controller.addError(error, stack);
          }),
        );
      },
      onCancel: () async {
        cancelled = true;
        try {
          await starting;
        } catch (_) {
          // The original start error has already been forwarded to the caller.
        } finally {
          await subscription?.cancel();
          await FlutterBluePlus.stopScan();
        }
      },
    );

    return controller.stream;
  }

  @override
  Stream<BleConnectionUpdate> connectToDevice(String id) {
    final device = BluetoothDevice.fromId(id);
    late final StreamController<BleConnectionUpdate> controller;
    StreamSubscription<BluetoothConnectionState>? subscription;
    Future<void>? connecting;
    var cancelled = false;
    var connected = false;

    controller = StreamController<BleConnectionUpdate>(
      onListen: () {
        controller.add(
          BleConnectionUpdate(
            deviceId: id,
            connectionState: BleConnectionState.connecting,
          ),
        );

        subscription = device.connectionState.listen(
          (state) {
            if (cancelled) return;

            // The plugin immediately emits the current (initially disconnected)
            // state. That initial value is not a failed connection attempt.
            if (state == BluetoothConnectionState.connected) {
              connected = true;
            } else if (!connected) {
              return;
            }

            controller.add(
              BleConnectionUpdate(
                deviceId: id,
                connectionState: state == BluetoothConnectionState.connected
                    ? BleConnectionState.connected
                    : BleConnectionState.disconnected,
              ),
            );
          },
          onError: (Object error, StackTrace stack) {
            if (!cancelled) controller.addError(error, stack);
          },
        );

        connecting = () async {
          try {
            await device.connect(
              license: license,
              timeout: const Duration(seconds: 15),
              mtu: null,
            );

            if (cancelled) await device.disconnect(queue: false);
          } catch (error, stack) {
            if (!cancelled) controller.addError(error, stack);
          }
        }();
        unawaited(connecting);
      },
      onCancel: () async {
        cancelled = true;
        await subscription?.cancel();
        await device.disconnect(queue: false);
        await connecting;
      },
    );

    return controller.stream;
  }

  @override
  Future<List<BluetoothService>> services(String id) =>
      BluetoothDevice.fromId(id).discoverServices(timeout: 10);

  @override
  Future<List<int>> read(BluetoothCharacteristic characteristic) =>
      characteristic.read(timeout: 10);

  @override
  Future<void> write(
    BluetoothCharacteristic characteristic,
    List<int> bytes, {
    required bool withResponse,
  }) => characteristic.write(
    bytes,
    withoutResponse: !withResponse,
    timeout: 10,
  );

  @override
  Stream<List<int>> notifications(BluetoothCharacteristic characteristic) {
    late final StreamController<List<int>> controller;
    StreamSubscription<List<int>>? subscription;
    Future<bool>? enabling;
    var cancelled = false;

    controller = StreamController<List<int>>(
      onListen: () {
        subscription = characteristic.onValueReceived.listen(
          (bytes) {
            if (!cancelled) controller.add(bytes);
          },
          onError: (Object error, StackTrace stack) {
            if (!cancelled) controller.addError(error, stack);
          },
        );

        enabling = characteristic.setNotifyValue(true, timeout: 10);
        unawaited(
          enabling!.then<void>(
            (enabled) {
              if (!enabled && !cancelled) {
                controller.addError(
                  StateError('Notifications were not enabled.'),
                );
              }
            },
            onError: (Object error, StackTrace stack) {
              if (!cancelled) controller.addError(error, stack);
            },
          ),
        );
      },
      onCancel: () async {
        cancelled = true;
        await subscription?.cancel();
        try {
          await enabling;
          if (characteristic.device.isConnected && characteristic.isNotifying) {
            await characteristic.setNotifyValue(false, timeout: 10);
          }
        } catch (_) {
          // A disconnected peripheral has already invalidated its subscription.
        }
      },
    );

    return controller.stream;
  }

  @override
  Future<int> mtu(String id, int size) async {
    final device = BluetoothDevice.fromId(id);
    if (Platform.isAndroid) return device.requestMtu(size, timeout: 10);

    // CoreBluetooth negotiates MTU itself; iOS does not expose a request API.
    return device.mtu.first.timeout(const Duration(seconds: 10));
  }

  @override
  Future<void> bond(String id) async {
    if (!Platform.isAndroid) {
      throw UnsupportedError(
        'This platform manages pairing through protected GATT access. '
        'Use automatic pairing for this project.',
      );
    }
    await BluetoothDevice.fromId(id).createBond(timeout: 60);
  }
}

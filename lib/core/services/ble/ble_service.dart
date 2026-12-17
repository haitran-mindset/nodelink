import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';

import 'ble_adapter.dart';
import 'ble_models.dart';

/// Serializes operations without poisoning the queue after a command fails.
class CommandQueue {
  Future<void> _tail = Future.value();

  Future<T> run<T>(Future<T> Function() operation) {
    final result = _tail.then((_) => operation());
    _tail = result.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return result;
  }
}

class BleService {
  BleService(this.adapter);

  final BleAdapter adapter;
  final queue = CommandQueue();

  bool _disposed = false;
  final Map<String, Completer<void>> _connecting = {};
  final Map<String, int> _connectionGenerations = {};

  final Map<String, StreamSubscription<BleConnectionUpdate>> _links = {};
  final _connectedIds = <String>{};
  final _states = StreamController<BleConnectionUpdate>.broadcast();

  Stream<BleConnectionUpdate> get connections => _states.stream;
  bool isConnected(String id) => _connectedIds.contains(id);
  Stream<BluetoothAdapterState> get status => adapter.status;

  Stream<BleDevice> scan({List<Guid> services = const []}) =>
      adapter.scan(services: services);

  Future<void> connect(String id) {
    final generation = _nextGeneration(id);
    return _connect(id, generation);
  }

  Future<void> _connect(String id, int generation) async {
    _checkConnectionGeneration(id, generation);
    await _disconnect(id);
    _checkConnectionGeneration(id, generation);
    final ready = Completer<void>();
    _connecting[id] = ready;
    if (kDebugMode) debugPrint('[BLE link] Connecting');
    unawaited(
      ready.future.then<void>((_) {}, onError: (Object _, StackTrace _) {}),
    );
    try {
      _links[id] = adapter
          .connectToDevice(id)
          .listen(
            (event) {
              if (_connectionGenerations[id] != generation) return;
              if (event.connectionState == BleConnectionState.connected) {
                _connectedIds.add(id);
              } else if (event.connectionState ==
                  BleConnectionState.disconnected) {
                _connectedIds.remove(id);
              }
              if (kDebugMode) {
                debugPrint('[BLE link] ${event.connectionState.name}');
              }
              if (!_states.isClosed) _states.add(event);
              if (event.connectionState == BleConnectionState.connected &&
                  !ready.isCompleted) {
                ready.complete();
              }
              if (event.connectionState == BleConnectionState.disconnected &&
                  !ready.isCompleted) {
                ready.completeError(
                  StateError('The device disconnected. Try again.'),
                );
              }
            },
            onError: (Object error) {
              if (_connectionGenerations[id] != generation) return;
              _connectedIds.remove(id);
              if (!ready.isCompleted) ready.completeError(error);
            },
          );
      await ready.future.timeout(const Duration(seconds: 16));
      _checkConnectionGeneration(id, generation);
    } catch (error) {
      if (kDebugMode) {
        debugPrint('[BLE link] Connect failed: ${error.runtimeType}');
      }
      if (_connectionGenerations[id] == generation) await _disconnect(id);
      rethrow;
    } finally {
      if (identical(_connecting[id], ready)) {
        _connecting.remove(id);
      }
    }
  }

  Future<void> reconnect(String id, {int attempts = 2}) async {
    if (attempts < 1 || attempts > 3) throw RangeError.range(attempts, 1, 3);
    final generation = _nextGeneration(id);

    for (var attempt = 0; attempt < attempts; attempt++) {
      _checkConnectionGeneration(id, generation);
      try {
        await _connect(id, generation);
        return;
      } catch (_) {
        _checkConnectionGeneration(id, generation);
        if (attempt == attempts - 1) rethrow;
        if (kDebugMode) debugPrint('[BLE link] Retrying connection');
        await Future<void>.delayed(Duration(milliseconds: 400 * (attempt + 1)));
      }
    }
  }

  /// One setup flow. Pairing errors are not retried as connection failures.
  /// Required pairing must be supported by the adapter; never assume success.
  Future<List<BluetoothService>> connectAndDiscover(
    String id, {
    BlePairingPolicy pairingPolicy = BlePairingPolicy.automatic,
    void Function(BleConnectionStage stage)? onStage,
  }) async {
    onStage?.call(BleConnectionStage.connecting);
    await reconnect(id);
    final generation = _connectionGenerations[id]!;
    try {
      _checkReadyConnection(id, generation);
      if (pairingPolicy == BlePairingPolicy.required) {
        onStage?.call(BleConnectionStage.pairing);
        await bond(id);
        _checkReadyConnection(id, generation);
      }
      if (kDebugMode) debugPrint('[BLE link] Discovering GATT services');
      onStage?.call(BleConnectionStage.discovering);
      _checkReadyConnection(id, generation);
      final discovered = await services(id);
      _checkReadyConnection(id, generation);
      if (kDebugMode) {
        debugPrint('[BLE link] GATT ready: ${discovered.length} services');
      }
      return discovered;
    } catch (error) {
      if (kDebugMode) {
        debugPrint('[BLE link] Setup failed: ${error.runtimeType}');
      }
      // A cancelled or superseded setup must not disconnect a newer session.
      if (_connectionGenerations[id] == generation) await disconnect(id);
      rethrow;
    }
  }

  int _nextGeneration(String id) {
    final generation = (_connectionGenerations[id] ?? 0) + 1;
    _connectionGenerations[id] = generation;
    return generation;
  }

  void _checkConnectionGeneration(String id, int generation) {
    _checkActive();
    if (_connectionGenerations[id] != generation) {
      throw StateError('The connection was cancelled.');
    }
  }

  void _checkReadyConnection(String id, int generation) {
    _checkConnectionGeneration(id, generation);
    if (!_connectedIds.contains(id)) {
      throw StateError('The device disconnected. Connect again.');
    }
  }

  Future<void> disconnect(String id) {
    if (kDebugMode) debugPrint('[BLE link] Disconnect requested');
    _nextGeneration(id);
    return _disconnect(id);
  }

  Future<void> _disconnect(String id) async {
    _connectedIds.remove(id);
    final pending = _connecting.remove(id);
    if (pending != null && !pending.isCompleted) {
      pending.completeError(StateError('The connection was cancelled.'));
    }
    await _links.remove(id)?.cancel();
    if (!_states.isClosed) {
      _states.add(
        BleConnectionUpdate(
          deviceId: id,
          connectionState: BleConnectionState.disconnected,
        ),
      );
    }
  }

  Future<List<BluetoothService>> services(String id) async {
    _checkActive();
    final result = await adapter
        .services(id)
        .timeout(const Duration(seconds: 10));
    _checkActive();
    return result;
  }

  Future<List<int>> read(BluetoothCharacteristic characteristic) => queue.run(
    () {
      _checkActive();
      return adapter.read(characteristic).timeout(const Duration(seconds: 10));
    },
  );

  Future<void> write(
    BluetoothCharacteristic characteristic,
    List<int> bytes, {
    bool withResponse = true,
  }) => queue.run(() {
    _checkActive();
    if (bytes.any((byte) => byte < 0 || byte > 255)) {
      throw const FormatException('Invalid byte.');
    }
    return adapter
        .write(characteristic, bytes, withResponse: withResponse)
        .timeout(const Duration(seconds: 10));
  });

  Stream<List<int>> notifications(BluetoothCharacteristic characteristic) {
    _checkActive();
    return adapter.notifications(characteristic);
  }

  Future<int> mtu(String id, int size) {
    _checkActive();
    return adapter.mtu(id, size);
  }

  Future<void> bond(String id) async {
    final generation = _connectionGenerations[id] ?? 0;
    _checkReadyConnection(id, generation);
    if (kDebugMode) debugPrint('[BLE link] Pairing started');
    try {
      await adapter.bond(id);
      _checkReadyConnection(id, generation);
      if (kDebugMode) debugPrint('[BLE link] Pairing completed');
    } catch (error) {
      if (kDebugMode) {
        debugPrint('[BLE link] Pairing failed: ${error.runtimeType}');
      }
      rethrow;
    }
  }

  void _checkActive() {
    if (_disposed) {
      throw StateError('The BLE session has ended. Reconnect to continue.');
    }
  }

  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    for (final id in _links.keys.toList()) {
      await disconnect(id);
    }
    await _states.close();
  }
}

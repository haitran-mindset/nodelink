import 'dart:convert';
import 'dart:typed_data';

import 'package:esp_prov_core/esp_prov_core.dart';
import 'package:flutter/foundation.dart' show debugPrint, kDebugMode;
import 'package:flutter_blue_plus/flutter_blue_plus.dart';

import 'ble_models.dart';
import 'ble_service.dart';
import 'esp_wifi_device_info.dart';

/// Espressif protocomm over the BLE connection owned by Device details.
final class EspWifiTransport implements ProvTransport {
  EspWifiTransport._(this._ble, this._deviceId, this._characteristics);

  static final _descriptionUuid = Guid('2901');
  static const _requiredEndpoints = {
    ProvEndpoints.protoVer,
    ProvEndpoints.session,
    ProvEndpoints.config,
  };

  final BleService _ble;
  final String _deviceId;
  final Map<String, BluetoothCharacteristic> _characteristics;
  Uint8List? _versionResponse;
  bool _closed = false;

  static Iterable<
    ({BluetoothCharacteristic characteristic, BluetoothDescriptor descriptor})
  >
  _candidates(BluetoothService service) sync* {
    for (final characteristic in service.characteristics) {
      final properties = characteristic.properties;
      if (!properties.read || !properties.write) continue;
      for (final descriptor in characteristic.descriptors) {
        if (descriptor.uuid == _descriptionUuid) {
          yield (characteristic: characteristic, descriptor: descriptor);
          break;
        }
      }
    }
  }

  static bool maySupportProvisioning(List<BluetoothService> services) =>
      services.any(
        (service) => _candidates(service).length >= _requiredEndpoints.length,
      );

  static Future<EspWifiTransport> discover(
    BleService ble,
    String deviceId,
    List<BluetoothService> services,
  ) async {
    for (final service in services) {
      final candidates = _candidates(service).toList();
      if (candidates.length < _requiredEndpoints.length) continue;
      final endpoints = <String, BluetoothCharacteristic>{};
      for (final candidate in candidates) {
        final value = await ble.queue.run(
          () => candidate.descriptor.read(timeout: 5),
        );
        final endpoint = utf8
            .decode(value, allowMalformed: true)
            .split('\u0000')
            .first;
        if (_requiredEndpoints.contains(endpoint) ||
            endpoint == ProvEndpoints.scan ||
            endpoint == ProvEndpoints.ctrl ||
            endpoint == EspWifiDeviceInfo.endpoint) {
          endpoints[endpoint] = candidate.characteristic;
        }
      }
      if (_requiredEndpoints.every(endpoints.containsKey)) {
        if (kDebugMode) {
          debugPrint(
            '[BLE provisioning] Endpoints: ${endpoints.keys.join(', ')}',
          );
        }
        return EspWifiTransport._(ble, deviceId, endpoints);
      }
    }
    throw UnsupportedCapability('ESP-IDF Wi-Fi provisioning');
  }

  Future<DeviceInfo> readInfo() async {
    final bytes = await send(
      ProvEndpoints.protoVer,
      Uint8List.fromList([45, 45, 45]),
    );
    return DeviceInfo.parse(utf8.decode(bytes));
  }

  @override
  Set<String> get endpoints => _characteristics.keys.toSet();

  @override
  Stream<void> get onDisconnected => _ble.connections
      .where(
        (event) =>
            event.deviceId == _deviceId &&
            event.connectionState == BleConnectionState.disconnected,
      )
      .map<void>((_) {});

  @override
  Future<Uint8List> send(String endpoint, Uint8List request) => _ble.queue.run(
    () async {
      if (_closed || !_ble.isConnected(_deviceId)) {
        throw const DeviceDisconnected('The Bluetooth connection has ended.');
      }
      final characteristic = _characteristics[endpoint];
      if (characteristic == null) throw UnknownEndpoint(endpoint);
      if (endpoint == ProvEndpoints.protoVer && _versionResponse != null) {
        return Uint8List.fromList(_versionResponse!);
      }
      final elapsed = kDebugMode ? (Stopwatch()..start()) : null;
      var writing = true;
      if (kDebugMode) debugPrint('[BLE provisioning] $endpoint request');
      try {
        // A protocomm request is one GATT write, followed by one read.
        await _ble.adapter
            .write(characteristic, request, withResponse: true)
            .timeout(const Duration(seconds: 10));
        writing = false;
        final response = Uint8List.fromList(
          await _ble.adapter
              .read(characteristic)
              .timeout(const Duration(seconds: 10)),
        );
        if (endpoint == ProvEndpoints.protoVer) _versionResponse = response;
        if (elapsed != null) {
          debugPrint(
            '[BLE provisioning] $endpoint reply in ${elapsed.elapsedMilliseconds} ms',
          );
        }
        return response;
      } on Exception catch (error) {
        if (kDebugMode) {
          final code = error is FlutterBluePlusException
              ? ' code=${error.code}'
              : '';
          debugPrint(
            '[BLE provisioning] $endpoint ${writing ? 'write' : 'read'} failed: ${error.runtimeType}$code',
          );
        }
        if (!_ble.isConnected(_deviceId)) {
          throw const DeviceDisconnected('The Bluetooth connection has ended.');
        }
        throw TransportException(
          'Could not communicate with the device.',
          cause: error,
        );
      }
    },
  );

  @override
  Future<void> disconnect() async {
    // Device details owns the shared BLE link.
    _closed = true;
  }
}

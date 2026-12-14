import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:mqtt_client/mqtt_client.dart';
import 'package:mqtt_client/mqtt_server_client.dart';

/// Optional TLS transport. Reconnect is explicitly requested and bounded;
/// subscriptions must be restored by the caller after a new connection.
class MqttService {
  MqttServerClient? _client;
  int _generation = 0;
  bool _disposed = false;
  final _state = StreamController<MqttConnectionState>.broadcast();

  Stream<MqttConnectionState> get state => _state.stream;
  Stream<List<MqttReceivedMessage<MqttMessage>>>? get messages =>
      _client?.updates;

  Future<void> connect({
    required String host,
    required String clientId,
    String? username,
    String? password,
    int port = 8883,
    int attempts = 1,
  }) async {
    if (_disposed) throw StateError('MQTT service disposed');
    if (attempts < 1 || attempts > 3) throw RangeError.range(attempts, 1, 3);
    if (host.isEmpty || clientId.isEmpty) {
      throw ArgumentError('Host and clientId required');
    }
    disconnect();
    final generation = _generation;
    for (var attempt = 0; attempt < attempts; attempt++) {
      if (_disposed || generation != _generation) {
        throw StateError('MQTT connection cancelled');
      }
      final client = MqttServerClient.withPort(host, clientId, port)
        ..secure = true
        ..securityContext = SecurityContext.defaultContext
        ..keepAlivePeriod = 30
        ..autoReconnect = false;
      _client = client;
      client.onDisconnected = () {
        if (!_state.isClosed && generation == _generation) {
          _state.add(MqttConnectionState.disconnected);
        }
      };
      _state.add(MqttConnectionState.connecting);
      try {
        await client
            .connect(username, password)
            .timeout(const Duration(seconds: 15));
        if (_disposed || generation != _generation) {
          throw StateError('MQTT connection cancelled');
        }
        if (client.connectionStatus?.state != MqttConnectionState.connected) {
          throw StateError('The MQTT broker rejected the connection.');
        }
        _state.add(MqttConnectionState.connected);
        return;
      } catch (_) {
        client.disconnect();
        if (identical(_client, client)) _client = null;
        if (_disposed || generation != _generation || attempt == attempts - 1) {
          rethrow;
        }
        await Future<void>.delayed(
          Duration(milliseconds: 500 * (1 << attempt)),
        );
      }
    }
  }

  MqttServerClient get _connected {
    final client = _client;
    if (client == null ||
        client.connectionStatus?.state != MqttConnectionState.connected) {
      throw StateError('MQTT is not connected.');
    }
    return client;
  }

  void subscribe(String topic, {MqttQos qos = MqttQos.atLeastOnce}) =>
      _connected.subscribe(topic, qos);
  void unsubscribe(String topic) => _connected.unsubscribe(topic);
  void publish(
    String topic,
    String message, {
    MqttQos qos = MqttQos.atLeastOnce,
  }) {
    if (utf8.encode(message).length > 65536) {
      throw const FormatException('MQTT payload is too large.');
    }
    final payload = MqttClientPayloadBuilder()..addUTF8String(message);
    _connected.publishMessage(topic, qos, payload.payload!);
  }

  /// Decodes JSON without trusting its business schema; the caller validates it.
  static Map<String, dynamic> parseJson(List<int> bytes) {
    if (bytes.length > 65536) {
      throw const FormatException('MQTT payload is too large.');
    }
    final value = jsonDecode(utf8.decode(bytes));
    if (value is! Map<String, dynamic>) {
      throw const FormatException('MQTT JSON object required');
    }
    return value;
  }

  void disconnect() {
    _generation++;
    _client?.disconnect();
    _client = null;
    if (!_state.isClosed) _state.add(MqttConnectionState.disconnected);
  }

  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    disconnect();
    await _state.close();
  }
}

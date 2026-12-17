import 'dart:async';
import 'dart:convert';

import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/providers.dart';
import '../../../core/errors/error_message.dart';
import '../../../core/services/ble/ble_gatt_catalog.dart';
import '../../../core/services/ble/ble_models.dart';
import '../../../core/services/ble/ble_service.dart';
import '../../device_onboarding/application/onboarding.dart';
import '../../device_onboarding/domain/device_identity.dart';

enum GattLogDirection { read, write, notify }

class GattLogEntry {
  const GattLogEntry({
    required this.timestamp,
    required this.direction,
    required this.characteristicUuid,
    required this.hex,
    this.text,
  });

  final DateTime timestamp;
  final GattLogDirection direction;
  final String characteristicUuid;
  final String hex;
  final String? text;

  String get directionLabel => switch (direction) {
    GattLogDirection.read => 'RX',
    GattLogDirection.write => 'TX',
    GattLogDirection.notify => 'NOTIFY',
  };
}

class DeviceConnectionState {
  const DeviceConnectionState({
    this.busy = false,
    this.connected = false,
    this.pairingCompleted = false,
    this.stage,
    this.message = 'Not connected',
    this.hasError = false,
    this.services = const [],
    this.subscribed = false,
    this.logs = const [],
  });

  final bool busy;
  final bool connected;
  final bool pairingCompleted;
  final BleConnectionStage? stage;
  final String message;
  final bool hasError;
  final List<BluetoothService> services;
  final bool subscribed;
  final List<GattLogEntry> logs;

  DeviceConnectionState copyWith({
    bool? busy,
    bool? connected,
    bool? pairingCompleted,
    BleConnectionStage? Function()? stage,
    String? message,
    bool? hasError,
    List<BluetoothService>? services,
    bool? subscribed,
    List<GattLogEntry>? logs,
  }) => DeviceConnectionState(
    busy: busy ?? this.busy,
    connected: connected ?? this.connected,
    pairingCompleted: pairingCompleted ?? this.pairingCompleted,
    stage: stage != null ? stage() : this.stage,
    message: message ?? this.message,
    hasError: hasError ?? this.hasError,
    services: services ?? this.services,
    subscribed: subscribed ?? this.subscribed,
    logs: logs ?? this.logs,
  );
}

final deviceConnectionProvider = NotifierProvider.autoDispose
    .family<DeviceConnectionController, DeviceConnectionState, String>(
      DeviceConnectionController.new,
    );

class DeviceConnectionController extends Notifier<DeviceConnectionState> {
  DeviceConnectionController(this.deviceId);

  final String deviceId;
  StreamSubscription<List<int>>? _notification;
  BleService? _activeBle;

  @override
  DeviceConnectionState build() {
    ref.listen(connectionProvider, (_, next) {
      if (next.isLoading) return;
      if (next.hasError) {
        _resetConnection('The connection has ended.');
        return;
      }

      final event = next.asData?.value;
      if (event == null || event.deviceId != deviceId) return;

      if (event.connectionState == BleConnectionState.disconnected) {
        if (state.stage != null) {
          if (state.connected) {
            state = state.copyWith(connected: false, services: const []);
          }
          return;
        }
        _resetConnection('Disconnected', preserveError: state.hasError);
        return;
      }
      // Raw transport connectivity is not the completion of the setup flow.
      if (state.stage != null) return;

      state = state.copyWith(
        connected: event.connectionState == BleConnectionState.connected,
        message: event.connectionState == BleConnectionState.connected
            ? 'Connected'
            : event.connectionState.name,
        hasError: false,
      );
    });

    ref.onDispose(() {
      unawaited(_releaseConnection());
    });

    return const DeviceConnectionState();
  }

  Future<void> _releaseConnection() async {
    try {
      await _notification?.cancel();
    } catch (_) {
      // Notification cleanup may race with a native disconnection.
    }
    _notification = null;

    try {
      await _activeBle?.disconnect(deviceId);
    } catch (_) {
      // The native adapter may already be unavailable during route teardown.
    }
  }

  Future<void> _run(Future<void> Function() action) async {
    if (state.busy) return;
    state = state.copyWith(busy: true);
    try {
      await action();
    } catch (error) {
      _showMessage(formatUserError(error), isError: true);
    } finally {
      if (ref.mounted) {
        state = state.copyWith(busy: false, stage: () => null);
      }
    }
  }

  void _showMessage(String message, {bool isError = false}) {
    if (!ref.mounted) return;
    state = state.copyWith(message: message, hasError: isError);
  }

  void _resetConnection(String message, {bool preserveError = false}) {
    unawaited(_notification?.cancel());
    _notification = null;
    if (!ref.mounted) return;
    state = state.copyWith(
      connected: false,
      pairingCompleted: false,
      services: const [],
      subscribed: false,
      message: preserveError ? state.message : message,
      hasError: preserveError ? state.hasError : false,
    );
  }

  void _showStage(BleConnectionStage stage) {
    if (!ref.mounted) return;
    state = state.copyWith(
      stage: () => stage,
      hasError: false,
      message: switch (stage) {
        BleConnectionStage.connecting => 'Connecting to device…',
        BleConnectionStage.pairing =>
          'Pairing… Follow any request from your phone.',
        BleConnectionStage.discovering => 'Loading device services…',
      },
    );
  }

  Future<void> toggleConnection() => _run(() async {
    final ble = ref.read(bleProvider);
    _activeBle = ble;

    if (state.connected) {
      await ble.disconnect(deviceId);
      if (ref.mounted) _resetConnection('Disconnected');
      return;
    }

    final pairingPolicy = ref.read(blePairingPolicyProvider(deviceId));
    final services = await ble.connectAndDiscover(
      deviceId,
      pairingPolicy: pairingPolicy,
      onStage: _showStage,
    );
    if (!ref.mounted) return;

    state = state.copyWith(
      connected: true,
      services: services,
      pairingCompleted: pairingPolicy == BlePairingPolicy.required,
      message: 'Connected',
      hasError: false,
    );
  });

  Future<void> refreshServices() => _run(() async {
    final services = await ref.read(bleProvider).services(deviceId);
    if (ref.mounted) state = state.copyWith(services: services);
  });

  Future<void> checkMtu() => _run(() async {
    final mtu = await ref.read(bleProvider).mtu(deviceId, 185);
    _showMessage('Platform MTU: $mtu');
  });

  Future<void> createBond() => _run(() async {
    _showStage(BleConnectionStage.pairing);
    await ref.read(bleProvider).bond(deviceId);
    if (!state.connected) {
      throw StateError('The device disconnected during pairing.');
    }
    if (ref.mounted) {
      state = state.copyWith(pairingCompleted: true);
      _showMessage('Device paired.');
    }
  });

  static const _maxLogs = 50;

  void _appendLog(
    GattLogDirection direction,
    BluetoothCharacteristic characteristic,
    List<int> bytes,
  ) {
    if (!ref.mounted) return;
    final entry = GattLogEntry(
      timestamp: DateTime.now(),
      direction: direction,
      characteristicUuid: characteristic.uuid.toString(),
      hex: BleGattCatalog.formatHex(bytes),
      text: BleGattCatalog.formatPrintableText(bytes),
    );
    final updated = [entry, ...state.logs];
    if (updated.length > _maxLogs) {
      updated.removeRange(_maxLogs, updated.length);
    }
    state = state.copyWith(logs: List.unmodifiable(updated));
  }

  void clearLogs() {
    if (!ref.mounted) return;
    state = state.copyWith(logs: const []);
  }

  Future<void> readCharacteristic(BluetoothCharacteristic characteristic) =>
      _run(() async {
        final bytes = await ref.read(bleProvider).read(characteristic);
        _appendLog(GattLogDirection.read, characteristic, bytes);
        final hex = BleGattCatalog.formatHex(bytes);
        final text = BleGattCatalog.formatPrintableText(bytes);
        _showMessage(text == null ? 'Read: $hex' : 'Read: $hex ("$text")');
      });

  Future<void> writeHex(
    BluetoothCharacteristic characteristic,
    String rawHex, {
    required bool withResponse,
  }) => _run(() async {
    final hex = rawHex.replaceAll(RegExp(r'\s'), '');
    if (hex.isEmpty ||
        hex.length.isOdd ||
        !RegExp(r'^[0-9a-fA-F]+$').hasMatch(hex)) {
      throw const FormatException('Invalid hexadecimal input.');
    }

    final bytes = [
      for (var index = 0; index < hex.length; index += 2)
        int.parse(hex.substring(index, index + 2), radix: 16),
    ];

    await ref
        .read(bleProvider)
        .write(characteristic, bytes, withResponse: withResponse);
    _appendLog(GattLogDirection.write, characteristic, bytes);

    _showMessage(
      'Sent ${bytes.length} bytes; protocol acknowledgement is still required.',
    );
  });

  Future<void> writeUtf8(
    BluetoothCharacteristic characteristic,
    String text, {
    required bool withResponse,
  }) => _run(() async {
    if (text.isEmpty) {
      throw const FormatException('Enter text to write.');
    }
    final bytes = utf8.encode(text);
    if (bytes.length > 512) {
      throw const FormatException('Text payload exceeds 512 UTF-8 bytes.');
    }
    await ref
        .read(bleProvider)
        .write(characteristic, bytes, withResponse: withResponse);
    _appendLog(GattLogDirection.write, characteristic, bytes);

    _showMessage(
      'Sent ${bytes.length} UTF-8 bytes; protocol acknowledgement is still required.',
    );
  });

  Future<void> subscribe(
    BluetoothCharacteristic characteristic,
  ) => _run(() async {
    await _notification?.cancel();
    if (!ref.mounted || !state.connected) return;

    _notification = ref.read(bleProvider).notifications(characteristic).listen(
      (bytes) {
        _appendLog(GattLogDirection.notify, characteristic, bytes);
        final hex = BleGattCatalog.formatHex(bytes);
        final text = BleGattCatalog.formatPrintableText(bytes);
        _showMessage(
          text == null ? 'Notification: $hex' : 'Notification: $hex ("$text")',
        );
      },
      onError: (Object error) =>
          _showMessage(formatUserError(error), isError: true),
    );
    state = state.copyWith(subscribed: true);
  });

  Future<void> unsubscribe() => _run(() async {
    await _notification?.cancel();
    _notification = null;
    if (ref.mounted) state = state.copyWith(subscribed: false);
  });

  Future<void> configure(String rawJson) => _run(() async {
    final protocol = ref.read(deviceProtocolProvider);
    if (protocol == null) {
      throw StateError(
        'Firmware DeviceProtocol is required for configuration.',
      );
    }
    if (rawJson.length > 4096) {
      throw const FormatException('Configuration is too large.');
    }

    final configuration = jsonDecode(rawJson);
    if (configuration is! Map<String, dynamic> ||
        configuration.values.any((value) => value == null)) {
      throw const FormatException(
        'Configuration must be a JSON object without null values.',
      );
    }

    final identity = await protocol.identify(deviceId);
    if (!await protocol.authenticate(deviceId, identity)) {
      throw StateError('Device authentication failed.');
    }

    await protocol.configure(deviceId, configuration.cast<String, Object>());
    _showMessage('The firmware accepted the configuration.');
  });

  Future<void> registerDevice({DeviceIdentity? hint}) => _run(() async {
    final protocol = ref.read(deviceProtocolProvider);
    if (protocol == null) {
      throw StateError(
        'Firmware DeviceProtocol is not configured. '
        'Device authentication and registration are unavailable.',
      );
    }

    final identity = await Onboarding(
      protocol,
      ref.read(repositoryProvider),
    ).register(deviceId, hint: hint);
    if (!ref.mounted) return;

    ref.invalidate(devicesProvider);
    _showMessage(
      development
          ? 'Registered ${identity.deviceId} in development memory only; '
                'no backend request was sent.'
          : 'The backend confirmed registration of ${identity.deviceId}.',
    );
  });
}

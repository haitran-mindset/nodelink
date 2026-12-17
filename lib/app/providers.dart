import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:permission_handler/permission_handler.dart';

import '../core/errors/error_message.dart';
import '../core/networking/api_client.dart';
import '../core/services/ble/ble_adapter.dart';
import '../core/services/ble/ble_models.dart';
import '../core/services/ble/ble_service.dart';
import '../core/services/mqtt/mqtt_service.dart';
import '../core/services/nfc/nfc_service.dart';
import '../features/device_management/data/device_repository.dart';
import '../features/device_onboarding/domain/device_identity.dart';
import 'preferences/app_preferences.dart';

const development =
    String.fromEnvironment('ENV', defaultValue: 'production') == 'development';

final appPreferencesStoreProvider = Provider<AppPreferencesStore>(
  (ref) => AppPreferencesStore(),
);

final themeProvider = NotifierProvider<ThemeController, ThemeMode>(
  ThemeController.new,
);

class ThemeController extends Notifier<ThemeMode> {
  bool _userChanged = false;

  @override
  ThemeMode build() {
    _userChanged = false;
    unawaited(_hydrate());
    return ThemeMode.system;
  }

  Future<void> _hydrate() async {
    final data = await ref.read(appPreferencesStoreProvider).load();
    if (!ref.mounted || _userChanged) return;
    state = data.themeMode;
  }

  void set(ThemeMode value) {
    _userChanged = true;
    state = value;
    unawaited(
      ref
          .read(appPreferencesStoreProvider)
          .update((current) => current.copyWith(themeMode: value)),
    );
  }
}

final bleProvider = Provider<BleService>((ref) {
  const licenseMode = String.fromEnvironment(
    'BLE_LICENSE',
    defaultValue: 'commercial',
  );

  final license = switch (licenseMode) {
    'commercial' => License.commercial,
    'nonprofit' => License.nonprofit,
    _ => throw ArgumentError('BLE_LICENSE must be commercial or nonprofit.'),
  };
  final service = BleService(FlutterBluePlusAdapter(license: license));
  ref.onDispose(() => unawaited(service.dispose()));
  return service;
});

/// Override per device/project; required explicit pairing is Android-only.
final blePairingPolicyProvider = Provider.family<BlePairingPolicy, String>(
  (ref, deviceId) => BlePairingPolicy.automatic,
);

final nfcProvider = Provider<NfcService>((ref) {
  final service = NfcService();
  ref.onDispose(() => unawaited(service.cancel()));
  return service;
});

final adapterProvider = StreamProvider((ref) => ref.watch(bleProvider).status);

final connectionProvider = StreamProvider(
  (ref) => ref.watch(bleProvider).connections,
);

final apiClientProvider = Provider<ApiClient?>((ref) => null);

final mqttServiceProvider = Provider<MqttService?>((ref) => null);

final repositoryProvider = Provider<DeviceRepository>(
  (ref) => development
      ? DevelopmentDeviceRepository()
      : UnconfiguredDeviceRepository(),
);

final backendDiagnosticsProvider = Provider<String>((ref) {
  final api = ref.watch(apiClientProvider);
  if (api != null) return 'Configured (${api.dio.options.baseUrl})';
  final repo = ref.watch(repositoryProvider);
  if (repo is DevelopmentDeviceRepository) {
    return 'Development (in-memory)';
  }
  if (repo is UnconfiguredDeviceRepository) {
    return 'Not configured';
  }
  return 'Configured';
});

final mqttDiagnosticsProvider = Provider<String>((ref) {
  final mqtt = ref.watch(mqttServiceProvider);
  return mqtt == null ? 'Optional • Not configured' : 'Configured';
});

final devicesProvider = FutureProvider(
  (ref) => ref.watch(repositoryProvider).list(),
);

class ScanState {
  const ScanState({this.devices = const [], this.scanning = false, this.error});

  final List<BleDevice> devices;
  final bool scanning;
  final String? error;
}

final scannerProvider = NotifierProvider<Scanner, ScanState>(Scanner.new);

class Scanner extends Notifier<ScanState> {
  StreamSubscription<BleDevice>? _subscription;
  Timer? _timer;
  int _generation = 0;

  @override
  ScanState build() {
    ref.onDispose(() {
      _generation++;
      _timer?.cancel();
      unawaited(_subscription?.cancel());
    });
    return const ScanState();
  }

  Future<void> stop() async {
    final generation = ++_generation;
    _timer?.cancel();
    await _subscription?.cancel();
    if (generation != _generation || !ref.mounted) return;
    _subscription = null;
    if (kDebugMode && state.scanning) {
      debugPrint(
        '[BLE scan] Stopped: ${state.devices.length} matching devices',
      );
    }
    state = ScanState(devices: state.devices);
  }

  Future<void> start({
    String name = '',
    String namePrefix = '',
    String service = '',
    String manufacturer = '',
  }) async {
    final generation = ++_generation;
    _timer?.cancel();
    await _subscription?.cancel();
    if (generation != _generation || !ref.mounted) return;
    _subscription = null;
    state = const ScanState(scanning: true);
    if (kDebugMode) debugPrint('[BLE scan] Starting');
    try {
      if (Platform.isAndroid) {
        // Location permission is required by Android <= 30; on newer Android
        // it is only needed if deriving location. Never request it blindly.
        final sdk = await const MethodChannel('nodelink/platform')
            .invokeMethod<int>('sdkVersion');
        if (generation != _generation) return;
        final permissions =
            await (sdk != null && sdk < 31
                    ? [Permission.locationWhenInUse]
                    : [Permission.bluetoothScan, Permission.bluetoothConnect])
                .request();
        if (permissions.values.any((s) => !s.isGranted)) {
          if (kDebugMode) debugPrint('[BLE scan] Android permission denied');
          throw StateError(
            'Bluetooth permission is required. Enable it in Settings.',
          );
        }
      } else if (Platform.isIOS) {
        final permission = await Permission.bluetooth.request();
        if (!permission.isGranted) {
          if (kDebugMode) {
            debugPrint('[BLE scan] iOS Bluetooth permission denied');
          }
          throw StateError('Bluetooth permission is required.');
        }
      }
      if (generation != _generation) return;
      final adapter = ref.read(bleProvider);
      final status = await adapter.status
          .firstWhere((s) => s != BluetoothAdapterState.unknown)
          .timeout(const Duration(seconds: 5));
      if (generation != _generation) return;
      if (kDebugMode) debugPrint('[BLE scan] Adapter: ${status.name}');
      if (status != BluetoothAdapterState.on) {
        throw StateError('Bluetooth is not ready: ${status.name}');
      }
      final filters = service.trim().isEmpty
          ? <Guid>[]
          : [Guid(service.trim())];
      final prefix = namePrefix.trim().toLowerCase();
      final found = <String, BleDevice>{};
      _subscription = adapter
          .scan(services: filters)
          .listen(
            (device) {
              if (generation != _generation) return;
              if (!device.name.toLowerCase().startsWith(prefix)) return;
              if (!device.name.toLowerCase().contains(name.toLowerCase())) {
                return;
              }
              final hex = device.manufacturerData
                  .map((b) => b.toRadixString(16).padLeft(2, '0'))
                  .join();
              if (!hex.contains(
                manufacturer.toLowerCase().replaceAll(' ', ''),
              )) {
                return;
              }
              found[device.id] = device;
              final sorted = found.values.toList()
                ..sort((a, b) => b.rssi.compareTo(a.rssi));
              state = ScanState(devices: sorted, scanning: true);
            },
            onError: (Object error) {
              if (generation == _generation) {
                if (kDebugMode) {
                  debugPrint('[BLE scan] Stream failed: ${error.runtimeType}');
                }
                _timer?.cancel();
                unawaited(_subscription?.cancel());
                state = ScanState(
                  devices: state.devices,
                  error: formatUserError(error),
                );
              }
            },
          );
      _timer = Timer(bleScanDuration, () {
        if (kDebugMode) debugPrint('[BLE scan] Time limit reached');
        unawaited(stop());
      });
    } catch (error) {
      if (generation == _generation) {
        if (kDebugMode) {
          debugPrint('[BLE scan] Start failed: ${error.runtimeType}');
        }
        state = ScanState(error: formatUserError(error));
      }
    }
  }
}

final deviceProtocolProvider = Provider<DeviceProtocol?>((ref) => null);

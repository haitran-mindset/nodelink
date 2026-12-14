import '../../device_onboarding/domain/device_identity.dart';

class ManagedDevice {
  const ManagedDevice(this.identity, this.name);

  final DeviceIdentity identity;
  final String name;
}

abstract interface class DeviceRepository {
  Future<List<ManagedDevice>> list();
  Future<void> register(DeviceIdentity identity);
  Future<void> rename(String id, String name);
  Future<void> remove(String id);
}

/// Explicit development-only repository. Never represents backend confirmation.
class DevelopmentDeviceRepository implements DeviceRepository {
  final Map<String, ManagedDevice> _devices = {};

  @override
  Future<List<ManagedDevice>> list() async =>
      List.unmodifiable(_devices.values);

  @override
  Future<void> register(DeviceIdentity identity) async {
    _devices[identity.deviceId] = ManagedDevice(identity, identity.deviceId);
  }

  @override
  Future<void> rename(String id, String name) async {
    if (name.trim().isEmpty || name.length > 80) {
      throw const FormatException('Invalid device name.');
    }
    final old = _devices[id];
    if (old == null) throw StateError('Device not found.');
    _devices[id] = ManagedDevice(old.identity, name.trim());
  }

  @override
  Future<void> remove(String id) async => _devices.remove(id);
}

class UnconfiguredDeviceRepository implements DeviceRepository {
  Never _unavailable() => throw StateError(
    'The backend API is not configured. Business data cannot be confirmed.',
  );

  @override
  Future<List<ManagedDevice>> list() async => _unavailable();

  @override
  Future<void> register(DeviceIdentity identity) async => _unavailable();

  @override
  Future<void> rename(String id, String name) async => _unavailable();

  @override
  Future<void> remove(String id) async => _unavailable();
}

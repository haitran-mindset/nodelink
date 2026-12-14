import '../../device_management/data/device_repository.dart';
import '../domain/device_identity.dart';

class Onboarding {
  Onboarding(this.protocol, this.repository);

  final DeviceProtocol protocol;
  final DeviceRepository repository;

  Future<DeviceIdentity> register(
    String transportId, {
    DeviceIdentity? hint,
  }) async {
    final identity = await protocol.identify(transportId);
    if (hint != null &&
        (identity.deviceId != hint.deviceId ||
            identity.serialNumber != hint.serialNumber ||
            identity.bleServiceUuid != hint.bleServiceUuid ||
            identity.deviceType != hint.deviceType)) {
      throw StateError('Firmware identity does not match the NFC payload.');
    }
    if (!await protocol.authenticate(transportId, identity)) {
      throw StateError('Device authentication failed.');
    }
    await repository.register(identity);
    return identity;
  }
}

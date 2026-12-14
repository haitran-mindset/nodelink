const bleScanDuration = Duration(seconds: 30);

/// Discovery identifiers are transport addresses, never trusted business IDs.
class BleDevice {
  const BleDevice({
    required this.id,
    required this.name,
    required this.rssi,
    this.manufacturerData = const [],
  });

  final String id;
  final String name;
  final int rssi;
  final List<int> manufacturerData;
}

enum BleConnectionState { connecting, connected, disconnected }

class BleConnectionUpdate {
  const BleConnectionUpdate({
    required this.deviceId,
    required this.connectionState,
  });

  final String deviceId;
  final BleConnectionState connectionState;
}

/// Automatic leaves pairing to the OS when protected GATT access requires it.
/// Required uses explicit adapter bonding before service discovery (Android).
enum BlePairingPolicy { automatic, required }

enum BleConnectionStage { connecting, pairing, discovering }

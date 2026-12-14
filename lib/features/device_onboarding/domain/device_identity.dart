import 'dart:convert';

class DeviceIdentity {
  const DeviceIdentity({
    required this.deviceId,
    required this.deviceType,
    required this.serialNumber,
    required this.bleServiceUuid,
  });

  final String deviceId;
  final String deviceType;
  final String serialNumber;
  final String bleServiceUuid;

  static final uuid = RegExp(
    r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
  );
  factory DeviceIdentity.parse(String input) {
    if (utf8.encode(input).length > 4096) {
      throw const FormatException('Payload is too large.');
    }
    final data = jsonDecode(input);
    if (data is! Map<String, dynamic> || data['version'] != 1) {
      throw const FormatException('Unsupported payload version.');
    }
    String field(String key) {
      final value = data[key];
      if (value is! String ||
          value.trim().isEmpty ||
          value.length > 128 ||
          value.contains(RegExp(r'[\x00-\x1f]'))) {
        throw FormatException('Invalid field: $key');
      }
      return value;
    }

    final service = field('bleServiceUuid');
    if (!uuid.hasMatch(service)) {
      throw const FormatException('Invalid service UUID.');
    }
    return DeviceIdentity(
      deviceId: field('deviceId'),
      deviceType: field('deviceType'),
      serialNumber: field('serialNumber'),
      bleServiceUuid: service.toLowerCase(),
    );
  }

  Map<String, Object> toJson() => {
    'version': 1,
    'deviceId': deviceId,
    'deviceType': deviceType,
    'serialNumber': serialNumber,
    'bleServiceUuid': bleServiceUuid,
  };
}

/// A vendor implementation must read identity and verify firmware credentials.
/// Discovery identifiers and NFC contents are never authentication evidence.
abstract interface class DeviceProtocol {
  Future<DeviceIdentity> identify(String transportId);
  Future<bool> authenticate(String transportId, DeviceIdentity identity);
  Future<void> configure(String transportId, Map<String, Object> configuration);
}

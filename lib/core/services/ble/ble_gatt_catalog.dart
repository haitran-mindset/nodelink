import 'dart:convert';

/// Human-readable names for common Bluetooth SIG and Nordic UART GATT UUIDs.
abstract final class BleGattCatalog {
  static const Map<String, String> _knownShort = {
    // Standard Services
    '1800': 'Generic Access',
    '1801': 'Generic Attribute',
    '180a': 'Device Information',
    '180d': 'Heart Rate',
    '180f': 'Battery Service',
    '1812': 'Human Interface Device',
    '181a': 'Environmental Sensing',
    '181c': 'User Data',
    'fe59': 'Nordic DFU Service',
    // Standard Characteristics
    '2a00': 'Device Name',
    '2a01': 'Appearance',
    '2a04': 'Peripheral Preferred Connection Parameters',
    '2a05': 'Service Changed',
    '2a19': 'Battery Level',
    '2a24': 'Model Number',
    '2a25': 'Serial Number',
    '2a26': 'Firmware Revision',
    '2a27': 'Hardware Revision',
    '2a28': 'Software Revision',
    '2a29': 'Manufacturer Name',
    '2a37': 'Heart Rate Measurement',
    '2a6e': 'Temperature',
    '2a6f': 'Humidity',
  };

  static const Map<String, String> _knownFull = {
    '6e400001-b5a3-f393-e0a9-e50e24dcca9e': 'Nordic UART Service (NUS)',
    '6e400002-b5a3-f393-e0a9-e50e24dcca9e': 'Nordic UART RX (Write)',
    '6e400003-b5a3-f393-e0a9-e50e24dcca9e': 'Nordic UART TX (Notify)',
  };

  static String? lookup(String uuid) {
    final normalized = uuid.trim().toLowerCase();
    final full = _knownFull[normalized];
    if (full != null) return full;
    if (normalized.length == 4) return _knownShort[normalized];
    if (normalized.length == 36 &&
        normalized.startsWith('0000') &&
        normalized.endsWith('-0000-1000-8000-00805f9b34fb')) {
      return _knownShort[normalized.substring(4, 8)];
    }
    return null;
  }

  static String formatHex(List<int> bytes) => bytes
      .map((b) => b.toRadixString(16).padLeft(2, '0').toUpperCase())
      .join(' ');

  /// Returns printable UTF-8 text when bytes decode cleanly without control chars.
  static String? formatPrintableText(List<int> bytes) {
    if (bytes.isEmpty) return null;
    try {
      final decoded = utf8.decode(bytes);
      final printable = decoded.runes.every(
        (r) => r == 9 || r == 10 || r == 13 || (r >= 32 && r != 127),
      );
      if (!printable) return null;
      final trimmed = decoded.trim();
      return trimmed.isEmpty ? null : trimmed;
    } on FormatException {
      return null;
    }
  }
}

import 'dart:convert';
import 'dart:typed_data';

import 'package:esp_prov_core/esp_prov_core.dart';

final class EspWifiDeviceInfo {
  const EspWifiDeviceInfo._(this.details);

  static const endpoint = 'custom-info';

  final List<({String label, String value})> details;

  static Future<EspWifiDeviceInfo?> read(EspSession session) async {
    if (!session.endpoints.contains(endpoint)) return null;
    final reply = await session
        .custom(endpoint)
        .send(
          Uint8List.fromList(utf8.encode('{}')),
        );
    return parse(reply);
  }

  static EspWifiDeviceInfo? parse(List<int> bytes) {
    var end = bytes.length;
    // ESP-IDF handlers may include the terminating byte of a C string.
    while (end > 0 && bytes[end - 1] == 0) {
      end--;
    }
    final Object? payload;
    try {
      payload = jsonDecode(utf8.decoder.convert(bytes, 0, end));
    } on FormatException {
      return null;
    }
    if (payload is! Map<String, Object?>) return null;
    final details = <({String label, String value})>[];
    for (final MapEntry(:key, :value) in payload.entries) {
      _addDetails(details, key, value);
    }
    return details.isEmpty
        ? null
        : EspWifiDeviceInfo._(List.unmodifiable(details));
  }

  static String? _value(Object? value) {
    final text = switch (value) {
      final String text => text,
      num() || bool() => value.toString(),
      _ => '',
    };
    return text.trim().isEmpty ? null : text;
  }

  static bool _isSensitive(String key) {
    final normalized = key.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
    return normalized == 'pop' ||
        normalized == 'pin' ||
        normalized == 'psk' ||
        normalized == 'proofofpossession' ||
        normalized.endsWith('setupcode') ||
        normalized.endsWith('setuppin') ||
        const [
          'password',
          'passphrase',
          'token',
          'secret',
          'credential',
          'authorization',
          'privatekey',
          'apikey',
        ].any(normalized.contains);
  }

  static void _addDetails(
    List<({String label, String value})> details,
    String key,
    Object? value, {
    String parent = '',
  }) {
    if (key.trim().isEmpty || _isSensitive(key)) return;
    final label = parent.isEmpty ? key : '$parent · $key';
    switch (value) {
      case final Map<String, Object?> object:
        for (final MapEntry(:key, :value) in object.entries) {
          _addDetails(details, key, value, parent: label);
        }
      case final List<Object?> list:
        for (final (index, item) in list.indexed) {
          _addDetails(details, '${index + 1}', item, parent: label);
        }
      default:
        if (_value(value) case final text?) {
          details.add((label: label, value: text));
        }
    }
  }
}

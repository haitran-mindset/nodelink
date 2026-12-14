import 'dart:convert';
import 'dart:typed_data';

import 'package:ndef_record/ndef_record.dart';

import 'nfc_data_tools.dart';

enum NfcWifiSecurity { open, wpa2Personal }

/// Standard NDEF representations only; no device/business schema validation.
abstract final class NdefRecordFactory {
  static NdefRecord mime(String type, List<int> payload) {
    if (!RegExp(r'^[a-z0-9!#$&^_.+-]+/[a-z0-9!#$&^_.+-]+$').hasMatch(type)) {
      throw const FormatException('Enter a valid lowercase MIME type.');
    }
    return NdefRecord(
      typeNameFormat: TypeNameFormat.media,
      type: Uint8List.fromList(ascii.encode(type)),
      identifier: Uint8List(0),
      payload: Uint8List.fromList(payload),
    );
  }

  static NdefRecord text(String value, {String language = 'en'}) {
    if (value.isEmpty || utf8.encode(value).length > 4096) {
      throw const FormatException('Text must contain 1–4096 UTF-8 bytes.');
    }
    if (!RegExp(r'^[a-zA-Z][a-zA-Z0-9-]{0,62}$').hasMatch(language)) {
      throw const FormatException(
        'Enter an ASCII language code of 1–63 characters.',
      );
    }
    final lang = ascii.encode(language);
    return NdefRecord(
      typeNameFormat: TypeNameFormat.wellKnown,
      type: Uint8List.fromList([84]),
      identifier: Uint8List(0),
      payload: Uint8List.fromList([
        lang.length,
        ...lang,
        ...utf8.encode(value),
      ]),
    );
  }

  static NdefRecord url(String value) {
    final input = value.trim();
    final uri = Uri.tryParse(input);
    if (uri == null ||
        !['http', 'https'].contains(uri.scheme.toLowerCase()) ||
        uri.host.isEmpty ||
        RegExp(r'\s').hasMatch(input) ||
        input.length > 4096) {
      throw const FormatException('Enter a complete HTTP or HTTPS URL.');
    }
    final normalized = uri.toString();
    final https = uri.scheme.toLowerCase() == 'https';
    // Normalize the scheme to avoid losing characters in mixed-case input.
    final suffix = normalized.substring(normalized.indexOf('://') + 3);
    return NdefRecord(
      typeNameFormat: TypeNameFormat.wellKnown,
      type: Uint8List.fromList([85]),
      identifier: Uint8List(0),
      payload: Uint8List.fromList([
        https ? 4 : 3,
        ...utf8.encode(suffix),
      ]),
    );
  }

  static NdefRecord json(String value) {
    if (utf8.encode(value).length > 4096) {
      throw const FormatException('JSON must fit in 4096 UTF-8 bytes.');
    }
    return mime('application/json', utf8.encode(jsonEncode(jsonDecode(value))));
  }

  static NdefRecord rawHex(
    String value, {
    String mimeType = 'application/octet-stream',
  }) {
    final bytes = NfcDataTools.parse(value, NfcByteFormat.hex);
    if (bytes.isEmpty) {
      throw const FormatException('Enter at least one HEX byte.');
    }
    return mime(mimeType, bytes);
  }

  static NdefRecord wifi({
    required String ssid,
    required String password,
    NfcWifiSecurity security = NfcWifiSecurity.wpa2Personal,
  }) {
    final network = utf8.encode(ssid);
    if (network.isEmpty || network.length > 32) {
      throw const FormatException('SSID must contain 1–32 UTF-8 bytes.');
    }
    if (security == NfcWifiSecurity.wpa2Personal &&
        !(RegExp(r'^[\x20-\x7e]{8,63}$').hasMatch(password) ||
            RegExp(r'^[0-9a-fA-F]{64}$').hasMatch(password))) {
      throw const FormatException(
        'WPA2 password must be 8–63 ASCII characters or 64 HEX digits.',
      );
    }
    List<int> tlv(int tag, List<int> value) => [
      tag >> 8,
      tag & 255,
      value.length >> 8,
      value.length & 255,
      ...value,
    ];
    final open = security == NfcWifiSecurity.open;
    final credential = [
      ...tlv(0x1026, [1]),
      ...tlv(0x1045, network),
      ...tlv(0x1003, open ? [0, 1] : [0, 0x20]),
      ...tlv(0x100f, open ? [0, 1] : [0, 8]),
      ...tlv(0x1027, open ? [] : utf8.encode(password)),
      ...tlv(0x1020, List.filled(6, 255)),
    ];
    return mime('application/vnd.wfa.wsc', [
      ...tlv(0x104a, [0x10]),
      ...tlv(0x100e, credential),
    ]);
  }

  static NdefRecord vcard({
    required String name,
    String phone = '',
    String email = '',
    String organization = '',
    String title = '',
    String websiteUrl = '',
  }) {
    if (name.trim().isEmpty) {
      throw const FormatException('Enter a contact name.');
    }
    if ([
      name,
      phone,
      email,
      organization,
      title,
      websiteUrl,
    ].any((v) => utf8.encode(v).length > 1024)) {
      throw const FormatException(
        'Each contact field must fit in 1024 UTF-8 bytes.',
      );
    }
    String escape(String value) => value
        .replaceAll('\\', r'\\')
        .replaceAll('\r\n', '\n')
        .replaceAll('\r', '\n')
        .replaceAll('\n', r'\n')
        .replaceAll(';', r'\;')
        .replaceAll(',', r'\,');
    String fold(String line) {
      final out = StringBuffer();
      var length = 0;
      for (final rune in line.runes) {
        final character = String.fromCharCode(rune);
        final count = utf8.encode(character).length;
        if (length + count > 75) {
          out.write('\r\n ');
          length = 1;
        }
        out.write(character);
        length += count;
      }
      return out.toString();
    }

    final trimmedUrl = websiteUrl.trim();
    if (trimmedUrl.isNotEmpty) {
      // Reuse URL validation for website field.
      url(trimmedUrl);
    }

    final lines = [
      'BEGIN:VCARD',
      'VERSION:4.0',
      'FN:${escape(name)}',
      if (organization.trim().isNotEmpty) 'ORG:${escape(organization.trim())}',
      if (title.trim().isNotEmpty) 'TITLE:${escape(title.trim())}',
      if (phone.isNotEmpty) 'TEL;VALUE=text:${escape(phone)}',
      if (email.isNotEmpty) 'EMAIL:${escape(email)}',
      if (trimmedUrl.isNotEmpty) 'URL:$trimmedUrl',
      'END:VCARD',
    ];
    return mime(
      'text/vcard',
      utf8.encode('${lines.map(fold).join('\r\n')}\r\n'),
    );
  }

  /// Builds a multi-record Business Card NDEF message containing a full vCard
  /// and an optional direct URL record (e.g. Zalo, website, or digital profile).
  static NdefMessage businessCardBundle({
    required String name,
    String phone = '',
    String email = '',
    String organization = '',
    String title = '',
    String websiteUrl = '',
  }) {
    final trimmedUrl = websiteUrl.trim();
    return NdefMessage(
      records: [
        vcard(
          name: name,
          phone: phone,
          email: email,
          organization: organization,
          title: title,
          websiteUrl: trimmedUrl,
        ),
        if (trimmedUrl.isNotEmpty) url(trimmedUrl),
      ],
    );
  }
}

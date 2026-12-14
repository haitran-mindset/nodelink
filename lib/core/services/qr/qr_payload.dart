import 'dart:convert';

enum QrPayloadKind {
  text('Text'),
  url('URL'),
  json('JSON'),
  wifi('Wi-Fi'),
  vcard('vCard'),
  phone('Phone'),
  email('Email'),
  payment('Payment (EMVCo / VietQR)');

  const QrPayloadKind(this.label);
  final String label;
}

class QrInspection {
  QrInspection({
    required this.raw,
    required this.kind,
    required Map<String, String> fields,
    this.warning,
  }) : fields = Map.unmodifiable(fields);

  final String raw;
  final QrPayloadKind kind;
  final Map<String, String> fields;
  final String? warning;
  int get byteLength => utf8.encode(raw).length;
}

/// Offline payload processing. Transport plugins and device schemas stay outside.
abstract final class QrPayloadCodec {
  static const maxInspectBytes = 65536;
  // Conservative UTF-8 limit for QR byte mode with medium error correction.
  static const maxCreateBytes = 2000;
  static const creatableKinds = [
    QrPayloadKind.text,
    QrPayloadKind.url,
    QrPayloadKind.json,
    QrPayloadKind.wifi,
    QrPayloadKind.vcard,
  ];

  static void _check(String raw, int limit) {
    if (raw.trim().isEmpty) {
      throw const FormatException('Enter content first.');
    }
    if (raw.length > limit || utf8.encode(raw).length > limit) {
      throw FormatException('Content exceeds the $limit-byte limit.');
    }
  }

  static QrInspection inspect(String raw) {
    _check(raw, maxInspectBytes);
    final value = raw.trim();
    var kind = QrPayloadKind.text;
    final fields = <String, String>{};
    String? warning;
    if (value.startsWith('WIFI:')) {
      kind = QrPayloadKind.wifi;
      try {
        final parts = _wifiFields(value.substring(5));
        if ((parts['S'] ?? '').isEmpty) {
          throw const FormatException('Wi-Fi network name is missing.');
        }
        fields.addAll({
          'Network': parts['S']!,
          'Security': parts['T'] ?? 'nopass',
          if (parts.containsKey('P')) 'Password': parts['P']!,
          'Hidden': parts['H'] == 'true' ? 'Yes' : 'No',
        });
        if (!['WPA', 'WEP', 'nopass'].contains(parts['T'] ?? 'nopass')) {
          warning = 'This Wi-Fi security type is not supported by the creator.';
        }
      } on FormatException catch (error) {
        warning = error.message;
      }
    } else if (value.toUpperCase().startsWith('BEGIN:VCARD')) {
      kind = QrPayloadKind.vcard;
      if (!value.toUpperCase().endsWith('END:VCARD')) {
        warning = 'Incomplete vCard: END:VCARD is missing.';
      }
      final unfolded = value.replaceAll(RegExp(r'\r?\n[ \t]'), '');
      for (final line in unfolded.split(RegExp(r'\r?\n'))) {
        final colon = line.indexOf(':');
        if (colon < 0) continue;
        final name = line.substring(0, colon).split(';').first.toUpperCase();
        final label = switch (name) {
          'FN' => 'Name',
          'ORG' => 'Organization',
          'TITLE' => 'Title',
          'TEL' => 'Phone',
          'EMAIL' => 'Email',
          'URL' => 'Website',
          'VERSION' => 'Version',
          _ => null,
        };
        if (label != null) {
          final content = _unescapeVcard(line.substring(colon + 1));
          fields.update(
            label,
            (old) => '$old\n$content',
            ifAbsent: () => content,
          );
        }
      }
      if (!fields.containsKey('Name')) {
        warning ??= 'No formatted name found; inspect the raw vCard.';
      }
    } else if (value.toLowerCase().startsWith('tel:') && value.length > 4) {
      kind = QrPayloadKind.phone;
      fields['Phone'] = value.substring(4).trim();
    } else if (value.toLowerCase().startsWith('mailto:') && value.length > 7) {
      kind = QrPayloadKind.email;
      final uri = Uri.tryParse(value);
      fields['Email'] = uri?.path ?? value.substring(7).trim();
      final subject = uri?.queryParameters['subject'];
      if (subject != null && subject.isNotEmpty) {
        fields['Subject'] = subject;
      }
    } else if (value.startsWith('000201') &&
        value.contains('6304') &&
        value.length >= 20) {
      kind = QrPayloadKind.payment;
      fields['Standard'] = value.contains('A000000727')
          ? 'VietQR (NAPAS 247 / EMVCo)'
          : 'EMVCo Merchant Payment QR';
      fields['Length'] = '${value.length} characters';
    } else {
      try {
        final decoded = jsonDecode(value);
        kind = QrPayloadKind.json;
        fields['JSON'] = const JsonEncoder.withIndent('  ').convert(decoded);
      } on FormatException {
        if (value.startsWith('{') || value.startsWith('[')) {
          kind = QrPayloadKind.json;
          warning = 'Malformed JSON. Raw content is preserved.';
        } else if (value.toLowerCase().startsWith('tel:') && value.length > 4) {
          kind = QrPayloadKind.phone;
          fields['Phone'] = value.substring(4).trim();
        } else if (value.toLowerCase().startsWith('mailto:') &&
            value.length > 7) {
          kind = QrPayloadKind.email;
          final uri = Uri.tryParse(value);
          fields['Email'] = uri?.path ?? value.substring(7).trim();
          final subject = uri?.queryParameters['subject'];
          if (subject != null && subject.isNotEmpty) {
            fields['Subject'] = subject;
          }
        } else if (value.startsWith('000201') &&
            value.contains('6304') &&
            value.length >= 20) {
          kind = QrPayloadKind.payment;
          fields['Standard'] = value.contains('A000000727')
              ? 'VietQR (NAPAS 247 / EMVCo)'
              : 'EMVCo Merchant Payment QR';
          fields['Length'] = '${value.length} characters';
        } else {
          final uri = Uri.tryParse(value);
          if (uri != null &&
              ['http', 'https'].contains(uri.scheme.toLowerCase()) &&
              uri.host.isNotEmpty &&
              !value.contains(RegExp(r'\s'))) {
            kind = QrPayloadKind.url;
            fields.addAll({
              'Scheme': uri.scheme,
              'Host': uri.host,
              'Path': uri.path,
            });
          }
        }
      }
    }
    return QrInspection(raw: raw, kind: kind, fields: fields, warning: warning);
  }

  static String create(
    QrPayloadKind kind, {
    String content = '',
    String ssid = '',
    String password = '',
    String security = 'WPA',
    bool hidden = false,
    String name = '',
    String phone = '',
    String email = '',
    String organization = '',
    String title = '',
    String websiteUrl = '',
  }) {
    late String raw;
    switch (kind) {
      case QrPayloadKind.text:
        raw = content;
      case QrPayloadKind.url:
        raw = content.trim();
        if (inspect(raw).kind != QrPayloadKind.url) {
          throw const FormatException('Enter a valid http:// or https:// URL.');
        }
      case QrPayloadKind.json:
        _check(content, maxInspectBytes);
        try {
          raw = jsonEncode(jsonDecode(content));
        } on FormatException {
          throw const FormatException('Enter valid JSON.');
        }
      case QrPayloadKind.wifi:
        if (ssid.trim().isEmpty) {
          throw const FormatException('Enter a network name.');
        }
        if (!['WPA', 'WEP', 'nopass'].contains(security)) {
          throw const FormatException('Unsupported Wi-Fi security.');
        }
        if (security != 'nopass' && password.isEmpty) {
          throw const FormatException('Enter the network password.');
        }
        _singleLine([ssid, password]);
        raw =
            'WIFI:T:$security;S:${_escapeWifi(ssid)};'
            '${security == 'nopass' ? '' : 'P:${_escapeWifi(password)};'}'
            'H:$hidden;;';
      case QrPayloadKind.vcard:
        if (name.trim().isEmpty) {
          throw const FormatException('Enter a contact name.');
        }
        _singleLine([name, phone, email, organization, title, websiteUrl]);
        final trimmedUrl = websiteUrl.trim();
        if (trimmedUrl.isNotEmpty &&
            inspect(trimmedUrl).kind != QrPayloadKind.url) {
          throw const FormatException(
            'Enter a valid http:// or https:// website URL.',
          );
        }
        raw = [
          'BEGIN:VCARD',
          'VERSION:3.0',
          'FN:${_escapeVcard(name.trim())}',
          'N:;${_escapeVcard(name.trim())};;;',
          if (organization.trim().isNotEmpty)
            'ORG:${_escapeVcard(organization.trim())}',
          if (title.trim().isNotEmpty) 'TITLE:${_escapeVcard(title.trim())}',
          if (phone.trim().isNotEmpty) 'TEL:${_escapeVcard(phone.trim())}',
          if (email.trim().isNotEmpty) 'EMAIL:${_escapeVcard(email.trim())}',
          if (trimmedUrl.isNotEmpty) 'URL:$trimmedUrl',
          'END:VCARD',
        ].join('\r\n');
      case QrPayloadKind.phone:
        raw = 'tel:${content.trim()}';
      case QrPayloadKind.email:
        raw = 'mailto:${content.trim()}';
      case QrPayloadKind.payment:
        raw = content.trim();
    }
    _check(raw, maxCreateBytes);
    return raw;
  }

  static void _singleLine(List<String> values) {
    if (values.any((value) => value.contains(RegExp(r'[\x00-\x1f\x7f]')))) {
      throw const FormatException(
        'Fields must not contain control characters.',
      );
    }
  }

  static String _escapeWifi(String value) => value.replaceAllMapped(
    RegExp(r'[\\;:,"]'),
    (match) => '\\${match[0]}',
  );

  static Map<String, String> _wifiFields(String input) {
    final result = <String, String>{};
    var key = StringBuffer();
    var value = StringBuffer();
    var inValue = false;
    var escaped = false;
    void finish() {
      if (key.isNotEmpty) {
        if (!inValue || result.containsKey(key.toString())) {
          throw const FormatException('Malformed Wi-Fi fields.');
        }
        result[key.toString()] = value.toString();
      }
      key = StringBuffer();
      value = StringBuffer();
      inValue = false;
    }

    for (final rune in input.runes) {
      final char = String.fromCharCode(rune);
      final buffer = inValue ? value : key;
      if (escaped) {
        buffer.write(char);
        escaped = false;
      } else if (char == '\\') {
        escaped = true;
      } else if (char == ';') {
        finish();
      } else if (char == ':' && !inValue) {
        inValue = true;
      } else {
        buffer.write(char);
      }
    }
    if (escaped) throw const FormatException('Incomplete Wi-Fi escape.');
    finish();
    return result;
  }

  static String _escapeVcard(String value) => value.replaceAllMapped(
    RegExp(r'[\\;,]'),
    (match) => '\\${match[0]}',
  );

  static String _unescapeVcard(String value) => value.replaceAllMapped(
    RegExp(r'\\([nN\\;,])'),
    (match) => ['n', 'N'].contains(match[1]) ? '\n' : match[1]!,
  );
}

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:nodelink/core/services/qr/qr_payload.dart';

void main() {
  test('preserves raw unknown text and counts UTF-8 bytes', () {
    final result = QrPayloadCodec.inspect('  Xin chào 🌿  ');
    expect(result.kind, QrPayloadKind.text);
    expect(result.raw, '  Xin chào 🌿  ');
    expect(result.byteLength, utf8.encode(result.raw).length);
    expect(() => result.fields['x'] = 'x', throwsUnsupportedError);
  });
  test(
    'URL classification requires http host and does not execute content',
    () {
      expect(
        QrPayloadCodec.inspect('https://example.com/a?q=1').kind,
        QrPayloadKind.url,
      );
      for (final raw in ['javascript:alert(1)', 'https://', 'https://a b']) {
        expect(QrPayloadCodec.inspect(raw).kind, QrPayloadKind.text);
        expect(
          () => QrPayloadCodec.create(QrPayloadKind.url, content: raw),
          throwsFormatException,
        );
      }
    },
  );
  test('JSON validates and compacts without changing structure', () {
    final raw = QrPayloadCodec.create(
      QrPayloadKind.json,
      content: '{"x": [1, "é"]}',
    );
    expect(jsonDecode(raw), {
      'x': [1, 'é'],
    });
    expect(QrPayloadCodec.inspect(raw).kind, QrPayloadKind.json);
    expect(QrPayloadCodec.inspect('{bad').warning, isNotNull);
    expect(
      () => QrPayloadCodec.create(QrPayloadKind.json, content: '{bad'),
      throwsFormatException,
    );
  });
  test('Wi-Fi escapes delimiters and preserves Unicode/password', () {
    const network = 'Nhà;:,"\\';
    const password = 'a\\b;c:d,e"';
    final raw = QrPayloadCodec.create(
      QrPayloadKind.wifi,
      ssid: network,
      password: password,
      hidden: true,
    );
    final result = QrPayloadCodec.inspect(raw);
    expect(result.warning, isNull);
    expect(result.fields['Network'], network);
    expect(result.fields['Password'], password);
    expect(result.fields['Hidden'], 'Yes');
    final open = QrPayloadCodec.create(
      QrPayloadKind.wifi,
      ssid: 'Open',
      security: 'nopass',
      password: 'ignored',
    );
    expect(QrPayloadCodec.inspect(open).fields.containsKey('Password'), false);
    expect(QrPayloadCodec.inspect('WIFI:S:a;S:b;;').warning, isNotNull);
    expect(QrPayloadCodec.inspect('WIFI:S:a\\').warning, isNotNull);
  });
  test('vCard round trip, repeated and folded properties', () {
    final raw = QrPayloadCodec.create(
      QrPayloadKind.vcard,
      name: 'An; Nguyễn, \\',
      phone: '+84123',
      email: 'a@b.co',
      organization: 'A,B',
    );
    final result = QrPayloadCodec.inspect(raw);
    expect(result.warning, isNull);
    expect(result.fields['Name'], 'An; Nguyễn, \\');
    expect(result.fields['Organization'], 'A,B');
    final folded = QrPayloadCodec.inspect(
      'BEGIN:VCARD\r\nFN:Long\r\n name\r\nTEL:1\r\nTEL:2\r\nEND:VCARD',
    );
    expect(folded.fields['Name'], 'Longname');
    expect(folded.fields['Phone'], '1\n2');
    expect(QrPayloadCodec.inspect('BEGIN:VCARD\nFN:A').warning, isNotNull);
  });
  test('creation rejects missing fields, injection and byte overflow', () {
    for (final action in <void Function()>[
      () => QrPayloadCodec.create(QrPayloadKind.text),
      () => QrPayloadCodec.create(QrPayloadKind.wifi, ssid: 'a'),
      () => QrPayloadCodec.create(QrPayloadKind.vcard, name: 'a\nTEL:123'),
      () => QrPayloadCodec.create(QrPayloadKind.text, content: 'é' * 1001),
      () => QrPayloadCodec.inspect('x' * 65537),
    ]) {
      expect(action, throwsFormatException);
    }
    expect(
      QrPayloadCodec.create(QrPayloadKind.text, content: 'x' * 2000).length,
      2000,
    );
  });
}

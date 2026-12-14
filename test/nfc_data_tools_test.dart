import 'dart:convert';
import 'dart:typed_data';

import 'package:nodelink/core/services/nfc/nfc.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'Byte conversion validates boundaries and distinguishes ASCII previews',
    () {
      expect(NfcDataTools.parse('00:41 ff', NfcByteFormat.hex), [0, 65, 255]);
      expect(NfcDataTools.parse('0, 65 255', NfcByteFormat.decimal), [
        0,
        65,
        255,
      ]);
      expect(NfcDataTools.parse('AB', NfcByteFormat.ascii), [65, 66]);
      expect(NfcDataTools.display([0, 65, 255], NfcByteFormat.ascii), '.A.');
      expect(
        NfcDataTools.display([0, 65, 255], NfcByteFormat.decimal),
        '0 65 255',
      );
      for (final bad in ['A', 'GG', '0x41', '41-42']) {
        expect(
          () => NfcDataTools.parse(bad, NfcByteFormat.hex),
          throwsFormatException,
        );
      }
      for (final bad in ['256', '-1', '1.5', '1e2']) {
        expect(
          () => NfcDataTools.parse(bad, NfcByteFormat.decimal),
          throwsFormatException,
        );
      }
      expect(
        () => NfcDataTools.parse('é', NfcByteFormat.ascii),
        throwsFormatException,
      );
      expect(
        () => NfcDataTools.parse('AA' * 65537, NfcByteFormat.hex),
        throwsFormatException,
      );
    },
  );

  test('Known NDEF wire fixture parses Text and preserves encoded bytes', () {
    final bytes = NfcDataTools.parse(
      'D1 01 05 54 02 65 6E 48 69',
      NfcByteFormat.hex,
    );
    final message = NdefWireCodec.parse(bytes);
    expect(NdefCodec.inspect(message.records.single).text, 'Hi');
    expect(NdefWireCodec.encode(message), bytes);
    for (var length = 0; length < bytes.length; length++) {
      expect(
        () => NdefWireCodec.parse(bytes.sublist(0, length)),
        throwsFormatException,
      );
    }
  });

  test('Wire codec handles multiple records, IDs and long payloads', () {
    final message = NdefMessage(
      records: [
        NdefRecordFactory.text('Hello'),
        NdefRecord(
          typeNameFormat: TypeNameFormat.media,
          type: Uint8List.fromList(ascii.encode('application/octet-stream')),
          identifier: Uint8List.fromList([7]),
          payload: Uint8List.fromList(List.generate(256, (i) => i)),
        ),
      ],
    );
    final bytes = NdefWireCodec.encode(message);
    expect(bytes.length, message.byteLength);
    expect(NdefWireCodec.parse(bytes), message);
    expect(bytes.first & 0x80, 0x80);
    expect(bytes.first & 0x40, 0);
    expect(
      NdefWireCodec.encode(
        NdefMessage(
          records: [
            NdefRecord(
              typeNameFormat: TypeNameFormat.empty,
              type: Uint8List(0),
              identifier: Uint8List(0),
              payload: Uint8List(0),
            ),
          ],
        ),
      ),
      [0xd0, 0, 0],
    );
  });

  test('Wire codec rejects chunking, invalid boundaries, trailing and reserved data', () {
    for (final hex in [
      'F1 01 00 54',
      '51 01 00 54',
      '91 01 00 54',
      'D7 00 00',
      'D8 00 00 00',
      'D1 01 00 54 FF',
      'C1 01 FF FF FF FF 54',
      'D5 01 00 54',
    ]) {
      expect(
        () => NdefWireCodec.parse(NfcDataTools.parse(hex, NfcByteFormat.hex)),
        throwsFormatException,
        reason: hex,
      );
    }
    expect(
      () => NdefWireCodec.encode(const NdefMessage(records: [])),
      throwsFormatException,
    );
  });

  test(
    'Standard Text, URL, JSON and binary writers are schema independent',
    () {
      expect(
        NdefCodec.inspect(NdefRecordFactory.text('Xin chào', language: 'vi'))
            .text,
        'Xin chào',
      );
      expect(
        NdefCodec.inspect(NdefRecordFactory.url('HTTPS://example.com/a')).text,
        'https://example.com/a',
      );
      expect(
        NdefCodec.inspect(NdefRecordFactory.json('[1, {"other":true}]')).text,
        '[1,{"other":true}]',
      );
      final binary = NdefRecordFactory.rawHex('00 FF 80');
      expect(ascii.decode(binary.type), 'application/octet-stream');
      expect(binary.payload, [0, 255, 128]);
      expect(() => NdefRecordFactory.text(''), throwsFormatException);
      expect(
        () => NdefRecordFactory.text('Hi', language: 'é'),
        throwsFormatException,
      );
      expect(
        () => NdefRecordFactory.url('javascript:alert(1)'),
        throwsFormatException,
      );
      expect(() => NdefRecordFactory.url('example.com'), throwsFormatException);
      expect(() => NdefRecordFactory.json('{bad'), throwsFormatException);
      expect(() => NdefRecordFactory.rawHex(''), throwsFormatException);
    },
  );

  test(
    'Wi-Fi writes WSC credential TLVs for WPA2-Personal and open networks',
    () {
      Map<int, List<int>> tlvs(List<int> bytes) {
        final result = <int, List<int>>{};
        var cursor = 0;
        while (cursor < bytes.length) {
          final tag = bytes[cursor] << 8 | bytes[cursor + 1];
          final length = bytes[cursor + 2] << 8 | bytes[cursor + 3];
          result[tag] = bytes.sublist(cursor + 4, cursor + 4 + length);
          cursor += 4 + length;
        }
        expect(cursor, bytes.length);
        return result;
      }

      final record = NdefRecordFactory.wifi(
        ssid: ' Lab ',
        password: '12345678',
      );
      expect(ascii.decode(record.type), 'application/vnd.wfa.wsc');
      final top = tlvs(record.payload);
      expect(top[0x104a], [0x10]);
      final credential = tlvs(top[0x100e]!);
      expect(utf8.decode(credential[0x1045]!), ' Lab ');
      expect(credential[0x1003], [0, 0x20]);
      expect(credential[0x100f], [0, 8]);
      expect(utf8.decode(credential[0x1027]!), '12345678');
      expect(credential[0x1020], List.filled(6, 255));
      final open = tlvs(
        tlvs(
          NdefRecordFactory.wifi(
            ssid: 'Guest',
            password: 'ignored',
            security: NfcWifiSecurity.open,
          ).payload,
        )[0x100e]!,
      );
      expect(open[0x1003], [0, 1]);
      expect(open[0x100f], [0, 1]);
      expect(open[0x1027], isEmpty);
      expect(
        () => NdefRecordFactory.wifi(ssid: 'é' * 17, password: '12345678'),
        throwsFormatException,
      );
      expect(
        () => NdefRecordFactory.wifi(ssid: 'Lab', password: 'short'),
        throwsFormatException,
      );
    },
  );

  test(
    'vCard 4 escapes field injection and folds at UTF-8 byte boundaries',
    () {
      final record = NdefRecordFactory.vcard(
        name: 'Tên, họ;\\\nNOTE:injected ${'é' * 80}',
        phone: '+123',
        email: 'a@example.com',
      );
      expect(ascii.decode(record.type), 'text/vcard');
      final content = utf8.decode(record.payload);
      expect(content, startsWith('BEGIN:VCARD\r\nVERSION:4.0\r\nFN:'));
      expect(content, contains(r'Tên\, họ\;\\\nNOTE:injected'));
      expect(content, isNot(contains('\r\nNOTE:')));
      expect(content, endsWith('END:VCARD\r\n'));
      for (final line in content.split('\r\n')) {
        expect(utf8.encode(line).length, lessThanOrEqualTo(75));
      }
      expect(() => NdefRecordFactory.vcard(name: ' '), throwsFormatException);
    },
  );

  test('Export retains raw records and unread states without fabricated zero bytes', () {
    final scan = NfcSessionResult(
      tag: const NfcTagInfo(
        type: 'Classic',
        technologies: ['MifareClassic'],
        ndefAvailable: false,
      ),
      records: [NdefCodec.inspect(NdefRecordFactory.rawHex('00 FF'))],
      memory: NfcMemoryDump(
        totalSectors: 2,
        sectors: [
          NfcMemorySector(
            index: 0,
            status: NfcSectorStatus.partial,
            blocks: [
              NfcMemoryBlock(0, [1, 2]),
              const NfcMemoryBlock.unread(1),
            ],
          ),
        ],
      ),
    );
    final data =
        jsonDecode(NfcDataTools.dumpJson(scan)) as Map<String, dynamic>;
    expect(data['version'], 1);
    expect(data['records'][0]['payloadHex'], '00FF');
    expect(data['memory']['sectors'][0]['blocks'][1]['read'], isFalse);
    expect(data['memory']['sectors'][0]['blocks'][1]['hex'], isNull);
    final text = NfcDataTools.dumpText(scan);
    expect(text, contains('Block 1: NOT READ'));
    expect(text, contains('Sector 1: notRead'));
  });
  test(
    'Binary conversion preserves eight bits per byte and validates input',
    () {
      expect(
        NfcDataTools.parse('00000000 00000001 11111111', NfcByteFormat.binary),
        [0, 1, 255],
      );
      expect(
        NfcDataTools.display([0, 1, 255], NfcByteFormat.binary),
        '00000000 00000001 11111111',
      );
      for (final invalid in ['101', '00000002', '0b00000001']) {
        expect(
          () => NfcDataTools.parse(invalid, NfcByteFormat.binary),
          throwsFormatException,
        );
      }
    },
  );
}

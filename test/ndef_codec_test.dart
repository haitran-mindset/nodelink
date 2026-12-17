import 'dart:convert';
import 'dart:typed_data';

import 'package:nodelink/core/services/nfc/nfc.dart';
import 'package:flutter_test/flutter_test.dart';

NdefRecord record(
  String type,
  List<int> payload, {
  TypeNameFormat tnf = TypeNameFormat.wellKnown,
}) => NdefRecord(
  typeNameFormat: tnf,
  type: Uint8List.fromList(ascii.encode(type)),
  identifier: Uint8List.fromList([7]),
  payload: Uint8List.fromList(payload),
);

void main() {
  test('Text, URI and textual MIME records decode independently', () {
    expect(
      NdefCodec.inspect(
        record('T', [2, 101, 110, ...utf8.encode('Hello\nworld')]),
      ).text,
      'Hello\nworld',
    );
    expect(
      NdefCodec.inspect(record('U', [4, ...utf8.encode('example.com')])).text,
      'https://example.com',
    );
    expect(
      NdefCodec.inspect(
        record(
          'text/plain',
          utf8.encode('Other project'),
          tnf: TypeNameFormat.media,
        ),
      ).text,
      'Other project',
    );
    // Core decodes the representation; it does not validate business JSON.
    expect(
      NdefCodec.inspect(
        record(
          'application/json',
          utf8.encode('{invalid'),
          tnf: TypeNameFormat.media,
        ),
      ).text,
      '{invalid',
    );
  });

  test('Binary records retain TNF, type, identifier and original bytes', () {
    final original = record('application/octet-stream', [
      0,
      255,
      128,
    ], tnf: TypeNameFormat.media);
    final result = NdefCodec.inspect(original);
    original.payload[0] = 42;
    original.identifier[0] = 8;
    original.type[0] = 0;
    expect(result.typeNameFormat, TypeNameFormat.media);
    expect(ascii.decode(result.type), 'application/octet-stream');
    expect(result.identifier, [7]);
    expect(result.payload, [0, 255, 128]);
    expect(result.text, isNull);
    expect(result.decodingStatus, NfcRecordDecodingStatus.unsupported);
    expect(() => result.payload[0] = 1, throwsUnsupportedError);
  });

  test(
    'Malformed supported records preserve bytes with a decoding outcome',
    () {
      for (final raw in [
        record('T', [63]),
        record('T', [0, 255]),
        record('U', [255]),
      ]) {
        final result = NdefCodec.inspect(raw);
        expect(result.decodingStatus, NfcRecordDecodingStatus.malformed);
        expect(result.payload, raw.payload);
        expect(result.decodingIssue, isNotEmpty);
      }
    },
  );

  test('UTF-16 Text supports both BOMs and defaults to big-endian', () {
    for (final bytes in [
      [0xfe, 0xff, 0x00, 0x41, 0xd8, 0x3d, 0xde, 0x00],
      [0xff, 0xfe, 0x41, 0x00, 0x3d, 0xd8, 0x00, 0xde],
      [0x00, 0x41, 0xd8, 0x3d, 0xde, 0x00],
    ]) {
      final result = NdefCodec.inspect(record('T', [0x82, 101, 110, ...bytes]));
      expect(result.decodingStatus, NfcRecordDecodingStatus.decoded);
      expect(result.text, 'A😀');
    }
  });

  test('Invalid UTF-16 Text retains its bytes', () {
    for (final bytes in [
      [0x00],
      [0xd8, 0x00],
      [0xdc, 0x00],
      [0xd8, 0x00, 0x00, 0x41],
    ]) {
      final payload = [0x82, 101, 110, ...bytes];
      final result = NdefCodec.inspect(record('T', payload));
      expect(result.decodingStatus, NfcRecordDecodingStatus.malformed);
      expect(result.payload, payload);
    }
  });

  test('Preview limit never discards oversized raw records', () {
    final result = NdefCodec.inspect(record('T', List.filled(4097, 0)));
    expect(result.payload.length, 4097);
    expect(result.decodingStatus, NfcRecordDecodingStatus.skipped);
  });

  test('Session preserves record order and immutable collection', () {
    final records = [
      NdefCodec.inspect(record('T', [0, 65])),
      NdefCodec.inspect(record('binary', [255], tnf: TypeNameFormat.external)),
      NdefCodec.inspect(record('T', [63])),
      NdefCodec.inspect(record('T', [0, 66])),
    ];
    final result = NfcSessionResult(
      tag: const NfcTagInfo(
        type: 'NDEF',
        technologies: ['Ndef'],
        ndefAvailable: true,
      ),
      records: records,
    );
    records.clear();
    expect(result.records.map((r) => r.text), ['A', null, null, 'B']);
    expect(() => result.records.clear(), throwsUnsupportedError);
  });
}

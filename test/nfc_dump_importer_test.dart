import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:nodelink/core/services/nfc/nfc.dart';

NfcSessionResult sampleDump() => NfcSessionResult(
  tag: const NfcTagInfo(
    type: 'MIFARE Classic 1K',
    technologies: ['MifareClassic', 'NfcA'],
    ndefAvailable: true,
    sectorCount: 16,
    blockCount: 64,
    memoryBytes: 1024,
    uid: '01:02:03:04',
  ),
  memory: NfcMemoryDump(
    totalSectors: 16,
    sectors: [
      NfcMemorySector(
        index: 0,
        status: NfcSectorStatus.partial,
        blocks: [
          NfcMemoryBlock(0, List.filled(16, 0)),
          const NfcMemoryBlock.unread(1, readFailed: true),
        ],
      ),
    ],
  ),
  records: [
    NdefCodec.inspect(
      NdefRecord(
        typeNameFormat: TypeNameFormat.wellKnown,
        type: Uint8List.fromList([84]),
        identifier: Uint8List(0),
        payload: Uint8List.fromList([2, 101, 110, 72, 105]),
      ),
    ),
  ],
);
Map<String, dynamic> fixtureJson() =>
    jsonDecode(NfcDataTools.dumpJson(sampleDump())) as Map<String, dynamic>;
String mct(int count) => [
  for (var sector = 0; sector < count; sector++)
    '+Sector: $sector\n${List.filled(sector < 32 ? 4 : 16, '00000000000000000000000000000000').join('\n')}',
].join('\n');

void main() {
  test('JSON round-trip preserves records, zero data and unread failures', () {
    final scan = NfcDumpImporter.parse(NfcDataTools.dumpJson(sampleDump()));
    expect(scan.tag.uid, '01:02:03:04');
    expect(scan.records.single.text, 'Hi');
    expect(scan.memory!.sectors.single.blocks.last.readFailed, isTrue);
    expect(NfcReadCoverage.inspect(scan).blocksRead, 1);
    expect(scan.memory!.sectors.single.blocks.first.bytes, List.filled(16, 0));
  });
  test('decoded preview is rebuilt rather than trusted from JSON', () {
    final json = fixtureJson();
    json['records'][0]['text'] = 'forged preview';
    expect(NfcDumpImporter.parse(jsonEncode(json)).records.single.text, 'Hi');
  });
  for (final count in [20, 64, 128, 256]) {
    test('imports $count complete raw Classic HEX blocks', () {
      final scan = NfcDumpImporter.parse(
        List.filled(count, '00' * 16).join('\n'),
      );
      expect(NfcReadCoverage.inspect(scan).blocksRead, count);
      expect(scan.tag.uid, isNull);
      expect(scan.tag.classicMemoryAvailable, isNull);
    });
  }
  test('MCT unknown bytes remain unread, even for partially masked blocks', () {
    final text = mct(16)
        .replaceFirst('0' * 32, '0000000000000000----------------');
    final scan = NfcDumpImporter.parse(text);
    expect(NfcReadCoverage.inspect(scan).blocksRead, 63);
    expect(scan.memory!.sectors.first.blocks.first.isRead, isFalse);
  });
  test('MCT 4K upper sectors preserve sixteen block layout', () {
    final scan = NfcDumpImporter.parse(mct(40));
    expect(scan.memory!.sectors[32].blocks.first.index, 128);
    expect(scan.memory!.sectors.last.blocks.last.index, 255);
  });
  for (final text in [
    '',
    '00' * 15,
    '00' * 16,
    'GG' * 1024,
    '+Sector: 0\n${'00' * 16}',
    'x' * (NfcDumpImporter.maxFileBytes + 1),
  ]) {
    test(
      'rejects empty, truncated, invalid or oversized dump (${text.length})',
      () {
        expect(() => NfcDumpImporter.parse(text), throwsFormatException);
      },
    );
  }
  test('rejects JSON version and write acknowledgement', () {
    final json = fixtureJson()..['version'] = 2;
    expect(
      () => NfcDumpImporter.parse(jsonEncode(json)),
      throwsFormatException,
    );
    json['version'] = 1;
    json['written'] = true;
    expect(
      () => NfcDumpImporter.parse(jsonEncode(json)),
      throwsFormatException,
    );
  });
  test('rejects duplicate sector and block addresses', () {
    final json = fixtureJson();
    json['memory']['sectors'].add(json['memory']['sectors'][0]);
    expect(
      () => NfcDumpImporter.parse(jsonEncode(json)),
      throwsFormatException,
    );
    final blockJson = fixtureJson();
    blockJson['memory']['sectors'][0]['blocks'][1]['index'] = 0;
    expect(
      () => NfcDumpImporter.parse(jsonEncode(blockJson)),
      throwsFormatException,
    );
  });
  test('rejects inconsistent geometry and wrong-sector block', () {
    final json = fixtureJson();
    json['tag']['memoryBytes'] = 4096;
    expect(
      () => NfcDumpImporter.parse(jsonEncode(json)),
      throwsFormatException,
    );
    final wrong = fixtureJson();
    wrong['memory']['sectors'][0]['blocks'][0]['index'] = 4;
    expect(
      () => NfcDumpImporter.parse(jsonEncode(wrong)),
      throwsFormatException,
    );
  });
  test('rejects fake complete status, malformed bytes and unread data', () {
    for (final change in ['status', 'bytes', 'unread']) {
      final json = fixtureJson();
      if (change == 'status') json['memory']['sectors'][0]['status'] = 'read';
      if (change == 'bytes') {
        json['memory']['sectors'][0]['blocks'][0]['hex'] = '00';
      }
      if (change == 'unread') {
        json['memory']['sectors'][0]['blocks'][1]['hex'] = '00' * 16;
      }
      expect(
        () => NfcDumpImporter.parse(jsonEncode(json)),
        throwsFormatException,
      );
    }
  });
  test('metadata-only snapshots are accepted without inventing memory', () {
    final scan = NfcSessionResult(
      tag: const NfcTagInfo(
        type: 'Unknown',
        technologies: [],
        ndefAvailable: false,
      ),
    );
    final restored = NfcDumpImporter.parse(NfcDataTools.dumpJson(scan));
    expect(restored.memory, isNull);
    expect(NfcReadCoverage.inspect(restored).totalBlocks, isNull);
  });
}

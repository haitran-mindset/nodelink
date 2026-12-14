import 'package:flutter_test/flutter_test.dart';
import 'package:nodelink/core/services/nfc/nfc.dart';

NfcSessionResult scan({
  int sectors = 16,
  List<NfcMemorySector> memory = const [],
  String uid = '01:02:03:04',
  bool written = false,
}) => NfcSessionResult(
  tag: NfcTagInfo(
    type: 'MIFARE Classic',
    technologies: const ['MifareClassic'],
    ndefAvailable: false,
    uid: uid,
    sectorCount: sectors,
    protocols: const ['ISO 14443-A'],
    atqa: '00:04',
    sak: '08',
    classicMemoryAvailable: true,
  ),
  memory: NfcMemoryDump(sectors: memory, totalSectors: sectors),
  written: written,
);
NfcMemorySector sector(int index, List<NfcMemoryBlock> blocks) =>
    NfcMemorySector(
      index: index,
      status: NfcSectorStatus.partial,
      blocks: blocks,
    );
NfcMemoryBlock block(int index, [int value = 0]) =>
    NfcMemoryBlock(index, List.filled(16, value));

void main() {
  test('full match requires equal metadata and complete valid memory', () {
    final complete = [
      for (var i = 0; i < 16; i++)
        sector(i, [for (var j = 0; j < 4; j++) block(i * 4 + j)]),
    ];
    final source = scan(memory: complete);
    expect(
      NfcTagComparison.compare(source, scan(memory: complete)).overallMatch,
      NfcMatch.same,
    );
    expect(
      NfcTagComparison.compare(
        source,
        scan(memory: complete.take(15).toList()),
      ).overallMatch,
      NfcMatch.unknown,
    );
    expect(
      NfcTagComparison.compare(
        source,
        scan(memory: complete, uid: 'AA:02:03:04'),
      ).overallMatch,
      NfcMatch.different,
    );
    final changed = [...complete];
    changed[0] = sector(0, [block(0), block(1, 1), block(2), block(3)]);
    expect(
      NfcTagComparison.compare(source, scan(memory: changed)).overallMatch,
      NfcMatch.different,
    );
  });
  test('missing data is unknown, never equal to zero', () {
    final comparison = NfcTagComparison.compare(
      scan(
        memory: [
          sector(0, [block(0)]),
        ],
      ),
      scan(),
    );
    expect(comparison.structure, NfcMatch.same);
    expect(comparison.blocks.first.match, NfcMatch.unknown);
    expect(comparison.bytesCompared, 0);
    expect(comparison.sourceCoverage.blocksRead, 1);
    expect(comparison.targetCoverage.blocksRead, 0);
  });
  test('compares actual bytes and highlights changed offsets', () {
    final comparison = NfcTagComparison.compare(
      scan(
        memory: [
          sector(0, [block(1)]),
        ],
      ),
      scan(
        memory: [
          sector(0, [block(1, 1)]),
        ],
      ),
    );
    expect(comparison.bytesCompared, 16);
    expect(comparison.bytesDifferent, 16);
    expect(comparison.blocks[1].differingOffsets.length, 16);
  });
  test('trailer key slots excluded even when returned values differ', () {
    final bytes = List.filled(16, 255)..setRange(6, 10, [0, 0, 0, 0]);
    final comparison = NfcTagComparison.compare(
      scan(
        memory: [
          sector(0, [block(3)]),
        ],
      ),
      scan(
        memory: [
          sector(0, [NfcMemoryBlock(3, bytes)]),
        ],
      ),
    );
    expect(comparison.bytesCompared, 4);
    expect(comparison.bytesDifferent, 0);
    expect(comparison.blocks[3].comparedOffsets, {6, 7, 8, 9});
  });
  test('4K upper sectors use sixteen blocks and correct trailer', () {
    final value = scan(
      sectors: 40,
      memory: [
        sector(32, [block(128), block(143)]),
        sector(39, [block(255)]),
      ],
    );
    final comparison = NfcTagComparison.compare(value, value);
    expect(comparison.blocks[128].sector, 32);
    expect(comparison.blocks[143].role, MifareBlockRole.sectorTrailer);
    expect(comparison.blocks[255].sector, 39);
    expect(comparison.bytesCompared, 24);
  });
  test('different geometry does not compare raw memory', () {
    final comparison = NfcTagComparison.compare(scan(), scan(sectors: 40));
    expect(comparison.structure, NfcMatch.different);
    expect(comparison.blocks, isEmpty);
  });
  test('different families do not imply compatible layout', () {
    final target = NfcSessionResult(
      tag: const NfcTagInfo(
        type: 'NTAG216',
        technologies: ['MifareUltralight'],
        ndefAvailable: true,
      ),
    );
    expect(
      NfcTagComparison.compare(scan(), target).structure,
      NfcMatch.different,
    );
  });
  test('unknown metadata does not match unknown metadata', () {
    final unknown = NfcSessionResult(
      tag: const NfcTagInfo(type: '', technologies: [], ndefAvailable: false),
    );
    final comparison = NfcTagComparison.compare(unknown, unknown);
    expect(comparison.structure, NfcMatch.unknown);
    expect(comparison.properties.first.match, NfcMatch.unknown);
    expect(
      comparison.properties.firstWhere((p) => p.label == 'UID').match,
      NfcMatch.unknown,
    );
  });
  test('UID normalization preserves length differences', () {
    final comparison = NfcTagComparison.compare(
      scan(),
      scan(uid: '01020304050607'),
    );
    expect(
      comparison.properties
          .firstWhere((p) => p.label == 'UID length (bytes)')
          .match,
      NfcMatch.different,
    );
    expect(
      NfcTagComparison.compare(scan(), scan(uid: '01020304')).sameReportedUid,
      isTrue,
    );
  });
  test('malformed, duplicate and wrong-sector blocks excluded', () {
    final coverage = NfcReadCoverage.inspect(
      scan(
        memory: [
          sector(0, [
            block(0),
            block(0),
            block(4),
            NfcMemoryBlock(1, [0]),
          ]),
        ],
      ),
    );
    expect(coverage.hasInvalidData, isTrue);
    expect(coverage.blocks, isEmpty);
    final duplicate = NfcReadCoverage.inspect(
      scan(
        memory: [
          sector(0, [block(0)]),
          sector(0, [block(1)]),
        ],
      ),
    );
    expect(duplicate.blocks, isEmpty);
    expect(duplicate.hasInvalidData, isTrue);
  });
  test('write acknowledgement is never read coverage', () {
    expect(
      NfcReadCoverage.inspect(
        scan(
          written: true,
          memory: [
            sector(0, [block(0)]),
          ],
        ),
      ).blocksRead,
      0,
    );
  });
}

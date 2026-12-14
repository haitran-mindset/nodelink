import 'package:flutter/foundation.dart';

import 'mifare_classic_layout.dart';
import 'nfc_models.dart';

enum NfcMatch { same, different, unknown }

enum NfcTagFamily { classic, type2, isoDep, vicinity, felica, unknown }

NfcTagFamily nfcTagFamily(NfcTagInfo tag) {
  final tech = tag.technologies.map((value) => value.toLowerCase()).toSet();
  final type = tag.type.toLowerCase();
  if (tech.contains('mifareclassic') || type.contains('mifare classic')) {
    return NfcTagFamily.classic;
  }
  if (tech.contains('mifareultralight') ||
      type.startsWith('ntag') ||
      type.contains('ultralight')) {
    return NfcTagFamily.type2;
  }
  if (tech.contains('isodep')) return NfcTagFamily.isoDep;
  if (tech.contains('nfcv') || type.contains('15693')) {
    return NfcTagFamily.vicinity;
  }
  if (tech.contains('nfcf') || type.contains('felica')) {
    return NfcTagFamily.felica;
  }
  return NfcTagFamily.unknown;
}

String nfcFamilyLabel(NfcTagFamily family) => switch (family) {
  NfcTagFamily.classic => 'MIFARE Classic',
  NfcTagFamily.type2 => 'Type 2 / Ultralight family',
  NfcTagFamily.isoDep => 'ISO-DEP',
  NfcTagFamily.vicinity => 'ISO 15693',
  NfcTagFamily.felica => 'FeliCa',
  NfcTagFamily.unknown => 'Not established',
};

String? _hex(String? input) {
  final value = input?.replaceAll(RegExp(r'[:\s]'), '').toUpperCase();
  return value != null &&
          value.isNotEmpty &&
          value.length.isEven &&
          RegExp(r'^[0-9A-F]+$').hasMatch(value)
      ? value
      : null;
}

class NfcReadCoverage {
  NfcReadCoverage._(
    this.layout,
    Map<int, NfcMemoryBlock> blocks,
    this.hasInvalidData,
  ) : blocks = Map.unmodifiable(blocks);

  factory NfcReadCoverage.inspect(NfcSessionResult scan) {
    MifareClassicLayout? layout;
    var invalid = false;
    if (nfcTagFamily(scan.tag) == NfcTagFamily.classic) {
      final sectors = scan.tag.sectorCount ?? scan.memory?.totalSectors;
      if (sectors != null) {
        try {
          layout = MifareClassicLayout(
            sectors,
            blockCount: scan.tag.blockCount,
          );
          if (scan.memory != null && scan.memory!.totalSectors != sectors ||
              scan.tag.memoryBytes != null &&
                  scan.tag.memoryBytes != layout.memoryBytes) {
            layout = null;
            invalid = true;
          }
        } on FormatException {
          invalid = true;
        }
      }
    }
    final blocks = <int, NfcMemoryBlock>{};
    if (layout == null || scan.written) {
      return NfcReadCoverage._(layout, blocks, invalid);
    }
    final seen = <int>{};
    final duplicateSectors = <int>{};
    final sectorIds = <int>{};
    for (final sector in scan.memory?.sectors ?? <NfcMemorySector>[]) {
      if (!sectorIds.add(sector.index)) duplicateSectors.add(sector.index);
    }
    for (final sector in scan.memory?.sectors ?? <NfcMemorySector>[]) {
      if (sector.index < 0 ||
          sector.index >= layout.sectorCount ||
          duplicateSectors.contains(sector.index)) {
        invalid = true;
        continue;
      }
      for (final block in sector.blocks) {
        if (block.index < 0 ||
            block.index >= layout.blockCount ||
            layout.sectorOfBlock(block.index) != sector.index) {
          invalid = true;
          continue;
        }
        if (!seen.add(block.index)) {
          blocks.remove(block.index);
          invalid = true;
          continue;
        }
        if (!block.isRead) continue;
        if (sector.status == NfcSectorStatus.authenticationFailed ||
            block.bytes.length != 16 ||
            block.bytes.any((value) => value < 0 || value > 255)) {
          invalid = true;
          continue;
        }
        blocks[block.index] = block;
      }
    }
    return NfcReadCoverage._(layout, blocks, invalid);
  }

  final MifareClassicLayout? layout;
  final Map<int, NfcMemoryBlock> blocks;
  final bool hasInvalidData;
  int? get totalBlocks => layout?.blockCount;
  int get blocksRead => blocks.length;
  bool get allBlocksReturned =>
      totalBlocks != null && blocksRead == totalBlocks;
  String get label => totalBlocks == null
      ? 'Raw memory layout not established'
      : '$blocksRead / $totalBlocks blocks returned';
}

class NfcPropertyComparison {
  const NfcPropertyComparison(this.label, this.source, this.target, this.match);
  final String label;
  final String? source;
  final String? target;
  final NfcMatch match;
}

class NfcBlockComparison {
  NfcBlockComparison({
    required this.index,
    required this.sector,
    required this.role,
    this.source,
    this.target,
  }) {
    final both = source != null && target != null;
    comparedOffsets = Set.unmodifiable({
      for (var i = 0; i < 16; i++)
        if (both && (role != MifareBlockRole.sectorTrailer || i >= 6 && i < 10))
          i,
    });
    differingOffsets = Set.unmodifiable(
      comparedOffsets.where((i) => source!.bytes[i] != target!.bytes[i]),
    );
  }
  final int index;
  final int sector;
  final MifareBlockRole role;
  final NfcMemoryBlock? source;
  final NfcMemoryBlock? target;
  late final Set<int> comparedOffsets;
  late final Set<int> differingOffsets;
  NfcMatch get match => comparedOffsets.isEmpty
      ? NfcMatch.unknown
      : differingOffsets.isEmpty
      ? NfcMatch.same
      : NfcMatch.different;
}

NfcMatch _compareNdef(NfcSessionResult source, NfcSessionResult target) {
  final a = source.records;
  final b = target.records;
  if ((source.tag.ndefAvailable && a.isEmpty) ||
      (target.tag.ndefAvailable && b.isEmpty)) {
    return NfcMatch.unknown;
  }
  if (a.length != b.length) return NfcMatch.different;
  for (var i = 0; i < a.length; i++) {
    if (a[i].typeNameFormat != b[i].typeNameFormat ||
        !listEquals(a[i].type, b[i].type) ||
        !listEquals(a[i].identifier, b[i].identifier) ||
        !listEquals(a[i].payload, b[i].payload)) {
      return NfcMatch.different;
    }
  }
  return NfcMatch.same;
}

/// Read-only structural and returned-byte comparison, never credential validation.
class NfcTagComparison {
  NfcTagComparison._({
    required this.source,
    required this.target,
    required this.sourceCoverage,
    required this.targetCoverage,
    required this.structure,
    required this.overallMatch,
    required List<NfcPropertyComparison> properties,
    required List<NfcBlockComparison> blocks,
  }) : properties = List.unmodifiable(properties),
       blocks = List.unmodifiable(blocks);

  factory NfcTagComparison.compare(
    NfcSessionResult source,
    NfcSessionResult target,
  ) {
    final a = NfcReadCoverage.inspect(source);
    final b = NfcReadCoverage.inspect(target);
    final fa = nfcTagFamily(source.tag), fb = nfcTagFamily(target.tag);
    final knownFamilies =
        fa != NfcTagFamily.unknown && fb != NfcTagFamily.unknown;
    final sameLayout =
        a.layout != null &&
        b.layout != null &&
        a.layout!.sectorCount == b.layout!.sectorCount &&
        a.layout!.blockCount == b.layout!.blockCount;
    final structure = knownFamilies && fa != fb
        ? NfcMatch.different
        : fa == NfcTagFamily.classic &&
              fb == fa &&
              a.layout != null &&
              b.layout != null
        ? (sameLayout ? NfcMatch.same : NfcMatch.different)
        : NfcMatch.unknown;
    NfcPropertyComparison field(
      String label,
      Object? x,
      Object? y, {
      bool unknown = false,
    }) => NfcPropertyComparison(
      label,
      x?.toString(),
      y?.toString(),
      unknown || x == null || y == null
          ? NfcMatch.unknown
          : x == y
          ? NfcMatch.same
          : NfcMatch.different,
    );
    String? protocols(NfcTagInfo tag) {
      final entries =
          tag.protocols
              .map((e) => e.trim().toUpperCase())
              .where((e) => e.isNotEmpty)
              .toSet()
              .toList()
            ..sort();
      return entries.isEmpty ? null : entries.join(', ');
    }

    int? uidLength(NfcTagInfo tag) =>
        _hex(tag.uid) == null ? null : _hex(tag.uid)!.length ~/ 2;
    String? yesNo(bool? value) => value == null
        ? null
        : value
        ? 'Yes'
        : 'No';
    final properties = [
      field(
        'Tag family',
        nfcFamilyLabel(fa),
        nfcFamilyLabel(fb),
        unknown: !knownFamilies,
      ),
      field(
        'Reported type',
        source.tag.type.trim().isEmpty ? null : source.tag.type,
        target.tag.type.trim().isEmpty ? null : target.tag.type,
      ),
      field('UID', _hex(source.tag.uid), _hex(target.tag.uid)),
      field('UID length (bytes)', uidLength(source.tag), uidLength(target.tag)),
      field('Protocols', protocols(source.tag), protocols(target.tag)),
      field(
        'Memory (bytes)',
        source.tag.memoryBytes ?? a.layout?.memoryBytes,
        target.tag.memoryBytes ?? b.layout?.memoryBytes,
      ),
      field('Sectors', a.layout?.sectorCount, b.layout?.sectorCount),
      field('Blocks', a.totalBlocks, b.totalBlocks),
      field('ATQA', _hex(source.tag.atqa), _hex(target.tag.atqa)),
      field('SAK', _hex(source.tag.sak), _hex(target.tag.sak)),
      field(
        'NDEF on this phone',
        yesNo(source.tag.ndefAvailable),
        yesNo(target.tag.ndefAvailable),
      ),
      field(
        'NDEF writable',
        source.tag.ndefAvailable
            ? yesNo(source.tag.ndefWritable)
            : 'Not applicable',
        target.tag.ndefAvailable
            ? yesNo(target.tag.ndefWritable)
            : 'Not applicable',
      ),
      field(
        'Classic access on this phone',
        yesNo(source.tag.classicMemoryAvailable),
        yesNo(target.tag.classicMemoryAvailable),
      ),
      NfcPropertyComparison(
        'NDEF records',
        source.records.length.toString(),
        target.records.length.toString(),
        _compareNdef(source, target),
      ),
    ];
    final blocks = <NfcBlockComparison>[
      if (sameLayout)
        for (var index = 0; index < a.layout!.blockCount; index++)
          NfcBlockComparison(
            index: index,
            sector: a.layout!.sectorOfBlock(index),
            role: a.layout!.roleOfBlock(index),
            source: a.blocks[index],
            target: b.blocks[index],
          ),
    ];
    return NfcTagComparison._(
      source: source,
      target: target,
      sourceCoverage: a,
      targetCoverage: b,
      structure: structure,
      properties: [
        ...properties,
        field('UID write capability', null, null),
        field('CUID / Gen2 verification', null, null),
      ],
      overallMatch: switch ((
        structure == NfcMatch.different ||
            properties.any(
              (property) => property.match == NfcMatch.different,
            ) ||
            blocks.any((block) => block.match == NfcMatch.different),
        structure == NfcMatch.same &&
            a.allBlocksReturned &&
            b.allBlocksReturned &&
            !a.hasInvalidData &&
            !b.hasInvalidData &&
            properties.every((property) => property.match == NfcMatch.same),
      )) {
        (true, _) => NfcMatch.different,
        (_, true) => NfcMatch.same,
        _ => NfcMatch.unknown,
      },
      blocks: blocks,
    );
  }

  final NfcSessionResult source;
  final NfcSessionResult target;
  final NfcReadCoverage sourceCoverage;
  final NfcReadCoverage targetCoverage;
  final NfcMatch structure;
  final NfcMatch overallMatch;
  final List<NfcPropertyComparison> properties;
  final List<NfcBlockComparison> blocks;
  int get bytesCompared =>
      blocks.fold(0, (total, block) => total + block.comparedOffsets.length);
  int get bytesDifferent =>
      blocks.fold(0, (total, block) => total + block.differingOffsets.length);
  int get blocksDifferent =>
      blocks.where((block) => block.match == NfcMatch.different).length;
  bool get sameReportedUid =>
      _hex(source.tag.uid) != null &&
      _hex(source.tag.uid) == _hex(target.tag.uid);
  String get summary => switch (structure) {
    NfcMatch.same => 'Matching Classic memory layout',
    NfcMatch.different => 'Different tag families or memory layouts',
    NfcMatch.unknown => 'Structural match not established',
  };
}

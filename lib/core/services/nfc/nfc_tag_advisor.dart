import 'package:ndef_record/ndef_record.dart';

import 'mifare_memory.dart';
import 'nfc_models.dart';

enum NfcCardDataState { blank, hasData, protectedOrPartial, unknown }

class NfcTagContentSummary {
  const NfcTagContentSummary({
    required this.state,
    required this.label,
    required this.detail,
    this.nonEmptyDataBlocks = 0,
    this.totalReadDataBlocks = 0,
    this.protectedSectors = 0,
  });

  final NfcCardDataState state;
  final String label;
  final String detail;
  final int nonEmptyDataBlocks;
  final int totalReadDataBlocks;
  final int protectedSectors;
}

enum NfcCloneSupport {
  directPhoneNdef,
  androidClassicWithKeys,
  ultralightPages,
  externalReaderOrRestricted,
}

class NfcTagCompatibilityAdvice {
  const NfcTagCompatibilityAdvice({
    required this.chipFamily,
    required this.support,
    required this.recommendedBlank,
    required this.summary,
    this.isBlankReady = false,
  });

  final String chipFamily;
  final NfcCloneSupport support;
  final String recommendedBlank;
  final String summary;
  final bool isBlankReady;

  String get supportLabel => switch (support) {
    NfcCloneSupport.directPhoneNdef => 'Direct phone NDEF clone',
    NfcCloneSupport.androidClassicWithKeys =>
      'Android MIFARE Classic (authorized keys)',
    NfcCloneSupport.ultralightPages => 'NTAG / Ultralight page clone',
    NfcCloneSupport.externalReaderOrRestricted =>
      'Restricted / external reader needed',
  };
}

/// Identifies common 13.56 MHz tag families and advises on compatible blank cards.
class NfcTagAdvisor {
  const NfcTagAdvisor._();

  static NfcTagCompatibilityAdvice inspect(NfcTagInfo tag) {
    final typeLower = tag.type.toLowerCase();
    final techs = tag.technologies.map((t) => t.toLowerCase()).toSet();
    final capacity = tag.ndefCapacity ?? 0;

    if (typeLower.contains('classic') || techs.contains('mifareclassic')) {
      final is4k = tag.memoryBytes == 4096 || tag.sectorCount == 40;
      final family = is4k ? 'MIFARE Classic 4K' : 'MIFARE Classic 1K';
      return NfcTagCompatibilityAdvice(
        chipFamily: family,
        support: NfcCloneSupport.androidClassicWithKeys,
        recommendedBlank: is4k
            ? 'MIFARE Classic 4K blank card'
            : 'MIFARE Classic 1K blank card (or NDEF-formatted 1K)',
        summary: tag.ndefAvailable && tag.ndefWritable == true
            ? 'Writable NDEF and Classic memory detected. Use authorized sector keys for non-default sectors.'
            : 'Requires Android NFC with MIFARE Classic support and valid sector keys supplied by the card owner.',
        isBlankReady: tag.ndefWritable == true || tag.ndefFormatable == true,
      );
    }

    if (typeLower.contains('desfire') ||
        techs.contains('isodep') ||
        typeLower.contains('iso 7816') ||
        typeLower.contains('felica')) {
      final family = typeLower.contains('desfire')
          ? 'MIFARE DESFire'
          : typeLower.contains('felica')
          ? 'FeliCa'
          : 'ISO 14443-4 / Smart Card';
      return NfcTagCompatibilityAdvice(
        chipFamily: family,
        support: tag.ndefAvailable && tag.ndefWritable == true
            ? NfcCloneSupport.directPhoneNdef
            : NfcCloneSupport.externalReaderOrRestricted,
        recommendedBlank: tag.ndefAvailable && tag.ndefWritable == true
            ? 'NTAG215 / NTAG216 (for NDEF payload only)'
            : 'Proprietary / hardware-secured card (not directly cloneable)',
        summary: tag.ndefAvailable && tag.ndefWritable == true
            ? 'Public NDEF payload can be copied, but secure smart-card applets cannot be cloned.'
            : 'Hardware-protected smart card. Only public metadata can be inspected.',
        isBlankReady: tag.ndefWritable == true,
      );
    }

    if (typeLower.contains('ultralight') ||
        techs.contains('mifareultralight') ||
        (techs.contains('nfca') && tag.ndefAvailable)) {
      final family = switch (capacity) {
        >= 800 => 'NTAG216 (888B)',
        >= 450 => 'NTAG215 (504B)',
        >= 130 => 'NTAG213 (144B)',
        _ => 'MIFARE Ultralight / NTAG',
      };
      final blankReady = tag.ndefWritable == true || tag.ndefFormatable == true;
      return NfcTagCompatibilityAdvice(
        chipFamily: family,
        support: tag.ndefAvailable
            ? NfcCloneSupport.directPhoneNdef
            : NfcCloneSupport.ultralightPages,
        recommendedBlank: '$family blank tag/sticker',
        summary: tag.ndefWritable == false
            ? 'Tag is locked read-only. You can copy its NDEF content onto a fresh writable $family blank.'
            : 'Ideal for 1-tap NDEF cloning and batch provisioning on both Android and iOS.',
        isBlankReady: blankReady,
      );
    }

    if (typeLower.contains('15693') || techs.contains('nfcv')) {
      return NfcTagCompatibilityAdvice(
        chipFamily: 'ISO 15693 (ICODE)',
        support: tag.ndefAvailable
            ? NfcCloneSupport.directPhoneNdef
            : NfcCloneSupport.externalReaderOrRestricted,
        recommendedBlank: 'ISO 15693 (ICODE SLIX) blank tag',
        summary: tag.ndefAvailable
            ? 'Supports NDEF read/write on compatible phones.'
            : 'Vicinity tag without NDEF; requires dedicated ISO 15693 reader commands.',
        isBlankReady: tag.ndefWritable == true || tag.ndefFormatable == true,
      );
    }

    return NfcTagCompatibilityAdvice(
      chipFamily: tag.type,
      support: tag.ndefAvailable || tag.ndefFormatable == true
          ? NfcCloneSupport.directPhoneNdef
          : NfcCloneSupport.externalReaderOrRestricted,
      recommendedBlank: 'NTAG215 blank tag (general NDEF)',
      summary: tag.ndefFormatable == true
          ? 'Unformatted blank tag. Enable auto-format to initialize NDEF during copy.'
          : 'Check tag capabilities or use an external dual-frequency reader for 125 kHz cards.',
      isBlankReady: tag.ndefWritable == true || tag.ndefFormatable == true,
    );
  }

  /// Determines whether a scanned tag is blank, contains data, or has
  /// protected/unread sectors that prevent confirming it is blank.
  static NfcTagContentSummary analyzeContent(NfcSessionResult scan) {
    final meaningfulRecords = scan.records
        .where(
          (r) =>
              !(r.typeNameFormat == TypeNameFormat.empty &&
                  r.type.isEmpty &&
                  r.payload.isEmpty),
        )
        .toList(growable: false);
    final memory = scan.memory;
    if (memory != null) {
      var readDataBlocks = 0;
      var nonEmptyDataBlocks = 0;
      var protectedSectors = 0;
      var interruptedSectors = 0;

      for (final sector in memory.sectors) {
        if (sector.status == NfcSectorStatus.authenticationFailed) {
          protectedSectors++;
        } else if (sector.status == NfcSectorStatus.interrupted) {
          interruptedSectors++;
        }
        for (final block in sector.blocks) {
          if (!block.isRead || isProtectedMifareBlock(block.index)) continue;
          readDataBlocks++;
          if (block.bytes.any((b) => b != 0)) {
            nonEmptyDataBlocks++;
          }
        }
      }

      if (meaningfulRecords.isNotEmpty || nonEmptyDataBlocks > 0) {
        final parts = <String>[
          if (meaningfulRecords.isNotEmpty)
            '${meaningfulRecords.length} NDEF records',
          if (nonEmptyDataBlocks > 0)
            '$nonEmptyDataBlocks/$readDataBlocks non-empty data blocks',
          if (protectedSectors > 0) '$protectedSectors protected sectors',
        ];
        return NfcTagContentSummary(
          state: NfcCardDataState.hasData,
          label: 'Contains data (${parts.join(' • ')})',
          detail: 'User data was found on this card. Inspect NDEF content or Memory map before overwriting.',
          nonEmptyDataBlocks: nonEmptyDataBlocks,
          totalReadDataBlocks: readDataBlocks,
          protectedSectors: protectedSectors,
        );
      }

      if (protectedSectors > 0) {
        return NfcTagContentSummary(
          state: NfcCardDataState.protectedOrPartial,
          label: 'Protected ($protectedSectors sectors locked with custom key)',
          detail: 'Locked sectors may contain building/parking data. Use a custom key or Key Profile to inspect them.',
          totalReadDataBlocks: readDataBlocks,
          protectedSectors: protectedSectors,
        );
      }

      if (interruptedSectors > 0 ||
          memory.sectors.length < memory.totalSectors) {
        return NfcTagContentSummary(
          state: NfcCardDataState.protectedOrPartial,
          label:
              'Incomplete scan (${memory.sectors.length}/${memory.totalSectors} sectors checked)',
          detail: 'Keep the card steady against the phone for 2–3 seconds and scan again to confirm if it is blank.',
          totalReadDataBlocks: readDataBlocks,
        );
      }

      if (readDataBlocks > 0) {
        return NfcTagContentSummary(
          state: NfcCardDataState.blank,
          label: 'Blank card (all $readDataBlocks data blocks empty)',
          detail: 'All user data blocks are zeroed with factory default keys. Ready to use as a blank card.',
          totalReadDataBlocks: readDataBlocks,
        );
      }
    }

    if (meaningfulRecords.isNotEmpty) {
      return NfcTagContentSummary(
        state: NfcCardDataState.hasData,
        label:
            'Contains data (${meaningfulRecords.length} NDEF ${meaningfulRecords.length == 1 ? 'record' : 'records'})',
        detail: scan.tag.ndefWritable == true
            ? 'Tag already has NDEF data, but it is writable and can be overwritten.'
            : 'Tag has NDEF data and cannot be overwritten.',
      );
    }

    if (scan.tag.ndefAvailable) {
      return NfcTagContentSummary(
        state: NfcCardDataState.blank,
        label: scan.tag.ndefWritable == false
            ? 'Empty read-only tag (0 NDEF records)'
            : 'Blank NDEF tag (0 records)',
        detail: scan.tag.ndefWritable == false
            ? 'No NDEF records found, but the tag is locked read-only.'
            : 'No NDEF records stored. Ready to write or copy onto.',
      );
    }

    if (scan.tag.ndefFormatable == true) {
      return const NfcTagContentSummary(
        state: NfcCardDataState.blank,
        label: 'Unformatted blank tag (NDEF formattable)',
        detail:
            'Enable Auto-format in Clone & Batch Copy to initialize and write.',
      );
    }

    return const NfcTagContentSummary(
      state: NfcCardDataState.unknown,
      label: 'UID / metadata only (memory not read)',
      detail: 'No NDEF or Classic memory was read on this device. Some access cards only use their UID.',
    );
  }
}

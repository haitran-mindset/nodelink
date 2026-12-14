import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'nfc_models.dart';
import 'nfc_tag_inspector.dart';

/// Reads only with caller-supplied key(s). No key guessing or UID modification.
Future<NfcMemoryDump> readMifareMemory(
  MifareMemoryReader reader,
  MifareReadRequest request, {
  required bool Function() cancelled,
}) async {
  final sectors = <NfcMemorySector>[];
  final count = reader.sectorCount;
  final expectedBlocks = count <= 32 ? count * 4 : 128 + (count - 32) * 16;

  void checkCancelled() {
    if (cancelled()) {
      throw const NfcReadException('The NFC session was cancelled.');
    }
  }

  Future<bool> authenticate(int sector) async {
    checkCancelled();
    final credential = request.copyKeyForSector(sector);
    try {
      final authenticated = await reader
          .authenticate(sector, credential.key, credential.keyType)
          .timeout(const Duration(seconds: 3));
      checkCancelled();
      return authenticated;
    } finally {
      credential.key.fillRange(0, credential.key.length, 0);
    }
  }

  try {
    if (count < 1 || count > 40 || reader.blockCount != expectedBlocks) {
      throw const NfcReadException('Unsupported MIFARE Classic memory layout.');
    }

    for (var sector = 0; sector < count; sector++) {
      checkCancelled();
      final blocks = <NfcMemoryBlock>[];
      try {
        if (!await authenticate(sector)) {
          sectors.add(
            NfcMemorySector(
              index: sector,
              status: NfcSectorStatus.authenticationFailed,
              blocks: [],
            ),
          );
          continue;
        }

        final firstBlock = sector < 32 ? sector * 4 : 128 + (sector - 32) * 16;
        final blockCount = sector < 32 ? 4 : 16;
        var reauthenticate = false;
        for (var offset = 0; offset < blockCount; offset++) {
          checkCancelled();
          final index = firstBlock + offset;
          if (reauthenticate && !await authenticate(sector)) {
            for (var remaining = offset; remaining < blockCount; remaining++) {
              blocks.add(NfcMemoryBlock.unread(firstBlock + remaining));
            }
            break;
          }
          reauthenticate = false;

          try {
            final bytes = await reader
                .readBlock(index)
                .timeout(const Duration(seconds: 3));
            checkCancelled();
            if (bytes.length != 16 ||
                bytes.any((byte) => byte < 0 || byte > 255)) {
              throw const NfcReadException(
                'Invalid MIFARE Classic block data.',
              );
            }
            blocks.add(NfcMemoryBlock(index, bytes));
          } on PlatformException catch (error) {
            checkCancelled();
            // Android uses IOException for block access restrictions as well as
            // some I/O failures. Do not label it definitively as a wrong key.
            // Retry no block: reauthenticate with the SAME key for the next one.
            if (error.code != 'IOException') rethrow;
            blocks.add(NfcMemoryBlock.unread(index, readFailed: true));
            reauthenticate = true;
          }
        }

        sectors.add(
          NfcMemorySector(
            index: sector,
            status: blocks.every((block) => block.isRead)
                ? NfcSectorStatus.read
                : NfcSectorStatus.partial,
            blocks: blocks,
          ),
        );
      } catch (_) {
        checkCancelled();
        sectors.add(
          NfcMemorySector(
            index: sector,
            status: NfcSectorStatus.interrupted,
            blocks: blocks,
          ),
        );
        return NfcMemoryDump(
          sectors: sectors,
          totalSectors: count,
          notice: 'Memory reading was interrupted. Keep the tag near your phone and try again.',
        );
      }
    }

    final authenticated = sectors.any(
      (sector) => sector.status != NfcSectorStatus.authenticationFailed,
    );
    final complete = sectors.every(
      (sector) => sector.status == NfcSectorStatus.read,
    );
    return NfcMemoryDump(
      sectors: sectors,
      totalSectors: count,
      notice: !authenticated
          ? 'No sectors could be authenticated with the selected key.'
          : complete
          ? null
          : 'Some sectors could not be read with the selected key.',
    );
  } finally {
    request.clear();
  }
}

/// Returns true when [blockIndex] is block 0 (manufacturer) or a sector trailer.
bool isProtectedMifareBlock(int blockIndex) {
  if (blockIndex == 0) return true;
  if (blockIndex < 128) return blockIndex % 4 == 3;
  return (blockIndex - 128) % 16 == 15;
}

/// Maps a MIFARE Classic block index to its owning sector index.
int mifareSectorForBlock(int blockIndex) {
  if (blockIndex < 128) return blockIndex ~/ 4;
  return 32 + ((blockIndex - 128) ~/ 16);
}

/// Extracts all successfully read safe data blocks from [memory], excluding
/// block 0 (manufacturer) and all sector trailer blocks.
Map<int, Uint8List> extractWritableClassicDataBlocks(NfcMemoryDump memory) {
  final result = <int, Uint8List>{};
  for (final sector in memory.sectors) {
    for (final block in sector.blocks) {
      if (!block.isRead || block.bytes.length != 16) continue;
      if (isProtectedMifareBlock(block.index)) continue;
      result[block.index] = Uint8List.fromList(block.bytes);
    }
  }
  return result;
}

/// Writes Classic data blocks; manufacturer writes require explicit opt-in.
/// and verifies every written block by reading it back.
Future<int> writeMifareDataBlocks(
  MifareMemoryReader reader,
  MifareReadRequest request,
  Map<int, Uint8List> blocks, {
  required bool Function() cancelled,
  bool verify = true,
  bool allowManufacturerBlock = false,
}) async {
  void checkCancelled() {
    if (cancelled()) {
      throw const NfcReadException('The NFC session was cancelled.');
    }
  }

  try {
    if (blocks.isEmpty) {
      throw const NfcReadException('Select at least one data block to write.');
    }
    for (final entry in blocks.entries) {
      if (entry.key < 0 || entry.key >= reader.blockCount) {
        throw NfcReadException('Block ${entry.key} is out of range.');
      }
      if (isProtectedMifareBlock(entry.key) &&
          !(entry.key == 0 && allowManufacturerBlock)) {
        throw NfcReadException(
          'Block ${entry.key} is protected (manufacturer or sector trailer) '
          'and cannot be overwritten safely.',
        );
      }
      if (entry.value.length != 16) {
        throw NfcReadException(
          'Block ${entry.key} must contain exactly 16 bytes.',
        );
      }
    }

    final sortedKeys = blocks.keys.toList()..sort();
    int? currentSector;
    var writtenCount = 0;

    for (final blockIndex in sortedKeys) {
      checkCancelled();
      final sector = mifareSectorForBlock(blockIndex);
      if (currentSector != sector) {
        final credential = request.copyKeyForSector(sector);
        try {
          final ok = await reader
              .authenticate(sector, credential.key, credential.keyType)
              .timeout(const Duration(seconds: 3));
          if (!ok) {
            throw NfcReadException(
              'Authentication failed for sector $sector with the supplied key.',
            );
          }
        } finally {
          credential.key.fillRange(0, credential.key.length, 0);
        }
        currentSector = sector;
      }

      checkCancelled();
      final payload = Uint8List.fromList(blocks[blockIndex]!);
      await reader
          .writeBlock(blockIndex, payload)
          .timeout(const Duration(seconds: 3));
      checkCancelled();
      if (verify) {
        final readBack = await reader
            .readBlock(blockIndex)
            .timeout(const Duration(seconds: 3));
        checkCancelled();
        if (!listEquals(readBack, payload)) {
          throw NfcReadException(
            'Verification failed on block $blockIndex after writing.',
          );
        }
      }
      writtenCount++;
    }
    return writtenCount;
  } finally {
    request.clear();
  }
}

/// Standard NXP MIFARE Classic factory transport Sector Trailer:
/// Key A = FF..FF, Access Bits = FF 07 80 69, Key B = FF..FF.
const mifareFactoryTransportTrailer = <int>[
  0xFF,
  0xFF,
  0xFF,
  0xFF,
  0xFF,
  0xFF,
  0xFF,
  0x07,
  0x80,
  0x69,
  0xFF,
  0xFF,
  0xFF,
  0xFF,
  0xFF,
  0xFF,
];

class MifareResetResult {
  const MifareResetResult({
    required this.sectorsReset,
    required this.totalSectors,
    required this.blocksCleared,
  });

  final int sectorsReset;
  final int totalSectors;
  final int blocksCleared;
}

/// Safely resets a MIFARE Classic tag back to factory blank state:
/// clears all user data blocks (never block 0) to 0x00 and restores each
/// sector trailer to the fixed NXP transport trailer (FF..FF / FF 07 80 69 / FF..FF).
Future<MifareResetResult> resetMifareClassicToBlank(
  MifareMemoryReader reader, {
  MifareReadRequest? authKeys,
  required bool Function() cancelled,
}) async {
  void checkCancelled() {
    if (cancelled()) {
      throw const NfcReadException('The NFC session was cancelled.');
    }
  }

  final sectorCount = reader.sectorCount;
  final expectedBlocks = sectorCount <= 32
      ? sectorCount * 4
      : 128 + (sectorCount - 32) * 16;
  if (sectorCount < 1 ||
      sectorCount > 40 ||
      reader.blockCount != expectedBlocks) {
    authKeys?.clear();
    throw const NfcReadException('Unsupported MIFARE Classic memory layout.');
  }

  final zeroBlock = Uint8List(16);
  final factoryTrailer = Uint8List.fromList(mifareFactoryTransportTrailer);
  final factoryKey = Uint8List.fromList(List.filled(6, 0xFF));
  var sectorsReset = 0;
  var blocksCleared = 0;

  try {
    for (var sector = 0; sector < sectorCount; sector++) {
      checkCancelled();
      var authed = false;
      if (authKeys != null) {
        final cred = authKeys.copyKeyForSector(sector);
        try {
          authed = await reader
              .authenticate(sector, cred.key, cred.keyType)
              .timeout(const Duration(seconds: 3));
        } finally {
          cred.key.fillRange(0, cred.key.length, 0);
        }
      } else {
        // Try Key B (FF..FF) first — required on Android NDEF-formatted Classic
        // tags — then fall back to Key A (FF..FF) for standard transport tags.
        authed = await reader
            .authenticate(sector, factoryKey, MifareKeyType.b)
            .timeout(const Duration(seconds: 3));
        if (!authed) {
          checkCancelled();
          authed = await reader
              .authenticate(sector, factoryKey, MifareKeyType.a)
              .timeout(const Duration(seconds: 3));
        }
      }
      if (!authed) continue;

      final firstBlock = sector < 32 ? sector * 4 : 128 + (sector - 32) * 16;
      final blockCount = sector < 32 ? 4 : 16;
      final trailerBlock = firstBlock + blockCount - 1;

      for (var b = firstBlock; b < trailerBlock; b++) {
        if (b == 0) continue; // Never touch manufacturer block 0.
        checkCancelled();
        await reader
            .writeBlock(b, zeroBlock)
            .timeout(const Duration(seconds: 3));
        blocksCleared++;
      }

      checkCancelled();
      await reader
          .writeBlock(trailerBlock, factoryTrailer)
          .timeout(const Duration(seconds: 3));

      // Verify sector is now accessible with factory default Key A.
      checkCancelled();
      final verified = await reader
          .authenticate(sector, factoryKey, MifareKeyType.a)
          .timeout(const Duration(seconds: 3));
      if (!verified) {
        throw NfcReadException(
          'Sector $sector reset could not be verified with factory Key A.',
        );
      }
      sectorsReset++;
    }

    if (sectorsReset == 0) {
      throw const NfcReadException(
        'No sectors could be authenticated to reset. Use a Key Profile if this card uses custom keys.',
      );
    }

    return MifareResetResult(
      sectorsReset: sectorsReset,
      totalSectors: sectorCount,
      blocksCleared: blocksCleared,
    );
  } finally {
    authKeys?.clear();
  }
}

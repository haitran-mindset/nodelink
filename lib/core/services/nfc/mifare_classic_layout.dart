import 'nfc_models.dart';

enum MifareBlockRole { manufacturer, data, sectorTrailer }

enum NfcBlockReadStatus {
  read,
  notRead,
  authenticationFailed,
  readFailed,
  interrupted,
}

/// Physical geometry only; block roles do not imply read/write permissions.
class MifareClassicLayout {
  factory MifareClassicLayout(int sectorCount, {int? blockCount}) {
    final expected = sectorCount <= 32
        ? sectorCount * 4
        : 128 + (sectorCount - 32) * 16;
    if (sectorCount < 1 ||
        sectorCount > 40 ||
        blockCount != null && blockCount != expected) {
      throw const FormatException('Unsupported MIFARE Classic memory layout.');
    }
    return MifareClassicLayout._(sectorCount, expected);
  }

  const MifareClassicLayout._(this.sectorCount, this.blockCount);

  final int sectorCount;
  final int blockCount;
  static const blockBytes = 16;
  int get memoryBytes => blockCount * blockBytes;

  int firstBlockOfSector(int sector) {
    RangeError.checkValueInInterval(sector, 0, sectorCount - 1, 'sector');
    return sector < 32 ? sector * 4 : 128 + (sector - 32) * 16;
  }

  int blocksInSector(int sector) {
    firstBlockOfSector(sector);
    return sector < 32 ? 4 : 16;
  }

  int sectorOfBlock(int block) {
    RangeError.checkValueInInterval(block, 0, blockCount - 1, 'block');
    return block < 128 ? block ~/ 4 : 32 + (block - 128) ~/ 16;
  }

  MifareBlockRole roleOfBlock(int block) {
    final sector = sectorOfBlock(block);
    if (block == 0) return MifareBlockRole.manufacturer;
    return block == firstBlockOfSector(sector) + blocksInSector(sector) - 1
        ? MifareBlockRole.sectorTrailer
        : MifareBlockRole.data;
  }

  NfcBlockReadStatus statusOfBlock(int block, NfcMemoryDump? memory) {
    final sectorIndex = sectorOfBlock(block);
    if (memory == null) return NfcBlockReadStatus.notRead;
    NfcMemorySector? sector;
    for (final candidate in memory.sectors) {
      if (candidate.index == sectorIndex) {
        sector = candidate;
        break;
      }
    }
    if (sector == null) return NfcBlockReadStatus.notRead;
    for (final candidate in sector.blocks) {
      if (candidate.index == block) {
        return candidate.isRead
            ? NfcBlockReadStatus.read
            : candidate.readFailed
            ? NfcBlockReadStatus.readFailed
            : NfcBlockReadStatus.notRead;
      }
    }
    return switch (sector.status) {
      NfcSectorStatus.authenticationFailed =>
        NfcBlockReadStatus.authenticationFailed,
      NfcSectorStatus.interrupted => NfcBlockReadStatus.interrupted,
      _ => NfcBlockReadStatus.notRead,
    };
  }
}

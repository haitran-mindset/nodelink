import 'dart:typed_data';

import 'ndef_codec.dart';

String nfcHex(Iterable<int> bytes, {String separator = ':'}) => bytes
    .map((byte) => byte.toRadixString(16).padLeft(2, '0').toUpperCase())
    .join(separator);

class NfcTagInfo {
  const NfcTagInfo({
    required this.type,
    required this.technologies,
    required this.ndefAvailable,
    this.uid,
    this.protocols = const [],
    this.classicMemoryAvailable,
    this.memoryBytes,
    this.sectorCount,
    this.blockCount,
    this.ndefWritable,
    this.ndefCapacity,
    this.ndefFormatable,
    this.atqa,
    this.sak,
  });

  final String type;
  final List<String> technologies;
  final bool ndefAvailable;
  final String? uid;
  final List<String> protocols;
  final bool? classicMemoryAvailable;
  final int? memoryBytes;
  final int? sectorCount;
  final int? blockCount;
  final bool? ndefWritable;
  final int? ndefCapacity;
  final bool? ndefFormatable;
  final String? atqa;
  final String? sak;
}

enum MifareKeyType { a, b }

/// Caller-supplied key(s) used for one session only. Never include them in results.
class MifareReadRequest {
  MifareReadRequest._(
    this._key,
    this.keyType, [
    Map<int, _SectorKey>? overrides,
  ]) : _sectorKeys = overrides ?? const {};

  factory MifareReadRequest.factoryDefault({
    MifareKeyType keyType = MifareKeyType.a,
  }) => MifareReadRequest.fromHex('FFFFFFFFFFFF', keyType: keyType);

  /// Standard public Key A layout for NDEF-formatted MIFARE Classic tags
  /// (NXP AN1304/AN1305): MAD key A0A1A2A3A4A5 on sector 0, NFC Forum key
  /// D3F7D3F7D3F7 on sectors 1+.
  factory MifareReadRequest.ndefPublicKeys() =>
      MifareReadRequest.withSectorKeys(
        sectorKeys: const {
          0: (keyHex: 'A0A1A2A3A4A5', keyType: MifareKeyType.a),
        },
        fallbackKeyHex: 'D3F7D3F7D3F7',
        fallbackKeyType: MifareKeyType.a,
      );

  factory MifareReadRequest.fromHex(
    String value, {
    MifareKeyType keyType = MifareKeyType.a,
  }) => MifareReadRequest._(_parseKeyBytes(value), keyType);

  factory MifareReadRequest.withSectorKeys({
    required Map<int, ({String keyHex, MifareKeyType keyType})> sectorKeys,
    String fallbackKeyHex = 'FFFFFFFFFFFF',
    MifareKeyType fallbackKeyType = MifareKeyType.a,
  }) {
    final parsed = <int, _SectorKey>{};
    for (final entry in sectorKeys.entries) {
      if (entry.key < 0 || entry.key >= 40) {
        throw const NfcReadException('Sector index must be between 0 and 39.');
      }
      parsed[entry.key] = _SectorKey(
        _parseKeyBytes(entry.value.keyHex),
        entry.value.keyType,
      );
    }
    return MifareReadRequest._(
      _parseKeyBytes(fallbackKeyHex),
      fallbackKeyType,
      parsed,
    );
  }

  static Uint8List _parseKeyBytes(String value) {
    final hex = value.replaceAll(RegExp(r'\s'), '');
    if (!RegExp(r'^[0-9a-fA-F]{12}$').hasMatch(hex)) {
      throw const NfcReadException(
        'Enter a 12-character hexadecimal key (6 bytes).',
      );
    }
    return Uint8List.fromList([
      for (var index = 0; index < hex.length; index += 2)
        int.parse(hex.substring(index, index + 2), radix: 16),
    ]);
  }

  final Uint8List _key;
  final MifareKeyType keyType;
  final Map<int, _SectorKey> _sectorKeys;
  bool _cleared = false;

  Uint8List copyKey() {
    if (_cleared) {
      throw const NfcReadException('The key has expired. Enter it again.');
    }
    return Uint8List.fromList(_key);
  }

  ({Uint8List key, MifareKeyType keyType}) copyKeyForSector(int sector) {
    if (_cleared) {
      throw const NfcReadException('The key has expired. Enter it again.');
    }
    final override = _sectorKeys[sector];
    if (override != null) {
      return (key: Uint8List.fromList(override.bytes), keyType: override.type);
    }
    return (key: Uint8List.fromList(_key), keyType: keyType);
  }

  void clear() {
    _key.fillRange(0, _key.length, 0);
    for (final entry in _sectorKeys.values) {
      entry.bytes.fillRange(0, entry.bytes.length, 0);
    }
    _cleared = true;
  }
}

class _SectorKey {
  const _SectorKey(this.bytes, this.type);
  final Uint8List bytes;
  final MifareKeyType type;
}

class NfcMemoryBlock {
  NfcMemoryBlock(this.index, List<int> bytes)
    : bytes = List.unmodifiable(bytes),
      isRead = true,
      readFailed = false;

  const NfcMemoryBlock.unread(this.index, {this.readFailed = false})
    : bytes = const [],
      isRead = false;

  final int index;
  final List<int> bytes;
  final bool isRead;
  final bool readFailed;
}

enum NfcSectorStatus { read, partial, authenticationFailed, interrupted }

class NfcMemorySector {
  NfcMemorySector({
    required this.index,
    required this.status,
    required List<NfcMemoryBlock> blocks,
  }) : blocks = List.unmodifiable(blocks);

  final int index;
  final NfcSectorStatus status;
  final List<NfcMemoryBlock> blocks;

  int get blocksRead => blocks.where((block) => block.isRead).length;
}

class NfcMemoryDump {
  NfcMemoryDump({
    required List<NfcMemorySector> sectors,
    required this.totalSectors,
    this.notice,
  }) : sectors = List.unmodifiable(sectors);

  final List<NfcMemorySector> sectors;
  final int totalSectors;
  final String? notice;

  int get sectorsRead =>
      sectors.where((sector) => sector.status == NfcSectorStatus.read).length;
  int get blocksRead =>
      sectors.fold(0, (count, sector) => count + sector.blocksRead);
}

class NfcSessionResult {
  NfcSessionResult({
    required this.tag,
    List<NfcNdefRecord> records = const [],
    this.memory,
    this.written = false,
    this.verified = false,
    this.formatted = false,
    this.notice,
  }) : records = List.unmodifiable(records);

  final NfcTagInfo tag;
  final List<NfcNdefRecord> records;
  final NfcMemoryDump? memory;
  final bool written;
  final bool verified;
  final bool formatted;
  final String? notice;
}

class NfcReadException implements Exception {
  const NfcReadException(this.message);

  final String message;

  @override
  String toString() => message;
}

import 'package:flutter/foundation.dart';
import 'package:ndef_record/ndef_record.dart';
import 'package:nfc_manager/nfc_manager.dart';
import 'package:nfc_manager/nfc_manager_android.dart';
import 'package:nfc_manager/nfc_manager_ios.dart';
import 'package:nfc_manager_ndef/nfc_manager_ndef.dart';

import 'nfc_models.dart';

abstract interface class MifareMemoryReader {
  int get sectorCount;
  int get blockCount;

  Future<bool> authenticate(int sector, Uint8List key, MifareKeyType type);
  Future<List<int>> readBlock(int block);
  Future<void> writeBlock(int block, Uint8List data);
}

abstract interface class NdefFormatableWriter {
  Future<void> format(NdefMessage firstMessage);
}

abstract interface class UltralightMemoryAccessor {
  Future<Uint8List> readPages(int pageOffset);
  Future<void> writePage(int pageOffset, Uint8List data);
}

class _AndroidMifareReader implements MifareMemoryReader {
  const _AndroidMifareReader(this.tag);

  final MifareClassicAndroid tag;

  @override
  int get sectorCount => tag.sectorCount;

  @override
  int get blockCount => tag.blockCount;

  @override
  Future<bool> authenticate(int sector, Uint8List key, MifareKeyType type) =>
      type == MifareKeyType.a
      ? tag.authenticateSectorWithKeyA(sectorIndex: sector, key: key)
      : tag.authenticateSectorWithKeyB(sectorIndex: sector, key: key);

  @override
  Future<List<int>> readBlock(int block) => tag.readBlock(blockIndex: block);

  @override
  Future<void> writeBlock(int block, Uint8List data) =>
      tag.writeBlock(blockIndex: block, data: data);
}

class _AndroidNdefFormatableWriter implements NdefFormatableWriter {
  const _AndroidNdefFormatableWriter(this.tag);

  final NdefFormatableAndroid tag;

  @override
  Future<void> format(NdefMessage firstMessage) => tag.format(firstMessage);
}

class _AndroidUltralightAccessor implements UltralightMemoryAccessor {
  const _AndroidUltralightAccessor(this.tag);

  final MifareUltralightAndroid tag;

  @override
  Future<Uint8List> readPages(int pageOffset) =>
      tag.readPages(pageOffset: pageOffset);

  @override
  Future<void> writePage(int pageOffset, Uint8List data) =>
      tag.writePage(pageOffset: pageOffset, data: data);
}

class NfcTagSnapshot {
  const NfcTagSnapshot({
    required this.info,
    this.ndef,
    this.mifare,
    this.ndefFormatable,
    this.ultralight,
  });

  final NfcTagInfo info;
  final Ndef? ndef;
  final MifareMemoryReader? mifare;
  final NdefFormatableWriter? ndefFormatable;
  final UltralightMemoryAccessor? ultralight;
}

typedef NfcTagInspector = NfcTagSnapshot Function(NfcTag tag);

NfcTagSnapshot inspectNfcTag(NfcTag tag) {
  final ndef = Ndef.from(tag);

  if (defaultTargetPlatform == TargetPlatform.android) {
    final android = NfcTagAndroid.from(tag);
    final classic = MifareClassicAndroid.from(tag);
    final formatable = NdefFormatableAndroid.from(tag);
    final ultralight = MifareUltralightAndroid.from(tag);
    final nfcA = NfcAAndroid.from(tag);
    final technologies =
        android?.techList.map((name) => name.split('.').last).toList() ??
        <String>[];
    final type = classic != null
        ? 'MIFARE Classic${classic.size == 1024
              ? ' 1K'
              : classic.size == 4096
              ? ' 4K'
              : ''}'
        : technologies.contains('MifareUltralight')
        ? 'MIFARE Ultralight'
        : technologies.contains('IsoDep')
        ? 'ISO 14443-4'
        : technologies.contains('NfcV')
        ? 'ISO 15693'
        : technologies.contains('NfcA')
        ? 'NFC-A (ISO 14443A)'
        : 'NFC tag';

    return NfcTagSnapshot(
      ndef: ndef,
      mifare: classic == null ? null : _AndroidMifareReader(classic),
      ndefFormatable: formatable == null
          ? null
          : _AndroidNdefFormatableWriter(formatable),
      ultralight: ultralight == null
          ? null
          : _AndroidUltralightAccessor(ultralight),
      info: NfcTagInfo(
        type: type,
        uid: android == null || android.id.isEmpty ? null : nfcHex(android.id),
        technologies: List.unmodifiable(technologies),
        classicMemoryAvailable: classic != null,
        protocols: [
          if (technologies.contains('NfcA')) 'ISO 14443-3A',
          if (technologies.contains('NfcB')) 'ISO 14443-3B',
          if (technologies.contains('IsoDep')) 'ISO 14443-4',
          if (technologies.contains('NfcV')) 'ISO 15693',
          if (technologies.contains('NfcF')) 'JIS 6319-4',
        ],
        memoryBytes: classic?.size,
        sectorCount: classic?.sectorCount,
        blockCount: classic?.blockCount,
        ndefAvailable: ndef != null,
        ndefWritable: ndef?.isWritable,
        ndefCapacity: ndef?.maxSize,
        ndefFormatable: formatable != null,
        atqa: nfcA == null ? null : nfcHex(nfcA.atqa),
        sak: nfcA == null ? null : nfcHex([nfcA.sak]),
      ),
    );
  }

  if (defaultTargetPlatform == TargetPlatform.iOS) {
    final mifare = MiFareIos.from(tag);
    final iso15693 = Iso15693Ios.from(tag);
    final iso7816 = Iso7816Ios.from(tag);
    final felica = FeliCaIos.from(tag);
    final identifier =
        mifare?.identifier ??
        iso15693?.identifier ??
        iso7816?.identifier ??
        felica?.currentIDm;
    final type = mifare != null
        ? 'MIFARE (${mifare.mifareFamily.name})'
        : iso15693 != null
        ? 'ISO 15693'
        : iso7816 != null
        ? 'ISO 7816'
        : felica != null
        ? 'FeliCa'
        : 'NFC tag';

    return NfcTagSnapshot(
      ndef: ndef,
      info: NfcTagInfo(
        type: type,
        uid: identifier == null || identifier.isEmpty
            ? null
            : nfcHex(identifier),
        technologies: [type, if (ndef != null) 'NDEF'],
        classicMemoryAvailable: false,
        protocols: [
          if (mifare != null && mifare.mifareFamily != MiFareFamilyIos.unknown)
            'ISO 14443-3A',
          if (mifare?.mifareFamily == MiFareFamilyIos.desfire) 'ISO 14443-4',
          if (iso15693 != null) 'ISO 15693',
          if (iso7816 != null) 'ISO 7816',
          if (felica != null) 'NFC-F',
        ],
        ndefAvailable: ndef != null,
        ndefWritable: ndef?.isWritable,
        ndefCapacity: ndef?.maxSize,
      ),
    );
  }

  throw const NfcReadException(
    'NFC tag inspection is unavailable on this platform.',
  );
}

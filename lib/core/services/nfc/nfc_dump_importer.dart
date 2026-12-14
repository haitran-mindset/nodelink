import 'dart:convert';
import 'dart:typed_data';

import 'package:ndef_record/ndef_record.dart';

import 'mifare_classic_layout.dart';
import 'ndef_codec.dart';
import 'nfc_data_tools.dart';
import 'nfc_models.dart';

/// Strict, bounded parsing. Imported metadata never establishes hardware support.
abstract final class NfcDumpImporter {
  static const maxFileBytes = 512 * 1024;

  static NfcSessionResult parse(String input) {
    if (input.length > maxFileBytes ||
        utf8.encode(input).length > maxFileBytes) {
      throw const FormatException('Dump exceeds the 512 KiB import limit.');
    }
    final text = input.replaceFirst(RegExp(r'^\uFEFF'), '').trim();
    if (text.isEmpty) throw const FormatException('The dump is empty.');
    if (text.startsWith('{')) return _json(text);
    if (RegExp(
      r'^\s*\+?Sector\s*:',
      caseSensitive: false,
      multiLine: true,
    ).hasMatch(text)) {
      return _mct(text);
    }
    return _raw(text);
  }

  static Map<String, dynamic> _map(Object? value) {
    if (value is! Map<String, dynamic>) {
      throw const FormatException('Expected a JSON object.');
    }
    return value;
  }

  static List<dynamic> _list(Object? value, int max) {
    if (value is! List || value.length > max) {
      throw const FormatException('Invalid or oversized dump list.');
    }
    return value;
  }

  static String _string(Object? value, [int max = 1024]) {
    if (value is! String || value.length > max) {
      throw const FormatException('Invalid dump text field.');
    }
    return value;
  }

  static int _int(Object? value, int min, int max) {
    if (value is! int || value < min || value > max) {
      throw const FormatException('Invalid dump integer.');
    }
    return value;
  }

  static bool _bool(Object? value) {
    if (value is! bool) throw const FormatException('Invalid dump boolean.');
    return value;
  }

  static List<int> _hex(Object? value, int max) {
    final text = _string(value, max * 2);
    if (text.length.isOdd || !RegExp(r'^[0-9a-fA-F]*$').hasMatch(text)) {
      throw const FormatException('Invalid dump HEX field.');
    }
    return [
      for (var i = 0; i < text.length; i += 2)
        int.parse(text.substring(i, i + 2), radix: 16),
    ];
  }

  static NfcSessionResult _json(String text) {
    final root = _map(jsonDecode(text));
    if (root['format'] != 'nfc-dump' || root['version'] != 1) {
      throw const FormatException(
        'Expected a NodeLink nfc-dump version 1 file.',
      );
    }
    if (_bool(root['written'])) {
      throw const FormatException(
        'A write acknowledgement is not a read snapshot.',
      );
    }
    final tag = _map(root['tag']);
    String? string(String key) => tag[key] == null ? null : _string(tag[key]);
    int? integer(String key, int max) =>
        tag[key] == null ? null : _int(tag[key], 0, max);
    bool? boolean(String key) => tag[key] == null ? null : _bool(tag[key]);
    List<String> strings(String key) => [
      for (final value in _list(tag[key] ?? [], 32)) _string(value, 128),
    ];
    final info = NfcTagInfo(
      type: _string(tag['type']),
      uid: string('uid'),
      technologies: strings('technologies'),
      protocols: strings('protocols'),
      ndefAvailable: _bool(tag['ndefAvailable']),
      memoryBytes: integer('memoryBytes', 1024 * 1024),
      sectorCount: integer('sectorCount', 40),
      blockCount: integer('blockCount', 256),
      ndefWritable: boolean('ndefWritable'),
      ndefCapacity: integer('ndefCapacity', 1024 * 1024),
      classicMemoryAvailable: boolean('classicMemoryAvailable'),
      ndefFormatable: boolean('ndefFormatable'),
      atqa: string('atqa'),
      sak: string('sak'),
    );
    final records = <NfcNdefRecord>[];
    var recordBytes = 0;
    for (final item in _list(root['records'], 256)) {
      final record = _map(item);
      final type = _hex(record['typeHex'], 255);
      final identifier = _hex(record['identifierHex'], 255);
      final payload = _hex(record['payloadHex'], NfcDataTools.maxBytes);
      recordBytes += type.length + identifier.length + payload.length;
      if (recordBytes > NfcDataTools.maxBytes) {
        throw const FormatException('NDEF records exceed 64 KiB.');
      }
      records.add(
        NdefCodec.inspect(
          NdefRecord(
            typeNameFormat: TypeNameFormat.values[_int(record['tnf'], 0, 5)],
            type: Uint8List.fromList(type),
            identifier: Uint8List.fromList(identifier),
            payload: Uint8List.fromList(payload),
          ),
        ),
      );
    }
    NfcMemoryDump? memory;
    if (root['memory'] != null) {
      final dump = _map(root['memory']);
      final total = _int(dump['totalSectors'], 1, 40);
      final layout = MifareClassicLayout(total, blockCount: info.blockCount);
      if (info.sectorCount != null && info.sectorCount != total ||
          info.memoryBytes != null && info.memoryBytes != layout.memoryBytes ||
          !info.technologies.any(
                (value) => value.toLowerCase() == 'mifareclassic',
              ) &&
              !info.type.toLowerCase().contains('mifare classic')) {
        throw const FormatException(
          'Memory geometry and tag metadata disagree.',
        );
      }
      final seenSectors = <int>{};
      final seenBlocks = <int>{};
      final sectors = <NfcMemorySector>[];
      for (final item in _list(dump['sectors'], 40)) {
        final sector = _map(item);
        final index = _int(sector['index'], 0, total - 1);
        if (!seenSectors.add(index)) {
          throw const FormatException('Duplicate sector.');
        }
        final statusName = _string(sector['status']);
        final statuses = NfcSectorStatus.values.where(
          (s) => s.name == statusName,
        );
        if (statuses.isEmpty) {
          throw const FormatException('Unknown sector status.');
        }
        final status = statuses.single;
        final blocks = <NfcMemoryBlock>[];
        for (final item in _list(
          sector['blocks'],
          layout.blocksInSector(index),
        )) {
          final block = _map(item);
          final address = _int(block['index'], 0, layout.blockCount - 1);
          if (layout.sectorOfBlock(address) != index ||
              !seenBlocks.add(address)) {
            throw const FormatException(
              'Duplicate or wrong-sector block address.',
            );
          }
          final read = _bool(block['read']);
          final failed = block['readFailed'] == null
              ? false
              : _bool(block['readFailed']);
          if (read) {
            final bytes = _hex(block['hex'], 16);
            if (bytes.length != 16 ||
                failed ||
                status == NfcSectorStatus.authenticationFailed) {
              throw const FormatException('Inconsistent read block.');
            }
            blocks.add(NfcMemoryBlock(address, bytes));
          } else {
            if (block['hex'] != null) {
              throw const FormatException('Unread block contains data.');
            }
            blocks.add(NfcMemoryBlock.unread(address, readFailed: failed));
          }
        }
        if (status == NfcSectorStatus.read &&
            (blocks.length != layout.blocksInSector(index) ||
                blocks.any((b) => !b.isRead))) {
          throw const FormatException(
            'Complete sector contains missing blocks.',
          );
        }
        sectors.add(
          NfcMemorySector(index: index, status: status, blocks: blocks),
        );
      }
      memory = NfcMemoryDump(
        sectors: sectors,
        totalSectors: total,
        notice: dump['notice'] == null ? null : _string(dump['notice'], 4096),
      );
    }
    return NfcSessionResult(
      tag: info,
      records: records,
      memory: memory,
      notice: root['notice'] == null ? null : _string(root['notice'], 4096),
    );
  }

  static NfcSessionResult _raw(String text) {
    final hex = text.replaceAll(RegExp(r'\s'), '');
    if (!RegExp(r'^[0-9a-fA-F]+$').hasMatch(hex) || hex.length % 32 != 0) {
      throw const FormatException(
        'Use complete Classic HEX blocks or a JSON / MCT dump.',
      );
    }
    final count = hex.length ~/ 32;
    final sectors = switch (count) {
      20 => 5,
      64 => 16,
      128 => 32,
      256 => 40,
      _ => null,
    };
    if (sectors == null) {
      throw const FormatException(
        'Raw HEX must contain 20, 64, 128 or 256 complete blocks.',
      );
    }
    final layout = MifareClassicLayout(sectors);
    return _classic(layout, {
      for (var i = 0; i < count; i++)
        i: NfcMemoryBlock(i, _hex(hex.substring(i * 32, (i + 1) * 32), 16)),
    });
  }

  static NfcSessionResult _mct(String text) {
    final sections = <int, List<String>>{};
    int? current;
    final heading = RegExp(r'^\+?Sector\s*:\s*(\d+)\s*$', caseSensitive: false);
    for (final raw in const LineSplitter().convert(text)) {
      final line = raw.trim();
      if (line.isEmpty || line.startsWith('#')) continue;
      final match = heading.firstMatch(line);
      if (match != null) {
        current = int.parse(match[1]!);
        if (current > 39 || sections.containsKey(current)) {
          throw const FormatException('Invalid or duplicate MCT sector.');
        }
        sections[current] = [];
      } else {
        if (current == null ||
            !RegExp(r'^[0-9a-fA-F?\-]{32}$').hasMatch(line)) {
          throw const FormatException(
            'Invalid MCT block. Expected 32 HEX or unknown characters.',
          );
        }
        sections[current]!.add(line);
        if (sections[current]!.length > 16) {
          throw const FormatException('Too many sector blocks.');
        }
      }
    }
    final total = sections.length;
    if (![5, 16, 32, 40].contains(total) ||
        List.generate(total, (i) => i).any((i) => !sections.containsKey(i))) {
      throw const FormatException(
        'Include all sector headers (5, 16, 32 or 40); use unknown blocks for unread data.',
      );
    }
    final layout = MifareClassicLayout(total);
    final blocks = <int, NfcMemoryBlock>{};
    for (final entry in sections.entries) {
      if (entry.value.length != layout.blocksInSector(entry.key)) {
        throw const FormatException(
          'MCT sector block count does not match its layout.',
        );
      }
      for (final (offset, value) in entry.value.indexed) {
        final address = layout.firstBlockOfSector(entry.key) + offset;
        blocks[address] = RegExp(r'^[0-9a-fA-F]{32}$').hasMatch(value)
            ? NfcMemoryBlock(address, _hex(value, 16))
            : NfcMemoryBlock.unread(address);
      }
    }
    return _classic(layout, blocks);
  }

  static NfcSessionResult _classic(
    MifareClassicLayout layout,
    Map<int, NfcMemoryBlock> blocks,
  ) => NfcSessionResult(
    tag: NfcTagInfo(
      type: 'MIFARE Classic dump',
      technologies: const ['MifareClassic'],
      ndefAvailable: false,
      memoryBytes: layout.memoryBytes,
      sectorCount: layout.sectorCount,
      blockCount: layout.blockCount,
    ),
    memory: NfcMemoryDump(
      totalSectors: layout.sectorCount,
      sectors: [
        for (var sector = 0; sector < layout.sectorCount; sector++)
          NfcMemorySector(
            index: sector,
            status:
                List.generate(
                  layout.blocksInSector(sector),
                  (offset) =>
                      blocks[layout.firstBlockOfSector(sector) + offset],
                ).every((block) => block?.isRead == true)
                ? NfcSectorStatus.read
                : NfcSectorStatus.partial,
            blocks: [
              for (
                var offset = 0;
                offset < layout.blocksInSector(sector);
                offset++
              )
                blocks[layout.firstBlockOfSector(sector) + offset]!,
            ],
          ),
      ],
    ),
  );
}

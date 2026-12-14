import 'dart:convert';
import 'dart:typed_data';

import 'package:ndef_record/ndef_record.dart';

import 'nfc_models.dart';

enum NfcByteFormat {
  hex('HEX'),
  ascii('ASCII'),
  decimal('Decimal'),
  binary('Binary');

  const NfcByteFormat(this.label);
  final String label;
}

/// Offline byte utilities. Decimal values represent individual unsigned bytes.
abstract final class NfcDataTools {
  static const maxBytes = 65536;

  static Uint8List parse(String input, NfcByteFormat format) {
    if (input.length > maxBytes * (format == NfcByteFormat.binary ? 9 : 4)) {
      throw const FormatException(
        'Input is too large (maximum 64 KiB of data).',
      );
    }
    late List<int> bytes;
    switch (format) {
      case NfcByteFormat.hex:
        final hex = input.replaceAll(RegExp(r'[\s:]'), '');
        if (hex.length.isOdd || !RegExp(r'^[0-9a-fA-F]*$').hasMatch(hex)) {
          throw const FormatException(
            'Enter complete HEX byte pairs, separated by spaces or colons.',
          );
        }
        bytes = [
          for (var i = 0; i < hex.length; i += 2)
            int.parse(hex.substring(i, i + 2), radix: 16),
        ];
      case NfcByteFormat.binary:
        final binary = input.replaceAll(RegExp(r'\s'), '');
        if (binary.length % 8 != 0 || !RegExp(r'^[01]*$').hasMatch(binary)) {
          throw const FormatException(
            'Enter complete 8-bit binary bytes, separated by spaces.',
          );
        }
        bytes = [
          for (var i = 0; i < binary.length; i += 8)
            int.parse(binary.substring(i, i + 8), radix: 2),
        ];
      case NfcByteFormat.ascii:
        bytes = input.codeUnits;
        if (bytes.any((byte) => byte > 127)) {
          throw const FormatException(
            'ASCII input accepts characters 0–127 only.',
          );
        }
      case NfcByteFormat.decimal:
        final tokens = input.trim().isEmpty
            ? <String>[]
            : input.trim().split(RegExp(r'[\s,]+'));
        bytes = [];
        for (final token in tokens) {
          final byte = int.tryParse(token);
          if (!RegExp(r'^\d{1,3}$').hasMatch(token) ||
              byte == null ||
              byte > 255) {
            throw const FormatException(
              'Enter decimal bytes from 0 to 255, separated by spaces or commas.',
            );
          }
          bytes.add(byte);
        }
    }
    if (bytes.length > maxBytes) {
      throw const FormatException('Data exceeds 64 KiB.');
    }
    return Uint8List.fromList(bytes);
  }

  /// ASCII preview replaces non-printable bytes with '.', never altering data.
  static String display(Iterable<int> bytes, NfcByteFormat format) =>
      switch (format) {
        NfcByteFormat.hex => nfcHex(bytes, separator: ' '),
        NfcByteFormat.ascii => String.fromCharCodes(
          bytes.map((b) => b >= 32 && b <= 126 ? b : 46),
        ),
        NfcByteFormat.decimal => bytes.join(' '),
        NfcByteFormat.binary =>
          bytes.map((byte) => byte.toRadixString(2).padLeft(8, '0')).join(' '),
      };

  static String dumpJson(NfcSessionResult scan) =>
      const JsonEncoder.withIndent('  ').convert({
        'format': 'nfc-dump',
        'version': 1,
        'tag': {
          'type': scan.tag.type,
          'uid': scan.tag.uid,
          'technologies': scan.tag.technologies,
          'protocols': scan.tag.protocols,
          'memoryBytes': scan.tag.memoryBytes,
          'sectorCount': scan.tag.sectorCount,
          'blockCount': scan.tag.blockCount,
          'ndefAvailable': scan.tag.ndefAvailable,
          'ndefWritable': scan.tag.ndefWritable,
          'ndefCapacity': scan.tag.ndefCapacity,
          'classicMemoryAvailable': scan.tag.classicMemoryAvailable,
          'ndefFormatable': scan.tag.ndefFormatable,
          'atqa': scan.tag.atqa,
          'sak': scan.tag.sak,
        },
        'records': [
          for (final record in scan.records)
            {
              'tnf': record.typeNameFormat.index,
              'typeHex': nfcHex(record.type, separator: ''),
              'identifierHex': nfcHex(record.identifier, separator: ''),
              'payloadHex': nfcHex(record.payload, separator: ''),
              'decodingStatus': record.decodingStatus.name,
              'text': record.text,
              'decodingIssue': record.decodingIssue,
            },
        ],
        'memory': scan.memory == null
            ? null
            : {
                'totalSectors': scan.memory!.totalSectors,
                'sectorsRead': scan.memory!.sectorsRead,
                'blocksRead': scan.memory!.blocksRead,
                'notice': scan.memory!.notice,
                // Missing sectors were never attempted; consumers must not treat them as zero-filled.
                'sectors': [
                  for (final sector in scan.memory!.sectors)
                    {
                      'index': sector.index,
                      'status': sector.status.name,
                      'blocks': [
                        for (final block in sector.blocks)
                          {
                            'index': block.index,
                            'read': block.isRead,
                            'readFailed': block.readFailed,
                            'hex': block.isRead
                                ? nfcHex(block.bytes, separator: '')
                                : null,
                          },
                      ],
                    },
                ],
              },
        'written': scan.written,
        'notice': scan.notice,
      });

  static String dumpText(NfcSessionResult scan) {
    final out = StringBuffer(
      'NFC dump v1\n${scan.tag.type}\nUID: ${scan.tag.uid ?? "Not reported"}\n',
    );
    for (final (index, record) in scan.records.indexed) {
      out.writeln('Record $index: ${record.typeNameFormat.name}');
      out.writeln('Type: ${nfcHex(record.type)}');
      out.writeln('Identifier: ${nfcHex(record.identifier)}');
      out.writeln('Payload: ${display(record.payload, NfcByteFormat.hex)}');
    }
    final memory = scan.memory;
    if (memory != null) {
      out.writeln(
        'Memory: ${memory.blocksRead} blocks read / ${memory.totalSectors} sectors',
      );
      final sectors = {
        for (final sector in memory.sectors) sector.index: sector,
      };
      for (var index = 0; index < memory.totalSectors; index++) {
        final sector = sectors[index];
        out.writeln('Sector $index: ${sector?.status.name ?? "notRead"}');
        for (final block in sector?.blocks ?? <NfcMemoryBlock>[]) {
          out.writeln(
            'Block ${block.index}: ${block.isRead ? display(block.bytes, NfcByteFormat.hex) : "NOT READ"}',
          );
        }
      }
    }
    return out.toString();
  }
}

/// Complete unchunked NDEF wire messages. Rejects invalid boundaries and lengths.
abstract final class NdefWireCodec {
  static NdefMessage parse(List<int> bytes) {
    if (bytes.isEmpty ||
        bytes.length > NfcDataTools.maxBytes ||
        bytes.any((b) => b < 0 || b > 255)) {
      throw const FormatException('Enter an NDEF message of 1–65536 bytes.');
    }
    var offset = 0;
    int take() {
      if (offset >= bytes.length) {
        throw const FormatException('Truncated NDEF message.');
      }
      return bytes[offset++];
    }

    Uint8List takeBytes(int count) {
      if (count > bytes.length - offset) {
        throw const FormatException('Truncated NDEF record.');
      }
      final result = Uint8List.fromList(bytes.sublist(offset, offset + count));
      offset += count;
      return result;
    }

    final records = <NdefRecord>[];
    while (offset < bytes.length) {
      if (records.length >= 256) {
        throw const FormatException('Maximum 256 NDEF records.');
      }
      final header = take();
      if ((header & 0x80 != 0) != records.isEmpty) {
        throw const FormatException('Invalid NDEF message-begin flag.');
      }
      if (header & 0x20 != 0) {
        throw const FormatException('Chunked NDEF messages are not supported.');
      }
      final tnf = header & 7;
      if (tnf >= 6) {
        throw const FormatException('Reserved or unchanged NDEF type.');
      }
      if (tnf == 0 && header & 0x08 != 0) {
        throw const FormatException(
          'EMPTY NDEF records must not set the ID-length flag.',
        );
      }
      final typeLength = take();
      final payloadLength = header & 0x10 != 0
          ? take()
          : (take() << 24) | (take() << 16) | (take() << 8) | take();
      final idLength = header & 0x08 != 0 ? take() : 0;
      final record = NdefRecord(
        typeNameFormat: TypeNameFormat.values[tnf],
        type: takeBytes(typeLength),
        identifier: takeBytes(idLength),
        payload: takeBytes(payloadLength),
      );
      records.add(record);
      if (header & 0x40 != 0) {
        if (offset != bytes.length) {
          throw const FormatException(
            'Unexpected data after NDEF message end.',
          );
        }
        return NdefMessage(records: records);
      }
    }
    throw const FormatException('Missing NDEF message-end flag.');
  }

  static Uint8List encode(NdefMessage message) {
    if (message.records.isEmpty ||
        message.records.length > 256 ||
        message.byteLength > NfcDataTools.maxBytes) {
      throw const FormatException(
        'NDEF message must contain 1–256 records and fit in 64 KiB.',
      );
    }
    final out = BytesBuilder();
    for (final (index, record) in message.records.indexed) {
      if (record.type.length > 255 || record.identifier.length > 255) {
        throw const FormatException(
          'NDEF type and identifier must fit in one-byte lengths.',
        );
      }
      final short = record.payload.length <= 255;
      final hasId = record.identifier.isNotEmpty;
      out.addByte(
        (index == 0 ? 0x80 : 0) |
            (index == message.records.length - 1 ? 0x40 : 0) |
            (short ? 0x10 : 0) |
            (hasId ? 0x08 : 0) |
            record.typeNameFormat.index,
      );
      out.addByte(record.type.length);
      if (short) {
        out.addByte(record.payload.length);
      } else {
        out.add(
          (ByteData(
            4,
          )..setUint32(0, record.payload.length)).buffer.asUint8List(),
        );
      }
      if (hasId) out.addByte(record.identifier.length);
      out.add(record.type);
      out.add(record.identifier);
      out.add(record.payload);
    }
    return out.takeBytes();
  }
}

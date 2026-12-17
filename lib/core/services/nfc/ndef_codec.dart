import 'dart:convert';

import 'package:ndef_record/ndef_record.dart';

/// Decodes common NDEF representations without interpreting project payloads.
class NdefCodec {
  static const maxPreviewBytes = 4096;

  static NfcNdefRecord inspect(NdefRecord record) {
    final type = ascii.decode(record.type, allowInvalid: true);
    final supported =
        record.typeNameFormat == TypeNameFormat.wellKnown &&
            (type == 'U' || type == 'T') ||
        record.typeNameFormat == TypeNameFormat.media &&
            (type == 'application/json' || type.startsWith('text/'));
    if (record.payload.length > maxPreviewBytes) {
      return NfcNdefRecord._(
        record,
        decodingStatus: NfcRecordDecodingStatus.skipped,
        decodingIssue:
            'Payload exceeds the text preview limit; raw bytes are available.',
      );
    }
    if (!supported) {
      return NfcNdefRecord._(
        record,
        decodingStatus: NfcRecordDecodingStatus.unsupported,
        decodingIssue:
            'No text decoder for this record; raw bytes are available.',
      );
    }
    try {
      return NfcNdefRecord._(
        record,
        text: decodeText(record),
        decodingStatus: NfcRecordDecodingStatus.decoded,
      );
    } on FormatException catch (error) {
      return NfcNdefRecord._(
        record,
        decodingIssue: error.message,
        decodingStatus: NfcRecordDecodingStatus.malformed,
      );
    }
  }

  static String decodeText(NdefRecord record) {
    final bytes = record.payload;
    if (bytes.length > maxPreviewBytes) {
      throw const FormatException('NDEF payload is too large.');
    }
    final type = ascii.decode(record.type, allowInvalid: true);
    if (record.typeNameFormat == TypeNameFormat.wellKnown && type == 'T') {
      if (bytes.isEmpty) {
        throw const FormatException('Invalid Text record.');
      }
      final isUtf16 = bytes.first & 0x80 != 0;
      final languageLength = bytes.first & 0x3f;
      final offset = 1 + languageLength;
      if (offset > bytes.length || (isUtf16 && languageLength == 0)) {
        throw const FormatException('Invalid Text record.');
      }
      final text = bytes.sublist(offset);
      return isUtf16 ? _decodeUtf16(text) : utf8.decode(text);
    }
    if (record.typeNameFormat == TypeNameFormat.wellKnown && type == 'U') {
      const prefixes = [
        '',
        'http://www.',
        'https://www.',
        'http://',
        'https://',
        'tel:',
        'mailto:',
        'ftp://anonymous:anonymous@',
        'ftp://ftp.',
        'ftps://',
        'sftp://',
        'smb://',
        'nfs://',
        'ftp://',
        'dav://',
        'news:',
        'telnet://',
        'imap:',
        'rtsp://',
        'urn:',
        'pop:',
        'sip:',
        'sips:',
        'tftp:',
        'btspp://',
        'btl2cap://',
        'btgoep://',
        'tcpobex://',
        'irdaobex://',
        'file://',
        'urn:epc:id:',
        'urn:epc:tag:',
        'urn:epc:pat:',
        'urn:epc:raw:',
        'urn:epc:',
        'urn:nfc:',
      ];
      if (bytes.isEmpty || bytes.first >= prefixes.length) {
        throw const FormatException('Unsupported URI prefix.');
      }
      return prefixes[bytes.first] + utf8.decode(bytes.sublist(1));
    }
    if (record.typeNameFormat == TypeNameFormat.media &&
        (type == 'application/json' || type.startsWith('text/'))) {
      return utf8.decode(bytes);
    }
    throw const FormatException('Unsupported NDEF record format.');
  }

  static String _decodeUtf16(List<int> bytes) {
    const invalid = FormatException('Invalid UTF-16 Text record.');
    if (bytes.length.isOdd) throw invalid;
    final hasBom = bytes.length >= 2;
    final littleEndian = hasBom && bytes[0] == 0xff && bytes[1] == 0xfe;
    final bigEndianBom = hasBom && bytes[0] == 0xfe && bytes[1] == 0xff;
    final units = <int>[];
    var expectsLowSurrogate = false;
    for (
      var i = littleEndian || bigEndianBom ? 2 : 0;
      i < bytes.length;
      i += 2
    ) {
      final unit = littleEndian
          ? bytes[i] | (bytes[i + 1] << 8)
          : (bytes[i] << 8) | bytes[i + 1];
      final isLowSurrogate = unit >= 0xdc00 && unit <= 0xdfff;
      if (expectsLowSurrogate != isLowSurrogate) throw invalid;
      expectsLowSurrogate = unit >= 0xd800 && unit <= 0xdbff;
      units.add(unit);
    }
    if (expectsLowSurrogate) throw invalid;
    return String.fromCharCodes(units);
  }
}

enum NfcRecordDecodingStatus { decoded, unsupported, malformed, skipped }

/// An immutable snapshot: raw bytes remain available even if decoding fails.
class NfcNdefRecord {
  NfcNdefRecord._(
    NdefRecord record, {
    this.text,
    this.decodingIssue,
    required this.decodingStatus,
  }) : typeNameFormat = record.typeNameFormat,
       type = List.unmodifiable(record.type),
       identifier = List.unmodifiable(record.identifier),
       payload = List.unmodifiable(record.payload);

  final TypeNameFormat typeNameFormat;
  final List<int> type;
  final List<int> identifier;
  final List<int> payload;
  final NfcRecordDecodingStatus decodingStatus;
  final String? text;
  final String? decodingIssue;
}

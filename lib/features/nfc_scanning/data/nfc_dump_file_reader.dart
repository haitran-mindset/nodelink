import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';

import '../../../core/services/nfc/nfc.dart';

class NfcDumpFileReader {
  const NfcDumpFileReader();

  Future<({String name, NfcSessionResult scan})?> pick() async {
    final files = await FilePicker.pickFiles(
      dialogTitle: 'Import NFC dump',
      type: FileType.custom,
      allowedExtensions: ['json', 'txt', 'hex', 'mct', 'dump'],
    );
    if (files.isEmpty) return null;
    final selected = files.single;
    if (selected.path == null) {
      throw const FormatException('Choose a local text dump up to 512 KiB.');
    }
    final file = File(selected.path!);
    if (await file.length() > NfcDumpImporter.maxFileBytes) {
      throw const FormatException('Dump exceeds the 512 KiB import limit.');
    }
    final bytes = await file
        .openRead(0, NfcDumpImporter.maxFileBytes + 1)
        .fold<List<int>>([], (all, chunk) => all..addAll(chunk));
    if (bytes.length > NfcDumpImporter.maxFileBytes) {
      throw const FormatException('Dump is too large.');
    }
    return (
      name: selected.name,
      scan: NfcDumpImporter.parse(utf8.decode(bytes)),
    );
  }
}

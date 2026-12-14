import 'dart:convert';
import 'dart:ui';
import 'dart:typed_data';

import 'package:cross_file/cross_file.dart';
import 'package:file_picker/file_picker.dart';
import 'package:share_plus/share_plus.dart' hide XFile;

/// Files are saved or shared only after an explicit user action.
class NfcDumpExporter {
  const NfcDumpExporter();

  Future<bool> save(
    String contents, {
    required String fileName,
    required bool json,
  }) async =>
      await FilePicker.saveFile(
        fileName: fileName,
        bytes: Uint8List.fromList(utf8.encode(contents)),
        mimeType: json ? 'application/json' : 'text/plain',
        dialogTitle: 'Save NFC dump',
      ) !=
      null;

  Future<ShareResult> share(
    String contents, {
    required String fileName,
    required bool json,
    required Rect origin,
  }) => SharePlus.instance.share(
    ShareParams(
      files: [
        XFile.fromData(
          utf8.encode(contents),
          mimeType: json ? 'application/json' : 'text/plain',
        ),
      ],
      fileNameOverrides: [fileName],
      title: 'Export NFC dump',
      sharePositionOrigin: origin,
    ),
  );
}

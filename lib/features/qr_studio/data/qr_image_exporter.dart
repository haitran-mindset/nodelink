import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:cross_file/cross_file.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/painting.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:share_plus/share_plus.dart' hide XFile;

import '../../../core/services/qr/qr_payload.dart';

/// Camera-independent QR image rendering and explicit native export actions.
class QrImageExporter {
  const QrImageExporter();

  static QrCode code(
    String payload, {
    int errorCorrectionLevel = QrErrorCorrectLevel.M,
  }) {
    if (payload.trim().isEmpty ||
        QrPayloadCodec.inspect(payload).byteLength >
            QrPayloadCodec.maxCreateBytes) {
      throw const FormatException(
        'QR content must contain 1–2000 UTF-8 bytes.',
      );
    }
    final result = QrValidator.validate(
      data: payload,
      version: QrVersions.auto,
      errorCorrectionLevel: errorCorrectionLevel,
    );
    if (result.status != QrValidationStatus.valid || result.qrCode == null) {
      throw const FormatException('Content does not fit in a QR code.');
    }
    return result.qrCode!;
  }

  Future<Uint8List> png(String payload) => _renderPng(
    payload,
    errorCorrectionLevel: QrErrorCorrectLevel.M,
    modulePixels: 8.0,
  );

  /// High-resolution (16px/module) QR with High (30%) error correction for
  /// printing onto plastic NFC business cards.
  Future<Uint8List> pngPrint(String payload) => _renderPng(
    payload,
    errorCorrectionLevel: QrErrorCorrectLevel.H,
    modulePixels: 16.0,
  );

  Future<Uint8List> _renderPng(
    String payload, {
    required int errorCorrectionLevel,
    required double modulePixels,
  }) async {
    final qr = code(payload, errorCorrectionLevel: errorCorrectionLevel);
    // Integer module sizing keeps edges sharp. Four white modules on each side.
    final quietZone = 4 * modulePixels;
    final modulesSize = qr.moduleCount * modulePixels;
    final pixels = (modulesSize + 2 * quietZone).toInt();
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    canvas.drawColor(const Color(0xFFFFFFFF), BlendMode.src);
    canvas.translate(quietZone, quietZone);
    QrPainter.withQr(qr: qr, gapless: true).paint(
      canvas,
      Size(modulesSize, modulesSize),
    );
    final picture = recorder.endRecording();
    final image = await picture.toImage(pixels, pixels);
    try {
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      if (bytes == null) throw const FormatException('PNG encoding failed.');
      return bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes);
    } finally {
      image.dispose();
      picture.dispose();
    }
  }

  Future<bool> save(Uint8List png) async =>
      await FilePicker.saveFile(
        fileName: 'nodelink-qr.png',
        bytes: png,
        mimeType: 'image/png',
        dialogTitle: 'Save QR image',
      ) !=
      null;

  Future<ShareResult> share(Uint8List png, {required ui.Rect origin}) =>
      SharePlus.instance.share(
        ShareParams(
          files: [XFile.fromData(png, mimeType: 'image/png')],
          fileNameOverrides: ['nodelink-qr.png'],
          title: 'QR code',
          sharePositionOrigin: origin,
        ),
      );
}

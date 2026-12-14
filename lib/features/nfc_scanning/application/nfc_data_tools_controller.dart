import 'dart:ui';

import 'package:flutter/foundation.dart';

import '../../../core/services/nfc/nfc.dart';
import '../data/nfc_dump_exporter.dart';

typedef NfcReadBlockEntry = ({int sector, NfcMemoryBlock block});

class NfcDataToolsController extends ChangeNotifier {
  NfcDataToolsController({
    this.scan,
    this.exporter = const NfcDumpExporter(),
  });

  final NfcSessionResult? scan;
  final NfcDumpExporter exporter;

  NfcByteFormat inputFormat = NfcByteFormat.hex;
  NfcByteFormat outputFormat = NfcByteFormat.hex;
  Uint8List? bytes;
  List<NfcNdefRecord>? records;
  String? error;
  String? exportError;
  bool exporting = false;
  bool exportJson = true;
  bool preferNdef = true;
  int? selectedBlockIndex;
  String? loadedSource;

  List<NfcReadBlockEntry> get readBlocks => [
    for (final sector in scan?.memory?.sectors ?? <NfcMemorySector>[])
      for (final block in sector.blocks)
        if (block.isRead && block.bytes.isNotEmpty)
          (sector: sector.index, block: block),
  ]..sort((a, b) => a.block.index.compareTo(b.block.index));

  NfcReadBlockEntry? get selectedBlock {
    final blocks = readBlocks;
    if (blocks.isEmpty) return null;
    return blocks.firstWhere(
      (entry) => entry.block.index == selectedBlockIndex,
      orElse: () => blocks.first,
    );
  }

  bool get hasNdefRecords => scan?.records.isNotEmpty == true;
  bool get showNdefSource =>
      hasNdefRecords && (preferNdef || selectedBlock == null);
  bool get canLoadData => hasNdefRecords || selectedBlock != null;

  void setPreferNdef(bool value) {
    if (preferNdef == value) return;
    preferNdef = value;
    notifyListeners();
  }

  void setSelectedBlockIndex(int? index) {
    if (selectedBlockIndex == index) return;
    selectedBlockIndex = index;
    notifyListeners();
  }

  void setInputFormat(NfcByteFormat value) {
    inputFormat = value;
    bytes = null;
    records = null;
    error = null;
    loadedSource = null;
    notifyListeners();
  }

  void setOutputFormat(NfcByteFormat value) {
    if (outputFormat == value) return;
    outputFormat = value;
    notifyListeners();
  }

  void setExportJson(bool value) {
    exportJson = value;
    exportError = null;
    notifyListeners();
  }

  void clearParsedOutput() {
    bytes = null;
    records = null;
    error = null;
    loadedSource = null;
    notifyListeners();
  }

  /// Loads the selected memory block and returns the formatted hex text.
  String loadMemoryBlock(NfcReadBlockEntry entry) {
    final raw = Uint8List.fromList(entry.block.bytes);
    inputFormat = NfcByteFormat.hex;
    bytes = raw;
    records = null;
    error = null;
    loadedSource = 'Sector ${entry.sector} · Block ${entry.block.index}';
    notifyListeners();
    return NfcDataTools.display(raw, inputFormat);
  }

  /// Loads scanned NDEF records and returns formatted hex text, or null on error.
  String? loadScannedNdef() {
    try {
      final scannedRecords = scan!.records;
      final encoded = NdefWireCodec.encode(
        NdefMessage(
          records: [
            for (final record in scannedRecords)
              NdefRecord(
                typeNameFormat: record.typeNameFormat,
                type: Uint8List.fromList(record.type),
                identifier: Uint8List.fromList(record.identifier),
                payload: Uint8List.fromList(record.payload),
              ),
          ],
        ),
      );
      inputFormat = NfcByteFormat.hex;
      bytes = encoded;
      records = scannedRecords;
      error = null;
      loadedSource = null;
      notifyListeners();
      return NfcDataTools.display(encoded, inputFormat);
    } on FormatException catch (e) {
      error = e.message;
      bytes = null;
      records = null;
      notifyListeners();
      return null;
    }
  }

  void convert(String rawInput, {bool analyze = false}) {
    try {
      final parsed = NfcDataTools.parse(rawInput, inputFormat);
      if (parsed.isEmpty) {
        throw const FormatException('Enter data to inspect.');
      }
      final decodedRecords = analyze
          ? NdefWireCodec.parse(parsed).records.map(NdefCodec.inspect).toList()
          : null;
      bytes = parsed;
      records = decodedRecords;
      error = null;
      loadedSource = null;
    } on FormatException catch (e) {
      error = e.message;
      bytes = null;
      records = null;
    }
    notifyListeners();
  }

  /// Exports the current scan as JSON or text. Returns saved filename if saved.
  Future<String?> exportDump({
    required bool save,
    required Rect origin,
  }) async {
    final currentScan = scan;
    if (currentScan == null || exporting) return null;
    exporting = true;
    exportError = null;
    notifyListeners();
    try {
      final contents = exportJson
          ? NfcDataTools.dumpJson(currentScan)
          : NfcDataTools.dumpText(currentScan);
      final fileName = exportJson ? 'nfc-dump.json' : 'nfc-dump.txt';
      if (save) {
        final saved = await exporter.save(
          contents,
          fileName: fileName,
          json: exportJson,
        );
        return saved ? fileName : null;
      } else {
        await exporter.share(
          contents,
          fileName: fileName,
          json: exportJson,
          origin: origin,
        );
        return null;
      }
    } catch (_) {
      exportError = save
          ? 'Unable to save the dump. Try again.'
          : 'Unable to open the export sheet. Try again.';
      return null;
    } finally {
      exporting = false;
      notifyListeners();
    }
  }
}

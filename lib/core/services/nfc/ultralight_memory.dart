import 'dart:async';

import 'package:flutter/foundation.dart';

import 'nfc_models.dart';
import 'nfc_tag_inspector.dart';

/// Reads user memory pages (page 4 and above) from a MIFARE Ultralight / NTAG tag.
Future<Map<int, Uint8List>> readUltralightUserPages(
  UltralightMemoryAccessor tag, {
  int startPage = 4,
  int pageCount = 12,
  required bool Function() cancelled,
}) async {
  if (startPage < 4 || pageCount < 1 || pageCount > 220) {
    throw const NfcReadException(
      'Ultralight user pages must start at page 4 or above.',
    );
  }
  final result = <int, Uint8List>{};
  var page = startPage;
  final endPage = startPage + pageCount;
  while (page < endPage) {
    if (cancelled()) {
      throw const NfcReadException('The NFC session was cancelled.');
    }
    final chunk = await tag.readPages(page).timeout(const Duration(seconds: 3));
    if (chunk.length < 4 || chunk.length % 4 != 0) {
      throw const NfcReadException('Invalid Ultralight page data.');
    }
    final pagesInChunk = chunk.length ~/ 4;
    for (var i = 0; i < pagesInChunk && page < endPage; i++, page++) {
      result[page] = Uint8List.fromList(chunk.sublist(i * 4, (i + 1) * 4));
    }
  }
  return result;
}

/// Writes 4-byte user pages (page >= 4 only, never touching UID/lock bytes 0..3)
/// with optional read-back verification.
Future<int> writeUltralightUserPages(
  UltralightMemoryAccessor tag,
  Map<int, Uint8List> pages, {
  required bool Function() cancelled,
  bool verify = true,
}) async {
  if (pages.isEmpty) {
    throw const NfcReadException('Provide at least one page to write.');
  }
  final sortedPages = pages.keys.toList()..sort();
  for (final page in sortedPages) {
    if (page < 4) {
      throw NfcReadException(
        'Page $page is reserved (UID/lock bytes) and cannot be overwritten.',
      );
    }
    if (pages[page]!.length != 4) {
      throw NfcReadException('Page $page must contain exactly 4 bytes.');
    }
  }

  var written = 0;
  for (final page in sortedPages) {
    if (cancelled()) {
      throw const NfcReadException('The NFC session was cancelled.');
    }
    final data = Uint8List.fromList(pages[page]!);
    await tag.writePage(page, data).timeout(const Duration(seconds: 3));
    if (verify) {
      final readBack = await tag
          .readPages(page)
          .timeout(const Duration(seconds: 3));
      if (readBack.length < 4 || !listEquals(readBack.sublist(0, 4), data)) {
        throw NfcReadException(
          'Verification failed on page $page after writing.',
        );
      }
    }
    written++;
  }
  return written;
}

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:ndef_record/ndef_record.dart';
import 'package:nfc_manager/nfc_manager.dart';

import 'mifare_memory.dart';
import 'ndef_codec.dart';
import 'nfc_data_tools.dart';
import 'nfc_models.dart';
import 'nfc_tag_inspector.dart';
import 'ultralight_memory.dart';

class NfcService {
  NfcService({
    NfcManager? manager,
    NfcTagInspector? inspectTag,
    this.timeout = const Duration(seconds: 30),
  }) : _injectedManager = manager,
       _inspectTag = inspectTag ?? inspectNfcTag;

  final NfcManager? _injectedManager;
  final NfcTagInspector _inspectTag;
  final Duration timeout;
  Completer<NfcSessionResult>? _pending;

  Future<NfcSessionResult> session({
    NdefMessage? write,
    MifareReadRequest? mifare,
    bool formatIfNeeded = false,
    bool verifyAfterWrite = false,
  }) async {
    if (_pending != null) {
      throw const NfcReadException('An NFC session is already active.');
    }
    if (write != null && mifare != null) {
      mifare.clear();
      throw const NfcReadException(
        'Choose either NDEF writing or memory reading.',
      );
    }

    if (write != null && write.records.isEmpty) {
      throw const NfcReadException('An NDEF message must contain a record.');
    }

    final operation = write != null
        ? 'write NDEF'
        : mifare != null
        ? 'read Classic memory'
        : 'read tag';
    final writeMessage = write == null
        ? null
        : NdefMessage(
            records: [
              for (final record in write.records)
                NdefRecord(
                  typeNameFormat: record.typeNameFormat,
                  type: Uint8List.fromList(record.type),
                  identifier: Uint8List.fromList(record.identifier),
                  payload: Uint8List.fromList(record.payload),
                ),
            ],
          );
    final manager = _injectedManager ?? NfcManager.instance;
    final completion = Completer<NfcSessionResult>();
    _pending = completion;
    // Observe errors immediately so cancellation during availability checks is safe.
    unawaited(
      completion.future.then<void>(
        (_) {},
        onError: (Object _, StackTrace _) {},
      ),
    );
    var started = false;
    var reading = false;
    NfcSessionResult? unverifiedWrite;

    try {
      if (kDebugMode) debugPrint('[NFC] $operation: starting');
      final availability = await manager.checkAvailability();
      if (kDebugMode) {
        debugPrint('[NFC] $operation: adapter=${availability.name}');
      }
      if (availability != NfcAvailability.enabled) {
        throw const NfcReadException(
          'NFC is unavailable. Check device support and NFC settings.',
        );
      }
      if (completion.isCompleted) return await completion.future;
      started = true;
      await manager.startSession(
        pollingOptions: {NfcPollingOption.iso14443, NfcPollingOption.iso15693},
        onSessionErrorIos: (error) {
          if (kDebugMode && !completion.isCompleted) {
            debugPrint('[NFC] $operation: iOS session error');
          }
          if (completion.isCompleted) return;
          final written = unverifiedWrite;
          if (written != null) {
            completion.complete(written);
          } else {
            completion.completeError(
              NfcReadException('The NFC session ended: ${error.message}'),
            );
          }
        },
        onDiscovered: (tag) async {
          if (reading || completion.isCompleted) return;
          reading = true;
          if (kDebugMode) debugPrint('[NFC] $operation: tag detected');
          try {
            final result = await _readTag(
              tag,
              write: writeMessage,
              mifare: mifare,
              formatIfNeeded: formatIfNeeded,
              verifyAfterWrite: verifyAfterWrite,
              onVerifying: (result) => unverifiedWrite = result,
              cancelled: () => completion.isCompleted,
            );
            if (!completion.isCompleted) completion.complete(result);
          } catch (error, stack) {
            if (!completion.isCompleted) completion.completeError(error, stack);
          } finally {
            reading = false;
          }
        },
      );
      final result = await completion.future.timeout(
        timeout,
        onTimeout: () {
          if (kDebugMode) debugPrint('[NFC] $operation: timed out');
          final written = unverifiedWrite;
          if (written != null) {
            if (!completion.isCompleted) completion.complete(written);
            return written;
          }
          const error = NfcReadException(
            'The NFC session timed out. Keep the tag close and try again.',
          );
          if (!completion.isCompleted) completion.completeError(error);
          throw error;
        },
      );
      _logOutcome(operation, result);
      return result;
    } catch (error) {
      if (kDebugMode) {
        debugPrint('[NFC] $operation: failed (${error.runtimeType})');
      }
      rethrow;
    } finally {
      mifare?.clear();
      try {
        if (started) await manager.stopSession();
      } finally {
        _pending = null;
      }
    }
  }

  Future<NfcSessionResult> _readTag(
    NfcTag tag, {
    NdefMessage? write,
    MifareReadRequest? mifare,
    required bool formatIfNeeded,
    required bool verifyAfterWrite,
    required void Function(NfcSessionResult) onVerifying,
    required bool Function() cancelled,
  }) async {
    final snapshot = _inspectTag(tag);
    final ndef = snapshot.ndef;

    // Default reads adapt to the detected transport. Never run this on writes.
    if (write == null && snapshot.mifare != null) {
      var records = <NfcNdefRecord>[];
      String? notice;
      if (ndef != null) {
        try {
          final message = await ndef.read();
          records = message?.records.map(NdefCodec.inspect).toList() ?? [];
        } catch (_) {
          if (cancelled()) {
            throw const NfcReadException('The NFC session was cancelled.');
          }
          notice = 'NDEF could not be read. Available Classic memory is shown below.';
        }
      }
      if (cancelled()) {
        throw const NfcReadException('The NFC session was cancelled.');
      }
      NfcMemoryDump memory;
      if (mifare != null) {
        memory = await readMifareMemory(
          snapshot.mifare!,
          mifare,
          cancelled: cancelled,
        );
      } else if (ndef != null) {
        // NDEF-formatted MIFARE Classic tags use standard public MAD/NFC Forum
        // Key A (A0A1A2A3A4A5 on sector 0, D3F7D3F7D3F7 on sectors 1+).
        memory = await readMifareMemory(
          snapshot.mifare!,
          MifareReadRequest.ndefPublicKeys(),
          cancelled: cancelled,
        );
        if (memory.blocksRead == 0 && !cancelled()) {
          memory = await readMifareMemory(
            snapshot.mifare!,
            MifareReadRequest.factoryDefault(),
            cancelled: cancelled,
          );
        }
      } else {
        memory = await readMifareMemory(
          snapshot.mifare!,
          MifareReadRequest.factoryDefault(),
          cancelled: cancelled,
        );
      }
      return NfcSessionResult(
        tag: snapshot.info,
        records: records,
        memory: memory,
        notice: notice == null
            ? memory.notice
            : [notice, if (memory.notice != null) memory.notice!].join(' '),
      );
    }

    if (write == null && mifare != null && ndef == null) {
      return NfcSessionResult(
        tag: snapshot.info,
        notice:
            'MIFARE Classic memory access is unavailable on this phone or tag.',
      );
    }

    if (ndef == null) {
      if (write != null) {
        if (formatIfNeeded && snapshot.ndefFormatable != null) {
          if (cancelled()) {
            throw const NfcReadException('The NFC session was cancelled.');
          }
          await snapshot.ndefFormatable!.format(write);
          return NfcSessionResult(
            tag: snapshot.info,
            records: write.records.map(NdefCodec.inspect).toList(),
            written: true,
            formatted: true,
            notice: 'Blank tag was formatted to NDEF and written.',
          );
        }
        throw const NfcReadException(
          'NDEF writing is unavailable for this tag. No data was written or formatted.',
        );
      }
      return NfcSessionResult(
        tag: snapshot.info,
        notice:
            'Tag detected. NDEF is not available on this phone for this tag.',
      );
    }

    if (write != null) {
      if (!ndef.isWritable) {
        throw const NfcReadException('The tag is read-only.');
      }
      final message = write;
      if (message.byteLength > ndef.maxSize) {
        throw NfcReadException(
          'The NDEF message needs ${message.byteLength} bytes. '
          'This tag can hold ${ndef.maxSize} bytes.',
        );
      }
      if (cancelled()) {
        throw const NfcReadException('The NFC session was cancelled.');
      }
      await ndef.write(message: message);
      final records = message.records.map(NdefCodec.inspect).toList();
      final written = NfcSessionResult(
        tag: snapshot.info,
        records: records,
        written: true,
        notice: verifyAfterWrite
            ? 'The tag was written, but its contents could not be verified. '
                  'Switch to Read tag and scan it again to check the result.'
            : null,
      );
      if (!verifyAfterWrite || cancelled()) return written;
      onVerifying(written);
      try {
        final readBack = await ndef.read();
        if (readBack != null &&
            listEquals(
              NdefWireCodec.encode(readBack),
              NdefWireCodec.encode(message),
            )) {
          return NfcSessionResult(
            tag: snapshot.info,
            records: records,
            written: true,
            verified: true,
          );
        }
      } on Exception {
        // The native write returned successfully before read-back failed.
      }
      return written;
    }

    final message = await ndef.read();
    if (message == null || message.records.isEmpty) {
      return NfcSessionResult(
        tag: snapshot.info,
        notice: 'NDEF is available, but the tag contains no records.',
      );
    }
    return NfcSessionResult(
      tag: snapshot.info,
      records: message.records.map(NdefCodec.inspect).toList(),
    );
  }

  Future<void> cancel() async {
    final pending = _pending;
    if (pending != null && !pending.isCompleted) {
      if (kDebugMode) debugPrint('[NFC] Cancel requested');
      pending.completeError(
        const NfcReadException('The NFC session was cancelled.'),
      );
    }
  }

  void _checkRejectedUid(NfcTagInfo info, Set<String> rejectUids) {
    if (rejectUids.isEmpty) return;
    final uid = (info.uid ?? '').trim().toUpperCase();
    if (uid.isNotEmpty && rejectUids.contains(uid)) {
      throw NfcReadException(
        'Same card ($uid) detected. Remove the previous card and tap a different blank card.',
      );
    }
  }

  /// Writes an NDEF message to a tag with optional duplicate-UID protection
  /// for multi-card batch copying.
  Future<NfcSessionResult> writeNdefTag(
    NdefMessage message, {
    bool formatIfNeeded = false,
    bool verifyAfterWrite = false,
    Set<String> rejectUids = const {},
  }) => _runCustomSession(
    operation: 'write NDEF copy',
    onTag: (snapshot, cancelled) async {
      _checkRejectedUid(snapshot.info, rejectUids);
      final ndef = snapshot.ndef;
      if (ndef == null) {
        if (formatIfNeeded && snapshot.ndefFormatable != null) {
          if (cancelled()) {
            throw const NfcReadException('The NFC session was cancelled.');
          }
          await snapshot.ndefFormatable!.format(message);
          return NfcSessionResult(
            tag: snapshot.info,
            records: message.records.map(NdefCodec.inspect).toList(),
            written: true,
            formatted: true,
            notice: 'Blank tag was formatted to NDEF and written.',
          );
        }
        throw const NfcReadException(
          'NDEF writing is unavailable for this tag. No data was written or formatted.',
        );
      }
      if (!ndef.isWritable) {
        throw const NfcReadException('The tag is read-only.');
      }
      if (message.byteLength > ndef.maxSize) {
        throw NfcReadException(
          'The NDEF message needs ${message.byteLength} bytes. '
          'This tag can hold ${ndef.maxSize} bytes.',
        );
      }
      if (cancelled()) {
        throw const NfcReadException('The NFC session was cancelled.');
      }
      await ndef.write(message: message);
      var verified = false;
      if (verifyAfterWrite) {
        if (cancelled()) {
          throw const NfcReadException('The NFC session was cancelled.');
        }
        final readBack = await ndef.read();
        if (readBack == null ||
            !listEquals(
              NdefWireCodec.encode(readBack),
              NdefWireCodec.encode(message),
            )) {
          throw const NfcReadException(
            'Write verification failed. Re-tap the tag and try again.',
          );
        }
        verified = true;
      }
      return NfcSessionResult(
        tag: snapshot.info,
        records: message.records.map(NdefCodec.inspect).toList(),
        written: true,
        verified: verified,
      );
    },
  );

  /// Writes safe MIFARE Classic data blocks (never block 0 or sector trailers)
  /// using caller-supplied authorized keys and verifies every block on read-back.
  Future<NfcSessionResult> writeClassicBlocks(
    Map<int, Uint8List> blocks, {
    required MifareReadRequest keys,
    bool verify = true,
    Set<String> rejectUids = const {},
  }) => _runCustomSession(
    operation: 'write Classic blocks',
    onTag: (snapshot, cancelled) async {
      _checkRejectedUid(snapshot.info, rejectUids);
      final classic = snapshot.mifare;
      if (classic == null) {
        keys.clear();
        throw const NfcReadException(
          'MIFARE Classic writing is unavailable on this phone or tag.',
        );
      }
      final count = await writeMifareDataBlocks(
        classic,
        keys,
        blocks,
        cancelled: cancelled,
        verify: verify,
      );
      return NfcSessionResult(
        tag: snapshot.info,
        written: true,
        verified: verify,
        notice: verify
            ? 'Wrote and verified $count MIFARE Classic data blocks.'
            : 'Wrote $count MIFARE Classic data blocks.',
      );
    },
    onFinally: keys.clear,
  );

  /// Identifies the target without reading or writing its memory.
  Future<NfcSessionResult> identifyCuidTarget() => _runCustomSession(
    operation: 'identify CUID target',
    onTag: (snapshot, _) async {
      if (snapshot.mifare == null) {
        throw const NfcReadException(
          'Use a MIFARE Classic target and a compatible Android phone.',
        );
      }
      if (snapshot.info.uid == null || snapshot.info.uid!.isEmpty) {
        throw const NfcReadException('The target UID could not be read.');
      }
      return NfcSessionResult(tag: snapshot.info);
    },
  );

  /// Writes all 16 manufacturer bytes on cards supporting authenticated block 0
  /// writes (CUID / Gen2). No proprietary unlock commands are attempted.
  Future<NfcSessionResult> writeCuidBlock0(
    Uint8List bytes, {
    required MifareReadRequest keys,
    String? expectedTargetUid,
  }) {
    final payload = Uint8List.fromList(bytes);
    return _runCustomSession(
      operation: 'write CUID block 0',
      onTag: (snapshot, cancelled) async {
        final classic = snapshot.mifare;
        if (classic == null) {
          throw const NfcReadException(
            'CUID writing requires a supported Android MIFARE Classic phone and tag.',
          );
        }
        if (expectedTargetUid != null &&
            snapshot.info.uid != expectedTargetUid) {
          throw const NfcReadException(
            'This tag does not match the confirmed target UID. No data was written.',
          );
        }
        await writeMifareDataBlocks(
          classic,
          keys,
          {0: payload},
          cancelled: cancelled,
          allowManufacturerBlock: true,
        );
        return NfcSessionResult(
          tag: snapshot.info,
          written: true,
          verified: true,
          notice: 'Block 0 written and verified. Remove and scan the card again to read its new UID.',
        );
      },
      onFinally: keys.clear,
    );
  }

  /// Resets a MIFARE Classic tag back to factory blank (all data blocks 0x00
  /// and NXP transport trailer FF..FF / FF 07 80 69 / FF..FF).
  Future<NfcSessionResult> resetClassicToBlank({
    MifareReadRequest? keys,
  }) => _runCustomSession(
    operation: 'reset Classic card',
    onTag: (snapshot, cancelled) async {
      final classic = snapshot.mifare;
      if (classic == null) {
        keys?.clear();
        throw const NfcReadException(
          'MIFARE Classic reset is unavailable on this phone or tag.',
        );
      }
      final result = await resetMifareClassicToBlank(
        classic,
        authKeys: keys,
        cancelled: cancelled,
      );
      return NfcSessionResult(
        tag: snapshot.info,
        written: true,
        verified: true,
        notice:
            'Reset ${result.sectorsReset}/${result.totalSectors} sectors '
            '(${result.blocksCleared} data blocks cleared to factory blank).',
      );
    },
    onFinally: keys?.clear,
  );

  /// Erases a writable NDEF tag (NTAG213/215/216, Ultralight, etc.) by writing
  /// a standard NFC Forum empty NDEF record.
  Future<NfcSessionResult> eraseNdefTag() => _runCustomSession(
    operation: 'erase NDEF',
    onTag: (snapshot, cancelled) async {
      final ndef = snapshot.ndef;
      if (ndef == null) {
        throw const NfcReadException(
          'This tag does not expose NDEF. For MIFARE Classic cards, use Reset Classic to blank.',
        );
      }
      if (!ndef.isWritable) {
        throw const NfcReadException(
          'This NDEF tag is locked read-only and cannot be erased.',
        );
      }
      final emptyMessage = NdefMessage(
        records: [
          NdefRecord(
            typeNameFormat: TypeNameFormat.empty,
            type: Uint8List(0),
            identifier: Uint8List(0),
            payload: Uint8List(0),
          ),
        ],
      );
      await ndef.write(message: emptyMessage);
      return NfcSessionResult(
        tag: snapshot.info,
        written: true,
        verified: true,
        notice: 'Tag content cleared. Ready to write new data.',
      );
    },
  );

  /// Automatically detects the tapped card type and clears/resets it to blank:
  /// - MIFARE Classic: zeroes all user data blocks and restores factory NXP
  ///   transport trailers (never modifies Block 0).
  /// - Writable NDEF (NTAG213/215/216, Ultralight): writes an empty NDEF record.
  Future<NfcSessionResult> clearCardToBlank({
    MifareReadRequest? keys,
  }) => _runCustomSession(
    operation: 'clear card',
    onTag: (snapshot, cancelled) async {
      final classic = snapshot.mifare;
      if (classic != null) {
        final result = await resetMifareClassicToBlank(
          classic,
          authKeys: keys,
          cancelled: cancelled,
        );
        return NfcSessionResult(
          tag: snapshot.info,
          written: true,
          verified: true,
          notice:
              'MIFARE Classic reset: ${result.sectorsReset}/${result.totalSectors} sectors '
              '(${result.blocksCleared} data blocks cleared to factory blank).',
        );
      }
      final ndef = snapshot.ndef;
      if (ndef != null) {
        if (!ndef.isWritable) {
          throw const NfcReadException(
            'This tag is locked read-only and cannot be cleared.',
          );
        }
        final emptyMessage = NdefMessage(
          records: [
            NdefRecord(
              typeNameFormat: TypeNameFormat.empty,
              type: Uint8List(0),
              identifier: Uint8List(0),
              payload: Uint8List(0),
            ),
          ],
        );
        await ndef.write(message: emptyMessage);
        return NfcSessionResult(
          tag: snapshot.info,
          written: true,
          verified: true,
          notice: 'Smart tag content cleared. Ready to write new data.',
        );
      }
      throw const NfcReadException(
        'This card cannot be cleared on this phone (read-only or unsupported chip).',
      );
    },
    onFinally: keys?.clear,
  );

  /// Reads user pages (page >= 4) from an NTAG / MIFARE Ultralight tag.
  Future<({NfcTagInfo tag, Map<int, Uint8List> pages})> readUltralight({
    int startPage = 4,
    int pageCount = 12,
  }) async {
    Map<int, Uint8List> captured = const {};
    final result = await _runCustomSession(
      operation: 'read Ultralight pages',
      onTag: (snapshot, cancelled) async {
        final ultralight = snapshot.ultralight;
        if (ultralight == null) {
          throw const NfcReadException(
            'MIFARE Ultralight / NTAG page access is unavailable on this tag.',
          );
        }
        captured = await readUltralightUserPages(
          ultralight,
          startPage: startPage,
          pageCount: pageCount,
          cancelled: cancelled,
        );
        return NfcSessionResult(
          tag: snapshot.info,
          notice: 'Read ${captured.length} Ultralight/NTAG user pages.',
        );
      },
    );
    return (tag: result.tag, pages: captured);
  }

  /// Writes 4-byte user pages (page >= 4) to an NTAG / MIFARE Ultralight tag.
  Future<NfcSessionResult> writeUltralight(
    Map<int, Uint8List> pages, {
    bool verify = true,
  }) => _runCustomSession(
    operation: 'write Ultralight pages',
    onTag: (snapshot, cancelled) async {
      final ultralight = snapshot.ultralight;
      if (ultralight == null) {
        throw const NfcReadException(
          'MIFARE Ultralight / NTAG page access is unavailable on this tag.',
        );
      }
      final count = await writeUltralightUserPages(
        ultralight,
        pages,
        cancelled: cancelled,
        verify: verify,
      );
      return NfcSessionResult(
        tag: snapshot.info,
        written: true,
        verified: verify,
        notice: verify
            ? 'Wrote and verified $count Ultralight/NTAG pages.'
            : 'Wrote $count Ultralight/NTAG pages.',
      );
    },
  );

  void _logOutcome(String operation, NfcSessionResult result) {
    if (!kDebugMode) return;
    debugPrint(
      '[NFC] $operation: completed '
      '(NDEF records=${result.records.length}, blocks read=${result.memory?.blocksRead ?? 0}, '
      'written=${result.written}, verified=${result.verified}, formatted=${result.formatted})',
    );
    if (result.memory case final memory?) {
      final failed = memory.sectors
          .where(
            (sector) => sector.status == NfcSectorStatus.authenticationFailed,
          )
          .length;
      debugPrint(
        '[NFC] $operation: sectors read=${memory.sectorsRead}/${memory.totalSectors}, '
        'authentication failures=$failed',
      );
    }
  }

  Future<NfcSessionResult> _runCustomSession({
    required String operation,
    required Future<NfcSessionResult> Function(
      NfcTagSnapshot snapshot,
      bool Function() cancelled,
    )
    onTag,
    VoidCallback? onFinally,
  }) async {
    if (_pending != null) {
      onFinally?.call();
      throw const NfcReadException('An NFC session is already active.');
    }
    final manager = _injectedManager ?? NfcManager.instance;
    final completion = Completer<NfcSessionResult>();
    _pending = completion;
    unawaited(
      completion.future.then<void>(
        (_) {},
        onError: (Object _, StackTrace _) {},
      ),
    );
    var started = false;
    var reading = false;
    try {
      if (kDebugMode) debugPrint('[NFC] $operation: starting');
      final availability = await manager.checkAvailability();
      if (kDebugMode) {
        debugPrint('[NFC] $operation: adapter=${availability.name}');
      }
      if (availability != NfcAvailability.enabled) {
        throw const NfcReadException(
          'NFC is unavailable. Check device support and NFC settings.',
        );
      }
      if (completion.isCompleted) return await completion.future;
      started = true;
      await manager.startSession(
        pollingOptions: {NfcPollingOption.iso14443, NfcPollingOption.iso15693},
        onSessionErrorIos: (error) {
          if (kDebugMode && !completion.isCompleted) {
            debugPrint('[NFC] $operation: iOS session error');
          }
          if (!completion.isCompleted) {
            completion.completeError(
              NfcReadException('The NFC session ended: ${error.message}'),
            );
          }
        },
        onDiscovered: (tag) async {
          if (reading || completion.isCompleted) return;
          reading = true;
          if (kDebugMode) debugPrint('[NFC] $operation: tag detected');
          try {
            final snapshot = _inspectTag(tag);
            final result = await onTag(
              snapshot,
              () => completion.isCompleted,
            );
            if (!completion.isCompleted) completion.complete(result);
          } catch (error, stack) {
            if (!completion.isCompleted) completion.completeError(error, stack);
          } finally {
            reading = false;
          }
        },
      );
      final result = await completion.future.timeout(
        timeout,
        onTimeout: () {
          if (kDebugMode) debugPrint('[NFC] $operation: timed out');
          const error = NfcReadException(
            'The NFC session timed out. Keep the tag close and try again.',
          );
          if (!completion.isCompleted) completion.completeError(error);
          throw error;
        },
      );
      _logOutcome(operation, result);
      return result;
    } catch (error) {
      if (kDebugMode) {
        debugPrint('[NFC] $operation: failed (${error.runtimeType})');
      }
      rethrow;
    } finally {
      onFinally?.call();
      try {
        if (started) await manager.stopSession();
      } finally {
        _pending = null;
      }
    }
  }
}

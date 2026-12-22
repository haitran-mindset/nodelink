import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:nfc_manager/nfc_manager.dart';
import 'package:nfc_manager_ndef/nfc_manager_ndef.dart';
import 'package:nodelink/app/providers.dart';
import 'package:nodelink/core/services/nfc/nfc.dart';
import 'package:nodelink/core/services/nfc/nfc_tag_inspector.dart';
import 'package:nodelink/features/nfc_scanning/application/nfc_history_provider.dart';
import 'package:nodelink/features/nfc_scanning/data/nfc_history_repository.dart';
import 'package:nodelink/features/nfc_scanning/presentation/nfc_clone_screen.dart';
import 'package:nodelink/features/nfc_scanning/presentation/nfc_cuid_screen.dart';
import 'package:nodelink/features/nfc_scanning/presentation/nfc_screen.dart';

import 'support/mock_nfc_manager.dart';

class _FakeNdef implements Ndef {
  _FakeNdef({
    this.corruptReadBack = false,
    this.isWritable = true,
    this.stallReadBack = false,
    this.failReadBack = false,
  });

  @override
  final bool isWritable;

  @override
  final int maxSize = 504;

  @override
  final Map<String, Object?> additionalData = const {};

  NdefMessage? message;
  final bool corruptReadBack;
  final bool stallReadBack;
  final bool failReadBack;
  int writes = 0;

  @override
  NdefMessage? get cachedMessage => message;

  @override
  Future<NdefMessage?> read() async {
    if (failReadBack) throw const NfcReadException('Tag connection lost.');
    if (stallReadBack) return Completer<NdefMessage?>().future;
    if (corruptReadBack) {
      return NdefMessage(records: [NdefRecordFactory.text('CORRUPTED')]);
    }
    return message;
  }

  @override
  Future<void> write({required NdefMessage message}) async {
    writes++;
    this.message = message;
  }

  @override
  Future<void> writeLock() async {}
}

class _FakeFormatable implements NdefFormatableWriter {
  NdefMessage? formattedMessage;

  @override
  Future<void> format(NdefMessage firstMessage) async {
    formattedMessage = firstMessage;
  }
}

class _InMemoryClassicTag implements MifareMemoryReader {
  _InMemoryClassicTag({Map<int, String>? expectedSectorKeys})
    : expectedSectorKeys = expectedSectorKeys ?? const {};

  @override
  final int sectorCount = 16;

  @override
  final int blockCount = 64;

  final Map<int, String> expectedSectorKeys;
  final Map<int, Uint8List> memory = {};
  final Set<int> writtenBlocks = {};

  @override
  Future<bool> authenticate(
    int sector,
    Uint8List key,
    MifareKeyType type,
  ) async {
    final expected = expectedSectorKeys[sector] ?? 'FFFFFFFFFFFF';
    final supplied = key
        .map((b) => b.toRadixString(16).padLeft(2, '0'))
        .join()
        .toUpperCase();
    return supplied == expected;
  }

  @override
  Future<List<int>> readBlock(int block) async =>
      memory[block] ?? Uint8List.fromList(List.filled(16, block & 0xff));

  @override
  Future<void> writeBlock(int block, Uint8List data) async {
    writtenBlocks.add(block);
    memory[block] = Uint8List.fromList(data);
  }
}

class _InMemoryUltralight implements UltralightMemoryAccessor {
  final Map<int, Uint8List> pages = {
    for (var p = 0; p < 20; p++)
      p: Uint8List.fromList([p, p + 1, p + 2, p + 3]),
  };

  @override
  Future<Uint8List> readPages(int pageOffset) async {
    final out = <int>[];
    for (var i = 0; i < 4; i++) {
      out.addAll(pages[pageOffset + i] ?? const [0, 0, 0, 0]);
    }
    return Uint8List.fromList(out);
  }

  @override
  Future<void> writePage(int pageOffset, Uint8List data) async {
    pages[pageOffset] = Uint8List.fromList(data);
  }
}

class _FakeSecureStorage extends FlutterSecureStorage {
  _FakeSecureStorage() : super();

  final Map<String, String> _data = {};

  @override
  Future<String?> read({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async => _data[key];

  @override
  Future<void> write({
    required String key,
    required String? value,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    if (value == null) {
      _data.remove(key);
    } else {
      _data[key] = value;
    }
  }
}

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  group('NfcTagAdvisor', () {
    test('classifies NTAG215, MIFARE Classic 1K, and DESFire accurately', () {
      final ntag215 = NfcTagAdvisor.inspect(
        const NfcTagInfo(
          type: 'MIFARE Ultralight',
          technologies: ['NfcA', 'MifareUltralight', 'Ndef'],
          ndefAvailable: true,
          ndefWritable: true,
          ndefCapacity: 504,
        ),
      );
      expect(ntag215.chipFamily, 'NTAG215 (504B)');
      expect(ntag215.support, NfcCloneSupport.directPhoneNdef);
      expect(ntag215.isBlankReady, isTrue);

      final classic = NfcTagAdvisor.inspect(
        const NfcTagInfo(
          type: 'MIFARE Classic 1K',
          technologies: ['NfcA', 'MifareClassic'],
          ndefAvailable: false,
          memoryBytes: 1024,
          sectorCount: 16,
        ),
      );
      expect(classic.chipFamily, 'MIFARE Classic 1K');
      expect(classic.support, NfcCloneSupport.androidClassicWithKeys);

      final desfire = NfcTagAdvisor.inspect(
        const NfcTagInfo(
          type: 'ISO 14443-4',
          technologies: ['IsoDep'],
          ndefAvailable: false,
        ),
      );
      expect(desfire.support, NfcCloneSupport.externalReaderOrRestricted);
    });

    test('analyzeContent distinguishes blank, data, protected, and incomplete Classic/NDEF cards', () {
      const classicTag = NfcTagInfo(
        type: 'MIFARE Classic 1K',
        technologies: ['MifareClassic'],
        ndefAvailable: false,
      );

      final blankClassic = NfcTagAdvisor.analyzeContent(
        NfcSessionResult(
          tag: classicTag,
          memory: NfcMemoryDump(
            totalSectors: 1,
            sectors: [
              NfcMemorySector(
                index: 0,
                status: NfcSectorStatus.read,
                blocks: [
                  NfcMemoryBlock(0, List.filled(16, 0x02)), // manufacturer
                  NfcMemoryBlock(1, List.filled(16, 0x00)), // empty data
                  NfcMemoryBlock(2, List.filled(16, 0x00)), // empty data
                  NfcMemoryBlock(3, List.filled(16, 0xFF)), // trailer
                ],
              ),
            ],
          ),
        ),
      );
      expect(blankClassic.state, NfcCardDataState.blank);
      expect(blankClassic.label, contains('Blank card'));

      final usedClassic = NfcTagAdvisor.analyzeContent(
        NfcSessionResult(
          tag: classicTag,
          memory: NfcMemoryDump(
            totalSectors: 1,
            sectors: [
              NfcMemorySector(
                index: 0,
                status: NfcSectorStatus.read,
                blocks: [
                  NfcMemoryBlock(0, List.filled(16, 0x02)),
                  NfcMemoryBlock(1, List.filled(16, 0xAB)), // non-empty
                  NfcMemoryBlock(2, List.filled(16, 0x00)),
                  NfcMemoryBlock(3, List.filled(16, 0xFF)),
                ],
              ),
            ],
          ),
        ),
      );
      expect(usedClassic.state, NfcCardDataState.hasData);
      expect(usedClassic.nonEmptyDataBlocks, 1);

      final protectedClassic = NfcTagAdvisor.analyzeContent(
        NfcSessionResult(
          tag: classicTag,
          memory: NfcMemoryDump(
            totalSectors: 1,
            sectors: [
              NfcMemorySector(
                index: 0,
                status: NfcSectorStatus.authenticationFailed,
                blocks: [],
              ),
            ],
          ),
        ),
      );
      expect(protectedClassic.state, NfcCardDataState.protectedOrPartial);
      expect(protectedClassic.protectedSectors, 1);

      final blankNdef = NfcTagAdvisor.analyzeContent(
        NfcSessionResult(
          tag: const NfcTagInfo(
            type: 'MIFARE Ultralight',
            technologies: ['Ndef'],
            ndefAvailable: true,
            ndefWritable: true,
          ),
        ),
      );
      expect(blankNdef.state, NfcCardDataState.blank);
      expect(blankNdef.label, 'Blank NDEF tag (0 records)');
    });
  });

  group('NfcService NDEF format & post-write verification', () {
    test(
      'auto-formats NdefFormatable tag when formatIfNeeded is true',
      () async {
        final manager = MockNfcAdapter();
        final formatable = _FakeFormatable();
        final service = NfcService(
          manager: manager,
          inspectTag: (_) => NfcTagSnapshot(
            info: const NfcTagInfo(
              type: 'NFC-A (ISO 14443A)',
              uid: '04:11:22:33',
              technologies: ['NfcA', 'NdefFormatable'],
              ndefAvailable: false,
              ndefFormatable: true,
            ),
            ndefFormatable: formatable,
          ),
        );
        final msg = NdefMessage(records: [NdefRecordFactory.text('Card #1')]);
        final future = service.session(write: msg, formatIfNeeded: true);
        await manager.started.future;
        manager.discovered!(const NfcTag(data: {}));
        final result = await future;

        expect(result.written, isTrue);
        expect(result.formatted, isTrue);
        expect(formatable.formattedMessage, isNotNull);
      },
    );

    for (final scenario in [
      'match',
      'mismatch',
      'read error',
      'timeout',
      'over capacity',
    ]) {
      test('reports NDEF write outcome for $scenario', () async {
        final manager = MockNfcAdapter();
        final ndef = _FakeNdef(
          corruptReadBack: scenario == 'mismatch',
          stallReadBack: scenario == 'timeout',
          failReadBack: scenario == 'read error',
        );
        final service = NfcService(
          manager: manager,
          timeout: scenario == 'timeout'
              ? const Duration(milliseconds: 25)
              : const Duration(seconds: 30),
          inspectTag: (_) => NfcTagSnapshot(
            info: const NfcTagInfo(
              type: 'MIFARE Ultralight',
              technologies: ['Ndef'],
              ndefAvailable: true,
            ),
            ndef: ndef,
          ),
        );
        final overCapacity = scenario == 'over capacity';
        final msg = NdefMessage(
          records: [
            NdefRecordFactory.text(overCapacity ? 'A' * 504 : 'Verified!'),
          ],
        );
        final pending = service.session(write: msg, verifyAfterWrite: true);
        final checked = overCapacity
            ? expectLater(
                pending,
                throwsA(
                  isA<NfcReadException>().having(
                    (error) => error.toString(),
                    'message',
                    contains(
                      'needs ${msg.byteLength} bytes. This tag can hold 504 bytes.',
                    ),
                  ),
                ),
              )
            : null;
        await manager.started.future;
        manager.discovered!(const NfcTag(data: {}));

        if (checked != null) {
          await checked;
          expect(ndef.writes, 0);
          return;
        }
        final result = await pending;
        expect(result.written, isTrue);
        expect(result.verified, scenario == 'match');
        expect(
          result.notice,
          scenario == 'match' ? isNull : contains('scan it again'),
        );
        expect(ndef.writes, 1);
      });
    }
  });

  group('MIFARE Classic per-sector keys & safe data-block writes', () {
    test('reads multi-sector card with per-sector key profile', () async {
      final tag = _InMemoryClassicTag(
        expectedSectorKeys: {1: 'A0A1A2A3A4A5', 2: 'D3F7D3F7D3F7'},
      );
      final profile = MifareKeyProfile(
        id: 'p1',
        name: 'Building A',
        sectorKeys: const [
          MifareSectorKeyEntry(sector: 1, keyHex: 'A0A1A2A3A4A5'),
          MifareSectorKeyEntry(
            sector: 2,
            keyHex: 'D3F7D3F7D3F7',
            keyType: MifareKeyType.b,
          ),
        ],
      );
      final dump = await readMifareMemory(
        tag,
        profile.toReadRequest(),
        cancelled: () => false,
      );
      expect(dump.sectorsRead, 16);
    });

    test('automatic session reads NDEF-formatted Classic 1K using MAD/NFC Forum keys', () async {
      final manager = MockNfcAdapter();
      final ndefClassic = _InMemoryClassicTag(
        expectedSectorKeys: {
          0: 'A0A1A2A3A4A5',
          for (var s = 1; s < 16; s++) s: 'D3F7D3F7D3F7',
        },
      );
      final ndef = _FakeNdef()
        ..message = NdefMessage(records: [NdefRecordFactory.text('Hai')]);
      final service = NfcService(
        manager: manager,
        inspectTag: (_) => NfcTagSnapshot(
          info: const NfcTagInfo(
            type: 'MIFARE Classic 1K',
            uid: '02:00:00:00',
            technologies: ['MifareClassic', 'NfcA', 'Ndef'],
            ndefAvailable: true,
            ndefWritable: true,
            ndefCapacity: 716,
            sectorCount: 16,
            blockCount: 64,
            memoryBytes: 1024,
          ),
          ndef: ndef,
          mifare: ndefClassic,
        ),
      );
      final future = service.session();
      await manager.started.future;
      manager.discovered!(const NfcTag(data: {}));
      final result = await future;

      expect(result.records.single.text, 'Hai');
      expect(result.memory, isNotNull);
      expect(result.memory!.sectorsRead, 16);
      expect(result.memory!.blocksRead, 64);
      expect(result.notice, isNull);
    });

    test('CUID service writes and verifies block 0', () async {
      final manager = MockNfcAdapter();
      final tag = _InMemoryClassicTag();
      final service = NfcService(
        manager: manager,
        inspectTag: (_) => NfcTagSnapshot(
          info: const NfcTagInfo(
            type: 'MIFARE Classic',
            technologies: ['MifareClassic'],
            ndefAvailable: false,
          ),
          mifare: tag,
        ),
      );
      final bytes = Uint8List.fromList(List.generate(16, (i) => i));
      final future = service.writeCuidBlock0(
        bytes,
        keys: MifareReadRequest.factoryDefault(),
      );
      await manager.started.future;
      manager.discovered!(const NfcTag(data: {}));
      final result = await future;
      expect(result.written, isTrue);
      expect(result.verified, isTrue);
      expect(tag.memory[0], bytes);
    });

    NfcSessionResult cuidScan({
      bool read = true,
      String? uid = '00:01:02:03',
    }) => NfcSessionResult(
      tag: NfcTagInfo(
        type: 'MIFARE Classic',
        uid: uid,
        technologies: const ['MifareClassic'],
        ndefAvailable: false,
      ),
      memory: NfcMemoryDump(
        totalSectors: 16,
        sectors: [
          NfcMemorySector(
            index: 0,
            status: read ? NfcSectorStatus.read : NfcSectorStatus.partial,
            blocks: [
              read
                  ? NfcMemoryBlock(0, List.generate(16, (i) => i))
                  : const NfcMemoryBlock.unread(0),
            ],
          ),
        ],
      ),
    );

    testWidgets(
      'CUID editor starts with read action when no complete block exists',
      (tester) async {
        await tester.pumpWidget(
          ProviderScope(
            child: MaterialApp(
              home: NfcCuidScreen(sourceScan: cuidScan(read: false)),
            ),
          ),
        );
        expect(find.text('Read card'), findsOneWidget);
        expect(find.byKey(const ValueKey('cuid-uid')), findsNothing);
        expect(find.text('Scan target card'), findsNothing);
        expect(
          find.byKey(const ValueKey('cuid-key')).hitTestable(),
          findsNothing,
        );
      },
    );

    testWidgets('CUID editor prefills UID and keeps key settings collapsed', (
      tester,
    ) async {
      final profile = MifareKeyProfile(
        id: 'test',
        name: 'Test',
        sectorKeys: [
          const MifareSectorKeyEntry(
            sector: 0,
            keyHex: 'AABBCCDDEEFF',
            keyType: MifareKeyType.b,
          ),
        ],
      );
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: NfcCuidScreen(sourceScan: cuidScan(), keyProfile: profile),
          ),
        ),
      );
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('cuid-uid')),
        150,
        scrollable: find.byType(Scrollable).first,
      );
      expect(
        tester
            .widget<TextField>(find.byKey(const ValueKey('cuid-uid')))
            .controller!
            .text,
        '00 01 02 03',
      );
      expect(find.byKey(const ValueKey('cuid-block')), findsNothing);
      await tester.ensureVisible(find.text('Card connection'));
      await tester.tap(find.text('Card connection'));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<TextField>(find.byKey(const ValueKey('cuid-key')))
            .controller!
            .text,
        'AABBCCDDEEFF',
      );
      expect(
        tester
            .widget<SegmentedButton<MifareKeyType>>(
              find.byType(SegmentedButton<MifareKeyType>),
            )
            .selected,
        {MifareKeyType.b},
      );
    });

    testWidgets('CUID UID editing updates BCC and preserves remaining bytes', (
      tester,
    ) async {
      final manager = MockNfcAdapter();
      final tag = _InMemoryClassicTag();
      String? detectedUid;
      void discover(String uid) {
        detectedUid = uid;
        manager.discovered!(const NfcTag(data: {}));
      }

      final service = NfcService(
        manager: manager,
        inspectTag: (_) => NfcTagSnapshot(
          info: cuidScan(uid: detectedUid).tag,
          mifare: tag,
        ),
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [nfcProvider.overrideWithValue(service)],
          child: MaterialApp(home: NfcCuidScreen(sourceScan: cuidScan())),
        ),
      );
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('cuid-uid')),
        150,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.enterText(
        find.byKey(const ValueKey('cuid-uid')),
        '11 22 33 44',
      );
      await tester.scrollUntilVisible(
        find.text('Scan target card'),
        150,
        scrollable: find.byType(Scrollable).first,
      );
      Future<void> scanTarget(String uid) async {
        await tester.ensureVisible(find.text('Scan target card'));
        await tester.tap(find.text('Scan target card'));
        await tester.pump();
        discover(uid);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
      }

      await scanTarget('00:01:02:03');
      expect(
        find.textContaining('target UID matches the source UID'),
        findsOneWidget,
      );
      expect(tag.writtenBlocks, isEmpty);

      await scanTarget('AA:BB:CC:DD');
      expect(
        find.text('Target UID before writing: AA:BB:CC:DD'),
        findsOneWidget,
      );
      expect(tag.writtenBlocks, isEmpty);
      await tester.tap(find.widgetWithText(TextButton, 'Cancel').last);
      await tester.pumpAndSettle();
      expect(tag.writtenBlocks, isEmpty);

      await scanTarget('AA:BB:CC:DD');
      await tester.tap(find.text('Confirm write'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      discover('11:22:33:44');
      await tester.pumpAndSettle();
      expect(
        find.textContaining('does not match the confirmed target UID'),
        findsOneWidget,
      );
      expect(tag.writtenBlocks, isEmpty);

      await scanTarget('AA:BB:CC:DD');
      await tester.tap(find.text('Confirm write'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      discover('AA:BB:CC:DD');
      await tester.pumpAndSettle();
      expect(tag.memory[0], [
        0x11,
        0x22,
        0x33,
        0x44,
        0x44,
        ...List.generate(11, (i) => i + 5),
      ]);
      await tester.scrollUntilVisible(
        find.textContaining('Card written and verified'),
        150,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.textContaining('Card written and verified'), findsOneWidget);
    });

    testWidgets('CUID read action fills UID on a mobile viewport', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final manager = MockNfcAdapter();
      final tag = _InMemoryClassicTag();
      tag.memory[0] = Uint8List.fromList(List.generate(16, (i) => i));
      final service = NfcService(
        manager: manager,
        inspectTag: (_) => NfcTagSnapshot(info: cuidScan().tag, mifare: tag),
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [nfcProvider.overrideWithValue(service)],
          child: const MaterialApp(home: NfcCuidScreen()),
        ),
      );
      await tester.tap(find.text('Read card'));
      await tester.pump();
      await manager.started.future;
      manager.discovered!(const NfcTag(data: {}));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('cuid-uid')),
        150,
        scrollable: find.byType(Scrollable).first,
      );
      expect(
        tester
            .widget<TextField>(find.byKey(const ValueKey('cuid-uid')))
            .controller!
            .text,
        '00 01 02 03',
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('CUID editor disables writing for invalid UID', (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(home: NfcCuidScreen(sourceScan: cuidScan())),
        ),
      );
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('cuid-uid')),
        150,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.enterText(find.byKey(const ValueKey('cuid-uid')), 'GG');
      await tester.pumpAndSettle();
      expect(find.textContaining('Enter 8 HEX characters'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Scan target card'),
        150,
        scrollable: find.byType(Scrollable).first,
      );
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Scan target card'),
            )
            .onPressed,
        isNull,
      );
    });

    testWidgets(
      'CUID unknown layout uses raw editor and rejects empty bytes without hiding editor',
      (tester) async {
        await tester.pumpWidget(
          ProviderScope(
            child: MaterialApp(
              home: NfcCuidScreen(sourceScan: cuidScan(uid: null)),
            ),
          ),
        );
        await tester.scrollUntilVisible(
          find.byKey(const ValueKey('cuid-block')),
          150,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.byKey(const ValueKey('cuid-uid')), findsNothing);
        await tester.enterText(find.byKey(const ValueKey('cuid-block')), '');
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('cuid-block')), findsOneWidget);
        expect(find.text('Enter exactly 16 HEX bytes.'), findsOneWidget);
      },
    );

    test('explicit CUID write preserves all 16 supplied bytes', () async {
      final tag = _InMemoryClassicTag();
      final payload = Uint8List.fromList(List.generate(16, (i) => 255 - i));
      expect(
        await writeMifareDataBlocks(
          tag,
          MifareReadRequest.factoryDefault(),
          {0: payload},
          cancelled: () => false,
          allowManufacturerBlock: true,
        ),
        1,
      );
      expect(tag.memory[0], payload);
      expect(tag.writtenBlocks, {0});
    });

    test('CUID opt-in still rejects trailers, invalid length, wrong key and cancellation', () async {
      for (final block in [3, 7, 127, 143]) {
        final tag = _InMemoryClassicTag();
        await expectLater(
          writeMifareDataBlocks(
            tag,
            MifareReadRequest.factoryDefault(),
            {block: Uint8List(16)},
            cancelled: () => false,
            allowManufacturerBlock: true,
          ),
          throwsA(isA<NfcReadException>()),
        );
        expect(tag.writtenBlocks, isEmpty);
      }
      for (final scenario in ['length', 'key', 'cancel']) {
        final tag = _InMemoryClassicTag();
        await expectLater(
          writeMifareDataBlocks(
            tag,
            MifareReadRequest.fromHex(
              scenario == 'key' ? '000000000000' : 'FFFFFFFFFFFF',
            ),
            {0: Uint8List(scenario == 'length' ? 15 : 16)},
            cancelled: () => scenario == 'cancel',
            allowManufacturerBlock: true,
          ),
          throwsA(isA<NfcReadException>()),
        );
        expect(tag.writtenBlocks, isEmpty);
      }
    });

    test(
      'writes and verifies data blocks while blocking trailers and block 0',
      () async {
        final tag = _InMemoryClassicTag();
        final payload = Uint8List.fromList(List.generate(16, (i) => i + 10));

        final count = await writeMifareDataBlocks(
          tag,
          MifareReadRequest.factoryDefault(),
          {4: payload},
          cancelled: () => false,
        );
        expect(count, 1);
        expect(tag.writtenBlocks, {4});
        expect(tag.memory[4], payload);

        await expectLater(
          writeMifareDataBlocks(
            tag,
            MifareReadRequest.factoryDefault(),
            {0: payload},
            cancelled: () => false,
          ),
          throwsA(isA<NfcReadException>()),
        );
        await expectLater(
          writeMifareDataBlocks(
            tag,
            MifareReadRequest.factoryDefault(),
            {7: payload}, // Sector 1 trailer
            cancelled: () => false,
          ),
          throwsA(isA<NfcReadException>()),
        );
      },
    );
  });

  group('Ultralight / NTAG user pages', () {
    test(
      'reads and writes user pages >= 4 and blocks reserved pages 0..3',
      () async {
        final tag = _InMemoryUltralight();
        final read = await readUltralightUserPages(
          tag,
          startPage: 4,
          pageCount: 4,
          cancelled: () => false,
        );
        expect(read.keys, [4, 5, 6, 7]);

        final written = await writeUltralightUserPages(
          tag,
          {
            4: Uint8List.fromList([0xAA, 0xBB, 0xCC, 0xDD]),
          },
          cancelled: () => false,
        );
        expect(written, 1);
        expect(tag.pages[4], [0xAA, 0xBB, 0xCC, 0xDD]);

        await expectLater(
          writeUltralightUserPages(
            tag,
            {
              2: Uint8List.fromList([1, 2, 3, 4]),
            },
            cancelled: () => false,
          ),
          throwsA(isA<NfcReadException>()),
        );
      },
    );
  });

  group('MifareKeyProfileStore & NfcHistory service metadata', () {
    test('saves, lists, and removes encrypted key profiles', () async {
      final store = MifareKeyProfileStore(storage: _FakeSecureStorage());
      final saved = await store.save(
        name: 'Office Gate',
        defaultKeyHex: 'FFFFFFFFFFFF',
        sectorKeys: const [
          MifareSectorKeyEntry(sector: 3, keyHex: '112233445566'),
        ],
      );
      final list = await store.list();
      expect(list, hasLength(1));
      expect(list.first.name, 'Office Gate');
      expect(list.first.sectorKeys.single.sector, 3);

      await store.remove(saved.id);
      expect(await store.list(), isEmpty);
    });

    test(
      'persists category, customerName, and copiesMade in NfcHistoryRepository',
      () async {
        final dir = Directory.systemTemp.createTempSync('nodelink_svc_hist_');
        final repo = NfcHistoryRepository(directory: () async => dir);
        addTearDown(() async {
          await repo.close();
          if (dir.existsSync()) dir.deleteSync(recursive: true);
        });
        final scan = NfcSessionResult(
          tag: const NfcTagInfo(
            type: 'MIFARE Ultralight',
            uid: '04:99:88:77',
            technologies: ['Ndef'],
            ndefAvailable: true,
          ),
          records: [NdefCodec.inspect(NdefRecordFactory.text('Room 302'))],
        );
        final added = await repo.add(
          scan,
          name: 'Apartment Key',
          origin: NfcHistoryOrigin.scan,
          category: NfcCardCategory.elevator,
          customerName: 'Nguyen Van A',
        );
        await repo.incrementCopies(added.id, delta: 3);

        final loaded = (await repo.list()).single;
        expect(loaded.category, NfcCardCategory.elevator);
        expect(loaded.customerName, 'Nguyen Van A');
        expect(loaded.copiesMade, 3);
      },
    );
  });

  group('NfcCloneScreen UI', () {
    testWidgets('copies NDEF card and displays verified copy log', (
      tester,
    ) async {
      final sourceScan = NfcSessionResult(
        tag: const NfcTagInfo(
          type: 'MIFARE Ultralight',
          uid: '04:01:02:03',
          technologies: ['NfcA', 'MifareUltralight', 'Ndef'],
          ndefAvailable: true,
          ndefWritable: true,
          ndefCapacity: 504,
        ),
        records: [NdefCodec.inspect(NdefRecordFactory.text('VIP Member'))],
      );

      final manager = MockNfcAdapter();
      final targetNdef = _FakeNdef();
      final service = NfcService(
        manager: manager,
        inspectTag: (_) => NfcTagSnapshot(
          info: const NfcTagInfo(
            type: 'MIFARE Ultralight',
            uid: '04:DE:AD:BE',
            technologies: ['NfcA', 'MifareUltralight', 'Ndef'],
            ndefAvailable: true,
            ndefWritable: true,
            ndefCapacity: 504,
          ),
          ndef: targetNdef,
        ),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [nfcProvider.overrideWithValue(service)],
          child: MaterialApp(
            home: NfcCloneScreen(
              sourceScan: sourceScan,
              sourceLabel: 'VIP Card',
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.text('Copy to blank card'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(find.text('Copy to blank card'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Copy to blank card'));
      await tester.pump();
      await tester.pump();
      expect(manager.started.isCompleted, isTrue);
      manager.discovered!(const NfcTag(data: {}));
      await tester.pumpAndSettle();

      expect(targetNdef.writes, 1);
      await tester.scrollUntilVisible(
        find.textContaining('Written & verified'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.textContaining('Written & verified'), findsOneWidget);
    });

    testWidgets(
      'batch copy pauses after card 1, rejects same UID on card 2, and completes on a new blank',
      (tester) async {
        final manager = MockNfcAdapter();
        final targetNdef = _FakeNdef();
        var currentUid = '04:DE:AD:01';
        final sourceScan = NfcSessionResult(
          tag: const NfcTagInfo(
            type: 'MIFARE Ultralight',
            uid: '04:01:02:03',
            technologies: ['NfcA', 'Ndef'],
            ndefAvailable: true,
            ndefWritable: true,
            ndefCapacity: 504,
          ),
          records: [NdefCodec.inspect(NdefRecordFactory.text('VIP'))],
        );
        final service = NfcService(
          manager: manager,
          inspectTag: (_) => NfcTagSnapshot(
            info: NfcTagInfo(
              type: 'MIFARE Ultralight',
              uid: currentUid,
              technologies: const ['NfcA', 'Ndef'],
              ndefAvailable: true,
              ndefWritable: true,
              ndefCapacity: 504,
            ),
            ndef: targetNdef,
          ),
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [nfcProvider.overrideWithValue(service)],
            child: MaterialApp(
              home: NfcCloneScreen(
                sourceScan: sourceScan,
                sourceLabel: 'VIP Card',
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Select 2 copies
        await tester.scrollUntilVisible(
          find.widgetWithText(ChoiceChip, '2×'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(find.widgetWithText(ChoiceChip, '2×'));
        await tester.pumpAndSettle();

        await tester.scrollUntilVisible(
          find.text('Start batch copy (2 cards)'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(find.text('Start batch copy (2 cards)'));
        await tester.pump();
        await tester.pump();

        // Complete card 1
        manager.discovered!(const NfcTag(data: {}));
        await tester.pumpAndSettle();

        // Must pause at 1 write and show Next card (2 / 2)
        expect(targetNdef.writes, 1);
        expect(find.text('Next card (2 / 2)'), findsOneWidget);
        expect(find.text('Finish'), findsOneWidget);

        // Tap Next card (2 / 2) but accidentally tap the SAME card UID -> rejected!
        await tester.ensureVisible(find.text('Next card (2 / 2)'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Next card (2 / 2)'));
        await tester.pump();
        await tester.pump();
        manager.discovered!(const NfcTag(data: {}));
        await tester.pumpAndSettle();

        expect(targetNdef.writes, 1);
        expect(find.textContaining('Same card (04:DE:AD:01)'), findsWidgets);

        // Now switch to a different blank card UID and tap Next card (2 / 2)
        currentUid = '04:DE:AD:02';
        await tester.ensureVisible(find.text('Next card (2 / 2)'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Next card (2 / 2)'));
        await tester.pump();
        await tester.pump();
        manager.discovered!(const NfcTag(data: {}));
        await tester.pumpAndSettle();

        expect(targetNdef.writes, 2);
        expect(find.text('Completed 2 of 2 copies.'), findsOneWidget);
      },
    );

    testWidgets(
      'clones MIFARE Classic 13.56 MHz data blocks after owner consent and auto-clears dump',
      (tester) async {
        final classicDump = NfcMemoryDump(
          totalSectors: 16,
          sectors: [
            NfcMemorySector(
              index: 0,
              status: NfcSectorStatus.read,
              blocks: [
                NfcMemoryBlock(0, List.filled(16, 0x01)), // protected block 0
                NfcMemoryBlock(1, List.filled(16, 0x11)), // writable
                NfcMemoryBlock(2, List.filled(16, 0x22)), // writable
                NfcMemoryBlock(3, List.filled(16, 0xFF)), // protected trailer
              ],
            ),
          ],
        );
        final sourceScan = NfcSessionResult(
          tag: const NfcTagInfo(
            type: 'MIFARE Classic 1K',
            uid: 'AA:BB:CC:DD',
            technologies: ['NfcA', 'MifareClassic'],
            ndefAvailable: false,
            classicMemoryAvailable: true,
            memoryBytes: 1024,
            sectorCount: 16,
            blockCount: 64,
          ),
          memory: classicDump,
        );

        final manager = MockNfcAdapter();
        final targetClassic = _InMemoryClassicTag();
        final service = NfcService(
          manager: manager,
          inspectTag: (_) => NfcTagSnapshot(
            info: const NfcTagInfo(
              type: 'MIFARE Classic 1K',
              uid: '11:22:33:44',
              technologies: ['NfcA', 'MifareClassic'],
              ndefAvailable: false,
              classicMemoryAvailable: true,
            ),
            mifare: targetClassic,
          ),
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [nfcProvider.overrideWithValue(service)],
            child: MaterialApp(
              home: NfcCloneScreen(
                sourceScan: sourceScan,
                sourceLabel: 'Elevator Card',
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Copy button is disabled until owner authorization is confirmed.
        await tester.scrollUntilVisible(
          find.text('Copy Classic blocks'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        final copyButton = find.widgetWithText(
          FilledButton,
          'Copy Classic blocks',
        );
        expect(tester.widget<FilledButton>(copyButton).onPressed, isNull);

        await tester.scrollUntilVisible(
          find.text('Customer confirmed ownership / authorization'),
          -200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.ensureVisible(
          find.text('Customer confirmed ownership / authorization'),
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.text('Customer confirmed ownership / authorization'),
        );
        await tester.pumpAndSettle();

        await tester.scrollUntilVisible(
          find.text('Copy Classic blocks'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.ensureVisible(copyButton);
        await tester.pumpAndSettle();
        await tester.tap(copyButton);
        await tester.pump();
        await tester.pump();
        expect(manager.started.isCompleted, isTrue);
        manager.discovered!(const NfcTag(data: {}));
        await tester.pumpAndSettle();

        expect(targetClassic.writtenBlocks, {1, 2});
        expect(targetClassic.writtenBlocks.contains(0), isFalse);
        expect(targetClassic.writtenBlocks.contains(3), isFalse);
        await tester.scrollUntilVisible(
          find.textContaining('2 blocks written & verified'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        expect(
          find.textContaining('2 blocks written & verified'),
          findsOneWidget,
        );
        expect(
          find.textContaining('Source dump cleared from memory'),
          findsOneWidget,
        );
      },
    );
  });

  group(
    'Business Card+ bundle, Ultralight session & History backup restore',
    () {
      test(
        'businessCardBundle builds multi-record vCard + URL NDEF message',
        () {
          final msg = NdefRecordFactory.businessCardBundle(
            name: 'Tran Hai',
            organization: 'NodeLink Studio',
            title: 'Founder',
            phone: '+84901234567',
            email: 'hai@example.com',
            websiteUrl: 'https://zalo.me/0901234567',
          );
          expect(msg.records, hasLength(2));
          final vcardText = NdefCodec.inspect(msg.records.first).text!;
          expect(vcardText, contains('FN:Tran Hai'));
          expect(vcardText, contains('ORG:NodeLink Studio'));
          expect(vcardText, contains('TITLE:Founder'));
          expect(vcardText, contains('URL:https://zalo.me/0901234567'));
          final urlText = NdefCodec.inspect(msg.records.last).text!;
          expect(urlText, 'https://zalo.me/0901234567');
        },
      );

      test(
        'NfcService readUltralight and writeUltralight round-trip pages',
        () async {
          final manager1 = MockNfcAdapter();
          final tag = _InMemoryUltralight();
          final readService = NfcService(
            manager: manager1,
            inspectTag: (_) => NfcTagSnapshot(
              info: const NfcTagInfo(
                type: 'MIFARE Ultralight',
                uid: '04:01:02:03',
                technologies: ['MifareUltralight'],
                ndefAvailable: false,
              ),
              ultralight: tag,
            ),
          );
          final readFuture = readService.readUltralight(
            startPage: 4,
            pageCount: 4,
          );
          await manager1.started.future;
          manager1.discovered!(const NfcTag(data: {}));
          final readRes = await readFuture;
          expect(readRes.pages.keys, [4, 5, 6, 7]);

          final manager2 = MockNfcAdapter();
          final writeService = NfcService(
            manager: manager2,
            inspectTag: (_) => NfcTagSnapshot(
              info: const NfcTagInfo(
                type: 'MIFARE Ultralight',
                uid: '04:01:02:03',
                technologies: ['MifareUltralight'],
                ndefAvailable: false,
              ),
              ultralight: tag,
            ),
          );
          final writeFuture = writeService.writeUltralight({
            4: Uint8List.fromList([0x12, 0x34, 0x56, 0x78]),
          });
          await manager2.started.future;
          manager2.discovered!(const NfcTag(data: {}));
          final writeRes = await writeFuture;
          expect(writeRes.written, isTrue);
          expect(writeRes.verified, isTrue);
          expect(tag.pages[4], [0x12, 0x34, 0x56, 0x78]);
        },
      );

      test(
        'NfcHistoryRepository exports and restores backup JSON safely',
        () async {
          final dir1 = Directory.systemTemp.createTempSync('nodelink_bkp_src_');
          final dir2 = Directory.systemTemp.createTempSync('nodelink_bkp_dst_');
          final src = NfcHistoryRepository(directory: () async => dir1);
          final dst = NfcHistoryRepository(directory: () async => dir2);
          addTearDown(() async {
            await src.close();
            await dst.close();
            if (dir1.existsSync()) dir1.deleteSync(recursive: true);
            if (dir2.existsSync()) dir2.deleteSync(recursive: true);
          });
          final scan = NfcSessionResult(
            tag: const NfcTagInfo(
              type: 'MIFARE Ultralight',
              uid: '04:55:66:77',
              technologies: ['Ndef'],
              ndefAvailable: true,
            ),
            records: [
              NdefCodec.inspect(NdefRecordFactory.text('Business Card')),
            ],
          );
          await src.add(
            scan,
            name: 'Client Card',
            origin: NfcHistoryOrigin.scan,
            category: NfcCardCategory.businessCard,
            customerName: 'Le Minh',
          );
          final backupJson = await src.exportBackupJson();

          final restored = await dst.importBackupJson(backupJson);
          expect(restored, 1);
          final entries = await dst.list();
          expect(entries, hasLength(1));
          expect(entries.single.category, NfcCardCategory.businessCard);
          expect(entries.single.customerName, 'Le Minh');

          // Re-importing the same backup deduplicates without duplicating entries.
          expect(await dst.importBackupJson(backupJson), 0);
          expect(await dst.list(), hasLength(1));

          // Invalid backup fails without touching existing data.
          await expectLater(
            dst.importBackupJson('{"version":999}'),
            throwsFormatException,
          );
          expect(await dst.list(), hasLength(1));
        },
      );

      test(
        'resetMifareClassicToBlank clears all data blocks, restores factory trailers, and never touches Block 0',
        () async {
          final tag = _InMemoryClassicTag();
          tag.memory[0] = Uint8List.fromList(List.filled(16, 0xAA));
          tag.memory[1] = Uint8List.fromList(List.filled(16, 0x42));
          tag.memory[4] = Uint8List.fromList(List.filled(16, 0x99));

          final result = await resetMifareClassicToBlank(
            tag,
            cancelled: () => false,
          );

          expect(result.sectorsReset, 16);
          expect(result.totalSectors, 16);
          expect(result.blocksCleared, 47);
          expect(tag.writtenBlocks.contains(0), isFalse);
          expect(tag.memory[0], List.filled(16, 0xAA));
          expect(tag.memory[1], List.filled(16, 0x00));
          expect(tag.memory[4], List.filled(16, 0x00));
          expect(tag.memory[3], mifareFactoryTransportTrailer);
          expect(tag.memory[63], mifareFactoryTransportTrailer);
        },
      );

      test(
        'eraseNdefTag writes an empty NDEF record on writable tags and rejects read-only tags',
        () async {
          final manager = MockNfcAdapter();
          final writableNdef = _FakeNdef()
            ..message = NdefMessage(
              records: [NdefRecordFactory.text('Old card')],
            );
          final service = NfcService(
            manager: manager,
            inspectTag: (_) => NfcTagSnapshot(
              info: const NfcTagInfo(
                type: 'MIFARE Ultralight',
                uid: '04:11:22:33',
                technologies: ['NfcA', 'Ndef'],
                ndefAvailable: true,
                ndefWritable: true,
              ),
              ndef: writableNdef,
            ),
          );

          final future = service.eraseNdefTag();
          await manager.started.future;
          manager.discovered!(const NfcTag(data: {}));
          final result = await future;

          expect(result.written, isTrue);
          expect(writableNdef.message?.records, hasLength(1));
          expect(
            writableNdef.message?.records.single.typeNameFormat,
            TypeNameFormat.empty,
          );

          // Scanning an erased tag containing only an empty record reports blank.
          final analyzed = NfcTagAdvisor.analyzeContent(
            NfcSessionResult(
              tag: result.tag,
              records: [
                NdefCodec.inspect(writableNdef.message!.records.single),
              ],
            ),
          );
          expect(analyzed.state, NfcCardDataState.blank);
          expect(analyzed.label, 'Blank NDEF tag (0 records)');

          // Read-only NDEF tag is rejected cleanly.
          final roManager = MockNfcAdapter();
          final roService = NfcService(
            manager: roManager,
            inspectTag: (_) => NfcTagSnapshot(
              info: const NfcTagInfo(
                type: 'MIFARE Ultralight',
                uid: '04:44:55:66',
                technologies: ['NfcA', 'Ndef'],
                ndefAvailable: true,
                ndefWritable: false,
              ),
              ndef: _FakeNdef(isWritable: false),
            ),
          );
          final roFuture = roService.eraseNdefTag();
          final checked = expectLater(
            roFuture,
            throwsA(isA<NfcReadException>()),
          );
          await roManager.started.future;
          roManager.discovered!(const NfcTag(data: {}));
          await checked;
        },
      );

      test(
        'clearCardToBlank auto-detects MIFARE Classic reset vs NDEF tag clear',
        () async {
          // 1. MIFARE Classic card -> full factory reset
          final classicManager = MockNfcAdapter();
          final classicTag = _InMemoryClassicTag();
          classicTag.memory[1] = Uint8List.fromList(List.filled(16, 0x55));
          final classicService = NfcService(
            manager: classicManager,
            inspectTag: (_) => NfcTagSnapshot(
              info: const NfcTagInfo(
                type: 'MIFARE Classic 1K',
                uid: '01:02:03:04',
                technologies: ['MifareClassic', 'NfcA'],
                ndefAvailable: false,
              ),
              mifare: classicTag,
            ),
          );
          final classicFuture = classicService.clearCardToBlank();
          await classicManager.started.future;
          classicManager.discovered!(const NfcTag(data: {}));
          final classicRes = await classicFuture;
          expect(classicRes.written, isTrue);
          expect(classicRes.notice, contains('MIFARE Classic reset'));
          expect(classicTag.memory[1], List.filled(16, 0x00));
          expect(classicTag.memory[3], mifareFactoryTransportTrailer);

          // 2. Smart NTAG/NDEF tag -> empty NDEF record
          final ndefManager = MockNfcAdapter();
          final ndefTag = _FakeNdef()
            ..message = NdefMessage(
              records: [NdefRecordFactory.text('Old business card')],
            );
          final ndefService = NfcService(
            manager: ndefManager,
            inspectTag: (_) => NfcTagSnapshot(
              info: const NfcTagInfo(
                type: 'MIFARE Ultralight',
                uid: '04:AA:BB:CC',
                technologies: ['NfcA', 'Ndef'],
                ndefAvailable: true,
                ndefWritable: true,
              ),
              ndef: ndefTag,
            ),
          );
          final ndefFuture = ndefService.clearCardToBlank();
          await ndefManager.started.future;
          ndefManager.discovered!(const NfcTag(data: {}));
          final ndefRes = await ndefFuture;
          expect(ndefRes.written, isTrue);
          expect(ndefRes.notice, contains('Smart tag content cleared'));
          expect(
            ndefTag.message?.records.single.typeNameFormat,
            TypeNameFormat.empty,
          );
        },
      );

      testWidgets(
        'NfcScreen shows Saved in history badge on matching UID and opens Clone tag in 1 tap',
        (tester) async {
          final tempDir = Directory.systemTemp.createTempSync(
            'nodelink_nfc_match_',
          );
          final repo = NfcHistoryRepository(directory: () async => tempDir);
          addTearDown(() {
            if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
          });

          final savedScan = NfcSessionResult(
            tag: const NfcTagInfo(
              type: 'MIFARE Ultralight',
              uid: '04:77:88:99',
              technologies: ['NfcA', 'Ndef'],
              ndefAvailable: true,
              ndefWritable: true,
              ndefCapacity: 504,
            ),
            records: [NdefCodec.inspect(NdefRecordFactory.text('Anh Minh'))],
          );
          await tester.runAsync(() async {
            await repo.add(
              savedScan,
              name: 'VIP Lobby',
              origin: NfcHistoryOrigin.scan,
              category: NfcCardCategory.businessCard,
              customerName: 'Anh Minh',
              customerPhone: '0909888777',
            );
          });

          final manager = MockNfcAdapter();
          final ndef = _FakeNdef()
            ..message = NdefMessage(
              records: [NdefRecordFactory.text('Anh Minh')],
            );
          final service = NfcService(
            manager: manager,
            inspectTag: (_) => NfcTagSnapshot(
              info: savedScan.tag,
              ndef: ndef,
            ),
          );

          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                nfcProvider.overrideWithValue(service),
                nfcHistoryRepositoryProvider.overrideWithValue(repo),
              ],
              child: const MaterialApp(home: NfcScreen()),
            ),
          );
          await tester.pumpAndSettle();

          await tester.tap(find.text('Read NFC • 30 seconds'));
          await tester.pump();
          await tester.pump();
          manager.discovered!(const NfcTag(data: {}));
          for (var attempt = 0; attempt < 30; attempt++) {
            await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 5)),
            );
            await tester.pumpAndSettle();
            if (find.text('Saved in history').evaluate().isNotEmpty) break;
          }

          expect(find.text('Saved in history'), findsOneWidget);
          expect(find.textContaining('VIP Lobby'), findsOneWidget);
          expect(find.textContaining('0909888777'), findsOneWidget);

          await tester.scrollUntilVisible(
            find.text('Clone tag'),
            180,
            scrollable: find.byType(Scrollable).first,
          );
          expect(find.text('Save to history'), findsOneWidget);
          expect(find.text('Clone tag'), findsOneWidget);
          await tester.tap(find.text('Clone tag'));
          await tester.pumpAndSettle();
          expect(find.text('Clone & Batch Copy'), findsOneWidget);

          await tester.runAsync(() => repo.close());
        },
      );
    },
  );
}

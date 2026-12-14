import 'dart:convert';
import 'dart:async';

import 'package:flutter/services.dart';

import 'package:nodelink/core/services/nfc/mifare_memory.dart';
import 'package:nodelink/core/services/nfc/mifare_classic_layout.dart';
import 'package:nodelink/core/services/nfc/nfc_models.dart';
import 'package:nodelink/core/services/nfc/nfc_service.dart';
import 'package:nodelink/core/services/nfc/nfc_tag_inspector.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ndef_record/ndef_record.dart';
import 'package:nfc_manager/nfc_manager.dart';
import 'package:nfc_manager_ndef/nfc_manager_ndef.dart';

import 'support/mock_nfc_manager.dart';

const info = NfcTagInfo(
  type: 'MIFARE Classic 1K',
  uid: '01:02:03:04',
  technologies: ['NfcA', 'MifareClassic'],
  ndefAvailable: false,
  memoryBytes: 1024,
  sectorCount: 16,
  blockCount: 64,
);

class FakeMemoryReader implements MifareMemoryReader {
  @override
  int sectorCount = 16;

  @override
  int blockCount = 64;

  final denied = <int>{};
  int? rejectRepeatedAuthentication;
  final reads = <int>[];
  final authenticated = <int>[];
  final keyTypes = <MifareKeyType>[];
  final usedKeys = <List<int>>[];
  Uint8List? keyReference;
  int? failedBlock;
  Object? blockError;
  Completer<List<int>>? blockGate;
  final blockStarted = Completer<void>();
  void Function(int)? onRead;

  @override
  Future<bool> authenticate(
    int sector,
    Uint8List key,
    MifareKeyType type,
  ) async {
    keyReference = key;
    usedKeys.add(List.of(key));
    final repeated = authenticated.contains(sector);
    authenticated.add(sector);
    keyTypes.add(type);
    return !denied.contains(sector) &&
        !(repeated && rejectRepeatedAuthentication == sector);
  }

  @override
  Future<void> writeBlock(int block, Uint8List data) async {}

  @override
  Future<List<int>> readBlock(int block) async {
    reads.add(block);
    if (!blockStarted.isCompleted) blockStarted.complete();
    if (blockGate != null) return blockGate!.future;
    onRead?.call(block);
    if (failedBlock == block) {
      throw blockError ?? StateError('Native I/O error');
    }
    return List.generate(16, (index) => (block + index) & 0xff);
  }
}

class FakeNdef implements Ndef {
  FakeNdef(this.message);

  final NdefMessage? message;
  int writes = 0;
  NdefMessage? lastWritten;

  @override
  bool isWritable = true;

  @override
  int maxSize = 1024;

  @override
  NdefMessage? get cachedMessage => message;

  @override
  Map<String, dynamic> get additionalData => {};

  @override
  Future<NdefMessage?> read() async => message;

  @override
  Future<void> write({required NdefMessage message}) async {
    writes++;
    lastWritten = message;
  }

  @override
  Future<void> writeLock() async => throw StateError('Never called');
}

void main() {
  test(
    'Known key accepts exactly 6 bytes and rejects the seller 14-hex typo',
    () {
      for (final key in ['', 'F' * 14, '1' * 10, 'Z' * 12]) {
        expect(
          () => MifareReadRequest.fromHex(key),
          throwsA(isA<NfcReadException>()),
        );
      }
      final request = MifareReadRequest.fromHex('01 02 03 04 05 06');
      expect(request.copyKey(), [1, 2, 3, 4, 5, 6]);
      request.clear();
      expect(request.copyKey, throwsA(isA<NfcReadException>()));
    },
  );

  test(
    'S50 1K reads all 16 sectors and 64 blocks with the supplied Key B',
    () async {
      final reader = FakeMemoryReader();
      final request = MifareReadRequest.fromHex(
        '010203040506',
        keyType: MifareKeyType.b,
      );
      final result = await readMifareMemory(
        reader,
        request,
        cancelled: () => false,
      );

      expect(result.sectorsRead, 16);
      expect(result.blocksRead, 64);
      expect(reader.authenticated, List.generate(16, (index) => index));
      expect(reader.reads, List.generate(64, (index) => index));
      expect(reader.keyTypes.every((type) => type == MifareKeyType.b), isTrue);
      expect(reader.keyReference, List.filled(6, 0));
      expect(request.copyKey, throwsA(isA<NfcReadException>()));
    },
  );

  test(
    '4K geometry reads all 256 blocks including the 16-block sectors',
    () async {
      final reader = FakeMemoryReader()
        ..sectorCount = 40
        ..blockCount = 256;
      final result = await readMifareMemory(
        reader,
        MifareReadRequest.fromHex('010203040506'),
        cancelled: () => false,
      );
      expect(result.sectorsRead, 40);
      expect(result.blocksRead, 256);
      expect(reader.reads, List.generate(256, (index) => index));
      expect(result.sectors[32].blocks.first.index, 128);
      expect(result.sectors[32].blocks.length, 16);
    },
  );

  test(
    'Denied sectors are skipped without guessing or reporting successful reads',
    () async {
      final reader = FakeMemoryReader()..denied.addAll([2, 13]);
      final result = await readMifareMemory(
        reader,
        MifareReadRequest.fromHex('010203040506'),
        cancelled: () => false,
      );
      expect(result.sectorsRead, 14);
      expect(result.blocksRead, 56);
      expect(result.sectors[2].status, NfcSectorStatus.authenticationFailed);
      expect(result.sectors[2].blocks, isEmpty);
      expect(reader.reads.any((index) => index >= 8 && index <= 11), isFalse);
      expect(reader.authenticated.length, 16);
      expect(result.notice, contains('could not be read'));
    },
  );

  test(
    'Wrong key for every sector returns zero blocks and an actionable notice',
    () async {
      final reader = FakeMemoryReader()
        ..denied.addAll(List.generate(16, (index) => index));
      final result = await readMifareMemory(
        reader,
        MifareReadRequest.fromHex('010203040506'),
        cancelled: () => false,
      );
      expect(result.sectorsRead, 0);
      expect(reader.reads, isEmpty);
      expect(result.notice, contains('No sectors'));
    },
  );

  test(
    'A blocked block does not prevent reading later blocks or sectors',
    () async {
      final reader = FakeMemoryReader()
        ..failedBlock = 2
        ..blockError = PlatformException(code: 'IOException');
      final result = await readMifareMemory(
        reader,
        MifareReadRequest.fromHex('010203040506'),
        cancelled: () => false,
      );
      expect(result.blocksRead, 63);
      expect(result.sectorsRead, 15);
      expect(result.sectors.first.status, NfcSectorStatus.partial);
      expect(result.sectors.first.blocks[2].isRead, isFalse);
      expect(result.sectors.first.blocks[2].bytes, isEmpty);
      expect(reader.reads, List.generate(64, (index) => index));
      expect(reader.authenticated.where((sector) => sector == 0).length, 2);
    },
  );

  test(
    'Native tag loss stops further reads and preserves partial data',
    () async {
      final reader = FakeMemoryReader()
        ..failedBlock = 2
        ..blockError = PlatformException(code: 'TagLostException');
      final result = await readMifareMemory(
        reader,
        MifareReadRequest.fromHex('010203040506'),
        cancelled: () => false,
      );
      expect(result.blocksRead, 2);
      expect(result.sectors.single.status, NfcSectorStatus.interrupted);
      expect(reader.reads, [0, 1, 2]);
    },
  );

  test(
    'I/O failure keeps partial blocks and stops further native reads',
    () async {
      final reader = FakeMemoryReader()..failedBlock = 2;
      final result = await readMifareMemory(
        reader,
        MifareReadRequest.fromHex('010203040506'),
        cancelled: () => false,
      );
      expect(result.blocksRead, 2);
      expect(result.sectorsRead, 0);
      expect(result.sectors.single.status, NfcSectorStatus.interrupted);
      expect(reader.reads, [0, 1, 2]);
      expect(result.notice, contains('interrupted'));
    },
  );

  test('Cancellation stops the read loop and clears key bytes', () async {
    var cancelled = false;
    final reader = FakeMemoryReader()..onRead = (_) => cancelled = true;
    final request = MifareReadRequest.fromHex('010203040506');
    await expectLater(
      readMifareMemory(reader, request, cancelled: () => cancelled),
      throwsA(isA<NfcReadException>()),
    );
    expect(reader.reads, [0]);
    expect(reader.keyReference, List.filled(6, 0));
    expect(request.copyKey, throwsA(isA<NfcReadException>()));
  });

  test(
    'Invalid native geometry fails before native reads and clears the key',
    () async {
      final reader = FakeMemoryReader()..blockCount = 65;
      final request = MifareReadRequest.fromHex('010203040506');
      await expectLater(
        readMifareMemory(reader, request, cancelled: () => false),
        throwsA(isA<NfcReadException>()),
      );
      expect(reader.reads, isEmpty);
      expect(request.copyKey, throwsA(isA<NfcReadException>()));
    },
  );

  test(
    'Default scan automatically reads Classic with exactly the factory key',
    () async {
      final manager = MockNfcAdapter();
      final reader = FakeMemoryReader();
      final service = NfcService(
        manager: manager,
        inspectTag: (_) => NfcTagSnapshot(info: info, mifare: reader),
      );
      final pending = service.session();
      await manager.started.future;
      manager.discovered!(const NfcTag(data: 'test-tag'));
      final result = await pending;
      expect(result.memory!.blocksRead, 64);
      expect(reader.authenticated, List.generate(16, (i) => i));
      expect(reader.usedKeys, everyElement(List.filled(6, 255)));
      expect(reader.keyTypes, everyElement(MifareKeyType.a));
      expect(reader.keyReference, List.filled(6, 0));
      expect(manager.stopped, isTrue);
    },
  );

  test(
    'Automatic Classic read preserves NDEF on the same tag and never writes',
    () async {
      final manager = MockNfcAdapter();
      final reader = FakeMemoryReader();
      final ndef = FakeNdef(
        NdefMessage(
          records: [
            NdefRecord(
              typeNameFormat: TypeNameFormat.wellKnown,
              type: Uint8List.fromList([84]),
              identifier: Uint8List(0),
              payload: Uint8List.fromList([2, 101, 110, 72, 105]),
            ),
          ],
        ),
      );
      final service = NfcService(
        manager: manager,
        inspectTag: (_) =>
            NfcTagSnapshot(info: info, mifare: reader, ndef: ndef),
      );
      final pending = service.session();
      await manager.started.future;
      manager.discovered!(const NfcTag(data: 'test-tag'));
      final result = await pending;
      expect(result.memory!.blocksRead, 64);
      expect(result.records.single.text, 'Hi');
      expect(ndef.writes, 0);
    },
  );

  test('Default authentication rejection retains tag details and explicit unread memory', () async {
    final manager = MockNfcAdapter();
    final reader = FakeMemoryReader()
      ..denied.addAll(List.generate(16, (i) => i));
    final service = NfcService(
      manager: manager,
      inspectTag: (_) => NfcTagSnapshot(info: info, mifare: reader),
    );
    final pending = service.session();
    await manager.started.future;
    manager.discovered!(const NfcTag(data: 'test-tag'));
    final result = await pending;
    expect(result.tag.uid, info.uid);
    expect(result.memory!.blocksRead, 0);
    expect(result.notice, contains('No sectors could be authenticated'));
    expect(reader.usedKeys, everyElement(List.filled(6, 255)));
    expect(reader.reads, isEmpty);
  });

  test('Non-NDEF tag returns real metadata instead of the former unsupported error', () async {
    final manager = MockNfcAdapter();
    final service = NfcService(
      manager: manager,
      inspectTag: (_) => const NfcTagSnapshot(info: info),
    );
    final pending = service.session();
    await manager.started.future;
    manager.discovered!(const NfcTag(data: 'test-tag'));
    final result = await pending;
    expect(result.tag.uid, '01:02:03:04');
    expect(result.tag.memoryBytes, 1024);
    expect(result.tag.ndefAvailable, isFalse);
    expect(result.records, isEmpty);
    expect(result.notice, contains('Tag detected'));
    expect(manager.stopped, isTrue);
  });

  test(
    'Session reads a non-NDEF MIFARE tag before ending the native session',
    () async {
      final manager = MockNfcAdapter();
      final reader = FakeMemoryReader();
      final service = NfcService(
        manager: manager,
        inspectTag: (_) => NfcTagSnapshot(info: info, mifare: reader),
      );
      final pending = service.session(
        mifare: MifareReadRequest.fromHex('010203040506'),
      );
      await manager.started.future;
      reader.onRead = (_) => expect(manager.stopped, isFalse);
      manager.discovered!(const NfcTag(data: 'test-tag'));
      final result = await pending;
      expect(result.memory?.blocksRead, 64);
      expect(manager.stopped, isTrue);
    },
  );

  test('Session cancellation stops further reads after a native call finishes late', () async {
    final manager = MockNfcAdapter();
    final reader = FakeMemoryReader()..blockGate = Completer<List<int>>();
    final service = NfcService(
      manager: manager,
      inspectTag: (_) => NfcTagSnapshot(info: info, mifare: reader),
    );
    final pending = service.session(
      mifare: MifareReadRequest.fromHex('010203040506'),
    );
    final checked = expectLater(pending, throwsA(isA<NfcReadException>()));
    await manager.started.future;
    manager.discovered!(const NfcTag(data: 'test-tag'));
    await reader.blockStarted.future;
    await service.cancel();
    await checked;
    expect(manager.stopped, isTrue);
    reader.blockGate!.complete(List.filled(16, 0));
    await Future<void>.delayed(Duration.zero);
    expect(reader.reads, [0]);
    expect(reader.keyReference, List.filled(6, 0));
  });

  test('Missing Classic hardware support reports metadata without pretending memory was read', () async {
    final manager = MockNfcAdapter();
    final service = NfcService(
      manager: manager,
      inspectTag: (_) => const NfcTagSnapshot(info: info),
    );
    final pending = service.session(
      mifare: MifareReadRequest.fromHex('010203040506'),
    );
    await manager.started.future;
    manager.discovered!(const NfcTag(data: 'test-tag'));
    final result = await pending;
    expect(result.memory, isNull);
    expect(result.tag.uid, info.uid);
    expect(result.notice, contains('unavailable on this phone or tag'));
    expect(manager.stopped, isTrue);
  });

  test('NDEF Text read and writes remain supported', () async {
    final ndef = FakeNdef(
      NdefMessage(
        records: [
          NdefRecord(
            typeNameFormat: TypeNameFormat.wellKnown,
            type: Uint8List.fromList([84]),
            identifier: Uint8List(0),
            payload: Uint8List.fromList([2, 101, 110, 72, 105]),
          ),
        ],
      ),
    );
    const ndefInfo = NfcTagInfo(
      type: 'NDEF tag',
      technologies: ['Ndef'],
      ndefAvailable: true,
    );
    for (final write in [null, '{"value":1}']) {
      final manager = MockNfcAdapter();
      final service = NfcService(
        manager: manager,
        inspectTag: (_) => NfcTagSnapshot(info: ndefInfo, ndef: ndef),
      );
      final pending = service.session(
        write: write == null
            ? null
            : NdefMessage(
                records: [
                  NdefRecord(
                    typeNameFormat: TypeNameFormat.media,
                    type: Uint8List.fromList(utf8.encode('application/json')),
                    identifier: Uint8List(0),
                    payload: Uint8List.fromList(utf8.encode(write)),
                  ),
                ],
              ),
      );
      await manager.started.future;
      manager.discovered!(const NfcTag(data: 'test-tag'));
      final result = await pending;
      expect(result.written, write != null);
      if (write == null) expect(result.records.single.text, 'Hi');
      expect(manager.stopped, isTrue);
    }
    expect(ndef.writes, 1);
  });

  test('Non-NDEF write remains rejected without automatically formatting or writing', () async {
    final manager = MockNfcAdapter();
    final service = NfcService(
      manager: manager,
      inspectTag: (_) => const NfcTagSnapshot(info: info),
    );
    final pending = service.session(
      write: NdefMessage(
        records: [
          NdefRecord(
            typeNameFormat: TypeNameFormat.empty,
            type: Uint8List(0),
            identifier: Uint8List(0),
            payload: Uint8List(0),
          ),
        ],
      ),
    );
    final checked = expectLater(pending, throwsA(isA<NfcReadException>()));
    await manager.started.future;
    manager.discovered!(const NfcTag(data: 'test-tag'));
    await checked;
    expect(manager.stopped, isTrue);
  });
  test(
    'Mixed NDEF records survive unsupported and malformed neighbors',
    () async {
      final manager = MockNfcAdapter();
      NdefRecord text(List<int> payload) => NdefRecord(
        typeNameFormat: TypeNameFormat.wellKnown,
        type: Uint8List.fromList([84]),
        identifier: Uint8List(0),
        payload: Uint8List.fromList(payload),
      );
      final ndef = FakeNdef(
        NdefMessage(
          records: [
            text([0, 65]),
            NdefRecord(
              typeNameFormat: TypeNameFormat.unknown,
              type: Uint8List(0),
              identifier: Uint8List(0),
              payload: Uint8List.fromList([255]),
            ),
            text([63]),
            text([0, 66]),
          ],
        ),
      );
      final service = NfcService(
        manager: manager,
        inspectTag: (_) => NfcTagSnapshot(info: info, ndef: ndef),
      );
      final pending = service.session();
      await manager.started.future;
      manager.discovered!(const NfcTag(data: 'test-tag'));
      final result = await pending;
      expect(result.records.map((record) => record.text), [
        'A',
        null,
        null,
        'B',
      ]);
      expect(result.records[1].payload, [255]);
      expect(result.records[2].payload, [63]);
      expect(manager.stopped, isTrue);
    },
  );

  test(
    'Generic binary writes preserve record order and snapshot caller bytes',
    () async {
      final manager = MockNfcAdapter();
      final ndef = FakeNdef(null);
      final service = NfcService(
        manager: manager,
        inspectTag: (_) => NfcTagSnapshot(info: info, ndef: ndef),
      );
      final bytes = Uint8List.fromList([0, 255, 128]);
      final records = [
        NdefRecord(
          typeNameFormat: TypeNameFormat.media,
          type: Uint8List.fromList(ascii.encode('application/octet-stream')),
          identifier: Uint8List.fromList([9]),
          payload: bytes,
        ),
      ];
      final pending = service.session(write: NdefMessage(records: records));
      bytes[0] = 42;
      records.clear();
      await manager.started.future;
      manager.discovered!(const NfcTag(data: 'test-tag'));
      expect((await pending).written, isTrue);
      expect(ndef.lastWritten!.records.single.payload, [0, 255, 128]);
      expect(ndef.lastWritten!.records.single.identifier, [9]);
      expect(
        ascii.decode(ndef.lastWritten!.records.single.type),
        'application/octet-stream',
      );
    },
  );

  test(
    'Generic writes reject read-only and undersized tags without writing',
    () async {
      for (final readOnly in [true, false]) {
        final manager = MockNfcAdapter();
        final ndef = FakeNdef(null)..isWritable = !readOnly;
        if (!readOnly) ndef.maxSize = 1;
        final service = NfcService(
          manager: manager,
          inspectTag: (_) => NfcTagSnapshot(info: info, ndef: ndef),
        );
        final pending = service.session(
          write: NdefMessage(
            records: [
              NdefRecord(
                typeNameFormat: TypeNameFormat.unknown,
                type: Uint8List(0),
                identifier: Uint8List(0),
                payload: Uint8List.fromList([1, 2, 3]),
              ),
            ],
          ),
        );
        final checked = expectLater(pending, throwsA(isA<NfcReadException>()));
        await manager.started.future;
        manager.discovered!(const NfcTag(data: 'test-tag'));
        await checked;
        expect(ndef.writes, 0);
        expect(manager.stopped, isTrue);
      }
    },
  );

  test('Empty writes are rejected before touching hardware', () async {
    final manager = MockNfcAdapter();
    final service = NfcService(manager: manager);
    await expectLater(
      service.session(write: const NdefMessage(records: [])),
      throwsA(isA<NfcReadException>()),
    );
    expect(manager.started.isCompleted, isFalse);
  });
  test(
    'Failed reauthentication leaves unattempted blocks unread, not read-failed',
    () async {
      final reader = FakeMemoryReader()
        ..failedBlock = 2
        ..blockError = PlatformException(code: 'IOException')
        ..rejectRepeatedAuthentication = 0;
      final memory = await readMifareMemory(
        reader,
        MifareReadRequest.fromHex('FFFFFFFFFFFF'),
        cancelled: () => false,
      );
      expect(reader.reads, isNot(contains(3)));
      expect(reader.reads, contains(4));
      expect(memory.blocksRead, 62);
      final layout = MifareClassicLayout(16);
      expect(layout.statusOfBlock(2, memory), NfcBlockReadStatus.readFailed);
      expect(layout.statusOfBlock(3, memory), NfcBlockReadStatus.notRead);
      expect(memory.sectors.first.blocks.last.readFailed, isFalse);
    },
  );
}

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nodelink/features/nfc_scanning/data/nfc_history_repository.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'nfc_dump_importer_test.dart' show sampleDump;

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  late Directory directory;
  late NfcHistoryRepository repository;
  setUp(() async {
    directory = await Directory.systemTemp.createTemp('nodelink-history-test-');
    repository = NfcHistoryRepository(
      directory: () async => directory,
      maxEntries: 10,
    );
  });
  tearDown(() async {
    await repository.close();
    if (await directory.exists()) {
      await directory.delete(recursive: true);
    }
  });

  test(
    'persists full snapshot, name, phone, notes and origin in SQLite after reopening',
    () async {
      final entry = await repository.add(
        sampleDump(),
        name: ' My tag ',
        notes: 'Desk',
        origin: NfcHistoryOrigin.scan,
        customerName: 'Anh Minh',
        customerPhone: '0901234567',
      );
      await repository.close();

      final reopened = NfcHistoryRepository(directory: () async => directory);
      addTearDown(reopened.close);
      final saved = (await reopened.list()).single;
      expect(saved.id, entry.id);
      expect(saved.name, 'My tag');
      expect(saved.notes, 'Desk');
      expect(saved.customerName, 'Anh Minh');
      expect(saved.customerPhone, '0901234567');
      expect(saved.origin, NfcHistoryOrigin.scan);
      expect(saved.scan.records.single.text, 'Hi');
      expect(saved.scan.memory!.blocksRead, 1);

      // Duplicate UID lookup matches case-insensitively.
      final byUid = await reopened.findByUid(
        saved.scan.tag.uid!.toLowerCase(),
      );
      expect(byUid, hasLength(1));
      expect(byUid.single.id, entry.id);
    },
  );

  test('concurrent writes serialize and keep both entries', () async {
    await Future.wait([
      repository.add(sampleDump(), name: 'Scan', origin: NfcHistoryOrigin.scan),
      repository.add(
        sampleDump(),
        name: 'File',
        origin: NfcHistoryOrigin.imported,
      ),
    ]);
    final entries = await repository.list();
    expect(entries.length, 2);
    expect(
      entries.map((entry) => entry.origin).toSet(),
      NfcHistoryOrigin.values.toSet(),
    );
  });

  test('edit retains data and timestamp; delete persists', () async {
    final entry = await repository.add(
      sampleDump(),
      name: 'Old',
      origin: NfcHistoryOrigin.imported,
    );
    await repository.update(
      entry.id,
      name: 'New',
      notes: 'Changed',
      customerPhone: '0988777666',
    );
    final saved = (await repository.list()).single;
    expect(saved.name, 'New');
    expect(saved.notes, 'Changed');
    expect(saved.customerPhone, '0988777666');
    expect(saved.createdAt, entry.createdAt);
    expect(saved.origin, NfcHistoryOrigin.imported);
    await repository.remove(entry.id);
    expect(await repository.list(), isEmpty);
  });

  test('removeMany deletes only selected IDs in one transaction', () async {
    final a = await repository.add(
      sampleDump(),
      name: 'Card A',
      origin: NfcHistoryOrigin.scan,
    );
    final b = await repository.add(
      sampleDump(),
      name: 'Card B',
      origin: NfcHistoryOrigin.scan,
    );
    final c = await repository.add(
      sampleDump(),
      name: 'Card C',
      origin: NfcHistoryOrigin.scan,
    );
    await repository.removeMany([a.id, c.id]);
    final remaining = await repository.list();
    expect(remaining.map((e) => e.id), [b.id]);
  });

  test('invalid text fails without poisoning subsequent operations', () async {
    await expectLater(
      repository.add(sampleDump(), name: ' ', origin: NfcHistoryOrigin.scan),
      throwsFormatException,
    );
    await repository.add(
      sampleDump(),
      name: 'Valid',
      origin: NfcHistoryOrigin.scan,
    );
    expect((await repository.list()).length, 1);
    await expectLater(
      repository.update('missing', name: 'Tag', notes: ''),
      throwsFormatException,
    );
  });

  test(
    'bounded history refuses extra saves without deleting existing entries',
    () async {
      for (var i = 0; i < repository.maxEntries; i++) {
        await repository.add(
          sampleDump(),
          name: 'Tag $i',
          origin: NfcHistoryOrigin.scan,
        );
      }
      await expectLater(
        repository.add(
          sampleDump(),
          name: 'Overflow',
          origin: NfcHistoryOrigin.scan,
        ),
        throwsFormatException,
      );
      expect((await repository.list()).length, repository.maxEntries);
    },
  );
}

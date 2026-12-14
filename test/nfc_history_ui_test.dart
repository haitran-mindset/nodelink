import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:nodelink/core/services/nfc/nfc.dart';
import 'package:nodelink/features/nfc_scanning/application/nfc_history_provider.dart';
import 'package:nodelink/features/nfc_scanning/data/nfc_dump_file_reader.dart';
import 'package:nodelink/features/nfc_scanning/data/nfc_history_repository.dart';
import 'package:nodelink/features/nfc_scanning/presentation/nfc_history_screen.dart';
import 'package:nodelink/features/nfc_scanning/presentation/nfc_comparison_screen.dart';

import 'nfc_dump_importer_test.dart' show sampleDump;

class TestFileReader extends NfcDumpFileReader {
  const TestFileReader({this.fail = false});
  final bool fail;
  @override
  Future<({String name, NfcSessionResult scan})?> pick() async {
    if (fail) throw const FormatException('Invalid dump file.');
    return (name: 'Imported tag.json', scan: sampleDump());
  }
}

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  late Directory directory;
  late NfcHistoryRepository repository;
  setUp(() async {
    directory = await Directory.systemTemp.createTemp('nodelink-history-ui-');
    repository = NfcHistoryRepository(directory: () async => directory);
  });
  tearDown(() {
    if (directory.existsSync()) {
      directory.deleteSync(recursive: true);
    }
  });

  Future<void> flush(WidgetTester tester) async {
    for (var attempt = 0; attempt < 100; attempt++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 5)),
      );
      await tester.pumpAndSettle();
      if (find.text('Updating history…').evaluate().isEmpty) return;
    }
    expect(find.text('Updating history…'), findsNothing);
  }

  Future<void> mount(WidgetTester tester, Widget home) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [nfcHistoryRepositoryProvider.overrideWithValue(repository)],
        child: MaterialApp(home: home),
      ),
    );
    await flush(tester);
  }

  testWidgets('save, reopen, edit notes, search and delete a scan', (
    tester,
  ) async {
    await mount(tester, NfcHistoryScreen(currentScan: sampleDump()));
    await tester.tap(find.text('Save scan'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Name'),
      'Front desk',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Phone number (optional)'),
      '0901234567',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Notes (optional)'),
      'Office',
    );
    await tester.tap(find.text('Save'));
    await flush(tester);
    expect(find.text('Front desk'), findsOneWidget);
    expect(find.textContaining('0901234567'), findsOneWidget);
    await tester.tap(find.byTooltip('More actions'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Edit'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Name'),
      'Main entrance',
    );
    await tester.tap(find.text('Save'));
    await flush(tester);
    expect(find.text('Main entrance'), findsOneWidget);
    await tester.enterText(
      find.widgetWithText(TextField, 'Search history'),
      'no match',
    );
    await tester.pumpAndSettle();
    expect(find.text('No matching snapshots.'), findsOneWidget);
    await tester.enterText(
      find.widgetWithText(TextField, 'Search history'),
      'Office',
    );
    await tester.pumpAndSettle();
    expect(find.text('Main entrance'), findsOneWidget);
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.tap(find.byTooltip('More actions'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await flush(tester);
    expect(
      find.text('No saved snapshots yet. Save a scan or import a dump.'),
      findsOneWidget,
    );
  });
  testWidgets('import keeps origin and opens saved Data Tools and Memory Map', (
    tester,
  ) async {
    await mount(tester, const NfcHistoryScreen(fileReader: TestFileReader()));
    await tester.tap(find.text('Import dump'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await flush(tester);
    expect(find.textContaining('Imported ·'), findsOneWidget);
    await tester.tap(find.text('Imported tag.json'));
    await tester.pumpAndSettle();
    expect(find.text('Saved snapshot'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Open memory map'),
      150,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(find.text('Open memory map'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Open memory map'));
    await tester.pumpAndSettle();
    expect(find.text('Tag memory'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Data Tools'),
      150,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(find.text('Data Tools'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Data Tools'));
    await tester.pumpAndSettle();
    expect(find.text('NFC Data Tools'), findsOneWidget);
    expect(find.text('Load scanned data'), findsOneWidget);
  });
  testWidgets('invalid file leaves history unchanged and reports error', (
    tester,
  ) async {
    await mount(
      tester,
      const NfcHistoryScreen(fileReader: TestFileReader(fail: true)),
    );
    await tester.tap(find.text('Import dump'));
    await flush(tester);
    expect(find.text('Invalid dump file.'), findsOneWidget);
    expect(await tester.runAsync(repository.list), isEmpty);
  });
  testWidgets(
    'Compare loads two saved snapshots without starting an NFC session',
    (tester) async {
      await tester.runAsync(
        () => repository.add(
          sampleDump(),
          name: 'Saved source',
          origin: NfcHistoryOrigin.scan,
        ),
      );
      await tester.runAsync(
        () => repository.add(
          sampleDump(),
          name: 'Saved target',
          origin: NfcHistoryOrigin.imported,
        ),
      );
      await mount(tester, const NfcComparisonScreen());
      await tester.tap(find.text('Load saved source'));
      await flush(tester);
      await tester.tap(find.text('Saved source'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Load saved target'),
        150,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(find.text('Load saved target'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Load saved target'));
      await flush(tester);
      await tester.tap(find.text('Saved target'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Matching Classic memory layout'),
        150,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Matching Classic memory layout'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Imported · Saved target'),
        -150,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Imported · Saved target'), findsOneWidget);
    },
  );
  for (final brightness in Brightness.values) {
    testWidgets('history narrow large text $brightness', (tester) async {
      tester.view.physicalSize = const Size(320, 700);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.runAsync(
        () => repository.add(
          sampleDump(),
          name: 'A saved NFC snapshot',
          origin: NfcHistoryOrigin.imported,
        ),
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            nfcHistoryRepositoryProvider.overrideWithValue(repository),
          ],
          child: MaterialApp(
            theme: ThemeData(brightness: brightness),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: const TextScaler.linear(1.6)),
              child: child!,
            ),
            home: NfcHistoryScreen(currentScan: sampleDump()),
          ),
        ),
      );
      await flush(tester);
      expect(tester.takeException(), isNull);
      tester.view.viewInsets = const FakeViewPadding(bottom: 280);
      addTearDown(tester.view.resetViewInsets);
      await tester.tap(find.widgetWithText(TextField, 'Search history'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextField, 'Search history'),
        'saved',
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  }
}

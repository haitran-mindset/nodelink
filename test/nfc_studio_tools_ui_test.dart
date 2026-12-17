import 'package:nodelink/shared/widgets/app_select.dart';

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:nodelink/app/theme/app_theme.dart';
import 'package:nodelink/core/services/nfc/nfc.dart';
import 'package:nodelink/features/nfc_scanning/application/nfc_controller.dart';
import 'package:nodelink/features/nfc_scanning/data/nfc_dump_exporter.dart';
import 'package:nodelink/features/nfc_scanning/presentation/nfc_data_tools_screen.dart';
import 'package:nodelink/features/nfc_scanning/presentation/widgets/nfc_memory_inspector.dart';
import 'package:nodelink/features/nfc_scanning/presentation/widgets/nfc_result_card.dart';
import 'package:nodelink/features/nfc_scanning/presentation/widgets/nfc_writer_form.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:share_plus/share_plus.dart';

Finder field(String label) => find.byWidgetPredicate(
  (widget) => widget is TextField && widget.decoration?.labelText == label,
);

Widget app(
  Widget child, {
  Brightness brightness = Brightness.light,
  double scale = 1,
}) => MaterialApp(
  theme: AppTheme.create(brightness),
  builder: (context, child) => MediaQuery(
    data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
    child: child!,
  ),
  home: child,
);

Future<void> reveal(
  WidgetTester tester,
  Finder finder, {
  double delta = 160,
}) async {
  await tester.scrollUntilVisible(
    finder,
    delta,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.pumpAndSettle();
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
}

class CapturingExporter extends NfcDumpExporter {
  String? contents;
  String? name;
  Rect? origin;
  bool fail = false;
  bool saveResult = true;
  int saveCalls = 0;

  @override
  Future<bool> save(
    String contents, {
    required String fileName,
    required bool json,
  }) async {
    saveCalls++;
    if (fail) throw StateError('Unavailable');
    this.contents = contents;
    name = fileName;
    return saveResult;
  }

  @override
  Future<ShareResult> share(
    String contents, {
    required String fileName,
    required bool json,
    required Rect origin,
  }) async {
    if (fail) throw StateError('Unavailable');
    this.contents = contents;
    name = fileName;
    this.origin = origin;
    return const ShareResult('', ShareResultStatus.dismissed);
  }
}

Future<void> chooseExportFormat(
  WidgetTester tester, {
  required bool json,
}) async {
  final field = find.byWidgetPredicate(
    (widget) => widget is AppSelect<bool> && widget.label == 'File format',
  );
  await reveal(tester, field, delta: -160);
  if (tester.widget<AppSelect<bool>>(field).value == json) return;
  await tester.tap(field);
  await tester.pumpAndSettle();
  await tester.tap(find.widgetWithText(ListTile, json ? 'JSON' : 'Text'));
  await tester.pumpAndSettle();
}

Finder selectableBytes(String value) => find.byWidgetPredicate(
  (widget) =>
      widget is SelectableText &&
      (widget.data ?? widget.textSpan?.toPlainText()) == value,
);

void main() {
  testWidgets(
    'Offline converter analyzes valid NDEF and reports malformed input',
    (tester) async {
      await tester.pumpWidget(app(const NfcDataToolsScreen()));
      await tester.pumpAndSettle();
      await tester.enterText(field('Input data'), 'D1 01 05 54 02 65 6E 48 69');
      tester.testTextInput.hide();
      await reveal(tester, find.text('Analyze NDEF'));
      await tester.tap(find.text('Analyze NDEF'));
      await tester.pumpAndSettle();
      await reveal(tester, find.text('NDEF • 1 records'));
      await reveal(tester, find.text('Hi'));
      expect(find.text('Hi'), findsOneWidget);
      await reveal(tester, field('Input data'), delta: -160);
      await tester.enterText(field('Input data'), 'D1 01 FF');
      tester.testTextInput.hide();
      await reveal(tester, find.text('Analyze NDEF'));
      await tester.tap(find.text('Analyze NDEF'));
      await tester.pumpAndSettle();
      expect(find.text('Truncated NDEF record.'), findsOneWidget);
      expect(find.text('NDEF • 1 records'), findsNothing);
    },
  );

  testWidgets('Memory inspector switches formats and retains unread sectors', (
    tester,
  ) async {
    final memory = NfcMemoryDump(
      totalSectors: 2,
      sectors: [
        NfcMemorySector(
          index: 0,
          status: NfcSectorStatus.partial,
          blocks: [
            NfcMemoryBlock(0, [65, 66, 0, 255]),
            const NfcMemoryBlock.unread(1),
          ],
        ),
      ],
    );
    await tester.pumpWidget(
      app(
        Scaffold(
          body: SingleChildScrollView(
            child: NfcMemoryInspector(memory: memory),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sector 0'));
    await tester.pumpAndSettle();
    expect(selectableBytes('41 42 00 FF'), findsOneWidget);
    await tester.tap(find.text('HEX'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('ASCII').last);
    await tester.pumpAndSettle();
    expect(find.text('AB..'), findsOneWidget);
    await tester.tap(find.text('ASCII'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Decimal').last);
    await tester.pumpAndSettle();
    expect(find.text('65 66 0 255'), findsOneWidget);
    await reveal(tester, find.text('Sector 1'));
    expect(find.text('Not read — sector was not attempted'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final format in ['Text', 'URL', 'JSON', 'Wi-Fi', 'vCard', 'Raw HEX']) {
    testWidgets('Writer validates and previews $format', (tester) async {
      final key = GlobalKey<NfcWriterFormState>();
      await tester.pumpWidget(
        app(
          Scaffold(
            body: SingleChildScrollView(
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: NfcWriterForm(key: key, busy: false),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      if (format != 'Text') {
        await tester.tap(find.text('Text'));
        await tester.pumpAndSettle();
        final option = find.descendant(
          of: find.byType(BottomSheet),
          matching: find.text(format),
        );
        await tester.scrollUntilVisible(
          option,
          100,
          scrollable: find.byType(Scrollable).last,
        );
        await tester.ensureVisible(option);
        await tester.pumpAndSettle();
        await tester.tap(option);
        await tester.pumpAndSettle();
      }
      final values = switch (format) {
        'Text' => {'Text content': 'Hello'},
        'URL' => {'Website URL': 'https://example.com'},
        'JSON' => {'JSON content': '{"otherProject":true}'},
        'Wi-Fi' => {'Network name (SSID)': 'Lab', 'Wi-Fi password': '12345678'},
        'vCard' => {'Contact name': 'Alex', 'Phone (optional)': '+123'},
        _ => {'HEX payload': '00 FF 80'},
      };
      for (final entry in values.entries) {
        await reveal(tester, field(entry.key));
        await tester.enterText(field(entry.key), entry.value);
        tester.testTextInput.hide();
      }
      final message = key.currentState!.validateMessage();
      await tester.pumpAndSettle();
      expect(message, isNotNull);
      expect(message!.records, hasLength(1));
      expect(find.text('NDEF preview'), findsOneWidget);
      if (format == 'Wi-Fi') {
        final password = field('Wi-Fi password');
        expect(tester.widget<TextField>(password).obscureText, isTrue);
        await reveal(tester, find.byTooltip('Show password'));
        await tester.tap(find.byTooltip('Show password'));
        await tester.pump();
        expect(tester.widget<TextField>(password).obscureText, isFalse);
        expect(tester.widget<TextField>(password).controller!.text, '12345678');
        await tester.tap(find.byTooltip('Hide password'));
        await tester.pump();
        expect(tester.widget<TextField>(password).obscureText, isTrue);
        key.currentState!.clearSensitiveInput();
        expect(tester.widget<TextField>(password).controller!.text, isEmpty);
      }
      expect(tester.takeException(), isNull);
    });
  }

  for (final verified in [true, false]) {
    testWidgets('Write result shows verification status ($verified)', (
      tester,
    ) async {
      final result = NfcSessionResult(
        tag: const NfcTagInfo(
          type: 'NDEF tag',
          technologies: ['Ndef'],
          ndefAvailable: true,
        ),
        written: true,
        verified: verified,
        notice: verified ? null : 'Switch to Read tag and scan it again.',
      );
      await tester.pumpWidget(
        app(Scaffold(body: NfcResultCard(result: NfcResult(result, null)))),
      );
      expect(
        find.text(
          verified
              ? 'NDEF written and verified'
              : 'NDEF written · verification incomplete',
        ),
        findsOneWidget,
      );
      expect(
        find.text('Switch to Read tag and scan it again.'),
        verified ? findsNothing : findsOneWidget,
      );
    });
  }

  testWidgets('Tag inspector reports writable capacity and native capability', (
    tester,
  ) async {
    final result = NfcSessionResult(
      tag: const NfcTagInfo(
        type: 'Classic',
        uid: '01:02',
        technologies: ['NfcA', 'MifareClassic', 'Ndef'],
        protocols: ['ISO 14443-3A'],
        ndefAvailable: true,
        ndefWritable: false,
        ndefCapacity: 716,
        classicMemoryAvailable: true,
      ),
    );
    await tester.pumpWidget(
      app(
        Scaffold(
          body: SingleChildScrollView(
            child: NfcResultCard(result: NfcResult(result, null)),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('ISO 14443-3A'), findsNothing);
    await tester.tap(find.text('Tag details'));
    await tester.pumpAndSettle();
    expect(find.text('ISO 14443-3A'), findsOneWidget);
    expect(find.text('Read-only'), findsOneWidget);
    expect(find.text('716 bytes'), findsOneWidget);
    expect(find.text('Supported on this phone'), findsOneWidget);
  });

  testWidgets(
    'Dump export supplies an actual JSON file payload only on user action',
    (tester) async {
      final exporter = CapturingExporter();
      final scan = NfcSessionResult(
        tag: const NfcTagInfo(
          type: 'Classic',
          uid: '01:02',
          technologies: [],
          ndefAvailable: false,
        ),
      );
      await tester.pumpWidget(
        app(NfcDataToolsScreen(scan: scan, exporter: exporter)),
      );
      await tester.pumpAndSettle();
      expect(exporter.contents, isNull);
      await reveal(tester, find.text('Export tag dump'));
      await tester.tap(find.text('Export tag dump'));
      await tester.pumpAndSettle();
      await reveal(tester, find.text('Share file'));
      await tester.tap(find.text('Share file'));
      await tester.pumpAndSettle();
      expect(exporter.name, 'nfc-dump.json');
      expect(jsonDecode(exporter.contents!)['tag']['uid'], '01:02');
      expect(exporter.origin!.width, greaterThan(0));
      expect(find.text('Saved'), findsNothing);
      await chooseExportFormat(tester, json: false);
      exporter.fail = true;
      await reveal(tester, find.text('Share file'));
      await tester.tap(find.text('Share file'));
      await tester.pumpAndSettle();
      await reveal(
        tester,
        find.text('Unable to open the export sheet. Try again.'),
      );
      expect(
        find.text('Unable to open the export sheet. Try again.'),
        findsOneWidget,
      );
    },
  );

  for (final brightness in Brightness.values) {
    testWidgets(
      'Offline tools support narrow screens and large text in ${brightness.name}',
      (tester) async {
        tester.view.physicalSize = const Size(320, 740);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        await tester.pumpWidget(
          app(const NfcDataToolsScreen(), brightness: brightness, scale: 1.6),
        );
        await tester.pumpAndSettle();
        await reveal(tester, find.text('Export tag dump'));
        await tester.tap(find.text('Export tag dump'));
        await tester.pumpAndSettle();
        await reveal(tester, find.text('Share file'));
        expect(tester.takeException(), isNull);
      },
    );
  }
  for (final brightness in Brightness.values) {
    testWidgets(
      'Collapsed result details support narrow large-text ${brightness.name}',
      (tester) async {
        tester.view.physicalSize = const Size(320, 740);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final scan = NfcSessionResult(
          tag: const NfcTagInfo(
            type: 'MIFARE Classic 1K',
            uid: '01:02:03:04',
            technologies: ['MifareClassic', 'NfcA', 'Ndef'],
            protocols: ['ISO 14443-3A'],
            ndefAvailable: true,
            ndefWritable: true,
            ndefCapacity: 716,
            sectorCount: 16,
            blockCount: 64,
            memoryBytes: 1024,
          ),
          records: [
            NdefCodec.inspect(NdefRecordFactory.text('Example tag content')),
          ],
        );
        await tester.pumpWidget(
          app(
            Scaffold(
              body: SingleChildScrollView(
                child: NfcResultCard(result: NfcResult(scan, null)),
              ),
            ),
            brightness: brightness,
            scale: 1.6,
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Technologies'), findsNothing);
        await reveal(tester, find.text('Tag details'));
        await tester.tap(find.text('Tag details'));
        await tester.pumpAndSettle();
        await reveal(tester, find.text('Open memory map'));
        expect(tester.takeException(), isNull);
      },
    );
  }
  testWidgets(
    'Load scanned data is a prominent action and populates the analyzer',
    (tester) async {
      final scan = NfcSessionResult(
        tag: const NfcTagInfo(
          type: 'NDEF tag',
          technologies: ['Ndef'],
          ndefAvailable: true,
        ),
        records: [NdefCodec.inspect(NdefRecordFactory.text('Loaded tag'))],
      );
      await tester.pumpWidget(app(NfcDataToolsScreen(scan: scan)));
      await tester.pumpAndSettle();
      final load = find.widgetWithText(FilledButton, 'Load scanned data');
      expect(tester.widget<FilledButton>(load).onPressed, isNotNull);
      expect(
        tester.getTopLeft(load).dy,
        lessThan(tester.getTopLeft(field('Input data')).dy),
      );
      await tester.tap(load);
      await tester.pumpAndSettle();
      await reveal(tester, find.text('Loaded tag'));
      expect(find.text('Loaded tag'), findsOneWidget);
    },
  );

  testWidgets(
    'Load scanned action stays visible but disabled without NDEF records',
    (tester) async {
      await tester.pumpWidget(app(const NfcDataToolsScreen()));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Load scanned data'),
            )
            .onPressed,
        isNull,
      );
    },
  );
  testWidgets(
    'Classic memory loads selected read blocks without NDEF or fabricated gaps',
    (tester) async {
      final scan = NfcSessionResult(
        tag: const NfcTagInfo(
          type: 'MIFARE Classic 1K',
          technologies: ['MifareClassic'],
          ndefAvailable: false,
          classicMemoryAvailable: true,
        ),
        memory: NfcMemoryDump(
          totalSectors: 16,
          sectors: [
            NfcMemorySector(
              index: 1,
              status: NfcSectorStatus.partial,
              blocks: [
                NfcMemoryBlock(4, List.generate(16, (index) => index + 1)),
                const NfcMemoryBlock.unread(5, readFailed: true),
                NfcMemoryBlock(6, List.filled(16, 0xAB)),
              ],
            ),
          ],
        ),
      );
      await tester.pumpWidget(app(NfcDataToolsScreen(scan: scan)));
      await tester.pumpAndSettle();
      final load = find.widgetWithText(FilledButton, 'Load scanned data');
      expect(tester.widget<FilledButton>(load).onPressed, isNotNull);
      await tester.tap(load);
      await tester.pumpAndSettle();
      expect(
        tester.widget<TextField>(field('Input data')).controller!.text,
        '01 02 03 04 05 06 07 08 09 0A 0B 0C 0D 0E 0F 10',
      );
      final dropdown = find.byType(AppSelect<int>);
      await tester.tap(dropdown);
      await tester.pumpAndSettle();
      expect(find.text('Sector 1 · Block 5'), findsNothing);
      await tester.tap(find.text('Sector 1 · Block 6').last);
      await tester.pumpAndSettle();
      await tester.tap(load);
      await tester.pumpAndSettle();
      expect(
        tester.widget<TextField>(field('Input data')).controller!.text,
        List.filled(16, 'AB').join(' '),
      );
      await reveal(tester, find.text('Output • 16 bytes'));
      expect(find.text('Output • 16 bytes'), findsOneWidget);
      expect(find.text('NDEF • 0 records'), findsNothing);
    },
  );

  testWidgets('metadata-only Classic scan explains why memory cannot load', (
    tester,
  ) async {
    await tester.pumpWidget(
      app(
        NfcDataToolsScreen(
          scan: NfcSessionResult(
            tag: const NfcTagInfo(
              type: 'MIFARE Classic 1K',
              technologies: ['MifareClassic'],
              ndefAvailable: false,
              classicMemoryAvailable: true,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.textContaining('Only tag details were scanned.'),
      findsOneWidget,
    );
    expect(
      tester
          .widget<FilledButton>(
            find.widgetWithText(FilledButton, 'Load scanned data'),
          )
          .onPressed,
      isNull,
    );
  });

  testWidgets(
    'failed Classic authentication does not offer nonexistent bytes',
    (tester) async {
      await tester.pumpWidget(
        app(
          NfcDataToolsScreen(
            scan: NfcSessionResult(
              tag: const NfcTagInfo(
                type: 'MIFARE Classic 1K',
                technologies: ['MifareClassic'],
                ndefAvailable: false,
              ),
              memory: NfcMemoryDump(
                totalSectors: 16,
                sectors: [
                  NfcMemorySector(
                    index: 0,
                    status: NfcSectorStatus.authenticationFailed,
                    blocks: [],
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.text('No memory blocks were read. Check the key and scan again.'),
        findsOneWidget,
      );
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Load scanned data'),
            )
            .onPressed,
        isNull,
      );
      expect(find.byType(AppSelect<int>), findsNothing);
    },
  );
  for (final json in [true, false]) {
    testWidgets(
      'Save ${json ? 'JSON' : 'text'} writes the whole scan and confirms success',
      (tester) async {
        final exporter = CapturingExporter();
        final scan = NfcSessionResult(
          tag: const NfcTagInfo(
            type: 'Classic',
            uid: '01:02',
            technologies: ['MifareClassic'],
            ndefAvailable: false,
          ),
          memory: NfcMemoryDump(
            totalSectors: 16,
            sectors: [
              NfcMemorySector(
                index: 0,
                status: NfcSectorStatus.partial,
                blocks: [NfcMemoryBlock(0, List.filled(16, 1))],
              ),
              NfcMemorySector(
                index: 2,
                status: NfcSectorStatus.partial,
                blocks: [NfcMemoryBlock(8, List.filled(16, 2))],
              ),
            ],
          ),
        );
        await tester.pumpWidget(
          app(NfcDataToolsScreen(scan: scan, exporter: exporter)),
        );
        await tester.pumpAndSettle();
        expect(exporter.saveCalls, 0);
        await reveal(tester, find.text('Export tag dump'));
        await tester.tap(find.text('Export tag dump'));
        await tester.pumpAndSettle();
        await chooseExportFormat(tester, json: json);
        await reveal(
          tester,
          find.text('Save file'),
        );
        await tester.tap(find.text('Save file'));
        await tester.pumpAndSettle();
        expect(exporter.saveCalls, 1);
        expect(exporter.name, json ? 'nfc-dump.json' : 'nfc-dump.txt');
        expect(
          exporter.contents,
          json ? NfcDataTools.dumpJson(scan) : NfcDataTools.dumpText(scan),
        );
        expect(find.text('Saved ${exporter.name}'), findsOneWidget);
        expect(exporter.origin, isNull);
      },
    );
  }

  testWidgets(
    'Cancelled save does not claim success and failed save can retry',
    (tester) async {
      final exporter = CapturingExporter()..saveResult = false;
      await tester.pumpWidget(
        app(
          NfcDataToolsScreen(
            scan: NfcSessionResult(
              tag: const NfcTagInfo(
                type: 'Tag',
                technologies: [],
                ndefAvailable: false,
              ),
            ),
            exporter: exporter,
          ),
        ),
      );
      await tester.pumpAndSettle();
      await reveal(tester, find.text('Export tag dump'));
      await tester.tap(find.text('Export tag dump'));
      await tester.pumpAndSettle();
      await reveal(tester, find.text('Save file'));
      await tester.tap(find.text('Save file'));
      await tester.pumpAndSettle();
      expect(find.text('Saved nfc-dump.json'), findsNothing);
      exporter.fail = true;
      await tester.tap(find.text('Save file'));
      await tester.pumpAndSettle();
      await reveal(tester, find.text('Unable to save the dump. Try again.'));
      expect(find.text('Unable to save the dump. Try again.'), findsOneWidget);
      exporter.fail = false;
      exporter.saveResult = true;
      await reveal(tester, find.text('Save file'), delta: -160);
      await tester.tap(find.text('Save file'));
      await tester.pumpAndSettle();
      expect(find.text('Saved nfc-dump.json'), findsOneWidget);
    },
  );
  testWidgets(
    'Mixed scan has one spaced Load action and only Save/Share export buttons',
    (tester) async {
      final scan = NfcSessionResult(
        tag: const NfcTagInfo(
          type: 'Classic',
          technologies: ['MifareClassic', 'Ndef'],
          ndefAvailable: true,
        ),
        records: [NdefCodec.inspect(NdefRecordFactory.text('Mixed NDEF'))],
        memory: NfcMemoryDump(
          totalSectors: 16,
          sectors: [
            NfcMemorySector(
              index: 0,
              status: NfcSectorStatus.partial,
              blocks: [NfcMemoryBlock(0, List.filled(16, 0x41))],
            ),
          ],
        ),
      );
      await tester.pumpWidget(app(NfcDataToolsScreen(scan: scan)));
      await tester.pumpAndSettle();
      final load = find.widgetWithText(FilledButton, 'Load scanned data');
      expect(load, findsOneWidget);
      final source = find.byWidgetPredicate(
        (widget) => widget is AppSelect<bool> && widget.label == 'Data source',
      );
      await tester.tap(source);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ListTile, 'Classic memory'));
      await tester.pumpAndSettle();
      final blocks = find.byType(AppSelect<int>);
      expect(
        tester.getTopLeft(load).dy - tester.getBottomLeft(blocks).dy,
        greaterThanOrEqualTo(16),
      );
      await tester.tap(load);
      await tester.pumpAndSettle();
      expect(
        tester.widget<TextField>(field('Input data')).controller!.text,
        List.filled(16, '41').join(' '),
      );
      await reveal(tester, find.text('Export tag dump'));
      await tester.tap(find.text('Export tag dump'));
      await tester.pumpAndSettle();
      await reveal(tester, find.text('Save file'));
      expect(find.widgetWithText(FilledButton, 'Save file'), findsOneWidget);
      expect(find.widgetWithText(OutlinedButton, 'Share file'), findsOneWidget);
      expect(find.text('Save JSON dump'), findsNothing);
      expect(find.text('Share text dump'), findsNothing);
    },
  );
}

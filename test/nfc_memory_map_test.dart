import 'package:nodelink/shared/widgets/app_select.dart';
import 'package:flutter/material.dart';
import 'package:nodelink/app/theme/app_theme.dart';
import 'package:nodelink/core/services/nfc/nfc.dart';
import 'package:nodelink/features/nfc_scanning/application/nfc_controller.dart';
import 'package:nodelink/features/nfc_scanning/presentation/nfc_memory_map_screen.dart';
import 'package:nodelink/features/nfc_scanning/presentation/widgets/nfc_memory_map.dart';
import 'package:nodelink/features/nfc_scanning/presentation/widgets/nfc_memory_bytes.dart';
import 'package:nodelink/features/nfc_scanning/presentation/widgets/nfc_result_card.dart';
import 'package:flutter_test/flutter_test.dart';

Widget app(
  Widget home, {
  Brightness brightness = Brightness.light,
  double scale = 1,
}) => MaterialApp(
  theme: AppTheme.create(brightness),
  builder: (context, child) => MediaQuery(
    data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
    child: child!,
  ),
  home: home,
);

Finder selectableBytes(String value) => find.byWidgetPredicate(
  (widget) =>
      widget is SelectableText &&
      (widget.data ?? widget.textSpan?.toPlainText()) == value,
);

void main() {
  testWidgets(
    'HEX trailer fields have separate colors without replacing actual bytes',
    (tester) async {
      final bytes = List.generate(16, (i) => i);
      await tester.pumpWidget(
        app(
          Scaffold(
            body: NfcMemoryBytes(
              bytes: bytes,
              role: MifareBlockRole.sectorTrailer,
            ),
          ),
        ),
      );
      final text = tester.widget<SelectableText>(find.byType(SelectableText));
      expect(
        text.textSpan!.toPlainText(),
        NfcDataTools.display(bytes, NfcByteFormat.hex),
      );
      final spans = text.textSpan!.children!.cast<TextSpan>();
      expect(spans[0].style!.color, spans[5].style!.color);
      expect(spans[6].style!.color, spans[9].style!.color);
      expect(spans[10].style!.color, spans[15].style!.color);
      expect(spans[0].style!.color, isNot(spans[6].style!.color));
      expect(spans[6].style!.color, isNot(spans[10].style!.color));
      expect(
        text.textSpan!.toPlainText(),
        isNot(contains('FF FF FF FF FF FF')),
      );
    },
  );

  test(
    'Classic 1K has exactly 64 blocks with manufacturer and sector trailers',
    () {
      final layout = MifareClassicLayout(16, blockCount: 64);
      expect(layout.memoryBytes, 1024);
      expect(layout.roleOfBlock(0), MifareBlockRole.manufacturer);
      expect(layout.roleOfBlock(1), MifareBlockRole.data);
      expect(layout.roleOfBlock(3), MifareBlockRole.sectorTrailer);
      expect(layout.roleOfBlock(63), MifareBlockRole.sectorTrailer);
      expect(layout.sectorOfBlock(63), 15);
      for (var sector = 0; sector < 16; sector++) {
        expect(layout.firstBlockOfSector(sector), sector * 4);
        expect(layout.blocksInSector(sector), 4);
      }
      expect(
        () => MifareClassicLayout(16, blockCount: 65),
        throwsFormatException,
      );
      expect(() => MifareClassicLayout(0), throwsFormatException);
      expect(() => layout.roleOfBlock(64), throwsRangeError);
    },
  );

  test(
    'Classic 4K accounts for the 16-block sectors starting at sector 32',
    () {
      final layout = MifareClassicLayout(40);
      expect(layout.blockCount, 256);
      expect(layout.memoryBytes, 4096);
      expect(layout.firstBlockOfSector(31), 124);
      expect(layout.firstBlockOfSector(32), 128);
      expect(layout.blocksInSector(32), 16);
      expect(layout.roleOfBlock(131), MifareBlockRole.data);
      expect(layout.roleOfBlock(143), MifareBlockRole.sectorTrailer);
      expect(layout.firstBlockOfSector(39), 240);
      expect(layout.roleOfBlock(255), MifareBlockRole.sectorTrailer);
      expect(layout.sectorOfBlock(255), 39);
    },
  );

  test(
    'Map statuses preserve read, unread, rejected and interrupted blocks',
    () {
      final layout = MifareClassicLayout(16);
      final dump = NfcMemoryDump(
        totalSectors: 16,
        sectors: [
          NfcMemorySector(
            index: 0,
            status: NfcSectorStatus.partial,
            blocks: [
              NfcMemoryBlock(0, List.filled(16, 0)),
              const NfcMemoryBlock.unread(1, readFailed: true),
            ],
          ),
          NfcMemorySector(
            index: 1,
            status: NfcSectorStatus.authenticationFailed,
            blocks: [],
          ),
          NfcMemorySector(
            index: 2,
            status: NfcSectorStatus.interrupted,
            blocks: [NfcMemoryBlock(8, List.filled(16, 255))],
          ),
        ],
      );
      expect(layout.statusOfBlock(0, dump), NfcBlockReadStatus.read);
      expect(layout.statusOfBlock(1, dump), NfcBlockReadStatus.readFailed);
      expect(layout.statusOfBlock(2, dump), NfcBlockReadStatus.notRead);
      expect(
        layout.statusOfBlock(4, dump),
        NfcBlockReadStatus.authenticationFailed,
      );
      expect(layout.statusOfBlock(8, dump), NfcBlockReadStatus.read);
      expect(layout.statusOfBlock(9, dump), NfcBlockReadStatus.interrupted);
      expect(layout.statusOfBlock(12, dump), NfcBlockReadStatus.notRead);
      expect(layout.statusOfBlock(0, null), NfcBlockReadStatus.notRead);
    },
  );

  testWidgets(
    'Metadata-only scan opens a real layout without claiming memory was read',
    (tester) async {
      final scan = NfcSessionResult(
        tag: const NfcTagInfo(
          type: 'MIFARE Classic 1K',
          technologies: ['MifareClassic'],
          ndefAvailable: false,
          sectorCount: 16,
          blockCount: 64,
          memoryBytes: 1024,
        ),
      );
      await tester.pumpWidget(
        app(
          Scaffold(
            body: SingleChildScrollView(
              child: NfcResultCard(result: NfcResult(scan, null)),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Open memory map'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Open memory map'));
      await tester.pumpAndSettle();
      expect(find.text('Tag memory'), findsOneWidget);
      expect(find.text('Not read 64'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('memory-map-block-0')));
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byType(BottomSheet),
          matching: find.text('Manufacturer'),
        ),
        findsOneWidget,
      );
      expect(find.text('0–15'), findsOneWidget);
      expect(find.textContaining('No bytes were read'), findsOneWidget);
    },
  );

  testWidgets(
    'Selected block shows byte contents and the sector trailer role',
    (tester) async {
      final dump = NfcMemoryDump(
        totalSectors: 16,
        sectors: [
          NfcMemorySector(
            index: 0,
            status: NfcSectorStatus.partial,
            blocks: [NfcMemoryBlock(3, List.generate(16, (i) => i))],
          ),
        ],
      );
      await tester.pumpWidget(
        app(NfcMemoryMapScreen(layout: MifareClassicLayout(16), memory: dump)),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('memory-map-block-3')));
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byType(BottomSheet),
          matching: find.text('Sector trailer'),
        ),
        findsOneWidget,
      );
      expect(find.text('48–63'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(BottomSheet),
          matching: selectableBytes(
            '00 01 02 03 04 05 06 07 08 09 0A 0B 0C 0D 0E 0F',
          ),
        ),
        findsOneWidget,
      );
      expect(
        find.textContaining('Protected key bytes are not recovered'),
        findsOneWidget,
      );
    },
  );

  for (final brightness in Brightness.values) {
    testWidgets('4K map supports narrow large-text ${brightness.name}', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 740);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        app(
          NfcMemoryMapScreen(layout: MifareClassicLayout(40)),
          brightness: brightness,
          scale: 1.6,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(NfcMemoryMap), findsOneWidget);
      await tester.scrollUntilVisible(
        find.byType(AppSelect<int>),
        160,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(find.byType(AppSelect<int>));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(AppSelect<int>));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('select-search')), '39');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Sector 39').last);
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('memory-map-block-255')),
        600,
        scrollable: find.byType(Scrollable).first,
        maxScrolls: 60,
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(
        find.byKey(const ValueKey('memory-map-block-255')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('#255'));
      await tester.pumpAndSettle();
      expect(find.text('4080–4095'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets(
    'Grid exposes sector details and Binary without fabricating unread bytes',
    (tester) async {
      final memory = NfcMemoryDump(
        totalSectors: 16,
        sectors: [
          NfcMemorySector(
            index: 0,
            status: NfcSectorStatus.partial,
            blocks: [
              NfcMemoryBlock(0, List.generate(16, (i) => i)),
              const NfcMemoryBlock.unread(1, readFailed: true),
            ],
          ),
        ],
      );
      await tester.pumpWidget(
        app(
          NfcMemoryMapScreen(layout: MifareClassicLayout(16), memory: memory),
        ),
      );
      await tester.pumpAndSettle();
      final manufacturer = tester.widget<Material>(
        find
            .ancestor(
              of: find.byKey(const ValueKey('memory-map-block-0')),
              matching: find.byType(Material),
            )
            .first,
      );
      final data = tester.widget<Material>(
        find
            .ancestor(
              of: find.byKey(const ValueKey('memory-map-block-1')),
              matching: find.byType(Material),
            )
            .first,
      );
      final trailer = tester.widget<Material>(
        find
            .ancestor(
              of: find.byKey(const ValueKey('memory-map-block-3')),
              matching: find.byType(Material),
            )
            .first,
      );
      expect(manufacturer.color, isNot(data.color));
      expect(data.color, isNot(trailer.color));
      await tester.tap(find.byKey(const ValueKey('memory-map-sector-0')));
      await tester.pumpAndSettle();
      expect(find.text('Sector 0 details'), findsOneWidget);
      await tester.tap(find.text('HEX').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Binary').last);
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byType(BottomSheet),
          matching: find.text(
            NfcDataTools.display(
              List.generate(16, (i) => i),
              NfcByteFormat.binary,
            ),
          ),
        ),
        findsOneWidget,
      );
      expect(find.text('No data read'), findsWidgets);
      Navigator.of(tester.element(find.byType(BottomSheet))).pop();
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<AppSelect<NfcByteFormat>>(
              find.byType(AppSelect<NfcByteFormat>),
            )
            .value,
        NfcByteFormat.binary,
      );
      expect(find.text('Binary'), findsOneWidget);
    },
  );
}

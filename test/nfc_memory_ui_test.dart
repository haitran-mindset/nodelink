import 'package:nodelink/shared/widgets/app_select.dart';

import 'dart:typed_data';

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:nodelink/app/providers.dart';
import 'package:nodelink/app/theme/app_theme.dart';
import 'package:nodelink/core/services/nfc/nfc.dart';
import 'package:nodelink/features/nfc_scanning/application/nfc_controller.dart';
import 'package:nodelink/features/nfc_scanning/presentation/nfc_screen.dart';
import 'package:nodelink/features/nfc_scanning/presentation/widgets/nfc_result_card.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

const tagInfo = NfcTagInfo(
  type: 'MIFARE Classic 1K',
  uid: '01:02:03:04',
  technologies: ['NfcA', 'MifareClassic'],
  ndefAvailable: false,
  memoryBytes: 1024,
  sectorCount: 16,
  blockCount: 64,
);

class ControlledNfcService extends NfcService {
  final pending = Completer<NfcSessionResult>();
  int calls = 0;
  int cancels = 0;
  MifareReadRequest? request;

  @override
  Future<void> cancel() async {
    cancels++;
    if (calls > 0 && !pending.isCompleted) {
      pending.completeError(
        const NfcReadException('The NFC session was cancelled.'),
      );
    }
  }

  @override
  Future<NfcSessionResult> session({
    NdefMessage? write,
    MifareReadRequest? mifare,
    bool formatIfNeeded = false,
    bool verifyAfterWrite = false,
  }) {
    calls++;
    request = mifare;
    return pending.future;
  }
}

Widget screen(ControlledNfcService service, {double textScale = 1}) =>
    ProviderScope(
      overrides: [nfcProvider.overrideWithValue(service)],
      child: MaterialApp(
        theme: AppTheme.create(Brightness.light),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: const NfcScreen(),
      ),
    );

Future<void> reveal(
  WidgetTester tester,
  Finder finder, {
  double delta = 180,
}) async {
  await tester.scrollUntilVisible(
    finder,
    delta,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
}

Future<void> selectCustomKey(WidgetTester tester) async {
  await reveal(tester, find.byType(AppSelect<bool>));
  await tester.tap(find.byType(AppSelect<bool>));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Custom key').last);
  await tester.pumpAndSettle();
}

Finder selectableBytes(String value) => find.byWidgetPredicate(
  (widget) =>
      widget is SelectableText &&
      (widget.data ?? widget.textSpan?.toPlainText()) == value,
);

void main() {
  testWidgets(
    'Automatic read failure offers custom-key retry without a memory switch',
    (tester) async {
      final service = ControlledNfcService();
      await tester.pumpWidget(screen(service));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Read NFC • 30 seconds'));
      await tester.pump();
      service.pending.complete(
        NfcSessionResult(
          tag: tagInfo,
          memory: NfcMemoryDump(
            totalSectors: 16,
            sectors: [],
            notice: 'No sectors could be authenticated with the supplied key.',
          ),
        ),
      );
      await tester.pumpAndSettle();
      await reveal(tester, find.text('Use custom key'));
      await tester.tap(find.text('Use custom key'));
      await tester.pumpAndSettle();
      await reveal(tester, find.byType(TextField));
      expect(find.byType(TextField), findsOneWidget);
      expect(find.byType(SwitchListTile), findsNothing);
      expect(
        tester
            .widget<AppSelect<bool>>(
              find.byType(AppSelect<bool>),
            )
            .value,
        isFalse,
      );
    },
  );

  testWidgets(
    'Default UI scan delegates automatic tag detection without a key prompt',
    (tester) async {
      final service = ControlledNfcService();
      await tester.pumpWidget(screen(service));
      await tester.pumpAndSettle();
      await reveal(tester, find.text('Read options'));
      await tester.tap(find.text('Read options'));
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsNothing);
      await reveal(tester, find.text('Read NFC • 30 seconds'), delta: -180);
      await tester.tap(find.text('Read NFC • 30 seconds'));
      await tester.pump();
      expect(service.calls, 1);
      expect(service.request, isNull);
      expect(find.byType(SwitchListTile), findsNothing);
      service.pending.complete(NfcSessionResult(tag: tagInfo));
      await tester.pumpAndSettle();
      expect(service.request, isNull);
    },
  );

  testWidgets('Invalid 14-hex key is rejected before starting an NFC session', (
    tester,
  ) async {
    final service = ControlledNfcService();
    await tester.pumpWidget(screen(service));
    await tester.pumpAndSettle();
    await reveal(tester, find.text('Read options'));
    await tester.tap(find.text('Read options'));
    await tester.pumpAndSettle();
    await selectCustomKey(tester);
    await reveal(tester, find.byType(TextField));
    await tester.enterText(find.byType(TextField), '01020304050607');
    tester.testTextInput.hide();
    await reveal(tester, find.text('Read NFC • 30 seconds'), delta: -180);
    await tester.tap(find.text('Read NFC • 30 seconds'));
    await tester.pumpAndSettle();

    expect(service.calls, 0);
    await reveal(
      tester,
      find.text('Enter a 12-character hexadecimal key (6 bytes).'),
      delta: -180,
    );
    expect(
      find.text('Enter a 12-character hexadecimal key (6 bytes).'),
      findsOneWidget,
    );
  });

  testWidgets(
    'Known Key B reaches the reader and is cleared after the result',
    (tester) async {
      final service = ControlledNfcService();
      await tester.pumpWidget(screen(service));
      await tester.pumpAndSettle();
      await reveal(tester, find.text('Read options'));
      await tester.tap(find.text('Read options'));
      await tester.pumpAndSettle();
      await reveal(tester, find.text('Key A'));
      await tester.tap(find.text('Key A'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Key B').last);
      await tester.pumpAndSettle();
      await selectCustomKey(tester);
      await reveal(tester, find.byType(TextField));
      await tester.enterText(find.byType(TextField), '010203040506');
      tester.testTextInput.hide();
      await reveal(tester, find.text('Read NFC • 30 seconds'), delta: -180);
      await tester.tap(find.text('Read NFC • 30 seconds'));
      await tester.pump();

      expect(service.calls, 1);
      expect(service.request?.keyType, MifareKeyType.b);
      expect(service.request?.copyKey(), [1, 2, 3, 4, 5, 6]);
      service.pending.complete(
        NfcSessionResult(tag: tagInfo, notice: 'NDEF unavailable'),
      );
      await tester.pumpAndSettle();
      expect(service.request!.copyKey, throwsA(isA<NfcReadException>()));
      await reveal(tester, find.byType(TextField), delta: -180);
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller?.text,
        isEmpty,
      );
    },
  );

  testWidgets(
    'Metadata-only result is detected and never claims a memory read',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.create(Brightness.light),
          home: Scaffold(
            body: SingleChildScrollView(
              child: NfcResultCard(
                result: NfcResult(NfcSessionResult(tag: tagInfo), null),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Tag detected'), findsOneWidget);
      expect(find.text('MIFARE Classic 1K'), findsOneWidget);
      expect(find.text('01:02:03:04'), findsOneWidget);
      expect(find.text('Memory read complete'), findsNothing);
      expect(find.text('NDEF read complete'), findsNothing);
    },
  );

  testWidgets(
    'Memory block values remain selectable and sector failure is explicit',
    (tester) async {
      final memory = NfcMemoryDump(
        totalSectors: 16,
        notice: 'Some sectors rejected the supplied key.',
        sectors: [
          NfcMemorySector(
            index: 0,
            status: NfcSectorStatus.read,
            blocks: [NfcMemoryBlock(0, List.generate(16, (index) => index))],
          ),
          NfcMemorySector(
            index: 1,
            status: NfcSectorStatus.authenticationFailed,
            blocks: [],
          ),
        ],
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.create(Brightness.light),
          home: Scaffold(
            body: SingleChildScrollView(
              child: NfcResultCard(
                result: NfcResult(
                  NfcSessionResult(tag: tagInfo, memory: memory),
                  null,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await reveal(tester, find.text('Inspect memory blocks'));
      await tester.tap(find.text('Inspect memory blocks'));
      await tester.pumpAndSettle();
      await reveal(tester, find.text('Sector 0'));
      await tester.tap(find.text('Sector 0'));
      await tester.pumpAndSettle();
      await reveal(tester, find.text('Block 0'));
      expect(
        selectableBytes('00 01 02 03 04 05 06 07 08 09 0A 0B 0C 0D 0E 0F'),
        findsOneWidget,
      );
      await reveal(tester, find.text('Sector 1'));
      expect(find.text('Authentication failed — not read'), findsOneWidget);
      expect(find.text('Memory read complete'), findsNothing);
    },
  );
  testWidgets('Binary NDEF record remains visible with original bytes', (
    tester,
  ) async {
    final record = NdefCodec.inspect(
      NdefRecord(
        typeNameFormat: TypeNameFormat.unknown,
        type: Uint8List(0),
        identifier: Uint8List(0),
        payload: Uint8List.fromList([0, 255, 128]),
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.create(Brightness.light),
        home: Scaffold(
          body: SingleChildScrollView(
            child: NfcResultCard(
              result: NfcResult(
                NfcSessionResult(tag: tagInfo, records: [record]),
                null,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await reveal(tester, find.text('NDEF content'));
    await tester.tap(find.text('NDEF content'));
    await tester.pumpAndSettle();
    await reveal(tester, find.text('Raw record'));
    await tester.tap(find.text('Raw record'));
    await tester.pumpAndSettle();
    await reveal(tester, find.text('00 FF 80'));
    expect(find.text('00 FF 80'), findsOneWidget);
    expect(
      find.text('No text decoder for this record; raw bytes are available.'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });
  testWidgets(
    'Read screen keeps advanced options hidden and exposes scan help on demand',
    (tester) async {
      await tester.pumpWidget(screen(ControlledNfcService()));
      await tester.pumpAndSettle();
      expect(find.text('Your NFC workspace'), findsNothing);
      expect(find.byType(SwitchListTile), findsNothing);
      expect(find.byType(TextField), findsNothing);
      expect(find.text('Read NFC • 30 seconds'), findsOneWidget);
      await tester.tap(find.byTooltip('Scan help'));
      await tester.pumpAndSettle();
      expect(find.text('How to scan'), findsOneWidget);
    },
  );

  testWidgets(
    'Collapsed read options reopen when a memory key needs correction',
    (tester) async {
      final service = ControlledNfcService();
      await tester.pumpWidget(screen(service));
      await tester.pumpAndSettle();
      await reveal(tester, find.text('Read options'));
      await tester.tap(find.text('Read options'));
      await tester.pumpAndSettle();
      await selectCustomKey(tester);
      await reveal(tester, find.text('Read options'), delta: -180);
      await tester.tap(find.text('Read options'));
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsNothing);
      await reveal(tester, find.text('Read NFC • 30 seconds'), delta: -180);
      await tester.tap(find.text('Read NFC • 30 seconds'));
      await tester.pumpAndSettle();
      await reveal(
        tester,
        find.text('Enter a 12-character hexadecimal key (6 bytes).'),
      );
      expect(find.byType(TextField), findsOneWidget);
      expect(service.calls, 0);
    },
  );

  testWidgets(
    'Results hide technical rows, raw bytes and sector lists until requested',
    (tester) async {
      final scan = NfcSessionResult(
        tag: tagInfo,
        records: [NdefCodec.inspect(NdefRecordFactory.text('Hello'))],
        memory: NfcMemoryDump(
          totalSectors: 16,
          sectors: [
            NfcMemorySector(
              index: 0,
              status: NfcSectorStatus.partial,
              blocks: [NfcMemoryBlock(0, List.filled(16, 0))],
            ),
          ],
        ),
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.create(Brightness.light),
          home: Scaffold(
            body: SingleChildScrollView(
              child: NfcResultCard(result: NfcResult(scan, null)),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Technologies'), findsNothing);
      expect(find.text('Hello'), findsNothing);
      expect(find.text('Sector 0'), findsNothing);
      expect(find.text('Raw record'), findsNothing);
      expect(find.text('Open memory map'), findsOneWidget);
      expect(find.text('Inspect memory blocks'), findsOneWidget);
      await reveal(tester, find.text('NDEF content'));
      await tester.tap(find.text('NDEF content'));
      await tester.pumpAndSettle();
      expect(find.text('Hello'), findsOneWidget);
      expect(find.text('Type (hex)'), findsNothing);
      await tester.tap(find.text('Raw record'));
      await tester.pumpAndSettle();
      expect(find.text('Type (hex)'), findsOneWidget);
    },
  );

  testWidgets('Write result does not imply the tag contains zero records', (
    tester,
  ) async {
    final scan = NfcSessionResult(
      tag: const NfcTagInfo(
        type: 'NDEF tag',
        technologies: ['Ndef'],
        ndefAvailable: true,
      ),
      written: true,
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: NfcResultCard(result: NfcResult(scan, null))),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('0 NDEF records'), findsNothing);
    expect(
      find.text('Switch to Read tag to inspect the written content.'),
      findsOneWidget,
    );
  });
  testWidgets('Scan help remains readable on a narrow large-text screen', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(screen(ControlledNfcService(), textScale: 1.6));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Scan help'));
    await tester.pumpAndSettle();
    expect(find.text('How to scan'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  testWidgets(
    'Authentication failure stays visible without opening the block inspector',
    (tester) async {
      final scan = NfcSessionResult(
        tag: tagInfo,
        memory: NfcMemoryDump(
          totalSectors: 16,
          sectors: [],
          notice: 'No sectors could be authenticated with the supplied key.',
        ),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: NfcResultCard(result: NfcResult(scan, null)),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.text('No sectors could be authenticated with the supplied key.'),
        findsOneWidget,
      );
      expect(find.text('Sector 0'), findsNothing);
    },
  );
  testWidgets(
    'NFC primary button becomes Cancel session without a progress bar',
    (tester) async {
      final service = ControlledNfcService();
      await tester.pumpWidget(screen(service));
      await tester.pumpAndSettle();
      final start = find.widgetWithText(FilledButton, 'Read NFC • 30 seconds');
      final position = tester.getTopLeft(start);
      await tester.tap(start);
      await tester.pump();
      expect(find.byType(LinearProgressIndicator), findsNothing);
      final cancel = find.widgetWithText(FilledButton, 'Cancel session');
      expect(cancel, findsOneWidget);
      expect(tester.getTopLeft(cancel), position);
      await tester.tap(cancel);
      await tester.pumpAndSettle();
      expect(service.cancels, 1);
      expect(find.text('Read NFC • 30 seconds'), findsOneWidget);
    },
  );
}

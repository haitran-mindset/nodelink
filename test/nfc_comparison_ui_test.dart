import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nodelink/app/providers.dart';
import 'package:nodelink/core/services/nfc/nfc.dart';
import 'package:nodelink/features/nfc_scanning/presentation/nfc_comparison_screen.dart';

class Reader extends NfcService {
  Completer<NfcSessionResult>? pending;
  MifareReadRequest? request;
  int cancels = 0;
  @override
  Future<NfcSessionResult> session({
    NdefMessage? write,
    MifareReadRequest? mifare,
    bool formatIfNeeded = false,
    bool verifyAfterWrite = false,
  }) {
    expect(write, isNull);
    request = mifare;
    pending = Completer<NfcSessionResult>();
    return pending!.future;
  }

  @override
  Future<void> cancel() async {
    cancels++;
    if (pending != null && !pending!.isCompleted) {
      pending!.completeError(const NfcReadException('Cancelled'));
    }
  }
}

NfcSessionResult fixture(String uid) => NfcSessionResult(
  tag: NfcTagInfo(
    type: 'MIFARE Classic 1K',
    technologies: const ['MifareClassic'],
    ndefAvailable: false,
    uid: uid,
    sectorCount: 16,
  ),
);
void main() {
  testWidgets(
    'captures two tags and clears stale target on cancelled replacement',
    (tester) async {
      final reader = Reader();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [nfcProvider.overrideWithValue(reader)],
          child: MaterialApp(
            home: NfcComparisonScreen(initialSource: fixture('01:02:03:04')),
          ),
        ),
      );
      await tester.tap(find.text('Read target'));
      await tester.pump();
      expect(reader.request!.copyKey(), List.filled(6, 255));
      reader.pending!.complete(fixture('05:06:07:08'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Matching Classic memory layout'),
        150,
      );
      expect(find.text('Matching Classic memory layout'), findsOneWidget);
      await tester.scrollUntilVisible(find.text('Read target'), -150);
      await tester.ensureVisible(find.text('Read target'));
      await tester.pumpAndSettle();
      expect(() => reader.request!.copyKey(), throwsA(isA<NfcReadException>()));
      await tester.tap(find.text('Read target'));
      await tester.pump();
      expect(find.text('Matching Classic memory layout'), findsNothing);
      await tester.tap(find.text('Cancel session'));
      await tester.pumpAndSettle();
      expect(reader.cancels, 1);
      expect(find.text('UID: 01:02:03:04'), findsOneWidget);
      expect(find.text('UID: 05:06:07:08'), findsNothing);
    },
  );
  testWidgets('leaving active screen cancels its read', (tester) async {
    final reader = Reader();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [nfcProvider.overrideWithValue(reader)],
        child: const MaterialApp(home: NfcComparisonScreen()),
      ),
    );
    await tester.tap(find.text('Read source'));
    await tester.pump();
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
    expect(reader.cancels, 1);
  });
  for (final brightness in Brightness.values) {
    testWidgets('comparison stays usable with narrow large text $brightness', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 700);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final reader = Reader();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [nfcProvider.overrideWithValue(reader)],
          child: MaterialApp(
            theme: ThemeData(brightness: brightness),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: const TextScaler.linear(1.6)),
              child: child!,
            ),
            home: NfcComparisonScreen(initialSource: fixture('01:02:03:04')),
          ),
        ),
      );
      await tester.scrollUntilVisible(find.text('Read target'), 150);
      await tester.ensureVisible(find.text('Read target'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Read target'));
      await tester.pump();
      reader.pending!.complete(fixture('05:06:07:08'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.text('Sector'), 150);
      await tester.scrollUntilVisible(find.text('Block 0'), 100);
      await tester.ensureVisible(find.text('Block 0'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Block 0'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  }
}

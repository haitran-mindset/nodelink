import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nodelink/app/theme/app_theme.dart';
import 'package:nodelink/features/qr_studio/data/qr_image_exporter.dart';
import 'package:nodelink/features/qr_studio/presentation/qr_studio_screen.dart';
import 'package:share_plus/share_plus.dart';

class RecordingExporter extends QrImageExporter {
  int saves = 0;
  int shares = 0;
  bool fail = false;
  @override
  Future<Uint8List> png(String payload) async {
    if (fail) throw Exception('Failed');
    return Uint8List.fromList([1, 2, 3]);
  }

  @override
  Future<bool> save(Uint8List png) async {
    saves++;
    return true;
  }

  @override
  Future<ShareResult> share(Uint8List png, {required ui.Rect origin}) async {
    expect(origin.width, greaterThan(0));
    expect(origin.height, greaterThan(0));
    shares++;
    return const ShareResult('', ShareResultStatus.success);
  }
}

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

Future<void> reveal(WidgetTester tester, Finder finder) async {
  final scrollable = find.byType(Scrollable).first;
  tester.state<ScrollableState>(scrollable).position.jumpTo(0);
  await tester.pumpAndSettle();
  await tester.scrollUntilVisible(
    finder,
    120,
    scrollable: scrollable,
    maxScrolls: 50,
  );
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'camera opens only on request, then shows parsed result and copies raw',
    (tester) async {
      var scans = 0;
      String? copied;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            copied = (call.arguments as Map)['text'] as String;
          }
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
      await tester.pumpWidget(
        app(
          QrStudioScreen(
            scan: (_) async {
              scans++;
              return '{"device":"test"}';
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(scans, 0);
      await reveal(tester, find.widgetWithText(FilledButton, 'Scan QR code'));
      await tester.tap(find.widgetWithText(FilledButton, 'Scan QR code'));
      await tester.pumpAndSettle();
      expect(scans, 1);
      await reveal(tester, find.text('JSON content'));
      expect(find.text('JSON content'), findsOneWidget);
      await reveal(tester, find.text('Copy content'));
      await tester.tap(find.text('Copy content'));
      await tester.pumpAndSettle();
      expect(copied, '{"device":"test"}');
    },
  );

  testWidgets(
    'create, save, share, then editing invalidates generated output',
    (tester) async {
      final exporter = RecordingExporter();
      await tester.pumpWidget(app(QrStudioScreen(exporter: exporter)));
      await tester.tap(find.text('Create'));
      await tester.pumpAndSettle();
      await reveal(tester, find.byType(TextField));
      await tester.enterText(find.byType(TextField), 'Hello QR');
      FocusManager.instance.primaryFocus?.unfocus();
      await reveal(tester, find.text('Generate QR code'));
      await tester.tap(find.text('Generate QR code'));
      await tester.pumpAndSettle();
      await reveal(tester, find.text('Save PNG'));
      await tester.tap(find.text('Save PNG'));
      await tester.pumpAndSettle();
      expect(exporter.saves, 1);
      await tester.tap(find.text('Share PNG'));
      await tester.pumpAndSettle();
      expect(exporter.shares, 1);
      await reveal(tester, find.byType(TextField));
      await tester.enterText(find.byType(TextField), 'Changed');
      await tester.pumpAndSettle();
      expect(find.text('Your QR code'), findsNothing);
    },
  );

  testWidgets('manual malformed JSON remains inspectable with warning', (
    tester,
  ) async {
    await tester.pumpWidget(app(const QrStudioScreen()));
    await reveal(tester, find.text('Enter content manually'));
    await tester.tap(find.text('Enter content manually'));
    await tester.pumpAndSettle();
    await reveal(tester, find.byType(TextField));
    await tester.enterText(find.byType(TextField), '{bad');
    FocusManager.instance.primaryFocus?.unfocus();
    await reveal(tester, find.text('Inspect content'));
    await tester.tap(find.text('Inspect content'));
    await tester.pumpAndSettle();
    await reveal(
      tester,
      find.text('Malformed JSON. Raw content is preserved.'),
    );
    expect(
      find.text('Malformed JSON. Raw content is preserved.'),
      findsOneWidget,
    );
    await reveal(tester, find.text('{bad').last);
    expect(
      find.byWidgetPredicate(
        (widget) => widget is SelectableText && widget.data == '{bad',
      ),
      findsOneWidget,
    );
  });

  testWidgets('export failure shows an actionable error and permits retry', (
    tester,
  ) async {
    final exporter = RecordingExporter()..fail = true;
    await tester.pumpWidget(app(QrStudioScreen(exporter: exporter)));
    await tester.tap(find.text('Create'));
    await tester.pumpAndSettle();
    await reveal(tester, find.byType(TextField));
    await tester.enterText(find.byType(TextField), 'Export me');
    FocusManager.instance.primaryFocus?.unfocus();
    await reveal(tester, find.text('Generate QR code'));
    await tester.tap(find.text('Generate QR code'));
    await tester.pumpAndSettle();
    await reveal(tester, find.text('Save PNG'));
    await tester.tap(find.text('Save PNG'));
    await tester.pumpAndSettle();
    await reveal(tester, find.text('Unable to export QR image. Try again.'));
    expect(find.text('Unable to export QR image. Try again.'), findsOneWidget);
    exporter.fail = false;
    await reveal(tester, find.text('Save PNG'));
    await tester.tap(find.text('Save PNG'));
    await tester.pumpAndSettle();
    expect(exporter.saves, 1);
  });

  for (final brightness in Brightness.values) {
    testWidgets('QR Scan/Create narrow large text ${brightness.name}', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 740);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        app(const QrStudioScreen(), brightness: brightness, scale: 1.6),
      );
      await tester.pumpAndSettle();
      await reveal(tester, find.text('Scan QR code'));
      expect(tester.takeException(), isNull);
      await reveal(tester, find.text('Create'));
      await tester.tap(find.text('Create'));
      await tester.pumpAndSettle();
      await reveal(tester, find.byType(TextField));
      await tester.enterText(find.byType(TextField), 'Offline QR');
      FocusManager.instance.primaryFocus?.unfocus();
      await reveal(tester, find.text('Generate QR code'));
      await tester.tap(find.text('Generate QR code'));
      await tester.pumpAndSettle();
      await reveal(tester, find.text('Share PNG'));
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('PNG has opaque white quiet zone and integer module sizing', (
    tester,
  ) async {
    final bytes = await tester.runAsync(
      () => const QrImageExporter().png('Hello QR'),
    );
    expect(bytes!.take(8), [137, 80, 78, 71, 13, 10, 26, 10]);
    await tester.runAsync(() async {
      final codec = await ui.instantiateImageCodec(bytes);
      final image = (await codec.getNextFrame()).image;
      try {
        final qr = QrImageExporter.code('Hello QR');
        expect(image.width, (qr.moduleCount + 8) * 8);
        expect(image.height, image.width);
        final data = (await image.toByteData(
          format: ui.ImageByteFormat.rawRgba,
        ))!;
        for (final point in [
          const Offset(0, 0),
          const Offset(31, 31),
          const Offset(32, 32),
        ]) {
          final offset =
              (point.dy.toInt() * image.width + point.dx.toInt()) * 4;
          final expected = point.dx == 32
              ? [0, 0, 0, 255]
              : [255, 255, 255, 255];
          expect(data.buffer.asUint8List(offset, 4), expected);
        }
      } finally {
        image.dispose();
        codec.dispose();
      }
    });
  });
}

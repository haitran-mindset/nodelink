import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:nodelink/features/qr_studio/presentation/qr_camera_screen.dart';

class CameraPlatform extends MobileScannerPlatform {
  final captures = StreamController<BarcodeCapture?>.broadcast();
  int starts = 0;
  int stops = 0;
  int disposals = 0;
  bool denied = false;
  Completer<void>? stopGate;
  StartOptions? options;
  @override
  Stream<BarcodeCapture?> get barcodesStream => captures.stream;
  @override
  Stream<TorchState> get torchStateStream =>
      Stream.value(TorchState.unavailable);
  @override
  Stream<double> get zoomScaleStateStream => Stream.value(1);
  @override
  Widget buildCameraView() => const SizedBox.expand();
  @override
  Future<MobileScannerViewAttributes> start(StartOptions startOptions) async {
    starts++;
    options = startOptions;
    if (denied) {
      throw const MobileScannerException(
        errorCode: MobileScannerErrorCode.permissionDenied,
      );
    }
    return const MobileScannerViewAttributes(
      cameraDirection: CameraFacing.back,
      currentTorchMode: TorchState.unavailable,
      size: Size(200, 200),
    );
  }

  @override
  Future<void> stop() async {
    stops++;
    await stopGate?.future;
  }

  @override
  Future<void> dispose() async {
    disposals++;
  }
}

void main() {
  late CameraPlatform platform;
  late MobileScannerPlatform previous;
  setUp(() {
    previous = MobileScannerPlatform.instance;
    platform = CameraPlatform();
    MobileScannerPlatform.instance = platform;
  });
  tearDown(() async {
    await platform.captures.close();
    MobileScannerPlatform.instance = previous;
  });

  testWidgets(
    'camera QR-only, pauses in background and disposes after leaving',
    (tester) async {
      await tester.pumpWidget(const MaterialApp(home: QrCameraScreen()));
      await tester.pumpAndSettle();
      expect(platform.starts, 1);
      expect(platform.options!.formats, [BarcodeFormat.qrCode]);
      tester.binding.handleAppLifecycleStateChanged(
        AppLifecycleState.inactive,
      );
      await tester.pumpAndSettle();
      expect(platform.stops, 1);
      tester.binding.handleAppLifecycleStateChanged(
        AppLifecycleState.resumed,
      );
      await tester.pumpAndSettle();
      expect(platform.starts, 2);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
      expect(platform.disposals, 1);
    },
  );

  testWidgets(
    'permission denial offers retry and settings instead of a dead end',
    (tester) async {
      platform.denied = true;
      await tester.pumpWidget(const MaterialApp(home: QrCameraScreen()));
      await tester.pumpAndSettle();
      expect(find.text('Open settings'), findsOneWidget);
      expect(find.text('Try again'), findsOneWidget);
      platform.denied = false;
      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(platform.starts, 2);
      expect(find.text('Try again'), findsNothing);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    },
  );

  testWidgets(
    'cancel during capture stop never pops the underlying Studio route',
    (tester) async {
      final navigator = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        MaterialApp(navigatorKey: navigator, home: const Text('Overview')),
      );
      unawaited(
        navigator.currentState!.push(
          MaterialPageRoute<void>(
            builder: (_) => const Scaffold(body: Text('Studio route')),
          ),
        ),
      );
      await tester.pumpAndSettle();
      String? result;
      unawaited(
        navigator.currentState!
            .push<String>(
              MaterialPageRoute(builder: (_) => const QrCameraScreen()),
            )
            .then((raw) {
              result = raw;
            }),
      );
      await tester.pumpAndSettle();
      platform.stopGate = Completer<void>();
      platform.captures.add(
        const BarcodeCapture(barcodes: [Barcode(rawValue: 'QR content')]),
      );
      await tester.pump();
      await tester.tap(find.text('Cancel scan'));
      await tester.pump();
      platform.stopGate!.complete();
      await tester.pumpAndSettle();
      expect(result, isNull);
      expect(find.text('Studio route'), findsOneWidget);
      expect(navigator.currentState!.canPop(), isTrue);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    },
  );
}

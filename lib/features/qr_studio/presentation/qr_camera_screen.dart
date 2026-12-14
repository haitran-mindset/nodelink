import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:permission_handler/permission_handler.dart';

class QrCameraScreen extends StatefulWidget {
  const QrCameraScreen({super.key});

  @override
  State<QrCameraScreen> createState() => _QrCameraScreenState();
}

class _QrCameraScreenState extends State<QrCameraScreen>
    with WidgetsBindingObserver {
  final _controller = MobileScannerController(
    autoStart: false,
    formats: const [BarcodeFormat.qrCode],
    detectionSpeed: DetectionSpeed.noDuplicates,
  );
  Future<void> _pending = Future.value();
  bool _finished = false;
  bool _disposed = false;
  bool _analyzingImage = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) => _camera(true));
  }

  void _camera(bool start) {
    _pending = _pending.then((_) async {
      if (_disposed) return;
      try {
        if (start && !_finished) {
          await _controller.start();
          final error = _controller.value.error;
          if (error != null) throw error;
        } else {
          await _controller.stop();
        }
        if (mounted && _error != null) setState(() => _error = null);
      } on MobileScannerException catch (error) {
        if (mounted) setState(() => _error = _message(error));
      } on Exception {
        if (mounted) setState(() => _error = 'Camera unavailable. Try again.');
      }
    });
  }

  String _message(MobileScannerException error) =>
      error.errorCode == MobileScannerErrorCode.permissionDenied
      ? 'Camera permission is required. Enable it in Settings, then try again.'
      : 'Camera unavailable on this device. You can enter content manually.';

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _camera(state == AppLifecycleState.resumed);
  }

  void _capture(BarcodeCapture capture) {
    if (_finished || _disposed) return;
    for (final barcode in capture.barcodes) {
      final raw = barcode.rawValue;
      if (raw == null || raw.isEmpty) continue;
      _finished = true;
      _camera(false);
      unawaited(
        _pending.then((_) {
          if (mounted && ModalRoute.of(context)?.isCurrent == true) {
            Navigator.of(context).pop(raw);
          }
        }),
      );
      break;
    }
  }

  Future<void> _scanFromImage() async {
    if (_analyzingImage || _finished || _disposed) return;
    setState(() {
      _analyzingImage = true;
      _error = null;
    });
    try {
      final files = await FilePicker.pickFiles(
        dialogTitle: 'Select QR code image',
        type: FileType.image,
      );
      if (!mounted || files.isEmpty) return;
      final path = files.single.path;
      if (path == null) {
        setState(() => _error = 'Unable to read the selected image.');
        return;
      }
      final capture = await _controller.analyzeImage(path);
      if (!mounted) return;
      if (capture == null || capture.barcodes.isEmpty) {
        setState(() => _error = 'No QR code found in the selected image.');
        return;
      }
      _capture(capture);
    } on Exception {
      if (mounted) {
        setState(() => _error = 'Unable to decode the selected image.');
      }
    } finally {
      if (mounted) setState(() => _analyzingImage = false);
    }
  }

  @override
  void dispose() {
    _disposed = true;
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_pending.then((_) => _controller.dispose()));
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => PopScope<String>(
    onPopInvokedWithResult: (didPop, _) {
      if (didPop) {
        _finished = true;
        _camera(false);
      }
    },
    child: Scaffold(
      appBar: AppBar(
        title: const Text('Scan QR code'),
        actions: [
          ValueListenableBuilder<MobileScannerState>(
            valueListenable: _controller,
            builder: (_, state, _) {
              final available =
                  state.torchState != TorchState.unavailable && state.isRunning;
              final on = state.torchState == TorchState.on;
              return IconButton(
                tooltip: on ? 'Turn off flash' : 'Turn on flash',
                onPressed: available
                    ? () => unawaited(_controller.toggleTorch())
                    : null,
                icon: Icon(
                  on ? Icons.flash_on_rounded : Icons.flash_off_rounded,
                ),
              );
            },
          ),
          IconButton(
            tooltip: 'Scan from image',
            onPressed: _analyzingImage ? null : _scanFromImage,
            icon: const Icon(Icons.photo_library_outlined),
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: MobileScanner(
                controller: _controller,
                useAppLifecycleState: false,
                onDetect: _capture,
                onDetectError: (_, _) {
                  if (mounted) {
                    setState(() => _error = 'Unable to decode this QR code.');
                  }
                },
                errorBuilder: (_, error) => Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(_message(error), textAlign: TextAlign.center),
                  ),
                ),
                overlayBuilder: (_, _) => Center(
                  child: Container(
                    width: 200,
                    height: 200,
                    decoration: BoxDecoration(
                      border: Border.all(color: Colors.white70, width: 2),
                      borderRadius: BorderRadius.circular(20),
                    ),
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    _error ?? 'Point the camera at one QR code. Scanning stays offline.',
                  ),
                  if (_error != null)
                    Wrap(
                      spacing: 12,
                      children: [
                        TextButton(
                          onPressed: () => _camera(true),
                          child: const Text('Try again'),
                        ),
                        const TextButton(
                          onPressed: openAppSettings,
                          child: Text('Open settings'),
                        ),
                      ],
                    ),
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton(
                      onPressed: () => Navigator.of(context).pop(),
                      child: const Text('Cancel scan'),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

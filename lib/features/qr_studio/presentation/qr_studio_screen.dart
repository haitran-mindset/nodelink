import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../../core/services/qr/qr_ndef_bridge.dart';
import '../../../core/services/qr/qr_payload.dart';
import '../../../shared/widgets/app_snackbar.dart';
import '../../../shared/widgets/page_frame.dart';
import '../../../shared/widgets/ui_components.dart';
import '../../nfc_scanning/presentation/nfc_clone_screen.dart';
import '../data/qr_image_exporter.dart';
import 'qr_camera_screen.dart';
import 'qr_payload_form.dart';

class QrStudioScreen extends StatefulWidget {
  const QrStudioScreen({
    super.key,
    this.scan,
    this.exporter = const QrImageExporter(),
    this.initialGenerated,
  });

  final Future<String?> Function(BuildContext context)? scan;
  final QrImageExporter exporter;
  final String? initialGenerated;

  @override
  State<QrStudioScreen> createState() => _QrStudioScreenState();
}

class _QrStudioScreenState extends State<QrStudioScreen> {
  final _manual = TextEditingController();
  bool _create = false;
  bool _printHighRes = false;
  bool _scanning = false;
  bool _exporting = false;
  QrInspection? _scanned;
  String? _generated;
  String? _error;

  @override
  void initState() {
    super.initState();
    if (widget.initialGenerated != null &&
        widget.initialGenerated!.trim().isNotEmpty) {
      _create = true;
      _generated = widget.initialGenerated;
    }
  }

  @override
  void dispose() {
    _manual.dispose();
    super.dispose();
  }

  void _inspect(String raw) {
    try {
      final result = QrPayloadCodec.inspect(raw);
      setState(() {
        _scanned = result;
        _error = null;
      });
    } on FormatException catch (error) {
      setState(() {
        _scanned = null;
        _error = error.message;
      });
    }
  }

  Future<void> _scan() async {
    if (_scanning) return;
    setState(() {
      _scanning = true;
      _error = null;
    });
    try {
      final raw =
          await (widget.scan?.call(context) ??
              Navigator.of(context).push<String>(
                MaterialPageRoute(builder: (_) => const QrCameraScreen()),
              ));
      if (mounted && raw != null) _inspect(raw);
    } on Exception {
      if (mounted) {
        setState(
          () => _error = 'Unable to start camera. Enter content manually.',
        );
      }
    } finally {
      if (mounted) setState(() => _scanning = false);
    }
  }

  Future<void> _copy(String raw) async {
    try {
      await Clipboard.setData(ClipboardData(text: raw));
      if (mounted) _notice('Content copied.');
    } on Exception {
      if (mounted) _notice('Unable to copy content.');
    }
  }

  void _notice(String message, {bool isError = false}) {
    if (isError) {
      AppSnackBar.error(context, message);
    } else {
      AppSnackBar.success(context, message);
    }
  }

  void _openInNfc(String raw) {
    try {
      final scan = QrNdefBridge.toNfcScan(raw);
      Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (_) => NfcCloneScreen(
            sourceScan: scan,
            sourceLabel: scan.tag.type,
          ),
        ),
      );
    } on FormatException catch (error) {
      setState(() => _error = error.message);
    }
  }

  Future<void> _export(BuildContext buttonContext, {required bool save}) async {
    final raw = _generated;
    if (raw == null || _exporting) return;
    final box = buttonContext.findRenderObject() as RenderBox;
    final origin = box.localToGlobal(Offset.zero) & box.size;
    setState(() {
      _exporting = true;
      _error = null;
    });
    try {
      final png = _printHighRes
          ? await widget.exporter.pngPrint(raw)
          : await widget.exporter.png(raw);
      if (!mounted) return;
      if (save) {
        final saved = await widget.exporter.save(png);
        if (mounted && saved) _notice('QR image saved.');
      } else {
        await widget.exporter.share(png, origin: origin);
      }
    } on Exception {
      if (mounted) {
        setState(() => _error = 'Unable to export QR image. Try again.');
      }
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return PageFrame(
      title: 'QR Studio',
      children: [
        Text('Scan, understand, create.', style: theme.textTheme.headlineSmall),
        const Text(
          'Inspect QR content or create a code to save and share. Everything is processed offline.',
        ),
        SegmentedButton<bool>(
          segments: const [
            ButtonSegment(
              value: false,
              icon: Icon(Icons.qr_code_scanner_rounded),
              label: Text('Scan'),
            ),
            ButtonSegment(
              value: true,
              icon: Icon(Icons.qr_code_2_rounded),
              label: Text('Create'),
            ),
          ],
          selected: {_create},
          onSelectionChanged: _exporting
              ? null
              : (value) => setState(() {
                  _create = value.first;
                  _generated = null;
                  _error = null;
                }),
        ),
        if (!_create) ...[
          SurfacePanel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Icon(
                  Icons.qr_code_scanner_rounded,
                  size: 52,
                  color: theme.colorScheme.primary,
                ),
                const SizedBox(height: 16),
                Text(
                  'Read a QR code',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.titleLarge,
                ),
                const SizedBox(height: 8),
                const Text(
                  'Text, links, JSON, Wi-Fi and contacts.',
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 20),
                FilledButton.icon(
                  onPressed: _scanning ? null : _scan,
                  icon: const Icon(Icons.camera_alt_outlined),
                  label: const Text('Scan QR code'),
                ),
                const SizedBox(height: 8),
                ExpansionTile(
                  tilePadding: EdgeInsets.zero,
                  title: const Text('Enter content manually'),
                  children: [
                    TextField(
                      controller: _manual,
                      maxLines: 4,
                      maxLength: 65536,
                      decoration: const InputDecoration(
                        labelText: 'QR content',
                        alignLabelWithHint: true,
                      ),
                    ),
                    const SizedBox(height: 12),
                    OutlinedButton(
                      onPressed: () => _inspect(_manual.text),
                      child: const Text('Inspect content'),
                    ),
                  ],
                ),
              ],
            ),
          ),
          if (_scanned != null) _inspection(_scanned!),
        ] else ...[
          QrPayloadForm(
            enabled: !_exporting,
            onChanged: () => setState(() {
              _generated = null;
              _error = null;
            }),
            onGenerate: (payload) {
              try {
                QrImageExporter.code(payload);
                setState(() {
                  _generated = payload;
                  _error = null;
                });
                FocusManager.instance.primaryFocus?.unfocus();
              } on FormatException catch (error) {
                setState(() => _error = error.message);
              }
            },
          ),
          if (_generated != null)
            SurfacePanel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const SectionTitle('Your QR code'),
                  const SizedBox(height: 16),
                  Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 280),
                      child: LayoutBuilder(
                        builder: (_, constraints) {
                          final qr = QrImageExporter.code(
                            _generated!,
                            errorCorrectionLevel: _printHighRes
                                ? QrErrorCorrectLevel.H
                                : QrErrorCorrectLevel.M,
                          );
                          final size = constraints.maxWidth;
                          return Semantics(
                            label: 'Generated QR code',
                            image: true,
                            child: QrImageView.withQr(
                              qr: qr,
                              size: size,
                              padding: EdgeInsets.all(
                                size * 4 / (qr.moduleCount + 8),
                              ),
                              backgroundColor: Colors.white,
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Print HD (High error correction)'),
                    subtitle: const Text(
                      'Sharper 2× PNG with 30% damage tolerance for plastic cards',
                    ),
                    value: _printHighRes,
                    onChanged: _exporting
                        ? null
                        : (v) {
                            try {
                              if (v) {
                                QrImageExporter.code(
                                  _generated!,
                                  errorCorrectionLevel: QrErrorCorrectLevel.H,
                                );
                              }
                              setState(() {
                                _printHighRes = v;
                                _error = null;
                              });
                            } on FormatException catch (error) {
                              setState(() => _error = error.message);
                            }
                          },
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 12,
                    runSpacing: 8,
                    alignment: WrapAlignment.center,
                    children: [
                      Builder(
                        builder: (buttonContext) => FilledButton.icon(
                          onPressed: _exporting
                              ? null
                              : () => _export(buttonContext, save: true),
                          icon: const Icon(Icons.download_rounded),
                          label: const Text('Save PNG'),
                        ),
                      ),
                      Builder(
                        builder: (buttonContext) => OutlinedButton.icon(
                          onPressed: _exporting
                              ? null
                              : () => _export(buttonContext, save: false),
                          icon: const Icon(Icons.share_outlined),
                          label: const Text('Share PNG'),
                        ),
                      ),
                      OutlinedButton.icon(
                        onPressed: _exporting
                            ? null
                            : () => _openInNfc(_generated!),
                        icon: const Icon(Icons.nfc_rounded),
                        label: const Text('Write to NFC'),
                      ),
                    ],
                  ),
                  if (_exporting)
                    const Padding(
                      padding: EdgeInsets.only(top: 12),
                      child: Text(
                        'Exporting image…',
                        textAlign: TextAlign.center,
                      ),
                    ),
                  ExpansionTile(
                    title: const Text('Encoded content'),
                    children: [
                      SelectableText(_generated!),
                      TextButton.icon(
                        onPressed: () => _copy(_generated!),
                        icon: const Icon(Icons.copy),
                        label: const Text('Copy content'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
        ],
        if (_error != null) InfoNotice(message: _error!, isError: true),
      ],
    );
  }

  Widget _inspection(QrInspection result) => SurfacePanel(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionTitle('${result.kind.label} content'),
        const SizedBox(height: 8),
        Text('${result.byteLength} UTF-8 bytes'),
        if (result.warning != null) ...[
          const SizedBox(height: 12),
          InfoNotice(message: result.warning!),
        ],
        for (final field in result.fields.entries)
          Padding(
            padding: const EdgeInsets.only(top: 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(field.key, style: Theme.of(context).textTheme.labelLarge),
                const SizedBox(height: 4),
                SelectableText(field.value),
              ],
            ),
          ),
        const SizedBox(height: 16),
        const Divider(),
        const Text('Raw content'),
        const SizedBox(height: 8),
        SelectableText(result.raw),
        const SizedBox(height: 12),
        Wrap(
          spacing: 12,
          runSpacing: 8,
          children: [
            FilledButton.icon(
              onPressed: () => _openInNfc(result.raw),
              icon: const Icon(Icons.nfc_rounded),
              label: const Text('Write to NFC'),
            ),
            OutlinedButton.icon(
              onPressed: () => _copy(result.raw),
              icon: const Icon(Icons.copy),
              label: const Text('Copy content'),
            ),
          ],
        ),
      ],
    ),
  );
}

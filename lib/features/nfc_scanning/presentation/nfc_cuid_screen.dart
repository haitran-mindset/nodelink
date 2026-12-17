import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/providers.dart';
import '../../../core/errors/error_message.dart';
import '../../../core/services/nfc/nfc.dart';
import '../../../shared/widgets/page_frame.dart';
import '../../../shared/widgets/ui_components.dart';

class NfcCuidScreen extends ConsumerStatefulWidget {
  const NfcCuidScreen({super.key, this.sourceScan, this.keyProfile});

  final NfcSessionResult? sourceScan;
  final MifareKeyProfile? keyProfile;

  @override
  ConsumerState<NfcCuidScreen> createState() => _NfcCuidScreenState();
}

class _NfcCuidScreenState extends ConsumerState<NfcCuidScreen> {
  final _bytes = TextEditingController();
  final _uid = TextEditingController();
  final _key = TextEditingController(text: 'FFFFFFFFFFFF');
  late final NfcService _nfc;
  MifareKeyType _keyType = MifareKeyType.a;
  bool _running = false;
  String? _message;
  String? _inputError;
  bool _failed = false;
  bool _success = false;
  bool _reading = false;
  bool _advanced = false;
  bool _supportsUidEdit = false;
  String? _loadedUid;

  bool _hasBlock = false;

  @override
  void initState() {
    super.initState();
    _nfc = ref.read(nfcProvider);
    final profile = widget.keyProfile;
    if (profile != null) {
      _key.text = profile.defaultKeyHex;
      _keyType = profile.defaultKeyType;
      for (final entry in profile.sectorKeys) {
        if (entry.sector == 0) {
          _key.text = entry.keyHex;
          _keyType = entry.keyType;
        }
      }
    }
    _fillBlock0(widget.sourceScan);
  }

  @override
  void dispose() {
    if (_running) unawaited(_nfc.cancel());
    _bytes.dispose();
    _uid.dispose();
    _key.dispose();
    super.dispose();
  }

  bool _fillBlock0(NfcSessionResult? scan) {
    for (final sector in scan?.memory?.sectors ?? <NfcMemorySector>[]) {
      if (sector.index != 0) continue;
      for (final block in sector.blocks) {
        if (block.index == 0 && block.isRead && block.bytes.length == 16) {
          _hasBlock = true;
          _bytes.text = NfcDataTools.display(block.bytes, NfcByteFormat.hex);
          _loadedUid = scan?.tag.uid;
          _supportsUidEdit = false;
          try {
            final uid = NfcDataTools.parse(_loadedUid ?? '', NfcByteFormat.hex);
            _supportsUidEdit =
                uid.length == 4 &&
                List.generate(
                  4,
                  (i) => uid[i] == block.bytes[i],
                ).every((v) => v);
          } on FormatException {
            // Unknown UID layouts remain available through the raw editor.
          }
          _uid.text = _supportsUidEdit
              ? NfcDataTools.display(
                  block.bytes.take(4).toList(),
                  NfcByteFormat.hex,
                )
              : '';
          _advanced = !_supportsUidEdit;
          _inputError = null;
          _success = false;
          _message = null;
          return true;
        }
      }
    }
    return false;
  }

  Future<void> _read() async {
    try {
      final keys = MifareReadRequest.fromHex(_key.text, keyType: _keyType);
      setState(() {
        _running = true;
        _reading = true;
        _failed = false;
        _success = false;
        _message =
            'Hold the card against the back of your phone while reading.';
      });
      final result = await _nfc.session(mifare: keys);
      if (!mounted) return;
      setState(() {
        if (!_fillBlock0(result)) {
          _failed = true;
          _message = 'Could not read card data. Check the key in Card connection and try again.';
        }
      });
    } catch (error) {
      if (mounted) {
        setState(() {
          _failed = true;
          _message = formatUserError(error);
        });
      }
    } finally {
      if (mounted) setState(() => _running = false);
    }
  }

  void _editUid(String value) {
    setState(() {
      _success = false;
      _message = null;
      try {
        final uid = NfcDataTools.parse(value, NfcByteFormat.hex);
        if (uid.length != 4) throw const FormatException();
        final bytes = NfcDataTools.parse(_bytes.text, NfcByteFormat.hex);
        bytes.setRange(0, 4, uid);
        bytes[4] = uid.reduce((a, b) => a ^ b);
        _bytes.text = NfcDataTools.display(bytes, NfcByteFormat.hex);
        _inputError = null;
      } on FormatException {
        _inputError =
            'Enter 8 HEX characters (0–9, A–F), for example: 01 02 03 04.';
      }
    });
  }

  Future<void> _write() async {
    try {
      final bytes = NfcDataTools.parse(_bytes.text, NfcByteFormat.hex);
      if (bytes.length != 16) {
        throw const FormatException(
          'Block 0 must contain exactly 16 HEX bytes.',
        );
      }
      setState(() {
        _running = true;
        _reading = false;
        _failed = false;
        _success = false;
        _message = 'Remove the source card, then tap the target card to check its UID.';
      });
      final target = await _nfc.identifyCuidTarget();
      if (!mounted) return;
      final targetUid = target.tag.uid!;
      final sourceUid = _loadedUid;
      if (sourceUid != null &&
          sourceUid.replaceAll(RegExp(r'[:\s-]'), '').toUpperCase() ==
              targetUid.replaceAll(RegExp(r'[:\s-]'), '').toUpperCase()) {
        throw const NfcReadException(
          'The target UID matches the source UID. Remove the source card and try again.',
        );
      }

      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Confirm target card'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Source UID: ${sourceUid ?? 'Unknown'}'),
                Text('Target UID before writing: $targetUid'),
                const SizedBox(height: 12),
                const Text('Block 0 to write'),
                SelectableText(NfcDataTools.display(bytes, NfcByteFormat.hex)),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Confirm write'),
            ),
          ],
        ),
      );
      if (!mounted) return;
      if (confirmed != true) {
        setState(() => _message = null);
        return;
      }

      final keys = MifareReadRequest.fromHex(_key.text, keyType: _keyType);
      setState(() {
        _message = 'Tap the confirmed target card again and hold it until verification finishes.';
      });
      await _nfc.writeCuidBlock0(
        bytes,
        keys: keys,
        expectedTargetUid: targetUid,
      );
      if (mounted) {
        setState(() {
          _success = true;
          _message = 'Card written and verified. Remove the card and scan it again to check its new UID.';
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _failed = true;
          _message = formatUserError(error);
        });
      }
    } finally {
      if (mounted) setState(() => _running = false);
    }
  }

  Widget _sessionFeedback() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (_message != null) ...[
        const SizedBox(height: 12),
        Semantics(
          liveRegion: true,
          child: InfoNotice(
            message: _message!,
            isError: _failed,
            isSuccess: _success,
          ),
        ),
      ],
      if (_running) ...[
        const SizedBox(height: 12),
        const LinearProgressIndicator(),
        TextButton(onPressed: _nfc.cancel, child: const Text('Cancel')),
      ],
    ],
  );

  @override
  Widget build(BuildContext context) => PageFrame(
    title: 'Change card ID',
    children: [
      const Text(
        'Read the source card as a template. Enter a new card ID, then confirm the compatible CUID card you want to write to.',
      ),
      SurfacePanel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SectionTitle(
              '1. Read card',
              trailing: Icon(
                _hasBlock ? Icons.check_circle_outline : Icons.nfc,
                color: Theme.of(context).colorScheme.primary,
              ),
            ),
            const SizedBox(height: 12),
            if (_hasBlock) ...[
              DetailRow(
                label: 'Scanned UID',
                value: _loadedUid ?? 'Unknown',
              ),
              const Text(
                'Block 0 is loaded. Edit it now or read another card.',
              ),
            ] else
              const Text(
                'Hold the card against the back of your phone to read its data. The default key is prefilled.',
              ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: _running ? null : _read,
              icon: const Icon(Icons.nfc),
              label: Text(
                _reading && _running
                    ? 'Reading card…'
                    : _hasBlock
                    ? 'Read another card'
                    : 'Read card',
              ),
            ),
            if (_reading || !_hasBlock) _sessionFeedback(),
            ExpansionTile(
              key: const ValueKey('cuid-connection'),
              tilePadding: EdgeInsets.zero,
              title: const Text('Card connection'),
              subtitle: const Text(
                'Change the key if reading or writing fails',
              ),
              children: [
                TextField(
                  key: const ValueKey('cuid-key'),
                  controller: _key,
                  enabled: !_running,
                  obscureText: true,
                  autocorrect: false,
                  enableSuggestions: false,
                  decoration: const InputDecoration(labelText: 'Sector 0 key'),
                ),
                const SizedBox(height: 12),
                SegmentedButton<MifareKeyType>(
                  segments: const [
                    ButtonSegment(value: MifareKeyType.a, label: Text('Key A')),
                    ButtonSegment(value: MifareKeyType.b, label: Text('Key B')),
                  ],
                  selected: {_keyType},
                  onSelectionChanged: _running
                      ? null
                      : (values) => setState(() => _keyType = values.single),
                ),
                const SizedBox(height: 12),
              ],
            ),
          ],
        ),
      ),
      if (_hasBlock)
        SurfacePanel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SectionTitle('2. Edit UID'),
              const SizedBox(height: 12),
              if (_supportsUidEdit && !_advanced) ...[
                TextField(
                  key: const ValueKey('cuid-uid'),
                  controller: _uid,
                  enabled: !_running,
                  autocorrect: false,
                  enableSuggestions: false,
                  textCapitalization: TextCapitalization.characters,
                  onChanged: _editUid,
                  decoration: InputDecoration(
                    labelText: 'UID to write',
                    hintText: '01 02 03 04',
                    helperText: '4 bytes • BCC updates automatically when the UID changes',
                    errorText: _inputError,
                  ),
                ),
                const SizedBox(height: 12),
                const Text(
                  'All other bytes are preserved from the scanned data.',
                ),
              ] else if (!_supportsUidEdit)
                const Text(
                  'A 4-byte UID layout could not be confirmed. Read the card again or edit the full block in advanced mode.',
                ),
              SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                title: const Text('Edit full block 0'),
                subtitle: const Text('Advanced · 16 HEX bytes'),
                value: _advanced,
                onChanged:
                    _running ||
                        !_supportsUidEdit ||
                        (_advanced && _inputError != null)
                    ? null
                    : (value) => setState(() {
                        _advanced = value;
                        _inputError = null;
                        _success = false;
                        _message = null;
                        if (!value) {
                          _uid.text = NfcDataTools.display(
                            NfcDataTools.parse(
                              _bytes.text,
                              NfcByteFormat.hex,
                            ).take(4).toList(),
                            NfcByteFormat.hex,
                          );
                          _editUid(_uid.text);
                        }
                      }),
              ),
              if (_advanced) ...[
                const InfoNotice(
                  message: 'This mode writes your bytes exactly as entered without recalculating BCC. Incorrect data may make the card unreadable.',
                ),
                const SizedBox(height: 12),
                TextField(
                  key: const ValueKey('cuid-block'),
                  controller: _bytes,
                  enabled: !_running,
                  minLines: 2,
                  maxLines: 3,
                  autocorrect: false,
                  enableSuggestions: false,
                  onChanged: (value) => setState(() {
                    _success = false;
                    _message = null;
                    try {
                      if (NfcDataTools.parse(value, NfcByteFormat.hex).length !=
                          16) {
                        throw const FormatException();
                      }
                      _inputError = null;
                    } on FormatException {
                      _inputError = 'Enter exactly 16 HEX bytes.';
                    }
                  }),
                  decoration: InputDecoration(
                    labelText: 'Block 0 (16 HEX bytes)',
                    errorText: _inputError,
                  ),
                ),
              ],
            ],
          ),
        ),
      if (_hasBlock)
        SurfacePanel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SectionTitle('3. Confirm and write target'),
              const SizedBox(height: 12),
              if (_supportsUidEdit && !_advanced)
                DetailRow(
                  label: 'UID to write',
                  value: _uid.text.toUpperCase(),
                ),
              const Text(
                'Use a compatible CUID card and an Android phone with MIFARE Classic support. The key in Card connection must match the target card.',
              ),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: _running || _inputError != null ? null : _write,
                icon: const Icon(Icons.contactless_outlined),
                label: Text(
                  _running && !_reading
                      ? 'Target card session…'
                      : 'Scan target card',
                ),
              ),
              if (!_reading) _sessionFeedback(),
            ],
          ),
        ),
    ],
  );
}

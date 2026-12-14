import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/providers.dart';
import '../../../core/services/nfc/nfc.dart';
import '../../../shared/widgets/app_select.dart';
import '../../../shared/widgets/ui_components.dart';
import 'widgets/nfc_memory_bytes.dart';
import '../data/nfc_history_repository.dart';
import 'nfc_history_screen.dart';

/// Captures two read-only snapshots. No credentials are persisted.
class NfcComparisonScreen extends ConsumerStatefulWidget {
  const NfcComparisonScreen({super.key, this.initialSource});
  final NfcSessionResult? initialSource;

  @override
  ConsumerState<NfcComparisonScreen> createState() =>
      _NfcComparisonScreenState();
}

class _NfcComparisonScreenState extends ConsumerState<NfcComparisonScreen> {
  late final NfcService _service;
  final _key = TextEditingController();
  final _scans = <NfcSessionResult?>[null, null];
  final _origins = <String?>[null, null];
  int? _active;
  int _sector = 0;
  bool _custom = false;
  MifareKeyType _keyType = MifareKeyType.a;
  String? _error;

  @override
  void initState() {
    super.initState();
    _service = ref.read(nfcProvider);
    if (widget.initialSource?.written == false) {
      _scans[0] = widget.initialSource;
      _origins[0] = 'NFC Studio scan';
    }
  }

  @override
  void dispose() {
    if (_active != null) unawaited(_service.cancel());
    _key.dispose();
    super.dispose();
  }

  Future<void> _read(int slot) async {
    if (_active != null) return;
    MifareReadRequest? request;
    try {
      request = _custom
          ? MifareReadRequest.fromHex(_key.text, keyType: _keyType)
          : MifareReadRequest.factoryDefault(keyType: _keyType);
    } on NfcReadException catch (error) {
      setState(() => _error = error.message);
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _active = slot;
      _scans[slot] = null;
      _origins[slot] = null;
      _error = null;
      _sector = 0;
    });
    try {
      final scan = await _service.session(mifare: request);
      if (mounted && !scan.written) {
        setState(() {
          _scans[slot] = scan;
          _origins[slot] = 'Live scan';
        });
      }
    } catch (error) {
      if (mounted) {
        setState(
          () => _error = error is NfcReadException
              ? error.message
              : 'Unable to read this tag. Try again.',
        );
      }
    } finally {
      request.clear();
      if (mounted) {
        _key.clear();
        setState(() => _active = null);
      }
    }
  }

  Future<void> _loadSaved(int slot) async {
    final entry = await Navigator.push<NfcHistoryEntry>(
      context,
      MaterialPageRoute(
        builder: (_) => const NfcHistoryScreen(selecting: true),
      ),
    );
    if (!mounted || entry == null || _active != null) return;
    setState(() {
      _scans[slot] = entry.scan;
      _origins[slot] = '${entry.originLabel} · ${entry.name}';
      _sector = 0;
      _error = null;
    });
  }

  Widget _snapshot(int slot) {
    final scan = _scans[slot];
    final label = slot == 0 ? 'Source' : 'Target';
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(label, style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 8),
            Text(scan?.tag.type ?? 'No tag captured'),
            if (_origins[slot] != null) Text(_origins[slot]!),
            Text('UID: ${scan?.tag.uid ?? 'Not reported'}'),
            if (scan != null) ...[
              Text(NfcReadCoverage.inspect(scan).label),
              if (scan.notice != null) Text(scan.notice!),
              if (NfcReadCoverage.inspect(scan).hasInvalidData)
                const Text(
                  'Inconsistent memory data excluded from comparison.',
                ),
            ],
            const SizedBox(height: 12),
            FilledButton.tonalIcon(
              onPressed: _active == slot
                  ? _service.cancel
                  : _active != null
                  ? null
                  : () => _read(slot),
              icon: Icon(_active == slot ? Icons.close : Icons.nfc),
              label: Text(
                _active == slot
                    ? 'Cancel session'
                    : 'Read ${label.toLowerCase()}',
              ),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: _active != null ? null : () => _loadSaved(slot),
              icon: const Icon(Icons.folder_open),
              label: Text('Load saved ${label.toLowerCase()}'),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final comparison = _scans.every((scan) => scan != null)
        ? NfcTagComparison.compare(_scans[0]!, _scans[1]!)
        : null;
    return Scaffold(
      appBar: AppBar(title: const Text('Compare NFC tags')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text(
            'Read two tags to compare their reported structure and returned memory. Keep each tag still until its session ends.',
          ),
          const SizedBox(height: 12),
          _snapshot(0),
          _snapshot(1),
          ExpansionTile(
            title: const Text('Read options'),
            subtitle: const Text(
              'Factory key by default · one key per session',
            ),
            childrenPadding: const EdgeInsets.all(12),
            children: [
              AppSelect<bool>(
                label: 'Authentication key',
                value: _custom,
                items: const [
                  SelectOption(value: false, label: 'Factory default'),
                  SelectOption(value: true, label: 'Custom key'),
                ],
                onChanged: _active != null
                    ? null
                    : (value) => setState(() {
                        _custom = value!;
                        _key.clear();
                      }),
              ),
              const SizedBox(height: 12),
              AppSelect<MifareKeyType>(
                label: 'Key type',
                value: _keyType,
                items: const [
                  SelectOption(value: MifareKeyType.a, label: 'Key A'),
                  SelectOption(value: MifareKeyType.b, label: 'Key B'),
                ],
                onChanged: _active != null
                    ? null
                    : (value) => setState(() => _keyType = value!),
              ),
              if (_custom) ...[
                const SizedBox(height: 12),
                TextField(
                  controller: _key,
                  enabled: _active == null,
                  obscureText: true,
                  autocorrect: false,
                  enableSuggestions: false,
                  decoration: const InputDecoration(
                    labelText: 'Known key',
                    helperText: '12 HEX characters. Cleared after each read.',
                  ),
                ),
              ],
            ],
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.all(12),
              child: Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
          const SizedBox(height: 16),
          if (comparison != null) ...[
            switch (comparison.overallMatch) {
              NfcMatch.same => const InfoNotice(
                title: 'Full comparison match',
                message: 'The reported UID, compared properties, and all comparable memory bytes match. Sector keys are excluded.',
                isSuccess: true,
              ),
              NfcMatch.different => const InfoNotice(
                title: 'Differences found',
                message:
                    'Check the technical comparison and memory details below.',
              ),
              NfcMatch.unknown => const InfoNotice(
                title: 'Full match not confirmed',
                message: 'Some properties or memory could not be compared.',
              ),
            },
            const SizedBox(height: 16),
            Text(
              comparison.summary,
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 8),
            Text(
              '${comparison.bytesCompared} bytes compared · ${comparison.bytesDifferent} different',
            ),
            if (comparison.sameReportedUid)
              const Text(
                'Same reported UID. These scans may belong to the same physical tag.',
              ),
            const SizedBox(height: 8),
            const Text(
              'Saved phone capabilities are capture/file metadata and have not been rechecked. Matching structure or bytes does not establish reader acceptance. UID writing and CUID / Gen2 capability are not verified. Trailer key slots are excluded: returned bytes do not prove recovered keys.',
            ),
            ExpansionTile(
              title: const Text('Technical comparison'),
              children: [
                for (final property in comparison.properties)
                  ListTile(
                    title: Text(property.label),
                    subtitle: Text(
                      'Source: ${property.source ?? 'Unknown'}\nTarget: ${property.target ?? 'Unknown'}',
                    ),
                    trailing: Icon(
                      _icon(property.match),
                      semanticLabel: property.match.name,
                    ),
                  ),
              ],
            ),
            if (comparison.blocks.isNotEmpty) ...[
              const SizedBox(height: 16),
              AppSelect<int>(
                label: 'Sector',
                value: _sector,
                items: [
                  for (
                    var i = 0;
                    i < comparison.sourceCoverage.layout!.sectorCount;
                    i++
                  )
                    SelectOption(value: i, label: 'Sector $i'),
                ],
                onChanged: (value) => setState(() => _sector = value!),
              ),
              const SizedBox(height: 12),
              for (final block in comparison.blocks.where(
                (block) => block.sector == _sector,
              ))
                Card(
                  child: ExpansionTile(
                    title: Text('Block ${block.index}'),
                    subtitle: Text(
                      block.match == NfcMatch.unknown
                          ? 'Not compared · missing read data'
                          : block.role == MifareBlockRole.sectorTrailer
                          ? 'Access bytes: ${block.match.name}'
                          : 'Returned bytes: ${block.match.name}',
                    ),
                    leading: Icon(_icon(block.match)),
                    childrenPadding: const EdgeInsets.all(16),
                    expandedCrossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Source'),
                      if (block.source == null)
                        const Text('Not read')
                      else
                        NfcMemoryBytes(
                          bytes: block.source!.bytes,
                          role: block.role,
                          highlightedOffsets: block.differingOffsets,
                        ),
                      const SizedBox(height: 12),
                      const Text('Target'),
                      if (block.target == null)
                        const Text('Not read')
                      else
                        NfcMemoryBytes(
                          bytes: block.target!.bytes,
                          role: block.role,
                          highlightedOffsets: block.differingOffsets,
                        ),
                    ],
                  ),
                ),
              const Text(
                'Highlighted bytes differ. Unread blocks are never treated as zero-filled data.',
              ),
            ],
          ],
        ],
      ),
    );
  }

  IconData _icon(NfcMatch match) => switch (match) {
    NfcMatch.same => Icons.check_circle_outline,
    NfcMatch.different => Icons.difference_outlined,
    NfcMatch.unknown => Icons.help_outline,
  };
}

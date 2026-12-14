import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/providers.dart';
import '../../../core/errors/error_message.dart';
import '../../../core/services/nfc/nfc.dart';
import '../../../shared/widgets/page_frame.dart';
import '../../../shared/widgets/ui_components.dart';
import '../application/nfc_history_provider.dart';
import '../data/nfc_history_repository.dart';
import 'nfc_history_screen.dart';
import 'nfc_cuid_screen.dart';
import 'nfc_key_profiles_screen.dart';

enum _CloneStudioMode { clone, blankTester }

enum _ClonePayloadType { ndef, classicBlocks }

class _CopyLogEntry {
  const _CopyLogEntry({
    required this.index,
    required this.uid,
    required this.success,
    required this.detail,
  });

  final int index;
  final String uid;
  final bool success;
  final String detail;
}

class NfcCloneScreen extends ConsumerStatefulWidget {
  const NfcCloneScreen({
    super.key,
    this.sourceScan,
    this.historyEntryId,
    this.sourceLabel,
  });

  final NfcSessionResult? sourceScan;
  final String? historyEntryId;
  final String? sourceLabel;

  @override
  ConsumerState<NfcCloneScreen> createState() => _NfcCloneScreenState();
}

class _NfcCloneScreenState extends ConsumerState<NfcCloneScreen> {
  late final NfcService _nfc;
  _CloneStudioMode _mode = _CloneStudioMode.clone;
  _ClonePayloadType _payloadType = _ClonePayloadType.ndef;
  NfcSessionResult? _source;
  String? _sourceLabel;
  String? _historyEntryId;
  MifareKeyProfile? _targetKeyProfile;

  int _targetCopies = 1;
  bool _formatIfNeeded = true;
  bool _verifyAfterWrite = true;
  bool _haptics = true;
  bool _ownerAuthorized = false;
  bool _autoClearAfterCopy = false;

  bool _running = false;
  bool _awaitingNextCard = false;
  bool _stopRequested = false;
  int _completedCopies = 0;
  String? _statusMessage;
  String? _error;
  final List<_CopyLogEntry> _logs = [];
  final Set<String> _writtenUidsInBatch = {};

  NfcSessionResult? _testedBlank;
  bool _testingBlank = false;
  String? _blankTestError;

  bool _clearingBlank = false;
  String? _clearResultMessage;
  String? _clearError;

  @override
  void initState() {
    super.initState();
    _nfc = ref.read(nfcProvider);
    _applySource(
      widget.sourceScan,
      label: widget.sourceLabel,
      historyEntryId: widget.historyEntryId,
    );
  }

  void _applySource(
    NfcSessionResult? scan, {
    String? label,
    String? historyEntryId,
  }) {
    _source = scan;
    _sourceLabel = label;
    _historyEntryId = historyEntryId;
    final hasNdef = scan?.records.isNotEmpty == true;
    final hasClassic =
        scan?.memory != null &&
        extractWritableClassicDataBlocks(scan!.memory!).isNotEmpty;
    if (!hasNdef && hasClassic) {
      _payloadType = _ClonePayloadType.classicBlocks;
      _autoClearAfterCopy = true;
    } else {
      _payloadType = _ClonePayloadType.ndef;
    }
  }

  @override
  void dispose() {
    _stopRequested = true;
    unawaited(_nfc.cancel());
    super.dispose();
  }

  NdefMessage? _buildSourceMessage() {
    final records = _source?.records ?? const <NfcNdefRecord>[];
    if (records.isEmpty) return null;
    return NdefMessage(
      records: [
        for (final r in records)
          NdefRecord(
            typeNameFormat: r.typeNameFormat,
            type: Uint8List.fromList(r.type),
            identifier: Uint8List.fromList(r.identifier),
            payload: Uint8List.fromList(r.payload),
          ),
      ],
    );
  }

  Map<int, Uint8List> _buildClassicBlocks() {
    final memory = _source?.memory;
    if (memory == null) return const {};
    return extractWritableClassicDataBlocks(memory);
  }

  Future<void> _pickFromHistory() async {
    final entry = await Navigator.of(context).push<NfcHistoryEntry>(
      MaterialPageRoute(
        builder: (_) => const NfcHistoryScreen(selecting: true),
      ),
    );
    if (!mounted || entry == null) return;
    setState(() {
      _applySource(
        entry.scan,
        label: entry.name,
        historyEntryId: entry.id,
      );
      _error = null;
      _logs.clear();
      _completedCopies = 0;
    });
  }

  Future<void> _pickKeyProfile() async {
    final picked = await Navigator.of(context).push<MifareKeyProfile>(
      MaterialPageRoute(
        builder: (_) => const NfcKeyProfilesScreen(selecting: true),
      ),
    );
    if (!mounted || picked == null) return;
    setState(() => _targetKeyProfile = picked);
  }

  Future<void> _startCopying() async {
    final isClassic = _payloadType == _ClonePayloadType.classicBlocks;
    final ndefMessage = isClassic ? null : _buildSourceMessage();
    final classicBlocks = isClassic
        ? _buildClassicBlocks()
        : const <int, Uint8List>{};
    if (_running) return;
    if (!isClassic && ndefMessage == null) return;
    if (isClassic && classicBlocks.isEmpty) return;
    if (isClassic && !_ownerAuthorized) {
      setState(
        () => _error = 'Confirm customer ownership/authorization before copying 13.56 MHz access/elevator/parking blocks.',
      );
      return;
    }

    setState(() {
      _stopRequested = false;
      _awaitingNextCard = false;
      _completedCopies = 0;
      _error = null;
      _logs.clear();
      _writtenUidsInBatch.clear();
    });

    await _copyOneCard();
  }

  Future<void> _copyOneCard() async {
    final isClassic = _payloadType == _ClonePayloadType.classicBlocks;
    final ndefMessage = isClassic ? null : _buildSourceMessage();
    final classicBlocks = isClassic
        ? _buildClassicBlocks()
        : const <int, Uint8List>{};
    if (_running) return;
    if (!isClassic && ndefMessage == null) return;
    if (isClassic && classicBlocks.isEmpty) return;

    final currentNumber = _completedCopies + 1;
    setState(() {
      _running = true;
      _awaitingNextCard = false;
      _stopRequested = false;
      _error = null;
      _statusMessage =
          'Hold blank card $currentNumber of $_targetCopies near the phone…';
    });

    final historyRepo = ref.read(nfcHistoryRepositoryProvider);

    try {
      final NfcSessionResult result;
      if (isClassic) {
        final keys =
            _targetKeyProfile?.toReadRequest() ??
            MifareReadRequest.factoryDefault();
        result = await _nfc.writeClassicBlocks(
          classicBlocks,
          keys: keys,
          verify: _verifyAfterWrite,
          rejectUids: _writtenUidsInBatch,
        );
      } else {
        result = await _nfc.writeNdefTag(
          ndefMessage!,
          formatIfNeeded: _formatIfNeeded,
          verifyAfterWrite: _verifyAfterWrite,
          rejectUids: _writtenUidsInBatch,
        );
      }
      if (!mounted) return;
      if (_haptics) unawaited(HapticFeedback.mediumImpact());
      final writtenUid = (result.tag.uid ?? '').trim().toUpperCase();
      if (writtenUid.isNotEmpty) {
        _writtenUidsInBatch.add(writtenUid);
      }
      _completedCopies++;
      final detail = isClassic
          ? (result.verified
                ? '${classicBlocks.length} blocks written & verified'
                : '${classicBlocks.length} blocks written')
          : result.formatted
          ? 'Formatted & written'
          : result.verified
          ? 'Written & verified'
          : 'Written';
      setState(() {
        _logs.insert(
          0,
          _CopyLogEntry(
            index: _completedCopies,
            uid: result.tag.uid ?? 'UID not reported',
            success: true,
            detail: detail,
          ),
        );
      });
      if (_historyEntryId != null) {
        unawaited(historyRepo.incrementCopies(_historyEntryId!));
      }
      if (_completedCopies < _targetCopies) {
        setState(() {
          _awaitingNextCard = true;
          _statusMessage =
              'Card $_completedCopies of $_targetCopies done! Remove card, then tap "Next card" when ready.';
        });
      } else {
        setState(() {
          _awaitingNextCard = false;
          _statusMessage =
              'Completed $_completedCopies of $_targetCopies copies.';
          if (_autoClearAfterCopy) {
            _source = null;
            _sourceLabel = null;
            _historyEntryId = null;
            _statusMessage =
                'Completed $_completedCopies copies. Source dump cleared from memory.';
          }
        });
      }
    } catch (err) {
      if (!mounted) return;
      if (_stopRequested) {
        setState(() {
          _awaitingNextCard =
              _completedCopies > 0 && _completedCopies < _targetCopies;
          _statusMessage = _awaitingNextCard
              ? 'Paused after $_completedCopies of $_targetCopies copies. Tap "Next card" to continue.'
              : 'Stopped after $_completedCopies of $_targetCopies copies.';
        });
      } else {
        if (_haptics) unawaited(HapticFeedback.heavyImpact());
        final formattedError = formatUserError(err);
        setState(() {
          _logs.insert(
            0,
            _CopyLogEntry(
              index: currentNumber,
              uid: '—',
              success: false,
              detail: formattedError,
            ),
          );
          _error = formattedError;
          _awaitingNextCard =
              _completedCopies > 0 && _completedCopies < _targetCopies;
        });
      }
    } finally {
      if (mounted) {
        setState(() => _running = false);
      }
    }
  }

  Future<void> _stopCopying() async {
    _stopRequested = true;
    await _nfc.cancel();
  }

  void _finishBatchEarly() {
    setState(() {
      _awaitingNextCard = false;
      _statusMessage =
          'Stopped after $_completedCopies of $_targetCopies copies.';
    });
  }

  Future<void> _testBlankCard() async {
    if (_testingBlank || _clearingBlank) return;
    setState(() {
      _testingBlank = true;
      _blankTestError = null;
    });
    try {
      final result = await _nfc.session();
      if (!mounted) return;
      if (_haptics) unawaited(HapticFeedback.lightImpact());
      setState(() => _testedBlank = result);
    } catch (err) {
      if (!mounted) return;
      if (_haptics) unawaited(HapticFeedback.heavyImpact());
      setState(() => _blankTestError = formatUserError(err));
    } finally {
      if (mounted) setState(() => _testingBlank = false);
    }
  }

  Future<void> _clearCardToBlank() async {
    if (_clearingBlank || _testingBlank) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Clear this card to blank?'),
        content: const Text(
          'Tap the card after confirming. The app automatically detects the chip:\n'
          '• Smart tags (NTAG / Ultralight): removes saved links, business cards, or text.\n'
          '• MIFARE Classic cards: zeroes all user blocks and restores factory keys (Block 0 / UID is never modified).',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Clear to blank'),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true) return;

    setState(() {
      _clearingBlank = true;
      _clearError = null;
      _clearResultMessage = null;
    });
    try {
      final result = await _nfc.clearCardToBlank(
        keys: _targetKeyProfile?.toReadRequest(),
      );
      if (!mounted) return;
      if (_haptics) unawaited(HapticFeedback.mediumImpact());
      setState(() {
        _clearResultMessage =
            result.notice ?? 'Card cleared to blank. Ready to write new data.';
        _testedBlank = null;
      });
    } catch (err) {
      if (!mounted) return;
      if (_haptics) unawaited(HapticFeedback.heavyImpact());
      setState(() => _clearError = formatUserError(err));
    } finally {
      if (mounted) setState(() => _clearingBlank = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final sourceMessage = _buildSourceMessage();
    final classicBlocks = _buildClassicBlocks();
    final hasNdef = sourceMessage != null;
    final hasClassic = classicBlocks.isNotEmpty;
    final isClassicMode = _payloadType == _ClonePayloadType.classicBlocks;
    final canCopy = isClassicMode ? (hasClassic && _ownerAuthorized) : hasNdef;
    final sourceAdvice = _source == null
        ? null
        : NfcTagAdvisor.inspect(_source!.tag);
    final payloadBytes = sourceMessage?.byteLength ?? 0;

    return PageFrame(
      title: 'Clone & Batch Copy',
      children: [
        SegmentedButton<_CloneStudioMode>(
          segments: const [
            ButtonSegment(
              value: _CloneStudioMode.clone,
              icon: Icon(Icons.copy_all_rounded),
              label: Text('Clone / Batch'),
            ),
            ButtonSegment(
              value: _CloneStudioMode.blankTester,
              icon: Icon(Icons.verified_outlined),
              label: Text('Blank Tester'),
            ),
          ],
          selected: {_mode},
          onSelectionChanged:
              _running || _awaitingNextCard || _testingBlank || _clearingBlank
              ? null
              : (values) => setState(() => _mode = values.single),
          showSelectedIcon: false,
        ),
        if (_mode == _CloneStudioMode.clone) ...[
          const InfoNotice(
            title: 'Authorized copying only',
            message:
                'Only duplicate cards you own or have explicit permission to provision. '
                'Sector trailers and block 0 (UID) are never overwritten.',
          ),
          SurfacePanel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SectionTitle(
                  'Source card',
                  trailing: TextButton.icon(
                    onPressed: _running ? null : _pickFromHistory,
                    icon: const Icon(Icons.history_rounded, size: 18),
                    label: const Text('History'),
                  ),
                ),
                const SizedBox(height: 12),
                if (_source == null)
                  const Text(
                    'No source card loaded. Scan a card in NFC Studio or pick one from History.',
                  )
                else ...[
                  Text(
                    _sourceLabel ?? _source!.tag.type,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  if (_source!.tag.uid != null)
                    DetailRow(label: 'Source UID', value: _source!.tag.uid!),
                  DetailRow(
                    label: 'NDEF payload',
                    value: sourceMessage == null
                        ? 'None (no NDEF records)'
                        : '${sourceMessage.records.length} records ($payloadBytes bytes)',
                  ),
                  if (hasClassic)
                    DetailRow(
                      label: 'Classic data blocks',
                      value:
                          '${classicBlocks.length} writable data blocks (block 0 & trailers protected)',
                    ),
                  if (sourceAdvice != null) ...[
                    DetailRow(
                      label: 'Chip family',
                      value: sourceAdvice.chipFamily,
                    ),
                    DetailRow(
                      label: 'Recommended blank',
                      value: sourceAdvice.recommendedBlank,
                    ),
                  ],
                  if (hasNdef && hasClassic) ...[
                    const SizedBox(height: 12),
                    SegmentedButton<_ClonePayloadType>(
                      segments: const [
                        ButtonSegment(
                          value: _ClonePayloadType.ndef,
                          label: Text('NDEF / Card'),
                        ),
                        ButtonSegment(
                          value: _ClonePayloadType.classicBlocks,
                          label: Text('Classic Blocks'),
                        ),
                      ],
                      selected: {_payloadType},
                      onSelectionChanged: _running
                          ? null
                          : (values) => setState(() {
                              _payloadType = values.single;
                              _error = null;
                            }),
                      showSelectedIcon: false,
                    ),
                  ],
                ],
              ],
            ),
          ),
          SurfacePanel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SectionTitle('Copy settings'),
                const SizedBox(height: 12),
                Row(
                  children: [
                    const Expanded(child: Text('Number of copies')),
                    IconButton(
                      tooltip: 'Decrease copies',
                      onPressed: _running || _targetCopies <= 1
                          ? null
                          : () => setState(() => _targetCopies--),
                      icon: const Icon(Icons.remove_circle_outline),
                    ),
                    Text(
                      '$_targetCopies',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    IconButton(
                      tooltip: 'Increase copies',
                      onPressed: _running || _targetCopies >= 50
                          ? null
                          : () => setState(() => _targetCopies++),
                      icon: const Icon(Icons.add_circle_outline),
                    ),
                  ],
                ),
                Wrap(
                  spacing: 8,
                  children: [
                    for (final preset in const [1, 2, 5, 10])
                      ChoiceChip(
                        label: Text('$preset×'),
                        selected: _targetCopies == preset,
                        onSelected: _running || _awaitingNextCard
                            ? null
                            : (_) => setState(() => _targetCopies = preset),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                if (isClassicMode) ...[
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.vpn_key_outlined),
                    title: const Text('Target blank card key'),
                    subtitle: Text(
                      _targetKeyProfile == null
                          ? 'Factory default (FF FF FF FF FF FF • Key A)'
                          : 'Profile: ${_targetKeyProfile!.name}',
                    ),
                    trailing: _targetKeyProfile != null
                        ? IconButton(
                            tooltip: 'Reset to factory key',
                            onPressed: _running
                                ? null
                                : () =>
                                      setState(() => _targetKeyProfile = null),
                            icon: const Icon(Icons.close_rounded),
                          )
                        : const Icon(Icons.chevron_right),
                    onTap: _running ? null : _pickKeyProfile,
                  ),
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    value: _ownerAuthorized,
                    onChanged: _running
                        ? null
                        : (v) => setState(() {
                            _ownerAuthorized = v ?? false;
                            if (_ownerAuthorized) _error = null;
                          }),
                    title: const Text(
                      'Customer confirmed ownership / authorization',
                    ),
                    subtitle: const Text(
                      'Required before writing 13.56 MHz elevator, parking, or access blocks',
                    ),
                  ),
                ] else
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Auto-format blank tags'),
                    subtitle: const Text(
                      'Format uninitialized NdefFormatable cards automatically',
                    ),
                    value: _formatIfNeeded,
                    onChanged: _running
                        ? null
                        : (v) => setState(() => _formatIfNeeded = v),
                  ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Verify after write'),
                  subtitle: Text(
                    isClassicMode
                        ? 'Read back every written data block to confirm 100% match'
                        : 'Read back NDEF bytes immediately to confirm 100% match',
                  ),
                  value: _verifyAfterWrite,
                  onChanged: _running
                      ? null
                      : (v) => setState(() => _verifyAfterWrite = v),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Auto-clear dump when done'),
                  subtitle: const Text(
                    'Clear source card data from screen after finishing copies',
                  ),
                  value: _autoClearAfterCopy,
                  onChanged: _running
                      ? null
                      : (v) => setState(() => _autoClearAfterCopy = v),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Haptic feedback'),
                  subtitle: const Text('Vibrate on each completed card'),
                  value: _haptics,
                  onChanged: _running
                      ? null
                      : (v) => setState(() => _haptics = v),
                ),
                const SizedBox(height: 16),
                if (_awaitingNextCard && !_running)
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: _finishBatchEarly,
                          child: const Text('Finish'),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        flex: 2,
                        child: FilledButton.icon(
                          onPressed: canCopy ? _copyOneCard : null,
                          icon: const Icon(Icons.arrow_forward_rounded),
                          label: Text(
                            'Next card (${_completedCopies + 1} / $_targetCopies)',
                          ),
                        ),
                      ),
                    ],
                  )
                else
                  FilledButton.icon(
                    onPressed: _running
                        ? _stopCopying
                        : canCopy
                        ? _startCopying
                        : null,
                    icon: Icon(
                      _running ? Icons.stop_rounded : Icons.nfc_rounded,
                    ),
                    label: Text(
                      _running
                          ? 'Stop ($_completedCopies / $_targetCopies)'
                          : isClassicMode
                          ? (_targetCopies == 1
                                ? 'Copy Classic blocks'
                                : 'Batch copy Classic ($_targetCopies cards)')
                          : (_targetCopies == 1
                                ? 'Copy to blank card'
                                : 'Start batch copy ($_targetCopies cards)'),
                    ),
                  ),
                if (!_running && !_awaitingNextCard && !canCopy) ...[
                  const SizedBox(height: 8),
                  Text(
                    isClassicMode
                        ? (hasClassic && !_ownerAuthorized
                              ? 'Tick the ownership confirmation checkbox above to enable copying.'
                              : 'Scan or load a MIFARE Classic card with readable data blocks first.')
                        : 'Scan or load a tag with NDEF content (or switch to Classic mode) first.',
                    style: Theme.of(context).textTheme.bodySmall,
                    textAlign: TextAlign.center,
                  ),
                ],
                if (_running) ...[
                  const SizedBox(height: 12),
                  LinearProgressIndicator(
                    value: _targetCopies > 0
                        ? _completedCopies / _targetCopies
                        : null,
                  ),
                ],
                if (_statusMessage != null) ...[
                  const SizedBox(height: 12),
                  InfoNotice(
                    message: _statusMessage!,
                    isSuccess:
                        !_running &&
                        (_awaitingNextCard ||
                            (_completedCopies > 0 &&
                                _completedCopies == _targetCopies)),
                  ),
                ],
                if (_error != null) ...[
                  const SizedBox(height: 12),
                  InfoNotice(message: _error!, isError: true),
                ],
              ],
            ),
          ),
          if (_logs.isNotEmpty)
            SurfacePanel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SectionTitle(
                    'Copy log ($_completedCopies / $_targetCopies)',
                  ),
                  const SizedBox(height: 8),
                  for (final entry in _logs)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(
                        entry.success
                            ? Icons.check_circle_rounded
                            : Icons.error_outline_rounded,
                        color: entry.success
                            ? Theme.of(context).colorScheme.primary
                            : Theme.of(context).colorScheme.error,
                      ),
                      title: Text('Card #${entry.index} • ${entry.detail}'),
                      subtitle: Text('UID: ${entry.uid}'),
                    ),
                ],
              ),
            ),
        ] else ...[
          SurfacePanel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SectionTitle('Blank tag compatibility tester'),
                const SizedBox(height: 8),
                const Text(
                  'Tap a fresh blank card before copying to inspect its real chip family, '
                  'writability, free capacity, and NDEF format readiness.',
                ),
                const SizedBox(height: 16),
                FilledButton.icon(
                  onPressed: _testingBlank
                      ? () => unawaited(_nfc.cancel())
                      : _testBlankCard,
                  icon: Icon(
                    _testingBlank ? Icons.stop_rounded : Icons.sensors_rounded,
                  ),
                  label: Text(
                    _testingBlank ? 'Cancel test' : 'Tap blank card to test',
                  ),
                ),
                if (_blankTestError != null) ...[
                  const SizedBox(height: 12),
                  InfoNotice(message: _blankTestError!, isError: true),
                ],
                if (_testedBlank != null) ...[
                  const Divider(height: 28),
                  Builder(
                    builder: (context) {
                      final tag = _testedBlank!.tag;
                      final advice = NfcTagAdvisor.inspect(tag);
                      final content = NfcTagAdvisor.analyzeContent(
                        _testedBlank!,
                      );
                      final enoughSpace =
                          sourceMessage == null ||
                          (tag.ndefCapacity ?? 0) >= payloadBytes ||
                          tag.ndefFormatable == true;
                      final ready = advice.isBlankReady && enoughSpace;
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Align(
                            alignment: Alignment.centerLeft,
                            child: StatusPill(
                              label: ready
                                  ? 'Ready for copying'
                                  : 'Not writable / incompatible',
                              positive: ready,
                            ),
                          ),
                          const SizedBox(height: 12),
                          DetailRow(
                            label: 'Card status',
                            value: content.label,
                          ),
                          DetailRow(
                            label: 'Chip family',
                            value: advice.chipFamily,
                          ),
                          if (tag.uid != null)
                            DetailRow(label: 'UID', value: tag.uid!),
                          DetailRow(
                            label: 'Writable',
                            value: tag.ndefWritable == true
                                ? 'Yes'
                                : tag.ndefFormatable == true
                                ? 'Unformatted (can format)'
                                : 'No / read-only',
                          ),
                          if (tag.ndefCapacity != null)
                            DetailRow(
                              label: 'Capacity',
                              value: '${tag.ndefCapacity} bytes',
                            ),
                          DetailRow(
                            label: 'Existing records',
                            value: '${_testedBlank!.records.length}',
                          ),
                          const SizedBox(height: 8),
                          Text(advice.summary),
                          if (content.state != NfcCardDataState.blank) ...[
                            Builder(
                              builder: (context) {
                                final isClassic =
                                    tag.technologies.any(
                                      (t) => t.toLowerCase().contains(
                                        'mifareclassic',
                                      ),
                                    ) ||
                                    tag.type.toLowerCase().contains('classic');
                                final canClearNdef =
                                    tag.ndefAvailable &&
                                    tag.ndefWritable == true;
                                if (!isClassic && !canClearNdef) {
                                  return const SizedBox.shrink();
                                }
                                return Padding(
                                  padding: const EdgeInsets.only(top: 14),
                                  child: FilledButton.tonalIcon(
                                    onPressed: _clearingBlank || _testingBlank
                                        ? null
                                        : _clearCardToBlank,
                                    icon: Icon(
                                      isClassic
                                          ? Icons.restart_alt_rounded
                                          : Icons.cleaning_services_rounded,
                                    ),
                                    label: Text(
                                      isClassic
                                          ? 'Reset this Classic card to blank'
                                          : 'Clear this tag\'s content',
                                    ),
                                  ),
                                );
                              },
                            ),
                          ],
                        ],
                      );
                    },
                  ),
                ],
              ],
            ),
          ),
          SurfacePanel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SectionTitle('Clear card to blank'),
                const SizedBox(height: 8),
                const Text(
                  'Tap any writable NFC tag or MIFARE Classic card. The app '
                  'automatically detects the chip: smart tags (NTAG / Ultralight) '
                  'have their saved content cleared, and MIFARE Classic cards are '
                  'reset to factory blank.',
                ),
                const SizedBox(height: 16),
                OutlinedButton.icon(
                  onPressed: _testingBlank
                      ? null
                      : _clearingBlank
                      ? () => unawaited(_nfc.cancel())
                      : _clearCardToBlank,
                  icon: Icon(
                    _clearingBlank
                        ? Icons.stop_rounded
                        : Icons.cleaning_services_rounded,
                  ),
                  label: Text(
                    _clearingBlank ? 'Cancel' : 'Clear card to blank',
                  ),
                ),
                if (_clearingBlank) ...[
                  const SizedBox(height: 12),
                  const LinearProgressIndicator(),
                ],
                if (_clearResultMessage != null) ...[
                  const SizedBox(height: 12),
                  InfoNotice(
                    title: 'Card is now blank',
                    message: _clearResultMessage!,
                    isSuccess: true,
                  ),
                ],
                if (_clearError != null) ...[
                  const SizedBox(height: 12),
                  InfoNotice(message: _clearError!, isError: true),
                ],
              ],
            ),
          ),
        ],
        OutlinedButton.icon(
          onPressed:
              _running || _awaitingNextCard || _testingBlank || _clearingBlank
              ? null
              : () => Navigator.of(context).push<void>(
                  MaterialPageRoute(
                    builder: (_) => NfcCuidScreen(
                      sourceScan: _source,
                      keyProfile: _targetKeyProfile,
                    ),
                  ),
                ),
          icon: const Icon(Icons.edit_outlined),
          label: const Text('Change CUID UID'),
        ),
      ],
    );
  }
}

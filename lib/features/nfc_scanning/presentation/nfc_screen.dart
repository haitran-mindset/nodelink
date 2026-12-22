import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/providers.dart';
import '../../../core/services/nfc/nfc.dart';
import '../../../shared/widgets/connection_visual.dart';
import '../../../shared/widgets/app_select.dart';
import '../../../shared/widgets/app_snackbar.dart';
import '../../../shared/widgets/page_frame.dart';
import '../../../shared/widgets/ui_components.dart';
import '../application/nfc_controller.dart';
import '../application/nfc_history_provider.dart';
import '../data/nfc_history_repository.dart';
import 'widgets/nfc_result_card.dart';
import 'widgets/nfc_writer_form.dart';
import 'nfc_clone_screen.dart';
import 'nfc_comparison_screen.dart';
import 'nfc_data_tools_screen.dart';
import 'nfc_history_editor.dart';
import 'nfc_history_screen.dart';
import 'nfc_key_profiles_screen.dart';

class NfcScreen extends ConsumerStatefulWidget {
  const NfcScreen({super.key});

  @override
  ConsumerState<NfcScreen> createState() => _NfcScreenState();
}

class _NfcScreenState extends ConsumerState<NfcScreen> {
  late final NfcService service;
  final _writer = GlobalKey<NfcWriterFormState>();
  final _readOptions = ExpansibleController();
  bool _writing = false;
  bool _savingHistory = false;
  final _readOptionsKey = GlobalKey();
  final _scrollController = ScrollController();
  bool _showKey = false;
  bool _factoryKey = true;
  MifareKeyType _keyType = MifareKeyType.a;
  final _key = TextEditingController();
  MifareKeyProfile? _selectedKeyProfile;
  String? _keyError;
  NfcHistoryEntry? _matchedHistory;
  String? _lastCheckedUid;

  @override
  void initState() {
    super.initState();
    service = ref.read(nfcProvider);
  }

  @override
  void dispose() {
    unawaited(service.cancel());
    _key.dispose();
    _readOptions.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _scan() async {
    final message = _writing ? _writer.currentState?.validateMessage() : null;
    if (_writing && message == null) return;
    MifareReadRequest? request;
    try {
      if (!_writing && _selectedKeyProfile != null) {
        request = _selectedKeyProfile!.toReadRequest();
      } else if (!_writing && !_factoryKey) {
        request = MifareReadRequest.fromHex(_key.text, keyType: _keyType);
      } else if (!_writing && _keyType != MifareKeyType.a) {
        request = MifareReadRequest.factoryDefault(keyType: _keyType);
      }
    } on NfcReadException catch (error) {
      setState(() => _keyError = error.message);
      _readOptions.expand();
      return;
    }
    setState(() {
      _keyError = null;
      _matchedHistory = null;
      _lastCheckedUid = null;
    });
    FocusScope.of(context).unfocus();
    try {
      await ref
          .read(nfcSessionProvider.notifier)
          .scan(
            message: message,
            mifare: request,
          );
      if (mounted) {
        final next = ref.read(nfcSessionProvider);
        if (next.hasError) {
          unawaited(HapticFeedback.heavyImpact());
        } else if (next.asData?.value case final scanned?) {
          unawaited(HapticFeedback.mediumImpact());
          if (!scanned.scan.written) {
            unawaited(_lookupHistoryMatch(scanned.scan));
          }
        }
      }
    } finally {
      request?.clear();
      if (mounted) {
        _key.clear();
        _writer.currentState?.clearSensitiveInput();
      }
    }
  }

  Future<void> _useCustomKey() async {
    setState(() {
      _factoryKey = false;
      _keyError = null;
    });
    // The read panel may have been recycled while scrolling through results.
    if (_scrollController.hasClients) {
      await _scrollController.animateTo(
        0,
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOut,
      );
    }
    if (!mounted) return;
    _readOptions.expand();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final target = _readOptionsKey.currentContext;
      if (mounted && target != null) {
        unawaited(
          Scrollable.ensureVisible(
            target,
            duration: const Duration(milliseconds: 250),
          ),
        );
      }
    });
  }

  Future<void> _lookupHistoryMatch(NfcSessionResult scan) async {
    final uid = (scan.tag.uid ?? '').trim().toUpperCase();
    if (uid.isEmpty) {
      if (mounted && _matchedHistory != null) {
        setState(() => _matchedHistory = null);
      }
      return;
    }
    _lastCheckedUid = uid;
    try {
      final matches = await ref
          .read(nfcHistoryRepositoryProvider)
          .findByUid(uid);
      if (!mounted || _lastCheckedUid != uid) return;
      setState(() => _matchedHistory = matches.isEmpty ? null : matches.first);
    } catch (_) {
      // History DB may be unavailable in isolated widget tests.
    }
  }

  Future<void> _saveCurrentScan(NfcSessionResult scan) async {
    if (_savingHistory) return;
    setState(() => _savingHistory = true);
    try {
      final repo = ref.read(nfcHistoryRepositoryProvider);
      final saved = await saveNfcScanWithDialog(
        context: context,
        repository: repo,
        scan: scan,
        origin: NfcHistoryOrigin.scan,
        defaultName: scan.tag.type,
      );
      if (mounted && saved) {
        AppSnackBar.success(context, 'Saved card to history.');
        unawaited(_lookupHistoryMatch(scan));
      }
    } catch (error) {
      if (mounted) {
        AppSnackBar.error(
          context,
          error is FormatException
              ? error.message
              : 'Unable to save card to history. Try again.',
        );
      }
    } finally {
      if (mounted) setState(() => _savingHistory = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(nfcSessionProvider);
    final busy = state.isLoading;
    final result = state.asData?.value;
    final identity = result?.identity;

    return PageFrame(
      title: 'NFC Studio',
      scrollController: _scrollController,
      actions: [
        IconButton(
          tooltip: 'Scan help',
          icon: const Icon(Icons.help_outline_rounded),
          onPressed: () => showModalBottomSheet<void>(
            context: context,
            showDragHandle: true,
            isScrollControlled: true,
            builder: (context) => const SafeArea(
              child: SingleChildScrollView(
                padding: EdgeInsets.fromLTRB(24, 0, 24, 24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SectionTitle('How to scan'),
                    SizedBox(height: 16),
                    Text(
                      'On iPhone, hold the tag near the top edge. On Android, try the back of the phone.',
                    ),
                    SizedBox(height: 12),
                    Text(
                      'Read NFC automatically reads NDEF and supported MIFARE Classic memory. Classic uses the factory default key. For protected sectors, choose Custom key in Read options and scan again.',
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
      children: [
        SegmentedButton<bool>(
          segments: const [
            ButtonSegment(
              value: false,
              icon: Icon(Icons.nfc_rounded),
              label: Text('Read tag'),
            ),
            ButtonSegment(
              value: true,
              icon: Icon(Icons.edit_outlined),
              label: Text('Write tag'),
            ),
          ],
          selected: {_writing},
          onSelectionChanged: busy
              ? null
              : (values) => setState(() {
                  _writing = values.single;
                  _key.clear();
                  _keyError = null;
                }),
          showSelectedIcon: false,
          style: SegmentedButton.styleFrom(
            minimumSize: const Size(0, 48),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
            ),
          ),
        ),
        SurfacePanel(
          child: Column(
            children: [
              if (!_writing) ...[
                ConnectionVisual(
                  active: busy,
                  icon: Icons.nfc_rounded,
                  size: 100,
                ),
                const SizedBox(height: 12),
                Text(
                  busy ? 'Reading your tag…' : 'Ready to read',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 8),
                Text(
                  busy
                      ? 'Keep the tag still until the scan ends.'
                      : 'Tap Read NFC, then hold a tag near your phone.',
                  textAlign: TextAlign.center,
                ),
              ],
              if (_writing) ...[
                Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    'Write a tag',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                ),
                const SizedBox(height: 16),
                NfcWriterForm(key: _writer, busy: busy),
              ],
              const SizedBox(height: 24),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: busy ? service.cancel : _scan,
                  icon: Icon(
                    busy
                        ? Icons.close_rounded
                        : _writing
                        ? Icons.edit_outlined
                        : Icons.nfc_rounded,
                  ),
                  label: Text(
                    busy
                        ? 'Cancel session'
                        : _writing
                        ? 'Write NDEF to tag'
                        : 'Read NFC • 30 seconds',
                  ),
                ),
              ),
              if (!_writing && defaultTargetPlatform == TargetPlatform.android)
                ExpansionTile(
                  controller: _readOptions,
                  enabled: !busy,
                  tilePadding: EdgeInsets.zero,
                  maintainState: true,
                  title: const Text('Read options'),
                  key: _readOptionsKey,
                  subtitle: Text(
                    _factoryKey
                        ? 'Automatic read · factory default key'
                        : 'Automatic read · custom key',
                  ),
                  children: [
                    const SizedBox(height: 12),
                    AppSelect<MifareKeyType>(
                      value: _keyType,
                      label: 'Key type',
                      items: const [
                        SelectOption(
                          value: MifareKeyType.a,
                          label: 'Key A',
                        ),
                        SelectOption(
                          value: MifareKeyType.b,
                          label: 'Key B',
                        ),
                      ],
                      onChanged: busy
                          ? null
                          : (value) {
                              if (value != null) {
                                setState(() => _keyType = value);
                              }
                            },
                    ),
                    const SizedBox(height: 14),
                    AppSelect<bool>(
                      key: ValueKey(_factoryKey),
                      value: _factoryKey,
                      label: 'Key source',
                      items: const [
                        SelectOption(
                          value: true,
                          label: 'Factory default',
                        ),
                        SelectOption(
                          value: false,
                          label: 'Custom key',
                        ),
                      ],
                      onChanged: busy
                          ? null
                          : (value) {
                              if (value == null) return;
                              setState(() {
                                _factoryKey = value;
                                _key.clear();
                                _keyError = null;
                                _showKey = false;
                              });
                            },
                    ),
                    const SizedBox(height: 12),
                    if (_factoryKey)
                      const Text(
                        'Uses FFFFFFFFFFFF for each sector. If the tag uses a different key, select Custom key. Only the selected key is attempted.',
                      )
                    else
                      TextField(
                        controller: _key,
                        enabled: !busy,
                        obscureText: !_showKey,
                        autocorrect: false,
                        enableSuggestions: false,
                        textCapitalization: TextCapitalization.characters,
                        keyboardType: TextInputType.visiblePassword,
                        decoration: InputDecoration(
                          labelText: 'Known key (12 hex characters)',
                          helperText: 'Used for this scan only. The key is never saved.',
                          helperMaxLines: 3,
                          errorText: _keyError,
                          errorMaxLines: 3,
                          suffixIcon: IconButton(
                            tooltip: _showKey ? 'Hide key' : 'Show key',
                            onPressed: busy
                                ? null
                                : () => setState(() => _showKey = !_showKey),
                            icon: Icon(
                              _showKey
                                  ? Icons.visibility_off_outlined
                                  : Icons.visibility_outlined,
                            ),
                          ),
                        ),
                      ),
                    const SizedBox(height: 12),
                    const Text(
                      'Reads accessible sectors only. No UID changes, writes, or formatting are performed.',
                    ),
                  ],
                ),
            ],
          ),
        ),
        if (state.hasError)
          InfoNotice(
            title: 'Unable to complete the session',
            message: state.error.toString(),
            isError: true,
          ),
        if (result != null) ...[
          const SectionTitle('Tag result'),
          if (_matchedHistory != null && !result.scan.written)
            InfoNotice(
              isSuccess: true,
              title: 'Saved in history',
              message: [
                _matchedHistory!.name,
                if (_matchedHistory!.customerName.isNotEmpty)
                  _matchedHistory!.customerName,
                if (_matchedHistory!.customerPhone.isNotEmpty)
                  _matchedHistory!.customerPhone,
                _matchedHistory!.category.label,
                if (_matchedHistory!.copiesMade > 0)
                  '${_matchedHistory!.copiesMade} copies',
              ].join(' • '),
            ),
          NfcResultCard(
            result: result,
            onFindDevice: identity == null || busy
                ? null
                : () => context.push(
                    Uri(
                      path: '/scan',
                      queryParameters: {'service': identity.bleServiceUuid},
                    ).toString(),
                    extra: identity,
                  ),
          ),
          if (!result.scan.written)
            Row(
              children: [
                Expanded(
                  child: FilledButton.tonalIcon(
                    onPressed: busy || _savingHistory
                        ? null
                        : () => _saveCurrentScan(result.scan),
                    icon: const Icon(Icons.bookmark_add_outlined),
                    label: Text(
                      _savingHistory ? 'Saving…' : 'Save to history',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton.icon(
                    onPressed: busy
                        ? null
                        : () => Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => NfcCloneScreen(
                                sourceScan: result.scan,
                                sourceLabel:
                                    _matchedHistory?.name ??
                                    result.scan.tag.type,
                                historyEntryId: _matchedHistory?.id,
                              ),
                            ),
                          ),
                    icon: const Icon(Icons.copy_all_rounded),
                    label: const Text(
                      'Clone tag',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
              ],
            ),
        ],
        if (!_writing &&
            result?.scan.memory != null &&
            result!.scan.memory!.sectorsRead < result.scan.memory!.totalSectors)
          OutlinedButton.icon(
            onPressed: busy ? null : _useCustomKey,
            icon: const Icon(Icons.key_rounded),
            label: const Text('Use custom key'),
          ),
        Card(
          child: ListTile(
            enabled: !busy,
            leading: const Icon(Icons.copy_all_rounded),
            title: const Text('Clone & Batch Copy'),
            subtitle: const Text(
              'Duplicate NDEF cards, auto-format blanks and verify copies',
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: busy
                ? null
                : () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => NfcCloneScreen(sourceScan: result?.scan),
                    ),
                  ),
          ),
        ),
        Card(
          child: ListTile(
            enabled: !busy,
            leading: const Icon(Icons.vpn_key_outlined),
            title: const Text('MIFARE Key Profiles'),
            subtitle: Text(
              _selectedKeyProfile == null
                  ? 'Manage authorized per-sector Key A/B profiles'
                  : 'Active profile: ${_selectedKeyProfile!.name}',
            ),
            trailing: _selectedKeyProfile != null
                ? IconButton(
                    tooltip: 'Clear active profile',
                    onPressed: busy
                        ? null
                        : () => setState(() => _selectedKeyProfile = null),
                    icon: const Icon(Icons.close_rounded),
                  )
                : const Icon(Icons.chevron_right),
            onTap: busy
                ? null
                : () async {
                    final picked = await Navigator.of(context)
                        .push<MifareKeyProfile>(
                          MaterialPageRoute(
                            builder: (_) =>
                                const NfcKeyProfilesScreen(selecting: true),
                          ),
                        );
                    if (mounted && picked != null) {
                      setState(() => _selectedKeyProfile = picked);
                    }
                  },
          ),
        ),
        Card(
          child: ListTile(
            enabled: !busy,
            leading: const Icon(Icons.history),
            title: const Text('Scan history'),
            subtitle: const Text(
              'Save scans, import dumps and inspect saved data',
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: busy
                ? null
                : () => Navigator.push<void>(
                    context,
                    MaterialPageRoute(
                      builder: (_) =>
                          NfcHistoryScreen(currentScan: result?.scan),
                    ),
                  ),
          ),
        ),
        Card(
          child: ListTile(
            enabled: !busy,
            leading: const Icon(Icons.compare_arrows),
            title: const Text('Compare tags'),
            subtitle: const Text('Source, target and read coverage'),
            trailing: const Icon(Icons.chevron_right),
            onTap: busy
                ? null
                : () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) =>
                          NfcComparisonScreen(initialSource: result?.scan),
                    ),
                  ),
          ),
        ),
        Material(
          color: Theme.of(context).colorScheme.surfaceContainerLow,
          borderRadius: BorderRadius.circular(16),
          child: ListTile(
            enabled: !busy,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
            leading: const Icon(Icons.data_object_rounded),
            title: const Text('Data Tools'),
            subtitle: const Text('Convert, inspect and export NFC data'),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: busy
                ? null
                : () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => NfcDataToolsScreen(scan: result?.scan),
                    ),
                  ),
          ),
        ),
      ],
    );
  }
}

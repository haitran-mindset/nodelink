import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/errors/error_message.dart';
import '../../../core/services/nfc/nfc.dart';
import '../../../shared/widgets/app_select.dart';
import '../../../shared/widgets/page_frame.dart';
import '../../../shared/widgets/ui_components.dart';
import '../application/nfc_key_profile_provider.dart';

class NfcKeyProfilesScreen extends ConsumerStatefulWidget {
  const NfcKeyProfilesScreen({super.key, this.selecting = false});

  final bool selecting;

  @override
  ConsumerState<NfcKeyProfilesScreen> createState() =>
      _NfcKeyProfilesScreenState();
}

class _NfcKeyProfilesScreenState extends ConsumerState<NfcKeyProfilesScreen> {
  String? _error;

  Future<void> _addProfile() async {
    final result = await showDialog<_ProfileDraft>(
      context: context,
      builder: (_) => const _KeyProfileDialog(),
    );
    if (!mounted || result == null) return;
    try {
      await ref
          .read(mifareKeyProfileStoreProvider)
          .save(
            name: result.name,
            defaultKeyHex: result.defaultKeyHex,
            defaultKeyType: result.defaultKeyType,
            sectorKeys: result.sectorKeys,
          );
      ref.invalidate(mifareKeyProfilesProvider);
      if (mounted) setState(() => _error = null);
    } catch (err) {
      if (mounted) setState(() => _error = formatUserError(err));
    }
  }

  Future<void> _deleteProfile(MifareKeyProfile profile) async {
    await ref.read(mifareKeyProfileStoreProvider).remove(profile.id);
    ref.invalidate(mifareKeyProfilesProvider);
  }

  @override
  Widget build(BuildContext context) {
    final profilesAsync = ref.watch(mifareKeyProfilesProvider);

    return PageFrame(
      title: widget.selecting ? 'Select Key Profile' : 'MIFARE Key Profiles',
      actions: [
        IconButton(
          tooltip: 'Add key profile',
          onPressed: _addProfile,
          icon: const Icon(Icons.add_rounded),
        ),
      ],
      children: [
        const InfoNotice(
          title: 'Authorized keys only',
          message:
              'Store per-sector Key A/B credentials supplied by the card or building owner. '
              'Keys are encrypted on device using secure storage.',
        ),
        if (_error != null) InfoNotice(message: _error!, isError: true),
        if (widget.selecting)
          Card(
            child: ListTile(
              leading: const Icon(Icons.auto_awesome_outlined),
              title: const Text('NDEF Classic (MAD / NFC Forum)'),
              subtitle: const Text(
                'Built-in NXP public keys: Sector 0 A0A1A2A3A4A5 • Sectors 1+ D3F7D3F7D3F7',
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.of(context).pop(
                MifareKeyProfile(
                  id: 'builtin-ndef-mad',
                  name: 'NDEF Classic (MAD / NFC Forum)',
                  defaultKeyHex: 'D3F7D3F7D3F7',
                  sectorKeys: const [
                    MifareSectorKeyEntry(sector: 0, keyHex: 'A0A1A2A3A4A5'),
                  ],
                ),
              ),
            ),
          ),
        FilledButton.icon(
          onPressed: _addProfile,
          icon: const Icon(Icons.vpn_key_outlined),
          label: const Text('New key profile'),
        ),
        profilesAsync.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (err, _) =>
              InfoNotice(message: formatUserError(err), isError: true),
          data: (profiles) {
            if (profiles.isEmpty) {
              return const EmptyState(
                icon: Icons.key_off_outlined,
                title: 'No key profiles saved',
                message: 'Add a profile with authorized sector keys to read multi-sector MIFARE Classic cards in one tap.',
              );
            }
            return Column(
              children: [
                for (final profile in profiles)
                  Card(
                    child: ListTile(
                      leading: const Icon(Icons.vpn_key_rounded),
                      title: Text(profile.name),
                      subtitle: Text(
                        'Default Key ${profile.defaultKeyType.name.toUpperCase()} • '
                        '${profile.sectorKeys.length} sector overrides',
                      ),
                      trailing: widget.selecting
                          ? const Icon(Icons.chevron_right)
                          : IconButton(
                              tooltip: 'Delete profile',
                              onPressed: () =>
                                  unawaited(_deleteProfile(profile)),
                              icon: const Icon(Icons.delete_outline),
                            ),
                      onTap: widget.selecting
                          ? () => Navigator.of(context).pop(profile)
                          : null,
                    ),
                  ),
              ],
            );
          },
        ),
      ],
    );
  }
}

class _ProfileDraft {
  const _ProfileDraft({
    required this.name,
    required this.defaultKeyHex,
    required this.defaultKeyType,
    required this.sectorKeys,
  });

  final String name;
  final String defaultKeyHex;
  final MifareKeyType defaultKeyType;
  final List<MifareSectorKeyEntry> sectorKeys;
}

class _KeyProfileDialog extends StatefulWidget {
  const _KeyProfileDialog();

  @override
  State<_KeyProfileDialog> createState() => _KeyProfileDialogState();
}

class _KeyProfileDialogState extends State<_KeyProfileDialog> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _defaultKey = TextEditingController(text: 'FFFFFFFFFFFF');
  final _sectorOverrides = TextEditingController();
  MifareKeyType _keyType = MifareKeyType.a;
  String? _parseError;

  @override
  void dispose() {
    _name.dispose();
    _defaultKey.dispose();
    _sectorOverrides.dispose();
    super.dispose();
  }

  List<MifareSectorKeyEntry>? _parseOverrides() {
    final raw = _sectorOverrides.text.trim();
    if (raw.isEmpty) return const [];
    final entries = <MifareSectorKeyEntry>[];
    for (final line in raw.split('\n')) {
      final trimmed = line.trim();
      if (trimmed.isEmpty) continue;
      final parts = trimmed.split(':');
      if (parts.length < 2 || parts.length > 3) {
        setState(
          () => _parseError =
              'Use format "sector:12HEX" or "sector:12HEX:A/B" per line.',
        );
        return null;
      }
      final sector = int.tryParse(parts[0].trim());
      final hex = parts[1].trim().toUpperCase();
      final typeStr = parts.length == 3 ? parts[2].trim().toLowerCase() : 'a';
      if (sector == null ||
          sector < 0 ||
          sector >= 40 ||
          !RegExp(r'^[0-9A-F]{12}$').hasMatch(hex) ||
          (typeStr != 'a' && typeStr != 'b')) {
        setState(() => _parseError = 'Invalid sector override: "$trimmed".');
        return null;
      }
      entries.add(
        MifareSectorKeyEntry(
          sector: sector,
          keyHex: hex,
          keyType: typeStr == 'b' ? MifareKeyType.b : MifareKeyType.a,
        ),
      );
    }
    setState(() => _parseError = null);
    return entries;
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('New MIFARE Key Profile'),
    content: SingleChildScrollView(
      child: Form(
        key: _form,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextFormField(
              controller: _name,
              maxLength: 60,
              decoration: const InputDecoration(
                labelText: 'Profile name',
                hintText: 'e.g. Building A Access',
              ),
              validator: (v) => v == null || v.trim().isEmpty
                  ? 'Enter a profile name.'
                  : null,
            ),
            const SizedBox(height: 12),
            AppSelect<MifareKeyType>(
              label: 'Default key type',
              value: _keyType,
              items: const [
                SelectOption(value: MifareKeyType.a, label: 'Key A'),
                SelectOption(value: MifareKeyType.b, label: 'Key B'),
              ],
              onChanged: (v) {
                if (v != null) setState(() => _keyType = v);
              },
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _defaultKey,
              maxLength: 12,
              decoration: const InputDecoration(
                labelText: 'Default key (12 HEX)',
              ),
              validator: (v) {
                final hex = (v ?? '').replaceAll(RegExp(r'\s'), '');
                if (!RegExp(r'^[0-9a-fA-F]{12}$').hasMatch(hex)) {
                  return 'Enter 12 hex characters.';
                }
                return null;
              },
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _sectorOverrides,
              minLines: 2,
              maxLines: 5,
              decoration: const InputDecoration(
                labelText: 'Per-sector overrides (optional)',
                hintText: '1:A0A1A2A3A4A5:A\n2:D3F7D3F7D3F7:B',
                alignLabelWithHint: true,
              ),
            ),
            if (_parseError != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  _parseError!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: () {
          if (!_form.currentState!.validate()) return;
          final overrides = _parseOverrides();
          if (overrides == null) return;
          Navigator.pop(
            context,
            _ProfileDraft(
              name: _name.text.trim(),
              defaultKeyHex: _defaultKey.text.trim().toUpperCase(),
              defaultKeyType: _keyType,
              sectorKeys: overrides,
            ),
          );
        },
        child: const Text('Save'),
      ),
    ],
  );
}

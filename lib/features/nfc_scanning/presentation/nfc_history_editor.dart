import 'package:flutter/material.dart';

import '../../../core/services/nfc/nfc.dart';
import '../../../shared/widgets/app_select.dart';
import '../data/nfc_history_repository.dart';

typedef NfcHistoryEditResult = ({
  String name,
  String notes,
  NfcCardCategory category,
  String customerName,
  String customerPhone,
});

enum _DuplicateAction { updateExisting, saveAsNew }

/// Opens the [NfcHistoryEditor] inside a spacious, keyboard-aware modal bottom
/// sheet instead of a narrow alert dialog.
Future<NfcHistoryEditResult?> showNfcHistoryEditorSheet({
  required BuildContext context,
  required String name,
  String notes = '',
  NfcCardCategory category = NfcCardCategory.general,
  String customerName = '',
  String customerPhone = '',
  String title = 'Save NFC card',
  String? chipSummary,
}) => showModalBottomSheet<NfcHistoryEditResult>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  showDragHandle: true,
  shape: const RoundedRectangleBorder(
    borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
  ),
  builder: (_) => NfcHistoryEditor(
    name: name,
    notes: notes,
    category: category,
    customerName: customerName,
    customerPhone: customerPhone,
    title: title,
    chipSummary: chipSummary,
  ),
);

/// Reusable save flow used by both [NfcScreen] (direct Save button after scan)
/// and [NfcHistoryScreen]: checks for duplicate UID in SQLite, opens the
/// [NfcHistoryEditor] bottom sheet with Name + Phone (optional), and persists
/// the entry. Returns `true` if created/updated, `false` if cancelled.
Future<bool> saveNfcScanWithDialog({
  required BuildContext context,
  required NfcHistoryRepository repository,
  required NfcSessionResult scan,
  required NfcHistoryOrigin origin,
  required String defaultName,
  List<NfcHistoryEntry>? existingEntries,
}) async {
  NfcHistoryEntry? existingMatch;
  final uid = scan.tag.uid?.trim() ?? '';
  if (uid.isNotEmpty) {
    final normalizedUid = uid.toUpperCase();
    final matches = existingEntries != null
        ? existingEntries
              .where(
                (e) =>
                    (e.scan.tag.uid ?? '').trim().toUpperCase() ==
                    normalizedUid,
              )
              .toList(growable: false)
        : await repository.findByUid(uid);
    if (!context.mounted) return false;
    if (matches.isNotEmpty) {
      final existing = matches.first;
      final phoneLabel = existing.customerPhone.isEmpty
          ? ''
          : ' (${existing.customerPhone})';
      final action = await showModalBottomSheet<_DuplicateAction>(
        context: context,
        useSafeArea: true,
        showDragHandle: true,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        builder: (context) {
          final theme = Theme.of(context);
          return Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Card already in history',
                  style: theme.textTheme.titleLarge,
                ),
                const SizedBox(height: 8),
                Text(
                  'A card with UID $uid is already saved as '
                  '"${existing.name}"$phoneLabel. '
                  'Do you want to update the existing entry or save a new copy?',
                ),
                const SizedBox(height: 20),
                FilledButton(
                  onPressed: () =>
                      Navigator.pop(context, _DuplicateAction.updateExisting),
                  child: const Text('Update existing'),
                ),
                const SizedBox(height: 10),
                OutlinedButton(
                  onPressed: () =>
                      Navigator.pop(context, _DuplicateAction.saveAsNew),
                  child: const Text('Save as new'),
                ),
                const SizedBox(height: 6),
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('Cancel'),
                ),
              ],
            ),
          );
        },
      );
      if (!context.mounted || action == null) return false;
      if (action == _DuplicateAction.updateExisting) {
        existingMatch = existing;
      }
    }
  }

  final initialName = existingMatch != null
      ? existingMatch.name
      : defaultName.length > 80
      ? defaultName.substring(0, 80)
      : defaultName;
  final chipSummary = uid.isEmpty ? scan.tag.type : '${scan.tag.type} • $uid';
  final edited = await showNfcHistoryEditorSheet(
    context: context,
    name: initialName,
    notes: existingMatch?.notes ?? '',
    category: existingMatch?.category ?? NfcCardCategory.general,
    customerName: existingMatch?.customerName ?? '',
    customerPhone: existingMatch?.customerPhone ?? '',
    title: existingMatch == null ? 'Save NFC card' : 'Update saved NFC card',
    chipSummary: chipSummary,
  );
  if (!context.mounted || edited == null) return false;

  if (existingMatch != null) {
    await repository.update(
      existingMatch.id,
      name: edited.name,
      notes: edited.notes,
      category: edited.category,
      customerName: edited.customerName,
      customerPhone: edited.customerPhone,
      scan: scan,
    );
  } else {
    await repository.add(
      scan,
      name: edited.name,
      notes: edited.notes,
      origin: origin,
      category: edited.category,
      customerName: edited.customerName,
      customerPhone: edited.customerPhone,
    );
  }
  return true;
}

class NfcHistoryEditor extends StatefulWidget {
  const NfcHistoryEditor({
    super.key,
    required this.name,
    this.notes = '',
    this.category = NfcCardCategory.general,
    this.customerName = '',
    this.customerPhone = '',
    this.title = 'Save NFC card',
    this.chipSummary,
  });

  final String name;
  final String notes;
  final NfcCardCategory category;
  final String customerName;
  final String customerPhone;
  final String title;
  final String? chipSummary;

  @override
  State<NfcHistoryEditor> createState() => _NfcHistoryEditorState();
}

class _NfcHistoryEditorState extends State<NfcHistoryEditor> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.name);
  late final _phone = TextEditingController(text: widget.customerPhone);
  late final _customer = TextEditingController(text: widget.customerName);
  late final _notes = TextEditingController(text: widget.notes);
  late NfcCardCategory _category = widget.category;

  static Widget? _noCounter(
    BuildContext context, {
    required int currentLength,
    required bool isFocused,
    required int? maxLength,
  }) => null;

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    _customer.dispose();
    _notes.dispose();
    super.dispose();
  }

  void _submit() {
    if (_form.currentState!.validate()) {
      Navigator.pop<NfcHistoryEditResult>(context, (
        name: _name.text.trim(),
        notes: _notes.text,
        category: _category,
        customerName: _customer.text.trim(),
        customerPhone: _phone.text.trim(),
      ));
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final keyboardInset = MediaQuery.viewInsetsOf(context).bottom;

    return Padding(
      padding: EdgeInsets.only(bottom: keyboardInset),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.85,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 12, 12),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(widget.title, style: theme.textTheme.titleLarge),
                        if (widget.chipSummary != null) ...[
                          const SizedBox(height: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: colors.surfaceContainerLow,
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.nfc_rounded,
                                  size: 14,
                                  color: colors.onSurfaceVariant,
                                ),
                                const SizedBox(width: 6),
                                Flexible(
                                  child: Text(
                                    widget.chipSummary!,
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      color: colors.onSurfaceVariant,
                                      fontWeight: FontWeight.w500,
                                    ),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close',
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
                child: Form(
                  key: _form,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      TextFormField(
                        controller: _name,
                        maxLength: 80,
                        buildCounter: _noCounter,
                        textInputAction: TextInputAction.next,
                        decoration: const InputDecoration(
                          labelText: 'Name',
                          prefixIcon: Icon(Icons.badge_outlined),
                        ),
                        validator: (value) =>
                            value == null || value.trim().isEmpty
                            ? 'Enter a name.'
                            : null,
                      ),
                      const SizedBox(height: 14),
                      TextFormField(
                        controller: _phone,
                        maxLength: 32,
                        buildCounter: _noCounter,
                        keyboardType: TextInputType.phone,
                        textInputAction: TextInputAction.next,
                        decoration: const InputDecoration(
                          labelText: 'Phone number (optional)',
                          hintText: 'e.g. 0901234567',
                          prefixIcon: Icon(Icons.phone_outlined),
                        ),
                      ),
                      const SizedBox(height: 14),
                      AppSelect<NfcCardCategory>(
                        label: 'Card category',
                        value: _category,
                        items: [
                          for (final category in NfcCardCategory.values)
                            SelectOption(
                              value: category,
                              label: category.label,
                            ),
                        ],
                        onChanged: (value) {
                          if (value != null) setState(() => _category = value);
                        },
                      ),
                      const SizedBox(height: 14),
                      TextFormField(
                        controller: _customer,
                        maxLength: 80,
                        buildCounter: _noCounter,
                        textInputAction: TextInputAction.next,
                        decoration: const InputDecoration(
                          labelText: 'Customer / owner (optional)',
                          prefixIcon: Icon(Icons.person_outline_rounded),
                        ),
                      ),
                      const SizedBox(height: 14),
                      TextFormField(
                        controller: _notes,
                        maxLength: 2000,
                        buildCounter: _noCounter,
                        minLines: 2,
                        maxLines: 4,
                        decoration: const InputDecoration(
                          labelText: 'Notes (optional)',
                          alignLabelWithHint: true,
                          prefixIcon: Padding(
                            padding: EdgeInsets.only(bottom: 24),
                            child: Icon(Icons.notes_rounded),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
              child: Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => Navigator.pop(context),
                      child: const Text('Cancel'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    flex: 2,
                    child: FilledButton.icon(
                      onPressed: _submit,
                      icon: const Icon(Icons.check_rounded),
                      label: const Text('Save'),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

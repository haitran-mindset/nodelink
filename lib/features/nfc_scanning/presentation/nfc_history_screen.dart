import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/services/nfc/nfc.dart';
import '../application/nfc_controller.dart';
import '../application/nfc_history_provider.dart';
import '../data/nfc_history_repository.dart';
import '../data/nfc_dump_exporter.dart';
import '../data/nfc_dump_file_reader.dart';
import 'nfc_clone_screen.dart';
import 'nfc_data_tools_screen.dart';
import 'nfc_history_editor.dart';
import 'widgets/nfc_result_card.dart';

enum _EntryMenuAction { exportJson, exportText, edit, delete }

class NfcHistoryScreen extends ConsumerStatefulWidget {
  const NfcHistoryScreen({
    super.key,
    this.currentScan,
    this.selecting = false,
    this.fileReader = const NfcDumpFileReader(),
    this.exporter = const NfcDumpExporter(),
    this.backupPicker,
  });
  final NfcSessionResult? currentScan;
  final bool selecting;
  final NfcDumpFileReader fileReader;
  final NfcDumpExporter exporter;
  final Future<String?> Function()? backupPicker;
  @override
  ConsumerState<NfcHistoryScreen> createState() => _NfcHistoryScreenState();
}

class _NfcHistoryScreenState extends ConsumerState<NfcHistoryScreen> {
  late final NfcHistoryRepository _repository;
  List<NfcHistoryEntry> _entries = [];
  bool _busy = false;
  String? _error;
  String _query = '';
  NfcHistoryOrigin? _originFilter;
  NfcCardCategory? _categoryFilter;
  bool _selectionMode = false;
  final Set<String> _selectedIds = {};

  @override
  void initState() {
    super.initState();
    _repository = ref.read(nfcHistoryRepositoryProvider);
    unawaited(_perform(() async {}));
  }

  Future<void> _perform(Future<void> Function() action) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
      final entries = await _repository.list();
      if (mounted) setState(() => _entries = entries);
    } catch (error) {
      if (mounted) {
        setState(
          () => _error = error is FormatException ? error.message : 'Unable to access local history. Existing data was not changed. Try again.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _save(
    NfcSessionResult scan,
    NfcHistoryOrigin origin,
    String name,
  ) => _perform(() async {
    await saveNfcScanWithDialog(
      context: context,
      repository: _repository,
      scan: scan,
      origin: origin,
      defaultName: name,
      existingEntries: _entries,
    );
  });

  Future<void> _import() => _perform(() async {
    final file = await widget.fileReader.pick();
    if (!mounted || file == null) return;
    await saveNfcScanWithDialog(
      context: context,
      repository: _repository,
      scan: file.scan,
      origin: NfcHistoryOrigin.imported,
      defaultName: file.name,
      existingEntries: _entries,
    );
  });

  Future<void> _edit(NfcHistoryEntry entry) async {
    final uid = entry.scan.tag.uid?.trim() ?? '';
    final text = await showNfcHistoryEditorSheet(
      context: context,
      name: entry.name,
      notes: entry.notes,
      category: entry.category,
      customerName: entry.customerName,
      customerPhone: entry.customerPhone,
      title: 'Edit saved NFC card',
      chipSummary: uid.isEmpty
          ? entry.scan.tag.type
          : '${entry.scan.tag.type} • $uid',
    );
    if (!mounted || text == null) return;
    await _perform(
      () => _repository.update(
        entry.id,
        name: text.name,
        notes: text.notes,
        category: text.category,
        customerName: text.customerName,
        customerPhone: text.customerPhone,
      ),
    );
  }

  Future<void> _delete(NfcHistoryEntry entry) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete snapshot?'),
        content: Text('Remove "${entry.name}" from this device?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (mounted && confirmed == true) {
      await _perform(() => _repository.remove(entry.id));
    }
  }

  Future<void> _deleteSelected() async {
    if (_selectedIds.isEmpty) return;
    final count = _selectedIds.length;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Delete $count saved ${count == 1 ? 'card' : 'cards'}?'),
        content: const Text(
          'Selected snapshots will be permanently removed from this device.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true) return;
    final toRemove = Set<String>.from(_selectedIds);
    await _perform(() => _repository.removeMany(toRemove));
    if (mounted) {
      setState(() {
        _selectedIds.clear();
        _selectionMode = false;
      });
    }
  }

  void _toggleSelection(String id) {
    setState(() {
      if (_selectedIds.contains(id)) {
        _selectedIds.remove(id);
      } else {
        _selectedIds.add(id);
      }
    });
  }

  Future<void> _copyPhone(String phone) async {
    await Clipboard.setData(ClipboardData(text: phone));
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Copied $phone')),
      );
    }
  }

  Future<void> _exportEntry(NfcHistoryEntry entry, {required bool json}) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final contents = json
          ? NfcDataTools.dumpJson(entry.scan)
          : NfcDataTools.dumpText(entry.scan);
      final fileName = _entryExportFileName(entry, json ? 'json' : 'txt');
      final saved = await widget.exporter.save(
        contents,
        fileName: fileName,
        json: json,
      );
      if (mounted && saved) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Exported $fileName')),
        );
      }
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Unable to export "${entry.name}". Try again.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _exportBackup() async {
    if (_busy || _entries.isEmpty) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final contents = await _repository.exportBackupJson();
      final saved = await widget.exporter.save(
        contents,
        fileName: 'nfc-history-backup.json',
        json: true,
      );
      if (mounted && saved) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Saved nfc-history-backup.json')),
        );
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => _error = 'Unable to export history backup. Try again.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<String?> _pickBackupJson() async {
    if (widget.backupPicker != null) return widget.backupPicker!();
    final files = await FilePicker.pickFiles(
      dialogTitle: 'Restore NFC history backup',
      type: FileType.custom,
      allowedExtensions: const ['json'],
    );
    if (files.isEmpty) return null;
    final selected = files.single;
    if (selected.path == null) return null;
    return File(selected.path!).readAsString();
  }

  Future<void> _restoreBackup() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final raw = await _pickBackupJson();
      if (!mounted || raw == null) return;
      final added = await _repository.importBackupJson(raw);
      final entries = await _repository.list();
      if (mounted) {
        setState(() => _entries = entries);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              added == 0
                  ? 'All backup entries already exist in history.'
                  : 'Restored $added history ${added == 1 ? 'entry' : 'entries'}.',
            ),
          ),
        );
      }
    } catch (error) {
      if (mounted) {
        setState(
          () => _error = error is FormatException ? error.message : 'Unable to restore history backup. Existing data was not changed.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final query = _query.trim().toLowerCase();
    final entries = _entries
        .where(
          (entry) =>
              (_originFilter == null || entry.origin == _originFilter) &&
              (_categoryFilter == null || entry.category == _categoryFilter) &&
              '${entry.name} ${entry.customerName} ${entry.customerPhone} ${entry.category.label} ${entry.notes} ${entry.scan.tag.uid ?? ''} ${entry.originLabel}'
                  .toLowerCase()
                  .contains(query),
        )
        .toList();
    return Scaffold(
      appBar: _selectionMode
          ? AppBar(
              leading: IconButton(
                tooltip: 'Exit selection',
                onPressed: () => setState(() {
                  _selectionMode = false;
                  _selectedIds.clear();
                }),
                icon: const Icon(Icons.close_rounded),
              ),
              title: Text('${_selectedIds.length} selected'),
              actions: [
                IconButton(
                  tooltip:
                      entries.isNotEmpty &&
                          entries.every((e) => _selectedIds.contains(e.id))
                      ? 'Deselect all'
                      : 'Select all',
                  onPressed: entries.isEmpty
                      ? null
                      : () => setState(() {
                          final allSelected = entries.every(
                            (e) => _selectedIds.contains(e.id),
                          );
                          if (allSelected) {
                            _selectedIds.clear();
                          } else {
                            _selectedIds.addAll(entries.map((e) => e.id));
                          }
                        }),
                  icon: Icon(
                    entries.isNotEmpty &&
                            entries.every((e) => _selectedIds.contains(e.id))
                        ? Icons.deselect_rounded
                        : Icons.select_all_rounded,
                  ),
                ),
                IconButton(
                  tooltip: 'Delete selected',
                  onPressed: _busy || _selectedIds.isEmpty
                      ? null
                      : _deleteSelected,
                  icon: const Icon(Icons.delete_outline),
                ),
              ],
            )
          : AppBar(
              title: Text(
                widget.selecting ? 'Choose saved data' : 'Scan history',
              ),
              actions: [
                if (!widget.selecting) ...[
                  IconButton(
                    tooltip: 'Select multiple',
                    onPressed: _busy || _entries.isEmpty
                        ? null
                        : () => setState(() {
                            _selectionMode = true;
                            _selectedIds.clear();
                          }),
                    icon: const Icon(Icons.checklist_rounded),
                  ),
                  IconButton(
                    tooltip: 'Restore history backup',
                    onPressed: _busy ? null : _restoreBackup,
                    icon: const Icon(Icons.upload_file_outlined),
                  ),
                  IconButton(
                    tooltip: 'Export history backup',
                    onPressed: _busy || _entries.isEmpty ? null : _exportBackup,
                    icon: const Icon(Icons.download_outlined),
                  ),
                ],
                IconButton(
                  tooltip: 'Refresh history',
                  onPressed: _busy ? null : () => _perform(() async {}),
                  icon: const Icon(Icons.refresh),
                ),
              ],
            ),
      body: SafeArea(
        child: ListView(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    'Saved on this device. Imported capabilities are file metadata, not measurements from this phone.',
                  ),
                  if (!widget.selecting && _entries.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    _ServiceSummaryStrip(entries: _entries),
                  ],
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 12,
                    runSpacing: 12,
                    children: [
                      if (widget.currentScan != null &&
                          !widget.currentScan!.written)
                        FilledButton.icon(
                          onPressed: _busy
                              ? null
                              : () => _save(
                                  widget.currentScan!,
                                  NfcHistoryOrigin.scan,
                                  widget.currentScan!.tag.type,
                                ),
                          icon: const Icon(Icons.bookmark_add_outlined),
                          label: const Text('Save scan'),
                        ),
                      OutlinedButton.icon(
                        onPressed: _busy ? null : _import,
                        icon: const Icon(Icons.file_open_outlined),
                        label: const Text('Import dump'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    decoration: const InputDecoration(
                      labelText: 'Search history',
                      prefixIcon: Icon(Icons.search),
                    ),
                    onChanged: (value) => setState(() => _query = value),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      ChoiceChip(
                        label: const Text('All'),
                        selected: _originFilter == null,
                        onSelected: (_) => setState(() => _originFilter = null),
                      ),
                      ChoiceChip(
                        label: const Text('Scan'),
                        selected: _originFilter == NfcHistoryOrigin.scan,
                        onSelected: (_) => setState(
                          () => _originFilter = NfcHistoryOrigin.scan,
                        ),
                      ),
                      ChoiceChip(
                        label: const Text('Imported'),
                        selected: _originFilter == NfcHistoryOrigin.imported,
                        onSelected: (_) => setState(
                          () => _originFilter = NfcHistoryOrigin.imported,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: FilterChip(
                            label: const Text('All types'),
                            selected: _categoryFilter == null,
                            onSelected: (_) =>
                                setState(() => _categoryFilter = null),
                          ),
                        ),
                        for (final category in NfcCardCategory.values)
                          Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: FilterChip(
                              label: Text(category.label),
                              selected: _categoryFilter == category,
                              onSelected: (_) =>
                                  setState(() => _categoryFilter = category),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            if (_busy)
              const Padding(
                padding: EdgeInsets.all(8),
                child: Text('Updating history…'),
              ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.all(12),
                child: Text(
                  _error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
            if (entries.isEmpty)
              Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  _busy
                      ? 'Loading…'
                      : _error != null
                      ? 'History unavailable. Try refreshing.'
                      : _entries.isEmpty
                      ? 'No saved snapshots yet. Save a scan or import a dump.'
                      : 'No matching snapshots.',
                ),
              )
            else
              for (final entry in entries)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                  child: _entryCard(entry),
                ),
          ],
        ),
      ),
    );
  }

  Widget _entryCard(NfcHistoryEntry entry) {
    final isSelected = _selectedIds.contains(entry.id);
    final canRecopy =
        entry.scan.records.isNotEmpty ||
        (entry.scan.memory != null &&
            extractWritableClassicDataBlocks(entry.scan.memory!).isNotEmpty);
    final hasQuickActions = canRecopy || entry.customerPhone.isNotEmpty;
    return Card(
      child: Column(
        children: [
          ListTile(
            enabled: !_busy,
            leading: _selectionMode
                ? Checkbox(
                    value: isSelected,
                    onChanged: _busy ? null : (_) => _toggleSelection(entry.id),
                  )
                : Icon(
                    entry.origin == NfcHistoryOrigin.scan
                        ? Icons.nfc
                        : Icons.description_outlined,
                  ),
            title: Text(entry.name),
            subtitle: Text(
              '${entry.originLabel} · ${entry.category.label} · ${_date(entry.createdAt)}'
              '${entry.customerName.isEmpty && entry.customerPhone.isEmpty ? '' : '\n${[if (entry.customerName.isNotEmpty) entry.customerName, if (entry.customerPhone.isNotEmpty) entry.customerPhone].join(' · ')}'}'
              '${entry.copiesMade > 0 ? ' · ${entry.copiesMade} copies' : ''}'
              '\n${entry.scan.tag.uid ?? 'UID not reported'} · ${NfcReadCoverage.inspect(entry.scan).label}',
            ),
            trailing: _selectionMode
                ? null
                : widget.selecting
                ? const Icon(Icons.add_circle_outline)
                : PopupMenuButton<_EntryMenuAction>(
                    enabled: !_busy,
                    tooltip: 'More actions',
                    icon: const Icon(Icons.more_vert_rounded),
                    onSelected: (action) {
                      switch (action) {
                        case _EntryMenuAction.exportJson:
                          unawaited(_exportEntry(entry, json: true));
                        case _EntryMenuAction.exportText:
                          unawaited(_exportEntry(entry, json: false));
                        case _EntryMenuAction.edit:
                          unawaited(_edit(entry));
                        case _EntryMenuAction.delete:
                          unawaited(_delete(entry));
                      }
                    },
                    itemBuilder: (context) => [
                      const PopupMenuItem(
                        value: _EntryMenuAction.exportJson,
                        child: ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          leading: Icon(Icons.download_outlined),
                          title: Text('Export JSON dump'),
                        ),
                      ),
                      const PopupMenuItem(
                        value: _EntryMenuAction.exportText,
                        child: ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          leading: Icon(Icons.description_outlined),
                          title: Text('Export summary (.txt)'),
                        ),
                      ),
                      const PopupMenuItem(
                        value: _EntryMenuAction.edit,
                        child: ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          leading: Icon(Icons.edit_outlined),
                          title: Text('Edit'),
                        ),
                      ),
                      PopupMenuItem(
                        value: _EntryMenuAction.delete,
                        child: ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          leading: Icon(
                            Icons.delete_outline,
                            color: Theme.of(context).colorScheme.error,
                          ),
                          title: Text(
                            'Delete',
                            style: TextStyle(
                              color: Theme.of(context).colorScheme.error,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
            onLongPress: widget.selecting || _busy
                ? null
                : () {
                    setState(() {
                      _selectionMode = true;
                      _selectedIds.add(entry.id);
                    });
                  },
            onTap: () {
              if (_selectionMode) {
                _toggleSelection(entry.id);
              } else if (widget.selecting) {
                Navigator.pop(context, entry);
              } else {
                Navigator.push<void>(
                  context,
                  MaterialPageRoute(
                    builder: (_) => _HistoryDetail(
                      entry: entry,
                      onExportJson: () => _exportEntry(entry, json: true),
                    ),
                  ),
                );
              }
            },
          ),
          if (!widget.selecting && !_selectionMode && hasQuickActions)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Wrap(
                alignment: WrapAlignment.end,
                spacing: 8,
                runSpacing: 4,
                children: [
                  if (entry.customerPhone.isNotEmpty)
                    TextButton.icon(
                      onPressed: _busy
                          ? null
                          : () => _copyPhone(entry.customerPhone),
                      icon: const Icon(Icons.phone_outlined),
                      label: const Text('Copy phone'),
                    ),
                  if (canRecopy)
                    TextButton.icon(
                      onPressed: _busy
                          ? null
                          : () async {
                              await Navigator.push<void>(
                                context,
                                MaterialPageRoute(
                                  builder: (_) => NfcCloneScreen(
                                    sourceScan: entry.scan,
                                    historyEntryId: entry.id,
                                    sourceLabel: entry.name,
                                  ),
                                ),
                              );
                              if (mounted) {
                                await _perform(() async {});
                              }
                            },
                      icon: const Icon(Icons.copy_all_rounded),
                      label: const Text('Re-copy'),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

String _date(DateTime value) {
  final local = value.toLocal();
  String two(int number) => number.toString().padLeft(2, '0');
  return '${local.year}-${two(local.month)}-${two(local.day)} ${two(local.hour)}:${two(local.minute)}';
}

String _entryExportFileName(NfcHistoryEntry entry, String ext) {
  final slug = entry.name
      .trim()
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
      .replaceAll(RegExp(r'^-+|-+$'), '');
  final uidPart = (entry.scan.tag.uid ?? '')
      .replaceAll(RegExp(r'[^a-fA-F0-9]+'), '')
      .toLowerCase();
  final base = slug.isEmpty ? 'nfc-card' : slug;
  return uidPart.isEmpty ? '$base.$ext' : '$base-$uidPart.$ext';
}

class _HistoryDetail extends StatelessWidget {
  const _HistoryDetail({required this.entry, this.onExportJson});
  final NfcHistoryEntry entry;
  final VoidCallback? onExportJson;
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(entry.name, maxLines: 1, overflow: TextOverflow.ellipsis),
      actions: [
        if (onExportJson != null)
          IconButton(
            tooltip: 'Export JSON dump',
            onPressed: onExportJson,
            icon: const Icon(Icons.download_outlined),
          ),
      ],
    ),
    body: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(
          '${entry.originLabel} · ${_date(entry.createdAt)}',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 8),
        const Text(
          'Saved snapshot. Hardware capabilities and data have not been rechecked.',
        ),
        if (entry.customerName.isNotEmpty || entry.customerPhone.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Row(
              children: [
                Expanded(
                  child: SelectableText(
                    [
                      if (entry.customerName.isNotEmpty)
                        'Customer: ${entry.customerName}',
                      if (entry.customerPhone.isNotEmpty)
                        'Phone: ${entry.customerPhone}',
                    ].join(' · '),
                  ),
                ),
                if (entry.customerPhone.isNotEmpty)
                  IconButton(
                    tooltip: 'Copy phone',
                    icon: const Icon(Icons.copy_rounded, size: 18),
                    onPressed: () {
                      unawaited(
                        Clipboard.setData(
                          ClipboardData(text: entry.customerPhone),
                        ),
                      );
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text('Copied ${entry.customerPhone}'),
                        ),
                      );
                    },
                  ),
              ],
            ),
          ),
        if (entry.notes.isNotEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: SelectableText(entry.notes),
          ),
        const SizedBox(height: 16),
        NfcResultCard(result: NfcResult(entry.scan, null), savedSnapshot: true),
        const SizedBox(height: 16),
        Card(
          child: ListTile(
            leading: const Icon(Icons.data_object),
            title: const Text('Data Tools'),
            subtitle: const Text('Convert, inspect and export saved data'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.push<void>(
              context,
              MaterialPageRoute(
                builder: (_) => NfcDataToolsScreen(scan: entry.scan),
              ),
            ),
          ),
        ),
      ],
    ),
  );
}

class _ServiceSummaryStrip extends StatelessWidget {
  const _ServiceSummaryStrip({required this.entries});

  final List<NfcHistoryEntry> entries;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final now = DateTime.now();
    final totalCopies = entries.fold<int>(0, (sum, e) => sum + e.copiesMade);
    final thisMonth = entries.where((e) {
      final local = e.createdAt.toLocal();
      return local.year == now.year && local.month == now.month;
    }).length;

    final categoryCounts = <NfcCardCategory, int>{};
    for (final entry in entries) {
      categoryCounts[entry.category] =
          (categoryCounts[entry.category] ?? 0) + 1;
    }
    final sortedCategories = categoryCounts.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));

    Widget pill(String text, {bool highlight = false}) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: highlight
            ? colors.primaryContainer.withValues(alpha: 0.5)
            : colors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        text,
        style: theme.textTheme.bodySmall?.copyWith(
          color: highlight ? colors.onPrimaryContainer : colors.onSurface,
          fontWeight: FontWeight.w600,
        ),
      ),
    );

    return Wrap(
      spacing: 6,
      runSpacing: 6,
      children: [
        pill('Saved: ${entries.length}'),
        pill('Copies: $totalCopies'),
        pill('This month: $thisMonth'),
        for (final item in sortedCategories.take(3))
          pill('${item.key.label}: ${item.value}', highlight: true),
      ],
    );
  }
}

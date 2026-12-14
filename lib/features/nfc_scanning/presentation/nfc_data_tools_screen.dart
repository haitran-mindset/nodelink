import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/services/nfc/nfc.dart';
import '../../../shared/widgets/app_select.dart';
import '../../../shared/widgets/page_frame.dart';
import '../../../shared/widgets/ui_components.dart';
import '../application/nfc_data_tools_controller.dart';
import '../data/nfc_dump_exporter.dart';

class NfcDataToolsScreen extends StatefulWidget {
  const NfcDataToolsScreen({
    super.key,
    this.scan,
    this.exporter = const NfcDumpExporter(),
  });

  final NfcSessionResult? scan;
  final NfcDumpExporter exporter;

  @override
  State<NfcDataToolsScreen> createState() => _NfcDataToolsScreenState();
}

class _NfcDataToolsScreenState extends State<NfcDataToolsScreen> {
  final _input = TextEditingController();
  late final NfcDataToolsController _controller;

  @override
  void initState() {
    super.initState();
    _controller = NfcDataToolsController(
      scan: widget.scan,
      exporter: widget.exporter,
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    _input.dispose();
    super.dispose();
  }

  Future<void> _handleExport(
    BuildContext buttonContext, {
    bool save = false,
  }) async {
    final box = buttonContext.findRenderObject() as RenderBox;
    final origin = box.localToGlobal(Offset.zero) & box.size;
    final savedName = await _controller.exportDump(save: save, origin: origin);
    if (mounted && savedName != null) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Saved $savedName')));
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _controller,
      builder: (context, _) => _buildContent(context),
    );
  }

  Widget _buildContent(BuildContext context) {
    final scan = widget.scan;
    final readBlocks = _controller.readBlocks;
    final selected = _controller.selectedBlock;
    final canLoad = _controller.hasNdefRecords;
    final showNdef = _controller.showNdefSource;
    final canLoadData = _controller.canLoadData;
    final classic =
        scan?.tag.classicMemoryAvailable == true || scan?.memory != null;
    final scanSummary = showNdef
        ? '${scan!.records.length} NDEF records ready to inspect'
        : readBlocks.isNotEmpty
        ? '${readBlocks.length} memory blocks ready to inspect'
        : scan == null
        ? 'Scan a tag in NFC Studio first, then return here.'
        : scan.memory != null
        ? 'No memory blocks were read. Check the key and scan again.'
        : classic
        ? 'Only tag details were scanned. Run Read NFC again to read Classic memory automatically. For protected sectors, select Custom key in Read options.'
        : 'This scan contains no NDEF records or readable memory bytes.';
    final colors = Theme.of(context).colorScheme;
    final bytes = _controller.bytes;
    final records = _controller.records;

    return PageFrame(
      title: 'NFC Data Tools',
      children: [
        Card(
          color: colors.primaryContainer,
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Icon(Icons.nfc_rounded, color: colors.onPrimaryContainer),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        'Scanned data',
                        style: Theme.of(context).textTheme.titleMedium
                            ?.copyWith(color: colors.onPrimaryContainer),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Text(
                  scan?.tag.type ?? 'No scan available',
                  style: TextStyle(
                    color: colors.onPrimaryContainer,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  scanSummary,
                  style: TextStyle(color: colors.onPrimaryContainer),
                ),
                const SizedBox(height: 16),
                if (canLoad && selected != null) ...[
                  AppSelect<bool>(
                    label: 'Data source',
                    value: showNdef,
                    items: const [
                      SelectOption(value: true, label: 'NDEF records'),
                      SelectOption(value: false, label: 'Classic memory'),
                    ],
                    onChanged: (value) {
                      if (value != null) _controller.setPreferNdef(value);
                    },
                  ),
                  const SizedBox(height: 16),
                ],
                if (!showNdef && selected != null) ...[
                  AppSelect<int>(
                    value: selected.block.index,
                    label: 'Scanned memory block',
                    items: [
                      for (final entry in readBlocks)
                        SelectOption(
                          value: entry.block.index,
                          label:
                              'Sector ${entry.sector} · Block ${entry.block.index}',
                        ),
                    ],
                    onChanged: _controller.setSelectedBlockIndex,
                  ),
                  const SizedBox(height: 16),
                ],
                FilledButton.icon(
                  onPressed: !canLoadData
                      ? null
                      : () {
                          FocusScope.of(context).unfocus();
                          final text = showNdef
                              ? _controller.loadScannedNdef()
                              : _controller.loadMemoryBlock(selected!);
                          if (text != null) _input.text = text;
                        },
                  icon: const Icon(Icons.input_rounded),
                  label: const Text('Load scanned data'),
                ),
                if (!showNdef && selected != null) ...[
                  const SizedBox(height: 12),
                  const Text(
                    'Loads one successfully read block at a time. Unread blocks are excluded; gaps are never filled with zeros.',
                  ),
                ],
              ],
            ),
          ),
        ),
        SurfacePanel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SectionTitle('Input'),
              const SizedBox(height: 16),
              AppSelect<NfcByteFormat>(
                key: ValueKey(_controller.inputFormat),
                value: _controller.inputFormat,
                label: 'Input format',
                items: [
                  for (final format in NfcByteFormat.values)
                    SelectOption(value: format, label: format.label),
                ],
                onChanged: (value) {
                  if (value != null) _controller.setInputFormat(value);
                },
              ),
              const SizedBox(height: 16),
              TextField(
                controller: _input,
                minLines: 3,
                maxLines: 7,
                autocorrect: false,
                enableSuggestions: false,
                onChanged: (_) => _controller.clearParsedOutput(),
                decoration: const InputDecoration(
                  labelText: 'Input data',
                  alignLabelWithHint: true,
                  helperText: 'Paste bytes or load a scan. Up to 64 KiB.',
                  helperMaxLines: 2,
                ),
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 12,
                runSpacing: 8,
                children: [
                  FilledButton(
                    onPressed: () {
                      FocusScope.of(context).unfocus();
                      _controller.convert(_input.text);
                    },
                    child: const Text('Convert bytes'),
                  ),
                  OutlinedButton(
                    onPressed: () {
                      FocusScope.of(context).unfocus();
                      _controller.convert(_input.text, analyze: true);
                    },
                    child: const Text('Analyze NDEF'),
                  ),
                ],
              ),
              if (_controller.error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: InfoNotice(message: _controller.error!, isError: true),
                ),
            ],
          ),
        ),
        if (bytes != null)
          SurfacePanel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_controller.loadedSource != null) ...[
                  Text(
                    _controller.loadedSource!,
                    style: Theme.of(context).textTheme.labelLarge,
                  ),
                  const SizedBox(height: 8),
                ],
                SectionTitle(
                  'Output • ${bytes.length} bytes',
                  trailing: IconButton(
                    tooltip: 'Copy output',
                    icon: const Icon(Icons.copy_rounded),
                    onPressed: () async {
                      await Clipboard.setData(
                        ClipboardData(
                          text: NfcDataTools.display(
                            bytes,
                            _controller.outputFormat,
                          ),
                        ),
                      );
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('Copied to clipboard')),
                        );
                      }
                    },
                  ),
                ),
                const SizedBox(height: 12),
                AppSelect<NfcByteFormat>(
                  value: _controller.outputFormat,
                  label: 'Output format',
                  items: [
                    for (final format in NfcByteFormat.values)
                      SelectOption(value: format, label: format.label),
                  ],
                  onChanged: (value) {
                    if (value != null) _controller.setOutputFormat(value);
                  },
                ),
                if (_controller.outputFormat == NfcByteFormat.ascii)
                  const Padding(
                    padding: EdgeInsets.only(top: 8),
                    child: Text('Non-printable bytes appear as dots.'),
                  ),
                const SizedBox(height: 16),
                SelectableText(
                  NfcDataTools.display(bytes, _controller.outputFormat),
                  style: TextStyle(
                    fontFamily: Theme.of(context).platform == TargetPlatform.iOS
                        ? 'Menlo'
                        : 'monospace',
                    fontSize: 13,
                  ),
                ),
              ],
            ),
          ),
        if (records != null)
          SurfacePanel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SectionTitle('NDEF • ${records.length} records'),
                for (final (index, record) in records.indexed)
                  ExpansionTile(
                    tilePadding: EdgeInsets.zero,
                    initiallyExpanded: records.length == 1,
                    title: Text('Record ${index + 1}'),
                    subtitle: Text(
                      '${record.payload.length} bytes • ${record.decodingStatus.name}',
                    ),
                    children: [
                      DetailRow(
                        label: 'Type',
                        value: utf8.decode(record.type, allowMalformed: true),
                      ),
                      if (record.identifier.isNotEmpty)
                        DetailRow(
                          label: 'Identifier',
                          value: nfcHex(record.identifier),
                        ),
                      if (record.text != null) SelectableText(record.text!),
                      if (record.decodingIssue != null)
                        InfoNotice(message: record.decodingIssue!),
                      ExpansionTile(
                        title: const Text('Raw payload'),
                        tilePadding: EdgeInsets.zero,
                        children: [
                          SelectableText(
                            nfcHex(record.payload, separator: ' '),
                          ),
                        ],
                      ),
                    ],
                  ),
              ],
            ),
          ),
        SurfacePanel(
          child: ExpansionTile(
            tilePadding: EdgeInsets.zero,
            title: const Text('Export tag dump'),
            subtitle: const Text('JSON or text file'),
            children: [
              Text(
                scan == null ? 'Scan a tag first to export its data.' : 'Includes all available data from this scan. Choose where to save or share the file.',
              ),
              const SizedBox(height: 16),
              AppSelect<bool>(
                label: 'File format',
                value: _controller.exportJson,
                items: const [
                  SelectOption(value: true, label: 'JSON'),
                  SelectOption(value: false, label: 'Text'),
                ],
                onChanged: scan == null || _controller.exporting
                    ? null
                    : (value) {
                        if (value != null) _controller.setExportJson(value);
                      },
              ),
              const SizedBox(height: 12),
              Text(
                _controller.exportJson ? 'nfc-dump.json' : 'nfc-dump.txt',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 16),
              Builder(
                builder: (buttonContext) => Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  children: [
                    FilledButton.icon(
                      onPressed: scan == null || _controller.exporting
                          ? null
                          : () => _handleExport(buttonContext, save: true),
                      icon: const Icon(Icons.download_rounded),
                      label: const Text('Save file'),
                    ),
                    OutlinedButton.icon(
                      onPressed: scan == null || _controller.exporting
                          ? null
                          : () => _handleExport(buttonContext),
                      icon: const Icon(Icons.share_outlined),
                      label: const Text('Share file'),
                    ),
                  ],
                ),
              ),
              if (_controller.exporting)
                const Padding(
                  padding: EdgeInsets.only(top: 12),
                  child: Text('Preparing export…'),
                ),
              if (_controller.exportError != null)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: InfoNotice(
                    message: _controller.exportError!,
                    isError: true,
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

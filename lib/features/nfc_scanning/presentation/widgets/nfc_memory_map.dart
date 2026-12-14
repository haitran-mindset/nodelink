import 'package:flutter/material.dart';

import '../../../../core/services/nfc/nfc.dart';
import '../../../../shared/widgets/ui_components.dart';
import '../../../../shared/widgets/app_select.dart';
import 'nfc_memory_bytes.dart';

class NfcMemoryMap extends StatefulWidget {
  const NfcMemoryMap({super.key, required this.layout, this.memory});

  final MifareClassicLayout layout;
  final NfcMemoryDump? memory;

  @override
  State<NfcMemoryMap> createState() => _NfcMemoryMapState();
}

class _NfcMemoryMapState extends State<NfcMemoryMap> {
  int? _selectedBlock;
  int _selectedSector = 0;
  NfcByteFormat _format = NfcByteFormat.hex;

  static String roleLabel(MifareBlockRole role) => switch (role) {
    MifareBlockRole.manufacturer => 'Manufacturer',
    MifareBlockRole.data => 'Data',
    MifareBlockRole.sectorTrailer => 'Sector trailer',
  };

  static String statusLabel(NfcBlockReadStatus status) => switch (status) {
    NfcBlockReadStatus.read => 'Read',
    NfcBlockReadStatus.notRead => 'Not read',
    NfcBlockReadStatus.authenticationFailed => 'Authentication failed',
    NfcBlockReadStatus.readFailed => 'Read failed',
    NfcBlockReadStatus.interrupted => 'Interrupted',
  };

  static IconData statusIcon(NfcBlockReadStatus status) => switch (status) {
    NfcBlockReadStatus.read => Icons.check_circle_outline,
    NfcBlockReadStatus.notRead => Icons.radio_button_unchecked,
    NfcBlockReadStatus.authenticationFailed => Icons.lock_outline,
    NfcBlockReadStatus.readFailed => Icons.error_outline,
    NfcBlockReadStatus.interrupted => Icons.pause_circle_outline,
  };

  @override
  void didUpdateWidget(covariant NfcMemoryMap oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.memory != widget.memory ||
        oldWidget.layout.blockCount != widget.layout.blockCount) {
      _selectedBlock = null;
      _selectedSector = 0;
    }
  }

  String _hexFont(BuildContext context) =>
      Theme.of(context).platform == TargetPlatform.iOS ||
          Theme.of(context).platform == TargetPlatform.macOS
      ? 'Menlo'
      : 'monospace';

  Color _roleColor(BuildContext context, MifareBlockRole role) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return switch (role) {
      MifareBlockRole.data =>
        dark ? const Color(0xFF19334F) : const Color(0xFFE8F1FF),
      MifareBlockRole.sectorTrailer =>
        dark ? const Color(0xFF4B321C) : const Color(0xFFFFF0D9),
      MifareBlockRole.manufacturer =>
        dark ? const Color(0xFF303641) : const Color(0xFFEEF0F3),
    };
  }

  Color _roleForeground(BuildContext context, MifareBlockRole role) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return switch (role) {
      MifareBlockRole.data =>
        dark ? const Color(0xFFA7D1FF) : const Color(0xFF184A8C),
      MifareBlockRole.sectorTrailer =>
        dark ? const Color(0xFFFFD39A) : const Color(0xFF8C4500),
      MifareBlockRole.manufacturer => Theme.of(context).colorScheme.onSurface,
    };
  }

  Color _statusColor(BuildContext context, NfcBlockReadStatus status) {
    final colors = Theme.of(context).colorScheme;
    return switch (status) {
      NfcBlockReadStatus.read =>
        Theme.of(context).brightness == Brightness.dark
            ? const Color(0xFF91DDBB)
            : const Color(0xFF19714D),
      NfcBlockReadStatus.authenticationFailed ||
      NfcBlockReadStatus.readFailed => colors.error,
      _ => colors.outline,
    };
  }

  NfcMemoryBlock? _data(int index) {
    for (final sector in widget.memory?.sectors ?? <NfcMemorySector>[]) {
      for (final block in sector.blocks) {
        if (block.index == index) return block;
      }
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final layout = widget.layout;
    final counts = <NfcBlockReadStatus, int>{};
    for (var block = 0; block < layout.blockCount; block++) {
      final status = layout.statusOfBlock(block, widget.memory);
      counts.update(status, (value) => value + 1, ifAbsent: () => 1);
    }
    final sector = _selectedSector;
    final readCount = counts[NfcBlockReadStatus.read] ?? 0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SurfacePanel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SectionTitle('Memory map', trailing: Text('Read-only')),
              const SizedBox(height: 12),
              Text(
                '$readCount / ${layout.blockCount} blocks read',
                style: theme.textTheme.headlineSmall,
              ),
              const SizedBox(height: 6),
              Text(
                '${layout.memoryBytes} bytes • ${layout.sectorCount} sectors • ${layout.blockCount} blocks',
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 12,
                runSpacing: 8,
                children: [
                  for (final entry in counts.entries)
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          statusIcon(entry.key),
                          size: 16,
                          color: _statusColor(context, entry.key),
                        ),
                        const SizedBox(width: 4),
                        Flexible(
                          child: Text(
                            '${statusLabel(entry.key)} ${entry.value}',
                            style: theme.textTheme.bodySmall,
                          ),
                        ),
                      ],
                    ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        Row(
          children: [
            IconButton.filledTonal(
              tooltip: 'Previous sector',
              onPressed: sector == 0
                  ? null
                  : () => setState(() => _selectedSector--),
              icon: const Icon(Icons.chevron_left_rounded),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: AppSelect<int>(
                key: ValueKey('sector-picker-$sector'),
                value: sector,
                label: 'Select sector',
                items: [
                  for (var i = 0; i < layout.sectorCount; i++)
                    SelectOption(
                      value: i,
                      label: 'Sector $i',
                    ),
                ],
                onChanged: (value) {
                  if (value != null) {
                    setState(() {
                      _selectedSector = value;
                      _selectedBlock = null;
                    });
                  }
                },
              ),
            ),
            const SizedBox(width: 8),
            IconButton.filledTonal(
              tooltip: 'Next sector',
              onPressed: sector == layout.sectorCount - 1
                  ? null
                  : () => setState(() => _selectedSector++),
              icon: const Icon(Icons.chevron_right_rounded),
            ),
          ],
        ),
        const SizedBox(height: 16),
        SurfacePanel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Sector $sector',
                      style: theme.textTheme.titleLarge,
                    ),
                  ),
                  IconButton(
                    key: ValueKey('memory-map-sector-$sector'),
                    tooltip: 'Sector details',
                    onPressed: () => _showSector(context, sector),
                    icon: const Icon(Icons.open_in_full_rounded),
                  ),
                ],
              ),
              Text(_sectorStatus(sector), style: theme.textTheme.bodySmall),
              const SizedBox(height: 16),
              LayoutBuilder(
                builder: (context, constraints) {
                  final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
                  final columns = (constraints.maxWidth / (56 * scale))
                      .floor()
                      .clamp(1, layout.blocksInSector(sector).clamp(1, 8));
                  final width =
                      (constraints.maxWidth - (columns - 1) * 8) / columns;
                  return Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (
                        var offset = 0;
                        offset < layout.blocksInSector(sector);
                        offset++
                      )
                        SizedBox(
                          width: width,
                          child: _block(
                            context,
                            layout.firstBlockOfSector(sector) + offset,
                          ),
                        ),
                    ],
                  );
                },
              ),
              const SizedBox(height: 12),
              Text(
                'Tap a block for its address, type and read status.',
                style: theme.textTheme.bodySmall,
              ),
              const Divider(height: 28),
              _formatPicker(null),
              const SizedBox(height: 12),
              for (
                var offset = 0;
                offset < layout.blocksInSector(sector);
                offset++
              ) ...[
                _sectorBlock(
                  context,
                  layout.firstBlockOfSector(sector) + offset,
                ),
                if (offset < layout.blocksInSector(sector) - 1)
                  const Divider(height: 24),
              ],
            ],
          ),
        ),
        const SizedBox(height: 16),
        ExpansionTile(
          tilePadding: const EdgeInsets.symmetric(horizontal: 16),
          title: const Text('Color guide'),
          subtitle: const Text('Block types, read status and HEX fields'),
          childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final role in MifareBlockRole.values)
                  Chip(
                    label: Text(roleLabel(role)),
                    backgroundColor: _roleColor(context, role),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            const Text(
              'Grid fill identifies block type. Green borders mean read; red borders mean access or read failure.',
            ),
            const Divider(height: 24),
            const NfcHexLegend(),
            const SizedBox(height: 12),
            const Text(
              'HEX colors identify byte roles. Key slots show only bytes returned by the tag, which may be masked; authentication keys are never inserted into the dump.',
            ),
          ],
        ),
      ],
    );
  }

  String _sectorStatus(int sector) {
    final first = widget.layout.firstBlockOfSector(sector);
    final statuses = [
      for (var i = 0; i < widget.layout.blocksInSector(sector); i++)
        widget.layout.statusOfBlock(first + i, widget.memory),
    ];
    if (statuses.every((s) => s == statuses.first)) {
      return statusLabel(statuses.first);
    }
    return '${statuses.where((s) => s == NfcBlockReadStatus.read).length}/${statuses.length} blocks read';
  }

  Widget _block(BuildContext context, int index) {
    final role = widget.layout.roleOfBlock(index);
    final status = widget.layout.statusOfBlock(index, widget.memory);
    final selected = index == _selectedBlock;
    return Semantics(
      label:
          'Block $index, sector ${widget.layout.sectorOfBlock(index)}, ${roleLabel(role)}, ${statusLabel(status)}',
      button: true,
      selected: selected,
      child: Material(
        color: _roleColor(context, role),
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          key: ValueKey('memory-map-block-$index'),
          borderRadius: BorderRadius.circular(12),
          onTap: () => _showDetail(context, index),
          child: Container(
            constraints: const BoxConstraints(minHeight: 76),
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: _statusColor(context, status),
                width: selected ? 3 : 2,
              ),
            ),
            child: ExcludeSemantics(
              child: Column(
                children: [
                  Text(
                    '#${index.toString().padLeft(2, '0')}',
                    style: TextStyle(
                      fontFamily: _hexFont(context),
                      fontWeight: FontWeight.w700,
                      color: _roleForeground(context, role),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Icon(
                    statusIcon(status),
                    size: 20,
                    color: _statusColor(context, status),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _showSector(BuildContext context, int sector) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (context) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
          child: StatefulBuilder(
            builder: (context, update) => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Sector $sector details',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 12),
                Text(
                  '${widget.layout.blocksInSector(sector)} blocks • ${_sectorStatus(sector)}',
                ),
                const SizedBox(height: 12),
                _formatPicker(update),
                for (
                  var offset = 0;
                  offset < widget.layout.blocksInSector(sector);
                  offset++
                ) ...[
                  const Divider(height: 24),
                  _sectorBlock(
                    context,
                    widget.layout.firstBlockOfSector(sector) + offset,
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _sectorBlock(BuildContext context, int index) {
    final data = _data(index);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Block $index • ${roleLabel(widget.layout.roleOfBlock(index))}',
          style: Theme.of(context).textTheme.titleSmall,
        ),
        Text(statusLabel(widget.layout.statusOfBlock(index, widget.memory))),
        const SizedBox(height: 8),
        if (data?.isRead == true)
          NfcMemoryBytes(
            bytes: data!.bytes,
            role: widget.layout.roleOfBlock(index),
            format: _format,
          )
        else
          const Text('No data read'),
      ],
    );
  }

  Widget _formatPicker(StateSetter? update) => AppSelect<NfcByteFormat>(
    key: ValueKey(_format),
    value: _format,
    label: 'Data format',
    items: [
      for (final format in NfcByteFormat.values)
        SelectOption(value: format, label: format.label),
    ],
    onChanged: (value) {
      if (value != null) {
        setState(() => _format = value);
        update?.call(() {});
      }
    },
  );

  void _showDetail(BuildContext context, int index) {
    setState(() => _selectedBlock = index);
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (context) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
          child: StatefulBuilder(
            builder: (context, update) =>
                _detail(context, index, update: update),
          ),
        ),
      ),
    );
  }

  Widget _detail(BuildContext context, int index, {StateSetter? update}) {
    final layout = widget.layout;
    final sector = layout.sectorOfBlock(index);
    NfcMemoryBlock? data;
    for (final item in widget.memory?.sectors ?? <NfcMemorySector>[]) {
      for (final block in item.blocks) {
        if (block.index == index) data = block;
      }
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Block $index', style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 12),
        DetailRow(label: 'Sector', value: '$sector'),
        DetailRow(
          label: 'Byte range',
          value: '${index * 16}–${index * 16 + 15}',
        ),
        DetailRow(label: 'Role', value: roleLabel(layout.roleOfBlock(index))),
        DetailRow(
          label: 'Status',
          value: statusLabel(layout.statusOfBlock(index, widget.memory)),
        ),
        if (layout.roleOfBlock(index) == MifareBlockRole.sectorTrailer)
          const Text(
            'Sector trailers contain keys and access bits. Protected key bytes are not recovered by reading the block.',
          ),
        if (data?.isRead == true) ...[
          const SizedBox(height: 12),
          _formatPicker(update),
          const SizedBox(height: 12),
          NfcMemoryBytes(
            bytes: data!.bytes,
            role: layout.roleOfBlock(index),
            format: _format,
          ),
        ] else ...[
          const SizedBox(height: 12),
          const Text(
            'No bytes were read for this block. Run a memory scan with a known key to inspect accessible data.',
          ),
        ],
      ],
    );
  }
}

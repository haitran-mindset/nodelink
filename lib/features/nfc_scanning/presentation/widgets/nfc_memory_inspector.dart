import 'package:flutter/material.dart';

import '../../../../core/services/nfc/nfc.dart';
import '../../../../shared/widgets/ui_components.dart';
import '../../../../shared/widgets/app_select.dart';
import 'nfc_memory_bytes.dart';

class NfcMemoryInspector extends StatefulWidget {
  const NfcMemoryInspector({super.key, required this.memory});

  final NfcMemoryDump memory;

  @override
  State<NfcMemoryInspector> createState() => _NfcMemoryInspectorState();
}

class _NfcMemoryInspectorState extends State<NfcMemoryInspector> {
  NfcByteFormat _format = NfcByteFormat.hex;

  @override
  Widget build(BuildContext context) {
    final memory = widget.memory;
    final sectors = {for (final sector in memory.sectors) sector.index: sector};
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionTitle('MIFARE Classic memory'),
        const SizedBox(height: 8),
        Text(
          '${memory.sectorsRead}/${memory.totalSectors} sectors read • ${memory.blocksRead} blocks read',
        ),
        const SizedBox(height: 8),
        const Text(
          'Protected key bytes are not recovered. Only bytes returned by the tag are shown.',
        ),
        const SizedBox(height: 16),
        const NfcHexLegend(),
        const SizedBox(height: 16),
        AppSelect<NfcByteFormat>(
          value: _format,
          label: 'Memory display format',
          items: [
            for (final format in NfcByteFormat.values)
              SelectOption(
                value: format,
                label: format.label,
              ),
          ],
          onChanged: (value) {
            if (value != null) setState(() => _format = value);
          },
        ),
        if (_format == NfcByteFormat.ascii)
          const Padding(
            padding: EdgeInsets.only(top: 8),
            child: Text(
              'Non-printable bytes appear as dots. Original bytes are unchanged.',
            ),
          ),
        if (memory.notice != null)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: InfoNotice(
              message: memory.notice!,
              isError: memory.blocksRead == 0,
            ),
          ),
        for (var index = 0; index < memory.totalSectors; index++)
          _sector(context, index, sectors[index]),
      ],
    );
  }

  Widget _sector(BuildContext context, int index, NfcMemorySector? sector) {
    final status = sector?.status;
    final layout = MifareClassicLayout(widget.memory.totalSectors);
    final count = layout.blocksInSector(index);
    final firstBlock = layout.firstBlockOfSector(index);
    final blocks = {
      for (final block in sector?.blocks ?? <NfcMemoryBlock>[])
        block.index: block,
    };
    return ExpansionTile(
      tilePadding: EdgeInsets.zero,
      title: Text('Sector $index'),
      subtitle: Text(switch (status) {
        NfcSectorStatus.read => '${sector!.blocksRead} blocks read',
        NfcSectorStatus.partial =>
          'Partial read — ${sector!.blocksRead}/${sector.blocks.length} blocks read',
        NfcSectorStatus.authenticationFailed =>
          'Authentication failed — not read',
        NfcSectorStatus.interrupted =>
          'Read interrupted — ${sector!.blocksRead} blocks read',
        null => 'Not read — sector was not attempted',
      }),
      children: [
        for (
          var blockIndex = firstBlock;
          blockIndex < firstBlock + count;
          blockIndex++
        )
          Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Block $blockIndex',
                  style: Theme.of(context).textTheme.labelLarge,
                ),
                const SizedBox(height: 4),
                Text(
                  blocks[blockIndex]?.isRead == true
                      ? 'Read • ${blocks[blockIndex]!.bytes.length} bytes'
                      : 'Unread',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 4),
                if (blocks[blockIndex]?.isRead == true)
                  NfcMemoryBytes(
                    bytes: blocks[blockIndex]!.bytes,
                    role: layout.roleOfBlock(blockIndex),
                    format: _format,
                  )
                else
                  SelectableText(
                    blocks[blockIndex]?.readFailed == true
                        ? 'Read failed — no data'
                        : 'Not read — no data',
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

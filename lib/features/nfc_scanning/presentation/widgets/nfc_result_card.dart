import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../core/services/nfc/nfc.dart';
import '../../../../core/services/qr/qr_ndef_bridge.dart';
import '../../../../shared/widgets/app_snackbar.dart';
import '../../../../shared/widgets/ui_components.dart';
import '../../../qr_studio/presentation/qr_studio_screen.dart';
import '../../application/nfc_controller.dart';
import '../nfc_memory_inspector_screen.dart';
import '../nfc_memory_map_screen.dart';

class NfcResultCard extends StatelessWidget {
  const NfcResultCard({
    super.key,
    required this.result,
    this.onFindDevice,
    this.savedSnapshot = false,
  });

  final NfcResult result;
  final bool savedSnapshot;
  final VoidCallback? onFindDevice;

  @override
  Widget build(BuildContext context) {
    final scan = result.scan;
    final tag = scan.tag;
    final memory = scan.memory;
    final notice = scan.notice ?? memory?.notice;
    final unverifiedWrite = !savedSnapshot && scan.written && !scan.verified;
    MifareClassicLayout? layout;
    final sectors = tag.sectorCount ?? memory?.totalSectors;
    if (sectors != null) {
      try {
        layout = MifareClassicLayout(sectors, blockCount: tag.blockCount);
      } on FormatException {
        // Unknown geometry must not produce an invented memory map.
      }
    }
    final memoryLayout = layout;
    final label = savedSnapshot
        ? 'Saved snapshot'
        : scan.written
        ? (scan.verified
              ? 'NDEF written and verified'
              : 'NDEF written · verification incomplete')
        : memory != null && memory.sectorsRead == memory.totalSectors
        ? 'Memory read complete'
        : scan.records.isNotEmpty
        ? 'NDEF read complete'
        : 'Tag detected';
    return SurfacePanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Align(
            alignment: Alignment.centerLeft,
            child: StatusPill(
              label: label,
              icon: unverifiedWrite
                  ? Icons.info_outline_rounded
                  : Icons.check_circle_outline_rounded,
              positive: !unverifiedWrite,
            ),
          ),
          const SizedBox(height: 16),
          Text(tag.type, style: Theme.of(context).textTheme.titleLarge),
          if (tag.uid != null) DetailRow(label: 'UID', value: tag.uid!),
          if (!scan.written)
            DetailRow(
              label: 'Card status',
              value: NfcTagAdvisor.analyzeContent(scan).label,
            ),
          const SizedBox(height: 8),
          if (!scan.written || notice == null)
            Text(
              scan.written
                  ? 'Switch to Read tag to inspect the written content.'
                  : memory != null
                  ? 'Classic memory scan'
                  : tag.ndefAvailable
                  ? (scan.records.isEmpty
                        ? 'NDEF available'
                        : '${scan.records.length} NDEF records')
                  : savedSnapshot
                  ? 'NDEF was not available in this snapshot.'
                  : 'NDEF is not available on this phone for this tag.',
            ),
          if (notice != null)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: InfoNotice(
                message: notice,
                isError: memory != null && memory.blocksRead == 0,
                isSuccess: scan.written && scan.verified,
              ),
            ),
          const Divider(height: 28),
          ExpansionTile(
            key: ObjectKey(scan),
            tilePadding: EdgeInsets.zero,
            leading: const Icon(Icons.info_outline_rounded),
            title: const Text('Tag details'),
            subtitle: const Text('Capabilities and technical information'),
            children: [
              DetailRow(
                label: 'Protocols',
                value: tag.protocols.isEmpty
                    ? 'Not reported'
                    : tag.protocols.join(', '),
              ),
              DetailRow(
                label: 'Technologies',
                value: tag.technologies.isEmpty
                    ? 'Not reported'
                    : tag.technologies.join(', '),
              ),
              DetailRow(
                label: 'NDEF writing',
                value: tag.ndefWritable == null
                    ? 'Not reported'
                    : tag.ndefWritable!
                    ? 'Writable'
                    : 'Read-only',
              ),
              if (tag.ndefCapacity != null)
                DetailRow(
                  label: 'NDEF capacity',
                  value: '${tag.ndefCapacity} bytes',
                ),
              DetailRow(
                label: 'Classic memory access',
                value: tag.classicMemoryAvailable == null
                    ? 'Not reported'
                    : tag.classicMemoryAvailable!
                    ? savedSnapshot
                          ? 'Reported available in snapshot'
                          : 'Supported on this phone'
                    : savedSnapshot
                    ? 'Reported unavailable in snapshot'
                    : 'Unavailable on this phone/tag',
              ),
              if (tag.memoryBytes != null)
                DetailRow(label: 'Memory', value: '${tag.memoryBytes} bytes'),
              if (tag.sectorCount != null)
                DetailRow(
                  label: 'Layout',
                  value:
                      '${tag.sectorCount} sectors • ${tag.blockCount} blocks',
                ),
              if (tag.ndefFormatable != null)
                DetailRow(
                  label: 'NDEF formattable',
                  value: tag.ndefFormatable!
                      ? savedSnapshot
                            ? 'Reported in snapshot'
                            : 'Reported by Android'
                      : savedSnapshot
                      ? 'Not reported in snapshot'
                      : 'Not reported by Android',
                ),
              if (tag.atqa != null) DetailRow(label: 'ATQA', value: tag.atqa!),
              if (tag.sak != null) DetailRow(label: 'SAK', value: tag.sak!),
              Builder(
                builder: (context) {
                  final advice = NfcTagAdvisor.inspect(tag);
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Divider(height: 20),
                      DetailRow(label: 'Chip family', value: advice.chipFamily),
                      DetailRow(
                        label: 'Copy support',
                        value: advice.supportLabel,
                      ),
                      DetailRow(
                        label: 'Recommended blank',
                        value: advice.recommendedBlank,
                      ),
                    ],
                  );
                },
              ),
            ],
          ),
          if (scan.records.isNotEmpty) ...[
            const Divider(height: 1),
            ExpansionTile(
              key: ValueKey(('ndef', scan)),
              tilePadding: EdgeInsets.zero,
              leading: const Icon(Icons.notes_rounded),
              title: const Text('NDEF content'),
              subtitle: Text(_ndefSummarySubtitle(scan.records)),
              children: [
                const SizedBox(height: 4),
                for (final (index, record) in scan.records.indexed)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: _NdefRecordTile(index: index, record: record),
                  ),
              ],
            ),
          ],
          if (memoryLayout != null || memory != null) ...[
            const Divider(height: 1),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.grid_view_rounded),
              title: const Text('Memory structure'),
              subtitle: Text(
                memoryLayout == null
                    ? 'Layout not reported'
                    : '${memoryLayout.memoryBytes} bytes • ${memoryLayout.sectorCount} sectors • ${memoryLayout.blockCount} blocks',
              ),
            ),
            if (memory != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(
                  '${memory.blocksRead} blocks read • ${memory.sectorsRead}/${memory.totalSectors} complete sectors',
                ),
              ),
            if (memoryLayout != null)
              OutlinedButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => NfcMemoryMapScreen(
                      layout: memoryLayout,
                      memory: memory,
                    ),
                  ),
                ),
                child: const Text('Open memory map'),
              ),
            if (memory != null)
              TextButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => NfcMemoryInspectorScreen(memory: memory),
                  ),
                ),
                child: const Text('Inspect memory blocks'),
              ),
          ],
          if (QrNdefBridge.extractQrPayload(scan) case final qrPayload?) ...[
            const Divider(height: 24),
            OutlinedButton.icon(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => QrStudioScreen(initialGenerated: qrPayload),
                ),
              ),
              icon: const Icon(Icons.qr_code_2_rounded),
              label: const Text('Generate backup QR'),
            ),
          ],
          if (onFindDevice != null) ...[
            const Divider(height: 24),
            FilledButton.tonal(
              onPressed: onFindDevice,
              child: const Text('Find matching BLE devices'),
            ),
          ],
        ],
      ),
    );
  }
}

String _ndefSummarySubtitle(List<NfcNdefRecord> records) {
  final count = records.length == 1 ? '1 record' : '${records.length} records';
  final labels = records
      .map((r) => _NdefRecordMeta.from(r).label)
      .toSet()
      .take(2)
      .join(', ');
  return '$count • $labels';
}

class _NdefRecordMeta {
  const _NdefRecordMeta({required this.label, required this.icon});

  final String label;
  final IconData icon;

  static _NdefRecordMeta from(NfcNdefRecord record) {
    final typeStr = utf8.decode(record.type, allowMalformed: true);
    final lowerType = typeStr.toLowerCase();
    final text = record.text?.trim() ?? '';

    if (record.typeNameFormat == TypeNameFormat.wellKnown && typeStr == 'U' ||
        text.startsWith('http://') ||
        text.startsWith('https://')) {
      return const _NdefRecordMeta(
        label: 'Link / URL',
        icon: Icons.link_rounded,
      );
    }
    if (lowerType.contains('vcard') ||
        text.toUpperCase().startsWith('BEGIN:VCARD')) {
      return const _NdefRecordMeta(
        label: 'Contact (vCard)',
        icon: Icons.contact_page_outlined,
      );
    }
    if (lowerType.contains('wfa.wsc')) {
      return const _NdefRecordMeta(label: 'Wi-Fi', icon: Icons.wifi_rounded);
    }
    if (lowerType.contains('json')) {
      return const _NdefRecordMeta(
        label: 'JSON',
        icon: Icons.data_object_rounded,
      );
    }
    if (record.typeNameFormat == TypeNameFormat.wellKnown && typeStr == 'T') {
      return const _NdefRecordMeta(label: 'Text', icon: Icons.notes_rounded);
    }
    return const _NdefRecordMeta(
      label: 'Raw data',
      icon: Icons.memory_rounded,
    );
  }
}

Map<String, String> _parseVcardPreview(String raw) {
  final fields = <String, String>{};
  final unfolded = raw.replaceAll(RegExp(r'\r?\n[ \t]'), '');
  for (final line in unfolded.split(RegExp(r'\r?\n'))) {
    final colon = line.indexOf(':');
    if (colon < 0) continue;
    final key = line.substring(0, colon).split(';').first.toUpperCase();
    final value = line.substring(colon + 1).trim();
    if (value.isEmpty) continue;
    final label = switch (key) {
      'FN' => 'Name',
      'ORG' => 'Organization',
      'TITLE' => 'Title',
      'TEL' => 'Phone',
      'EMAIL' => 'Email',
      'URL' => 'Website',
      _ => null,
    };
    if (label != null) {
      fields.update(label, (old) => '$old, $value', ifAbsent: () => value);
    }
  }
  return fields;
}

class _NdefRecordTile extends StatelessWidget {
  const _NdefRecordTile({required this.index, required this.record});

  final int index;
  final NfcNdefRecord record;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final meta = _NdefRecordMeta.from(record);
    final text = record.text;
    final vcardFields = meta.label == 'Contact (vCard)' && text != null
        ? _parseVcardPreview(text)
        : const <String, String>{};
    final copyValue = text ?? nfcHex(record.payload, separator: ' ');

    return Material(
      color: colors.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: colors.outlineVariant),
      ),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(7),
                  decoration: BoxDecoration(
                    color: colors.primaryContainer,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(meta.icon, size: 18, color: colors.primary),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Record ${index + 1}',
                        style: theme.textTheme.titleSmall,
                      ),
                      Text(
                        '${meta.label} • ${record.payload.length} bytes',
                        style: theme.textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Copy record',
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.copy_rounded, size: 18),
                  onPressed: () async {
                    await Clipboard.setData(ClipboardData(text: copyValue));
                    if (context.mounted) {
                      AppSnackBar.success(context, 'Copied record content');
                    }
                  },
                ),
              ],
            ),
            if (vcardFields.isNotEmpty) ...[
              const SizedBox(height: 10),
              for (final entry in vcardFields.entries)
                DetailRow(label: entry.key, value: entry.value),
            ] else if (text != null) ...[
              const SizedBox(height: 10),
              SelectableText(
                text,
                style: theme.textTheme.bodyLarge?.copyWith(
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
            if (record.decodingIssue != null) ...[
              const SizedBox(height: 10),
              InfoNotice(message: record.decodingIssue!),
            ],
            const SizedBox(height: 4),
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              dense: true,
              title: const Text('Raw record'),
              subtitle: Text(
                '${record.payload.length} bytes • ${record.typeNameFormat.name}',
              ),
              children: [
                DetailRow(label: 'Type (hex)', value: nfcHex(record.type)),
                DetailRow(
                  label: 'Identifier (hex)',
                  value: nfcHex(record.identifier),
                ),
                const SizedBox(height: 6),
                SelectableText(
                  nfcHex(record.payload, separator: ' '),
                  style: const TextStyle(fontFamily: 'monospace', fontSize: 13),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

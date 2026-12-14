import 'package:flutter/material.dart';

import '../../../../core/services/nfc/nfc.dart';

/// Colors describe byte positions, never recovered keys or access permissions.
class NfcMemoryBytes extends StatelessWidget {
  const NfcMemoryBytes({
    super.key,
    required this.bytes,
    required this.role,
    this.format = NfcByteFormat.hex,
    this.highlightedOffsets = const {},
  });

  final List<int> bytes;
  final MifareBlockRole role;
  final NfcByteFormat format;
  final Set<int> highlightedOffsets;

  @override
  Widget build(BuildContext context) {
    final style = TextStyle(
      fontFamily: Theme.of(context).platform == TargetPlatform.iOS
          ? 'Menlo'
          : 'monospace',
      fontSize: 13,
      height: 1.8,
      fontWeight: FontWeight.w600,
    );
    if (format != NfcByteFormat.hex) {
      return SelectableText(NfcDataTools.display(bytes, format), style: style);
    }
    return SelectableText.rich(
      TextSpan(
        children: [
          for (var i = 0; i < bytes.length; i++)
            TextSpan(
              text:
                  '${bytes[i].toRadixString(16).padLeft(2, '0').toUpperCase()}${i == bytes.length - 1 ? '' : ' '}',
              style: TextStyle(
                backgroundColor: highlightedOffsets.contains(i)
                    ? Theme.of(context).colorScheme.errorContainer
                    : null,
                color: highlightedOffsets.contains(i)
                    ? Theme.of(context).colorScheme.onErrorContainer
                    : NfcHexColors.color(
                        context,
                        MifareDumpFields.fieldAt(role, bytes, i),
                      ),
              ),
            ),
        ],
      ),
      style: style,
    );
  }
}

abstract final class NfcHexColors {
  static String label(MifareDumpField field) => switch (field) {
    MifareDumpField.data => 'Data',
    MifareDumpField.manufacturer => 'UID / Manufacturer',
    MifareDumpField.value => 'Value block',
    MifareDumpField.keyA => 'Key A slot',
    MifareDumpField.accessConditions => 'Access bits / GPB',
    MifareDumpField.keyB => 'Key B slot',
  };

  static Color color(BuildContext context, MifareDumpField field) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return switch (field) {
      MifareDumpField.data => Theme.of(context).colorScheme.onSurface,
      MifareDumpField.manufacturer =>
        dark ? const Color(0xFFD0AEFF) : const Color(0xFF7440A8),
      MifareDumpField.value =>
        dark ? const Color(0xFFF0D36B) : const Color(0xFF795900),
      MifareDumpField.keyA =>
        dark ? const Color(0xFF8ADDB6) : const Color(0xFF146B43),
      MifareDumpField.accessConditions =>
        dark ? const Color(0xFFFFBF83) : const Color(0xFF984200),
      MifareDumpField.keyB =>
        dark ? const Color(0xFFC3DB83) : const Color(0xFF536B0E),
    };
  }
}

class NfcHexLegend extends StatelessWidget {
  const NfcHexLegend({super.key});

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 16,
    runSpacing: 10,
    children: [
      for (final field in MifareDumpField.values)
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.square_rounded,
              size: 12,
              color: NfcHexColors.color(context, field),
            ),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                NfcHexColors.label(field),
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
          ],
        ),
    ],
  );
}

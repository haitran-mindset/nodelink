import 'package:flutter/material.dart';

import '../../../core/services/nfc/nfc.dart';
import '../../../shared/widgets/page_frame.dart';
import 'widgets/nfc_memory_map.dart';

class NfcMemoryMapScreen extends StatelessWidget {
  const NfcMemoryMapScreen({super.key, required this.layout, this.memory});

  final MifareClassicLayout layout;
  final NfcMemoryDump? memory;

  @override
  Widget build(BuildContext context) => PageFrame(
    title: 'Tag memory',
    children: [
      NfcMemoryMap(layout: layout, memory: memory),
    ],
  );
}

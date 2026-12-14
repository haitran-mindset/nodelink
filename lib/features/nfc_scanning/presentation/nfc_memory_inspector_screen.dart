import 'package:flutter/material.dart';

import '../../../core/services/nfc/nfc.dart';
import '../../../shared/widgets/page_frame.dart';
import '../../../shared/widgets/ui_components.dart';
import 'widgets/nfc_memory_inspector.dart';

class NfcMemoryInspectorScreen extends StatelessWidget {
  const NfcMemoryInspectorScreen({super.key, required this.memory});

  final NfcMemoryDump memory;

  @override
  Widget build(BuildContext context) => PageFrame(
    title: 'Memory inspector',
    children: [SurfacePanel(child: NfcMemoryInspector(memory: memory))],
  );
}

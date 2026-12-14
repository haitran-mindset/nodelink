import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/providers.dart';
import '../../../core/services/ble/ble_models.dart';
import '../../../shared/widgets/connection_visual.dart';
import '../../../shared/widgets/page_frame.dart';
import '../../../shared/widgets/ui_components.dart';
import '../../device_onboarding/domain/device_identity.dart';

class ScanScreen extends ConsumerStatefulWidget {
  const ScanScreen({super.key, this.service = '', this.hint});

  final String service;
  final DeviceIdentity? hint;

  @override
  ConsumerState<ScanScreen> createState() => _ScanScreenState();
}

class _ScanScreenState extends ConsumerState<ScanScreen> {
  final _search = TextEditingController();
  final _prefix = TextEditingController();
  final _manufacturer = TextEditingController();
  late final _service = TextEditingController(text: widget.service);
  bool _hideUnnamed = false;

  @override
  void dispose() {
    _search.dispose();
    _prefix.dispose();
    _manufacturer.dispose();
    _service.dispose();
    super.dispose();
  }

  void _toggleScan() {
    final scanner = ref.read(scannerProvider.notifier);
    if (ref.read(scannerProvider).scanning) {
      scanner.stop();
    } else {
      scanner.start(
        namePrefix: _prefix.text,
        service: _service.text,
        manufacturer: _manufacturer.text,
      );
    }
  }

  void _clearSearch() {
    _search.clear();
    _hideUnnamed = false;
    setState(() {});
  }

  Future<void> _selectDevice(BleDevice device) async {
    await ref.read(scannerProvider.notifier).stop();
    if (!mounted) return;

    unawaited(
      context.push(
        Uri(
          path: '/device',
          queryParameters: {'id': device.id, 'name': device.name},
        ).toString(),
        extra: widget.hint,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(scannerProvider);
    final theme = Theme.of(context);
    final query = _search.text.trim().toLowerCase();
    final visible = state.devices.where((device) {
      if (_hideUnnamed && device.name.trim().isEmpty) return false;
      return (device.name.isEmpty ? 'Unnamed device' : device.name)
              .toLowerCase()
              .contains(query) ||
          device.id.toLowerCase().contains(query);
    }).toList();

    return PageFrame(
      title: 'BLE Discovery',
      children: [
        SurfacePanel(
          child: Column(
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Text(
                      'Bluetooth scan',
                      style: theme.textTheme.titleMedium,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Flexible(
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: StatusPill(
                        label: state.scanning ? 'Scanning' : 'Standby',
                        positive: state.scanning,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              ConnectionVisual(active: state.scanning),
              const SizedBox(height: 12),
              Text(
                state.scanning ? 'Looking around…' : 'Find what’s nearby',
                style: theme.textTheme.titleLarge,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              const Text(
                'Keep your device close and make sure it is discoverable.',
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 22),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: _toggleScan,
                  icon: Icon(
                    state.scanning ? Icons.stop_rounded : Icons.radar_rounded,
                  ),
                  label: Text(
                    state.scanning
                        ? 'Cancel scan'
                        : 'Scan for ${bleScanDuration.inSeconds} seconds',
                  ),
                ),
              ),
            ],
          ),
        ),
        Card(
          child: ExpansionTile(
            initiallyExpanded: widget.service.isNotEmpty,
            shape: const Border(),
            collapsedShape: const Border(),
            leading: const Icon(Icons.filter_list_rounded),
            title: const Text('Scan filters'),
            subtitle: const Text('Applied when starting a new scan'),
            childrenPadding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
            children: [
              TextField(
                controller: _prefix,
                enabled: !state.scanning,
                autocorrect: false,
                enableSuggestions: false,
                decoration: const InputDecoration(
                  labelText: 'Device name prefix (optional)',
                  hintText: 'Example: ESP_',
                  helperText: 'New scans only. Names must start with this prefix, ignoring case. Leave empty to include all names.',
                  helperMaxLines: 4,
                  prefixIcon: Icon(Icons.filter_alt_outlined),
                ),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: _service,
                enabled: !state.scanning,
                decoration: const InputDecoration(
                  labelText: 'Service UUID (optional)',
                ),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: _manufacturer,
                enabled: !state.scanning,
                decoration: const InputDecoration(
                  labelText: 'Manufacturer bytes (hex, optional)',
                ),
              ),
            ],
          ),
        ),
        if (state.error != null)
          InfoNotice(
            title: 'Scan interrupted',
            message: state.error!,
            isError: true,
          ),
        SectionTitle(
          'Nearby devices',
          trailing: Text(
            query.isEmpty && !_hideUnnamed
                ? '${state.devices.length} found'
                : '${visible.length} of ${state.devices.length} devices',
            style: theme.textTheme.bodySmall,
          ),
        ),
        TextField(
          controller: _search,
          onChanged: (_) => setState(() {}),
          autocorrect: false,
          decoration: InputDecoration(
            labelText: 'Search scanned devices',
            hintText: 'Name or device ID',
            helperText: 'Search results instantly, during or after a scan.',
            helperMaxLines: 2,
            prefixIcon: const Icon(Icons.search_rounded),
            suffixIcon: _search.text.isEmpty
                ? null
                : IconButton(
                    tooltip: 'Clear device search',
                    onPressed: _clearSearch,
                    icon: const Icon(Icons.close_rounded),
                  ),
          ),
        ),
        Align(
          alignment: Alignment.centerLeft,
          child: FilterChip(
            label: const Text('Hide unnamed'),
            selected: _hideUnnamed,
            onSelected: (v) => setState(() => _hideUnnamed = v),
          ),
        ),
        if (state.devices.isEmpty)
          EmptyState(
            icon: Icons.bluetooth_searching_rounded,
            title: state.scanning ? 'Listening for devices' : 'No devices yet',
            message: state.scanning
                ? 'Discoverable devices will appear here.'
                : 'Start a scan, or adjust your filters and try again.',
          ),
        if (state.devices.isNotEmpty && visible.isEmpty)
          EmptyState(
            icon: Icons.search_off_rounded,
            title: 'No matching devices',
            message:
                'Try another name or device ID. You do not need to scan again.',
            action: TextButton(
              onPressed: _clearSearch,
              child: const Text('Clear search'),
            ),
          ),
        for (final device in visible)
          Card(
            child: ListTile(
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 16,
                vertical: 10,
              ),
              leading: Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: theme.colorScheme.primaryContainer,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(
                  Icons.bluetooth_rounded,
                  color: theme.colorScheme.primary,
                ),
              ),
              title: Text(
                device.name.isEmpty ? 'Unnamed device' : device.name,
                style: theme.textTheme.titleMedium,
              ),
              subtitle: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const SizedBox(height: 4),
                  Text(
                    device.id,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall,
                  ),
                  const SizedBox(height: 8),
                  StatusPill(
                    label:
                        '${device.rssi} dBm • ${device.rssi > -65
                            ? 'Strong'
                            : device.rssi > -80
                            ? 'Medium'
                            : 'Weak'}',
                    icon: Icons.network_cell_rounded,
                    positive: device.rssi > -65,
                  ),
                ],
              ),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () => _selectDevice(device),
            ),
          ),
      ],
    );
  }
}

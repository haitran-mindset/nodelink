import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/providers.dart';
import '../../../core/errors/error_message.dart';
import '../../../core/services/ble/ble_gatt_catalog.dart';
import '../../../core/services/ble/ble_wifi_provisioning.dart';
import '../../../shared/widgets/app_select.dart';
import '../../../shared/widgets/page_frame.dart';
import '../../../shared/widgets/ui_components.dart';

class BleWifiProvisionScreen extends ConsumerStatefulWidget {
  const BleWifiProvisionScreen({
    super.key,
    required this.deviceId,
    required this.deviceName,
    required this.services,
  });

  final String deviceId;
  final String deviceName;
  final List<BluetoothService> services;

  @override
  ConsumerState<BleWifiProvisionScreen> createState() =>
      _BleWifiProvisionScreenState();
}

class _BleWifiProvisionScreenState
    extends ConsumerState<BleWifiProvisionScreen> {
  final _ssid = TextEditingController();
  final _password = TextEditingController();
  final _pop = TextEditingController();

  WifiProvisionFormat _format = WifiProvisionFormat.json;
  BluetoothCharacteristic? _commandChar;
  BluetoothCharacteristic? _passwordChar;
  BluetoothCharacteristic? _statusChar;
  bool _negotiateMtu =
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
  bool _showPassword = false;
  bool _showPop = false;
  bool _busy = false;
  WifiProvisionStage? _stage;
  WifiProvisionResult? _result;
  String? _error;

  late final List<BluetoothCharacteristic> _writableChars;
  late final List<BluetoothCharacteristic> _notifyChars;

  @override
  void initState() {
    super.initState();
    _writableChars = [
      for (final s in widget.services)
        for (final c in s.characteristics)
          if (c.properties.write || c.properties.writeWithoutResponse) c,
    ];
    _notifyChars = [
      for (final s in widget.services)
        for (final c in s.characteristics)
          if (c.properties.notify || c.properties.indicate) c,
    ];
    _commandChar = BleWifiProvisioningService.detectCommandCharacteristic(
      widget.services,
    );
    _passwordChar = _writableChars.length > 1
        ? _writableChars.firstWhere(
            (c) => c != _commandChar,
            orElse: () => _writableChars.last,
          )
        : null;
    _statusChar = BleWifiProvisioningService.detectStatusCharacteristic(
      widget.services,
    );
  }

  @override
  void dispose() {
    _ssid.dispose();
    _password.dispose();
    _pop.dispose();
    super.dispose();
  }

  String _charLabel(BluetoothCharacteristic c) {
    final uuid = c.uuid.toString();
    final name = BleGattCatalog.lookup(uuid);
    return name == null ? uuid : '$name ($uuid)';
  }

  Future<void> _provision() async {
    final target = _commandChar;
    if (target == null || _busy) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
      _result = null;
      _stage = WifiProvisionStage.sendingCredentials;
    });

    try {
      final service = BleWifiProvisioningService(ref.read(bleProvider));
      final result = await service.provision(
        deviceId: widget.deviceId,
        format: _format,
        ssid: _ssid.text,
        password: _password.text,
        pop: _pop.text,
        commandCharacteristic: target,
        passwordCharacteristic:
            _format == WifiProvisionFormat.separateCharacteristics
            ? _passwordChar
            : null,
        statusCharacteristic: _statusChar,
        negotiateMtu: _negotiateMtu,
        onStage: (stage) {
          if (mounted) setState(() => _stage = stage);
        },
      );
      if (!mounted) return;
      _password.clear();
      setState(() => _result = result);
    } catch (err) {
      if (mounted) setState(() => _error = formatUserError(err));
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _stage = null;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final hasWritable = _writableChars.isNotEmpty;
    final ssidText = _ssid.text;

    return PageFrame(
      title: 'Wi-Fi Provisioning',
      children: [
        SurfacePanel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(
                    Icons.wifi_tethering_rounded,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      widget.deviceName.isEmpty
                          ? 'BLE IoT Device'
                          : widget.deviceName,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                'Send Wi-Fi SSID and password over BLE to onboard ESP32 or custom IoT firmware.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
        ),
        if (!hasWritable)
          const InfoNotice(
            title: 'No writable GATT characteristics',
            message:
                'This device has no writable characteristics available. '
                'Make sure the ESP32 / IoT board is in BLE provisioning mode and refresh GATT services.',
            isError: true,
          )
        else ...[
          SurfacePanel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SectionTitle('1. Firmware format & GATT'),
                const SizedBox(height: 12),
                AppSelect<WifiProvisionFormat>(
                  label: 'Payload format',
                  value: _format,
                  items: [
                    for (final f in WifiProvisionFormat.values)
                      SelectOption(value: f, label: f.label),
                  ],
                  onChanged: _busy
                      ? null
                      : (v) {
                          if (v != null) setState(() => _format = v);
                        },
                ),
                const SizedBox(height: 14),
                AppSelect<BluetoothCharacteristic>(
                  label: _format == WifiProvisionFormat.separateCharacteristics
                      ? 'SSID characteristic (Write)'
                      : 'Command characteristic (Write)',
                  value: _commandChar,
                  items: [
                    for (final c in _writableChars)
                      SelectOption(value: c, label: _charLabel(c)),
                  ],
                  onChanged: _busy
                      ? null
                      : (v) => setState(() => _commandChar = v),
                ),
                if (_format == WifiProvisionFormat.separateCharacteristics) ...[
                  const SizedBox(height: 14),
                  AppSelect<BluetoothCharacteristic>(
                    label: 'Password characteristic (Write)',
                    value: _passwordChar,
                    items: [
                      for (final c in _writableChars)
                        SelectOption(value: c, label: _charLabel(c)),
                    ],
                    onChanged: _busy
                        ? null
                        : (v) => setState(() => _passwordChar = v),
                  ),
                ],
                if (_notifyChars.isNotEmpty) ...[
                  const SizedBox(height: 14),
                  AppSelect<BluetoothCharacteristic?>(
                    label: 'Status reply characteristic (optional)',
                    value: _statusChar,
                    items: [
                      const SelectOption<BluetoothCharacteristic?>(
                        value: null,
                        label: 'None (send without waiting for reply)',
                      ),
                      for (final c in _notifyChars)
                        SelectOption<BluetoothCharacteristic?>(
                          value: c,
                          label: _charLabel(c),
                        ),
                    ],
                    onChanged: _busy
                        ? null
                        : (v) => setState(() => _statusChar = v),
                  ),
                ],
                const SizedBox(height: 8),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Negotiate larger MTU (185 bytes)'),
                  subtitle: const Text(
                    'Sends credentials in fewer packets on Android; automatically chunks if smaller',
                  ),
                  value: _negotiateMtu,
                  onChanged: _busy
                      ? null
                      : (v) => setState(() => _negotiateMtu = v),
                ),
              ],
            ),
          ),
          SurfacePanel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SectionTitle('2. Wi-Fi credentials'),
                const SizedBox(height: 12),
                TextField(
                  controller: _ssid,
                  enabled: !_busy,
                  autocorrect: false,
                  onChanged: (_) => setState(() {}),
                  decoration: const InputDecoration(
                    labelText: 'Wi-Fi network name (SSID)',
                    hintText: '2.4 GHz network for ESP32',
                  ),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: _password,
                  enabled: !_busy,
                  obscureText: !_showPassword,
                  autocorrect: false,
                  enableSuggestions: false,
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    labelText: 'Wi-Fi password (leave blank if open)',
                    suffixIcon: IconButton(
                      tooltip: _showPassword
                          ? 'Hide password'
                          : 'Show password',
                      onPressed: () =>
                          setState(() => _showPassword = !_showPassword),
                      icon: Icon(
                        _showPassword
                            ? Icons.visibility_off_outlined
                            : Icons.visibility_outlined,
                      ),
                    ),
                  ),
                ),
                if (_format != WifiProvisionFormat.separateCharacteristics) ...[
                  const SizedBox(height: 14),
                  TextField(
                    controller: _pop,
                    enabled: !_busy,
                    obscureText: !_showPop,
                    autocorrect: false,
                    enableSuggestions: false,
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(
                      labelText: 'Proof of Possession / PIN (optional)',
                      hintText: 'e.g. abcd1234',
                      suffixIcon: IconButton(
                        tooltip: _showPop ? 'Hide PoP code' : 'Show PoP code',
                        onPressed: _busy
                            ? null
                            : () => setState(() => _showPop = !_showPop),
                        icon: Icon(
                          _showPop
                              ? Icons.visibility_off_outlined
                              : Icons.visibility_outlined,
                        ),
                      ),
                    ),
                  ),
                ],
                if (ssidText.isNotEmpty) ...[
                  const SizedBox(height: 14),
                  InfoNotice(
                    title: 'Payload preview (password masked)',
                    message: BleWifiPayloadCodec.maskedPreview(
                      format: _format,
                      ssid: ssidText,
                      password: _password.text,
                      pop: _pop.text,
                    ),
                  ),
                ],
                const SizedBox(height: 18),
                FilledButton.icon(
                  onPressed: _busy || ssidText.trim().isEmpty
                      ? null
                      : _provision,
                  icon: const Icon(Icons.send_rounded),
                  label: Text(
                    _busy
                        ? switch (_stage) {
                            WifiProvisionStage.negotiatingMtu =>
                              'Negotiating MTU…',
                            WifiProvisionStage.subscribingStatus =>
                              'Listening for status…',
                            WifiProvisionStage.sendingCredentials =>
                              'Sending Wi-Fi credentials…',
                            WifiProvisionStage.waitingConfirmation =>
                              'Waiting for device reply…',
                            _ => 'Provisioning…',
                          }
                        : 'Send Wi-Fi to device',
                  ),
                ),
                if (_busy) ...[
                  const SizedBox(height: 12),
                  const LinearProgressIndicator(),
                ],
                if (_error != null) ...[
                  const SizedBox(height: 12),
                  InfoNotice(message: _error!, isError: true),
                ],
              ],
            ),
          ),
          if (_result != null)
            SurfacePanel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Align(
                    alignment: Alignment.centerLeft,
                    child: StatusPill(
                      label: _result!.confirmedByDevice
                          ? 'Device replied'
                          : 'Credentials sent',
                      positive: true,
                    ),
                  ),
                  const SizedBox(height: 12),
                  DetailRow(
                    label: 'Sent',
                    value:
                        '${_result!.bytesSent} bytes (${_result!.chunksSent} ${_result!.chunksSent == 1 ? 'packet' : 'packets'})',
                  ),
                  DetailRow(
                    label: 'MTU used',
                    value: '${_result!.mtuUsed} bytes',
                  ),
                  if (_result!.deviceResponseText != null)
                    DetailRow(
                      label: 'Device reply',
                      value: _result!.deviceResponseText!,
                    ),
                  if (_result!.deviceResponseHex != null)
                    DetailRow(
                      label: 'Reply (HEX)',
                      value: _result!.deviceResponseHex!,
                    ),
                  if (!_result!.confirmedByDevice) ...[
                    const SizedBox(height: 8),
                    const Text(
                      'No BLE status notification was received within the timeout. '
                      'Check your ESP32 serial monitor or status LED to confirm Wi-Fi connection.',
                    ),
                  ],
                ],
              ),
            ),
        ],
      ],
    );
  }
}

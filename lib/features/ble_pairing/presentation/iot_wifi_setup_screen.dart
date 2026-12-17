import 'dart:async';
import 'dart:convert';

import 'package:esp_prov_core/esp_prov_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/providers.dart';
import '../../../core/services/ble/esp_wifi_device_info.dart';
import '../../../core/services/ble/esp_wifi_transport.dart';
import '../../../shared/widgets/page_frame.dart';
import '../../../shared/widgets/ui_components.dart';

class IotWifiSetupScreen extends ConsumerStatefulWidget {
  const IotWifiSetupScreen({
    super.key,
    required this.deviceId,
    required this.deviceName,
    required this.services,
  });

  final String deviceId;
  final String deviceName;
  final List<BluetoothService> services;

  @override
  ConsumerState<IotWifiSetupScreen> createState() => _IotWifiSetupScreenState();
}

class _IotWifiSetupScreenState extends ConsumerState<IotWifiSetupScreen> {
  final _code = TextEditingController();
  final _username = TextEditingController();
  EspWifiTransport? _transport;
  DeviceInfo? _info;
  EspWifiDeviceInfo? _deviceInfo;
  EspSession? _session;
  List<WifiNetwork> _networks = const [];
  WifiConnected? _connected;
  bool _resetFailedAttempt = false;
  bool _showCode = false;
  String? _working;
  String? _error;

  bool get _canScan =>
      _transport?.endpoints.contains(ProvEndpoints.scan) ?? false;
  bool get _needsUsername => _info?.secVer == 2;
  bool get _needsCode =>
      _needsUsername || !(_info?.hasCapability('no_pop') ?? false);

  @override
  void initState() {
    super.initState();
    unawaited(_prepare());
  }

  @override
  void dispose() {
    unawaited(_transport?.disconnect());
    _code.dispose();
    _username.dispose();
    super.dispose();
  }

  Future<void> _run(String label, Future<void> Function() action) async {
    if (_working != null) return;
    setState(() {
      _working = label;
      _error = null;
    });
    if (kDebugMode) debugPrint('[Wi-Fi setup] $label');
    try {
      await action();
    } catch (error) {
      if (!mounted) return;
      final status = switch (error) {
        ProvStatusException(:final status) => status,
        HandshakeFailed(:final status) => status,
        _ => null,
      };
      if (kDebugMode) {
        final cause = error is TransportException ? error.cause : error;
        final bleCode = cause is FlutterBluePlusException
            ? ' ${cause.function} code=${cause.code}'
            : '';
        debugPrint(
          'ESP-IDF setup: $_working ${error.runtimeType}'
          '${status == null ? '' : ' status=${status.name}'}'
          '${cause is TimeoutException ? ' timeout' : ''}$bleCode',
        );
      }
      if (error is TransportException ||
          error is DeviceDisconnected ||
          error is CryptoException ||
          status == ProvStatus.invalidSession ||
          status == ProvStatus.cryptoError) {
        _session = null;
      }
      setState(() {
        _error = switch (error) {
          PopMismatch() => 'Check the setup code and try again.',
          DeviceDisconnected() =>
            'Bluetooth disconnected. Reconnect the device and try again.',
          TransportException(cause: TimeoutException()) || TimeoutException() => 'The device did not respond over Bluetooth. Keep it nearby and try again.',
          TransportException() => 'Bluetooth could not exchange setup data with the device. Try again.',
          CryptoException() => 'The secure setup session could not continue. Verify the setup code again.',
          ProvStatusException(
            status: ProvStatus.invalidSession || ProvStatus.cryptoError,
          ) =>
            'The secure setup session ended. Verify the setup code again.',
          ProvStatusException(status: ProvStatus.invalidArgument) => 'The device rejected the setup request. Check the Wi-Fi details and try again.',
          ProvStatusException(:final status) =>
            'The device rejected the setup request (${status.name}).',
          HandshakeFailed() =>
            'The device could not establish a secure setup session.',
          UnsupportedCapability() =>
            'The device does not offer supported Wi-Fi provisioning.',
          FormatException() => error.message,
          _ =>
            'Setup could not continue. Keep the device nearby and try again.',
        };
      });
    } finally {
      if (mounted) setState(() => _working = null);
    }
  }

  Future<void> _prepare() => _run('Checking device…', () async {
    final ble = ref.read(bleProvider);
    final transport = await EspWifiTransport.discover(
      ble,
      widget.deviceId,
      widget.services,
    );
    if (!mounted) return;
    _transport = transport;
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      await ble.mtu(widget.deviceId, 517);
    }
    final info = await transport.readInfo();
    if (!mounted) return;
    if (kDebugMode) debugPrint('[Wi-Fi setup] Security scheme: ${info.secVer}');
    if (info.secVer != 1 && info.secVer != 2) {
      throw const FormatException(
        'This device does not offer a supported encrypted setup session.',
      );
    }
    if (info.hasCapability('thread_prov') && !info.hasCapability('wifi_prov')) {
      throw UnsupportedCapability('wifi_prov');
    }
    setState(() => _info = info);
  });

  Future<void> _unlock() => _run('Verifying device…', () async {
    final credentials = _needsUsername
        ? ProvCredentials.security2(
            username: _username.text.trim(),
            password: _code.text,
          )
        : _needsCode
        ? ProvCredentials.pop(_code.text)
        : const ProvCredentials.none();
    final transport = _transport!;
    var session = await EspSession.open(transport, credentials: credentials);
    if (!mounted) return;
    if (kDebugMode) debugPrint('[Wi-Fi setup] Secure session established');

    EspWifiDeviceInfo? deviceInfo;
    try {
      deviceInfo = await EspWifiDeviceInfo.read(session);
      if (kDebugMode) {
        if (!session.endpoints.contains(EspWifiDeviceInfo.endpoint)) {
          debugPrint('ESP-IDF custom-info: endpoint not found.');
        } else if (deviceInfo == null) {
          debugPrint(
            'ESP-IDF custom-info: response has no displayable JSON fields.',
          );
        } else {
          debugPrint('ESP-IDF custom-info: device information received.');
        }
      }
    } on ProvException catch (error) {
      if (kDebugMode) {
        debugPrint(
          'ESP-IDF custom-info: request failed (${error.runtimeType}).',
        );
      }
      if (!mounted) return;
      if (error is DeviceDisconnected) rethrow;
      // A failed encrypted request can leave the session cipher out of sync.
      session = await EspSession.open(transport, credentials: credentials);
    }
    if (!mounted) return;
    _code.clear();
    _showCode = false;
    _username.clear();
    _resetFailedAttempt = false;
    _networks = const [];
    setState(() {
      _deviceInfo = deviceInfo;
      _session = session;
      if (_canScan) _working = 'Scanning for Wi-Fi networks…';
    });
    if (_canScan) await _loadNetworks(session);
  });

  Future<void> _loadNetworks(EspSession session) async {
    final networks = await session.wifi.scan();
    if (!mounted) return;
    if (kDebugMode) {
      debugPrint('[Wi-Fi setup] Scan completed: ${networks.length} networks');
    }
    setState(() => _networks = networks);
  }

  Future<void> _chooseNetwork([WifiNetwork? network]) async {
    if (_working != null) return;
    final credentials =
        await showModalBottomSheet<({String ssid, String password})>(
          context: context,
          isScrollControlled: true,
          useSafeArea: true,
          showDragHandle: true,
          constraints: const BoxConstraints(maxWidth: 600),
          shape: const RoundedRectangleBorder(
            borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
          ),
          builder: (_) => _WifiCredentialsSheet(network: network),
        );
    if (!mounted || credentials == null) return;
    await _join(credentials.ssid, credentials.password);
  }

  Future<void> _join(String ssid, String password) =>
      _run('Connecting device to Wi-Fi…', () async {
        final session = _session!;
        if (_resetFailedAttempt &&
            session.endpoints.contains(ProvEndpoints.ctrl)) {
          await session.ctrl.resetWifi();
          _resetFailedAttempt = false;
        }
        if (!mounted) return;
        await for (final state in session.wifi.provision(
          ssid: ssid,
          passphrase: password,
        )) {
          if (!mounted) return;
          if (kDebugMode) {
            final outcome = state is WifiFailed
                ? state.reason.name
                : state.runtimeType;
            debugPrint('[Wi-Fi setup] Join: $outcome');
          }
          if (state is WifiConnected) {
            setState(() => _connected = state);
            return;
          }
          if (state is WifiFailed) {
            _resetFailedAttempt =
                state.reason == WifiFailureReason.authError ||
                state.reason == WifiFailureReason.networkNotFound;
            if (state.reason == WifiFailureReason.deviceDisconnected) {
              throw const DeviceDisconnected('Bluetooth disconnected.');
            }
            throw FormatException(switch (state.reason) {
              WifiFailureReason.authError =>
                'Check the Wi-Fi password and try again.',
              WifiFailureReason.networkNotFound =>
                'The device could not find that Wi-Fi network.',
              _ => 'The device did not confirm its Wi-Fi connection.',
            });
          }
        }
        throw const FormatException(
          'The device did not confirm its Wi-Fi connection.',
        );
      });

  @override
  Widget build(BuildContext context) {
    final busy = _working != null;
    final connected = _connected;
    final session = _session;
    return PageFrame(
      title: 'Set up Wi-Fi',
      children: [
        if (_deviceInfo case final info?)
          _DeviceInformationCard(info: info, deviceName: widget.deviceName)
        else if (widget.deviceName.isNotEmpty)
          SectionTitle(widget.deviceName),
        if (_error case final error?) InfoNotice(message: error, isError: true),
        if (_working case final message?) ...[
          Text(message),
          const LinearProgressIndicator(),
        ],
        if (connected != null)
          InfoNotice(
            title: 'Connected to Wi-Fi',
            message: connected.ssid.isEmpty
                ? 'The device joined the network.'
                : connected.ssid,
            isSuccess: true,
          )
        else if (_info == null && !busy)
          FilledButton(onPressed: _prepare, child: const Text('Try again'))
        else if (_info != null && session == null)
          SurfacePanel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 12,
              children: [
                if (_needsUsername)
                  TextField(
                    controller: _username,
                    enabled: !busy,
                    autocorrect: false,
                    onChanged: (_) => setState(() {}),
                    decoration: const InputDecoration(
                      labelText: 'Setup username',
                    ),
                  ),
                if (_needsCode)
                  TextField(
                    controller: _code,
                    enabled: !busy,
                    obscureText: !_showCode,
                    enableSuggestions: false,
                    autocorrect: false,
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(
                      labelText: 'Setup code (PoP)',
                      suffixIcon: IconButton(
                        tooltip: _showCode ? 'Hide PoP code' : 'Show PoP code',
                        onPressed: busy
                            ? null
                            : () => setState(() => _showCode = !_showCode),
                        icon: Icon(
                          _showCode
                              ? Icons.visibility_off_outlined
                              : Icons.visibility_outlined,
                        ),
                      ),
                    ),
                  ),
                FilledButton(
                  onPressed:
                      busy ||
                          (_needsCode && _code.text.isEmpty) ||
                          (_needsUsername && _username.text.trim().isEmpty)
                      ? null
                      : _unlock,
                  child: Text(_needsCode ? 'Verify setup code' : 'Continue'),
                ),
              ],
            ),
          )
        else if (session != null) ...[
          SectionTitle(_canScan ? 'Wi-Fi networks' : 'Wi-Fi network'),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (_canScan)
                OutlinedButton.icon(
                  onPressed: busy
                      ? null
                      : () => _run(
                          'Scanning for Wi-Fi networks…',
                          () => _loadNetworks(session),
                        ),
                  icon: const Icon(Icons.refresh_rounded),
                  label: const Text('Scan again'),
                ),
              FilledButton.tonalIcon(
                onPressed: busy ? null : _chooseNetwork,
                icon: const Icon(Icons.add_rounded),
                label: const Text('Add network'),
              ),
            ],
          ),
          if (_canScan && _networks.isEmpty && !busy && _error == null)
            const Text(
              'No Wi-Fi networks found. Scan again or enter one manually.',
            ),
          if (_networks.isNotEmpty)
            Card(
              clipBehavior: Clip.antiAlias,
              child: Column(
                children: [
                  for (final (index, network) in _networks.indexed) ...[
                    if (index > 0) const Divider(height: 1),
                    ListTile(
                      enabled: !busy,
                      onTap: busy ? null : () => _chooseNetwork(network),
                      leading: const Icon(Icons.wifi_rounded),
                      title: Text(network.ssid),
                      trailing: Icon(
                        network.authMode == WifiAuthMode.open
                            ? Icons.chevron_right_rounded
                            : Icons.lock_outline_rounded,
                        semanticLabel: network.authMode == WifiAuthMode.open
                            ? 'Open network'
                            : 'Password required',
                      ),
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

class _DeviceInformationCard extends StatelessWidget {
  const _DeviceInformationCard({required this.info, required this.deviceName});

  final EspWifiDeviceInfo info;
  final String deviceName;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Card(
      color: colors.primaryContainer,
      clipBehavior: Clip.antiAlias,
      child: ExpansionTile(
        leading: Icon(Icons.memory_rounded, color: colors.onPrimaryContainer),
        title: Text('Device information', style: theme.textTheme.titleMedium),
        subtitle: deviceName.isEmpty ? null : Text(deviceName),
        textColor: colors.onPrimaryContainer,
        collapsedTextColor: colors.onPrimaryContainer,
        iconColor: colors.onPrimaryContainer,
        collapsedIconColor: colors.onPrimaryContainer,
        shape: const Border(),
        collapsedShape: const Border(),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        children: [
          DecoratedBox(
            decoration: BoxDecoration(
              color: colors.surfaceContainerLow,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Column(
                children: [
                  for (final detail in info.details)
                    DetailRow(label: detail.label, value: detail.value),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _WifiCredentialsSheet extends StatefulWidget {
  const _WifiCredentialsSheet({this.network});

  final WifiNetwork? network;

  @override
  State<_WifiCredentialsSheet> createState() => _WifiCredentialsSheetState();
}

class _WifiCredentialsSheetState extends State<_WifiCredentialsSheet> {
  final _ssid = TextEditingController();
  final _password = TextEditingController();
  final _form = GlobalKey<FormState>();
  bool _showPassword = false;

  @override
  void dispose() {
    _ssid.dispose();
    _password.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final network = widget.network;
    final open = network?.authMode == WifiAuthMode.open;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 16,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      network?.ssid ?? 'Enter Wi-Fi details',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ),
                  IconButton(
                    tooltip: 'Cancel',
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
              if (open)
                const Text('Connect the device to this open network?')
              else
                Form(
                  key: _form,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    spacing: 12,
                    children: [
                      if (network == null)
                        TextFormField(
                          controller: _ssid,
                          textInputAction: TextInputAction.next,
                          autocorrect: false,
                          decoration: const InputDecoration(
                            labelText: 'Wi-Fi network name',
                          ),
                          validator: (value) {
                            final bytes = utf8.encode(value ?? '').length;
                            return bytes == 0 || bytes > 32
                                ? 'Enter a network name of 1–32 bytes.'
                                : null;
                          },
                        ),
                      TextFormField(
                        controller: _password,
                        obscureText: !_showPassword,
                        autocorrect: false,
                        enableSuggestions: false,
                        decoration: InputDecoration(
                          labelText: 'Wi-Fi password',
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
                          helperText: network == null
                              ? 'Leave blank for an open network.'
                              : null,
                        ),
                        validator: (value) {
                          if (network != null && (value?.isEmpty ?? true)) {
                            return 'Enter the Wi-Fi password.';
                          }
                          if (utf8.encode(value ?? '').length > 64) {
                            return 'The Wi-Fi password is too long.';
                          }
                          return null;
                        },
                      ),
                    ],
                  ),
                ),
              FilledButton(
                onPressed: () {
                  if (!open && !_form.currentState!.validate()) return;
                  Navigator.pop(context, (
                    ssid: network?.ssid ?? _ssid.text,
                    password: open ? '' : _password.text,
                  ));
                },
                child: const Text('Connect'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

import 'package:flutter/material.dart';

import '../../../core/services/qr/qr_payload.dart';
import '../../../shared/widgets/ui_components.dart';
import '../../../shared/widgets/app_select.dart';

class QrPayloadForm extends StatefulWidget {
  const QrPayloadForm({
    super.key,
    required this.enabled,
    required this.onChanged,
    required this.onGenerate,
  });

  final bool enabled;
  final VoidCallback onChanged;
  final ValueChanged<String> onGenerate;

  @override
  State<QrPayloadForm> createState() => _QrPayloadFormState();
}

class _QrPayloadFormState extends State<QrPayloadForm> {
  final _fields = <String, TextEditingController>{};
  QrPayloadKind _kind = QrPayloadKind.text;
  String _security = 'WPA';
  bool _hidden = false;
  bool _showPassword = false;
  String? _error;

  TextEditingController _controller(String key) =>
      _fields.putIfAbsent(key, TextEditingController.new);
  String _value(String key) => _fields[key]?.text ?? '';

  @override
  void dispose() {
    for (final controller in _fields.values) {
      controller.dispose();
    }
    super.dispose();
  }

  void _changed() {
    if (_error != null) setState(() => _error = null);
    widget.onChanged();
  }

  void _generate() {
    try {
      final raw = QrPayloadCodec.create(
        _kind,
        content: _value(_kind.name),
        ssid: _value('ssid'),
        password: _value('password'),
        security: _security,
        hidden: _hidden,
        name: _value('name'),
        phone: _value('phone'),
        email: _value('email'),
        organization: _value('organization'),
        title: _value('title'),
        websiteUrl: _value('website'),
      );
      setState(() => _error = null);
      widget.onGenerate(raw);
    } on FormatException catch (error) {
      setState(() => _error = error.message);
    }
  }

  Widget _field(
    String key,
    String label, {
    int lines = 1,
    bool secret = false,
    TextInputType? keyboard,
  }) => Padding(
    padding: const EdgeInsets.only(top: 16),
    child: TextField(
      controller: _controller(key),
      enabled: widget.enabled,
      maxLines: lines,
      maxLength: QrPayloadCodec.maxCreateBytes,
      obscureText: secret && !_showPassword,
      autocorrect: false,
      enableSuggestions: !secret,
      keyboardType: keyboard,
      onChanged: (_) => _changed(),
      decoration: InputDecoration(
        labelText: label,
        alignLabelWithHint: lines > 1,
        counterText: '',
        suffixIcon: secret
            ? IconButton(
                tooltip: _showPassword ? 'Hide password' : 'Show password',
                onPressed: widget.enabled
                    ? () => setState(() => _showPassword = !_showPassword)
                    : null,
                icon: Icon(
                  _showPassword
                      ? Icons.visibility_off_outlined
                      : Icons.visibility_outlined,
                ),
              )
            : null,
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => SurfacePanel(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionTitle('Choose your content'),
        const SizedBox(height: 16),
        AppSelect<QrPayloadKind>(
          value: _kind,
          label: 'Content type',
          items: [
            for (final kind in QrPayloadCodec.creatableKinds)
              SelectOption(value: kind, label: kind.label),
          ],
          onChanged: widget.enabled
              ? (kind) {
                  if (kind == null) return;
                  setState(() {
                    _kind = kind;
                    _showPassword = false;
                    _error = null;
                  });
                  widget.onChanged();
                }
              : null,
        ),
        if (_kind == QrPayloadKind.wifi) ...[
          _field('ssid', 'Network name (SSID)'),
          const SizedBox(height: 16),
          AppSelect<String>(
            value: _security,
            label: 'Security',
            items: const [
              SelectOption(
                value: 'WPA',
                label: 'WPA / WPA2 Personal',
              ),
              SelectOption(value: 'WEP', label: 'WEP'),
              SelectOption(value: 'nopass', label: 'Open network'),
            ],
            onChanged: widget.enabled
                ? (value) {
                    if (value == null) return;
                    setState(() => _security = value);
                    _changed();
                  }
                : null,
          ),
          if (_security != 'nopass')
            _field('password', 'Password', secret: true),
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            title: const Text('Hidden network'),
            value: _hidden,
            onChanged: widget.enabled
                ? (value) {
                    setState(() => _hidden = value);
                    _changed();
                  }
                : null,
          ),
          const Text(
            'The QR code contains the Wi-Fi password in readable form.',
          ),
        ] else if (_kind == QrPayloadKind.vcard) ...[
          _field('name', 'Full name'),
          _field('phone', 'Phone (optional)', keyboard: TextInputType.phone),
          _field(
            'email',
            'Email (optional)',
            keyboard: TextInputType.emailAddress,
          ),
          _field('organization', 'Organization (optional)'),
          _field('title', 'Job title (optional)'),
          _field(
            'website',
            'Website / Zalo URL (optional)',
            keyboard: TextInputType.url,
          ),
        ] else
          _field(
            _kind.name,
            switch (_kind) {
              QrPayloadKind.url => 'Website URL (https://…)',
              QrPayloadKind.json => 'JSON content',
              _ => 'Text content',
            },
            lines: _kind == QrPayloadKind.url ? 1 : 5,
            keyboard: _kind == QrPayloadKind.url
                ? TextInputType.url
                : TextInputType.multiline,
          ),
        const SizedBox(height: 12),
        const Text(
          'Maximum 2000 UTF-8 bytes. Shorter content is easier to scan.',
        ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: InfoNotice(message: _error!, isError: true),
          ),
        const SizedBox(height: 20),
        FilledButton.icon(
          onPressed: widget.enabled ? _generate : null,
          icon: const Icon(Icons.qr_code_2_rounded),
          label: const Text('Generate QR code'),
        ),
      ],
    ),
  );
}

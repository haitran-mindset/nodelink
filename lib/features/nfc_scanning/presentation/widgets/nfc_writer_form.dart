import 'dart:convert';

import 'package:flutter/material.dart';

import '../../../../core/services/nfc/nfc.dart';
import '../../../../shared/widgets/ui_components.dart';
import '../../../../shared/widgets/app_select.dart';
import '../../../device_onboarding/domain/device_identity.dart';

enum _WriterFormat {
  text('Text'),
  url('URL'),
  json('JSON'),
  wifi('Wi-Fi'),
  vcard('vCard'),
  businessCard('Business Card (vCard + URL)'),
  hex('Raw HEX'),
  deviceJson('Device JSON (NodeLink)');

  const _WriterFormat(this.label);
  final String label;
}

class NfcWriterForm extends StatefulWidget {
  const NfcWriterForm({super.key, required this.busy});
  final bool busy;

  @override
  State<NfcWriterForm> createState() => NfcWriterFormState();
}

class NfcWriterFormState extends State<NfcWriterForm> {
  _WriterFormat _format = _WriterFormat.text;
  NfcWifiSecurity _security = NfcWifiSecurity.wpa2Personal;
  final _value = TextEditingController();
  final _password = TextEditingController();
  final _phone = TextEditingController();
  final _email = TextEditingController();
  final _organization = TextEditingController();
  final _jobTitle = TextEditingController();
  final _website = TextEditingController();
  final _language = TextEditingController(text: 'en');
  final _mime = TextEditingController(text: 'application/octet-stream');
  bool _showPassword = false;
  String? _error;
  NdefMessage? _preview;

  @override
  void dispose() {
    for (final field in [
      _value,
      _password,
      _phone,
      _email,
      _organization,
      _jobTitle,
      _website,
      _language,
      _mime,
    ]) {
      field.dispose();
    }
    super.dispose();
  }

  void clearSensitiveInput() {
    _password.clear();
    if (mounted) {
      setState(() {
        _showPassword = false;
        _preview = null;
      });
    }
  }

  NdefMessage? validateMessage() {
    try {
      final message = switch (_format) {
        _WriterFormat.businessCard => NdefRecordFactory.businessCardBundle(
          name: _value.text,
          phone: _phone.text,
          email: _email.text,
          organization: _organization.text,
          title: _jobTitle.text,
          websiteUrl: _website.text,
        ),
        _ => NdefMessage(
          records: [
            switch (_format) {
              _WriterFormat.text => NdefRecordFactory.text(
                _value.text,
                language: _language.text.trim(),
              ),
              _WriterFormat.url => NdefRecordFactory.url(_value.text),
              _WriterFormat.json => NdefRecordFactory.json(_value.text),
              _WriterFormat.wifi => NdefRecordFactory.wifi(
                ssid: _value.text,
                password: _password.text,
                security: _security,
              ),
              _WriterFormat.vcard => NdefRecordFactory.vcard(
                name: _value.text,
                phone: _phone.text,
                email: _email.text,
              ),
              _WriterFormat.hex => NdefRecordFactory.rawHex(
                _value.text,
                mimeType: _mime.text.trim(),
              ),
              _WriterFormat.deviceJson => NdefRecordFactory.json(
                jsonEncode(DeviceIdentity.parse(_value.text).toJson()),
              ),
              _WriterFormat.businessCard => throw StateError('Unreachable'),
            },
          ],
        ),
      };
      // Enforce the same wire limits as the offline analyzer.
      NdefWireCodec.encode(message);
      setState(() {
        _error = null;
        _preview = message;
      });
      return message;
    } on FormatException catch (error) {
      setState(() {
        _error = error.message;
        _preview = null;
      });
      return null;
    }
  }

  Widget _field(
    TextEditingController controller,
    String label, {
    bool multiline = false,
    bool secret = false,
  }) => Padding(
    padding: const EdgeInsets.only(top: 14),
    child: TextField(
      controller: controller,
      enabled: !widget.busy,
      obscureText: secret && !_showPassword,
      minLines: multiline ? 3 : 1,
      maxLines: multiline ? 8 : 1,
      autocorrect: false,
      enableSuggestions: false,
      onChanged: (_) => setState(() {
        _preview = null;
        _error = null;
      }),
      decoration: InputDecoration(
        labelText: label,
        alignLabelWithHint: multiline,
        suffixIcon: secret
            ? IconButton(
                tooltip: _showPassword ? 'Hide password' : 'Show password',
                onPressed: widget.busy
                    ? null
                    : () => setState(() => _showPassword = !_showPassword),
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
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      AppSelect<_WriterFormat>(
        value: _format,
        label: 'Data type',
        items: [
          for (final format in _WriterFormat.values)
            SelectOption(value: format, label: format.label),
        ],
        onChanged: widget.busy
            ? null
            : (value) {
                if (value == null) return;
                setState(() {
                  _format = value;
                  _value.clear();
                  _password.clear();
                  _showPassword = false;
                  _phone.clear();
                  _email.clear();
                  _organization.clear();
                  _jobTitle.clear();
                  _website.clear();
                  _preview = null;
                  _error = null;
                });
              },
      ),
      _field(
        _value,
        switch (_format) {
          _WriterFormat.text => 'Text content',
          _WriterFormat.url => 'Website URL',
          _WriterFormat.json => 'JSON content',
          _WriterFormat.wifi => 'Network name (SSID)',
          _WriterFormat.vcard => 'Contact name',
          _WriterFormat.businessCard => 'Full name',
          _WriterFormat.hex => 'HEX payload',
          _WriterFormat.deviceJson => 'Device payload (JSON)',
        },
        multiline: [
          _WriterFormat.text,
          _WriterFormat.json,
          _WriterFormat.hex,
          _WriterFormat.deviceJson,
        ].contains(_format),
      ),
      if (_format == _WriterFormat.text)
        ExpansionTile(
          tilePadding: EdgeInsets.zero,
          maintainState: true,
          enabled: !widget.busy,
          title: const Text('Text settings'),
          subtitle: Text('Language: ${_language.text}'),
          children: [_field(_language, 'Language code')],
        ),
      if (_format == _WriterFormat.hex) ...[
        _field(_mime, 'MIME type'),
        const SizedBox(height: 8),
        const Text(
          'Binary NDEF payload only. This does not write physical blocks or UID.',
        ),
      ],
      if (_format == _WriterFormat.vcard) ...[
        _field(_phone, 'Phone (optional)'),
        _field(_email, 'Email (optional)'),
      ],
      if (_format == _WriterFormat.businessCard) ...[
        _field(_organization, 'Company / Organization (optional)'),
        _field(_jobTitle, 'Job title (optional)'),
        _field(_phone, 'Phone (optional)'),
        _field(_email, 'Email (optional)'),
        _field(_website, 'Website / Zalo / Profile URL (optional)'),
      ],
      if (_format == _WriterFormat.wifi) ...[
        const SizedBox(height: 14),
        AppSelect<NfcWifiSecurity>(
          value: _security,
          label: 'Network security',
          items: const [
            SelectOption(
              value: NfcWifiSecurity.wpa2Personal,
              label: 'WPA2-Personal',
            ),
            SelectOption(
              value: NfcWifiSecurity.open,
              label: 'Open network',
            ),
          ],
          onChanged: widget.busy
              ? null
              : (value) {
                  if (value != null) {
                    setState(() {
                      _security = value;
                      _password.clear();
                      _showPassword = false;
                      _preview = null;
                      _error = null;
                    });
                  }
                },
        ),
        if (_security != NfcWifiSecurity.open)
          _field(_password, 'Wi-Fi password', secret: true),
        const SizedBox(height: 8),
        const Text(
          'Writes a WSC credential. Connection handling depends on the receiving phone. Anyone who reads the tag can access the credential.',
        ),
      ],
      const SizedBox(height: 12),
      OutlinedButton.icon(
        onPressed: widget.busy ? null : validateMessage,
        icon: const Icon(Icons.visibility_outlined),
        label: const Text('Preview NDEF'),
      ),
      if (_error != null)
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: InfoNotice(message: _error!, isError: true),
        ),
      if (_preview != null)
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: InfoNotice(
            title: 'NDEF preview',
            message:
                '${_preview!.records.length} ${_preview!.records.length == 1 ? 'record' : 'records'} • ${_preview!.byteLength} encoded bytes\nCapacity is checked against the detected tag before writing.',
          ),
        ),
      const SizedBox(height: 8),
      const Text(
        'Writing replaces the existing NDEF message. Keep the tag close until verification finishes.',
      ),
    ],
  );
}

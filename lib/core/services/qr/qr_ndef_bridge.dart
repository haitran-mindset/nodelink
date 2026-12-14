import '../nfc/nfc.dart';
import 'qr_payload.dart';

/// Bridges QR Studio and NFC Studio for 1-tap QR-to-NFC and NFC-to-QR workflows.
abstract final class QrNdefBridge {
  /// Converts a scanned or generated QR string into an [NfcSessionResult]
  /// ready to write or batch-copy onto NDEF / NTAG cards.
  static NfcSessionResult toNfcScan(String rawQr) {
    final inspection = QrPayloadCodec.inspect(rawQr);
    List<NdefRecord> records;

    switch (inspection.kind) {
      case QrPayloadKind.url:
        records = [NdefRecordFactory.url(inspection.raw.trim())];
      case QrPayloadKind.json:
        records = [NdefRecordFactory.json(inspection.raw.trim())];
      case QrPayloadKind.wifi:
        final ssid = inspection.fields['Network'] ?? '';
        final security = inspection.fields['Security'] ?? 'nopass';
        final password = inspection.fields['Password'] ?? '';
        if (security == 'nopass') {
          records = [
            NdefRecordFactory.wifi(
              ssid: ssid,
              password: '',
              security: NfcWifiSecurity.open,
            ),
          ];
        } else {
          try {
            records = [
              NdefRecordFactory.wifi(
                ssid: ssid,
                password: password,
                security: NfcWifiSecurity.wpa2Personal,
              ),
            ];
          } on FormatException {
            // Fallback to text if WEP or non-standard Wi-Fi password.
            records = [NdefRecordFactory.text(inspection.raw.trim())];
          }
        }
      case QrPayloadKind.vcard:
        final name = inspection.fields['Name'] ?? '';
        final website = inspection.fields['Website'] ?? '';
        if (name.trim().isNotEmpty) {
          records = NdefRecordFactory.businessCardBundle(
            name: name.split('\n').first,
            phone: (inspection.fields['Phone'] ?? '').split('\n').first,
            email: (inspection.fields['Email'] ?? '').split('\n').first,
            organization: (inspection.fields['Organization'] ?? '')
                .split('\n')
                .first,
            title: (inspection.fields['Title'] ?? '').split('\n').first,
            websiteUrl: website.split('\n').first,
          ).records;
        } else {
          records = [NdefRecordFactory.text(inspection.raw.trim())];
        }
      case QrPayloadKind.phone:
      case QrPayloadKind.email:
      case QrPayloadKind.payment:
      case QrPayloadKind.text:
        records = [NdefRecordFactory.text(inspection.raw.trim())];
    }

    return NfcSessionResult(
      tag: NfcTagInfo(
        type: 'From QR (${inspection.kind.label})',
        technologies: const ['Ndef'],
        ndefAvailable: true,
        ndefWritable: true,
      ),
      records: records.map(NdefCodec.inspect).toList(),
    );
  }

  /// Extracts the best QR-friendly string from an NFC scan (e.g. to print a
  /// backup QR code on the back of a plastic NFC business card).
  static String? extractQrPayload(NfcSessionResult scan) {
    if (scan.records.isEmpty) return null;
    // Prefer a direct URL record first if present (best cross-platform fallback).
    for (final record in scan.records) {
      final text = record.text?.trim();
      if (text == null || text.isEmpty) continue;
      if (text.length <= QrPayloadCodec.maxCreateBytes &&
          QrPayloadCodec.inspect(text).kind == QrPayloadKind.url) {
        return text;
      }
    }
    for (final record in scan.records) {
      final text = record.text?.trim();
      if (text == null || text.isEmpty) continue;
      if (text.length <= QrPayloadCodec.maxCreateBytes) {
        try {
          if (QrPayloadCodec.inspect(text).byteLength <=
              QrPayloadCodec.maxCreateBytes) {
            return text;
          }
        } on FormatException {
          continue;
        }
      }
    }
    return null;
  }
}

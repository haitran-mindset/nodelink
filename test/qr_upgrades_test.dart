import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nodelink/core/services/nfc/nfc.dart';
import 'package:nodelink/core/services/qr/qr_ndef_bridge.dart';
import 'package:nodelink/core/services/qr/qr_payload.dart';
import 'package:nodelink/features/nfc_scanning/application/nfc_controller.dart';
import 'package:nodelink/features/nfc_scanning/presentation/nfc_clone_screen.dart';
import 'package:nodelink/features/nfc_scanning/presentation/widgets/nfc_result_card.dart';
import 'package:nodelink/features/qr_studio/data/qr_image_exporter.dart';
import 'package:nodelink/features/qr_studio/presentation/qr_studio_screen.dart';

void main() {
  group('QrPayloadCodec upgrades', () {
    test('detects tel:, mailto:, VietQR, and vCard title/website', () {
      final phone = QrPayloadCodec.inspect('tel:+84901234567');
      expect(phone.kind, QrPayloadKind.phone);
      expect(phone.fields['Phone'], '+84901234567');

      final email = QrPayloadCodec.inspect(
        'mailto:shop@example.com?subject=Hello',
      );
      expect(email.kind, QrPayloadKind.email);
      expect(email.fields['Email'], 'shop@example.com');
      expect(email.fields['Subject'], 'Hello');

      final vietQr = QrPayloadCodec.inspect(
        '00020101021138570010A00000072701270006970436011300110012345670208QRIBFTTA53037045802VN6304ABCD',
      );
      expect(vietQr.kind, QrPayloadKind.payment);
      expect(vietQr.fields['Standard'], contains('VietQR'));

      final vcardRaw = QrPayloadCodec.create(
        QrPayloadKind.vcard,
        name: 'Tran Hai',
        organization: 'NodeLink',
        title: 'Director',
        phone: '+84901234567',
        websiteUrl: 'https://zalo.me/0901234567',
      );
      final parsed = QrPayloadCodec.inspect(vcardRaw);
      expect(parsed.kind, QrPayloadKind.vcard);
      expect(parsed.fields['Title'], 'Director');
      expect(parsed.fields['Website'], 'https://zalo.me/0901234567');
    });
  });

  group('QrNdefBridge', () {
    test('converts vCard+URL QR into multi-record NFC Business Card scan', () {
      final raw = QrPayloadCodec.create(
        QrPayloadKind.vcard,
        name: 'Tran Hai',
        phone: '+84901234567',
        websiteUrl: 'https://zalo.me/0901234567',
      );
      final scan = QrNdefBridge.toNfcScan(raw);
      expect(scan.records, hasLength(2));
      expect(QrNdefBridge.extractQrPayload(scan), 'https://zalo.me/0901234567');
    });

    test('converts URL and Wi-Fi QR payloads into NDEF records', () {
      final urlScan = QrNdefBridge.toNfcScan('https://example.com');
      expect(urlScan.records, hasLength(1));
      expect(urlScan.records.single.text, 'https://example.com');

      final wifiScan = QrNdefBridge.toNfcScan(
        'WIFI:T:WPA;S:CoffeeShop;P:12345678;H:false;;',
      );
      expect(wifiScan.records, hasLength(1));
    });
  });

  group('QrImageExporter print HD', () {
    test('pngPrint produces valid PNG larger than standard png', () async {
      const exporter = QrImageExporter();
      final standard = await exporter.png('https://example.com');
      final printHd = await exporter.pngPrint('https://example.com');
      expect(printHd.sublist(0, 8), [137, 80, 78, 71, 13, 10, 26, 10]);
      expect(printHd.length, greaterThan(standard.length));
    });
  });

  group('QR <-> NFC UI integration', () {
    testWidgets('QrStudioScreen Write to NFC opens NfcCloneScreen', (
      tester,
    ) async {
      await tester.pumpWidget(
        const ProviderScope(
          child: MaterialApp(
            home: QrStudioScreen(
              initialGenerated: 'https://zalo.me/0901234567',
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.text('Write to NFC'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(find.text('Write to NFC'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Write to NFC'));
      await tester.pumpAndSettle();

      expect(find.byType(NfcCloneScreen), findsOneWidget);
      expect(find.text('From QR (URL)'), findsWidgets);
    });

    testWidgets('NfcResultCard Generate backup QR opens QrStudioScreen', (
      tester,
    ) async {
      final scan = NfcSessionResult(
        tag: const NfcTagInfo(
          type: 'MIFARE Ultralight',
          uid: '04:AA:BB:CC',
          technologies: ['NfcA', 'Ndef'],
          ndefAvailable: true,
          ndefWritable: true,
          ndefCapacity: 504,
        ),
        records: [
          NdefCodec.inspect(NdefRecordFactory.url('https://example.com')),
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: NfcResultCard(result: NfcResult(scan, null)),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.text('Generate backup QR'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('Generate backup QR'));
      await tester.pumpAndSettle();

      expect(find.byType(QrStudioScreen), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Your QR code'),
        200,
        scrollable: find.byType(Scrollable).last,
      );
      expect(find.text('Your QR code'), findsOneWidget);
    });
  });
}

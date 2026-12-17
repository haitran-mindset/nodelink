import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:nodelink/app/providers.dart';
import 'package:nodelink/core/services/nfc/nfc.dart';
import 'package:nodelink/features/nfc_scanning/application/nfc_controller.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class MockNfcService extends NfcService {
  final pending = Completer<NfcSessionResult>();

  int calls = 0;
  NdefMessage? lastWrite;
  bool? lastVerifyAfterWrite;

  @override
  Future<NfcSessionResult> session({
    NdefMessage? write,
    MifareReadRequest? mifare,
    bool formatIfNeeded = false,
    bool verifyAfterWrite = false,
  }) {
    calls++;
    lastWrite = write;
    lastVerifyAfterWrite = verifyAfterWrite;
    return pending.future;
  }
}

void main() {
  test(
    'NFC state transitions idle/loading/success and ignores duplicate actions',
    () async {
      final service = MockNfcService();
      final container = ProviderContainer(
        overrides: [nfcProvider.overrideWithValue(service)],
      );
      final controller = container.read(nfcSessionProvider.notifier);
      expect(container.read(nfcSessionProvider).asData?.value, isNull);
      final scan = controller.scan();
      expect(container.read(nfcSessionProvider).isLoading, isTrue);
      await controller.scan();
      expect(service.calls, 1);
      expect(service.lastVerifyAfterWrite, isFalse);
      service.pending.complete(
        NfcSessionResult(
          tag: const NfcTagInfo(
            type: 'NDEF tag',
            technologies: ['Ndef'],
            ndefAvailable: true,
          ),
          records: [
            NdefCodec.inspect(
              NdefRecord(
                typeNameFormat: TypeNameFormat.media,
                type: Uint8List.fromList(utf8.encode('application/json')),
                identifier: Uint8List(0),
                payload: Uint8List.fromList(
                  utf8.encode(
                    jsonEncode({
                      'version': 1,
                      'deviceId': 'NODE-1',
                      'deviceType': 'NODE',
                      'serialNumber': 'SN-1',
                      'bleServiceUuid': '0000180a-0000-1000-8000-00805f9b34fb',
                    }),
                  ),
                ),
              ),
            ),
          ],
        ),
      );
      await scan;
      expect(
        container.read(nfcSessionProvider).asData?.value?.identity?.deviceId,
        'NODE-1',
      );
      container.dispose();
    },
  );
  test(
    'Invalid NFC write reaches error state without touching hardware',
    () async {
      final service = MockNfcService();
      final container = ProviderContainer(
        overrides: [nfcProvider.overrideWithValue(service)],
      );
      await container.read(nfcSessionProvider.notifier).scan(write: '{}');
      expect(container.read(nfcSessionProvider).hasError, isTrue);
      expect(service.calls, 0);
      container.dispose();
    },
  );
  for (final identityCount in [1, 2]) {
    test(
      'Project handles $identityCount identity candidates without flattening records',
      () async {
        final service = MockNfcService();
        final container = ProviderContainer(
          overrides: [nfcProvider.overrideWithValue(service)],
        );
        addTearDown(container.dispose);
        final pending = container.read(nfcSessionProvider.notifier).scan();
        NfcNdefRecord jsonRecord(String payload) => NdefCodec.inspect(
          NdefRecord(
            typeNameFormat: TypeNameFormat.media,
            type: Uint8List.fromList(ascii.encode('application/json')),
            identifier: Uint8List(0),
            payload: Uint8List.fromList(utf8.encode(payload)),
          ),
        );
        service.pending.complete(
          NfcSessionResult(
            tag: const NfcTagInfo(
              type: 'NDEF',
              technologies: ['Ndef'],
              ndefAvailable: true,
            ),
            records: [
              jsonRecord('{invalid'),
              for (var i = 0; i < identityCount; i++)
                jsonRecord(
                  jsonEncode({
                    'version': 1,
                    'deviceId': 'NODE-$i',
                    'deviceType': 'NODE',
                    'serialNumber': 'SN-$i',
                    'bleServiceUuid': '0000180a-0000-1000-8000-00805f9b34fb',
                  }),
                ),
            ],
          ),
        );
        await pending;
        final result = container.read(nfcSessionProvider).requireValue!;
        expect(result.scan.records.length, identityCount + 1);
        expect(result.identity?.deviceId, identityCount == 1 ? 'NODE-0' : null);
      },
    );
  }

  test(
    'Project constructs JSON NDEF for a validated device identity',
    () async {
      final service = MockNfcService();
      final container = ProviderContainer(
        overrides: [nfcProvider.overrideWithValue(service)],
      );
      addTearDown(container.dispose);
      final payload = jsonEncode({
        'version': 1,
        'deviceId': 'NODE-0',
        'deviceType': 'NODE',
        'serialNumber': 'SN-0',
        'bleServiceUuid': '0000180a-0000-1000-8000-00805f9b34fb',
      });
      final pending = container
          .read(nfcSessionProvider.notifier)
          .scan(write: payload);
      expect(service.lastVerifyAfterWrite, isTrue);
      final record = service.lastWrite!.records.single;
      expect(record.typeNameFormat, TypeNameFormat.media);
      expect(ascii.decode(record.type), 'application/json');
      expect(jsonDecode(utf8.decode(record.payload)), jsonDecode(payload));
      service.pending.complete(
        NfcSessionResult(
          tag: const NfcTagInfo(
            type: 'NDEF',
            technologies: ['Ndef'],
            ndefAvailable: true,
          ),
          written: true,
        ),
      );
      await pending;
      expect(container.read(nfcSessionProvider).requireValue!.identity, isNull);
    },
  );
}

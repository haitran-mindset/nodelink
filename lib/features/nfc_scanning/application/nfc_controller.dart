import 'dart:convert';
import 'dart:typed_data';

import 'package:ndef_record/ndef_record.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/providers.dart';
import '../../../core/services/nfc/nfc_models.dart';
import '../../device_onboarding/domain/device_identity.dart';

class NfcResult {
  const NfcResult(this.scan, this.identity);

  final NfcSessionResult scan;
  final DeviceIdentity? identity;
}

final nfcSessionProvider =
    NotifierProvider<NfcController, AsyncValue<NfcResult?>>(NfcController.new);

class NfcController extends Notifier<AsyncValue<NfcResult?>> {
  @override
  AsyncValue<NfcResult?> build() => const AsyncData(null);

  Future<void> scan({
    String? write,
    NdefMessage? message,
    MifareReadRequest? mifare,
  }) async {
    if (state.isLoading) return;
    state = const AsyncLoading();
    try {
      if (write != null && message != null) {
        throw const FormatException('Choose one NDEF message.');
      }
      final payload = write == null
          ? null
          : jsonEncode(DeviceIdentity.parse(write).toJson());
      final result = await ref
          .read(nfcProvider)
          .session(
            write:
                message ??
                (payload == null
                    ? null
                    : NdefMessage(
                        records: [
                          NdefRecord(
                            typeNameFormat: TypeNameFormat.media,
                            type: Uint8List.fromList(
                              utf8.encode('application/json'),
                            ),
                            identifier: Uint8List(0),
                            payload: Uint8List.fromList(utf8.encode(payload)),
                          ),
                        ],
                      )),
            mifare: mifare,
            verifyAfterWrite: write != null || message != null,
          );
      DeviceIdentity? identity;
      if (write == null && message == null) {
        final candidates = <DeviceIdentity>[];
        for (final record in result.records) {
          if (record.text == null) continue;
          try {
            candidates.add(DeviceIdentity.parse(record.text!));
          } on FormatException {
            // Other payloads remain visible without triggering onboarding.
          }
        }
        // Multiple identities require a project-specific selection flow.
        if (candidates.length == 1) identity = candidates.single;
      }
      if (ref.mounted) state = AsyncData(NfcResult(result, identity));
    } catch (error, stack) {
      if (ref.mounted) state = AsyncError(error, stack);
    } finally {
      mifare?.clear();
    }
  }
}

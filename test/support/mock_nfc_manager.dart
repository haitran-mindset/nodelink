import 'dart:async';

import 'package:nfc_manager/nfc_manager.dart';

class MockNfcAdapter extends NfcManager {
  bool stopped = false;
  final started = Completer<void>();
  NfcAvailability availability = NfcAvailability.enabled;
  void Function(NfcTag)? discovered;

  @override
  Future<NfcAvailability> checkAvailability() async => availability;

  @override
  Future<bool> isAvailable() async => availability == NfcAvailability.enabled;

  @override
  Future<void> startSession({
    required Set<NfcPollingOption> pollingOptions,
    required void Function(NfcTag) onDiscovered,
    String? alertMessageIos,
    bool invalidateAfterFirstReadIos = true,
    dynamic onSessionErrorIos,
    bool noPlatformSoundsAndroid = false,
  }) async {
    discovered = onDiscovered;
    if (!started.isCompleted) started.complete();
  }

  @override
  Future<void> stopSession({
    String? alertMessageIos,
    String? errorMessageIos,
  }) async {
    stopped = true;
    discovered = null;
  }
}

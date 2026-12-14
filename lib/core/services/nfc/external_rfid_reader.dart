import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';

import '../ble/ble_service.dart';
import 'nfc_models.dart';

enum RfidFrequency { lf125kHz, hf13_56MHz }

class ExternalRfidCard {
  const ExternalRfidCard({
    required this.frequency,
    required this.protocol,
    required this.uid,
    this.rawBytes = const [],
  });

  final RfidFrequency frequency;
  final String protocol;
  final String uid;
  final List<int> rawBytes;

  String get frequencyLabel =>
      frequency == RfidFrequency.lf125kHz ? '125 kHz (LF)' : '13.56 MHz (HF)';
}

/// Integration boundary for external dual-frequency (125 kHz / 13.56 MHz)
/// RFID/NFC hardware readers connected over BLE or USB.
abstract interface class ExternalRfidReader {
  Set<RfidFrequency> get supportedFrequencies;

  Future<ExternalRfidCard> readCard({
    RfidFrequency frequency = RfidFrequency.lf125kHz,
  });

  Future<void> writeCard(ExternalRfidCard card);
}

class BleExternalRfidConfig {
  const BleExternalRfidConfig({
    required this.deviceId,
    required this.serviceUuid,
    required this.commandCharacteristicUuid,
    required this.responseCharacteristicUuid,
    this.supportedFrequencies = const {
      RfidFrequency.lf125kHz,
      RfidFrequency.hf13_56MHz,
    },
  });

  final String deviceId;
  final Guid serviceUuid;
  final Guid commandCharacteristicUuid;
  final Guid responseCharacteristicUuid;
  final Set<RfidFrequency> supportedFrequencies;
}

/// Protocol codec supplied by the hardware vendor for BLE RFID readers.
abstract interface class ExternalRfidCodec {
  List<int> encodeReadCommand(RfidFrequency frequency);
  List<int> encodeWriteCommand(ExternalRfidCard card);
  ExternalRfidCard decodeReadResponse(
    List<int> bytes,
    RfidFrequency frequency,
  );
  void verifyWriteResponse(List<int> bytes);
}

/// BLE-backed implementation of [ExternalRfidReader] using NodeLink's [BleService].
class BleExternalRfidReader implements ExternalRfidReader {
  BleExternalRfidReader({
    required this.ble,
    required this.config,
    required this.codec,
    this.timeout = const Duration(seconds: 10),
  });

  final BleService ble;
  final BleExternalRfidConfig config;
  final ExternalRfidCodec codec;
  final Duration timeout;

  @override
  Set<RfidFrequency> get supportedFrequencies => config.supportedFrequencies;

  Future<({BluetoothCharacteristic tx, BluetoothCharacteristic rx})>
  _resolveCharacteristics() async {
    final services = await ble.services(config.deviceId);
    for (final service in services) {
      if (service.uuid != config.serviceUuid) continue;
      BluetoothCharacteristic? tx;
      BluetoothCharacteristic? rx;
      for (final c in service.characteristics) {
        if (c.uuid == config.commandCharacteristicUuid) tx = c;
        if (c.uuid == config.responseCharacteristicUuid) rx = c;
      }
      if (tx != null && rx != null) return (tx: tx, rx: rx);
    }
    throw StateError('External RFID reader GATT service not found.');
  }

  @override
  Future<ExternalRfidCard> readCard({
    RfidFrequency frequency = RfidFrequency.lf125kHz,
  }) async {
    if (!supportedFrequencies.contains(frequency)) {
      throw StateError(
        'Reader does not support ${frequency.name}.',
      );
    }
    final pair = await _resolveCharacteristics();
    final responseFuture = ble.notifications(pair.rx).first.timeout(timeout);
    await ble.write(pair.tx, codec.encodeReadCommand(frequency));
    final bytes = await responseFuture;
    return codec.decodeReadResponse(bytes, frequency);
  }

  @override
  Future<void> writeCard(ExternalRfidCard card) async {
    if (!supportedFrequencies.contains(card.frequency)) {
      throw StateError(
        'Reader does not support ${card.frequencyLabel}.',
      );
    }
    final pair = await _resolveCharacteristics();
    final responseFuture = ble.notifications(pair.rx).first.timeout(timeout);
    await ble.write(pair.tx, codec.encodeWriteCommand(card));
    final bytes = await responseFuture;
    codec.verifyWriteResponse(bytes);
  }
}

/// Helper to build a normalized [ExternalRfidCard] from raw UID bytes.
ExternalRfidCard externalCardFromUid({
  required RfidFrequency frequency,
  required String protocol,
  required Uint8List uidBytes,
}) => ExternalRfidCard(
  frequency: frequency,
  protocol: protocol,
  uid: nfcHex(uidBytes),
  rawBytes: List.unmodifiable(uidBytes),
);

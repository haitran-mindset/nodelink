import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter_blue_plus/flutter_blue_plus.dart';

import 'ble_gatt_catalog.dart';
import 'ble_service.dart';

enum WifiProvisionFormat {
  json('JSON ({"ssid","password"})'),
  keyValueLines('Text lines (SSID / PASS)'),
  separateCharacteristics('Separate SSID & Password characteristics');

  const WifiProvisionFormat(this.label);
  final String label;
}

enum WifiProvisionStage {
  negotiatingMtu,
  subscribingStatus,
  sendingCredentials,
  waitingConfirmation,
  completed,
}

class WifiProvisionResult {
  const WifiProvisionResult({
    required this.bytesSent,
    required this.chunksSent,
    required this.mtuUsed,
    this.deviceResponseHex,
    this.deviceResponseText,
    this.confirmedByDevice = false,
  });

  final int bytesSent;
  final int chunksSent;
  final int mtuUsed;
  final String? deviceResponseHex;
  final String? deviceResponseText;
  final bool confirmedByDevice;
}

/// Validates and encodes Wi-Fi credentials for ESP32 and generic BLE IoT firmware.
abstract final class BleWifiPayloadCodec {
  static void validate({required String ssid, required String password}) {
    final ssidBytes = utf8.encode(ssid);
    if (ssidBytes.isEmpty || ssidBytes.length > 32) {
      throw const FormatException('Wi-Fi SSID must be 1–32 UTF-8 bytes.');
    }
    final passBytes = utf8.encode(password);
    if (passBytes.isNotEmpty &&
        (passBytes.length < 8 || passBytes.length > 63)) {
      throw const FormatException(
        'Wi-Fi password must be empty (open network) or 8–63 UTF-8 bytes.',
      );
    }
  }

  static List<int> encodeSinglePayload({
    required WifiProvisionFormat format,
    required String ssid,
    required String password,
    String pop = '',
  }) {
    validate(ssid: ssid, password: password);
    switch (format) {
      case WifiProvisionFormat.json:
        final map = <String, String>{
          'ssid': ssid,
          'password': password,
          if (pop.trim().isNotEmpty) 'pop': pop.trim(),
        };
        return utf8.encode(jsonEncode(map));
      case WifiProvisionFormat.keyValueLines:
        final buffer = StringBuffer()
          ..writeln('SSID:$ssid')
          ..writeln('PASS:$password');
        if (pop.trim().isNotEmpty) buffer.writeln('POP:${pop.trim()}');
        return utf8.encode(buffer.toString());
      case WifiProvisionFormat.separateCharacteristics:
        return utf8.encode(ssid);
    }
  }

  /// Splits [bytes] into ATT-safe chunks (`max(20, mtu - 3)`).
  static List<List<int>> chunk(List<int> bytes, {int mtu = 23}) {
    final chunkSize = max(20, mtu - 3);
    if (bytes.isEmpty) return const [];
    return [
      for (var i = 0; i < bytes.length; i += chunkSize)
        bytes.sublist(i, min(i + chunkSize, bytes.length)),
    ];
  }

  /// Returns a safe preview string with the password masked.
  static String maskedPreview({
    required WifiProvisionFormat format,
    required String ssid,
    required String password,
    String pop = '',
  }) {
    final maskedPass = password.isEmpty ? '' : '*' * min(password.length, 8);
    switch (format) {
      case WifiProvisionFormat.json:
        return jsonEncode({
          'ssid': ssid,
          'password': maskedPass,
          if (pop.trim().isNotEmpty) 'pop': '****',
        });
      case WifiProvisionFormat.keyValueLines:
        return 'SSID:$ssid\nPASS:$maskedPass${pop.trim().isNotEmpty ? '\nPOP:****' : ''}';
      case WifiProvisionFormat.separateCharacteristics:
        return 'SSID char → "$ssid"\nPassword char → "$maskedPass"';
    }
  }
}

/// Orchestrates BLE Wi-Fi provisioning (MTU negotiation, chunked write, and
/// optional status notification confirmation) for ESP32 / IoT boards.
class BleWifiProvisioningService {
  const BleWifiProvisioningService(this.ble);

  final BleService ble;

  /// Prefers a recognized command UUID and can fall back to any writable characteristic.
  static BluetoothCharacteristic? detectCommandCharacteristic(
    List<BluetoothService> services, {
    bool allowFallback = true,
  }) {
    final writable = <BluetoothCharacteristic>[];
    for (final s in services) {
      for (final c in s.characteristics) {
        if (c.properties.write || c.properties.writeWithoutResponse) {
          writable.add(c);
        }
      }
    }
    if (writable.isEmpty) return null;
    for (final c in writable) {
      final uuid = c.uuid.toString().toLowerCase();
      if (uuid == '6e400002-b5a3-f393-e0a9-e50e24dcca9e' ||
          uuid.contains('ff52')) {
        return c;
      }
    }
    return allowFallback ? writable.first : null;
  }

  /// Picks the most likely status/notify characteristic (Nordic UART TX or first notify).
  static BluetoothCharacteristic? detectStatusCharacteristic(
    List<BluetoothService> services,
  ) {
    final notify = <BluetoothCharacteristic>[];
    for (final s in services) {
      for (final c in s.characteristics) {
        if (c.properties.notify || c.properties.indicate) {
          notify.add(c);
        }
      }
    }
    if (notify.isEmpty) return null;
    for (final c in notify) {
      final uuid = c.uuid.toString().toLowerCase();
      if (uuid == '6e400003-b5a3-f393-e0a9-e50e24dcca9e') {
        return c;
      }
    }
    return notify.first;
  }

  Future<WifiProvisionResult> provision({
    required String deviceId,
    required WifiProvisionFormat format,
    required String ssid,
    required String password,
    String pop = '',
    required BluetoothCharacteristic commandCharacteristic,
    BluetoothCharacteristic? passwordCharacteristic,
    BluetoothCharacteristic? statusCharacteristic,
    bool negotiateMtu = true,
    Duration confirmationTimeout = const Duration(seconds: 12),
    void Function(WifiProvisionStage stage)? onStage,
  }) async {
    BleWifiPayloadCodec.validate(ssid: ssid, password: password);
    if (format == WifiProvisionFormat.separateCharacteristics &&
        passwordCharacteristic == null) {
      throw const FormatException(
        'Select a separate Password characteristic for this mode.',
      );
    }

    var mtuUsed = 23;
    if (negotiateMtu) {
      onStage?.call(WifiProvisionStage.negotiatingMtu);
      try {
        mtuUsed = await ble.mtu(deviceId, 185);
        if (mtuUsed < 23) mtuUsed = 23;
      } catch (_) {
        // Fallback safely to default ATT MTU (23 bytes -> 20-byte chunks).
        mtuUsed = 23;
      }
    }

    StreamSubscription<List<int>>? statusSub;
    Completer<List<int>>? responseCompleter;

    try {
      if (statusCharacteristic != null) {
        onStage?.call(WifiProvisionStage.subscribingStatus);
        responseCompleter = Completer<List<int>>();
        statusSub = ble
            .notifications(statusCharacteristic)
            .listen(
              (bytes) {
                if (bytes.isNotEmpty && !responseCompleter!.isCompleted) {
                  responseCompleter.complete(bytes);
                }
              },
              onError: (Object error) {
                if (!responseCompleter!.isCompleted) {
                  responseCompleter.completeError(error);
                }
              },
            );
      }

      onStage?.call(WifiProvisionStage.sendingCredentials);
      var bytesSent = 0;
      var chunksSent = 0;

      Future<void> writeChunked(
        BluetoothCharacteristic target,
        List<int> data,
      ) async {
        final withResponse = target.properties.write;
        final chunks = BleWifiPayloadCodec.chunk(data, mtu: mtuUsed);
        for (final piece in chunks) {
          await ble.write(target, piece, withResponse: withResponse);
          bytesSent += piece.length;
          chunksSent++;
        }
      }

      if (format == WifiProvisionFormat.separateCharacteristics) {
        await writeChunked(commandCharacteristic, utf8.encode(ssid));
        await writeChunked(passwordCharacteristic!, utf8.encode(password));
      } else {
        final payload = BleWifiPayloadCodec.encodeSinglePayload(
          format: format,
          ssid: ssid,
          password: password,
          pop: pop,
        );
        await writeChunked(commandCharacteristic, payload);
      }

      List<int>? replyBytes;
      if (responseCompleter != null) {
        onStage?.call(WifiProvisionStage.waitingConfirmation);
        try {
          replyBytes = await responseCompleter.future.timeout(
            confirmationTimeout,
          );
        } on TimeoutException {
          replyBytes = null;
        }
      }

      onStage?.call(WifiProvisionStage.completed);
      return WifiProvisionResult(
        bytesSent: bytesSent,
        chunksSent: chunksSent,
        mtuUsed: mtuUsed,
        deviceResponseHex: replyBytes == null
            ? null
            : BleGattCatalog.formatHex(replyBytes),
        deviceResponseText: replyBytes == null
            ? null
            : BleGattCatalog.formatPrintableText(replyBytes),
        confirmedByDevice: replyBytes != null,
      );
    } finally {
      await statusSub?.cancel();
    }
  }
}

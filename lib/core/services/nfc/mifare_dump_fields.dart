import 'mifare_classic_layout.dart';

enum MifareDumpField { data, manufacturer, value, keyA, accessConditions, keyB }

/// Describes byte positions and redundant value-block encoding, not permissions
/// or whether returned key-slot bytes are actual keys or native masked values.
abstract final class MifareDumpFields {
  static bool isValueBlock(List<int> bytes) {
    if (bytes.length != 16 || bytes.any((b) => b < 0 || b > 255)) return false;
    for (var i = 0; i < 4; i++) {
      if (bytes[i] != bytes[i + 8] || (bytes[i] ^ bytes[i + 4]) != 255) {
        return false;
      }
    }
    return bytes[12] == bytes[14] &&
        bytes[13] == bytes[15] &&
        (bytes[12] ^ bytes[13]) == 255;
  }

  static MifareDumpField fieldAt(
    MifareBlockRole role,
    List<int> bytes,
    int offset,
  ) {
    RangeError.checkValidIndex(offset, bytes, 'offset');
    if (role == MifareBlockRole.manufacturer) {
      return MifareDumpField.manufacturer;
    }
    if (role == MifareBlockRole.sectorTrailer) {
      if (offset < 6) return MifareDumpField.keyA;
      if (offset < 10) return MifareDumpField.accessConditions;
      return MifareDumpField.keyB;
    }
    return isValueBlock(bytes) ? MifareDumpField.value : MifareDumpField.data;
  }
}

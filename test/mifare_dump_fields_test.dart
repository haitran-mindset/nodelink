import 'package:nodelink/core/services/nfc/nfc.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final valueBlock = NfcDataTools.parse(
    '87D612007829EDFF87D6120011EE11EE',
    NfcByteFormat.hex,
  );

  test('Recognizes valid value-block redundant encoding', () {
    expect(MifareDumpFields.isValueBlock(valueBlock), isTrue);
    for (var index = 0; index < 16; index++) {
      final corrupt = List<int>.from(valueBlock)..[index] ^= 1;
      expect(
        MifareDumpFields.isValueBlock(corrupt),
        isFalse,
        reason: 'Byte $index',
      );
    }
    expect(MifareDumpFields.isValueBlock(List.filled(16, 0)), isFalse);
    expect(MifareDumpFields.isValueBlock(valueBlock.sublist(1)), isFalse);
  });

  test(
    'Manufacturer and trailer fields take precedence over value encoding',
    () {
      expect(
        MifareDumpFields.fieldAt(MifareBlockRole.manufacturer, valueBlock, 0),
        MifareDumpField.manufacturer,
      );
      expect(
        MifareDumpFields.fieldAt(MifareBlockRole.data, valueBlock, 0),
        MifareDumpField.value,
      );
      for (var i = 0; i < 16; i++) {
        expect(
          MifareDumpFields.fieldAt(
            MifareBlockRole.sectorTrailer,
            valueBlock,
            i,
          ),
          i < 6
              ? MifareDumpField.keyA
              : i < 10
              ? MifareDumpField.accessConditions
              : MifareDumpField.keyB,
        );
      }
      expect(
        MifareDumpFields.fieldAt(MifareBlockRole.data, List.filled(16, 0), 0),
        MifareDumpField.data,
      );
      expect(
        () => MifareDumpFields.fieldAt(MifareBlockRole.data, valueBlock, 16),
        throwsRangeError,
      );
    },
  );
}

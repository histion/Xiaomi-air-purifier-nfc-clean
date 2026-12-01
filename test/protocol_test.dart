import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:xiaomi_filter_reset/xiaomi/protocol.dart';

void main() {
  test('密码派生通过全部真机黄金向量', () {
    expect(XiaomiFilterProtocol.verifyGoldenVectors(), isTrue);
  });

  test('单条黄金向量逐项核对', () {
    expect(
      XiaomiFilterProtocol.hex(
          XiaomiFilterProtocol.derivePassword(XiaomiFilterProtocol.uidFromHex('04A03CAA1E7080'))),
      'CD91AFCC',
    );
    expect(
      XiaomiFilterProtocol.hex(
          XiaomiFilterProtocol.derivePassword(XiaomiFilterProtocol.uidFromHex('04112233445566'))),
      'EC9805C8',
    );
  });

  test('使用计数器小端解码', () {
    expect(XiaomiFilterProtocol.decodeCounter(Uint8List.fromList([0, 0, 0, 0])), 0);
    expect(
        XiaomiFilterProtocol.decodeCounter(Uint8List.fromList([0xDA, 0x67, 0x01, 0x00])), 92122);
    expect(
        XiaomiFilterProtocol.decodeCounter(Uint8List.fromList([0xA4, 0x29, 0x02, 0x00])), 141732);
  });

  test('产品代号解码', () {
    final code = XiaomiFilterProtocol.decodeProductCode(
      Uint8List.fromList([0x00, 0x00, 0x41, 0x50]), // "AP"
      Uint8List.fromList([0x00, 0x00, 0x31, 0x31]), // "11"
    );
    expect(code, 'AP11');
  });

  test('重置指令内容正确（A2 08 00000000）', () {
    expect(XiaomiFilterProtocol.hex(XiaomiFilterProtocol.resetCommand()),
        'A20800000000');
  });
}

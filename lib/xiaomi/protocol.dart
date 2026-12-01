/// 小米空气净化器滤芯（NTAG213）协议实现
///
/// 逆向协议来源（社区公开资料）：
/// - https://github.com/Flamingo-tech/xiaomi-air-purifier-reverse-engineering
/// - https://github.com/khmm12/flipper-xiaomi-filter-reset  (docs/protocol.md)
///
/// 内存布局（每页 4 字节，共 45 页）：
///   0-1  UID（7 字节，始终可读）        2  Lock/内部
///   3    Capability Container
///   4    出厂编号（ASCII 前半，产品代号前 2 字符）
///   5    产品编号（ASCII 后半，产品代号后 2 字符）
///   6    出厂时间（原始十六进制）
///   7    出厂序列号
///   8    使用计数器（小端 uint32，随使用递增；0 = 全新/100%）
///   41   AUTH0 = 0x04（第 4 页起需密码）  42  PROT = 1（读+写都要密码）
///   43   PWD（密码本体）                44  PACK（认证回执，恒为 00 00）
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

class XiaomiFilterProtocol {
  XiaomiFilterProtocol._();

  /// NTAG 密码派生算法：
  /// 对 7 字节 UID 做 SHA-1，得到 20 字节摘要 h，
  /// 取 h[(h[0]+0)%20]、h[(h[0]+5)%20]、h[(h[0]+13)%20]、h[(h[0]+17)%20] 四个字节。
  static Uint8List derivePassword(Uint8List uid) {
    final h = Uint8List.fromList(sha1.convert(uid).bytes);
    final b0 = h[0];
    return Uint8List.fromList([
      h[b0 % 20],
      h[(b0 + 5) % 20],
      h[(b0 + 13) % 20],
      h[(b0 + 17) % 20],
    ]);
  }

  /// 认证指令 PWD_AUTH（0x1B + 4 字节密码），成功返回 2 字节 PACK。
  static Uint8List pwdAuthCommand(Uint8List password) =>
      Uint8List.fromList([0x1B, ...password]);

  /// 读页指令（READ，0x30 + 页号），返回从该页起连续 4 页共 16 字节。
  static Uint8List readCommand(int page) => Uint8List.fromList([0x30, page]);

  /// 写页指令（WRITE，0xA2 + 页号 + 4 字节数据）。
  static Uint8List writeCommand(int page, Uint8List data) {
    if (data.length != 4) {
      throw ArgumentError('一页必须恰好 4 字节');
    }
    return Uint8List.fromList([0xA2, page, ...data]);
  }

  /// 重置指令：把第 8 页（使用计数器）写回 0。
  static Uint8List resetCommand() => writeCommand(8, Uint8List.fromList([0, 0, 0, 0]));

  /// 小端 uint32 解码使用计数器。
  static int decodeCounter(Uint8List page8) =>
      page8[0] | (page8[1] << 8) | (page8[2] << 16) | (page8[3] << 24);

  /// 产品代号：第 4 页后 2 字节 + 第 5 页后 2 字节的 ASCII（如 AP11 / JDA0）。
  static String decodeProductCode(Uint8List page4, Uint8List page5) {
    final bytes = [page4[2], page4[3], page5[2], page5[3]];
    return bytes
        .map((b) => (b >= 0x20 && b < 0x7F) ? String.fromCharCode(b) : '?')
        .join();
  }

  static String hex(Uint8List bytes) =>
      bytes.map((b) => b.toRadixString(16).padLeft(2, '0').toUpperCase()).join();

  static Uint8List uidFromHex(String hexStr) {
    final clean = hexStr.replaceAll(RegExp(r'[^0-9a-fA-F]'), '');
    if (clean.length != 14) {
      throw ArgumentError('UID 必须是 14 个十六进制字符（7 字节）');
    }
    final out = Uint8List(7);
    for (var i = 0; i < 7; i++) {
      out[i] = int.parse(clean.substring(i * 2, i * 2 + 2), radix: 16);
    }
    return out;
  }

  /// 真机校验过的黄金向量，用于自检。
  static const goldenVectors = <String, String>{
    '04A03CAA1E7080': 'CD91AFCC',
    '04112233445566': 'EC9805C8',
    '0404D972BA6C81': '103AF4A2',
    '047FD6E2EA6C80': '7D295EE7',
    '04FA3CAA1E7080': '95BF2720',
  };

  static bool verifyGoldenVectors() => goldenVectors.entries.every((e) {
        final pwd = derivePassword(uidFromHex(e.key));
        return hex(pwd) == e.value;
      });
}

/// 一次完整读取得到的滤芯信息。
class FilterInfo {
  final String uidHex;
  final String productCode;
  final Uint8List page4;
  final Uint8List page5;
  final Uint8List page6;
  final Uint8List page7;
  final int usageCounter;

  const FilterInfo({
    required this.uidHex,
    required this.productCode,
    required this.page4,
    required this.page5,
    required this.page6,
    required this.page7,
    required this.usageCounter,
  });

  bool get isFresh => usageCounter == 0;
}

/// 协议异常。
class FilterProtocolException implements Exception {
  final String message;
  FilterProtocolException(this.message);
  @override
  String toString() => message;
}

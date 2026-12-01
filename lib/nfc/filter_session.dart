/// NFC 标签会话：封装 nfc_manager 提供的原始指令透传能力。
///
/// Android 走 NfcA（ISO 14443-3A），iOS 走 NfcMiFare（CoreNFC）。
/// 两者对 Mifare Ultralight / NTAG 的原始指令字节完全一致。
library;

import 'dart:io' show Platform;
import 'dart:typed_data';

import 'package:nfc_manager/nfc_manager.dart';

import '../xiaomi/protocol.dart';

class FilterTagSession {
  /// nfc_manager 的 NfcA（Android）或 NfcMiFare（iOS）实例，动态调用。
  final dynamic _tech;
  final Uint8List uid;

  FilterTagSession._(this._tech, this.uid);

  /// 从已发现的标签创建会话；不是 NfcA / MiFare 标签时返回 null。
  static FilterTagSession? discover(NfcTag tag) {
    final data = Map<String, dynamic>.from(tag.data);
    if (data.containsKey('nfca')) {
      final nfcA = NfcA.from(tag);
      if (nfcA == null) return null;
      final id = Uint8List.fromList(
        List<int>.from(data['nfca']['identifier'] as List<dynamic>),
      );
      return FilterTagSession._(nfcA, id);
    }
    if (data.containsKey('mifare')) {
      final miFare = NfcMiFare.from(tag);
      if (miFare == null) return null;
      final id = Uint8List.fromList(
        List<int>.from(data['mifare']['identifier'] as List<dynamic>),
      );
      return FilterTagSession._(miFare, id);
    }
    return null;
  }

  /// 发送一条原始指令并等待应答。
  Future<Uint8List> _transceive(List<int> command) async {
    final List<int> response;
    if (Platform.isIOS) {
      response = List<int>.from(await (_tech as dynamic).sendMiFareCommandToTag(command));
    } else {
      response = List<int>.from(await (_tech as dynamic).transceive(command));
    }
    return Uint8List.fromList(response);
  }

  /// 用 UID 派生密码并执行 PWD_AUTH 认证。
  /// 返回 PACK；小米滤芯的 PACK 恒为 00 00，其他标签认证会失败。
  Future<Uint8List> authenticate() async {
    final pwd = XiaomiFilterProtocol.derivePassword(uid);
    final pack = await _transceive(XiaomiFilterProtocol.pwdAuthCommand(pwd));
    if (pack.length != 2) {
      throw FilterProtocolException('认证应答异常（应为 2 字节 PACK）');
    }
    return pack;
  }

  /// 读取一页（4 字节）。
  Future<Uint8List> readPage(int page) async {
    final resp = await _transceive(XiaomiFilterProtocol.readCommand(page));
    if (resp.length < 4) {
      throw FilterProtocolException('读取第 $page 页失败');
    }
    return Uint8List.sublistView(resp, 0, 4);
  }

  /// 写入一页（4 字节）。
  Future<void> writePage(int page, Uint8List data) =>
      _transceive(XiaomiFilterProtocol.writeCommand(page, data));

  /// 认证 + 读取全部滤芯信息（产品代号、出厂信息、使用计数器）。
  Future<FilterInfo> readFilterInfo() async {
    final pack = await authenticate();
    if (pack[0] != 0x00 || pack[1] != 0x00) {
      throw FilterProtocolException('密码认证失败：这不是小米滤芯标签（或已损坏）');
    }
    final p4 = await readPage(4);
    final p5 = await readPage(5);
    final p6 = await readPage(6);
    final p7 = await readPage(7);
    final p8 = await readPage(8);
    return FilterInfo(
      uidHex: XiaomiFilterProtocol.hex(uid),
      productCode: XiaomiFilterProtocol.decodeProductCode(p4, p5),
      page4: p4,
      page5: p5,
      page6: p6,
      page7: p7,
      usageCounter: XiaomiFilterProtocol.decodeCounter(p8),
    );
  }

  /// 认证 + 重置使用计数器（第 8 页写零）并回读验证。
  /// 返回重置前的计数值（留作记录）。
  Future<int> resetCounter() async {
    final pack = await authenticate();
    if (pack[0] != 0x00 || pack[1] != 0x00) {
      throw FilterProtocolException('密码认证失败：这不是小米滤芯标签（或已损坏）');
    }
    final before = XiaomiFilterProtocol.decodeCounter(await readPage(8));
    await writePage(8, Uint8List.fromList([0, 0, 0, 0]));
    final verify = await readPage(8);
    if (XiaomiFilterProtocol.decodeCounter(verify) != 0) {
      throw FilterProtocolException('回读验证失败：请保持手机贴紧滤芯重试');
    }
    return before;
  }
}

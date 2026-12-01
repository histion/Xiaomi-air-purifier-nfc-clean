import 'package:flutter/material.dart';
import 'package:nfc_manager/nfc_manager.dart';

import 'nfc/filter_session.dart';
import 'xiaomi/protocol.dart';

void main() {
  runApp(const XiaomiFilterApp());
}

class XiaomiFilterApp extends StatelessWidget {
  const XiaomiFilterApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: '滤芯助手',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF2E7D6B)),
      ),
      home: const HomePage(),
    );
  }
}

/// 标签只存"累计使用计数"，0%~100% 的满刻度值在净化器内部，各滤芯型号不同。
/// 这里默认取按社区真机数据（99% 剩余 ≈ 92122、98% 剩余 ≈ 141732）校准的中值，
/// 可在界面上自行修改。
const int defaultFullScale = 8000000;

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

enum ScanPhase { idle, scanning, done, failed }

class _HomePageState extends State<HomePage> {
  ScanPhase _phase = ScanPhase.idle;
  String? _status;
  String? _error;
  FilterInfo? _info;
  int _fullScale = defaultFullScale;
  bool _resetMode = false;

  late final TextEditingController _fullScaleCtrl =
      TextEditingController(text: '$defaultFullScale');

  @override
  void dispose() {
    _fullScaleCtrl.dispose();
    super.dispose();
  }

  double? get _estimatedPercent {
    final info = _info;
    if (info == null || _fullScale <= 0) return null;
    final percent = 100.0 * (1 - info.usageCounter / _fullScale);
    return percent.clamp(0, 100);
  }

  Future<void> _showError(String message) async {
    setState(() {
      _phase = ScanPhase.failed;
      _error = message;
    });
    try {
      await NfcManager.instance.stopSession(
        errorMessage: message,
      );
    } catch (_) {}
  }

  Future<void> _finishOk(String message) async {
    setState(() {
      _phase = ScanPhase.done;
      _status = message;
      _error = null;
    });
    try {
      await NfcManager.instance.stopSession();
    } catch (_) {}
  }

  /// 读取寿命（也可用于重置模式）。
  Future<void> _startScan({required bool resetMode}) async {
    if (_phase == ScanPhase.scanning) return;
    bool available;
    try {
      available = await NfcManager.instance.isAvailable();
    } catch (e) {
      await _showError('无法访问 NFC：$e');
      return;
    }
    if (!available) {
      await _showError('设备不支持 NFC 或 NFC 已关闭');
      return;
    }

    setState(() {
      _phase = ScanPhase.scanning;
      _resetMode = resetMode;
      _error = null;
      _status = resetMode ? '请将手机贴近滤芯上的 NFC 标签…（重置模式）' : '请将手机贴近滤芯上的 NFC 标签…';
    });

    try {
      await NfcManager.instance.startSession(
        onDiscovered: (NfcTag tag) async {
          try {
            final session = FilterTagSession.discover(tag);
            if (session == null) {
              await _showError('检测到标签，但不是 NTAG / NfcA 类型');
              return;
            }
            if (resetMode) {
              final before = await session.resetCounter();
              // 重置成功后顺手回读一次完整信息刷新界面
              _info = await session.readFilterInfo();
              await _finishOk('重置成功！原计数 $before → 0，滤芯寿命已恢复 100%。'
                  '请把滤芯装回净化器（如未刷新可断电重启净化器）。');
            } else {
              final info = await session.readFilterInfo();
              setState(() => _info = info);
              await _finishOk(
                  info.isFresh ? '读取成功：全新滤芯（计数 0）' : '读取成功：累计使用计数 ${info.usageCounter}');
            }
          } on FilterProtocolException catch (e) {
            await _showError(e.message);
          } catch (e) {
            await _showError('操作失败：$e');
          }
        },
        onError: (dynamic error) async {
          // 用户把手机拿开导致会话结束等
          if (_phase == ScanPhase.scanning) {
            setState(() {
              _phase = _info == null ? ScanPhase.idle : ScanPhase.done;
              _status = _info == null ? null : _status;
            });
          }
        },
      );
    } catch (e) {
      await _showError('无法启动 NFC 会话：$e');
    }
  }

  Future<void> _confirmReset() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('确认重置滤芯计数？'),
        content: const Text(
          '重置只是把滤芯 NFC 芯片里的使用计数器清零，净化器将显示 100%。\n\n'
          '⚠️ 它不会清洁或恢复滤芯的实际过滤能力——滤芯已物理饱和时仍需清洗或更换，'
          '否则影响空气质量和机器运行。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('确认重置'),
          ),
        ],
      ),
    );
    if (ok == true) {
      await _startScan(resetMode: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final info = _info;
    return Scaffold(
      appBar: AppBar(
        title: const Text('小米空净滤芯助手'),
        backgroundColor: Theme.of(context).colorScheme.inversePrimary,
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _buildScanCard(context),
          const SizedBox(height: 16),
          if (_error != null)
            Card(
              color: Theme.of(context).colorScheme.errorContainer,
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Row(
                  children: [
                    Icon(Icons.error_outline,
                        color: Theme.of(context).colorScheme.onErrorContainer),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        _error!,
                        style: TextStyle(
                            color: Theme.of(context).colorScheme.onErrorContainer),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          if (info != null) ...[
            _buildInfoCard(context, info),
            const SizedBox(height: 16),
            FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFFB3541E),
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 14),
              ),
              icon: const Icon(Icons.restart_alt),
              label: const Text('手动重置滤芯（计数清零 → 100%）',
                  style: TextStyle(fontSize: 16)),
              onPressed:
                  _phase == ScanPhase.scanning ? null : () => _confirmReset(),
            ),
          ],
          const SizedBox(height: 16),
          _buildFullScaleCard(context),
          const SizedBox(height: 16),
          _buildRawDataCard(context, info),
          const SizedBox(height: 16),
          _buildDisclaimerCard(context),
          const SizedBox(height: 24),
        ],
      ),
    );
  }

  Widget _buildScanCard(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          children: [
            Icon(
              Icons.nfc,
              size: 56,
              color: _phase == ScanPhase.scanning
                  ? Theme.of(context).colorScheme.primary
                  : Colors.grey,
            ),
            const SizedBox(height: 10),
            Text(
              _status ?? '把手机贴近滤芯侧面的 NFC 标签即可读取寿命',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            const SizedBox(height: 14),
            FilledButton.icon(
              icon: const Icon(Icons.search),
              label: Text(_phase == ScanPhase.scanning ? '正在读取…' : '读取滤芯寿命'),
              onPressed: _phase == ScanPhase.scanning
                  ? null
                  : () => _startScan(resetMode: false),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildInfoCard(BuildContext context, FilterInfo info) {
    final percent = _estimatedPercent;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text('滤芯信息', style: Theme.of(context).textTheme.titleMedium),
                Chip(
                  label: Text(info.productCode),
                  visualDensity: VisualDensity.compact,
                ),
              ],
            ),
            const Divider(height: 20),
            _kv(context, '标签 UID', info.uidHex),
            _kv(context, '使用计数器（第 8 页）', '${info.usageCounter}'),
            _kv(context, '状态', info.isFresh ? '全新 / 已重置' : '已使用'),
            const SizedBox(height: 14),
            Text('剩余寿命估算（满刻度 $_fullScale，可下方调整）',
                style: Theme.of(context).textTheme.bodySmall),
            const SizedBox(height: 6),
            LinearProgressIndicator(
              value: percent != null ? percent / 100 : 0,
              minHeight: 10,
              borderRadius: BorderRadius.circular(5),
            ),
            const SizedBox(height: 6),
            Text(
              percent == null
                  ? '—'
                  : info.isFresh
                      ? '100%（计数为 0）'
                      : '≈ ${percent.toStringAsFixed(1)}%',
              style: Theme.of(context).textTheme.titleMedium,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFullScaleCard(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('估算参数：满刻度计数值', style: Theme.of(context).textTheme.titleSmall),
            const SizedBox(height: 6),
            const Text(
              '芯片上只存"累计使用计数"，满刻度值存在净化器内部、随型号而异，'
              '因此百分比是估算值。重置功能不受此参数影响。',
              style: TextStyle(fontSize: 12, color: Colors.black54),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _fullScaleCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      border: OutlineInputBorder(),
                      isDense: true,
                      labelText: '满刻度计数（默认 $defaultFullScale）',
                    ),
                    onChanged: (v) {
                      final n = int.tryParse(v);
                      if (n != null && n > 0) {
                        setState(() => _fullScale = n);
                      }
                    },
                  ),
                ),
                const SizedBox(width: 10),
                OutlinedButton(
                  onPressed: () {
                    _fullScaleCtrl.text = '$defaultFullScale';
                    setState(() => _fullScale = defaultFullScale);
                  },
                  child: const Text('恢复默认'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildRawDataCard(BuildContext context, FilterInfo? info) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('原始芯片数据', style: Theme.of(context).textTheme.titleSmall),
            const Divider(height: 20),
            if (info == null)
              const Text('尚未读取标签', style: TextStyle(color: Colors.grey))
            else ...[
              _kv(context, '第 4 页（出厂编号）', XiaomiFilterProtocol.hex(info.page4)),
              _kv(context, '第 5 页（产品编号）', XiaomiFilterProtocol.hex(info.page5)),
              _kv(context, '第 6 页（出厂时间）', XiaomiFilterProtocol.hex(info.page6)),
              _kv(context, '第 7 页（序列号）', XiaomiFilterProtocol.hex(info.page7)),
              _kv(
                context,
                '第 8 页（使用计数）',
                XiaomiFilterProtocol.hex(Uint8List.fromList([
                  info.usageCounter & 0xFF,
                  (info.usageCounter >> 8) & 0xFF,
                  (info.usageCounter >> 16) & 0xFF,
                  (info.usageCounter >> 24) & 0xFF,
                ])),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildDisclaimerCard(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: const [
                Icon(Icons.info_outline, size: 20, color: Colors.black54),
                SizedBox(width: 8),
                Text('说明与免责声明',
                    style: TextStyle(fontWeight: FontWeight.bold)),
              ],
            ),
            const SizedBox(height: 8),
            const Text(
              '• 本应用用于你自有设备的维修、研究与互操作：读取小米空气净化器滤芯 '
              'NTAG213 芯片的使用计数，并支持手动清零，让净化器重新显示 100%。\n'
              '• 重置不会恢复滤芯的物理过滤能力，HEPA 滤芯饱和后仍应清洗或更换。\n'
              '• 兼容基于 NTAG213 并使用 UID 派生密码方案的小米滤芯（产品代号如 '
              'AP11、JDA0、JD26 等家族）。非兼容标签会认证失败，不会被写入任何数据。\n'
              '• 协议依据社区逆向工程成果（Flamingo-tech 等公开资料），仅供学习交流。',
              style: TextStyle(fontSize: 12, height: 1.5),
            ),
          ],
        ),
      ),
    );
  }

  Widget _kv(BuildContext context, String key, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(key, style: const TextStyle(color: Colors.black54, fontSize: 13)),
          const Spacer(),
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.right,
              style: const TextStyle(fontFamily: 'monospace', fontSize: 13),
            ),
          ),
        ],
      ),
    );
  }
}

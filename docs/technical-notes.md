# 技术笔记：小米空净滤芯 NFC 协议（面向开发者）

> 本文是开发/协议向文档；面向使用者的说明请看根目录 README.md。
> 当前发布的 App 为 WebView 混合架构：原生层负责 NFC（ReaderMode + NfcA），
> 界面为 React + Ant Design + Radix Colors（资源全部打包在 APK 内，离线可用）。
> 旧版 Flutter 方案与免编译网页方案说明保留在文末。

## 方案零：直接安装 APK（最简单）

根目录的 **`XiaomiFilterReset.apk`** 是已打包签名的原生 Android 应用（约 16 KB，
minSdk 21 / target 34，包名 `cn.histion.filterreset`，应用名"滤芯助手"）：

1. 把 APK 传到安卓手机（微信/数据线/网盘均可），点击安装（允许"安装未知来源应用"）；
2. 打开"滤芯助手"，把手机贴近滤芯侧面的 NFC 标签即可自动读取寿命；
3. 点"手动重置滤芯"→ 确认 → 贴近滤芯，自动完成认证、计数清零、回读验证；
4. 滤芯装回净化器，如显示未刷新，断电重启净化器一次。

功能：读取产品代号（AP11/JDA0 等）、UID、使用计数、剩余寿命估算（可校准）、
一键重置（非小米滤芯认证失败绝不写入）、原始页数据展示。
签名密钥为本地调试密钥（`apk-build/debug.keystore`，store 口令 filterreset123），
后续升级打包请复用同一密钥，否则需先卸载旧版。

其余方案（免编译网页工具 / Flutter 跨平台源码）见下文。

---

用于小米空气净化器（含 **2S**、3/3H/3C、4/4 Lite/4 Pro、Pro/Pro H 等使用同代滤芯的型号）
滤芯 NFC 芯片的**寿命读取**与**计数器手动重置**。不重复造轮子：协议来自社区逆向工程成果，
NFC 能力复用开源库 `nfc_manager`（Flutter）、哈希复用 `crypto`（SHA-1）。

> ⚠️ 免责声明：本工具用于**你自有设备**的维修、研究与互操作。重置只是清零芯片里的使用计数，
> **不会恢复滤芯的物理过滤能力**——HEPA 滤芯饱和后仍应清洗或更换。

---

## 方案一（推荐，零编译，今天就能用）

打开 `tools/password_tool.html`（手机浏览器亦可，纯本地计算、无外部依赖），配合现成的
[NFC Tools](https://play.google.com/store/apps/details?id=com.wakdev.wdnfc)（wakdev）：

1. 滤芯贴紧手机背面，NFC Tools「读取」→ 记下**序列号**（7 字节 UID）；
2. 把序列号粘进网页工具，得到密码与三条指令；
3. NFC Tools → **其他 → 高级 NFC 指令**（同意免责声明，I/O 选 NfcA）：
   - 发送 **`1B + 密码`**（PWD_AUTH 认证，应答 `0000` 为成功）；
   - 发送 **`A20800000000`**（把第 8 页计数器写零 = 重置）；
   - 发送 **`3008`**（回读验证，开头为 `00000000` 即成功）；
4. 滤芯装回净化器；如显示未刷新，断电重启净化器一次。

网页工具页面内置 5 条**真机黄金向量自检**，打开即自动验证算法正确性。

## 方案二：Flutter 手机 App（本项目）

跨平台（Android NfcA / iOS CoreNFC），一次 NFC 感应完成认证 → 读寿命 → 一键重置 → 回读验证。

### 构建步骤

```bash
cd xiaomi-filter-nfc-app
flutter create --platforms=android,ios .   # 生成 android/ios 剩余脚手架（已有文件不会被覆盖）
flutter pub get
flutter test                               # 密码派生单元测试（5 条真机黄金向量）
flutter run                                # 真机运行（模拟器无 NFC）
```

- **Android**：NFC 权限已写在 `android/app/src/main/AndroidManifest.xml`（本项目预置）。
- **iOS**：在 Xcode 中给 Runner 添加 **Near Field Communication Tag Reading** 能力，
  并在 Info.plist 添加 `NFCReaderUsageDescription` 隐私描述。
- 若 `nfc_manager` 新版本 API 有出入，以插件官方示例为准微调 `lib/nfc/filter_session.dart`。

### 功能

- 自动派生 NTAG 密码并认证（非小米滤芯认证失败，**绝不写入**，安全）；
- 读取产品代号（AP11 / JDA0 / JD26 等家族）、UID、出厂信息、使用计数器；
- 剩余寿命百分比**估算**（芯片只存累计计数，满刻度值在净化器内部、可自行校准）；
- 一键重置：写零 → 回读验证 → 提示装回滤芯；
- 原始页数据展示，便于核对。

---

## 协议原理（社区逆向成果摘要）

### 芯片

滤芯内是 **NTAG213**（NXP，ISO 14443-3A / NfcA，45 页 × 4 字节）。

### 内存布局

| 页 | 内容 |
| --- | --- |
| 0–1 | 7 字节 UID（始终可读） |
| 4 | 出厂编号（产品代号前 2 字符，如 `AP`） |
| 5 | 产品编号（产品代号后 2 字符，如 `11`） |
| 6 | 出厂时间（原始十六进制） |
| 7 | 出厂序列号 |
| **8** | **使用计数器（小端 uint32，0 = 全新/100%）** |
| 41 | `AUTH0 = 0x04`（第 4 页起需密码） |
| 42 | `PROT = 1`（读和写都要密码） |
| 43 | PWD（密码本体） |
| 44 | PACK（认证回执，恒为 `0000`） |

### 密码派生（核心）

对 7 字节 UID 做 SHA-1 得 20 字节摘要 `h`，取 `h[(h[0]+0)%20]`、`h[(h[0]+5)%20]`、
`h[(h[0]+13)%20]`、`h[(h[0]+17)%20]` 四字节。

```python
import hashlib
def getpwd(uid_hex):
    uid = bytearray.fromhex(uid_hex)
    h = bytearray(hashlib.sha1(uid).digest())
    return "".join("%02X" % h[(h[0] + off) % 20] for off in (0, 5, 13, 17))
```

真机黄金向量（`UID → PWD`）：
`04A03CAA1E7080 → CD91AFCC`、`04112233445566 → EC9805C8`、
`0404D972BA6C81 → 103AF4A2`、`047FD6E2EA6C80 → 7D295EE7`、`04FA3CAA1E7080 → 95BF2720`

### 重置事务

```
REQA/防冲突/选卡 → 获得 UID
1B <密码>        PWD_AUTH（应答 00 00 = 成功）
30 08            读第 8 页（当前计数）
A2 08 00 00 00 00  写第 8 页 = 0（重置）
30 08            回读验证 → 00 00 00 00
```

认证失败（非小米滤芯）时**不要也不会**执行写入。

### 关于"寿命百分比"

芯片只存**累计使用计数**（真机数据：剩余 99% ≈ 92122，剩余 98% ≈ 141732），
0→100% 的满刻度值存在净化器内部、随滤芯型号而异。App 中百分比按默认满刻度
8,000,000（依据上述数据点校准的中值）估算，可自行调整；重置功能不受影响。

## 参考资料

- https://github.com/Flamingo-tech/xiaomi-air-purifier-reverse-engineering （逆向数据）
- https://github.com/khmm12/flipper-xiaomi-filter-reset （协议文档 docs/protocol.md）
- https://github.com/grantstephens/xiaomi-air-purifier-filter-reset （NFC Tools 手动方案）
- https://hackaday.com/2024/01/26/hacking-a-xiaomi-air-purifiers-filter-drm-to-extend-its-lifespan/

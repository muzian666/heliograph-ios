# 隐私政策 · Privacy Policy

**隔空传码 / Heliograph for iOS**  
生效日期 / Effective Date: 2026-12-26

---

## 简体中文

**隔空传码（Heliograph for iOS）** 由开发者按“离线优先、零数据收集、内存即焚”的原则构建。本应用**不收集、不上传、不共享、也不出售**任何个人数据或使用数据。

### 1. 不联网
本应用不包含任何联网代码，不链接 `Network.framework` 或 `CFNetwork`，不使用 `URLSession`，不集成任何第三方统计、崩溃收集、广告或跟踪 SDK，也不会申请本地网络权限。

### 2. 权限与本地数据处理
- **摄像头权限（`NSCameraUsageDescription`）**：仅在你主动点击「开始扫描」时开启，用于在本机实时识别另一台设备屏幕上的二维码。视频帧只在内存中解码，**不会被录制、保存或发送**。
- **文件与照片**：仅在你主动点击「选择文件」或「识别二维码图片」时，通过系统选择器读取你亲自挑选的文件或图片。内容只读入内存进行处理。
- **剪贴板**：仅在你主动点击「粘贴」或「复制」时访问系统剪贴板。

### 3. 数据存储与销毁
- 你发送或接收的文本、文件、草稿、口令、校验码及会话设置**全部仅驻留于内存**，切到后台自动遮蔽，闲置超时、手动清空或关闭应用即销毁。
- 为避免每次打开重复弹出首次介绍，应用仅在本地保存一个 **1 位布尔标记**（`heliograph.onboarding.seen.v1`），不包含任何内容、设置或设备标识。
- 仅当你亲手点击「存储文件」或「分享」已核对文件时，系统临时目录中会产生一次性的导出临时文件，并在下次启动时自动清除。

### 4. 追踪与第三方
- 本应用不进行任何跨应用或跨网站追踪（`NSPrivacyTracking = false`）。
- 本应用不包含第三方 SDK，也不向任何第三方传输数据。

### 5. 联系我们
如对本隐私政策有任何疑问，请通过项目仓库提交问题或联系开发者：  
https://github.com/muzian666/heliograph/issues

---

## English

**Heliograph for iOS** is built around three principles: offline-first operation, zero data collection, and memory-only handling. The app **does not collect, transmit, share, or sell** any personal data or usage analytics.

### 1. No Network Connectivity
Heliograph contains no networking code, does not link `Network.framework` or `CFNetwork`, does not use `URLSession`, includes no third-party analytics, crash-reporting, advertising, or tracking SDKs, and requests no local network permission.

### 2. Permissions & On-Device Processing
- **Camera (`NSCameraUsageDescription`)**: Activated only when you tap *Start scanning* to decode QR codes displayed on another screen in real time using Apple's on-device Vision framework. Camera frames are never recorded, saved, or transmitted.
- **Files & Photos**: Accessed solely through the system pickers when you explicitly choose a file to send or pick screenshots to decode. Selected items are read into volatile memory only.
- **Clipboard**: Accessed only when you explicitly tap *Paste* or *Copy*.

### 3. Storage & Deletion
- All transferred text, files, drafts, passphrases, check codes, and session settings live **exclusively in volatile memory**. Sensitive content is masked when leaving the foreground and destroyed on idle timeout, manual wipe, or app close.
- Only a single **1-bit local boolean flag** (`heliograph.onboarding.seen.v1`) is persisted to remember whether the first-run introduction has been dismissed. It stores no user content, settings, or identifiers.
- A temporary export file is created in the app's temporary folder only when you explicitly tap *Save file* or *Share* on a verified item; that folder is cleared on next launch.

### 4. Tracking & Third Parties
- Heliograph does not track you across apps or websites (`NSPrivacyTracking = false`).
- Heliograph contains zero third-party SDKs and sends no data to any third party.

### 5. Contact
If you have questions about this Privacy Policy, please contact the developer or open an issue at:  
https://github.com/muzian666/heliograph/issues

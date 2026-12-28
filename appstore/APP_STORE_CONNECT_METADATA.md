# App Store Connect 上架信息清单 · 隔空传码 / Heliograph

> 适用于 **Heliograph for iOS v1.0.0**（Bundle ID: `com.muzian666.heliograph`，Universal 支持 iPhone + iPad，最低 iOS 17.0）。  
> 以下所有文案均已核对 App Store Connect 字符上限，可直接复制粘贴。

---

## 一、基础应用信息（App Information）

| 字段 | 填写值 |
| --- | --- |
| **Bundle ID** | `com.muzian666.heliograph` |
| **SKU** | `heliograph-ios-1` |
| **主语言（Primary Language）** | 简体中文（`zh-Hans`）或 英语（美国）（`en-US`） |
| **主要类别（Primary Category）** | 工具（`Utilities`） |
| **次要类别（Secondary Category）** | 效率（`Productivity`） |
| **内容版权（Content Rights）** | 否（不包含第三方授权内容） |
| **许可协议（License Agreement）** | Apple 标准最终用户许可协议（Standard EULA） |
| **定价（Pricing）** | 免费（Free，无内购、无订阅、无广告） |
| **版权（Copyright）** | `© 2026 muzian666`（请按实际开发者/公司主体替换） |
| **隐私政策网址（Privacy Policy URL）** | `https://qr.privacy.o1o.icu/` —— 就是本目录 `PRIVACY_POLICY.md` 的网页版（中英双语，同一份内容）。改了政策，网页要跟着更新 |
| **技术支持网址（Support URL）** | `https://github.com/muzian666/heliograph/issues`（请按实际支持页替换） |
| **营销网址（Marketing URL，选填）** | `https://github.com/muzian666/heliograph` |

---

## 二、简体中文（`zh-Hans`）商店文案

### 名称（Name · 上限 30 字符）
```text
隔空传码 - 离线二维码传输
```

### 副标题（Subtitle · 上限 30 字符）
```text
无需联网与U盘，本地加密跨隔离传文件
```

### 宣传文本（Promotional Text · 上限 170 字符）
```text
完全离线，零网络权限，仅驻内存。通过屏幕与摄像头在隔离设备间传输文本与文件（最大 64 MB），支持 Argon2id + AES-256-GCM 本地加密、首尾 8 位校验码防伪，并与网页版双向互通。
```

### 关键词（Keywords · 上限 100 字符，英文逗号分隔且无空格）
```text
离线传输,二维码,物理隔离,空气隔离,加密,AES256,Argon2,无网络,扫码传文件,校验码,暂留转发,隐私安全,内存即焚,内网摆渡,Heliograph
```

### 应用描述（Description · 上限 4000 字符）
```text
隔空传码（Heliograph）是一款专为离线与物理隔离环境打造的二维码数据传输工具。当设备不能联网、也不允许使用 U 盘等存储介质时，只需屏幕与摄像头，即可安全地把文本或文件带进隔离电脑。

核心能力
• 发送端：将文本（最大 256 KB）或文件（最大 64 MB）编码为一串高对比度二维码，屏幕保持常亮与最高亮度循环播放。传输期间可实时调整二维码尺寸、切换间隔与纠错级别。
• 接收端：使用摄像头实时扫描，多帧内容支持任意顺序识别并自动重组；也支持通过「识别二维码图片」从照片或文件里一次选择最多 10 张截图离线识别。
• 暂留区接力：收到的内容暂存于内存「暂留区」，可一键重新选择保护方式并转发给下一台设备，轻松完成两跳中转。
• 双端互通：与开源网页版采用完全相同的开放传输协议（v2，并向下兼容 v1），iPhone、iPad 与浏览器两端可双向互收互发。

三条安全底线
1. 完全不联网：不链接 Network / CFNetwork 框架，无任何网络请求、统计 SDK 或云同步，也不申请本地网络、相册、麦克风、定位等权限，仅申请摄像头权限用于扫码。
2. 内存即焚：文本、文件、草稿、口令与会话设置仅存在于内存中，切到后台自动遮蔽敏感内容并启用隐私遮罩，闲置超时（默认 15 分钟）、点击一键清空或关闭应用即刻销毁（仅本地记录一个 1 位布尔标记用于判断首次引导是否已读）。
3. 本地强加密与人工核对：默认不加密以便快速扫码；敏感内容可启用约 79 位随机一次性口令，由本机 Argon2id（64 MiB，t=3，p=1）派生密钥并通过 AES-256-GCM 逐帧认证加密。接收的文件必须人工对照发送端输入 SHA-256 校验码前后各 8 位通过后才能存储或分享；也可在设置中要求文本同样先核对再显示。

其他细节
• 内置中英文双语界面，支持随时切换与深浅色模式自适应。
• 零第三方依赖，Argon2id、BLAKE2b 与二维码编码器均基于公开规范（RFC 9106 / RFC 7693 / ISO/IEC 18004）纯 Swift 实现。
• 开源网页端：https://github.com/muzian666/heliograph
```

### 此版本的新增功能（What's New · v1.0.0）
```text
• 首次发布 Heliograph iOS / iPadOS 版
• 全新开屏动画与 4 页中英文动态 GIF 首次使用引导
• 支持文本（最大 256 KB）与文件（最大 64 MB）多帧循环发送、实时扫码与图片识别
• 支持可选 Argon2id + AES-256-GCM 本地加密与 SHA-256 首尾 8 位校验码人工核对
• 内置内存暂留区接力转发、切后台隐私遮罩、一键销毁与闲置自动清空
• 与网页端传输协议 v2（兼容 v1）双向互通
```

---

## 三、英语（美国）（`en-US`）商店文案

### Name (≤ 30 chars)
```text
Heliograph: Offline QR
```

### Subtitle (≤ 30 chars)
```text
Air-gapped text & file relay
```

### Promotional Text (≤ 170 chars)
```text
100% offline with zero network permissions. Transfer text & files up to 64 MB via screen and camera with local Argon2id + AES-256-GCM crypto and Web interoperability.
```

### Keywords (≤ 100 chars, comma-separated, no spaces)
```text
airgap,offline,qr,transfer,encrypt,aes256,argon2,privacy,checksum,relay,no-network,memory-only,file
```

### Description (≤ 4000 chars)
```text
Heliograph moves text and files across an air gap using nothing but a screen and a camera. Built for computers that cannot reach a network and do not allow USB drives, it turns content into a cycling stream of QR codes that another device scans offline.

KEY FEATURES
• Send: Encode text (up to 256 KB) or files (up to 64 MB) into high-contrast cycling QR codes. The screen stays awake at full brightness, and you can adjust QR size, frame interval, and error-correction level live.
• Receive: Scan codes in real time with the camera—frames captured in any order reassemble automatically—or decode up to 10 screenshots from Photos or Files offline.
• Staging Area Relay: Received items stay in an in-memory staging area ready to be re-encoded and forwarded to the next device with fresh protection settings.
• Web Interoperability: Speaks the exact same open protocol (v2, reading legacy v1) as the Heliograph web app, so iPhone, iPad, and desktop browsers interoperate in both directions.

THREE PRIVACY & SECURITY PROMISES
1. Zero Network: Links no networking frameworks, makes no network requests, contains zero analytics or tracking SDKs, and requests only camera permission for QR scanning.
2. Memory Only: Transferred content, passphrases, drafts, and session settings live solely in volatile memory. Leaving the foreground masks sensitive text and covers the app switcher; idle timeout (15 min default), manual wipe, or closing the app destroys everything. (Only a single 1-bit local boolean remembers whether the first-run guide was viewed.)
3. Local Crypto & Human Verification: Leave transfers unencrypted for speed, or protect sensitive items with a ~79-bit random one-time passphrase derived locally via Argon2id (64 MiB, t=3, p=1) and authenticated frame-by-frame with AES-256-GCM. Received files unlock only after you match the first and last 8 hex digits of the sender's SHA-256 check code. Optionally enforce check-code verification for texts too in Settings.

BUILT CLEAN
• Full English and Simplified Chinese interface with instant toggle and Light/Dark mode support.
• Zero third-party dependencies: Argon2id, BLAKE2b, and the alphanumeric QR encoder are pure Swift implementations of RFC 9106, RFC 7693, and ISO/IEC 18004.
• Companion web app: https://github.com/muzian666/heliograph
```

### What's New (v1.0.0)
```text
• Initial release of Heliograph for iPhone and iPad
• Seamless branded launch screen and 4-page bilingual animated GIF onboarding guide
• Cycling multi-frame QR sending (up to 64 MB files / 256 KB text), live camera scanning, and offline image decoding
• Optional local Argon2id + AES-256-GCM passphrase encryption and 8+8 SHA-256 check-code verification
• In-memory staging relay, app-switcher privacy shield, one-tap wipe, and idle auto-wipe
• Two-way interoperability with the Heliograph web app (protocol v2, compatible with v1)
```

---

## 四、App 隐私（App Privacy）问卷标准答案

与 [PrivacyInfo.xcprivacy](file:///Users/muzian/Desktop/Projects/heliograph-ios/Heliograph/Resources/PrivacyInfo.xcprivacy) 保持完全一致：

- **您或您的第三方合作伙伴是否从此 App 收集数据？**  
  选择：**否，我们不从此 App 收集数据（No, we do not collect data from this app）**
- `NSPrivacyTracking`: `false`
- `NSPrivacyTrackingDomains`: `[]`
- `NSPrivacyCollectedDataTypes`: `[]`
- `NSPrivacyAccessedAPITypes`: 一项 —— `NSPrivacyAccessedAPICategoryUserDefaults`，理由 `CA92.1`（只读写本 App 自己的默认值）。首次引导的“已看过”标记用了 `UserDefaults`，它属于 Apple 规定必须在隐私清单里说明理由的 API，清单里不写会被 App Store Connect 以 ITMS-91053 退回。
- **备注**：仅向用户申请系统 `NSCameraUsageDescription` 用于实时本地解码二维码，视频帧绝不存储或离开设备；用户通过系统选择器主动挑选的文件/图片也仅在内存处理。唯一落盘的是一个 1 位布尔标记（首次引导是否已看），不含任何内容。

---

## 五、年龄分级（Age Rating）问卷答案

全部项均选择 **无（None）/ 否（No）**，最终分级为 **4+**：

| 问题类别 | 选择 |
| --- | --- |
| 卡通或幻想暴力 / 现实暴力 | 无（None） |
| 粗俗或粗鲁的幽默 / 惊悚恐怖主题 | 无（None） |
| 成人/暗示性主题 / 裸露或色情内容 | 无（None） |
| 酒精、烟草、毒品使用或提及 / 模拟赌博 | 无（None） |
| 医疗或治疗信息 | 无（None） |
| 不受限制的网络访问（Unrestricted Web Access） | 否（No） |
| 赌博和竞赛（Gambling and Contests） | 否（No） |
| 用户生成内容（User Generated Content） | 否（No） |
| 专为儿童设计（Made for Kids） | 否（No） |

---

## 六、加密与出口合规（Export Compliance）

- `Heliograph/Info.plist` 已配置：`ITSAppUsesNonExemptEncryption = false`。
- App 仅使用 Apple 系统框架 `CryptoKit`（`AES.GCM` / `SHA256`）及开源公开算法规范 `Argon2id`（RFC 9106）/ `BLAKE2b`（RFC 7693）用于用户端到端数据保护。
- 若 App Store Connect 询问是否涉及法国分销的加密声明：因 `ITSAppUsesNonExemptEncryption` 为 `false`，通常直接通过豁免；如页面仍提示法国合规选项，请依据个人开发者实际情况核实填写。

---

## 七、App 审核信息（App Review Information）

- **是否需要登录（Sign-In Required）**：**否（No）**，无需任何账号或测试凭证。
- **审核备注（Review Notes · 英文，建议直接粘贴给 Apple 审核员）**：

```text
Heliograph is a 100% offline air-gapped QR transfer utility that links no networking frameworks and requests only Camera permission (NSCameraUsageDescription) for live QR scanning. No account or internet connection is required.

How to test all core features on a single device in ~30 seconds:
1. Dismiss the brief splash screen and swipe through (or Skip) the 4-page bilingual onboarding guide.
2. Tap "Send", enter any sample text (or pick a small file), keep "Unencrypted" or switch to "Passphrase" (auto-generated), and tap "Start the transfer".
3. Take a system screenshot of the displayed QR code, then tap "End the transfer".
4. Tap "Receive" -> "Read codes from images" -> select the screenshot you just took. (If encrypted, enter the passphrase shown on the sending screen and confirm.)
5. Tap the top-left Staging Area icon to view the received item, reveal/copy text, compare the first & last 8 check-code characters, forward it again, or wipe everything using the top-right eraser icon.

Companion open-source web app (same protocol v2/v1): https://github.com/muzian666/heliograph
Note: The app stores zero user content on disk (only a 1-bit UserDefaults boolean tracks whether the first-run guide has been dismissed).
```

- **审核备注中文参考**：  
  本应用完全离线运行，不链接网络框架，仅申请摄像头权限用于扫描二维码，无需登录或联网。单机快速测试：发送任意文本（或选择小文件）→ 开始传输 → 截图当前二维码 → 结束传输 → 进入「接收」→「识别二维码图片」选择刚才的截图（如加密则输入口令）→ 打开左上角暂留区核对校验码、查看/复制、转发或点击右上角橡皮清空。

---

## 八、生成素材清单与上传对应表

| 素材路径 | 尺寸 / 格式 | App Store Connect 上传位置 |
| --- | --- | --- |
| `appstore/AppIcon-1024.png` | `1024 × 1024`（sRGB，无透明通道） | 已内置于 Xcode Asset Catalog，亦作备份 |
| `appstore/previews/zh-Hans/iphone-6.3/*.png`（6 张） | `1206 × 2622`（sRGB，无透明通道） | 简体中文 → **iPhone 6.1" 或 6.3" 显示屏** |
| `appstore/previews/zh-Hans/iphone-6.5/*.png`（6 张） | `1284 × 2778`（sRGB，无透明通道） | 简体中文 → **iPhone 6.5" 显示屏** |
| `appstore/previews/zh-Hans/iphone-6.9/*.png`（6 张） | `1320 × 2868`（sRGB，无透明通道） | 简体中文 → **iPhone 6.9" 显示屏** |
| `appstore/previews/zh-Hans/ipad-13/*.png`（6 张） | `2064 × 2752`（sRGB，无透明通道） | 简体中文 → **iPad 13" 显示屏** |
| `appstore/previews/zh-Hans/ipad-11/*.png`（6 张） | `1668 × 2388`（sRGB，无透明通道） | 简体中文 → **iPad 11" 显示屏** |
| `appstore/previews/en-US/iphone-6.3/*.png`（6 张） | `1206 × 2622`（sRGB，无透明通道） | 英语（美国）→ **iPhone 6.1" 或 6.3" 显示屏** |
| `appstore/previews/en-US/iphone-6.5/*.png`（6 张） | `1284 × 2778`（sRGB，无透明通道） | 英语（美国）→ **iPhone 6.5" 显示屏** |
| `appstore/previews/en-US/iphone-6.9/*.png`（6 张） | `1320 × 2868`（sRGB，无透明通道） | 英语（美国）→ **iPhone 6.9" 显示屏** |
| `appstore/previews/en-US/ipad-13/*.png`（6 张） | `2064 × 2752`（sRGB，无透明通道） | 英语（美国）→ **iPad 13" 显示屏** |
| `appstore/previews/en-US/ipad-11/*.png`（6 张） | `1668 × 2388`（sRGB，无透明通道） | 英语（美国）→ **iPad 11" 显示屏** |
| `appstore/raw/{zh-Hans,en-US}/{iphone-6.3,iphone-6.5,iphone-6.9,ipad-13,ipad-11}/*.png`（60 张） | 同上原始无框 `9:41` 截图 | 备用（如需无标题边框的纯界面截图可直接上传） |

> 提示：`iphone-6.3`（`1206×2622`）、`iphone-6.9`（`1320×2868`）与 `ipad-13`（`2064×2752`）为对应模拟器原生 `9:41` 截图；`iphone-6.5`（`1284×2778`）与 `ipad-11`（`1668×2388`）基于高清母版无拉伸居中裁切并按各自像素规格独立排版合成。上传时请确保**拖入对应尺寸的标签页**（例如在「iPhone 6.1 英寸或 6.3 英寸显示屏」标签页中上传 `iphone-6.3/` 文件夹）。

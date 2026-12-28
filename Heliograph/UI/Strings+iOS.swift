import Foundation

/// What the app says beyond the web page, and the few web strings that speak of browsers and pages.
let IOS_STRINGS: [String: (en: String, zh: String)] = [
    // --- overrides: the web page speaks of browsers, cookies and reloads ---
    "brand.homeTitle": (en: "Back to the start", zh: "返回首页"),
    "status.ok": (en: "Offline · no network", zh: "离线运行 · 不联网"),
    "status.volatile": (en: "Closing the app destroys it", zh: "关闭应用即销毁"),
    "home.assure.2.text": (en: "Nothing is stored anywhere. The content lives in memory only and is destroyed when the app is closed or wiped.", zh: "不写入任何存储。内容只存在于内存，关闭或清空即销毁。"),
    "send.dropzone.title": (en: "Choose a file to send", zh: "选择要发送的文件"),
    "send.dropzone.hint": (en: "Up to {max}. A file is read into memory only and sent nowhere.", zh: "最大 {max}。文件只读入内存，不会发送到任何地方。"),
    "item.download": (en: "Save file", zh: "存储文件"),
    "settings.mask.title": (en: "Hide sensitive content when the app leaves the foreground", zh: "切到后台时遮蔽敏感内容"),
    "settings.mask.desc": (en: "Switching to another app hides again any text and passphrase that were showing.", zh: "切到其他应用时，自动重新隐藏已显示的文本和口令。"),
    "settings.note": (en: "These settings last only for this session. The app stores nothing at all; reopening it returns everything to the defaults.", zh: "设置只在本次打开期间有效。应用不保存任何数据，重新打开后一切恢复默认。"),
    "staging.foot": (en: "Content is kept in memory only and is destroyed when the app is closed or wiped. A forwarding transfer can choose its protection afresh.", zh: "内容只保存在内存中，关闭或清空即销毁。转发时可以重新选择是否加密。"),

    // --- overrides: the page speaks of downloading where the app saves ---
    "receive.done.encrypted.file": (en: "Received. Compare the check code with the sending screen; once it matches, the file can be saved.", zh: "接收完成。请对照发送端核对校验码，通过后即可存储文件。"),
    "receive.done.plain.file": (en: "Received, but this transfer was not encrypted: anyone who photographed the codes can read it. Compare the check code with the sending screen before saving.", zh: "接收完成，但这次传输没有加密：拍到二维码的人都能读到它。请对照发送端核对校验码，通过后再存储。"),
    "verify.hint.required": (en: "Find the check code on the sending screen and type its first {n} and last {n} characters. Nothing is shown or saved until they match.", zh: "在发送端屏幕上找到「校验码」，输入它的前 {n} 位和后 {n} 位。核对通过后才能显示或存储。"),
    "verify.mismatch": (en: "They do not match. Compare the check code on the sending screen and type it again; nothing can be shown or saved until they do.", zh: "校验不一致。请回到发送端核对校验码后重新输入；核对通过之前不会显示或提供存储。"),

    // --- overrides: sentences of the page that are behind its own behaviour ---
    // Since the page made the check of a text optional, these still say that a text waits for its
    // check code, or that the receiver must compare it. They follow the page's new rule until it catches up.
    "home.steps.4.text": (en: "For a file, against the check code on the sending screen, type its first and last 8 characters. A text can be shown at once; its comparison is offered all the same.", zh: "文件要对照发送端的校验码，输入前后各 8 位。文本收到即可显示，仍可随时手动核对。"),
    "home.assure.3.text": (en: "The check code covers the file name, the type and the length as well as the content. A file can be saved only once its check code has been compared with the sending screen and found identical. A text can be shown and copied as soon as it arrives, and the comparison is offered all the same; a setting can ask for the check first.", zh: "校验码同时覆盖文件名、类型、长度和内容。文件要对照发送端核对校验码、确认一致后才能存储；文本收到即可显示和复制，仍可随时手动核对，也可以在设置里要求先核对。"),
    "stage.check.encrypted": (en: "Check code · for the receiver to compare", zh: "校验码 · 供接收端对照"),
    "stage.check.plain": (en: "Check code · unencrypted, for the receiver to compare", zh: "校验码 · 未加密，供接收端对照"),
    "receive.passHint.camera": (en: "Unencrypted codes need no passphrase; just scan. Encrypted codes need the passphrase shown on the sending screen: case does not matter, and spaces and symbols can be left out. Scanning may start first and the passphrase be typed once a transfer is seen; confirm it with the Done key.", zh: "未加密的二维码无需口令，直接扫描即可。加密的二维码需要输入发送端的口令：不区分大小写，空格和符号可以省略。可以先开始扫描，识别到后再输入，点「完成」确认。"),
    "receive.pass.required.first": (en: "Encrypted codes have been seen; type the passphrase and confirm.", zh: "已识别到加密二维码，请输入口令并确认。"),
    "receive.pass.required.new": (en: "A new encrypted transfer has been seen; type its passphrase.", zh: "识别到新的加密传输，请输入它的口令。"),
    "receive.pass.wrong": (en: "Wrong passphrase. Type it again as the sending screen shows it, then confirm.", zh: "口令不正确。请对照发送端重新输入，然后确认。"),
    "receive.pass.wrong.legacy": (en: "Wrong passphrase. This transfer comes from an older version: type it exactly as the sending screen shows it, then confirm.", zh: "口令不正确。这次传输来自旧版本，请照发送端屏幕原样输入，然后确认。"),
    "receive.noCamera": (en: "This device has no usable camera. Read codes from images instead.", zh: "这台设备没有可用的摄像头，可用「识别二维码图片」。"),
    "receive.passHint.noCamera": (en: "This device has no usable camera; read codes from images instead. Unencrypted codes need no passphrase. Encrypted codes ignore case; type the passphrase and confirm.", zh: "这台设备没有可用的摄像头，可用「识别二维码图片」。未加密的二维码无需口令；加密的二维码不区分大小写，输入后点「完成」确认。"),
    "camera.not-allowed": (en: "Camera permission was denied; allow it under Settings › Privacy & Security › Camera.", zh: "摄像头权限被拒绝。请在「设置 › 隐私与安全性 › 相机」中允许访问。"),
    "camera.unsupported": (en: "This device has no usable camera.", zh: "这台设备没有可用的摄像头。"),
    "camera.insecure": (en: "This device has no usable camera.", zh: "这台设备没有可用的摄像头。"),
    "camera.not-found": (en: "No camera was found.", zh: "未检测到摄像头。"),
    "stage.hint.cycle": (en: "The codes cycle. When the receiver says it has received everything, tap End the transfer.", zh: "二维码会循环显示。接收端提示「接收完成」后，轻点「结束传输」。"),
    "stage.options.hint": (en: "The interval takes effect at once. A smaller size or a stronger error correction is easier to read but carries less per frame, and remakes the codes, so the receiver starts over.", zh: "切换间隔立即生效。改小尺寸或提高纠错级别更容易识别，但每帧承载更少，并且会重新生成二维码，接收端需要重新扫描。"),

    // English has a singular, which the page's "items" alone does not.
    "staging.count.one": (en: "{n} item · {bytes}", zh: "{n} 项 · {bytes}"),
    "receive.left.pending.one": (en: "{n} transfer that had not arrived was given up: leaving this page forgets it.", zh: "已放弃 {n} 个未完成的接收：离开此页会丢弃它。"),

    // --- additions: what only the app has ---
    "app.saveFile": (en: "Save file", zh: "存储文件"),
    "app.share": (en: "Share", zh: "分享"),
    "app.saveDone": (en: "The file was saved.", zh: "文件已存储。"),
    "app.saveFailed": (en: "The file could not be saved.", zh: "无法存储文件。"),
    "app.cancelled": (en: "Cancelled.", zh: "已取消。"),
    "app.fromPhotos": (en: "From Photos", zh: "从照片识别"),
    "app.fromFiles": (en: "From Files", zh: "从文件识别"),
    "app.reading": (en: "Reading…", zh: "正在识别…"),
    "app.chooseFile": (en: "Choose file", zh: "选择文件"),
    "app.paste": (en: "Paste", zh: "粘贴"),
    "app.about.title": (en: "About", zh: "关于"),
    "app.about.text": (en: "Heliograph for iOS speaks the same transfer protocol as the web page, so the two send to each other in either direction. The app never uses the network, uses the camera only with your permission, and reads a file only when you choose one. Nothing is stored; closing the app destroys everything.", zh: "隔空传码 iOS 版与网页版使用同一套传输协议，两端可以互收互发。应用不联网，只在你允许时使用摄像头，文件只在你选择时读取。任何内容都不保存，关闭应用即全部销毁。"),
    "app.protocolVersion": (en: "Protocol", zh: "协议"),
    "app.ios.title": (en: "隔空传码 · Heliograph", zh: "隔空传码 · Heliograph"),
    "receive.images.pick": (en: "Read codes from images", zh: "识别二维码图片"),
    "receive.images.reading": (en: "Reading {n} image(s)…", zh: "正在识别 {n} 张图片…"),
    "settings.language.title": (en: "Language", zh: "语言"),
    "settings.language.desc": (en: "Chinese or English, for this session only.", zh: "中文或英文，只在本次打开期间有效。"),
    // Short names for the sending stage's three menus, which sit beside each other on one row.
    "opt.size.short.xs": (en: "Small · 57×57", zh: "小 · 57×57"),
    "opt.size.short.s": (en: "Medium · 77×77", zh: "中 · 77×77"),
    "opt.size.short.m": (en: "Large · 97×97", zh: "大 · 97×97"),
    "opt.size.short.l": (en: "Extra large · 121×121", zh: "特大 · 121×121"),
    "opt.size.short.xl": (en: "Largest · 177×177", zh: "最大 · 177×177"),
    "opt.ecc.short.L": (en: "ECC L", zh: "纠错 L"),
    "opt.ecc.short.M": (en: "ECC M", zh: "纠错 M"),
    "opt.ecc.short.Q": (en: "ECC Q", zh: "纠错 Q"),
    "opt.ecc.short.H": (en: "ECC H", zh: "纠错 H"),
    "opt.interval.short.100": (en: "100 ms", zh: "100 毫秒"),
    "opt.interval.short.150": (en: "150 ms", zh: "150 毫秒"),
    "opt.interval.short.250": (en: "250 ms", zh: "250 毫秒"),
    "opt.interval.short.400": (en: "400 ms", zh: "400 毫秒"),
    "opt.interval.short.700": (en: "700 ms", zh: "700 毫秒"),
    "settings.language.system": (en: "System", zh: "跟随系统"),
    "settings.language.zh": (en: "中文", zh: "中文"),
    "settings.language.en": (en: "English", zh: "English"),

    // --- splash screen & first-run onboarding ---
    "splash.subtitle": (en: "隔空传码 · AIR-GAPPED QR TRANSFER", zh: "HELIOGRAPH · 离线二维码摆渡"),
    "splash.promise": (en: "Offline · In-memory only · Local crypto", zh: "离线不联网 · 仅驻内存 · 本地加密"),
    "splash.aria": (en: "Heliograph launch screen, tap to continue", zh: "隔空传码开屏画面，轻点可跳过"),
    "onboarding.step": (en: "{current} / {total}", zh: "{current} / {total}"),
    "onboarding.skip": (en: "Skip", zh: "跳过"),
    "onboarding.next": (en: "Next", zh: "下一步"),
    "onboarding.start": (en: "Get started", zh: "开始使用"),
    "onboarding.reopen": (en: "View introduction", zh: "查看使用介绍"),
    "onboarding.openGuide": (en: "Visual guide", zh: "图文指南"),
    "onboarding.1.eyebrow": (en: "FULLY OFFLINE · AIR-GAPPED", zh: "完全离线 · 物理隔离"),
    "onboarding.1.title": (en: "Transfer Across the Air Gap", zh: "只靠屏幕与摄像头传数据"),
    "onboarding.1.body": (en: "No network, Bluetooth, or USB drive needed. One device turns text or files into cycling QR codes while the other reads them with its camera — interoperable both ways with the web app.", zh: "无需联网、蓝牙或 U 盘。一台设备将文本或文件编码为循环播放的二维码，另一台设备用摄像头扫描即可接收，手机与网页端可双向互通。"),
    "onboarding.1.chip1": (en: "Zero network permissions", zh: "不申请任何网络权限"),
    "onboarding.1.chip2": (en: "iOS & Web interoperable", zh: "iOS 与网页端双向互通"),
    "onboarding.2.eyebrow": (en: "SEND & RECEIVE · AUTO-REBUILD", zh: "发送与接收 · 自动重组"),
    "onboarding.2.title": (en: "Cycling Frames, Scanned in Any Order", zh: "多帧循环播放，任意顺序识别"),
    "onboarding.2.body": (en: "The sender keeps the screen awake and loops the QR stream with adjustable size and speed. Point the camera to reassemble frames captured in any order, or decode screenshots from Photos and Files.", zh: "发送端自动保持屏幕常亮并循环播放二维码，可随时调整尺寸与切换速度；接收端对准屏幕即可自动拼合多帧内容，也支持从照片或文件识别二维码截图。"),
    "onboarding.2.chip1": (en: "Up to 64 MB file / 256 KB text", zh: "最大 64 MB 文件 / 256 KB 文本"),
    "onboarding.2.chip2": (en: "Live camera or saved images", zh: "支持相机实扫与图片识别"),
    "onboarding.3.eyebrow": (en: "LOCAL CRYPTO · HUMAN VERIFICATION", zh: "本地加密 · 人工防伪"),
    "onboarding.3.title": (en: "Encrypt Secrets, Compare Check Codes", zh: "口令保护机密，校验码确认来源"),
    "onboarding.3.body": (en: "Leave transfers unencrypted for speed, or protect sensitive data locally with Argon2id and AES-256-GCM. Received files unlock only after you match the first and last 8 characters of the sender's check code.", zh: "默认不加密以便快速扫码；敏感内容可启用一次性口令（Argon2id + AES-256-GCM 本地加密）。接收文件后需对照发送端输入校验码前后各 8 位，严防伪造与篡改。"),
    "onboarding.3.chip1": (en: "Argon2id + AES-256-GCM", zh: "Argon2id + AES-256-GCM"),
    "onboarding.3.chip2": (en: "First & last 8-char check code", zh: "首尾 8 位校验码防篡改"),
    "onboarding.4.eyebrow": (en: "STAGING RELAY · MEMORY ONLY", zh: "暂留接力 · 内存即焚"),
    "onboarding.4.title": (en: "Relay Between Hops, Destroyed on Close", zh: "两跳中转接力，关闭即彻底销毁"),
    "onboarding.4.body": (en: "Received items wait in the in-memory Staging Area, ready to be forwarded to the next machine. Content and settings are never written to disk — masked in the app switcher and destroyed on idle, wipe, or close.", zh: "收到的数据保存在内存「暂留区」，可一键重新生成二维码转发给下一台隔离设备。所有内容与设置均不落盘：切后台自动遮蔽，闲置超时、点击右上角橡皮或关闭应用即刻销毁。"),
    "onboarding.4.chip1": (en: "App-switcher privacy shield", zh: "切后台自动隐私遮罩"),
    "onboarding.4.chip2": (en: "One-tap & idle auto-wipe", zh: "一键清空与闲置自动销毁"),
]

/// A word in both languages, looked up by the web page's key.
struct LocalizedText {
    let en: String
    let zh: String

    func text(_ language: Language) -> String {
        language == .zh ? zh : en
    }
}

enum Strings {
    static func lookup(_ key: String) -> LocalizedText? {
        if let entry = IOS_STRINGS[key] { return LocalizedText(en: entry.en, zh: entry.zh) }
        if let entry = WEB_STRINGS[key] { return LocalizedText(en: entry.en, zh: entry.zh) }
        return nil
    }

    /// The string for `key`, with `{name}` holes filled from `params`. An unknown key comes back
    /// as itself, so a missing entry is loud in the interface instead of silent in the code.
    static func get(_ key: String, language: Language, _ params: [String: CustomStringConvertible] = [:]) -> String {
        guard let entry = lookup(key) else { return key }
        var text = entry.text(language)
        for (name, value) in params {
            text = text.replacingOccurrences(of: "{\(name)}", with: value.description)
        }
        return text
    }

    static var allKeys: [String] { Set(WEB_STRINGS.keys).union(IOS_STRINGS.keys).sorted() }
}

enum Language: String, CaseIterable, Hashable, Sendable {
    case zh
    case en

    /// The language the device prefers, as far as it says: the first family that appears wins.
    static func detect(_ preferences: [String] = Locale.preferredLanguages) -> Language {
        for tag in preferences {
            let family = tag.lowercased().split(separator: "-").first.map(String.init) ?? ""
            if family == "zh" { return .zh }
            if family == "en" { return .en }
        }
        return .en
    }
}

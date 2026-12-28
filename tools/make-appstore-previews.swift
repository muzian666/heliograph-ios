#!/usr/bin/env swift
// Composes App Store Connect marketing preview posters and opaque raw screenshots
// for both Simplified Chinese (zh-Hans) and English (en-US) on:
//   - iPhone 6.9-inch (1320 × 2868 px)
//   - iPad 13-inch    (2064 × 2752 px)
//
// Usage:
//   swift tools/make-appstore-previews.swift <raw-input-dir> <output-root-dir>
//
// Expected input structure:
//   <raw-input-dir>/<device>/<NN-prefix>-<slug>.png
//   e.g. iphone-6.9/90-zh-01-home.png, ipad-13/91-en-04-stage.png
//
// All output PNGs use explicit sRGB color space with no alpha channel (hasAlpha: no).
import AppKit
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

let srgb = CGColorSpace(name: CGColorSpace.sRGB)!

struct DeviceSpec {
    let id: String
    let canvasW: Int
    let canvasH: Int
    let frameW: Double
    let frameH: Double
    let frameY: Double
    let bezel: Double
    let outerRadius: Double
    let screenRadius: Double
    let badgeFontSize: Double
    let badgeY: Double
    let badgeH: Double
    let titleFontSize: Double
    let titleY: Double
    let titleH: Double
    let subtitleFontSize: Double
    let subtitleY: Double
    let subtitleH: Double
    let textMaxW: Double
    let fallbackSourceId: String?
}

struct SlideCopy {
    let slug: String
    let zhPrefix: String
    let enPrefix: String
    let zhBadge: String
    let zhTitle: String
    let zhSubtitle: String
    let enBadge: String
    let enTitle: String
    let enSubtitle: String
    let warmGlow: Bool
}

let devices: [DeviceSpec] = [
    DeviceSpec(
        id: "iphone-6.3",
        canvasW: 1206, canvasH: 2622,
        frameW: 946, frameH: 2056, frameY: 494,
        bezel: 18, outerRadius: 108, screenRadius: 90,
        badgeFontSize: 26, badgeY: 98, badgeH: 54,
        titleFontSize: 70, titleY: 180, titleH: 102,
        subtitleFontSize: 33, subtitleY: 298, subtitleH: 110,
        textMaxW: 1060,
        fallbackSourceId: "iphone-6.9"
    ),
    DeviceSpec(
        id: "iphone-6.5",
        canvasW: 1284, canvasH: 2778,
        frameW: 1008, frameH: 2181, frameY: 524,
        bezel: 19, outerRadius: 114, screenRadius: 95,
        badgeFontSize: 27, badgeY: 106, badgeH: 58,
        titleFontSize: 75, titleY: 192, titleH: 108,
        subtitleFontSize: 35, subtitleY: 316, subtitleH: 116,
        textMaxW: 1128,
        fallbackSourceId: "iphone-6.9"
    ),
    DeviceSpec(
        id: "iphone-6.9",
        canvasW: 1320, canvasH: 2868,
        frameW: 1036, frameH: 2251, frameY: 540,
        bezel: 20, outerRadius: 118, screenRadius: 98,
        badgeFontSize: 28, badgeY: 110, badgeH: 60,
        titleFontSize: 78, titleY: 198, titleH: 112,
        subtitleFontSize: 36, subtitleY: 326, subtitleH: 120,
        textMaxW: 1160,
        fallbackSourceId: nil
    ),
    DeviceSpec(
        id: "ipad-13",
        canvasW: 2064, canvasH: 2752,
        frameW: 1620, frameH: 2160, frameY: 512,
        bezel: 26, outerRadius: 68, screenRadius: 42,
        badgeFontSize: 30, badgeY: 84, badgeH: 62,
        titleFontSize: 82, titleY: 170, titleH: 108,
        subtitleFontSize: 38, subtitleY: 292, subtitleH: 104,
        textMaxW: 1760,
        fallbackSourceId: nil
    ),
    DeviceSpec(
        id: "ipad-11",
        canvasW: 1668, canvasH: 2388,
        frameW: 1424, frameH: 1884, frameY: 434,
        bezel: 22, outerRadius: 56, screenRadius: 34,
        badgeFontSize: 26, badgeY: 72, badgeH: 54,
        titleFontSize: 68, titleY: 146, titleH: 94,
        subtitleFontSize: 32, subtitleY: 252, subtitleH: 92,
        textMaxW: 1460,
        fallbackSourceId: "ipad-13"
    ),
]

let slides: [SlideCopy] = [
    SlideCopy(
        slug: "01-home",
        zhPrefix: "90-zh-01-home",
        enPrefix: "91-en-01-home",
        zhBadge: "完全离线 · 物理隔离",
        zhTitle: "只靠屏幕与摄像头传数据",
        zhSubtitle: "无需网络、蓝牙或 U 盘，跨过内外网隔离安全摆渡",
        enBadge: "100% OFFLINE · AIR-GAPPED",
        enTitle: "Cross the Air Gap by Light",
        enSubtitle: "Move text & files via screen and camera — no network or USB",
        warmGlow: false
    ),
    SlideCopy(
        slug: "02-bridge",
        zhPrefix: "90-zh-02-bridge",
        enPrefix: "91-en-02-bridge",
        zhBadge: "双端互通 · 光学桥接",
        zhTitle: "手机与网页端双向互发",
        zhSubtitle: "同一套开放传输协议，在联网电脑与隔离主机间无缝中转",
        enBadge: "OPTICAL BRIDGE · WEB + iOS",
        enTitle: "Two-Way iOS & Web Transfers",
        enSubtitle: "One open protocol across phones, tablets, and isolated desktops",
        warmGlow: true
    ),
    SlideCopy(
        slug: "03-encrypt",
        zhPrefix: "90-zh-03-encrypt",
        enPrefix: "91-en-03-encrypt",
        zhBadge: "ARGON2ID · AES-256-GCM",
        zhTitle: "一次性口令本机强加密",
        zhSubtitle: "约 79 位随机口令逐帧认证加密，二维码被拍下也无法破译",
        enBadge: "ARGON2ID · AES-256-GCM",
        enTitle: "On-Device Passphrase Crypto",
        enSubtitle: "~79-bit one-time passphrases authenticate every frame locally",
        warmGlow: false
    ),
    SlideCopy(
        slug: "04-stage",
        zhPrefix: "90-zh-04-stage",
        enPrefix: "91-en-04-stage",
        zhBadge: "多帧循环 · 乱序重组",
        zhTitle: "高对比度动态二维码大屏",
        zhSubtitle: "支持 64 MB 文件与 256 KB 文本，尺寸、速度与纠错实时可调",
        enBadge: "MULTI-FRAME · AUTO-REBUILD",
        enTitle: "High-Speed Cycling QR Stage",
        enSubtitle: "Up to 64 MB files & 256 KB text with live size, speed & ECC tuning",
        warmGlow: true
    ),
    SlideCopy(
        slug: "05-staging",
        zhPrefix: "90-zh-05-staging",
        enPrefix: "91-en-05-staging",
        zhBadge: "首尾校验码 · 暂留接力",
        zhTitle: "人工核对防伪，一键继续转发",
        zhSubtitle: "核对 SHA-256 校验码前后各 8 位防篡改，内存暂留区随时接力",
        enBadge: "SHA-256 CHECK · STAGING RELAY",
        enTitle: "Human Verification & Relay",
        enSubtitle: "Match 8+8 check-code digits before saving, or forward to the next hop",
        warmGlow: false
    ),
    SlideCopy(
        slug: "06-privacy",
        zhPrefix: "90-zh-06-privacy",
        enPrefix: "91-en-06-privacy",
        zhBadge: "仅驻内存 · 阅后即焚",
        zhTitle: "零网络权限，关闭即彻底销毁",
        zhSubtitle: "仅申请相机权限；支持切后台隐私遮罩与无操作自动清空",
        enBadge: "MEMORY ONLY · ZERO TRACE",
        enTitle: "Zero Network, Instant Wipe",
        enSubtitle: "Camera-only permission, app-switcher shield & idle auto-wipe",
        warmGlow: true
    ),
]

func rgba(_ hex: UInt32, _ alpha: Double = 1.0) -> CGColor {
    CGColor(
        colorSpace: srgb,
        components: [
            CGFloat((hex >> 16) & 0xFF) / 255.0,
            CGFloat((hex >> 8) & 0xFF) / 255.0,
            CGFloat(hex & 0xFF) / 255.0,
            CGFloat(alpha),
        ]
    )!
}

func nscolor(_ hex: UInt32, _ alpha: Double = 1.0) -> NSColor {
    NSColor(
        srgbRed: CGFloat((hex >> 16) & 0xFF) / 255.0,
        green: CGFloat((hex >> 8) & 0xFF) / 255.0,
        blue: CGFloat(hex & 0xFF) / 255.0,
        alpha: CGFloat(alpha)
    )
}

func makeGradient(_ stops: [(UInt32, Double, Double)]) -> CGGradient {
    CGGradient(
        colorsSpace: srgb,
        colors: stops.map { rgba($0.0, $0.1) } as CFArray,
        locations: stops.map { CGFloat($0.2) }
    )!
}

func makeOpaqueContext(width: Int, height: Int) -> CGContext {
    let ctx = CGContext(
        data: nil,
        width: width,
        height: height,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: srgb,
        bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
    )!
    ctx.interpolationQuality = .high
    ctx.setAllowsAntialiasing(true)
    ctx.setShouldAntialias(true)
    return ctx
}

func loadCGImage(at url: URL) -> CGImage {
    guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
          let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
        fatalError("Unable to load screenshot: \(url.path)")
    }
    return image
}

func saveOpaquePNG(_ image: CGImage, to url: URL) {
    try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    guard let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
        fatalError("Cannot create PNG destination: \(url.path)")
    }
    CGImageDestinationAddImage(dest, image, nil)
    guard CGImageDestinationFinalize(dest) else {
        fatalError("Failed to finalize PNG: \(url.path)")
    }
}

func roundedRectPath(_ rect: CGRect, radius: CGFloat) -> CGPath {
    let r = min(radius, min(rect.width, rect.height) / 2.0)
    return CGPath(roundedRect: rect, cornerWidth: r, cornerHeight: r, transform: nil)
}

func flashPath(cx: CGFloat, cy: CGFloat, radius: CGFloat) -> CGPath {
    let p = CGMutablePath()
    let c = radius * 0.1
    p.move(to: CGPoint(x: cx, y: cy - radius))
    p.addQuadCurve(to: CGPoint(x: cx + radius, y: cy), control: CGPoint(x: cx + c, y: cy - c))
    p.addQuadCurve(to: CGPoint(x: cx, y: cy + radius), control: CGPoint(x: cx + c, y: cy + c))
    p.addQuadCurve(to: CGPoint(x: cx - radius, y: cy), control: CGPoint(x: cx - c, y: cy + c))
    p.addQuadCurve(to: CGPoint(x: cx, y: cy - radius), control: CGPoint(x: cx - c, y: cy - c))
    p.closeSubpath()
    return p
}

/// Resaves raw screenshot into exact opaque sRGB target dimensions.
func saveRawOpaque(from srcURL: URL, to dstURL: URL, spec: DeviceSpec) {
    let src = loadCGImage(at: srcURL)
    let ctx = makeOpaqueContext(width: spec.canvasW, height: spec.canvasH)
    ctx.setFillColor(rgba(0x0F1318))
    ctx.fill(CGRect(x: 0, y: 0, width: spec.canvasW, height: spec.canvasH))

    let srcAspect = Double(src.width) / Double(src.height)
    let dstAspect = Double(spec.canvasW) / Double(spec.canvasH)
    var drawRect = CGRect(x: 0, y: 0, width: spec.canvasW, height: spec.canvasH)
    if abs(srcAspect - dstAspect) > 0.005 {
        // Aspect fit centered so no UI chrome is ever clipped on fallback sizes.
        if srcAspect > dstAspect {
            let scaledH = Double(spec.canvasW) / srcAspect
            drawRect = CGRect(x: 0, y: (Double(spec.canvasH) - scaledH) / 2.0, width: Double(spec.canvasW), height: scaledH)
        } else {
            let scaledW = Double(spec.canvasH) * srcAspect
            drawRect = CGRect(x: (Double(spec.canvasW) - scaledW) / 2.0, y: 0, width: scaledW, height: Double(spec.canvasH))
        }
    }
    ctx.draw(src, in: drawRect)
    saveOpaquePNG(ctx.makeImage()!, to: dstURL)
}

func renderPoster(
    screenshotURL: URL,
    spec: DeviceSpec,
    badge: String,
    title: String,
    subtitle: String,
    warmGlow: Bool
) -> CGImage {
    let w = CGFloat(spec.canvasW)
    let h = CGFloat(spec.canvasH)
    let ctx = makeOpaqueContext(width: spec.canvasW, height: spec.canvasH)

    // Flip to top-left origin for intuitive layout & NSAttributedString drawing.
    ctx.translateBy(x: 0, y: h)
    ctx.scaleBy(x: 1, y: -1)

    // 1. Deep Heliograph background gradient
    ctx.drawLinearGradient(
        makeGradient([
            (0x081017, 1.0, 0.0),
            (0x0F1E28, 1.0, 0.45),
            (0x0A151D, 1.0, 0.80),
            (0x070E14, 1.0, 1.0),
        ]),
        start: CGPoint(x: 0, y: 0),
        end: CGPoint(x: w, y: h),
        options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
    )

    // 2. Ambient radial glow behind header & top of device
    let primaryGlowHex: UInt32 = warmGlow ? 0xF3C969 : 0x4CC2A8
    let secondaryGlowHex: UInt32 = warmGlow ? 0x4CC2A8 : 0xF3C969
    ctx.drawRadialGradient(
        makeGradient([(primaryGlowHex, warmGlow ? 0.20 : 0.24, 0.0), (0x0F1E28, 0.0, 1.0)]),
        startCenter: CGPoint(x: w * 0.5, y: h * 0.14),
        startRadius: 0,
        endCenter: CGPoint(x: w * 0.5, y: h * 0.14),
        endRadius: w * 0.72,
        options: []
    )
    ctx.drawRadialGradient(
        makeGradient([(secondaryGlowHex, 0.14, 0.0), (0x0A151D, 0.0, 1.0)]),
        startCenter: CGPoint(x: w * (warmGlow ? 0.18 : 0.82), y: h * 0.62),
        startRadius: 0,
        endCenter: CGPoint(x: w * (warmGlow ? 0.18 : 0.82), y: h * 0.62),
        endRadius: w * 0.55,
        options: []
    )

    // 3. Subtle dot grid texture across upper backdrop
    ctx.saveGState()
    ctx.setFillColor(rgba(0x6EE2C8, 0.055))
    let step: CGFloat = spec.id == "iphone-6.9" ? 48 : 56
    var gy: CGFloat = 36
    while gy < h {
        var gx: CGFloat = 36
        while gx < w {
            ctx.fillEllipse(in: CGRect(x: gx - 1.5, y: gy - 1.5, width: 3.0, height: 3.0))
            gx += step
        }
        gy += step
    }
    ctx.restoreGState()

    // 4. Typography via AppKit NSGraphicsContext (flipped top-left)
    let nsCtx = NSGraphicsContext(cgContext: ctx, flipped: true)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = nsCtx

    // Badge pill with 4-pointed golden Heliograph star
    let badgeFont = NSFont.systemFont(ofSize: CGFloat(spec.badgeFontSize), weight: .semibold)
    let badgeAttrs: [NSAttributedString.Key: Any] = [
        .font: badgeFont,
        .foregroundColor: nscolor(warmGlow ? 0xF3C969 : 0x6EE2C8),
        .kern: 1.6,
    ]
    let badgeAttrStr = NSAttributedString(string: badge, attributes: badgeAttrs)
    let badgeTextSize = badgeAttrStr.size()
    let starSpace: CGFloat = CGFloat(spec.badgeFontSize) * 1.15
    let pillPadH: CGFloat = 30
    let pillW = badgeTextSize.width + starSpace + pillPadH * 2
    let pillH = CGFloat(spec.badgeH)
    let pillX = (w - pillW) / 2.0
    let pillY = CGFloat(spec.badgeY)
    let pillRect = CGRect(x: pillX, y: pillY, width: pillW, height: pillH)

    ctx.saveGState()
    ctx.addPath(roundedRectPath(pillRect, radius: pillH / 2.0))
    ctx.setFillColor(rgba(0x11202B, 0.92))
    ctx.fillPath()
    ctx.addPath(roundedRectPath(pillRect, radius: pillH / 2.0))
    ctx.setStrokeColor(rgba(warmGlow ? 0xF3C969 : 0x6EE2C8, 0.45))
    ctx.setLineWidth(2.0)
    ctx.strokePath()
    // 4-pointed star
    ctx.addPath(flashPath(cx: pillX + pillPadH + CGFloat(spec.badgeFontSize) * 0.35, cy: pillY + pillH / 2.0, radius: CGFloat(spec.badgeFontSize) * 0.42))
    ctx.setFillColor(rgba(0xF3C969))
    ctx.fillPath()
    ctx.restoreGState()

    badgeAttrStr.draw(at: CGPoint(x: pillX + pillPadH + starSpace, y: pillY + (pillH - badgeTextSize.height) / 2.0))

    // Headline (centered, crisp bold)
    let titleStyle = NSMutableParagraphStyle()
    titleStyle.alignment = .center
    titleStyle.lineBreakMode = .byWordWrapping
    let titleFont = NSFont.systemFont(ofSize: CGFloat(spec.titleFontSize), weight: .bold)
    let titleAttrs: [NSAttributedString.Key: Any] = [
        .font: titleFont,
        .foregroundColor: nscolor(0xF2F5F7),
        .paragraphStyle: titleStyle,
    ]
    let titleStr = NSAttributedString(string: title, attributes: titleAttrs)
    let titleRect = CGRect(x: (w - CGFloat(spec.textMaxW)) / 2.0, y: CGFloat(spec.titleY), width: CGFloat(spec.textMaxW), height: CGFloat(spec.titleH))
    titleStr.draw(with: titleRect, options: [.usesLineFragmentOrigin, .usesFontLeading])

    // Subtitle (centered, soft contrast)
    let subStyle = NSMutableParagraphStyle()
    subStyle.alignment = .center
    subStyle.lineSpacing = 8
    subStyle.lineBreakMode = .byWordWrapping
    let subFont = NSFont.systemFont(ofSize: CGFloat(spec.subtitleFontSize), weight: .regular)
    let subAttrs: [NSAttributedString.Key: Any] = [
        .font: subFont,
        .foregroundColor: nscolor(0xAAB7C4),
        .paragraphStyle: subStyle,
    ]
    let subStr = NSAttributedString(string: subtitle, attributes: subAttrs)
    let subRect = CGRect(x: (w - CGFloat(spec.textMaxW)) / 2.0, y: CGFloat(spec.subtitleY), width: CGFloat(spec.textMaxW), height: CGFloat(spec.subtitleH))
    subStr.draw(with: subRect, options: [.usesLineFragmentOrigin, .usesFontLeading])

    NSGraphicsContext.restoreGraphicsState()

    // 5. Device Hardware Frame + Real Screenshot
    let fw = CGFloat(spec.frameW)
    let fh = CGFloat(spec.frameH)
    let fx = (w - fw) / 2.0
    let fy = CGFloat(spec.frameY)
    let bezel = CGFloat(spec.bezel)
    let outerRect = CGRect(x: fx, y: fy, width: fw, height: fh)
    let screenRect = outerRect.insetBy(dx: bezel, dy: bezel)

    // Soft drop shadow beneath hardware frame
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: 28), blur: 64, color: rgba(0x000000, 0.65))
    ctx.addPath(roundedRectPath(outerRect, radius: CGFloat(spec.outerRadius)))
    ctx.setFillColor(rgba(0x0B1016))
    ctx.fillPath()
    ctx.restoreGState()

    // Titanium bezel metallic gradient fill
    ctx.saveGState()
    ctx.addPath(roundedRectPath(outerRect, radius: CGFloat(spec.outerRadius)))
    ctx.clip()
    ctx.drawLinearGradient(
        makeGradient([
            (0x4E5C68, 1.0, 0.0),
            (0x1E262E, 1.0, 0.25),
            (0x141A20, 1.0, 0.65),
            (0x36434E, 1.0, 1.0),
        ]),
        start: CGPoint(x: fx, y: fy),
        end: CGPoint(x: fx + fw, y: fy + fh),
        options: []
    )
    ctx.restoreGState()

    // Subtle specular outer rim stroke
    ctx.saveGState()
    ctx.addPath(roundedRectPath(outerRect.insetBy(dx: 1.5, dy: 1.5), radius: CGFloat(spec.outerRadius) - 1.5))
    ctx.setStrokeColor(rgba(0x9FB4C4, 0.35))
    ctx.setLineWidth(3.0)
    ctx.strokePath()
    ctx.restoreGState()

    // Inner black glass surround
    ctx.saveGState()
    ctx.addPath(roundedRectPath(screenRect.insetBy(dx: -4, dy: -4), radius: CGFloat(spec.screenRadius) + 4))
    ctx.setFillColor(rgba(0x05070A))
    ctx.fillPath()
    ctx.restoreGState()

    // Clip and draw real captured screenshot (aspect-fill centered, unflipped upright!)
    let screenshot = loadCGImage(at: screenshotURL)
    let srcAspect = CGFloat(screenshot.width) / CGFloat(screenshot.height)
    let dstAspect = screenRect.width / screenRect.height
    var drawRect = CGRect(x: 0, y: 0, width: screenRect.width, height: screenRect.height)
    if abs(srcAspect - dstAspect) > 0.005 {
        if srcAspect > dstAspect {
            let scaledW = screenRect.height * srcAspect
            drawRect = CGRect(x: (screenRect.width - scaledW) / 2.0, y: 0, width: scaledW, height: screenRect.height)
        } else {
            let scaledH = screenRect.width / srcAspect
            drawRect = CGRect(x: 0, y: (screenRect.height - scaledH) / 2.0, width: screenRect.width, height: scaledH)
        }
    }
    ctx.saveGState()
    ctx.addPath(roundedRectPath(screenRect, radius: CGFloat(spec.screenRadius)))
    ctx.clip()
    ctx.translateBy(x: screenRect.minX, y: screenRect.maxY)
    ctx.scaleBy(x: 1, y: -1)
    ctx.draw(screenshot, in: drawRect)
    ctx.restoreGState()

    // Inner screen glass hairline
    ctx.saveGState()
    ctx.addPath(roundedRectPath(screenRect, radius: CGFloat(spec.screenRadius)))
    ctx.setStrokeColor(rgba(0xFFFFFF, 0.12))
    ctx.setLineWidth(2.0)
    ctx.strokePath()
    ctx.restoreGState()

    return ctx.makeImage()!
}

// --- Entry Point -----------------------------------------------------------

guard CommandLine.arguments.count >= 3 else {
    fputs("Usage: make-appstore-previews.swift <raw-input-dir> <output-root-dir>\n", stderr)
    exit(2)
}

let rawRoot = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
let outRoot = URL(fileURLWithPath: CommandLine.arguments[2], isDirectory: true)
var totalGenerated = 0

func resolveSource(rawRoot: URL, outRoot: URL, spec: DeviceSpec, locale: String, prefix: String, slug: String) -> URL? {
    var candidates: [URL] = [
        rawRoot.appendingPathComponent(spec.id, isDirectory: true).appendingPathComponent("\(prefix).png"),
        outRoot.appendingPathComponent("raw/\(locale)/\(spec.id)/\(slug).png"),
    ]
    if let fallback = spec.fallbackSourceId {
        candidates.append(rawRoot.appendingPathComponent(fallback, isDirectory: true).appendingPathComponent("\(prefix).png"))
        candidates.append(outRoot.appendingPathComponent("raw/\(locale)/\(fallback)/\(slug).png"))
    }
    return candidates.first { FileManager.default.fileExists(atPath: $0.path) }
}

for spec in devices {
    var generatedForDevice = 0
    for slide in slides {
        for (locale, prefix) in [("zh-Hans", slide.zhPrefix), ("en-US", slide.enPrefix)] {
            guard let srcURL = resolveSource(rawRoot: rawRoot, outRoot: outRoot, spec: spec, locale: locale, prefix: prefix, slug: slide.slug) else {
                fputs("WARNING: missing source for \(spec.id) \(locale) \(slide.slug)\n", stderr)
                continue
            }
            let rawDst = outRoot.appendingPathComponent("raw/\(locale)/\(spec.id)/\(slide.slug).png")
            if rawDst.standardizedFileURL != srcURL.standardizedFileURL {
                saveRawOpaque(from: srcURL, to: rawDst, spec: spec)
            }

            let poster = renderPoster(
                screenshotURL: srcURL,
                spec: spec,
                badge: locale == "zh-Hans" ? slide.zhBadge : slide.enBadge,
                title: locale == "zh-Hans" ? slide.zhTitle : slide.enTitle,
                subtitle: locale == "zh-Hans" ? slide.zhSubtitle : slide.enSubtitle,
                warmGlow: slide.warmGlow
            )
            let previewDst = outRoot.appendingPathComponent("previews/\(locale)/\(spec.id)/\(slide.slug).png")
            saveOpaquePNG(poster, to: previewDst)
            totalGenerated += 1
            generatedForDevice += 1
        }
    }
    print("  \(spec.id) (\(spec.canvasW)x\(spec.canvasH)): \(generatedForDevice) posters")
}

print("Generated \(totalGenerated) App Store marketing preview posters and matching opaque raw screenshots in \(outRoot.path)")

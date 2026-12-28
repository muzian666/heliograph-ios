#!/usr/bin/env swift
// Generates the static launch logo PNGs and the four looping animated GIF
// demonstrations shown in Heliograph's first-run onboarding guide.
//
//   swift tools/make-onboarding-media.swift
//
// Uses only system frameworks (CoreGraphics, CoreText, ImageIO) and matches
// Heliograph's dark teal (#4CC2A8 / #6EE2C8) and gold (#F3C969) visual theme.
import CoreGraphics
import CoreText
import Foundation
import ImageIO
import UniformTypeIdentifiers

let colorSpace = CGColorSpaceCreateDeviceRGB()

// --- Color & Drawing Helpers ------------------------------------------------

func rgba(_ hex: UInt32, _ alpha: Double = 1.0) -> CGColor {
    CGColor(
        red: Double((hex >> 16) & 0xFF) / 255.0,
        green: Double((hex >> 8) & 0xFF) / 255.0,
        blue: Double(hex & 0xFF) / 255.0,
        alpha: alpha
    )
}

func makeGradient(_ stops: [(UInt32, Double, Double)]) -> CGGradient {
    let colors = stops.map { rgba($0.0, $0.1) } as CFArray
    let locations = stops.map { CGFloat($0.2) }
    return CGGradient(colorsSpace: colorSpace, colors: colors, locations: locations)!
}

func roundedRect(_ x: Double, _ y: Double, _ w: Double, _ h: Double, _ r: Double) -> CGPath {
    let radius = min(r, min(w, h) / 2.0)
    return CGPath(
        roundedRect: CGRect(x: x, y: y, width: w, height: h),
        cornerWidth: radius,
        cornerHeight: radius,
        transform: nil
    )
}

func circlePath(_ cx: Double, _ cy: Double, _ r: Double) -> CGPath {
    CGPath(ellipseIn: CGRect(x: cx - r, y: cy - r, width: r * 2, height: r * 2), transform: nil)
}

func flashPath(cx: Double, cy: Double, radius: Double, pinch: Double = 0.082) -> CGPath {
    let p = CGMutablePath()
    let c = radius * pinch
    p.move(to: CGPoint(x: cx, y: cy - radius))
    p.addQuadCurve(to: CGPoint(x: cx + radius, y: cy), control: CGPoint(x: cx + c, y: cy - c))
    p.addQuadCurve(to: CGPoint(x: cx, y: cy + radius), control: CGPoint(x: cx + c, y: cy + c))
    p.addQuadCurve(to: CGPoint(x: cx - radius, y: cy), control: CGPoint(x: cx - c, y: cy + c))
    p.addQuadCurve(to: CGPoint(x: cx, y: cy - radius), control: CGPoint(x: cx - c, y: cy - c))
    p.closeSubpath()
    return p
}

func paintLinear(
    _ ctx: CGContext,
    _ path: CGPath,
    _ stops: [(UInt32, Double, Double)],
    stroke: Double? = nil,
    lineCap: CGLineCap = .butt,
    lineJoin: CGLineJoin = .miter
) {
    ctx.saveGState()
    ctx.addPath(path)
    if let stroke {
        ctx.setLineWidth(CGFloat(stroke))
        ctx.setLineCap(lineCap)
        ctx.setLineJoin(lineJoin)
        ctx.replacePathWithStrokedPath()
    }
    let box = ctx.path?.boundingBox ?? .zero
    ctx.clip()
    ctx.drawLinearGradient(
        makeGradient(stops),
        start: CGPoint(x: box.minX, y: box.minY),
        end: CGPoint(x: box.maxX, y: box.maxY),
        options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
    )
    ctx.restoreGState()
}

func fillSolid(_ ctx: CGContext, _ path: CGPath, _ color: CGColor) {
    ctx.saveGState()
    ctx.addPath(path)
    ctx.setFillColor(color)
    ctx.fillPath()
    ctx.restoreGState()
}

func strokeSolid(
    _ ctx: CGContext,
    _ path: CGPath,
    _ color: CGColor,
    width: Double,
    cap: CGLineCap = .round,
    join: CGLineJoin = .round,
    dash: [CGFloat] = []
) {
    ctx.saveGState()
    ctx.addPath(path)
    ctx.setStrokeColor(color)
    ctx.setLineWidth(CGFloat(width))
    ctx.setLineCap(cap)
    ctx.setLineJoin(join)
    if !dash.isEmpty {
        ctx.setLineDash(phase: 0, lengths: dash)
    }
    ctx.strokePath()
    ctx.restoreGState()
}

/// Draws text in a y-down CoreGraphics context (flips locally so glyphs render upright).
func drawText(
    _ ctx: CGContext,
    _ text: String,
    centerX: Double,
    centerY: Double,
    fontName: String = "Menlo-Bold",
    size: Double,
    color: CGColor,
    tracking: Double = 0
) {
    let font = CTFontCreateWithName(fontName as CFString, CGFloat(size), nil)
    var attrs: [NSAttributedString.Key: Any] = [
        NSAttributedString.Key(kCTFontAttributeName as String): font,
        NSAttributedString.Key(kCTForegroundColorAttributeName as String): color,
    ]
    if tracking != 0 {
        attrs[NSAttributedString.Key(kCTKernAttributeName as String)] = CGFloat(tracking)
    }
    let attrString = NSAttributedString(string: text, attributes: attrs)
    let line = CTLineCreateWithAttributedString(attrString)
    var ascent: CGFloat = 0
    var descent: CGFloat = 0
    var leading: CGFloat = 0
    let width = CTLineGetTypographicBounds(line, &ascent, &descent, &leading)

    ctx.saveGState()
    ctx.translateBy(x: CGFloat(centerX), y: CGFloat(centerY))
    ctx.scaleBy(x: 1, y: -1)
    ctx.textMatrix = .identity
    // Baseline positioned so visual cap-height center aligns with centerY
    let baselineY = -(ascent - descent) / 2.0 + 0.5
    ctx.textPosition = CGPoint(x: -width / 2.0, y: baselineY)
    CTLineDraw(line, ctx)
    ctx.restoreGState()
}

func makeContext(width: Int, height: Int, opaque: Bool) -> CGContext {
    let alpha: CGImageAlphaInfo = opaque ? .noneSkipLast : .premultipliedLast
    let ctx = CGContext(
        data: nil,
        width: width,
        height: height,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: colorSpace,
        bitmapInfo: alpha.rawValue
    )!
    ctx.setAllowsAntialiasing(true)
    ctx.setShouldAntialias(true)
    ctx.translateBy(x: 0, y: CGFloat(height))
    ctx.scaleBy(x: 1, y: -1)
    return ctx
}

func savePNG(_ image: CGImage, to url: URL) {
    try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(dest, image, nil)
    guard CGImageDestinationFinalize(dest) else {
        fatalError("Failed to write PNG: \(url.path)")
    }
    print("wrote \(url.path)")
}

func saveGIF(_ frames: [CGImage], delay: Double, to url: URL) {
    try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    let dest = CGImageDestinationCreateWithURL(
        url as CFURL,
        UTType.gif.identifier as CFString,
        frames.count,
        nil
    )!
    let fileProps: [String: Any] = [
        kCGImagePropertyGIFDictionary as String: [
            kCGImagePropertyGIFLoopCount as String: 0,
        ]
    ]
    CGImageDestinationSetProperties(dest, fileProps as CFDictionary)
    let frameProps: [String: Any] = [
        kCGImagePropertyGIFDictionary as String: [
            kCGImagePropertyGIFDelayTime as String: delay,
            kCGImagePropertyGIFUnclampedDelayTime as String: delay,
        ]
    ]
    for frame in frames {
        CGImageDestinationAddImage(dest, frame, frameProps as CFDictionary)
    }
    guard CGImageDestinationFinalize(dest) else {
        fatalError("Failed to write GIF: \(url.path)")
    }
    let bytes = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int) ?? 0
    print("wrote \(url.path) (\(frames.count) frames, \(bytes / 1024) KB)")
}

func easeInOut(_ t: Double) -> Double {
    let x = max(0, min(1, t))
    return x < 0.5 ? 2 * x * x : 1 - pow(-2 * x + 2, 2) / 2
}

func easeOutCubic(_ t: Double) -> Double {
    let x = max(0, min(1, t))
    return 1 - pow(1 - x, 3)
}

func lerp(_ a: Double, _ b: Double, _ t: Double) -> Double {
    a + (b - a) * t
}

func quadBezier(p0: CGPoint, p1: CGPoint, p2: CGPoint, t: Double) -> CGPoint {
    let u = 1.0 - t
    let x = u * u * Double(p0.x) + 2 * u * t * Double(p1.x) + t * t * Double(p2.x)
    let y = u * u * Double(p0.y) + 2 * u * t * Double(p1.y) + t * t * Double(p2.y)
    return CGPoint(x: x, y: y)
}

// --- Part A: Launch Logo PNGs (1x, 2x, 3x) ---------------------------------

func renderLaunchLogo(size: Int) -> CGImage {
    let ctx = makeContext(width: size, height: size, opaque: false)
    let unit = Double(size) / 64.0
    ctx.scaleBy(x: CGFloat(unit), y: CGFloat(unit))

    let tileStops: [(UInt32, Double, Double)] = [(0x0B141C, 1, 0), (0x11222B, 1, 0.52), (0x0C1821, 1, 1)]
    let tealStops: [(UInt32, Double, Double)] = [(0x6EE2C8, 1, 0), (0x3EB49B, 1, 1)]
    let sunStops: [(UInt32, Double, Double)] = [(0xFFF3C4, 1, 0), (0xF3C969, 1, 0.5), (0xDFA233, 1, 1)]
    let rimStops: [(UInt32, Double, Double)] = [(0x6EE2C8, 0.45, 0), (0x6EE2C8, 0.14, 0.5), (0xF3C969, 0.32, 1)]

    // Rounded dark tile matching BrandArt in Theme.swift
    paintLinear(ctx, roundedRect(0, 0, 64, 64, 14), tileStops)

    // Soft radial glow
    ctx.drawRadialGradient(
        makeGradient([(0xF3C969, 0.34, 0), (0x4CC2A8, 0.16, 0.48), (0x4CC2A8, 0, 1)]),
        startCenter: CGPoint(x: 32, y: 32), startRadius: 0,
        endCenter: CGPoint(x: 32, y: 32), endRadius: 23.04,
        options: []
    )

    // Subtle rim border
    paintLinear(ctx, roundedRect(2.75, 2.75, 58.5, 58.5, 13.25), rimStops, stroke: 1.5)

    // Three finder corners
    for (x, y) in [(10.0, 10.0), (40.0, 10.0), (10.0, 40.0)] {
        paintLinear(ctx, roundedRect(x, y, 14, 14, 3), tealStops, stroke: 2.5)
        paintLinear(ctx, roundedRect(x + 4.5, y + 4.5, 5, 5, 1.2), tealStops)
    }

    // Bottom-right data pips
    for (x, y, op) in [(40.0, 40.0, 0.65), (48.5, 40.0, 0.9), (40.0, 48.5, 0.9), (48.5, 48.5, 1.0)] {
        ctx.saveGState()
        ctx.setAlpha(CGFloat(op))
        paintLinear(ctx, roundedRect(x, y, 5.5, 5.5, 1.4), tealStops)
        ctx.restoreGState()
    }

    // Four-pointed golden flash
    paintLinear(ctx, flashPath(cx: 32, cy: 32, radius: 19.5, pinch: 0.082), sunStops)
    fillSolid(ctx, circlePath(32, 32, 4.1), rgba(0xFFF9E6))
    fillSolid(ctx, circlePath(32, 32, 1.9), rgba(0xFFFFFF))

    return ctx.makeImage()!
}

// --- Shared Onboarding Stage Backdrop & QR Helper --------------------------

let stageW = 640
let stageH = 440

func drawStageBackdrop(_ ctx: CGContext, glowCenter: CGPoint = CGPoint(x: 320, y: 205), glowHex: UInt32 = 0x4CC2A8, glowAlpha: Double = 0.16) {
    let bg = CGRect(x: 0, y: 0, width: stageW, height: stageH)
    paintLinear(ctx, CGPath(rect: bg, transform: nil), [
        (0x0B141C, 1, 0),
        (0x101E28, 1, 0.55),
        (0x0C151D, 1, 1),
    ])

    // Subtle radial ambient glow
    ctx.drawRadialGradient(
        makeGradient([(glowHex, glowAlpha, 0), (0xF3C969, glowAlpha * 0.35, 0.48), (0x0B141C, 0, 1)]),
        startCenter: glowCenter, startRadius: 0,
        endCenter: glowCenter, endRadius: 270,
        options: []
    )

    // Subtle dot grid texture
    ctx.saveGState()
    ctx.setFillColor(rgba(0x6EE2C8, 0.065))
    var y = 24.0
    while y < Double(stageH) {
        var x = 24.0
        while x < Double(stageW) {
            ctx.fillEllipse(in: CGRect(x: x - 1.0, y: y - 1.0, width: 2.0, height: 2.0))
            x += 32.0
        }
        y += 32.0
    }
    ctx.restoreGState()
}

/// Deterministic QR-like matrix with real 7×7 finder corners and changing data modules per `seed`.
func drawQRCard(_ ctx: CGContext, x: Double, y: Double, side: Double, seed: Int, accentTint: UInt32 = 0x0B141C) {
    let pad = side * 0.09
    let radius = side * 0.09
    // Crisp white plate
    fillSolid(ctx, roundedRect(x, y, side, side, radius), rgba(0xF6F8F7))
    strokeSolid(ctx, roundedRect(x, y, side, side, radius), rgba(0x6EE2C8, 0.25), width: 1.5)

    let modules = 19
    let inner = side - pad * 2
    let cell = inner / Double(modules)
    let ox = x + pad
    let oy = y + pad

    func drawFinder(gx: Int, gy: Int) {
        let fx = ox + Double(gx) * cell
        let fy = oy + Double(gy) * cell
        fillSolid(ctx, roundedRect(fx, fy, cell * 7, cell * 7, cell * 0.9), rgba(accentTint))
        fillSolid(ctx, roundedRect(fx + cell, fy + cell, cell * 5, cell * 5, cell * 0.45), rgba(0xF6F8F7))
        fillSolid(ctx, roundedRect(fx + cell * 2, fy + cell * 2, cell * 3, cell * 3, cell * 0.4), rgba(accentTint))
    }

    drawFinder(gx: 0, gy: 0)
    drawFinder(gx: modules - 7, gy: 0)
    drawFinder(gx: 0, gy: modules - 7)

    // Data modules with deterministic hash per seed
    let gap = cell * 0.08
    for row in 0..<modules {
        for col in 0..<modules {
            let inTL = row < 8 && col < 8
            let inTR = row < 8 && col >= modules - 8
            let inBL = row >= modules - 8 && col < 8
            if inTL || inTR || inBL { continue }

            // Timing pattern
            if row == 6 && col % 2 == 0 {
                fillSolid(ctx, roundedRect(ox + Double(col) * cell + gap, oy + Double(row) * cell + gap, cell - gap * 2, cell - gap * 2, cell * 0.16), rgba(accentTint))
                continue
            }
            if col == 6 && row % 2 == 0 {
                fillSolid(ctx, roundedRect(ox + Double(col) * cell + gap, oy + Double(row) * cell + gap, cell - gap * 2, cell - gap * 2, cell * 0.16), rgba(accentTint))
                continue
            }

            let h = ((row * 31 + col * 17 + seed * 53) ^ (row * 13 + seed * 29 + col * 7)) & 0xFF
            if h % 11 < 6 {
                let isHighlight = (h % 23 == 0)
                let color = isHighlight ? rgba(0x0F6B5C) : rgba(accentTint)
                fillSolid(
                    ctx,
                    roundedRect(
                        ox + Double(col) * cell + gap,
                        oy + Double(row) * cell + gap,
                        cell - gap * 2,
                        cell - gap * 2,
                        cell * 0.18
                    ),
                    color
                )
            }
        }
    }
}

func drawViewfinderBrackets(_ ctx: CGContext, x: Double, y: Double, w: Double, h: Double, arm: Double, r: Double, color: CGColor, lineWidth: Double) {
    let p = CGMutablePath()
    // Top-left
    p.move(to: CGPoint(x: x, y: y + arm))
    p.addLine(to: CGPoint(x: x, y: y + r))
    p.addArc(tangent1End: CGPoint(x: x, y: y), tangent2End: CGPoint(x: x + r, y: y), radius: CGFloat(r))
    p.addLine(to: CGPoint(x: x + arm, y: y))
    // Top-right
    p.move(to: CGPoint(x: x + w - arm, y: y))
    p.addLine(to: CGPoint(x: x + w - r, y: y))
    p.addArc(tangent1End: CGPoint(x: x + w, y: y), tangent2End: CGPoint(x: x + w, y: y + r), radius: CGFloat(r))
    p.addLine(to: CGPoint(x: x + w, y: y + arm))
    // Bottom-right
    p.move(to: CGPoint(x: x + w, y: y + h - arm))
    p.addLine(to: CGPoint(x: x + w, y: y + h - r))
    p.addArc(tangent1End: CGPoint(x: x + w, y: y + h), tangent2End: CGPoint(x: x + w - r, y: y + h), radius: CGFloat(r))
    p.addLine(to: CGPoint(x: x + w - arm, y: y + h))
    // Bottom-left
    p.move(to: CGPoint(x: x + arm, y: y + h))
    p.addLine(to: CGPoint(x: x + r, y: y + h))
    p.addArc(tangent1End: CGPoint(x: x, y: y + h), tangent2End: CGPoint(x: x, y: y + h - r), radius: CGFloat(r))
    p.addLine(to: CGPoint(x: x, y: y + h - arm))

    strokeSolid(ctx, p, color, width: lineWidth, cap: .round, join: .round)
}

func drawCheckmark(_ ctx: CGContext, cx: Double, cy: Double, size: Double, color: CGColor, width: Double) {
    let p = CGMutablePath()
    p.move(to: CGPoint(x: cx - size * 0.45, y: cy + size * 0.04))
    p.addLine(to: CGPoint(x: cx - size * 0.12, y: cy + size * 0.36))
    p.addLine(to: CGPoint(x: cx + size * 0.48, y: cy - size * 0.32))
    strokeSolid(ctx, p, color, width: width, cap: .round, join: .round)
}

// --- GIF 1: Air-Gapped Optical Bridge (24 frames) --------------------------

func renderBridgeGIF() -> [CGImage] {
    let count = 24
    return (0..<count).map { i in
        let t = Double(i) / Double(count)
        let ctx = makeContext(width: stageW, height: stageH, opaque: true)
        drawStageBackdrop(ctx, glowCenter: CGPoint(x: 320, y: 210), glowHex: 0x4CC2A8, glowAlpha: 0.16)

        // Subtle dashed air-gap vertical divider
        let divider = CGMutablePath()
        divider.move(to: CGPoint(x: 320, y: 66))
        divider.addLine(to: CGPoint(x: 320, y: 374))
        strokeSolid(ctx, divider, rgba(0xF3C969, 0.22), width: 1.5, dash: [6, 7])

        // Top-center label pill
        fillSolid(ctx, roundedRect(242, 42, 156, 30, 15), rgba(0x16242E))
        strokeSolid(ctx, roundedRect(242, 42, 156, 30, 15), rgba(0x6EE2C8, 0.35), width: 1.2)
        drawText(ctx, "AIR GAP · 0 NET", centerX: 320, centerY: 57, size: 11.5, color: rgba(0x6EE2C8), tracking: 0.8)

        // --- Left: Desktop Monitor with Cycling QR ---
        let monX = 54.0, monY = 114.0, monW = 196.0, monH = 178.0
        // Monitor stand
        fillSolid(ctx, roundedRect(136, monY + monH, 32, 22, 4), rgba(0x213240))
        fillSolid(ctx, roundedRect(102, monY + monH + 20, 100, 10, 5), rgba(0x2B4152))
        // Monitor frame
        fillSolid(ctx, roundedRect(monX, monY, monW, monH, 16), rgba(0x15202B))
        strokeSolid(ctx, roundedRect(monX, monY, monW, monH, 16), rgba(0x4CC2A8, 0.45), width: 2.0)

        let qrSeed = i / 8 // 0, 1, 2
        drawQRCard(ctx, x: monX + 34, y: monY + 14, side: 128, seed: qrSeed + 10)

        // 3-dot frame counter below QR
        for d in 0..<3 {
            let active = d == qrSeed
            fillSolid(
                ctx,
                roundedRect(monX + 76 + Double(d) * 16 - (active ? 3 : 0), monY + 154, active ? 12 : 6, 6, 3),
                active ? rgba(0xF3C969) : rgba(0x4CC2A8, 0.35)
            )
        }
        drawText(ctx, "SENDER", centerX: monX + monW / 2.0, centerY: 356, size: 12.5, color: rgba(0x9AA6B4), tracking: 1.4)

        // --- Center: Curved Light Path + Crossed Wi-Fi Badge ---
        let startPt = CGPoint(x: 256, y: 192)
        let ctrlPt = CGPoint(x: 320, y: 124)
        let endPt = CGPoint(x: 422, y: 204)

        let arc = CGMutablePath()
        arc.move(to: startPt)
        arc.addQuadCurve(to: endPt, control: ctrlPt)
        strokeSolid(ctx, arc, rgba(0x6EE2C8, 0.22), width: 2.2, dash: [5, 7])

        // Animated 4-pointed light pulses along trajectory
        for p in 0..<3 {
            let ptT = fmod(t + Double(p) * 0.33, 1.0)
            let pos = quadBezier(p0: startPt, p1: ctrlPt, p2: endPt, t: ptT)
            let alpha = sin(ptT * .pi)
            if alpha > 0.05 {
                // Soft trailing glow
                ctx.drawRadialGradient(
                    makeGradient([(0xF3C969, 0.55 * alpha, 0), (0x4CC2A8, 0.22 * alpha, 0.5), (0x4CC2A8, 0, 1)]),
                    startCenter: pos, startRadius: 0,
                    endCenter: pos, endRadius: 22,
                    options: []
                )
                let size = 7.0 + 4.5 * alpha
                fillSolid(ctx, flashPath(cx: Double(pos.x), cy: Double(pos.y), radius: size), rgba(0xFFF3C4, alpha))
            }
        }

        // Crossed-out Wi-Fi air-gap emblem
        let wx = 320.0, wy = 266.0
        fillSolid(ctx, circlePath(wx, wy, 28), rgba(0x161E26))
        strokeSolid(ctx, circlePath(wx, wy, 28), rgba(0xFF8F86, 0.55), width: 1.8)
        for r in [9.0, 15.0] {
            let wifiArc = CGMutablePath()
            wifiArc.addArc(center: CGPoint(x: wx, y: wy + 7), radius: CGFloat(r), startAngle: -.pi * 0.78, endAngle: -.pi * 0.22, clockwise: false)
            strokeSolid(ctx, wifiArc, rgba(0x9AA6B4, 0.9), width: 2.2, cap: .round)
        }
        fillSolid(ctx, circlePath(wx, wy + 7, 2.3), rgba(0x9AA6B4))
        // Diagonal coral slash
        let slash = CGMutablePath()
        slash.move(to: CGPoint(x: wx - 16, y: wy - 14))
        slash.addLine(to: CGPoint(x: wx + 16, y: wy + 14))
        strokeSolid(ctx, slash, rgba(0xFF8F86), width: 2.8, cap: .round)

        // --- Right: iPhone Receiver Frame ---
        let phX = 432.0, phY = 98.0, phW = 148.0, phH = 232.0
        fillSolid(ctx, roundedRect(phX, phY, phW, phH, 26), rgba(0x15202B))
        strokeSolid(ctx, roundedRect(phX, phY, phW, phH, 26), rgba(0x4CC2A8, 0.55), width: 2.2)
        // Dynamic Island notch
        fillSolid(ctx, roundedRect(phX + 50, phY + 12, 48, 12, 6), rgba(0x090F15))
        // Screen area
        fillSolid(ctx, roundedRect(phX + 12, phY + 34, phW - 24, phH - 52, 14), rgba(0x0D171F))

        let completed = i >= 18
        let vfX = phX + 26, vfY = phY + 56, vfS = 96.0
        drawViewfinderBrackets(
            ctx, x: vfX, y: vfY, w: vfS, h: vfS, arm: 20, r: 8,
            color: completed ? rgba(0xF3C969) : rgba(0x6EE2C8),
            lineWidth: 2.8
        )

        if completed {
            let pop = easeOutCubic(Double(i - 18) / 4.0)
            let cr = 24.0 + 3.0 * pop
            ctx.drawRadialGradient(
                makeGradient([(0xF3C969, 0.45 * pop, 0), (0x4CC2A8, 0.15 * pop, 0.6), (0x0D171F, 0, 1)]),
                startCenter: CGPoint(x: vfX + vfS / 2, y: vfY + vfS / 2), startRadius: 0,
                endCenter: CGPoint(x: vfX + vfS / 2, y: vfY + vfS / 2), endRadius: 46,
                options: []
            )
            fillSolid(ctx, circlePath(vfX + vfS / 2, vfY + vfS / 2, cr), rgba(0x16362F))
            strokeSolid(ctx, circlePath(vfX + vfS / 2, vfY + vfS / 2, cr), rgba(0xF3C969), width: 2.5)
            drawCheckmark(ctx, cx: vfX + vfS / 2, cy: vfY + vfS / 2, size: 22, color: rgba(0xF3C969), width: 3.2)
        } else {
            // Subtle preview mini-QR inside viewfinder
            ctx.saveGState()
            ctx.setAlpha(0.75)
            drawQRCard(ctx, x: vfX + 12, y: vfY + 12, side: vfS - 24, seed: qrSeed + 10)
            ctx.restoreGState()
            // Horizontal scan beam
            let beamY = vfY + 10 + (vfS - 20) * (0.5 + 0.5 * sin(t * .pi * 6))
            let beam = CGMutablePath()
            beam.move(to: CGPoint(x: vfX + 6, y: beamY))
            beam.addLine(to: CGPoint(x: vfX + vfS - 6, y: beamY))
            strokeSolid(ctx, beam, rgba(0xF3C969, 0.9), width: 2.4, cap: .round)
        }

        // 3-segment progress bar inside phone
        let filledSegments = completed ? 3 : min(3, (i / 6) + 1)
        let segW = 28.0, segGap = 6.0
        let segStart = phX + (phW - (segW * 3 + segGap * 2)) / 2.0
        for s in 0..<3 {
            let sx = segStart + Double(s) * (segW + segGap)
            let isLit = s < filledSegments
            fillSolid(
                ctx,
                roundedRect(sx, phY + 178, segW, 8, 4),
                completed ? rgba(0xF3C969) : (isLit ? rgba(0x4CC2A8) : rgba(0x223340))
            )
        }
        drawText(ctx, completed ? "RECEIVED" : "\(filledSegments) / 3", centerX: phX + phW / 2.0, centerY: phY + 201, size: 11, color: completed ? rgba(0xF3C969) : rgba(0x6EE2C8), tracking: 0.6)
        drawText(ctx, "RECEIVER", centerX: phX + phW / 2.0, centerY: 356, size: 12.5, color: rgba(0x9AA6B4), tracking: 1.4)

        return ctx.makeImage()!
    }
}

// --- GIF 2: Multi-Frame Cycling QR & Out-of-Order Scan (24 frames) ---------

func renderScanGIF() -> [CGImage] {
    let count = 24
    // Out-of-order capture sequence: #3 -> #1 -> #4 -> #2
    let captureOrder = [2, 0, 3, 1]
    return (0..<count).map { i in
        let t = Double(i) / Double(count)
        let merged = i >= 19
        let ctx = makeContext(width: stageW, height: stageH, opaque: true)
        drawStageBackdrop(
            ctx,
            glowCenter: CGPoint(x: 320, y: 185),
            glowHex: merged ? 0xF3C969 : 0x4CC2A8,
            glowAlpha: merged ? 0.22 : 0.16
        )

        let qrSide = 200.0
        let qrX = (Double(stageW) - qrSide) / 2.0
        let qrY = 76.0
        let frameIdx = min(3, i / 5)

        // Outer glowing halo when complete
        if merged {
            ctx.drawRadialGradient(
                makeGradient([(0xF3C969, 0.25, 0), (0x4CC2A8, 0.12, 0.5), (0x0B141C, 0, 1)]),
                startCenter: CGPoint(x: 320, y: qrY + qrSide / 2), startRadius: 0,
                endCenter: CGPoint(x: 320, y: qrY + qrSide / 2), endRadius: 170,
                options: []
            )
        }

        // Top badge showing current cycling frame
        let pillText = merged ? "4 / 4 COMPLETE" : "FRAME \(frameIdx + 1) / 4 · LOOPING"
        fillSolid(ctx, roundedRect(222, 28, 196, 28, 14), rgba(0x14222D))
        strokeSolid(ctx, roundedRect(222, 28, 196, 28, 14), merged ? rgba(0xF3C969, 0.7) : rgba(0x4CC2A8, 0.45), width: 1.2)
        drawText(ctx, pillText, centerX: 320, centerY: 42, size: 11.5, color: merged ? rgba(0xF3C969) : rgba(0x6EE2C8), tracking: 0.7)

        // Center QR card
        drawQRCard(ctx, x: qrX, y: qrY, side: qrSide, seed: frameIdx * 7 + 3)

        // Teal corner viewfinder brackets around QR
        let pad = 22.0
        drawViewfinderBrackets(
            ctx,
            x: qrX - pad, y: qrY - pad, w: qrSide + pad * 2, h: qrSide + pad * 2,
            arm: 36, r: 16,
            color: merged ? rgba(0xF3C969) : rgba(0x6EE2C8),
            lineWidth: 4.0
        )

        // Smooth golden scan beam sweeping up and down
        if !merged {
            let sweep = 0.5 - 0.5 * cos(t * .pi * 4.0)
            let beamY = qrY + 8 + (qrSide - 16) * sweep
            fillSolid(ctx, roundedRect(qrX - 10, beamY - 12, qrSide + 20, 24, 12), rgba(0xF3C969, 0.16))
            let line = CGMutablePath()
            line.move(to: CGPoint(x: qrX - 14, y: beamY))
            line.addLine(to: CGPoint(x: qrX + qrSide + 14, y: beamY))
            strokeSolid(ctx, line, rgba(0xF3C969, 0.95), width: 3.0, cap: .round)
            fillSolid(ctx, circlePath(qrX + qrSide * 0.5, beamY, 4.0), rgba(0xFFF9E6))
        } else {
            // Golden checkmark seal over QR when all segments reassembled
            fillSolid(ctx, circlePath(320, qrY + qrSide / 2, 34), rgba(0x0E2924, 0.94))
            strokeSolid(ctx, circlePath(320, qrY + qrSide / 2, 34), rgba(0xF3C969), width: 3.0)
            drawCheckmark(ctx, cx: 320, cy: qrY + qrSide / 2, size: 30, color: rgba(0xF3C969), width: 4.2)
        }

        // Bottom row: 4 segment capsules lighting up out-of-order (#3 -> #1 -> #4 -> #2)
        let capturedCount = merged ? 4 : min(4, (i / 4) + 1)
        let litSet = Set(captureOrder.prefix(capturedCount))
        let capY = 332.0, capH = 44.0
        if merged {
            let mergeP = easeOutCubic(Double(i - 19) / 3.0)
            let barW = lerp(380, 408, mergeP)
            let barX = (Double(stageW) - barW) / 2.0
            fillSolid(ctx, roundedRect(barX, capY, barW, capH, 22), rgba(0x163831))
            strokeSolid(ctx, roundedRect(barX, capY, barW, capH, 22), rgba(0xF3C969), width: 2.2)
            drawText(ctx, "REASSEMBLED  #1 · #2 · #3 · #4", centerX: 320, centerY: capY + capH / 2, size: 13.5, color: rgba(0xFFF3C4), tracking: 0.6)
        } else {
            let capW = 86.0, gap = 14.0
            let totalW = capW * 4 + gap * 3
            let startX = (Double(stageW) - totalW) / 2.0
            let justLit = captureOrder[capturedCount - 1]
            for s in 0..<4 {
                let cx = startX + Double(s) * (capW + gap)
                let lit = litSet.contains(s)
                let isNewest = (s == justLit)
                fillSolid(ctx, roundedRect(cx, capY, capW, capH, 12), lit ? rgba(0x153B33) : rgba(0x141F28))
                strokeSolid(
                    ctx,
                    roundedRect(cx, capY, capW, capH, 12),
                    isNewest ? rgba(0xF3C969) : (lit ? rgba(0x4CC2A8) : rgba(0x283845)),
                    width: isNewest ? 2.4 : 1.6
                )
                drawText(
                    ctx,
                    lit ? "✓ #\(s + 1)" : "#\(s + 1)",
                    centerX: cx + capW / 2,
                    centerY: capY + capH / 2,
                    size: 14,
                    color: isNewest ? rgba(0xF3C969) : (lit ? rgba(0x6EE2C8) : rgba(0x6F7E8D))
                )
            }
        }

        drawText(ctx, "OUT-OF-ORDER CAPTURE · AUTO-SORT", centerX: 320, centerY: 404, size: 11.5, color: rgba(0x8E9BA8), tracking: 1.0)
        return ctx.makeImage()!
    }
}

// --- GIF 3: Passphrase Encryption & 8+8 Check-Code Comparison (28 frames) --

func renderVerifyGIF() -> [CGImage] {
    let count = 28
    let headHex = "4E86296D"
    let tailHex = "144E1836"

    return (0..<count).map { i in
        let verified = i >= 21
        let ctx = makeContext(width: stageW, height: stageH, opaque: true)
        drawStageBackdrop(
            ctx,
            glowCenter: CGPoint(x: 320, y: 220),
            glowHex: verified ? 0xF3C969 : 0x4CC2A8,
            glowAlpha: verified ? 0.22 : 0.14
        )

        // --- Top Card: Shield + Padlock + Passphrase Dots -> AES-256 Pill ---
        let cardX = 56.0, cardW = 528.0
        let topY = 44.0, topH = 122.0
        fillSolid(ctx, roundedRect(cardX, topY, cardW, topH, 18), rgba(0x131E27))
        strokeSolid(ctx, roundedRect(cardX, topY, cardW, topH, 18), rgba(0x4CC2A8, 0.35), width: 1.5)

        // Shield icon (assureEncrypt palette)
        let sx = 114.0, sy = topY + 61.0
        let shield = CGMutablePath()
        shield.move(to: CGPoint(x: sx, y: sy - 34))
        shield.addLine(to: CGPoint(x: sx + 28, y: sy - 23))
        shield.addLine(to: CGPoint(x: sx + 28, y: sy - 2))
        shield.addCurve(to: CGPoint(x: sx, y: sy + 34), control1: CGPoint(x: sx + 28, y: sy + 18), control2: CGPoint(x: sx + 15, y: sy + 28))
        shield.addCurve(to: CGPoint(x: sx - 28, y: sy - 2), control1: CGPoint(x: sx - 15, y: sy + 28), control2: CGPoint(x: sx - 28, y: sy + 18))
        shield.addLine(to: CGPoint(x: sx - 28, y: sy - 23))
        shield.closeSubpath()
        fillSolid(ctx, shield, rgba(0x4CC2A8, 0.15))
        strokeSolid(ctx, shield, rgba(0x6EE2C8), width: 2.4, join: .round)

        // Padlock inside shield
        let shackle = CGMutablePath()
        shackle.addArc(center: CGPoint(x: sx, y: sy - 4), radius: 8.5, startAngle: .pi, endAngle: 0, clockwise: false)
        strokeSolid(ctx, shackle, rgba(0x6EE2C8), width: 2.4, cap: .round)
        fillSolid(ctx, roundedRect(sx - 12, sy - 4, 24, 18, 4), rgba(0xF3C969, 0.2))
        strokeSolid(ctx, roundedRect(sx - 12, sy - 4, 24, 18, 4), rgba(0xF3C969), width: 2.2)
        fillSolid(ctx, circlePath(sx, sy + 4, 2.8), rgba(0xF3C969))

        // Sequential passphrase dots: 3 groups of 4
        let revealedDots = min(12, i + 1)
        drawText(ctx, "ARGON2ID PASSPHRASE", centerX: 288, centerY: topY + 34, size: 11, color: rgba(0x8E9BA8), tracking: 1.0)
        fillSolid(ctx, roundedRect(172, topY + 50, 232, 42, 10), rgba(0x0B1319))
        strokeSolid(ctx, roundedRect(172, topY + 50, 232, 42, 10), rgba(0x2A3A47), width: 1.2)
        for g in 0..<3 {
            let gx = 192.0 + Double(g) * 72.0
            if g < 2 {
                fillSolid(ctx, roundedRect(gx + 54, topY + 70, 9, 2.2, 1), rgba(0x52616E))
            }
            for d in 0..<4 {
                let idx = g * 4 + d
                let dx = gx + Double(d) * 13.0
                let lit = idx < revealedDots
                fillSolid(ctx, circlePath(dx, topY + 71, lit ? 4.2 : 3.2), lit ? rgba(0x6EE2C8) : rgba(0x2E3F4D))
            }
        }

        // AES-256 unlocked pill
        let aesReady = i >= 11
        fillSolid(ctx, roundedRect(430, topY + 50, 128, 42, 12), aesReady ? rgba(0x163831) : rgba(0x18232D))
        strokeSolid(ctx, roundedRect(430, topY + 50, 128, 42, 12), aesReady ? rgba(0xF3C969) : rgba(0x2E3F4D), width: aesReady ? 2.0 : 1.4)
        drawText(ctx, aesReady ? "AES-256 ✓" : "DERIVING…", centerX: 494, centerY: topY + 71, size: 12.5, color: aesReady ? rgba(0xF3C969) : rgba(0x7D8B99), tracking: 0.4)

        // --- Bottom Card: Sender vs Receiver 8+8 Check Code Comparison ---
        let botY = 192.0, botH = 198.0
        fillSolid(ctx, roundedRect(cardX, botY, cardW, botH, 18), rgba(0x131E27))
        strokeSolid(
            ctx,
            roundedRect(cardX, botY, cardW, botH, 18),
            verified ? rgba(0xF3C969) : rgba(0x4CC2A8, 0.35),
            width: verified ? 2.6 : 1.5
        )
        drawText(ctx, "CHECK CODE COMPARISON (FIRST 8 · LAST 8)", centerX: 300, centerY: botY + 26, size: 11, color: verified ? rgba(0xF3C969) : rgba(0x8E9BA8), tracking: 0.8)

        // Sender row (steady)
        let row1Y = botY + 54.0, rowH = 52.0
        fillSolid(ctx, roundedRect(cardX + 24, row1Y, cardW - 48, rowH, 12), rgba(0x0D161D))
        strokeSolid(ctx, roundedRect(cardX + 24, row1Y, cardW - 48, rowH, 12), rgba(0x273744), width: 1.2)
        drawText(ctx, "SEND", centerX: cardX + 64, centerY: row1Y + rowH / 2, size: 11, color: rgba(0x8E9BA8), tracking: 0.8)
        drawText(ctx, "\(headHex)  ····  \(tailHex)", centerX: 332, centerY: row1Y + rowH / 2, size: 18, color: rgba(0xE7EAEE), tracking: 1.0)

        // Receiver row (progressively typed/matched)
        let row2Y = botY + 122.0
        fillSolid(ctx, roundedRect(cardX + 24, row2Y, cardW - 48, rowH, 12), verified ? rgba(0x14332C) : rgba(0x0D161D))
        strokeSolid(ctx, roundedRect(cardX + 24, row2Y, cardW - 48, rowH, 12), verified ? rgba(0x4CC2A8) : rgba(0x273744), width: verified ? 1.8 : 1.2)
        drawText(ctx, "RECV", centerX: cardX + 64, centerY: row2Y + rowH / 2, size: 11, color: rgba(0x6EE2C8), tracking: 0.8)

        let headChars = max(0, min(8, i - 4))
        let tailChars = max(0, min(8, i - 12))
        let headDisplay = String(headHex.prefix(headChars)) + String(repeating: "_", count: 8 - headChars)
        let tailDisplay = String(tailHex.prefix(tailChars)) + String(repeating: "_", count: 8 - tailChars)

        // Highlight pills around first 8 and last 8 as they complete
        if headChars > 0 {
            let boxDone = headChars == 8
            fillSolid(ctx, roundedRect(178, row2Y + 8, 126, rowH - 16, 8), boxDone ? rgba(0x4CC2A8, 0.18) : rgba(0x4CC2A8, 0.08))
            strokeSolid(ctx, roundedRect(178, row2Y + 8, 126, rowH - 16, 8), boxDone ? rgba(0x6EE2C8, 0.8) : rgba(0x4CC2A8, 0.3), width: 1.2)
        }
        if tailChars > 0 {
            let boxDone = tailChars == 8
            fillSolid(ctx, roundedRect(362, row2Y + 8, 126, rowH - 16, 8), boxDone ? rgba(0x4CC2A8, 0.18) : rgba(0x4CC2A8, 0.08))
            strokeSolid(ctx, roundedRect(362, row2Y + 8, 126, rowH - 16, 8), boxDone ? rgba(0x6EE2C8, 0.8) : rgba(0x4CC2A8, 0.3), width: 1.2)
        }

        drawText(ctx, headDisplay, centerX: 241, centerY: row2Y + rowH / 2, size: 17.5, color: headChars == 8 ? rgba(0x6EE2C8) : rgba(0xDCE3EA), tracking: 0.9)
        drawText(ctx, "····", centerX: 333, centerY: row2Y + rowH / 2, size: 16, color: rgba(0x6F7E8D), tracking: 1.0)
        drawText(ctx, tailDisplay, centerX: 425, centerY: row2Y + rowH / 2, size: 17.5, color: tailChars == 8 ? rgba(0x6EE2C8) : rgba(0xDCE3EA), tracking: 0.9)

        // Golden circular checkmark seal on frames 21-27
        if verified {
            let pop = easeOutCubic(Double(i - 21) / 4.0)
            let bx = cardX + cardW - 22.0
            let by = botY + 12.0
            let r = 18.0 + 4.0 * pop
            fillSolid(ctx, circlePath(bx, by, r), rgba(0x163831))
            strokeSolid(ctx, circlePath(bx, by, r), rgba(0xF3C969), width: 2.6)
            drawCheckmark(ctx, cx: bx, cy: by, size: 18, color: rgba(0xF3C969), width: 3.0)
            drawText(ctx, "VERIFIED · MATCH CONFIRMED", centerX: 320, centerY: 412, size: 11.5, color: rgba(0xF3C969), tracking: 1.0)
        } else {
            drawText(ctx, "VERIFY BEFORE SAVING FILES", centerX: 320, centerY: 412, size: 11.5, color: rgba(0x8E9BA8), tracking: 1.0)
        }

        return ctx.makeImage()!
    }
}

// --- GIF 4: In-Memory Staging Relay & Instant Wipe (28 frames) -------------

func renderMemoryGIF() -> [CGImage] {
    let count = 28
    let chipSize = 168.0
    let chipX = (Double(stageW) - chipSize) / 2.0
    let chipY = 128.0
    let cx = 320.0
    let cy = chipY + chipSize / 2.0

    // Deterministic 16 dissolve particles
    let particles: [(angle: Double, maxDist: Double, r: Double)] = (0..<16).map { k in
        let angle = Double(k) * (.pi * 2.0 / 16.0) + Double((k * 7) % 5) * 0.08
        let dist = 78.0 + Double((k * 23) % 52)
        let r = 3.2 + Double((k * 11) % 4)
        return (angle, dist, r)
    }

    return (0..<count).map { i in
        let isWiping = i >= 14
        let wipeP = isWiping ? easeOutCubic(Double(i - 14) / 10.0) : 0.0
        let ctx = makeContext(width: stageW, height: stageH, opaque: true)
        drawStageBackdrop(
            ctx,
            glowCenter: CGPoint(x: cx, y: cy),
            glowHex: isWiping ? 0xFF8F86 : 0x4CC2A8,
            glowAlpha: isWiping ? (0.18 * (1.0 - wipeP * 0.4)) : 0.16
        )

        // Top status pill
        let statusText = isWiping ? "WIPED · 0 BYTES LEFT" : (i < 7 ? "STAGING IN RAM" : "RELAY TO NEXT DEVICE")
        let statusColor = isWiping ? rgba(0xFF8F86) : (i >= 7 ? rgba(0xF3C969) : rgba(0x6EE2C8))
        fillSolid(ctx, roundedRect(212, 36, 216, 28, 14), rgba(0x14222D))
        strokeSolid(ctx, roundedRect(212, 36, 216, 28, 14), isWiping ? rgba(0xFF8F86, 0.6) : rgba(0x4CC2A8, 0.45), width: 1.2)
        drawText(ctx, statusText, centerX: 320, centerY: 50, size: 11.5, color: statusColor, tracking: 0.7)

        // Left silhouette: incoming packet source
        fillSolid(ctx, roundedRect(58, 168, 76, 88, 12), rgba(0x141F29))
        strokeSolid(ctx, roundedRect(58, 168, 76, 88, 12), rgba(0x4CC2A8, 0.35), width: 1.5)
        drawText(ctx, "HOP 1", centerX: 96, centerY: 274, size: 10.5, color: rgba(0x8E9BA8), tracking: 0.8)
        fillSolid(ctx, roundedRect(74, 188, 44, 48, 6), rgba(0x4CC2A8, 0.18))
        strokeSolid(ctx, roundedRect(74, 188, 44, 48, 6), rgba(0x6EE2C8, 0.55), width: 1.4)

        // Right silhouette: next device target
        fillSolid(ctx, roundedRect(506, 168, 76, 88, 12), rgba(0x141F29))
        strokeSolid(ctx, roundedRect(506, 168, 76, 88, 12), i >= 9 && !isWiping ? rgba(0xF3C969, 0.75) : rgba(0x4CC2A8, 0.35), width: 1.5)
        drawText(ctx, "HOP 2", centerX: 544, centerY: 274, size: 10.5, color: rgba(0x8E9BA8), tracking: 0.8)
        let targetLit = i >= 10 && !isWiping
        fillSolid(ctx, roundedRect(522, 188, 44, 48, 6), targetLit ? rgba(0xF3C969, 0.22) : rgba(0x22323F))
        strokeSolid(ctx, roundedRect(522, 188, 44, 48, 6), targetLit ? rgba(0xF3C969) : rgba(0x334757), width: 1.4)

        // Incoming packet animation (frames 0-6)
        if i <= 6 {
            let p = easeInOut(Double(i) / 6.0)
            let px = lerp(110, cx - 22, p)
            let py = lerp(212, cy, p)
            let trail = CGMutablePath()
            trail.move(to: CGPoint(x: 138, y: 212))
            trail.addLine(to: CGPoint(x: chipX - 24, y: 212))
            strokeSolid(ctx, trail, rgba(0x6EE2C8, 0.35), width: 2.0, dash: [4, 5])
            fillSolid(ctx, roundedRect(px - 16, py - 16, 32, 32, 7), rgba(0x19423A))
            strokeSolid(ctx, roundedRect(px - 16, py - 16, 32, 32, 7), rgba(0x6EE2C8), width: 2.0)
        }

        // Outgoing relay packet + golden forward arrow (frames 7-13)
        if i >= 7 && i <= 13 {
            let p = easeInOut(Double(i - 7) / 6.0)
            let arrow = CGMutablePath()
            arrow.move(to: CGPoint(x: chipX + chipSize + 20, y: 212))
            arrow.addLine(to: CGPoint(x: 500, y: 212))
            strokeSolid(ctx, arrow, rgba(0xF3C969, 0.55), width: 2.2, dash: [5, 5])
            // Arrow head
            let ah = CGMutablePath()
            ah.move(to: CGPoint(x: 492, y: 204))
            ah.addLine(to: CGPoint(x: 502, y: 212))
            ah.addLine(to: CGPoint(x: 492, y: 220))
            strokeSolid(ctx, ah, rgba(0xF3C969), width: 2.4, cap: .round, join: .round)

            let px = lerp(cx + 24, 536, p)
            fillSolid(ctx, roundedRect(px - 16, 196, 32, 32, 7), rgba(0x3D3016))
            strokeSolid(ctx, roundedRect(px - 16, 196, 32, 32, 7), rgba(0xF3C969), width: 2.0)
        }

        // --- Center Volatile RAM Chip (168×168) ---
        // 3 IC pins per side
        let pinOffsets = [46.0, 84.0, 122.0]
        let pinColor = isWiping ? rgba(0xFF8F86, 0.55) : rgba(0x4CC2A8, 0.65)
        for off in pinOffsets {
            fillSolid(ctx, roundedRect(chipX + off - 4, chipY - 22, 8, 22, 3), pinColor)
            fillSolid(ctx, roundedRect(chipX + off - 4, chipY + chipSize, 8, 22, 3), pinColor)
            fillSolid(ctx, roundedRect(chipX - 22, chipY + off - 4, 22, 8, 3), pinColor)
            fillSolid(ctx, roundedRect(chipX + chipSize, chipY + off - 4, 22, 8, 3), pinColor)
        }

        // Chip body
        fillSolid(ctx, roundedRect(chipX, chipY, chipSize, chipSize, 24), rgba(0x131F28))
        strokeSolid(ctx, roundedRect(chipX, chipY, chipSize, chipSize, 24), isWiping ? rgba(0xFF8F86, 0.75) : rgba(0x4CC2A8, 0.85), width: 2.6)

        // Dashed inner core
        let coreSide = 104.0
        let coreX = cx - coreSide / 2.0
        let coreY = cy - coreSide / 2.0
        fillSolid(ctx, roundedRect(coreX, coreY, coreSide, coreSide, 14), rgba(0x0B131A))
        strokeSolid(
            ctx,
            roundedRect(coreX, coreY, coreSide, coreSide, 14),
            isWiping ? rgba(0xF3C969, 0.45) : rgba(0x6EE2C8, 0.55),
            width: 2.0,
            dash: [7, 5]
        )

        // Data blocks inside RAM before wipe dissolves them
        if !isWiping && i >= 3 {
            let blockAlpha = i <= 6 ? Double(i - 2) / 4.0 : 1.0
            for idx in 0..<4 {
                let bx = coreX + 16 + Double(idx % 2) * 40
                let by = coreY + 14 + Double(idx / 2) * 32
                fillSolid(ctx, roundedRect(bx, by, 32, 22, 5), idx == 3 ? rgba(0xF3C969, 0.35 * blockAlpha) : rgba(0x4CC2A8, 0.35 * blockAlpha))
                strokeSolid(ctx, roundedRect(bx, by, 32, 22, 5), idx == 3 ? rgba(0xF3C969, blockAlpha) : rgba(0x6EE2C8, blockAlpha), width: 1.5)
            }
            drawText(ctx, "RAM", centerX: cx, centerY: coreY + 86, size: 13.5, color: rgba(0x6EE2C8), tracking: 2.0)
        } else {
            // Empty clean RAM core
            drawText(ctx, "RAM", centerX: cx, centerY: cy - 8, size: 16, color: isWiping ? rgba(0x9AA6B4) : rgba(0x6EE2C8), tracking: 2.2)
            drawText(ctx, isWiping ? "EMPTY" : "WAIT", centerX: cx, centerY: cy + 16, size: 11, color: isWiping ? rgba(0x6EE2C8, 0.85) : rgba(0x6F7E8D), tracking: 1.2)
        }

        // Expanding coral-gold wipe ring + dissolving golden particles (frames 14-27)
        if isWiping {
            let ringR = lerp(18, 150, wipeP)
            let ringAlpha = max(0, 1.0 - wipeP)
            if ringAlpha > 0.02 {
                strokeSolid(ctx, circlePath(cx, cy, ringR), rgba(0xFF8F86, ringAlpha * 0.9), width: 4.0 * ringAlpha + 1.5)
                strokeSolid(ctx, circlePath(cx, cy, ringR * 0.82), rgba(0xF3C969, ringAlpha * 0.8), width: 2.2)
            }
            // 16 fading golden particles
            let pProgress = easeOutCubic(Double(i - 14) / 11.0)
            let pAlpha = max(0, 1.0 - pProgress)
            if pAlpha > 0.02 {
                for pt in particles {
                    let px = cx + cos(pt.angle) * pt.maxDist * pProgress
                    let py = cy + sin(pt.angle) * pt.maxDist * pProgress
                    fillSolid(ctx, circlePath(px, py, pt.r * (0.6 + 0.4 * pAlpha)), rgba(0xF3C969, pAlpha))
                }
            }
        }

        drawText(ctx, "MEMORY ONLY · NO DISK · INSTANT WIPE", centerX: 320, centerY: 368, size: 11.5, color: rgba(0x8E9BA8), tracking: 0.9)
        return ctx.makeImage()!
    }
}

// --- Entry Point -----------------------------------------------------------

let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
let logoDir = root.appendingPathComponent("Heliograph/Resources/Assets.xcassets/LaunchLogo.imageset", isDirectory: true)
let gifDir = root.appendingPathComponent("Heliograph/Resources/Onboarding", isDirectory: true)

savePNG(renderLaunchLogo(size: 88), to: logoDir.appendingPathComponent("LaunchLogo.png"))
savePNG(renderLaunchLogo(size: 176), to: logoDir.appendingPathComponent("LaunchLogo@2x.png"))
savePNG(renderLaunchLogo(size: 264), to: logoDir.appendingPathComponent("LaunchLogo@3x.png"))

saveGIF(renderBridgeGIF(), delay: 0.09, to: gifDir.appendingPathComponent("onboarding-1-bridge.gif"))
saveGIF(renderScanGIF(), delay: 0.09, to: gifDir.appendingPathComponent("onboarding-2-scan.gif"))
saveGIF(renderVerifyGIF(), delay: 0.09, to: gifDir.appendingPathComponent("onboarding-3-verify.gif"))
saveGIF(renderMemoryGIF(), delay: 0.09, to: gifDir.appendingPathComponent("onboarding-4-memory.gif"))

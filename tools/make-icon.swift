#!/usr/bin/env swift
// Draws the app icon: the page's own mark (its favicon.svg), a dark tile with the three
// corners of a code and a flash of light where its data would be.
//
//   swift tools/make-icon.swift Heliograph/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon.png
//
// Full bleed: the system rounds the corners itself, so the tile's own rounding and rim are
// left out and its colour runs to every edge.
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

let size = 1024
let output = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "AppIcon.png")
let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
guard let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0, space: colorSpace, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else {
    fatalError("no context")
}

// Everything below is in the mark's own 64×64 grid, y down as in the page's SVG.
let unit = Double(size) / 64
ctx.translateBy(x: 0, y: CGFloat(Double(size)))
ctx.scaleBy(x: CGFloat(unit), y: CGFloat(-unit))

func rgba(_ hex: UInt32, _ alpha: Double = 1) -> CGColor {
    CGColor(red: Double((hex >> 16) & 0xff) / 255, green: Double((hex >> 8) & 0xff) / 255, blue: Double(hex & 0xff) / 255, alpha: alpha)
}

/// A gradient of (colour, opacity, position).
func gradient(_ stops: [(UInt32, Double, Double)]) -> CGGradient {
    let colors = stops.map { rgba($0.0, $0.1) } as CFArray
    let locations: [CGFloat] = stops.map { stop in CGFloat(stop.2) }
    return CGGradient(colorsSpace: colorSpace, colors: colors, locations: locations)!
}

/// Paints a path with a gradient running across the path's own box, from its top left to its bottom
/// right — as the page's gradients do. With `stroke`, the path is the middle of a line of that width.
func paint(_ path: CGPath, _ stops: [(UInt32, Double, Double)], stroke: Double? = nil) {
    ctx.saveGState()
    ctx.addPath(path)
    if let stroke {
        ctx.setLineWidth(CGFloat(stroke))
        ctx.replacePathWithStrokedPath()
    }
    let box = ctx.path?.boundingBox ?? .zero
    ctx.clip()
    ctx.drawLinearGradient(gradient(stops), start: CGPoint(x: box.minX, y: box.minY), end: CGPoint(x: box.maxX, y: box.maxY), options: [])
    ctx.restoreGState()
}

func rounded(_ x: Double, _ y: Double, _ w: Double, _ h: Double, _ r: Double) -> CGPath {
    CGPath(roundedRect: CGRect(x: x, y: y, width: w, height: h), cornerWidth: r, cornerHeight: r, transform: nil)
}

func circle(_ x: Double, _ y: Double, _ r: Double) -> CGPath {
    CGPath(ellipseIn: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r), transform: nil)
}

// The page's own colours.
let tile: [(UInt32, Double, Double)] = [(0x0b141c, 1, 0), (0x11222b, 1, 0.52), (0x0c1821, 1, 1)]
let teal: [(UInt32, Double, Double)] = [(0x6ee2c8, 1, 0), (0x3eb49b, 1, 1)]
let sun: [(UInt32, Double, Double)] = [(0xfff3c4, 1, 0), (0xf3c969, 1, 0.5), (0xdfa233, 1, 1)]

// The tile, edge to edge.
paint(CGPath(rect: CGRect(x: 0, y: 0, width: 64, height: 64), transform: nil), tile)
// A glow: gold at the centre, turning to teal.
ctx.drawRadialGradient(
    gradient([(0xf3c969, 0.34, 0), (0x4cc2a8, 0.16, 0.48), (0x4cc2a8, 0, 1)]),
    startCenter: CGPoint(x: 32, y: 32), startRadius: 0, endCenter: CGPoint(x: 32, y: 32), endRadius: 48 * 0.48, options: []
)

// Three corners of a code: a square within a square.
for (x, y) in [(10.0, 10.0), (40.0, 10.0), (10.0, 40.0)] {
    paint(rounded(x, y, 14, 14, 3), teal, stroke: 2.5)
    paint(rounded(x + 4.5, y + 4.5, 5, 5, 1.2), teal)
}
// Its data, at the bottom right.
for (x, y, opacity) in [(40.0, 40.0, 0.65), (48.5, 40.0, 0.9), (40.0, 48.5, 0.9), (48.5, 48.5, 1.0)] {
    ctx.saveGState()
    ctx.setAlpha(CGFloat(opacity))
    paint(rounded(x, y, 5.5, 5.5, 1.4), teal)
    ctx.restoreGState()
}

// The flash: four points, curved, over the middle of the code.
let flash = CGMutablePath()
flash.move(to: CGPoint(x: 32, y: 12.5))
flash.addQuadCurve(to: CGPoint(x: 51.5, y: 32), control: CGPoint(x: 33.6, y: 30.4))
flash.addQuadCurve(to: CGPoint(x: 32, y: 51.5), control: CGPoint(x: 33.6, y: 33.6))
flash.addQuadCurve(to: CGPoint(x: 12.5, y: 32), control: CGPoint(x: 30.4, y: 33.6))
flash.addQuadCurve(to: CGPoint(x: 32, y: 12.5), control: CGPoint(x: 30.4, y: 30.4))
flash.closeSubpath()
paint(flash, sun)
ctx.setFillColor(rgba(0xfff9e6))
ctx.addPath(circle(32, 32, 4.1))
ctx.fillPath()
ctx.setFillColor(rgba(0xffffff))
ctx.addPath(circle(32, 32, 1.9))
ctx.fillPath()

let image = ctx.makeImage()!
let destination = CGImageDestinationCreateWithURL(output as CFURL, UTType.png.identifier as CFString, 1, nil)!
CGImageDestinationAddImage(destination, image, nil)
CGImageDestinationFinalize(destination)
print("wrote \(output.path)")

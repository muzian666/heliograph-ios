import SwiftUI

/**
 * Draws the page's duotone illustrations, from the vector data in Art.swift that
 * tools/sync-art.mjs takes from its icons.js.
 *
 * The page describes each illustration as a few SVG elements on a 48×48 grid,
 * painted through seven classes whose colours the stylesheet gives for light and
 * dark. Rather than draw each one a second time by hand, where the two would
 * drift, the data is read as it is. The reader covers exactly what the page
 * uses — rect, circle, line and path (M L H V C S Q T A Z) — and refuses the
 * rest, so a construct it cannot draw is caught by a test, not skipped on screen.
 */

/// One drawn element: its outline, and the one paint its class gives it.
struct ArtNode {
    enum Paint {
        case fill(Art.Ink, opacity: Double)
        case stroke(Art.Ink, width: CGFloat, opacity: Double, cap: CGLineCap, join: CGLineJoin, dash: [CGFloat])
    }

    let path: Path
    let paint: Paint
}

enum ArtError: Error, CustomStringConvertible {
    case unsupported(String)
    case malformed(String)

    var description: String {
        switch self {
        case .unsupported(let what): "the illustrations do not use \(what)"
        case .malformed(let what): "malformed \(what)"
        }
    }
}

// --- the vector data ----------------------------------------------------------------------

extension Art {
    /// The side of the grid every illustration is drawn on.
    static let side: CGFloat = 48

    /// Every illustration, read once. One that cannot be read draws nothing; the tests see to it that none does.
    static let nodes: [Name: [ArtNode]] = {
        var nodes: [Name: [ArtNode]] = [:]
        for name in Name.allCases {
            nodes[name] = (try? read(assets[name] ?? "")) ?? []
        }
        return nodes
    }()

    static func read(_ fragment: String) throws -> [ArtNode] {
        var nodes: [ArtNode] = []
        var covered = ""
        for match in fragment.matches(of: /<([a-z]+)((?:\s+[a-zA-Z][a-zA-Z0-9-]*="[^"]*")*)\s*\/>/) {
            covered += String(match.output.0)
            let tag = String(match.output.1)
            let attributes = Dictionary(uniqueKeysWithValues: String(match.output.2).matches(of: /([a-zA-Z][a-zA-Z0-9-]*)="([^"]*)"/).map {
                (String($0.output.1), String($0.output.2))
            })
            let path: Path
            switch tag {
            case "rect": path = try rect(attributes)
            case "circle": path = try circle(attributes)
            case "line": path = try line(attributes)
            case "path": path = try SVGPath.read(attributes["d"] ?? "")
            default: throw ArtError.unsupported("<\(tag)>")
            }
            nodes.append(ArtNode(path: path, paint: try paint(attributes)))
        }
        // Anything the pattern did not cover is something this reader has never seen.
        guard covered == fragment else { throw ArtError.malformed("illustration") }
        return nodes
    }

    private static func number(_ attributes: [String: String], _ key: String, or fallback: Double? = nil) throws -> Double {
        guard let text = attributes[key] else {
            guard let fallback else { throw ArtError.malformed("element without \(key)") }
            return fallback
        }
        guard let value = Double(text) else { throw ArtError.malformed("\(key) \"\(text)\"") }
        return value
    }

    private static func rect(_ a: [String: String]) throws -> Path {
        let x = try number(a, "x", or: 0), y = try number(a, "y", or: 0)
        let width = try number(a, "width"), height = try number(a, "height")
        let radius = CGFloat(min(try number(a, "rx", or: 0), width / 2, height / 2))
        let rect = CGRect(x: CGFloat(x), y: CGFloat(y), width: CGFloat(width), height: CGFloat(height))
        return radius > 0 ? Path(roundedRect: rect, cornerRadius: radius, style: .circular) : Path(rect)
    }

    private static func circle(_ a: [String: String]) throws -> Path {
        let cx = CGFloat(try number(a, "cx", or: 0)), cy = CGFloat(try number(a, "cy", or: 0)), r = CGFloat(try number(a, "r"))
        return Path(ellipseIn: CGRect(x: cx - r, y: cy - r, width: 2 * r, height: 2 * r))
    }

    private static func line(_ a: [String: String]) throws -> Path {
        var path = Path()
        path.move(to: CGPoint(x: CGFloat(try number(a, "x1")), y: CGFloat(try number(a, "y1"))))
        path.addLine(to: CGPoint(x: CGFloat(try number(a, "x2")), y: CGFloat(try number(a, "y2"))))
        return path
    }

    /// The class of an element says how it is painted; an opacity attribute scales the paint.
    private static func paint(_ a: [String: String]) throws -> ArtNode.Paint {
        switch a["class"] {
        case "a-soft": .fill(.soft, opacity: try number(a, "fill-opacity", or: 1))
        case "a-fill": .fill(.primary, opacity: try number(a, "fill-opacity", or: 1))
        case "a-ink": .fill(.ink, opacity: try number(a, "fill-opacity", or: 1))
        case "a-gold": .fill(.gold, opacity: try number(a, "fill-opacity", or: 1))
        case "a-gold-soft": .fill(.goldSoft, opacity: try number(a, "fill-opacity", or: 1))
        case "a-stroke": try stroke(.primary, a)
        case "a-gold-stroke": try stroke(.gold, a)
        default:
            throw ArtError.unsupported("class \(a["class"] ?? "(none)")")
        }
    }

    private static func stroke(_ ink: Art.Ink, _ a: [String: String]) throws -> ArtNode.Paint {
        var dash = (a["stroke-dasharray"] ?? "").split(separator: " ").compactMap { Double($0).map { CGFloat($0) } }
        // A dash pattern with an odd count is repeated, so that it starts and ends with a dash.
        if dash.count % 2 == 1 { dash += dash }
        // What SVG gives when the attribute is left out.
        let caps: [String: CGLineCap] = ["butt": .butt, "round": .round, "square": .square]
        let joins: [String: CGLineJoin] = ["miter": .miter, "round": .round, "bevel": .bevel]
        return .stroke(
            ink,
            width: CGFloat(try number(a, "stroke-width", or: 1)),
            opacity: try number(a, "stroke-opacity", or: 1),
            cap: caps[a["stroke-linecap"] ?? "butt"] ?? .butt,
            join: joins[a["stroke-linejoin"] ?? "miter"] ?? .miter,
            dash: dash
        )
    }
}

// --- SVG path data ------------------------------------------------------------------------

/// The `d` of an SVG path, as far as the page's illustrations go: every command in absolute
/// and relative form, with arcs turned into curves (SVG 1.1, appendix F.6.5).
enum SVGPath {
    private enum Token {
        case command(Character)
        case number(CGFloat)
    }

    static func read(_ d: String) throws -> Path {
        let tokens: [Token] = d.matches(of: /[A-Za-z]|[-+]?(?:\d+\.?\d*|\.\d+)(?:[eE][-+]?\d+)?/).map { match in
            let text = String(match.output)
            return text.first?.isLetter == true ? .command(text.first!) : .number(CGFloat(Double(text) ?? .nan))
        }
        var path = Path()
        var point = CGPoint.zero
        var start = CGPoint.zero
        /// The control point of the curve just drawn, for S and T to reflect.
        var previous: CGPoint?
        var command: Character?
        var i = 0

        func take() throws -> CGFloat {
            guard i < tokens.count, case .number(let value) = tokens[i], value.isFinite else { throw ArtError.malformed("path data") }
            i += 1
            return value
        }
        func takePoint(relative: Bool) throws -> CGPoint {
            let x = try take(), y = try take()
            return relative ? CGPoint(x: point.x + x, y: point.y + y) : CGPoint(x: x, y: y)
        }
        func takeFlag() throws -> Bool {
            let value = try take()
            guard value == 0 || value == 1 else { throw ArtError.malformed("arc flag \(value)") }
            return value == 1
        }

        while i < tokens.count {
            if case .command(let c) = tokens[i] {
                command = c
                i += 1
                if c == "Z" || c == "z" {
                    guard !path.isEmpty else { throw ArtError.malformed("close without a subpath") }
                    path.closeSubpath()
                    point = start
                    previous = nil
                    continue
                }
            } else {
                // Numbers with no letter in front of them go on with the previous command; after a move that is a line.
                guard let last = command else { throw ArtError.malformed("path data") }
                command = last == "M" ? "L" : last == "m" ? "l" : last
            }
            guard let c = command else { throw ArtError.malformed("path data") }
            let relative = c.isLowercase
            switch Character(c.uppercased()) {
            case "M":
                point = try takePoint(relative: relative)
                start = point
                path.move(to: point)
                previous = nil
            case "L":
                point = try takePoint(relative: relative)
                path.addLine(to: point)
                previous = nil
            case "H":
                let x = try take()
                point.x = relative ? point.x + x : x
                path.addLine(to: point)
                previous = nil
            case "V":
                let y = try take()
                point.y = relative ? point.y + y : y
                path.addLine(to: point)
                previous = nil
            case "C":
                let a = try takePoint(relative: relative), b = try takePoint(relative: relative)
                point = try takePoint(relative: relative)
                path.addCurve(to: point, control1: a, control2: b)
                previous = b
            case "S":
                // The first control point is the previous one mirrored in the point the curve starts from.
                let a = reflected(previous, from: point)
                let b = try takePoint(relative: relative)
                point = try takePoint(relative: relative)
                path.addCurve(to: point, control1: a, control2: b)
                previous = b
            case "Q":
                let control = try takePoint(relative: relative)
                point = try takePoint(relative: relative)
                path.addQuadCurve(to: point, control: control)
                previous = control
            case "T":
                let control = reflected(previous, from: point)
                point = try takePoint(relative: relative)
                path.addQuadCurve(to: point, control: control)
                previous = control
            case "A":
                let rx = try take(), ry = try take(), rotation = try take()
                let large = try takeFlag(), sweep = try takeFlag()
                let end = try takePoint(relative: relative)
                arc(from: point, to: end, rx: rx, ry: ry, rotation: rotation, large: large, sweep: sweep, into: &path)
                point = end
                previous = nil
            default:
                throw ArtError.unsupported("path command \(c)")
            }
        }
        return path
    }

    private static func reflected(_ control: CGPoint?, from point: CGPoint) -> CGPoint {
        guard let control else { return point }
        return CGPoint(x: 2 * point.x - control.x, y: 2 * point.y - control.y)
    }

    /// An elliptical arc from one point to another, as cubic curves of at most a quarter turn each.
    private static func arc(from: CGPoint, to: CGPoint, rx rx0: CGFloat, ry ry0: CGFloat, rotation: CGFloat, large: Bool, sweep: Bool, into path: inout Path) {
        guard from != to else { return }
        var rx = abs(Double(rx0)), ry = abs(Double(ry0))
        guard rx > 0, ry > 0 else {
            path.addLine(to: to)
            return
        }
        let phi = Double(rotation) * .pi / 180
        let cosPhi = cos(phi), sinPhi = sin(phi)
        let dx = Double(from.x - to.x) / 2, dy = Double(from.y - to.y) / 2
        let x1p = cosPhi * dx + sinPhi * dy
        let y1p = -sinPhi * dx + cosPhi * dy
        // Radii too small for the endpoints are grown until they reach both.
        let scale = (x1p * x1p) / (rx * rx) + (y1p * y1p) / (ry * ry)
        if scale > 1 {
            rx *= sqrt(scale)
            ry *= sqrt(scale)
        }
        let numerator = rx * rx * ry * ry - rx * rx * y1p * y1p - ry * ry * x1p * x1p
        let denominator = rx * rx * y1p * y1p + ry * ry * x1p * x1p
        let coefficient = (large == sweep ? -1.0 : 1.0) * (denominator > 0 ? sqrt(max(0, numerator / denominator)) : 0)
        let cxp = coefficient * (rx * y1p / ry)
        let cyp = -coefficient * (ry * x1p / rx)
        let cx = cosPhi * cxp - sinPhi * cyp + Double(from.x + to.x) / 2
        let cy = sinPhi * cxp + cosPhi * cyp + Double(from.y + to.y) / 2

        /// The angle from one direction to another, signed: positive is clockwise on screen.
        func angle(_ ux: Double, _ uy: Double, _ vx: Double, _ vy: Double) -> Double {
            let lengths = sqrt(ux * ux + uy * uy) * sqrt(vx * vx + vy * vy)
            let cosine = min(1, max(-1, (ux * vx + uy * vy) / lengths))
            return (ux * vy - uy * vx < 0 ? -1.0 : 1.0) * acos(cosine)
        }
        let ux = (x1p - cxp) / rx, uy = (y1p - cyp) / ry
        let startAngle = angle(1, 0, ux, uy)
        var sweepAngle = angle(ux, uy, (-x1p - cxp) / rx, (-y1p - cyp) / ry)
        if !sweep, sweepAngle > 0 { sweepAngle -= 2 * .pi }
        if sweep, sweepAngle < 0 { sweepAngle += 2 * .pi }

        func onEllipse(_ a: Double) -> (x: Double, y: Double) {
            (cosPhi * rx * cos(a) - sinPhi * ry * sin(a) + cx, sinPhi * rx * cos(a) + cosPhi * ry * sin(a) + cy)
        }
        func tangent(_ a: Double) -> (x: Double, y: Double) {
            (-cosPhi * rx * sin(a) - sinPhi * ry * cos(a), -sinPhi * rx * sin(a) + cosPhi * ry * cos(a))
        }
        let segments = max(1, Int(ceil(abs(sweepAngle) / (.pi / 2) - 1e-9)))
        let step = sweepAngle / Double(segments)
        let k = 4.0 / 3.0 * tan(step / 4)
        var theta = startAngle
        for _ in 0..<segments {
            let next = theta + step
            let p1 = onEllipse(theta), p2 = onEllipse(next), d1 = tangent(theta), d2 = tangent(next)
            path.addCurve(
                to: CGPoint(x: p2.x, y: p2.y),
                control1: CGPoint(x: p1.x + k * d1.x, y: p1.y + k * d1.y),
                control2: CGPoint(x: p2.x - k * d2.x, y: p2.y - k * d2.y)
            )
            theta = next
        }
    }
}

// --- the palette -------------------------------------------------------------------------

extension Art {
    /// What the seven painting classes of the page stand for.
    enum Ink {
        case primary, soft, gold, goldSoft, ink
    }

    /// The page's asset palette (its `--asset-*`): the accent for line and fill, a gold that is an
    /// accent here and nowhere else, and an ink that stands in for the background.
    static let primary = Theme.adaptive(0x0f6b5c, 0x4cc2a8)
    static let soft = Theme.adaptive((0x0f6b5c, 0.12), (0x4cc2a8, 0.14))
    static let gold = Theme.adaptive(0xc98614, 0xf3c969)
    static let goldSoft = Theme.adaptive((0xc98614, 0.16), (0xf3c969, 0.18))
    static let ink = Theme.adaptive(0xffffff, 0x171c23)

    static func color(_ ink: Ink) -> Color {
        switch ink {
        case .primary: primary
        case .soft: soft
        case .gold: gold
        case .goldSoft: goldSoft
        case .ink: Art.ink
        }
    }
}

// --- the views ---------------------------------------------------------------------------

/// One of the page's illustrations, as large as it is given room for.
struct Illustration: View {
    let name: Art.Name

    var body: some View {
        Canvas { context, size in
            let scale = min(size.width, size.height) / Art.side
            context.scaleBy(x: scale, y: scale)
            for node in Art.nodes[name] ?? [] {
                node.paint.draw(in: &context, node.path)
            }
        }
        .accessibilityHidden(true)
    }
}

extension ArtNode.Paint {
    fileprivate func draw(in context: inout GraphicsContext, _ path: Path) {
        switch self {
        case .fill(let ink, let opacity):
            context.fill(path, with: .color(Art.color(ink).opacity(opacity)))
        case .stroke(let ink, let width, let opacity, let cap, let join, let dash):
            context.stroke(path, with: .color(Art.color(ink).opacity(opacity)), style: StrokeStyle(lineWidth: width, lineCap: cap, lineJoin: join, dash: dash))
        }
    }
}

/// An illustration in the tile the page puts round it: a soft tint with a hairline border.
struct ArtBadge: View {
    let name: Art.Name
    /// The tile's side.
    var side: CGFloat
    /// The illustration's side, centred in the tile.
    var art: CGFloat
    var radius: CGFloat
    var background: Color = Theme.accentSoft
    var bordered = true

    var body: some View {
        Illustration(name: name)
            .frame(width: art, height: art)
            .frame(width: side, height: side)
            .background(background, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay {
                if bordered {
                    RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(Theme.line, lineWidth: 1)
                }
            }
    }
}

import SwiftUI
import UIKit

/// The web page's palette, with its light and dark variants, and its type.
enum Theme {
    static func adaptive(_ light: UInt32, _ dark: UInt32) -> Color {
        Color(uiColor: UIColor { traits in
            traits.userInterfaceStyle == .dark ? UIColor(hex: dark) : UIColor(hex: light)
        })
    }

    /// The same, each with how opaque it is.
    static func adaptive(_ light: (UInt32, CGFloat), _ dark: (UInt32, CGFloat)) -> Color {
        Color(uiColor: UIColor { traits in
            let (hex, alpha) = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(hex: hex).withAlphaComponent(alpha)
        })
    }

    static let background = adaptive(0xf3f2ee, 0x0f1318)
    static let surface = adaptive(0xffffff, 0x171c23)
    static let surfaceSunken = adaptive(0xebeae4, 0x10141a)
    static let ink = adaptive(0x141a22, 0xe7eaee)
    static let ink2 = adaptive(0x4a5563, 0xaab3bf)
    static let ink3 = adaptive(0x7b8795, 0x7d8794)
    static let line = adaptive(0xdcdad3, 0x272e37)
    static let lineStrong = adaptive(0xc2bfb5, 0x3a434e)
    static let accent = adaptive(0x0f6b5c, 0x4cc2a8)
    static let accentHover = adaptive(0x0b564a, 0x72d4be)
    /// Text on the accent: white on the dark green, near-black on the mint.
    static let onAccent = adaptive(0xffffff, 0x0b1412)
    static let accentSoft = adaptive(0xe2f0ec, 0x15302b)
    static let danger = adaptive(0xb3261e, 0xff8f86)
    static let onDanger = adaptive(0xffffff, 0x1c0a08)
    static let dangerSoft = adaptive(0xfdecea, 0x3a1c1a)
    static let dangerLine = adaptive(0xe8b4b0, 0x6b3230)
    static let warn = adaptive(0x8a5a00, 0xf3c969)
    static let warnSoft = adaptive(0xfff3d4, 0x3a2f12)
    static let info = adaptive(0x1d4ed8, 0x93b1ff)
    static let infoSoft = adaptive(0xe8edfd, 0x1b2540)
    static let ok = accent
    static let okSoft = accentSoft

    /// The sending stage is dark in both appearances: a bright code on black films best.
    static let stage = Color(hex: 0x0b0f14)
    static let stageInk = Color(hex: 0xe9edf3)
    static let stageInk2 = Color(hex: 0x9aa6b4)
    static let stageWarn = Color(hex: 0xf3c969)

    static let radius: CGFloat = 10
    static let radiusLG: CGFloat = 16

    static let mono = Font.system(.body, design: .monospaced)
    static let monoSmall = Font.system(.footnote, design: .monospaced)
    static let monoLarge = Font.system(.title2, design: .monospaced).weight(.bold)
}

extension UIColor {
    convenience init(hex: UInt32) {
        self.init(
            red: CGFloat((hex >> 16) & 0xff) / 255,
            green: CGFloat((hex >> 8) & 0xff) / 255,
            blue: CGFloat(hex & 0xff) / 255,
            alpha: 1
        )
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(uiColor: UIColor(hex: hex))
    }
}

extension View {
    /// A card as the page draws it: white (or its dark equivalent) with a soft shadow.
    func cardShadow() -> some View {
        shadow(color: Color(hex: 0x141a22).opacity(0.06), radius: 10, x: 0, y: 6)
    }
}

// --- shared pieces of the interface -------------------------------------------------

enum CalloutKind {
    case info, ok, warn, danger
}

/// A coloured box with an icon and a sentence: a warning, a confirmation, a remark.
struct Callout: View {
    let kind: CalloutKind
    let text: String

    private var foreground: Color {
        switch kind {
        case .info: Theme.info
        case .ok: Theme.ok
        case .warn: Theme.warn
        case .danger: Theme.danger
        }
    }

    private var background: Color {
        switch kind {
        case .info: Theme.infoSoft
        case .ok: Theme.okSoft
        case .warn: Theme.warnSoft
        case .danger: Theme.dangerSoft
        }
    }

    private var icon: String {
        switch kind {
        case .info: Icon.info
        case .ok: Icon.checkCircle
        case .warn: Icon.alertTriangle
        case .danger: Icon.alertOctagon
        }
    }

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: icon).foregroundStyle(foreground)
            Text(text).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
        }
        .font(.footnote)
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(background, in: RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
    }
}

enum ChipKind {
    case neutral, warn, ok
}

/// A small label on an item: unencrypted, to verify, verified.
struct Chip: View {
    let text: String
    let kind: ChipKind

    private var foreground: Color {
        switch kind {
        case .neutral: Theme.ink2
        case .warn: Theme.warn
        case .ok: Theme.ok
        }
    }

    private var background: Color {
        switch kind {
        case .neutral: Theme.surfaceSunken
        case .warn: Theme.warnSoft
        case .ok: Theme.okSoft
        }
    }

    var body: some View {
        Text(text)
            .font(.caption2.weight(.semibold))
            .foregroundStyle(foreground)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(background, in: Capsule())
    }
}

/// A button that needs a second tap to act, as the page's "confirm delete" does.
struct ArmedButton: View {
    let label: String
    let confirmLabel: String
    let role: ButtonRole?
    let action: () -> Void
    @State private var armed = false

    var body: some View {
        Button(role: role) {
            if armed {
                action()
                armed = false
            } else {
                armed = true
                Task { @MainActor in
                    try? await Task.sleep(nanoseconds: 3_000_000_000)
                    armed = false
                }
            }
        } label: {
            Label(armed ? confirmLabel : label, systemImage: armed ? Icon.checkCircle : Icon.trash)
                .font(.footnote.weight(armed ? .semibold : .regular))
        }
        .buttonStyle(.bordered)
        .tint(role == .destructive ? Theme.danger : Theme.accent)
    }
}

/// The brand mark, the page's own: a dark tile carrying the three corners of a code and, where
/// the code's data would be, a flash of light. A heliograph, in a square.
struct BrandMark: View {
    var size: CGFloat = 28

    var body: some View {
        BrandArt()
            .scaleEffect(size / 64)
            .frame(width: size, height: size)
    }
}

/// The mark in the page's own 64×64 coordinates (its favicon.svg).
private struct BrandArt: View {
    private enum Palette {
        static let tile = [Color(hex: 0x0b141c), Color(hex: 0x11222b), Color(hex: 0x0c1821)]
        static let teal = Color(hex: 0x6ee2c8)
        static let tealDeep = Color(hex: 0x3eb49b)
        static let sun = [Color(hex: 0xfff3c4), Color(hex: 0xf3c969), Color(hex: 0xdfa233)]
        static let gold = Color(hex: 0xf3c969)
    }

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 14, style: .circular).fill(diagonal(Palette.tile))
            // A glow: gold at the centre, turning to teal.
            Circle()
                .fill(RadialGradient(
                    colors: [Palette.gold.opacity(0.34), Palette.teal.opacity(0.16), Palette.teal.opacity(0)],
                    center: .center, startRadius: 0, endRadius: 48 * 0.48
                ))
                .frame(width: 48, height: 48)
            RoundedRectangle(cornerRadius: 13.25, style: .circular)
                .stroke(diagonal([Palette.teal.opacity(0.45), Palette.teal.opacity(0.14), Palette.gold.opacity(0.32)]), lineWidth: 1.5)
                .frame(width: 58.5, height: 58.5)
            ForEach(0..<3, id: \.self) { finder in corner(finder) }
            pip(40, 40, opacity: 0.65)
            pip(48.5, 40, opacity: 0.9)
            pip(40, 48.5, opacity: 0.9)
            pip(48.5, 48.5, opacity: 1)
            BrandFlash().fill(diagonal(Palette.sun))
            Circle().fill(Color(hex: 0xfff9e6)).frame(width: 8.2, height: 8.2)
            Circle().fill(.white).frame(width: 3.8, height: 3.8)
        }
        .frame(width: 64, height: 64)
    }

    /// A gradient from one corner to the other, across whatever it paints.
    private func diagonal(_ colors: [Color]) -> LinearGradient {
        LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    /// A corner of a code: a square within a square, at the top left, top right or bottom left.
    private func corner(_ index: Int) -> some View {
        let origins = [CGPoint(x: 10, y: 10), CGPoint(x: 40, y: 10), CGPoint(x: 10, y: 40)]
        return ZStack {
            RoundedRectangle(cornerRadius: 3, style: .circular).stroke(diagonal([Palette.teal, Palette.tealDeep]), lineWidth: 2.5)
            RoundedRectangle(cornerRadius: 1.2, style: .circular).fill(diagonal([Palette.teal, Palette.tealDeep])).frame(width: 5, height: 5)
        }
        .frame(width: 14, height: 14)
        .position(x: origins[index].x + 7, y: origins[index].y + 7)
    }

    /// A module of the code's data, at the bottom right.
    private func pip(_ x: Double, _ y: Double, opacity: Double) -> some View {
        RoundedRectangle(cornerRadius: 1.4, style: .circular)
            .fill(diagonal([Palette.teal, Palette.tealDeep]).opacity(opacity))
            .frame(width: 5.5, height: 5.5)
            .position(x: x + 2.75, y: y + 2.75)
    }
}

/// The four-pointed flash at the centre of the mark: the page's own path, on its grid.
private struct BrandFlash: Shape {
    private static let flash = (try? SVGPath.read("M32 12.5 Q33.6 30.4 51.5 32 Q33.6 33.6 32 51.5 Q30.4 33.6 12.5 32 Q30.4 30.4 32 12.5 Z")) ?? Path()

    func path(in rect: CGRect) -> Path {
        Self.flash.applying(CGAffineTransform(scaleX: rect.width / 64, y: rect.height / 64))
    }
}

/// A rounded card with the page's padding.
struct Card<Content: View>: View {
    @ViewBuilder let content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            content
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.radiusLG, style: .continuous))
        .cardShadow()
    }
}

/// The three assurances under the header: offline, in memory, destroyed on close.
struct StatusBar: View {
    var compact = false
    @Environment(AppModel.self) private var app
    var body: some View {
        Group {
            if compact {
                HStack(spacing: 6) {
                    Circle().fill(Theme.ok).frame(width: 6, height: 6)
                    Text(app.t("status.ok")).lineLimit(1)
                    Circle().fill(Theme.ok).frame(width: 6, height: 6).padding(.leading, 6)
                    Text(app.t("status.memory")).lineLimit(1)
                }
            } else {
                HStack(spacing: 16) {
                    item("status.ok")
                    item("status.memory")
                    item("status.volatile")
                }
            }
        }
        .font(.caption)
        .foregroundStyle(Theme.ink2)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func item(_ key: String) -> some View {
        HStack(spacing: 6) {
            Circle().fill(Theme.ok).frame(width: 6, height: 6)
            Text(app.t(key)).lineLimit(1).minimumScaleFactor(0.8)
        }
    }
}

/// Four bars that fill with the strength of a passphrase.
struct StrengthMeter: View {
    let score: Int
    let label: String
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 4) {
                ForEach(0..<4, id: \.self) { i in
                    Capsule()
                        .fill(i < score ? color : Theme.line)
                        .frame(height: 5)
                }
            }
            Text(label).font(.caption).foregroundStyle(Theme.ink2)
        }
        .accessibilityElement(children: .combine)
    }

    private var color: Color {
        switch score {
        case 0, 1: Theme.danger
        case 2: Theme.warn
        case 3, 4: Theme.ok
        default: Theme.line
        }
    }
}

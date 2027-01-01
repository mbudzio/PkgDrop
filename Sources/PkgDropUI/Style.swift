import AppKit
import PkgDropCore
import SwiftUI

/// A color from the asset catalog. Where the catalog isn't bundled (tests, `swift run`) the same values are used from code.
struct Token {
    let ns: NSColor

    init(_ name: String, light: (UInt32, Double), dark: (UInt32, Double)) {
        func rgb(_ v: (UInt32, Double)) -> NSColor {
            NSColor(srgbRed: CGFloat((v.0 >> 16) & 0xFF) / 255, green: CGFloat((v.0 >> 8) & 0xFF) / 255, blue: CGFloat(v.0 & 0xFF) / 255, alpha: v.1)
        }
        ns = NSColor(named: name, bundle: .main) ?? NSColor(name: nil) { $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? rgb(dark) : rgb(light) }
    }

    var color: Color { Color(nsColor: ns) }
}

extension Color {
    static let page = Token.page.color          // window
    static let surface = Token.surface.color    // cards, fields, controls
    static let elevated = Token.elevated.color  // sidebar, raised areas
    static let ink = Token.ink.color
    static let mute = Token.mute.color
    static let rule = Token.rule.color
    static let edge = Token.edge.color          // control border
    static let act = Token.act.color
    static let warn = Token.warn.color
    static let good = Token.good.color
    static let bad = Token.bad.color
    static let warnText = Token.warnText.color
    static let goodText = Token.goodText.color
    static let faint = mute.opacity(0.7)
    static let soft = act.opacity(0.10)
    static let warnSoft = warn.opacity(0.12)
    static let badSoft = bad.opacity(0.12)
    static let slot = ink.opacity(0.12)         // progress track
}

struct Primary: ButtonStyle {
    var height: CGFloat = 30
    @Environment(\.isEnabled) private var on
    func makeBody(configuration c: Configuration) -> some View {
        c.label.fontWeight(.medium).foregroundColor(Color(nsColor: .white)).lineLimit(1).fixedSize().padding(.horizontal, height > 36 ? 20 : 12).frame(height: height)
            .background(RoundedRectangle(cornerRadius: 7).fill(Color.act)).opacity(on ? (c.isPressed ? 0.75 : 1) : 0.4).contentShape(Rectangle())
    }
}

struct Secondary: ButtonStyle {
    var height: CGFloat = 30
    var danger = false
    @Environment(\.isEnabled) private var on
    func makeBody(configuration c: Configuration) -> some View {
        c.label.foregroundColor(danger ? .bad : .ink).lineLimit(1).fixedSize().padding(.horizontal, height > 36 ? 18 : 11).frame(height: height)
            .background(RoundedRectangle(cornerRadius: 7).fill(c.isPressed ? Color.elevated : Color.surface))
            .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(Color.edge))
            .opacity(on ? 1 : 0.45).contentShape(Rectangle())
    }
}

struct Plain: ButtonStyle {
    @Environment(\.isEnabled) private var on
    func makeBody(configuration c: Configuration) -> some View {
        c.label.foregroundColor(.act).opacity(on ? (c.isPressed ? 0.6 : 1) : 0.4).frame(minHeight: 24).contentShape(Rectangle())
    }
}

struct Field: TextFieldStyle {
    func _body(configuration: TextField<Self._Label>) -> some View {
        configuration.textFieldStyle(.plain).foregroundColor(.ink).padding(.horizontal, 10).frame(height: 30)
            .background(RoundedRectangle(cornerRadius: 7).fill(Color.surface))
            .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(Color.edge))
    }
}

extension View {
    /// A white (or raised, in dark mode) card with a hairline border.
    func card(_ radius: CGFloat = 10) -> some View {
        background(RoundedRectangle(cornerRadius: radius).fill(Color.surface)).overlay(RoundedRectangle(cornerRadius: radius).strokeBorder(Color.rule))
    }
}

/// Thin progress track in the system accent.
struct Bar: View {
    var value: Double
    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.slot)
                Capsule().fill(Color.act).frame(width: max(value > 0 ? 10 : 0, g.size.width * min(1, value)))
            }
        }
        .frame(height: 6)
        .accessibilityElement()
        .accessibilityLabel(Text(tr("Postęp", "Progress")))
        .accessibilityValue(Text("\(Int(value * 100))%"))
    }
}

struct Dot: View {
    var on: Bool
    var body: some View {
        Circle().fill(on ? Color.good : Color.warn).frame(width: 8, height: 8).accessibilityHidden(true)
    }
}

/// The package shown where files can be dropped.
struct DropMark: View {
    var over = false
    var size: CGFloat = 52
    var body: some View {
        Image(systemName: "shippingbox.fill").font(.system(size: size * 0.82)).foregroundStyle(Color.mute.opacity(0.75))
            .overlay(alignment: .bottomTrailing) {
                Image(systemName: "arrow.down.circle.fill").font(.system(size: size * 0.42)).symbolRenderingMode(.palette)
                    .foregroundStyle(Color(nsColor: .white), Color.act)
                    .background(Circle().fill(Color.surface).padding(-2)).offset(x: size * 0.1, y: size * 0.06)
            }
            .frame(width: size, height: size).offset(y: over ? 5 : 0)
            .animation(NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? nil : .easeOut(duration: 0.15), value: over)
            .accessibilityHidden(true)
    }
}

enum Art {
    /// The tray from the menu bar. A system symbol stands in where the catalog isn't bundled.
    static let tray: NSImage = {
        let i = Bundle.main.image(forResource: "MenuBarIcon") ?? NSImage(systemSymbolName: "tray.and.arrow.down", accessibilityDescription: nil) ?? NSImage()
        i.isTemplate = true
        return i
    }()
}

/// The app's own icon, for the first setup and About.
struct Brand: View {
    var size: CGFloat
    var body: some View {
        Image(nsImage: NSApplication.shared.applicationIconImage).resizable().interpolation(.high).frame(width: size, height: size).accessibilityHidden(true)
    }
}

struct PkgIcon: View {
    var data: Data?
    var size: CGFloat

    private static let ready = NSCache<NSData, NSImage>()

    /// Decoded once: the list is redrawn twice a second during a transfer.
    private static func image(_ d: Data) -> NSImage? {
        if let i = ready.object(forKey: d as NSData) { return i }
        guard let i = NSImage(data: d) else { return nil }
        ready.setObject(i, forKey: d as NSData)
        return i
    }

    var body: some View {
        Group {
            if let data, let i = PkgIcon.image(data) {
                Image(nsImage: i).resizable().interpolation(.high).aspectRatio(contentMode: .fill)
            } else {
                ZStack {
                    Color.elevated
                    Image(systemName: "shippingbox").font(.system(size: size * 0.38)).foregroundColor(.faint)
                }
            }
        }
        .frame(width: size, height: size).clipShape(RoundedRectangle(cornerRadius: size > 100 ? 10 : 6))
        .overlay(RoundedRectangle(cornerRadius: size > 100 ? 10 : 6).strokeBorder(Color.rule))
        .accessibilityHidden(true)
    }
}

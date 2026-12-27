import AppKit
import PkgDropCore
import SwiftUI

// Native, system-driven palette: semantic macOS colors plus the user's own accent.
// Light and dark, and the accent color, follow the system automatically.
extension Color {
    static let page = Color(nsColor: .windowBackgroundColor)
    static let bar = Color(nsColor: .controlBackgroundColor)
    static let side = Color(nsColor: .controlBackgroundColor)
    static let surface = Color(nsColor: .underPageBackgroundColor)
    static let ink = Color(nsColor: .labelColor)
    static let mute = Color(nsColor: .secondaryLabelColor)
    static let faint = Color(nsColor: .tertiaryLabelColor)
    static let rule = Color(nsColor: .separatorColor)
    static let field = Color(nsColor: .tertiaryLabelColor)
    static let edge = Color(nsColor: .separatorColor)
    static let act = Color(nsColor: .controlAccentColor)
    static let link = Color(nsColor: .linkColor)
    static let soft = Color(nsColor: .unemphasizedSelectedContentBackgroundColor)
    static let good = Color(nsColor: .systemGreen)
    static let bad = Color(nsColor: .systemRed)
    static let goodSoft = Color(nsColor: .systemGreen).opacity(0.14)
    static let badSoft = Color(nsColor: .systemRed).opacity(0.14)
    static let slot = Color(nsColor: .quaternaryLabelColor)
    static let fill = Color(nsColor: .controlAccentColor)
}

struct Primary: ButtonStyle {
    var height: CGFloat = 32
    @Environment(\.isEnabled) private var on
    func makeBody(configuration c: Configuration) -> some View {
        c.label.fontWeight(.medium).foregroundColor(Color(nsColor: .white)).padding(.horizontal, height > 36 ? 20 : 14).frame(height: height)
            .background(RoundedRectangle(cornerRadius: 6).fill(Color.act)).opacity(on ? (c.isPressed ? 0.75 : 1) : 0.4).contentShape(Rectangle())
    }
}

struct Secondary: ButtonStyle {
    var height: CGFloat = 32
    var danger = false
    @Environment(\.isEnabled) private var on
    func makeBody(configuration c: Configuration) -> some View {
        c.label.foregroundColor(danger ? .bad : .ink).padding(.horizontal, height > 36 ? 18 : 12).frame(height: height)
            .background(RoundedRectangle(cornerRadius: 6).fill(c.isPressed ? Color.rule.opacity(0.4) : Color.page))
            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Color.edge))
            .opacity(on ? 1 : 0.4).contentShape(Rectangle())
    }
}

struct Plain: ButtonStyle {
    func makeBody(configuration c: Configuration) -> some View {
        c.label.foregroundColor(.act).opacity(c.isPressed ? 0.6 : 1).frame(minHeight: 26).contentShape(Rectangle())
    }
}

struct Field: TextFieldStyle {
    func _body(configuration: TextField<Self._Label>) -> some View {
        configuration.textFieldStyle(.plain).foregroundColor(.ink).padding(.horizontal, 10).frame(height: 32)
            .background(RoundedRectangle(cornerRadius: 6).fill(Color.page))
            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Color.field))
    }
}

/// Thin progress track in the system accent.
struct Bar: View {
    var value: Double
    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.slot)
                Capsule().fill(Color.fill).frame(width: max(value > 0 ? 8 : 0, g.size.width * min(1, value)))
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
        Circle().fill(on ? Color.good : Color.faint).frame(width: 7, height: 7).accessibilityHidden(true)
    }
}

/// App mark: a package dropping into a slot. Uses the system accent.
struct SlotMark: View {
    var over = false
    var body: some View {
        ZStack(alignment: .top) {
            ZStack {
                RoundedRectangle(cornerRadius: 10).fill(Color.act)
                Image(systemName: "arrow.down").font(.system(size: 40, weight: .semibold)).foregroundColor(Color(nsColor: .white))
            }
            .frame(width: 84, height: 104).offset(y: over ? 14 : 0)
            Capsule().fill(Color.slot).frame(width: 300, height: over ? 26 : 18).offset(y: over ? 90 : 95)
        }
        .frame(width: 300, height: 120, alignment: .top)
        .animation(NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? nil : .easeOut(duration: 0.15), value: over)
        .accessibilityHidden(true)
    }
}

/// Compact app logo: a package dropping into a slot. For the sidebar and About.
struct Brand: View {
    var size: CGFloat
    var body: some View {
        ZStack(alignment: .top) {
            RoundedRectangle(cornerRadius: size * 0.22).fill(Color.act)
            Image(systemName: "arrow.down").font(.system(size: size * 0.46, weight: .semibold)).foregroundColor(Color(nsColor: .white))
                .frame(height: size * 0.72, alignment: .center)
            Capsule().fill(Color(nsColor: .white).opacity(0.9)).frame(width: size * 0.56, height: size * 0.09).offset(y: size * 0.74)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

struct PkgIcon: View {
    var data: Data?
    var size: CGFloat
    var body: some View {
        Group {
            if let data, let i = NSImage(data: data) {
                Image(nsImage: i).resizable().interpolation(.high).aspectRatio(contentMode: .fill)
            } else {
                ZStack {
                    Color.surface
                    Image(systemName: "shippingbox").font(.system(size: size * 0.38)).foregroundColor(.faint)
                }
            }
        }
        .frame(width: size, height: size).clipShape(RoundedRectangle(cornerRadius: size > 100 ? 10 : 6))
        .overlay(RoundedRectangle(cornerRadius: size > 100 ? 10 : 6).strokeBorder(Color.rule))
        .accessibilityHidden(true)
    }
}

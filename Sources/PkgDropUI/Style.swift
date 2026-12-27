import AppKit
import PkgDropCore
import SwiftUI

// Fixed dark palette, in the spirit of Transmission. One look, dark only.
private func hex(_ v: UInt32) -> Color {
    Color(.sRGB, red: Double((v >> 16) & 0xFF) / 255, green: Double((v >> 8) & 0xFF) / 255, blue: Double(v & 0xFF) / 255, opacity: 1)
}

extension Color {
    static let page = hex(0x232228)      // window
    static let bar = hex(0x2c2b31)       // toolbar / bars
    static let side = hex(0x2a2930)      // sidebar
    static let surface = hex(0x2c2b33)   // cards / fields back
    static let ink = hex(0xededf0)       // primary text
    static let mute = hex(0x9b9aa3)      // secondary text
    static let faint = hex(0x6f6e77)     // tertiary text
    static let rule = hex(0x37363e)      // hairline
    static let field = hex(0x44434c)     // field border
    static let edge = hex(0x44434c)      // control border
    static let act = hex(0x3b82f6)       // accent (blue)
    static let link = hex(0x5b9bff)      // links
    static let soft = hex(0x27262d)      // active row highlight
    static let good = hex(0x34c759)
    static let bad = hex(0xff6b6b)
    static let goodSoft = hex(0x1a7f4b).opacity(0.22)
    static let badSoft = hex(0xff6b6b).opacity(0.16)
    static let slot = hex(0x35343c)      // progress track
    static let fill = hex(0x3b82f6)      // progress fill
    static let fieldBack = hex(0x1c1b21) // inset field background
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
                Capsule().fill(Color.fill).frame(width: max(value > 0 ? 10 : 0, g.size.width * min(1, value)))
            }
        }
        .frame(height: 7)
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

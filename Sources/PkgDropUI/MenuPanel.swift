import PkgDropCore
import SwiftUI

public struct MenuLabel: View {
    @ObservedObject var model: AppModel
    public init(model: AppModel) { self.model = model }
    public var body: some View {
        Image(nsImage: Art.tray).accessibilityLabel(Text("PkgDrop"))
        if let a = model.active, a.size > 0 { Text("\(Int(a.fraction * 100))%") }
    }
}

public struct MenuPanel: View {
    @ObservedObject var model: AppModel
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismiss) private var dismiss
    public init(model: AppModel) { self.model = model }

    public var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                Dot(on: model.online)
                Text(model.console?.name ?? tr("Brak konsoli", "No console")).font(.system(size: 15, weight: .semibold))
                if model.console != nil { Text(model.online ? tr("połączona", "connected") : tr("nie odpowiada", "not responding")).foregroundColor(.mute) }
            }
            if let a = model.active {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(a.title).font(.system(size: 15, weight: .semibold)).lineLimit(1)
                            Text(a.secondsLeft.map { tr("Zostało ", "") + Texts.left($0) + tr("", " left") } ?? Texts.status(a)).foregroundColor(.mute)
                        }
                        Spacer()
                        Button { model.act { a.state == .paused ? $0.resume(a.id) : $0.pause(a.id) } } label: {
                            Image(systemName: a.state == .paused ? "play.fill" : "pause.fill").frame(width: 34, height: 34).background(RoundedRectangle(cornerRadius: 8).fill(Color.surface)).overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.edge)).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain).disabled(a.state == .connecting).accessibilityLabel(Text(a.state == .paused ? tr("Wznów", "Resume") : tr("Wstrzymaj", "Pause")))
                    }
                    Bar(value: a.fraction)
                    Text("\(Int(a.fraction * 100))%" + (a.speed > 1 ? ", " + Texts.speed(a.speed) : "")).foregroundColor(.mute).monospacedDigit()
                }
                .padding(14).background(RoundedRectangle(cornerRadius: 10).fill(Color.soft))
            }
            Text(tr("Czeka w kolejce: \(model.waiting)", "Waiting in queue: \(model.waiting)")).foregroundColor(.mute)
            VStack(spacing: 0) {
                Divider().overlay(Color.rule).padding(.bottom, 6)
                item(tr("Otwórz PkgDrop", "Open PkgDrop")) { show("main") }
                item(tr("Dodaj pliki", "Add files")) { dismiss(); model.pickFiles() }
                item(tr("Ustawienia", "Settings")) { model.showSettings(); show("main") }
                Divider().overlay(Color.rule).padding(.vertical, 6)
                item(tr("Zakończ PkgDrop", "Quit PkgDrop"), "⌘Q") { NSApp.terminate(nil) }
            }
        }
        .id(model.settings.language).font(.system(size: 14)).foregroundColor(.ink).padding(18).frame(width: 340).background(Color.page)
    }

    private func show(_ id: String) {
        dismiss()
        openWindow(id: id)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func item(_ t: String, _ key: String = "", _ f: @escaping () -> Void) -> some View {
        Button(action: f) {
            HStack { Text(t); Spacer(); Text(key).foregroundColor(.mute) }.frame(minHeight: 32).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

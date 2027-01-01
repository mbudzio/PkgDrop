import AppKit
import PkgDropCore
import PkgDropUI
import SwiftUI

final class Delegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ n: Notification) {
        // One dark look everywhere, including native controls like text fields and menus.
        NSApp.appearance = NSAppearance(named: .darkAqua)
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ a: NSApplication) -> Bool { false }
    func application(_ a: NSApplication, open urls: [URL]) { MainActor.assumeIsolated { AppModel.shared.open(urls) } }
    func applicationShouldTerminate(_ a: NSApplication) -> NSApplication.TerminateReply {
        MainActor.assumeIsolated { AppModel.shared.confirmQuit() ? .terminateNow : .terminateCancel }
    }
    func applicationWillTerminate(_ n: Notification) { MainActor.assumeIsolated { AppModel.shared.shutdown() } }
}

@main
struct PkgDropApp: App {
    @NSApplicationDelegateAdaptor(Delegate.self) private var delegate
    @StateObject private var model = AppModel.shared
    @Environment(\.openWindow) private var openWindow

    var body: some Scene {
        Window("PkgDrop", id: "main") { RootView(model: model) }
            .windowStyle(.hiddenTitleBar)
            .defaultSize(width: 960, height: 640)
            .commands {
                CommandGroup(after: .appInfo) {
                    Button(tr("Sprawdź aktualizacje…", "Check for Updates…")) { model.checkUpdate(manual: true) }
                }
                CommandGroup(replacing: .appSettings) {
                    Button(tr("Ustawienia…", "Settings…")) { openWindow(id: "settings") }.keyboardShortcut(",")
                }
                CommandGroup(replacing: .newItem) {
                    Button(tr("Dodaj pliki…", "Add Files…")) { model.pickFiles() }.keyboardShortcut("o")
                }
            }
        Window(tr("Ustawienia", "Settings"), id: "settings") { SettingsView(model: model) }
            .windowStyle(.hiddenTitleBar)
            .windowResizability(.contentSize)
        MenuBarExtra { MenuPanel(model: model) } label: { MenuLabel(model: model) }
            .menuBarExtraStyle(.window)
    }
}

import AppKit
import PkgDropCore
import PkgDropUI
import SwiftUI

final class Delegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ n: Notification) {
        MainActor.assumeIsolated { AppModel.shared.applyTheme() }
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
            .defaultSize(width: 1080, height: 720)
            .windowResizability(.contentMinSize)
            .commands {
                CommandGroup(after: .appInfo) {
                    Button(tr("Sprawdź aktualizacje…", "Check for Updates…")) { model.checkUpdate(manual: true) }
                }
                CommandGroup(replacing: .appSettings) {
                    Button(tr("Ustawienia…", "Settings…")) { model.showSettings(); openWindow(id: "main") }.keyboardShortcut(",")
                }
                CommandGroup(replacing: .newItem) {
                    Button(tr("Dodaj pliki…", "Add Files…")) { model.pickFiles() }.keyboardShortcut("o")
                }
            }
        MenuBarExtra { MenuPanel(model: model) } label: { MenuLabel(model: model) }
            .menuBarExtraStyle(.window)
    }
}

import AppKit
import SwiftUI
import XCTest
@testable import PkgDropCore
@testable import PkgDropUI

/// Rysuje okna do plików PNG w folderze $SHOTS.
@MainActor
final class UITests: XCTestCase {
    var model: AppModel!
    let out = URL(fileURLWithPath: ProcessInfo.processInfo.environment["SHOTS"] ?? NSTemporaryDirectory() + "shots")

    override func setUp() async throws {
        _ = NSApplication.shared
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        model = AppModel(folder: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString), live: false)
        model.settings.language = .pl
        model.settings.consoles = [Console(name: "PS4 w salonie", ip: "192.168.0.20", firmware: "9.00"), Console(name: "PS4 w sypialni", ip: "192.168.0.24")]
        model.settings.selected = model.settings.consoles[0].id
        model.settings.ready = true
        model.settings.pin = "482913"
        model.online = true
    }

    func shot<V: View>(_ v: V, _ name: String, _ w: CGFloat, _ h: CGFloat, dark: Bool = false) throws {
        let host = NSHostingView(rootView: v)
        let win = NSWindow(contentRect: NSRect(x: 0, y: 0, width: w, height: h), styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        win.titlebarAppearsTransparent = true
        win.titleVisibility = .hidden
        win.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        win.contentView = host
        win.setContentSize(NSSize(width: w, height: h))
        win.orderFront(nil)
        RunLoop.main.run(until: Date().addingTimeInterval(0.6))
        let view = host.superview ?? host
        let rep = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: rep)
        try XCTUnwrap(rep.representation(using: .png, properties: [:])).write(to: out.appendingPathComponent(name + ".png"))
        win.orderOut(nil)
    }

    func item(_ t: String, _ k: PkgKind, _ v: String, _ size: Int64, _ s: ItemState, fw: String = "", id: String = "HB0000000") -> QueueItem {
        var i = QueueItem()
        i.id = UUID().uuidString; i.file = t.replacingOccurrences(of: " ", with: "_") + ".pkg"; i.state = s; i.size = size
        i.info.title = t; i.info.kind = k; i.info.version = v; i.info.titleID = id; i.info.firmware = fw
        return i
    }

    // Real, open-source PS4 homebrew apps (not games), so the sample looks like the honest use case.
    func demo() -> [QueueItem] {
        var a = item("RetroArch", .app, "1.19.0", 268_000_000, .sending, id: "RETROARCH")
        a.bytes = 166_000_000; a.speed = 41_000_000
        let b = item("RetroArch", .patch, "1.19.1", 42_000_000, .waiting, id: "RETROARCH")
        var c = item("FPKGi", .app, "1.0.6", 0, .failed, id: "FPKGI1337")
        c.isLink = true; c.error = Problem("Pod tym linkiem nie ma pliku. Sprawdź adres.", "There's no file at this link. Check the address.")
        var d = item("Itemzflow", .app, "4.6", 96_000_000, .held, fw: "11.00", id: "ITEMZFL00")
        d.error = Problem("Wymaga systemu 11.00, a ta konsola ma 9.00. Może się nie uruchomić.", "Needs system 11.00, but this console has 9.00. It may not run.")
        return [a, b, c, d, item("Apollo Save Tool", .app, "2.5.0", 31_000_000, .done, id: "APOL00004")]
    }

    func testWindows() throws {
        try shot(RootView(model: model), "2-pusto", 960, 640)
        model.items = demo()
        model.selection = model.items[0].id
        try shot(RootView(model: model), "1-kolejka", 960, 640)
        try shot(RootView(model: model), "1-kolejka-ciemny", 960, 640, dark: true)
        model.settings.language = .en
        try shot(RootView(model: model), "readme-main", 960, 640)
        model.settings.language = .pl
        try shot(MenuPanel(model: model), "5-pasek", 340, 400)
        let all = model.items
        var game = item("Górski Szlak", .game, "1.00", 24_000_000_000, .failed, id: "GRA000001")
        game.error = Problem("Na PS4 brakuje miejsca.", "The PS4 is out of storage space.")
        var patch = item("Górski Szlak", .patch, "1.04", 1_200_000_000, .waiting, id: "GRA000001"); patch.blocked = true
        var parked = item("Itemzflow", .app, "4.6", 96_000_000, .parked); parked.bytes = 40_000_000
        model.items = [all[0], game, parked, all[1], patch, all[4]]
        model.items[0].state = .paused; model.items[0].speed = 0; model.items[0].canSkip = true
        try shot(RootView(model: model), "1-kolejka-pauza", 960, 700)
        model.items = [all[4]]
        try shot(RootView(model: model), "1-kolejka-wyslane", 960, 560)
        model.items = all
        model.items[0].state = .paused; model.items[0].speed = 0
        model.items[0].note = Problem("Instalator na PS4 nie odpowiada. Pobieranie może trwać dalej w tle.", "The installer on the PS4 isn't responding. The download may continue in the background.")
        model.selection = model.items[3].id
        model.settings.language = .en
        try shot(RootView(model: model), "1-kolejka-en", 820, 560)
        model.settings.language = .pl
        model.settings.phone = true
        try model.remote.start(ports: [0])
        for (p, n) in [(SettingsView.Page.general, "ogolne"), (.consoles, "konsole"), (.phone, "telefon"), (.alerts, "powiadomienia"), (.log, "dziennik"), (.about, "oprogramie")] {
            try shot(SettingsView(model: model, page: p), "4-" + n, 820, 580)
        }
        model.settings.ready = false
        try shot(RootView(model: model), "3-start-1", 960, 640)
        model.found = ["192.168.0.20", "192.168.0.24"]
        try shot(StartView(model: model, step: 1).frame(width: 960, height: 640).background(Color.page), "3-start-2", 960, 640)
        model.found = []
        try shot(StartView(model: model, step: 1).frame(width: 820, height: 560).background(Color.page), "3-start-2-brak", 820, 560)
        try shot(StartView(model: model, step: 2).frame(width: 960, height: 640).background(Color.page), "3-start-3", 960, 640)
        try PhonePage.html(signedIn: true).write(to: out.appendingPathComponent("telefon.html"), atomically: true, encoding: .utf8)
        try PhonePage.html(signedIn: false).write(to: out.appendingPathComponent("telefon-pin.html"), atomically: true, encoding: .utf8)
        Language.system.activate()
    }

    func testSettingsSurviveMissingFields() throws {
        let s = try JSONDecoder().decode(Settings.self, from: Data(#"{"consoles":[],"phone":true}"#.utf8))
        XCTAssertTrue(s.phone)
        XCTAssertTrue(s.notifyDone)
    }

    func testConsoleCheck() {
        XCTAssertNil(ConsoleCheck.problem(ip: "192.168.0.20", firmware: ""))
        XCTAssertNotNil(ConsoleCheck.problem(ip: "8.8.8.8", firmware: ""))
        XCTAssertNotNil(ConsoleCheck.problem(ip: "192.168.0.300", firmware: ""))
        XCTAssertNotNil(ConsoleCheck.problem(ip: "192.168.0.20", firmware: "x"))
        XCTAssertEqual(ConsoleCheck.clean("9"), "")
        XCTAssertEqual(ConsoleCheck.clean("9.0"), "9.00")
        XCTAssertEqual(ConsoleCheck.clean("11,00"), "11.00")
    }
}

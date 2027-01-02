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
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        AppModel.version = try String(contentsOf: root.appendingPathComponent("VERSION"), encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)
        NSApp.applicationIconImage = NSImage(contentsOf: root.appendingPathComponent("App/AppIcon.icns"))
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        model = AppModel(folder: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString), live: false)
        model.settings.language = .pl
        model.settings.consoles = [Console(name: "PS4 w salonie", ip: "192.168.0.20", firmware: "9.00"), Console(name: "PS4 w sypialni", ip: "192.168.0.24")]
        model.settings.selected = model.settings.consoles[0].id
        model.settings.ready = true
        model.settings.pin = "482913"
        model.online = true
        model.checked = true
        model.serverPort = 8090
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
        for dark in [false, true] {
            let s = dark ? "-ciemny" : ""
            model.items = []
            try shot(RootView(model: model), "2-pusto" + s, 960, 620, dark: dark)
            model.items = demo()
            try shot(RootView(model: model), "1-kolejka" + s, 1080, 720, dark: dark)
            model.online = false
            try shot(RootView(model: model), "1-rozlaczona" + s, 960, 620, dark: dark)
            model.online = true
        }
        model.settings.language = .en
        try shot(RootView(model: model), "readme-main", 1080, 720, dark: true)
        try shot(RootView(model: model), "readme-light", 1080, 720)
        model.settings.language = .pl
        try shot(MenuPanel(model: model), "5-pasek", 340, 400)
        try shot(MenuPanel(model: model), "5-pasek-ciemny", 340, 400, dark: true)
        let all = model.items
        var game = item("Górski Szlak", .game, "1.00", 24_000_000_000, .failed, id: "GRA000001")
        game.error = Problem("Na PS4 brakuje miejsca.", "The PS4 is out of storage space.")
        var patch = item("Górski Szlak", .patch, "1.04", 1_200_000_000, .waiting, id: "GRA000001"); patch.blocked = true
        var parked = item("Itemzflow", .app, "4.6", 96_000_000, .parked); parked.bytes = 40_000_000
        model.items = [all[0], game, parked, all[1], patch, all[4]]
        model.items[0].state = .paused; model.items[0].speed = 0; model.items[0].canSkip = true
        try shot(RootView(model: model), "1-kolejka-pauza", 960, 760, dark: true)
        model.items = [all[4]]
        try shot(RootView(model: model), "1-kolejka-wyslane", 960, 620)
        model.items = all
        model.items[0].state = .paused; model.items[0].speed = 0
        model.items[0].note = Problem("Instalator na PS4 nie odpowiada. Pobieranie może trwać dalej w tle.", "The installer on the PS4 isn't responding. The download may continue in the background.")
        model.settings.language = .en
        try shot(RootView(model: model), "1-kolejka-en", 960, 620)
        model.settings.language = .pl
        model.settings.phone = true
        try model.remote.start(ports: [0])
        model.items[1].fromPhone = true
        model.settings.tokens = ["x"]
        for dark in [false, true] {
            let s = dark ? "-ciemny" : ""
            for (p, n) in [(Page.phone, "telefon"), (.log, "dziennik"), (.about, "oprogramie")] {
                model.page = p
                try shot(RootView(model: model), "4-" + n + s, 960, 620, dark: dark)
            }
            model.page = .settings
            for (p, n) in [(SettingsTab.general, "ogolne"), (.consoles, "konsole"), (.alerts, "powiadomienia")] {
                model.tab = p
                try shot(RootView(model: model), "4-" + n + s, 960, 620, dark: dark)
            }
        }
        model.page = .queue
        model.update = Update(version: "9.9", notes: "", page: URL(string: "https://example.com")!, zip: URL(string: "https://example.com")!, sha256: nil)
        try shot(RootView(model: model), "1-aktualizacja", 960, 620, dark: true)
        model.update = nil
        model.settings.readsSpace = true
        model.storage = Storage(volumes: [.init(path: "/user", total: 408_485_543_936, free: 74_515_877_888)])
        let was = model.items
        model.items = []
        try shot(RootView(model: model), "8-miejsce", 960, 620)
        model.items = was
        try shot(RootView(model: model), "8-miejsce-ciemny", 960, 620, dark: true)
        model.readingSpace = true
        try shot(RootView(model: model), "8-sprawdza", 960, 620, dark: true)
        model.readingSpace = false
        let fits = model.items
        var big = item("Górski Szlak", .game, "1.00", 92_000_000_000, .waiting, id: "GRA000001"); big.info.title = "Górski Szlak"
        model.items = [big]
        try shot(RootView(model: model), "8-za-duzo", 960, 620)
        model.items = []
        model.storage = nil
        try shot(RootView(model: model), "8-brak", 960, 620, dark: true)
        model.storage = Storage(volumes: [.init(path: "/user", total: 408_485_543_936, free: 74_515_877_888), .init(path: "/mnt/ext0", total: 1_900_000_000_000, free: 1_187_840_000_000)])
        model.online = false
        try shot(RootView(model: model), "8-zewnetrzny", 960, 620, dark: true)
        model.online = true
        model.items = fits
        model.settings.readsSpace = false
        let before = model.items
        model.items[0].state = .sending; model.items[0].note = nil; model.items[0].speed = 3_900_000; model.items[0].background = true
        try shot(RootView(model: model), "1-w-tle", 960, 620, dark: true)
        model.items[0].background = false; model.items[0].installing = true
        try shot(RootView(model: model), "1-instaluje", 960, 620)
        model.items = before
        model.settings.ready = false
        try shot(RootView(model: model), "3-start-1", 960, 640, dark: true)
        model.found = ["192.168.0.20", "192.168.0.24"]
        try shot(StartView(model: model, step: 1).frame(width: 960, height: 640).background(Color.page), "3-start-2", 960, 640)
        model.found = []
        try shot(StartView(model: model, step: 1).frame(width: 820, height: 560).background(Color.page), "3-start-2-brak", 820, 560)
        try shot(StartView(model: model, step: 2).frame(width: 960, height: 640).background(Color.page), "3-start-3", 960, 640)
        try PhonePage.html(signedIn: true).write(to: out.appendingPathComponent("telefon.html"), atomically: true, encoding: .utf8)
        try PhonePage.html(signedIn: false).write(to: out.appendingPathComponent("telefon-pin.html"), atomically: true, encoding: .utf8)
        Language.system.activate()
    }

    private func find<T: NSView>(_ t: T.Type, in v: NSView) -> T? {
        if let f = v as? T { return f }
        for s in v.subviews { if let f = find(t, in: s) { return f } }
        return nil
    }

    /// The field as it was up to 2.2.1, to compare with.
    private struct OldField: View {
        @State var link = ""
        var body: some View {
            TextField("", text: $link, prompt: Text("Link")).textFieldStyle(.plain).foregroundColor(.ink).font(.system(size: 15))
                .padding(.horizontal, 12).frame(width: 360, height: 40).background(Color.page).frame(maxWidth: .infinity, maxHeight: .infinity).background(Color.surface)
        }
    }

    /// Pastes like ⌘V does, draws the window and returns the editor's text, the seconds it took and how many pixels of the field have the text's color.
    private func paste<V: View>(_ s: String, into v: V, _ name: String, _ w: CGFloat, _ h: CGFloat, dark: Bool) throws -> (String, Double, Int) {
        let win = NSWindow(contentRect: NSRect(x: 0, y: 0, width: w, height: h), styleMask: [.titled, .fullSizeContentView], backing: .buffered, defer: false)
        win.isReleasedWhenClosed = false
        win.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        let host = NSHostingView(rootView: v)
        win.contentView = host
        win.setContentSize(NSSize(width: w, height: h))
        win.makeKeyAndOrderFront(nil)
        RunLoop.main.run(until: Date().addingTimeInterval(0.5))
        let field = try XCTUnwrap(find(NSTextField.self, in: host))
        XCTAssertTrue(win.makeFirstResponder(field))
        let editor = try XCTUnwrap(field.currentEditor() as? NSTextView)
        NSPasteboard.general.clearContents()
        // A browser copies black, formatted text next to the plain one.
        let rich = NSAttributedString(string: s, attributes: [.foregroundColor: dark ? NSColor.black : NSColor.white])
        NSPasteboard.general.writeObjects([rich])
        let start = Date()
        editor.paste(nil)
        host.layoutSubtreeIfNeeded()
        host.displayIfNeeded()
        let took = Date().timeIntervalSince(start)
        RunLoop.main.run(until: Date().addingTimeInterval(0.5))
        let box = field.convert(field.bounds, to: host)
        let rep = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: box))
        host.cacheDisplay(in: box, to: rep)
        var lit = 0
        for x in 0..<rep.pixelsWide { for y in 0..<rep.pixelsHigh {
            guard let c = rep.colorAt(x: x, y: y)?.usingColorSpace(.sRGB), c.alphaComponent > 0.5 else { continue }
            if dark ? c.brightnessComponent > 0.75 : c.brightnessComponent < 0.35 { lit += 1 }
        } }
        let all = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: all)
        try XCTUnwrap(all.representation(using: .png, properties: [:])).write(to: out.appendingPathComponent(name + ".png"))
        let text = editor.string
        win.orderOut(nil)
        return (text, took, lit)
    }

    func testPastedLinkIsVisible() throws {
        let short = "https://example.com/files/RetroArch_1.19.pkg"
        let long = "https://example.com/files/" + String(repeating: "a1b2c3d4", count: 400) + "/RetroArch_1.19.pkg?token=" + String(repeating: "x9", count: 300)
        model.items = demo()
        for dark in [true, false] {
            let t = dark ? "-ciemny" : ""
            for (n, s) in [("krotki", short), ("dlugi", long), ("linia", "\n" + short + "\n")] {
                let old = try paste(s, into: OldField(), "7-stare-" + n + t, 480, 120, dark: dark)
                print("PASTE old \(n)\(t): \(Int(old.1 * 1000)) ms, \(old.2) px")
                let new = try paste(s, into: RootView(model: model), "7-link-" + n + t, 1080, 720, dark: dark)
                print("PASTE new \(n)\(t): \(Int(new.1 * 1000)) ms, \(new.2) px")
                XCTAssertEqual(new.0, n == "dlugi" ? long : short)
                XCTAssertGreaterThan(new.2, 200, n + t)
                XCTAssertLessThan(new.1, 0.5, n + t)
            }
            let form = try paste(short, into: LinkForm(model: model).padding(18).frame(width: 440).background(Color.surface), "7-okienko" + t, 440, 110, dark: dark)
            XCTAssertEqual(form.0, short)
            XCTAssertGreaterThan(form.2, 200)
        }
    }

    func testLinkCleaning() {
        XCTAssertEqual(LinkField.clean(" \n\r\n  https://a.b/c.pkg \nsecond"), "https://a.b/c.pkg")
        XCTAssertEqual(LinkField.clean(" \n "), "")
    }

    func testSettingsSurviveMissingFields() throws {
        let s = try JSONDecoder().decode(Settings.self, from: Data(#"{"consoles":[],"phone":true}"#.utf8))
        XCTAssertTrue(s.phone)
        XCTAssertTrue(s.notifyDone)
    }

    func testFileCounts() {
        Language.pl.activate()
        XCTAssertEqual([1, 2, 5, 12, 22, 25].map(Texts.files), ["1 plik", "2 pliki", "5 plików", "12 plików", "22 pliki", "25 plików"])
        Language.system.activate()
    }

    func testServerSwitch() throws {
        let remote = Remote(queue: model.queue)
        try remote.start(ports: [0])
        let first = remote.port
        XCTAssertTrue(Net.isOpen("127.0.0.1", first, timeout: 1))
        remote.stop()
        XCTAssertFalse(Net.isOpen("127.0.0.1", first, timeout: 1))
        try remote.start(ports: [first])
        XCTAssertTrue(Net.isOpen("127.0.0.1", first, timeout: 1))
        remote.stop()
    }

    func testServerOffPausesTheQueue() {
        model.setServer(false)
        XCTAssertEqual(model.serverPort, 0)
        XCTAssertTrue(model.held)
        model.setServer(true)
        XCTAssertGreaterThan(model.serverPort, 0)
        XCTAssertFalse(model.held)
        // a queue paused by hand stays paused
        model.act { $0.holdAll(true) }
        model.setServer(false)
        model.setServer(true)
        XCTAssertTrue(model.held)
        model.remote.stop()
    }

    func testConsoleCheck() {
        XCTAssertNil(ConsoleCheck.problem(ip: "192.168.0.20", firmware: ""))
        XCTAssertNotNil(ConsoleCheck.problem(ip: "8.8.8.8", firmware: ""))
        XCTAssertNotNil(ConsoleCheck.problem(ip: "192.168.0.300", firmware: ""))
        XCTAssertNil(ConsoleCheck.problem(ip: "192.168.0.20:1234", firmware: ""))
        XCTAssertNotNil(ConsoleCheck.problem(ip: "192.168.0.20:9090", firmware: ""))
        XCTAssertNotNil(ConsoleCheck.problem(ip: "192.168.0.20", firmware: "x"))
        XCTAssertEqual(ConsoleCheck.clean("9"), "")
        XCTAssertEqual(ConsoleCheck.clean("9.0"), "9.00")
        XCTAssertEqual(ConsoleCheck.clean("11,00"), "11.00")
    }
}

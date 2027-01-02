import AppKit
import PkgDropCore
import SwiftUI
import UserNotifications

enum Theme: String, Codable, CaseIterable {
    case system, light, dark

    var appearance: NSAppearance? {
        switch self {
        case .system: return nil
        case .light: return NSAppearance(named: .aqua)
        case .dark: return NSAppearance(named: .darkAqua)
        }
    }
}

enum Page: CaseIterable { case queue, phone, log, settings, about }
enum SettingsTab: CaseIterable { case general, consoles, alerts }

struct Settings: Codable, Equatable {
    var theme = Theme.system
    var language = Language.system
    var consoles: [Console] = []
    var selected: UUID?
    var ready = false
    var phone = false
    var pin = ""
    var tokens: [String] = []
    var notifyDone = true
    var notifyError = true
    /// The user has agreed to sending the small program that reads free space.
    var readsSpace = false

    init() {}

    // Missing fields get defaults, so a newer version can read an older version's settings.
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        language = (try? c.decode(Language.self, forKey: .language)) ?? .system
        theme = (try? c.decode(Theme.self, forKey: .theme)) ?? .system
        consoles = (try? c.decode([Console].self, forKey: .consoles)) ?? []
        selected = try? c.decode(UUID.self, forKey: .selected)
        ready = (try? c.decode(Bool.self, forKey: .ready)) ?? false
        phone = (try? c.decode(Bool.self, forKey: .phone)) ?? false
        pin = (try? c.decode(String.self, forKey: .pin)) ?? ""
        tokens = (try? c.decode([String].self, forKey: .tokens)) ?? []
        notifyDone = (try? c.decode(Bool.self, forKey: .notifyDone)) ?? true
        notifyError = (try? c.decode(Bool.self, forKey: .notifyError)) ?? true
        readsSpace = (try? c.decode(Bool.self, forKey: .readsSpace)) ?? false
    }
}

@MainActor
public final class AppModel: ObservableObject {
    public static let shared: AppModel = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("PkgDrop")
        return AppModel(folder: base, live: true)
    }()

    @Published var settings = Settings() { didSet { if settings != oldValue { changed(from: oldValue) } } }
    @Published var items: [QueueItem] = []
    @Published var held = false
    @Published var online = false
    /// False until the console has been checked once.
    @Published var checked = false
    /// Free space on the console, when its installer reports it.
    @Published var free: Int64?
    /// The drives as read by "Check space".
    @Published var storage: Storage?
    @Published var readingSpace = false
    @Published var askSpace = false
    @Published var spaceProblem: String?
    @Published var page = Page.queue
    @Published var tab = SettingsTab.general
    /// 0 when the local server is off.
    @Published var serverPort: UInt16 = 0
    @Published var notifications: UNAuthorizationStatus?
    @Published var selection: String?
    /// The row being dragged in the queue.
    var dragging: String?
    @Published var message: String?
    @Published var serverError: String?
    @Published var searching = false
    @Published var found: [String]?
    @Published var update: Update?
    @Published var updating = false
    @Published var updateAlert: String?
    /// A check started by hand is running.
    @Published var checkingUpdate = false
    @Published var testResult: String?

    let queue: SendQueue
    let remote: Remote
    private let folder: URL
    private let live: Bool
    private var activity: NSObjectProtocol?
    private var timer: Timer?
    private var probing = false
    private var lastProbe = Date.distantPast
    private var freeChecked = Date.distantPast
    private var heldByServer = false
    private var askingSpace = false
    private var spaceFailed = false
    private var spaceAsked = Date.distantPast
    private var spaceStarted = Date.distantPast
    private var file: URL { folder.appendingPathComponent("settings.json") }

    init(folder: URL, live: Bool) {
        self.folder = folder
        self.live = live
        queue = SendQueue(folder: folder.appendingPathComponent("Files"))
        remote = Remote(queue: queue)
        if let d = try? Data(contentsOf: file), let s = try? JSONDecoder().decode(Settings.self, from: d) { settings = s }
        settings.language.activate()
        guard live else { return }
        Log.shared.open(FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask)[0].appendingPathComponent("Logs/PkgDrop.log"))
        Log.shared.add("PkgDrop \(AppModel.version)")
        if settings.pin.isEmpty { settings.pin = Remote.newPIN() }
        remote.onTokens = { t in DispatchQueue.main.async { [weak self] in self?.settings.tokens = t } }
        queue.onFinish = { i in DispatchQueue.main.async { [weak self] in self?.notify(i) } }
        startServer()
        apply()
        queue.start()
        let t = Timer(timeInterval: 0.5, repeats: true) { _ in MainActor.assumeIsolated { [weak self] in self?.refresh() } }
        RunLoop.main.add(t, forMode: .common)
        timer = t
        refresh()
        checkUpdate()
    }

    static var version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"

    var console: Console? { settings.consoles.first { $0.id == settings.selected } ?? settings.consoles.first }
    var active: QueueItem? { items.first { $0.state.isActive } }
    var waiting: Int { items.filter { $0.state == .waiting }.count }
    var selected: QueueItem? { items.first { $0.id == selection } ?? active ?? items.first { $0.state != .done } ?? items.last }
    var busy: Bool { active != nil || (!held && items.contains { $0.state == .waiting && !$0.blocked }) }

    private func apply() {
        queue.use(console)
        // With extended storage it isn't known which drive games go to, so there's no warning.
        queue.readSpace(with: settings.readsSpace ? { ip in Storage.ask(ip: ip).flatMap { $0.extended == nil ? $0.main?.free : nil } } : nil)
        remote.update(access: .init(enabled: settings.phone, pin: settings.pin, tokens: settings.tokens))
        remote.update(status: .init(console: console?.name ?? "", online: online))
    }

    private func changed(from old: Settings) {
        if settings.language != old.language { settings.language.activate() }
        if settings.theme != old.theme { applyTheme() }
        if !settings.readsSpace { storage = nil; spaceFailed = false }
        apply()
        if console?.address != old.consoles.first(where: { $0.id == old.selected })?.address { online = false; checked = false; free = nil; storage = nil; spaceFailed = false; spaceAsked = .distantPast; spaceStarted = .distantPast; freeChecked = .distantPast; lastProbe = .distantPast }
        guard live else { return }
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try JSONEncoder().encode(settings).write(to: file, options: .atomic)
            // the file contains the PIN and signed-in phones
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
        } catch { Log.shared.add("Settings: \(error.localizedDescription)") }
    }

    private func refresh() {
        if live { followSpace() }
        let new = queue.snapshot()
        if new != items { items = new }
        if held != queue.isHeld { held = queue.isHeld }
        if busy, activity == nil {
            activity = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .idleSystemSleepDisabled], reason: "Wysyłanie na PS4")
        } else if !busy, let a = activity {
            ProcessInfo.processInfo.endActivity(a)
            activity = nil
        }
        if active?.state == .sending, active?.note == nil {
            setOnline(true)
            if !checked { checked = true }
        } else if !probing, Date().timeIntervalSince(lastProbe) > 10, let c = console {
            probing = true
            let wantsFree = Date().timeIntervalSince(freeChecked) > 60
            DispatchQueue.global().async {
                let ps4 = PS4Client(ip: c.ip, port: c.port ?? PS4Client.defaultPort)
                let ok = Net.isOpen(c.ip, ps4.port, timeout: 1.5)
                let space = ok && wantsFree ? ps4.freeSpace() : nil
                DispatchQueue.main.async { [weak self] in
                    guard let self else { return }
                    self.probing = false
                    self.lastProbe = Date()
                    guard self.console?.address == c.address else { return }
                    self.setOnline(ok)
                    if !self.checked { self.checked = true }
                    if ok, wantsFree { self.free = space; self.freeChecked = Date() }
                }
            }
        }
    }

    private func setOnline(_ on: Bool) {
        guard on != online else { return }
        online = on
        remote.update(status: .init(console: console?.name ?? "", online: on))
    }

    // MARK: Polecenia

    func add(_ urls: [URL]) {
        let q = queue
        DispatchQueue.global(qos: .userInitiated).async {
            let bad = q.add(files: urls)
            DispatchQueue.main.async { [weak self] in
                self?.refresh()
                if !bad.isEmpty { self?.message = bad.map(\.text).joined(separator: "\n") }
            }
        }
    }

    public func pickFiles() {
        let p = NSOpenPanel()
        p.allowsMultipleSelection = true
        p.canChooseDirectories = true
        p.prompt = tr("Dodaj", "Add")
        p.message = tr("Wybierz pliki PKG albo folder z nimi.", "Choose PKG files or a folder that contains them.")
        NSApp.activate(ignoringOtherApps: true)
        if p.runModal() == .OK { add(p.urls) }
    }

    /// nil, gdy link jest poprawny.
    func add(link: String) -> String? {
        do { try queue.add(link: link); refresh(); return nil } catch { return (error as? Problem)?.text }
    }

    func act(_ f: (SendQueue) -> Void) {
        f(queue)
        // Without the local server the PS4 has nothing to download from.
        if live, serverPort == 0, !queue.isHeld { queue.holdAll(true) }
        refresh()
    }

    // MARK: Local server

    private func startServer() {
        do { try remote.start(); serverPort = remote.port; serverError = nil } catch { serverError = (error as? Problem)?.text }
    }

    /// Turning the server off pauses the queue, turning it on resumes it.
    func setServer(_ on: Bool) {
        guard on != (serverPort > 0), active == nil else { return }
        if on {
            startServer()
            if serverPort > 0, heldByServer { heldByServer = false; queue.holdAll(false) }
        } else {
            if !queue.isHeld { heldByServer = true; queue.holdAll(true) }
            remote.stop()
            serverPort = 0
        }
        refresh()
    }

    // MARK: Window

    public func applyTheme() { NSApp.appearance = settings.theme.appearance }

    public func showSettings() { page = .settings }

    func manageConsoles() { tab = .consoles; page = .settings }

    func reconnect() {
        checked = false
        lastProbe = .distantPast
        refresh()
    }

    /// Points the current console at an address found in the network.
    func use(found ip: String) {
        var c = console ?? Console(name: "PS4", ip: ip)
        c.ip = ip
        c.port = nil
        save(c, select: true)
        found = nil
    }

    // MARK: Free space

    /// A transfer could be disturbed, and the program must not be started twice at once.
    var canReadSpace: Bool { console != nil && active == nil && !readingSpace }
    /// The card at the top of the queue: once the user has turned it on, or when the installer itself gives the value.
    var showsSpace: Bool { console != nil && (settings.readsSpace || free != nil) }
    var spaceIsFresh: Bool { storage.map { Date().timeIntervalSince($0.date) < 90 } ?? false }

    func checkSpace() {
        guard canReadSpace else { return }
        if settings.readsSpace { startSpace() } else { askSpace = true }
    }

    func allowSpace() {
        settings.readsSpace = true
        startSpace()
    }

    /// Starts the program on the console, or uses the one that is already running.
    private func startSpace() {
        guard canReadSpace, let c = console else { return }
        readingSpace = true
        spaceStarted = Date()
        DispatchQueue.global(qos: .userInitiated).async {
            let r = Result { try Storage.start(ip: c.ip) }
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.readingSpace = false
                self.spaceAsked = Date()
                guard self.console?.address == c.address else { return }
                switch r {
                case .success(let s):
                    self.storage = s
                    self.spaceFailed = false
                    Log.shared.add("PS4 storage: " + s.volumes.map { "\($0.path) \($0.free)/\($0.total)" }.joined(separator: ", "))
                case .failure(let e):
                    // After a failure only the user can start it again.
                    self.spaceFailed = true
                    self.spaceProblem = (e as? Problem)?.text ?? e.localizedDescription
                    Log.shared.add("PS4 storage: \((e as? Problem)?.text ?? "\(e)")")
                }
            }
        }
    }

    /// Every 20 seconds asks the running program. Starts it when it's gone, but only while the installer is on the PS4's screen
    /// (so no game is running), nothing is being sent, and no more often than every 10 minutes.
    private func followSpace() {
        guard settings.readsSpace, !readingSpace, !askingSpace, Date().timeIntervalSince(spaceAsked) > 20, let c = console else { return }
        askingSpace = true
        let mayStart = online && active == nil && !spaceFailed && Date().timeIntervalSince(spaceStarted) > 600
        DispatchQueue.global().async {
            let s = Storage.ask(ip: c.ip)
            let start = s == nil && mayStart && PS4Client(ip: c.ip, port: c.port ?? PS4Client.defaultPort).status() == .ready
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.askingSpace = false
                self.spaceAsked = Date()
                guard self.console?.address == c.address, self.settings.readsSpace else { return }
                if let s { self.storage = s } else if start { self.startSpace() }
            }
        }
    }

    // MARK: Aktualizacje

    public func checkUpdate(manual: Bool = false) {
        guard !checkingUpdate, !updating else { return }
        checkingUpdate = manual
        Task {
            defer { if manual { self.checkingUpdate = false } }
            let u: Update?
            do { u = try await Updater.check(current: AppModel.version) } catch {
                if manual { self.updateAlert = (error as? Problem)?.text ?? Updater.unreachable.text }
                return
            }
            self.update = u
            if manual, u == nil {
                self.updateAlert = tr("Masz już najnowszą wersję (\(AppModel.version)).", "You're already on the latest version (\(AppModel.version)).")
            }
        }
    }

    // MARK: Test połączenia

    func testConnection() {
        guard let c = console, !c.ip.isEmpty else {
            testResult = tr("Najpierw wybierz konsolę z adresem IP.", "Select a console with an IP first."); return
        }
        let ip = c.ip, port = c.port ?? PS4Client.defaultPort, remote = self.remote, idle = active == nil && serverPort > 0
        testResult = tr("Sprawdzam…", "Checking…")
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let ps4 = PS4Client(ip: ip, port: port)
            let status = ps4.status()
            let back = status == .ready && idle ? remote.reachable(from: ps4) : nil
            let mac = Net.localIP(toward: ip)
            func net(_ s: String) -> String { s.split(separator: ".").prefix(3).joined(separator: ".") }
            DispatchQueue.main.async {
                guard let self else { return }
                var out = [String]()
                out.append((status == .ready ? "✓ " : "✗ ") + tr("Konsola \(ip):\(String(port)) — ", "Console \(ip):\(String(port)) — ")
                           + (status == .ready ? tr("instalator odpowiada", "installer responding")
                              : status == .silent ? tr("port otwarty, ale instalator nie odpowiada", "port open, but the installer isn't responding")
                              : tr("brak odpowiedzi", "no response")))
                if let mac {
                    let same = net(mac) == net(ip)
                    out.append((same ? "✓ " : "⚠ ") + tr("Adres IP tego komputera: \(mac)", "This computer's IP address: \(mac)"))
                    if !same { out.append("⚠ " + tr("Mac i PS4 są w różnych podsieciach — konsola może nie pobrać pliku z Maca.",
                                                     "Mac and PS4 are on different subnets — the console may not reach the Mac.")) }
                } else {
                    out.append("✗ " + tr("Nie udało się ustalić adresu Maca do tej konsoli — sprawdź kabel/Wi-Fi.",
                                         "Couldn't determine the Mac's address toward this console — check the cable/Wi-Fi."))
                }
                if back == true {
                    out.append("✓ " + tr("PS4 może pobierać pliki z tego komputera", "The PS4 can download files from this computer"))
                } else if back == false {
                    out.append("✗ " + tr("PS4 nie dotarła do tego komputera. W ustawieniach Maca otwórz Sieć → Zapora i pozwól PkgDrop na połączenia przychodzące. Sprawdź też VPN i izolację urządzeń w routerze.",
                                         "The PS4 didn't reach this computer. In the Mac's settings open Network → Firewall and allow incoming connections for PkgDrop. Also check your VPN and client isolation in the router."))
                } else if status == .ready {
                    out.append(tr("Pobierania z Maca nie sprawdzono, bo trwa wysyłanie albo serwer lokalny jest wyłączony.", "Downloading from the Mac wasn't checked, because a transfer is running or the local server is off."))
                }
                if status == .silent {
                    out.append(tr("Wróć na PS4 do Remote PKG Installer i zostaw go na ekranie. Jeśli jego log pokazuje błąd sceNetBind, port zajmuje inna aplikacja: uruchom PS4 ponownie i otwórz instalator jako pierwszy.",
                                  "Return to Remote PKG Installer on the PS4 and keep it on screen. If its log shows an sceNetBind error, another app is using the port: restart the PS4 and open the installer first."))
                }
                if status == .closed { out.append(tr("Otwórz Remote PKG Installer na ekranie PS4 i sprawdź jej połączenie sieciowe.",
                                              "Open Remote PKG Installer on the PS4 and check its network connection.")) }
                self.testResult = out.joined(separator: "\n")
            }
        }
    }

    private static var busy: String {
        tr("PS4 pobiera teraz plik. Zaktualizuj PkgDrop po zakończeniu wysyłania.",
           "The PS4 is downloading a file. Update PkgDrop when the transfer is finished.")
    }

    func runUpdate() {
        guard let u = update, !updating else { return }
        guard active == nil else { updateAlert = Self.busy; return }
        updating = true
        Task {
            do {
                let app = try await Updater.fetch(u)
                self.refresh()
                // A transfer may have started while the update was downloading.
                guard self.active == nil else { self.updating = false; self.updateAlert = Self.busy; return }
                try Updater.apply(newApp: app)
                NSApp.terminate(nil)
            } catch {
                self.updating = false
                self.updateAlert = (error as? Problem)?.text ?? tr("Aktualizacja się nie powiodła.", "The update failed.")
            }
        }
    }

    func search() {
        guard !searching else { return }
        searching = true
        DispatchQueue.global(qos: .userInitiated).async {
            let hits = Net.findConsoles(port: PS4Client.defaultPort)
            DispatchQueue.main.async { [weak self] in self?.searching = false; self?.found = hits }
        }
    }

    func save(_ c: Console, select: Bool) {
        var s = settings
        if let i = s.consoles.firstIndex(where: { $0.id == c.id || $0.address == c.address }) {
            s.consoles[i].name = c.name; s.consoles[i].ip = c.ip; s.consoles[i].port = c.port; s.consoles[i].firmware = c.firmware
            if select { s.selected = s.consoles[i].id }
        } else {
            s.consoles.append(c)
            if select || s.consoles.count == 1 { s.selected = c.id }
        }
        settings = s
    }

    func removeConsole(_ id: UUID) {
        var s = settings
        s.consoles.removeAll { $0.id == id }
        if s.selected == id { s.selected = s.consoles.first?.id }
        settings = s
    }

    func newPIN() { settings.pin = Remote.newPIN(); settings.tokens = [] }

    var phoneURL: String? {
        guard serverPort > 0 || (!live && remote.port > 0) else { return nil }
        let ip = console.flatMap { Net.localIP(toward: $0.ip) }.flatMap { Net.isPrivate($0) ? $0 : nil } ?? Net.localAddresses().first
        return ip.map { "http://\($0):\(remote.port)" }
    }

    // MARK: Powiadomienia i zamykanie

    private var canNotify: Bool { live && Bundle.main.bundleIdentifier != nil }

    func askForNotifications() {
        guard canNotify else { return }
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in
            DispatchQueue.main.async { [weak self] in self?.checkNotifications() }
        }
    }

    func checkNotifications() {
        guard canNotify else { return }
        UNUserNotificationCenter.current().getNotificationSettings { s in
            let status = s.authorizationStatus
            DispatchQueue.main.async { [weak self] in self?.notifications = status }
        }
    }

    func openNotificationSettings() {
        let id = Bundle.main.bundleIdentifier ?? ""
        if let u = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension?id=\(id)") { NSWorkspace.shared.open(u) }
    }

    private func notify(_ i: QueueItem) {
        guard canNotify, i.state == .done ? settings.notifyDone : settings.notifyError else { return }
        let n = UNMutableNotificationContent()
        n.title = i.title
        n.body = i.state == .done ? (i.installed ? tr("Zainstalowano na PS4.", "Installed on the PS4.") : tr("Wysłano. Sprawdź instalację na PS4.", "Sent. Check the installation on the PS4.")) : i.error?.text ?? ""
        n.sound = .default
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: UUID().uuidString, content: n, trigger: nil))
    }

    public func open(_ urls: [URL]) { add(urls.filter(\.isFileURL)) }

    /// Asks only when quitting would interrupt a transfer.
    public func confirmQuit() -> Bool {
        refresh()
        guard let a = active else { return true }
        let q = NSAlert()
        q.messageText = tr("Zakończyć PkgDrop?", "Quit PkgDrop?")
        q.informativeText = tr("PS4 nadal pobiera „\(a.title)”. Zamknięcie programu wstrzyma pobieranie. Po ponownym otwarciu PkgDrop spróbuje je dokończyć.",
                               "The PS4 is still downloading “\(a.title)”. Quitting pauses the download. PkgDrop tries to continue it when you open it again.")
        q.addButton(withTitle: tr("Wysyłaj dalej", "Keep sending"))
        q.addButton(withTitle: tr("Zakończ", "Quit"))
        NSApp.activate(ignoringOtherApps: true)
        return q.runModal() == .alertSecondButtonReturn
    }

    public func shutdown() { queue.stop(); remote.stop() }
}

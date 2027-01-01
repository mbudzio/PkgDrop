import Foundation

/// The server on the Mac: serves files to the console and, when enabled, the PIN-protected phone page.
public final class Remote {
    public struct Access: Equatable {
        public var enabled = false
        public var pin = ""
        /// Zalogowane telefony.
        public var tokens: [String] = []
        public init(enabled: Bool = false, pin: String = "", tokens: [String] = []) { self.enabled = enabled; self.pin = pin; self.tokens = tokens }
    }

    public struct Status: Equatable {
        public var console = ""
        public var online = false
        public init(console: String = "", online: Bool = false) { self.console = console; self.online = online }
    }

    let queue: SendQueue
    private var server: HTTPServer!
    private let lock = NSLock()
    private var access = Access()
    private var status = Status()
    private var fails: [Date] = []
    /// Called after a phone signs in.
    public var onTokens: (([String]) -> Void)?
    var lockSeconds = 60.0
    private var probe = ""
    private var probed = false

    public var port: UInt16 { server.port }

    public init(queue: SendQueue) {
        self.queue = queue
        server = HTTPServer { [weak self] q, c in self?.handle(q, c) ?? { c.keepAlive = false }() }
    }

    public func start(ports: [UInt16] = Array(8090...8099)) throws {
        try server.start(ports: ports)
        queue.serverPort = server.port
        log("File server: port \(server.port)")
    }

    public func stop() { server.stop() }

    public func update(access a: Access) { lock.lock(); access = a; lock.unlock() }
    public func update(status s: Status) { lock.lock(); status = s; lock.unlock() }

    public static func newPIN() -> String { String(format: "%06d", Int.random(in: 0...999_999)) }

    /// Asks the installer for a file that doesn't exist here. Nothing is installed, but the request shows that the PS4 can reach this Mac.
    public func reachable(from ps4: PS4Client) -> Bool {
        guard port > 0, let me = Net.localIP(toward: ps4.ip) else { return false }
        let id = SendQueue.newID()
        lock.lock(); probe = id; probed = false; lock.unlock()
        _ = try? ps4.install(["http://\(me):\(port)/pkg/check\(id).pkg"], timeout: 15)
        lock.lock(); defer { probe = ""; lock.unlock() }
        return probed
    }

    private func current() -> (Access, Status) { lock.lock(); defer { lock.unlock() }; return (access, status) }

    private func json(_ c: Connection, _ code: Int, _ o: [String: Any], headers: [String: String] = [:]) {
        c.send(code, (try? JSONSerialization.data(withJSONObject: o)) ?? Data(), headers: headers.merging(["Cache-Control": "no-store"]) { a, _ in a })
    }

    private func fail(_ c: Connection, _ code: Int, _ p: Problem) { json(c, code, ["error": p.text]) }

    func handle(_ q: Request, _ c: Connection) {
        guard Net.isPrivate(q.client) else { c.keepAlive = false; c.send(403); return }
        // The PS4 appends parameters to the address (?product=...&downloadId=...) that must be ignored
        let path = q.path
        lock.lock()
        let isProbe = !probe.isEmpty && path == "/pkg/check\(probe).pkg"
        if isProbe { probed = true }
        lock.unlock()
        if isProbe { c.send(404); return }
        if path.hasPrefix("/pkg/"), path.hasSuffix(".pkg"), q.method == "GET" || q.method == "HEAD" {
            let id = String(path.dropFirst(5).dropLast(4))
            guard let f = queue.file(id) else { c.send(404); return }
            FileSender.send(f, q, c) { queue.served(id, $0, $1) }
            return
        }
        let (a, s) = current()
        // The Host must be an IP address: this guards against internet pages posing as the local network
        let host = (q.headers["host"] ?? "").split(separator: ":").first.map(String.init) ?? ""
        guard a.enabled, !a.pin.isEmpty, Net.octets(host) != nil || host == "localhost" else { c.send(404); return }
        let safe = ["X-Frame-Options": "DENY", "X-Content-Type-Options": "nosniff", "Referrer-Policy": "no-referrer"]
        if q.method == "GET", path == "/" {
            let ok = signedIn(q, a)
            c.send(200, Data(PhonePage.html(signedIn: ok).utf8), type: "text/html; charset=utf-8",
                   headers: safe.merging(["Cache-Control": "no-store", "Content-Security-Policy": "default-src 'none'; style-src 'unsafe-inline'; script-src 'unsafe-inline'; connect-src 'self'; form-action 'none'; base-uri 'none'"]) { a, _ in a })
            return
        }
        guard path.hasPrefix("/api/") else { c.send(404); return }
        if q.method != "GET", q.headers["x-pkgdrop"] != "1" { c.send(403); return }
        if path == "/api/login", q.method == "POST" { return login(q, c, a) }
        guard signedIn(q, a) else { return fail(c, 401, Problem("Podaj PIN.", "Enter the PIN.")) }
        if q.method == "GET", path == "/api/state" { return state(c, s) }
        if q.method == "PUT", path.hasPrefix("/api/upload/") { return upload(String(path.dropFirst(12)), q, c) }
        guard q.method == "POST", let d = c.body(limit: 20_000), let o = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] else {
            return fail(c, 400, Problem("Nieprawidłowe dane.", "Invalid data."))
        }
        let id = o["id"] as? String ?? ""
        do {
            switch path {
            case "/api/link": try queue.add(link: o["url"] as? String ?? "")
            case "/api/pause": queue.pause(id)
            case "/api/resume": queue.resume(id)
            case "/api/retry": try queue.retry(id)
            case "/api/anyway": queue.sendAnyway(id)
            case "/api/remove": queue.cancel(id)
            default: c.send(404); return
            }
            json(c, 200, ["ok": true])
        } catch { fail(c, 400, error as? Problem ?? Problem("Coś poszło nie tak.", "Something went wrong.")) }
    }

    private func signedIn(_ q: Request, _ a: Access) -> Bool {
        let t = (q.headers["cookie"] ?? "").split(separator: ";").map { $0.trimmingCharacters(in: .whitespaces) }.first { $0.hasPrefix("pkgdrop=") }?.dropFirst(8)
        guard let t, t.count == 32 else { return false }
        return a.tokens.contains(String(t))
    }

    private func login(_ q: Request, _ c: Connection, _ a: Access) {
        guard let d = c.body(limit: 1000), let o = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] else { return fail(c, 400, Problem("Nieprawidłowe dane.", "Invalid data.")) }
        let pin = (o["pin"] as? String ?? "").filter { $0.isASCII && $0.isNumber }
        lock.lock()
        fails.removeAll { Date().timeIntervalSince($0) > lockSeconds }
        if fails.count >= 5 {
            lock.unlock()
            return fail(c, 429, Problem("Za dużo prób. Odczekaj minutę.", "Too many attempts. Wait a minute."))
        }
        guard pin == access.pin, !pin.isEmpty else {
            fails.append(Date())
            lock.unlock()
            log("Phone page: wrong PIN from \(q.client)")
            return fail(c, 401, Problem("PIN jest nieprawidłowy.", "The PIN is incorrect."))
        }
        fails = []
        let t = (0..<16).map { _ in String(format: "%02x", UInt8.random(in: 0...255)) }.joined()
        access.tokens = Array((access.tokens + [t]).suffix(10))
        let all = access.tokens
        lock.unlock()
        onTokens?(all)
        log("Phone page: signed in \(q.client)")
        json(c, 200, ["ok": true], headers: ["Set-Cookie": "pkgdrop=\(t); Path=/; HttpOnly; SameSite=Strict; Max-Age=31536000"])
    }

    private func state(_ c: Connection, _ s: Status) {
        let items: [[String: Any]] = QueueGroup.split(queue.snapshot()).flatMap(\.items).map { i in
            ["group": i.group.label, "blocked": i.blocked, "id": i.id, "title": i.title, "state": i.state.rawValue, "percent": Int(i.fraction * 100), "text": Texts.status(i)]
        }
        json(c, 200, ["console": s.console, "online": s.online, "items": items])
    }

    private func upload(_ raw: String, _ q: Request, _ c: Connection) {
        let name = raw.removingPercentEncoding ?? ""
        guard name.lowercased().hasSuffix(".pkg"), let n = q.length, n >= 100 else {
            return fail(c, 400, Problem("Wybierz plik z końcówką .pkg.", "Choose a file that ends in .pkg."))
        }
        let free = (try? queue.folder.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]))?.volumeAvailableCapacityForImportantUsage ?? .max
        guard free > n + 500_000_000 else { return fail(c, 507, Problem("Za mało miejsca na dysku Maca.", "The Mac doesn't have enough disk space.")) }
        let part = queue.folder.appendingPathComponent(SendQueue.newID() + ".part")
        FileManager.default.createFile(atPath: part.path, contents: nil)
        defer { try? FileManager.default.removeItem(at: part) }
        guard let h = try? FileHandle(forWritingTo: part) else { return fail(c, 400, Problem("Nie można zapisać pliku na Macu.", "The file can't be saved on the Mac.")) }
        while c.bodyLeft > 0 {
            let ok = autoreleasepool { () -> Bool in
                guard let d = c.readBody(1 << 20) else { return false }
                return (try? h.write(contentsOf: d)) != nil
            }
            guard ok else { try? h.close(); return fail(c, 400, Problem("Przesyłanie przerwane. Spróbuj ponownie.", "Upload interrupted. Try again.")) }
        }
        try? h.close()
        let target = queue.freeName(name)
        guard (try? FileManager.default.moveItem(at: part, to: target)) != nil else { return fail(c, 400, Problem("Nie można zapisać pliku na Macu.", "The file can't be saved on the Mac.")) }
        if let bad = queue.add(files: [target], own: true).first {
            try? FileManager.default.removeItem(at: target)
            return fail(c, 400, bad)
        }
        json(c, 200, ["ok": true])
    }
}

/// Text shared by the window, the menu bar and the phone page.
public enum Texts {
    public static func size(_ n: Int64) -> String {
        let f = NumberFormatter()
        f.locale = Locale(identifier: Language.isPolish ? "pl_PL" : "en_US")
        let (v, u) = n >= 1_000_000_000 ? (Double(n) / 1e9, "GB") : n >= 1_000_000 ? (Double(n) / 1e6, "MB") : (Double(n) / 1e3, "KB")
        f.maximumFractionDigits = u == "GB" || v < 10 ? 1 : 0
        f.minimumFractionDigits = u == "GB" ? 1 : 0
        return (f.string(from: NSNumber(value: v)) ?? "0") + " " + u
    }

    /// "1 plik", "3 pliki", "5 plików".
    public static func files(_ n: Int) -> String {
        guard Language.isPolish else { return n == 1 ? "1 file" : "\(n) files" }
        if n == 1 { return "1 plik" }
        return "\(n) " + ((2...4).contains(n % 10) && !(12...14).contains(n % 100) ? "pliki" : "plików")
    }

    public static func speed(_ s: Double) -> String { size(Int64(s)) + "/s" }

    /// The time, with the date when it wasn't today.
    public static func moment(_ d: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: Language.isPolish ? "pl_PL" : "en_US")
        f.timeStyle = .short
        f.dateStyle = Calendar.current.isDateInToday(d) ? .none : .short
        return f.string(from: d)
    }

    public static func left(_ seconds: Double) -> String {
        if seconds < 50 { return tr("mniej niż minuta", "less than a minute") }
        let m = Int((seconds / 60).rounded(.up))
        if m < 60 { return tr("ok. \(m) min", "about \(m) min") }
        return tr("ok. \(m / 60) godz. \(m % 60) min", "about \(m / 60) h \(m % 60) min")
    }

    public static func status(_ i: QueueItem) -> String {
        if let e = i.error { return e.text }
        if let n = i.note { return n.text }
        if i.installing { return tr("PS4 instaluje pakiet", "The PS4 is installing it") }
        let p = "\(Int(i.fraction * 100))%"
        let rest = i.secondsLeft.map { ", " + tr("zostało ", "") + left($0) + tr("", " left") } ?? ""
        switch i.state {
        case .waiting: return i.blocked ? tr("Czeka na grę, której nie udało się wysłać", "Waiting for its game, which wasn't sent") : tr("Czeka w kolejce", "Waiting in queue")
        case .held: return tr("Czeka na Twoją decyzję", "Waiting for your decision")
        case .fetching: return i.size > 0 ? tr("Mac pobiera z internetu: ", "The Mac is downloading: ") + p + rest : tr("Mac pobiera z internetu", "The Mac is downloading")
        case .connecting: return tr("Łączy z PS4", "Connecting to the PS4")
        case .sending: return p + rest + (i.background ? tr(", w tle", ", in the background") : "")
        case .paused, .parked: return tr("Wstrzymane, ", "Paused, ") + p
        case .done: return i.installed ? tr("Zainstalowano", "Installed") : tr("Wysłano", "Sent")
        case .failed: return tr("Nie wysłano", "Not sent")
        }
    }
}

import Foundation

public struct Console: Codable, Equatable, Identifiable {
    public var id: UUID
    public var name: String
    public var ip: String
    /// The system version typed by the user, e.g. "9.00". May be empty.
    public var firmware: String
    /// The installer's port when it isn't the usual 12800.
    public var port: UInt16?
    public init(id: UUID = UUID(), name: String, ip: String, firmware: String = "", port: UInt16? = nil) {
        self.id = id; self.name = name; self.ip = ip; self.firmware = firmware; self.port = port
    }

    /// "192.168.0.20", or "192.168.0.20:1234" with another port.
    public var address: String { port.map { "\(ip):\($0)" } ?? ip }

    /// These usually belong to loaders (GoldHEN's BinLoader, elfldr) that run whatever they receive, so a request sent there could crash the console.
    public static let loaderPorts: Set<UInt16> = [9020, 9021, 9090]

    public static func parse(address: String) -> (ip: String, port: UInt16?)? {
        let p = address.trimmingCharacters(in: .whitespaces).split(separator: ":", omittingEmptySubsequences: false).map(String.init)
        guard (1...2).contains(p.count), Net.isPrivate(p[0]) else { return nil }
        if p.count == 1 { return (p[0], nil) }
        guard p[1].allSatisfy({ $0.isASCII && $0.isNumber }), let n = UInt16(p[1]), n > 0 else { return nil }
        return (p[0], n == PS4Client.defaultPort ? nil : n)
    }
}

public enum ItemState: String {
    case waiting, held, fetching, connecting, sending, paused, done, failed
    /// Paused on the PS4 while the queue goes on with the next package.
    case parked
    public var isActive: Bool { [.fetching, .connecting, .sending, .paused].contains(self) }
}

public struct QueueItem: Identifiable, Equatable {
    public var id = ""
    public var file = ""
    public var info = PkgInfo()
    public var state = ItemState.waiting
    public var size: Int64 = 0
    public var bytes: Int64 = 0
    /// Bytes per second. 0 when not yet known.
    public var speed: Double = 0
    public var error: Problem?
    public var note: Problem?
    public var isLink = false
    /// An update or add-on whose game is on the list but couldn't be sent.
    public var blocked = false
    /// Paused, and the queue can go on without it.
    public var canSkip = false
    public var finishedAt: Date?
    /// Sent to the Mac from a phone.
    public var fromPhone = false
    /// Downloaded, and the console is installing it.
    public var installing = false
    /// The console confirmed the installation.
    public var installed = false
    /// The installer is asleep (for example during a game), but the console keeps downloading.
    public var background = false
    /// The console downloads straight from the internet; the file doesn't pass through the Mac.
    public var direct = false
    /// Files that make up the package; more than one when it is split.
    public var pieces = 1
    public init() {}

    public var title: String { info.title.isEmpty ? file : info.title }
    public var fraction: Double { size > 0 ? min(1, Double(bytes) / Double(size)) : 0 }
    public var secondsLeft: Double? { speed > 1 && size > bytes ? Double(size - bytes) / speed : nil }
}

/// The sections of the list, in the order they are shown.
public enum QueueGroup: String, CaseIterable {
    case now, attention, next, sent

    public var label: String {
        switch self {
        case .now: return tr("Teraz", "Now")
        case .attention: return tr("Wymaga uwagi", "Needs attention")
        case .next: return tr("Następne", "Up next")
        case .sent: return tr("Wysłane", "Sent")
        }
    }

    public static func split(_ items: [QueueItem]) -> [(group: QueueGroup, items: [QueueItem])] {
        allCases.compactMap { g in
            var all = items.filter { $0.group == g }
            if g == .sent { all.sort { ($0.finishedAt ?? .distantPast) > ($1.finishedAt ?? .distantPast) } }
            return all.isEmpty ? nil : (g, all)
        }
    }
}

extension QueueItem {
    public var group: QueueGroup {
        switch state {
        case .fetching, .connecting, .sending, .paused: return .now
        case .held, .failed, .parked: return .attention
        case .waiting: return .next
        case .done: return .sent
        }
    }
}

/// Merged byte ranges of the file that the console has already downloaded.
struct Coverage {
    private(set) var parts: [(Int64, Int64)] = []
    var total: Int64 { parts.reduce(0) { $0 + $1.1 - $1.0 } }

    mutating func add(_ from: Int64, _ to: Int64) {
        guard to > from else { return }
        var a = from, b = to
        var out: [(Int64, Int64)] = []
        for p in parts {
            if p.1 < a || p.0 > b { out.append(p) } else { a = min(a, p.0); b = max(b, p.1) }
        }
        out.append((a, b))
        parts = out.sorted { $0.0 < $1.0 }
    }

    /// For the saved list: start and end of each part.
    var flat: [Int64] { parts.flatMap { [$0.0, $0.1] } }

    init() {}

    init(flat: [Int64]) { for i in stride(from: 0, to: flat.count - 1, by: 2) { add(flat[i], flat[i + 1]) } }
}

/// Queue: one package at a time, the next only after the PS4 has downloaded the previous one.
public final class SendQueue: @unchecked Sendable {
    final class Item {
        var view = QueueItem()
        var path: URL?
        /// The remaining files of a split package, in order.
        var parts: [URL] = []
        var source: URL?
        /// For a GitHub link: the address the console downloads from.
        var direct: URL?
        /// The console couldn't use that address, so the Mac passes the file on.
        var viaMac = false
        var own = false
        var force = false
        var wantPause = false
        var cancelled = false
        /// Name of the file in the current send's address. A new send gets a new one, so old connections can't mix in.
        var token = ""
        /// The running task and the console it runs on, kept while the package is parked.
        var task: Int64?
        var taskIP = ""
        /// The task comes from before PkgDrop was closed and hasn't been checked yet.
        var rejoin = false
        var skip = false
        /// Send without waiting for its game.
        var alone = false
        var coverage = Coverage()
        var confirmed: Int64 = 0
        var noteUntil = Date.distantPast
        var samples: [(Double, Int64)] = []
    }

    public let folder: URL
    /// Port of the file server on the Mac.
    public var serverPort: UInt16 = 0
    public var onFinish: ((QueueItem) -> Void)?
    var ps4Port = PS4Client.defaultPort
    var tick = 2.0, retryDelay = 5.0, silence = 30.0, stalled = 1800.0, keepOwn = 120.0
    var settle = 20.0
    /// How long to wait for the console to confirm an installation it says nothing about.
    var confirmTime = 20.0

    private let lock = NSCondition()
    private var items: [Item] = []
    private var console: Console?
    private var hold = false
    private var stopped = false
    /// Gives the free space when the installer doesn't.
    private var spaceReader: ((String) -> Int64?)?

    private struct Saved: Codable {
        /// A download that the PS4 still has, so that it can go on after PkgDrop opens again.
        struct Running: Codable {
            var task: Int64, ip: String, token: String, covered: [Int64], bytes: Int64, parked: Bool
        }
        struct Entry: Codable {
            var running: Running?
            var file: String, info: PkgInfo, size: Int64, path: String?, source: String?
            var own: Bool, force: Bool, done: Bool, error: Problem?, finishedAt: Date?
            var installed: Bool?, parts: [String]?
        }
        var hold = false
        var items: [Entry] = []
    }
    private var lastSaved = Data()
    private var listFile: URL { folder.deletingLastPathComponent().appendingPathComponent("queue.json") }

    /// Writes the list to disk when it has changed. Call with the lock held.
    private func save() {
        guard !stopped else { return }
        var s = Saved(hold: hold || items.contains { $0.view.state.isActive && $0.wantPause })
        s.items = items.map { it in
            var info = it.view.info
            info.icon = nil
            let running: Saved.Running? = it.task.flatMap {
                guard it.view.state.isActive || it.view.state == .parked || it.rejoin else { return nil }
                return .init(task: $0, ip: it.taskIP, token: it.token, covered: it.coverage.flat, bytes: SendQueue.bytes(it), parked: it.view.state == .parked)
            }
            return .init(running: running, file: it.view.file, info: info, size: it.view.size, path: it.path?.path, source: it.source?.absoluteString,
                         own: it.own, force: it.force, done: it.view.state == .done, error: it.view.state == .failed ? it.view.error : nil,
                         finishedAt: it.view.finishedAt, installed: it.view.installed, parts: it.parts.map(\.path))
        }
        let e = JSONEncoder()
        e.outputFormatting = .sortedKeys
        guard let d = try? e.encode(s), d != lastSaved else { return }
        do {
            try d.write(to: listFile, options: .atomic)
            // links may contain private keys
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: listFile.path)
            lastSaved = d
        } catch { log("Queue list: \(error.localizedDescription)") }
    }

    private func restore() {
        guard let d = try? Data(contentsOf: listFile), let s = try? JSONDecoder().decode(Saved.self, from: d) else { return }
        hold = s.hold && s.items.contains { !$0.done && $0.error == nil && $0.running?.parked != true }
        for e in s.items {
            let it = Item()
            it.view.id = SendQueue.newID()
            it.view.file = e.file; it.view.info = e.info; it.view.size = e.size
            it.path = e.path.map { URL(fileURLWithPath: $0) }
            it.source = e.source.flatMap { URL(string: $0) }
            it.view.isLink = it.source != nil
            it.own = e.own; it.force = e.force
            it.parts = (e.parts ?? []).map { URL(fileURLWithPath: $0) }
            it.view.pieces = it.parts.count + 1
            it.view.installed = e.installed ?? false
            it.view.fromPhone = e.own && e.source == nil
            if it.own, let p = it.path, !FileManager.default.fileExists(atPath: p.path) { it.path = nil }
            if e.done { it.view.state = .done; it.view.bytes = e.size; it.view.finishedAt = e.finishedAt }
            if let p = e.error { it.view.state = .failed; it.view.error = p }
            if let r = e.running {
                it.task = r.task; it.taskIP = r.ip; it.token = r.token; it.rejoin = true
                it.coverage = Coverage(flat: r.covered); it.confirmed = r.bytes; it.view.bytes = r.bytes
                if r.parked { it.view.state = .parked }
            }
            items.append(it)
        }
        // a download in progress goes on before anything else
        if let it = items.first(where: { $0.rejoin && $0.view.state == .waiting }) { first(it) }
    }

    /// Icons aren't saved with the list, so they are read again from the files.
    private func loadIcons() {
        for (it, p) in sync({ items.compactMap { it in it.path.map { (it, $0) } } }) {
            if let icon = (try? PkgReader.read(file: p))?.icon { sync { it.view.info.icon = icon } }
        }
    }

    public init(folder: URL) {
        self.folder = folder
        let fm = FileManager.default
        try? fm.createDirectory(at: folder, withIntermediateDirectories: true)
        restore()
        let known = Set(items.compactMap { $0.path?.lastPathComponent })
        for f in (try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [] {
            if f.pathExtension.lowercased() == "pkg", !known.contains(f.lastPathComponent), let it = try? make(file: f, own: true) {
                it.view.state = .failed
                it.view.error = Problem("Wysyłanie przerwano, bo program został zamknięty.", "Sending stopped because the app was closed.")
                items.append(it)
            } else if f.pathExtension == "part" { try? fm.removeItem(at: f) }
        }
    }

    public func start() {
        let t = Thread { [weak self] in self?.loadIcons(); self?.work() }
        t.name = "queue"
        t.qualityOfService = .userInitiated
        t.start()
    }

    /// Stops the queue and deletes copies the PS4 has already downloaded.
    /// The PS4 pauses a file it was getting from this Mac, and continues it when PkgDrop opens again.
    public func stop() {
        let running: (String, Int64)? = sync {
            save()
            let it = stopped ? nil : items.first { $0.view.state == .sending && $0.task != nil && $0.path != nil }
            stopped = true
            for it in items where it.own && it.view.state == .done { if let p = it.path { try? FileManager.default.removeItem(at: p) } }
            lock.broadcast()
            return it.map { ($0.taskIP, $0.task!) }
        }
        if let (ip, task) = running { _ = client(ip).pause(task, timeout: 3) }
    }

    @discardableResult
    private func sync<T>(_ f: () throws -> T) rethrows -> T {
        lock.lock(); defer { lock.unlock() }
        return try f()
    }

    // MARK: Odczyt

    public var isHeld: Bool { sync { hold } }

    public func snapshot() -> [QueueItem] {
        sync {
            items.map { it in
                var v = it.view
                v.bytes = SendQueue.bytes(it)
                v.blocked = game(of: it).map { [.failed, .held, .parked].contains($0.view.state) } ?? false
                v.canSkip = v.state == .paused && it.task != nil && items.contains { $0.view.state == .waiting && game(of: $0) == nil }
                return v
            }
        }
    }

    private static let interrupted = Problem("Wysyłanie przerwane. „Ponów” wyśle plik od początku.", "Sending stopped. Retry sends the file from the beginning.")

    /// The unsent game that a waiting update or add-on needs first. Call with the lock held.
    private func game(of it: Item) -> Item? {
        let i = it.view.info
        guard it.view.state == .waiting, !it.alone, [.patch, .dlc].contains(i.kind), !i.titleID.isEmpty else { return nil }
        return items.first {
            $0 !== it && [.game, .app].contains($0.view.info.kind) && $0.view.info.titleID == i.titleID
                && $0.view.state != .done && $0.view.error != PS4Client.alreadyInstalled
        }
    }

    /// Adds a package next to the waiting ones of the same title (game, update, add-ons), otherwise at the end. Call with the lock held.
    private func place(_ new: Item) {
        let t = new.view.info.titleID, k = new.view.info.kind.order
        func same(_ o: Item) -> Bool { !t.isEmpty && o.view.state == .waiting && o.view.info.titleID == t }
        if let i = items.firstIndex(where: { same($0) && $0.view.info.kind.order > k }) { items.insert(new, at: i) }
        else if let i = items.lastIndex(where: same) { items.insert(new, at: i + 1) }
        else { items.append(new) }
    }

    /// Makes the package the next one to send. Call with the lock held.
    private func first(_ it: Item) {
        guard let i = items.firstIndex(where: { $0 === it }) else { return }
        items.remove(at: i)
        items.insert(it, at: items.firstIndex { $0.view.state == .waiting } ?? i)
    }

    private static func bytes(_ it: Item) -> Int64 {
        guard [.sending, .paused, .parked].contains(it.view.state) else { return it.view.bytes }
        let b = max(it.confirmed, it.view.bytes, it.path == nil ? 0 : it.coverage.total)
        return it.view.size > 0 ? min(b, it.view.size) : b
    }

    /// The file served to the console.
    func file(_ id: String) -> URL? {
        sync { locate(id).flatMap { it, n in n == 0 ? it.path : n <= it.parts.count ? it.parts[n - 1] : nil } }
    }

    /// The package and part number behind "token" or "token_2". Call with the lock held.
    private func locate(_ id: String) -> (Item, Int)? {
        let p = id.split(separator: "_", maxSplits: 1).map(String.init)
        guard let t = p.first, let it = items.first(where: { !$0.token.isEmpty && $0.token == t }) else { return nil }
        guard p.count == 2 else { return (it, 0) }
        return Int(p[1]).flatMap { $0 > 0 ? (it, $0) : nil }
    }

    /// Records what the console has downloaded. false stops the transfer.
    func served(_ id: String, _ from: Int64, _ count: Int64) -> Bool {
        sync {
            guard let (it, part) = locate(id), let path = it.path, part <= it.parts.count else { return false }
            let from = from + ([path] + it.parts).prefix(part).reduce(0) { $0 + SendQueue.size($1) }
            it.coverage.add(from, from + count)
            return true
        }
    }

    // MARK: Polecenia

    public func use(_ c: Console?) { sync { console = c; lock.broadcast() } }

    /// Used right before a package is sent, to warn when it won't fit.
    public func readSpace(with f: ((String) -> Int64?)?) { sync { spaceReader = f } }

    public func holdAll(_ on: Bool) {
        sync {
            hold = on
            for it in items where it.view.state.isActive { it.wantPause = on }
            save()
            lock.broadcast()
        }
    }

    /// Adds files and folders. Returns descriptions of the ones that can't be sent.
    @discardableResult
    public func add(files: [URL], own: Bool = false) -> [Problem] {
        var bad: [Problem] = [], good: [Item] = []
        var split = Set<String>()
        for f in files.flatMap(SendQueue.expand) {
            let all = own ? [f] : SendQueue.pieces(f)
            // adding any or every part of a split package adds it once
            if all.count > 1, !split.insert(all[0].path).inserted { continue }
            do { good.append(try make(file: all[0], own: own, parts: Array(all.dropFirst()))) } catch let p as Problem {
                bad.append(Problem("\(f.lastPathComponent): \(p.pl)", "\(f.lastPathComponent): \(p.en)"))
            } catch { bad.append(PkgReader.notPackage) }
        }
        if good.isEmpty && bad.isEmpty { bad.append(Problem("Nie ma tu plików PKG.", "There are no PKG files here.")) }
        // game, then update, then add-ons
        let sorted = good.enumerated().sorted { ($0.element.view.info.kind.order, $0.offset) < ($1.element.view.info.kind.order, $1.offset) }.map(\.element)
        sync {
            for new in sorted {
                // The same file again: replaces a finished or stopped entry, and isn't added twice to a waiting one.
                if !own, let i = items.firstIndex(where: { !$0.own && $0.path?.standardizedFileURL == new.path?.standardizedFileURL }) {
                    guard items[i].cancelled || [.failed, .done, .held].contains(items[i].view.state) else {
                        bad.append(Problem("\(new.view.file): ten plik jest już w kolejce.", "\(new.view.file): this file is already in the queue."))
                        continue
                    }
                    items.remove(at: i).cancelled = true
                }
                place(new)
                log("Added: \(new.view.file), \(new.view.size) B")
            }
            save()
            lock.broadcast()
        }
        return bad
    }

    static func expand(_ u: URL) -> [URL] {
        var dir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: u.path, isDirectory: &dir), dir.boolValue else { return [u] }
        let all = FileManager.default.enumerator(at: u, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)?.allObjects as? [URL] ?? []
        return all.filter { $0.pathExtension.lowercased() == "pkg" }.sorted { $0.path < $1.path }
    }

    /// All files of a split package (name_0.pkg, name_1.pkg, …) when `f` is one of them, otherwise just `f`.
    /// Only the first part starts with a package header, which tells them from separate packages with numbered names.
    static func pieces(_ f: URL) -> [URL] {
        guard let m = f.lastPathComponent.range(of: "_[0-9]{1,3}\\.pkg$", options: [.regularExpression, .caseInsensitive]) else { return [f] }
        let base = String(f.lastPathComponent[..<m.lowerBound]), ext = f.pathExtension, dir = f.deletingLastPathComponent()
        func part(_ n: Int) -> URL { dir.appendingPathComponent("\(base)_\(n).\(ext)") }
        func header(_ u: URL) -> Bool? {
            guard let h = try? FileHandle(forReadingFrom: u) else { return nil }
            defer { try? h.close() }
            return (try? h.read(upToCount: 4)) == PkgReader.magic
        }
        guard header(part(0)) == true else { return [f] }
        var all = [part(0)]
        while header(part(all.count)) == false { all.append(part(all.count)) }
        return all.contains { $0.lastPathComponent == f.lastPathComponent } ? all : [f]
    }

    private func make(file f: URL, own: Bool, parts: [URL] = []) throws -> Item {
        if f.lastPathComponent.hasPrefix("._") {
            throw Problem("To plik pomocniczy macOS, a nie pakiet.", "This is a macOS helper file, not a package.")
        }
        let info = try PkgReader.read(file: f)
        let it = Item()
        it.view.id = SendQueue.newID()
        it.view.file = f.lastPathComponent
        it.view.info = info
        it.view.size = ([f] + parts).reduce(0) { $0 + SendQueue.size($1) }
        it.path = f
        it.parts = parts
        it.view.pieces = parts.count + 1
        it.own = own
        it.view.fromPhone = own
        return it
    }

    static func newID() -> String { (0..<8).map { _ in String(format: "%02x", UInt8.random(in: 0...255)) }.joined() }
    static func size(_ f: URL) -> Int64 { ((try? FileManager.default.attributesOfItem(atPath: f.path)[.size]) as? NSNumber)?.int64Value ?? 0 }

    public func add(link: String) throws {
        let u = try Links.parse(link)
        let it = Item()
        it.view.id = SendQueue.newID()
        it.view.file = Links.name(u)
        it.view.isLink = true
        it.source = u
        sync { items.append(it); save(); lock.broadcast() }
        log("Added link: \(u.host ?? "")/…/\(Links.name(u))")
    }

    private func change(_ id: String, _ f: (Item) -> Void) {
        sync { if let it = items.first(where: { $0.view.id == id }) { f(it); save(); lock.broadcast() } }
    }

    public func pause(_ id: String) { change(id) { if $0.view.state.isActive { $0.wantPause = true } } }
    public func resume(_ id: String) {
        change(id) {
            $0.wantPause = false
            self.hold = false
            if $0.view.state == .parked { $0.skip = false; $0.view.state = .waiting; self.first($0) }
        }
    }

    /// Leaves a paused package paused on the PS4 and goes on with the next one.
    public func skip(_ id: String) { change(id) { if $0.view.state == .paused, $0.task != nil { $0.skip = true; self.hold = false } } }

    /// Puts a waiting package in another waiting one's place.
    public func move(_ id: String, to target: String) {
        sync {
            guard let i = items.firstIndex(where: { $0.view.id == id }), let j = items.firstIndex(where: { $0.view.id == target }),
                  i != j, items[i].view.state == .waiting, items[j].view.state == .waiting else { return }
            items.insert(items.remove(at: i), at: j)
            save()
            lock.broadcast()
        }
    }

    public func retry(_ id: String, link: String? = nil) throws {
        let u = try link.map(Links.parse)
        change(id) {
            guard [.failed, .done, .held].contains($0.view.state) else { return }
            if let u, $0.view.isLink { $0.source = u; $0.viaMac = false; $0.view.file = Links.name(u); $0.view.info = PkgInfo(); $0.view.size = 0 }
            $0.cancelled = false
            SendQueue.reset($0)
            self.first($0)
        }
    }

    public func link(_ id: String) -> String? { sync { items.first { $0.view.id == id }?.source?.absoluteString } }

    /// Sends despite the warning.
    public func sendAnyway(_ id: String) { 
        change(id) {
            if $0.view.state == .held { $0.force = true; $0.cancelled = false; SendQueue.reset($0); self.first($0) }
            else if self.game(of: $0) != nil { $0.alone = true; self.first($0) }
        }
    }

    private static func reset(_ it: Item) {
        it.view.state = .waiting
        it.view.error = nil; it.view.note = nil; it.view.bytes = 0; it.view.speed = 0
        it.confirmed = 0; it.coverage = Coverage(); it.samples = []; it.wantPause = false; it.skip = false; it.task = nil; it.view.finishedAt = nil
        it.view.installing = false; it.view.installed = false; it.view.background = false
    }

    /// Moves the package to the front of the queue.
    public func moveUp(_ id: String) {
        sync {
            guard let i = items.firstIndex(where: { $0.view.id == id }), items[i].view.state == .waiting,
                  let j = items.firstIndex(where: { $0.view.state == .waiting }), j < i else { return }
            items.insert(items.remove(at: i), at: j)
            save()
        }
    }

    /// Stops a download in progress and keeps the package on the list, so it can be sent again.
    /// Anything else, or a second call, is removed from the list.
    public func cancel(_ id: String) {
        let stopping: Bool = sync {
            guard let it = items.first(where: { $0.view.id == id }), it.view.state.isActive, !it.cancelled else { return false }
            it.cancelled = true
            it.view.note = Problem("Przerywam…", "Stopping…")
            lock.broadcast()
            return true
        }
        if !stopping { remove(id) }
    }

    /// Removes from the list. Also stops a download in progress on the PS4.
    public func remove(_ id: String) {
        sync {
            guard let i = items.firstIndex(where: { $0.view.id == id }) else { return }
            let it = items.remove(at: i)
            it.cancelled = true
            if it.view.state == .parked, let t = it.task {
                let ps4 = client(it.taskIP)
                DispatchQueue.global().async { ps4.drop(t) }
            }
            if it.own, let p = it.path { try? FileManager.default.removeItem(at: p) }
            save()
            lock.broadcast()
        }
    }

    public func clearFinished() {
        for v in snapshot() where v.state == .done { remove(v.id) }
    }

    // MARK: Praca

    private struct Cancelled: Error {}
    private struct Parked: Error {}
    /// The console stopped downloading from GitHub.
    private struct DirectFailed: Error {}

    private func work() {
        while true {
            lock.lock()
            var next: Item?
            while !stopped {
                if !hold, let it = items.first(where: { $0.view.state == .waiting && game(of: $0) == nil }) { next = it; break }
                lock.wait()
            }
            guard !stopped, let it = next, let c = console else {
                if stopped { lock.unlock(); return }
                next?.view.note = Problem("Najpierw dodaj konsolę.", "Add a console first.")
                lock.wait(until: Date().addingTimeInterval(retryDelay))
                lock.unlock()
                continue
            }
            it.view.state = .connecting
            lock.unlock()
            autoreleasepool { process(it, c) }
        }
    }

    private func process(_ it: Item, _ c: Console) {
        do {
            try checkCancel(it)
            if sync({ it.rejoin }) {
                let ps4 = client(c.address)
                if let task = sync({ it.taskIP == c.address ? it.task : nil }), try rejoin(it, ps4, task) {
                    sync { it.rejoin = false; it.samples = []; it.view.state = .sending; it.view.note = nil }
                    log("Continuing: \(it.view.file), task \(task)")
                    try watch(it, ps4, task, link: it.path == nil)
                } else {
                    // gone from the PS4: send it again, as a new package in the same place
                    sync { SendQueue.reset(it); it.token = ""; it.rejoin = false }
                    log("The PS4 no longer has the task: \(it.view.file)")
                    return
                }
            } else if let task = sync({ it.taskIP == c.address ? it.task : nil }) {
                // parked earlier: the PS4 still has the task, so continue it
                try watch(it, client(c.address), task, link: it.path == nil, paused: true)
            } else {
                if it.path == nil { try prepare(it) }
                // a link shows what it is only now, and its game may still be waiting
                let early: Bool = sync {
                    it.view.state = .waiting
                    if game(of: it) != nil { return true }
                    it.view.state = .connecting
                    return false
                }
                if early { return }
                guard approve(it, c) else { return }
                try send(it, c)
            }
            let installed = try confirmInstall(it, client(c.address))
            sync { it.view.installing = false; it.view.installed = installed; it.view.state = .done; it.view.bytes = it.view.size; it.view.speed = 0; it.view.note = nil; it.view.finishedAt = Date(); it.task = nil; save() }
            log((installed ? "Installed on the PS4: " : "Downloaded by the PS4, installation not confirmed: ") + it.view.file)
            finished(it)
        } catch is DirectFailed {
            // for example the signed address expired: start over, this time through the Mac
            sync { it.viaMac = true; it.direct = nil; SendQueue.reset(it); save() }
            log("The PS4 stopped downloading from GitHub, so the Mac will pass the file on: \(it.view.file)")
        } catch is Parked {
            sync { it.view.state = .parked; it.view.speed = 0; it.view.note = nil; it.skip = false; save() }
            log("Skipped for now: \(it.view.file)")
        } catch is Cancelled {
            sync {
                it.token = ""
                it.task = nil
                guard !stopped, items.contains(where: { $0 === it }) else { return }
                it.cancelled = false
                it.view.state = .failed; it.view.note = nil; it.view.speed = 0
                it.view.error = SendQueue.interrupted
                save()
            }
            log("Cancelled: \(it.view.file)")
        } catch let p as Problem where p == PS4Client.offline {
            sync {
                if it.rejoin { it.view.state = .waiting } else { SendQueue.reset(it) }
                it.view.note = Problem("Czeka na PS4. Otwórz na niej Remote Package Installer.", "Waiting for the PS4. Open Remote Package Installer on it.")
                if !it.cancelled { lock.wait(until: Date().addingTimeInterval(retryDelay)) }
            }
        } catch {
            let p = error as? Problem ?? Problem("Nieoczekiwany błąd: \(error.localizedDescription)", "Unexpected error: \(error.localizedDescription)")
            sync { it.view.state = .failed; it.view.error = p; it.view.note = nil; it.view.speed = 0; it.view.installing = false; it.task = nil; save() }
            log("Error: \(it.view.file): \(p.en)")
            finished(it)
        }
    }

    /// Call with an address as in Console.address.
    private func client(_ address: String) -> PS4Client {
        let p = address.split(separator: ":").map(String.init)
        return PS4Client(ip: p.first ?? "", port: p.count == 2 ? UInt16(p[1]) ?? ps4Port : ps4Port)
    }

    /// After the download: waits until the console reports the installation. false when it doesn't say.
    private func confirmInstall(_ it: Item, _ ps4: PS4Client) throws -> Bool {
        guard let task = sync({ () -> Int64? in
            it.view.installing = true; it.view.background = false; it.view.bytes = it.view.size; it.view.speed = 0; it.view.note = nil
            return it.task
        }) else { return false }
        var last: PS4Client.Progress?, moved = Date()
        while !sync({ it.cancelled || stopped }) {
            var copied: Int64 = 0
            do {
                // The system drops a task once it is finished.
                guard let p = try ps4.progress(task) else { return true }
                if p.error != 0 {
                    ps4.drop(task)
                    throw PS4Client.stopped(p.error, link: it.path == nil)
                }
                if p.copied >= 100 { return true }
                copied = p.copied
                if p != last { last = p; moved = Date() }
            } catch let e as Problem where e == PS4Client.offline {}
            if Date().timeIntervalSince(moved) > (copied > 0 ? max(confirmTime, 600) : confirmTime) {
                // For a game it is enough that it is there now. An update or add-on can't be told from its game.
                let i = sync { it.view.info }
                return [.game, .app].contains(i.kind) && !i.titleID.isEmpty && ps4.exists(i.titleID)
            }
            sync { if !it.cancelled, !stopped { lock.wait(until: Date().addingTimeInterval(tick)) } }
        }
        return false
    }

    /// Resumes a task from before PkgDrop was closed. false when the PS4 no longer has it or can't continue it.
    private func rejoin(_ it: Item, _ ps4: PS4Client, _ task: Int64) throws -> Bool {
        sync { it.view.state = .connecting }
        // Task numbers are used again after a restart of the console, so the size must match too.
        guard let p = try ps4.progress(task), p.total > 0, p.total == sync({ it.view.size }) else { return false }
        if p.done >= p.total { return true }
        _ = ps4.resume(task)
        for _ in 0..<5 {
            guard let now = try ps4.progress(task) else { return false }
            if now.error == 0 { return true }
            sync { if !it.cancelled, !stopped { lock.wait(until: Date().addingTimeInterval(tick)) } }
            try checkCancel(it)
        }
        ps4.drop(task)
        return false
    }

    private func finished(_ it: Item) {
        let v = sync { it.view }
        if sync({ !it.cancelled }) { onFinish?(v) }
        guard it.own, v.state == .done else { return }
        DispatchQueue.global().asyncAfter(deadline: .now() + keepOwn) { [weak self] in
            guard let self else { return }
            self.sync { if it.view.state == .done, let p = it.path { try? FileManager.default.removeItem(at: p); it.path = nil } }
        }
    }

    /// Checks the system version and completeness. false when the user must be asked.
    private func approve(_ it: Item, _ c: Console) -> Bool {
        let space = sync({ it.force }) ? nil : client(c.address).freeSpace() ?? sync({ spaceReader })?(c.ip)
        return sync {
            guard !it.force else { return true }
            let i = it.view.info
            if Firmware.tooOld(console: c.firmware, needs: i.firmware) {
                it.view.error = Problem("Wymaga systemu \(i.firmware), a ta konsola ma \(c.firmware). Może się nie uruchomić.",
                                        "Needs system \(i.firmware), but this console has \(c.firmware). It may not run.")
            } else if it.path != nil, i.declaredSize > it.view.size {
                it.view.error = Problem("Plik jest prawdopodobnie niepełny: ma mniej danych, niż podaje jego nagłówek.",
                                        "The file is probably incomplete: it has less data than its header states.")
            } else if let space, it.view.size > space {
                let (need, free, lack) = (Texts.size(it.view.size), Texts.size(space), Texts.size(it.view.size - space))
                it.view.error = Problem("Na dysku PS4 brakuje \(lack). Pakiet ma \(need), a wolne jest \(free).",
                                        "The PS4's drive is \(lack) short. The package is \(need) and \(free) is free.")
            } else { return true }
            it.view.state = .held
            it.view.note = nil
            return false
        }
    }

    private func checkCancel(_ it: Item) throws { if sync({ it.cancelled || stopped }) { throw Cancelled() } }

    /// Link: odczytuje dane pakietu albo od razu pobiera plik na Maca.
    private func prepare(_ it: Item) throws {
        guard let u = sync({ it.source }) else { throw Problem("Plik już nie istnieje. Dodaj go ponownie.", "The file no longer exists. Add it again.") }
        sync { it.direct = nil }
        var u = u
        if Links.isGitHub(u) {
            if sync({ it.viaMac }) { return try fetch(it) }
            let file = try Links.resolve(u)
            guard let d = Links.direct(file) else { return try fetch(it) }
            sync { it.direct = d; it.view.file = Links.name(file) }
            u = d
        }
        guard let head = Web.piece(u, 0, 0x1000) else { return }
        try SendQueue.checkStart(head)
        if let info = try? PkgReader.read({ off, n in off == 0 && n <= head.count ? Data(head.prefix(n)) : Web.piece(u, off, n) }) {
            sync { it.view.info = info; it.view.size = info.declaredSize }
        }
        try checkCancel(it)
    }

    static func checkStart(_ d: Data) throws {
        if d.prefix(4) == PkgReader.magic { return }
        if d.prefix(2) == Data("PK".utf8) {
            throw Problem("To archiwum ZIP. Pobierz je na Maca, rozpakuj i dodaj plik .pkg ze środka.", "This is a ZIP archive. Download it to the Mac, unpack it, and add the .pkg file inside.")
        }
        throw Problem("Ten link prowadzi do strony, a nie do pliku PKG. Skopiuj link samego pliku.", "This link leads to a web page, not a PKG file. Copy the link to the file itself.")
    }

    /// The Mac downloads the file so it can serve it to the console over http.
    private func fetch(_ it: Item) throws {
        guard let source = sync({ it.source }) else { throw PkgReader.notPackage }
        sync { it.view.state = .fetching; it.view.bytes = 0; it.samples = [] }
        let u = try Links.resolve(source)
        sync { it.view.file = Links.name(u) }
        log("The Mac is downloading: \(it.view.file)")
        let fm = FileManager.default
        let part = folder.appendingPathComponent(SendQueue.newID() + ".part")
        fm.createFile(atPath: part.path, contents: nil)
        guard let h = try? FileHandle(forWritingTo: part) else {
            throw Problem("Nie można zapisać pliku na Macu.", "The file can't be saved on the Mac.")
        }
        defer { try? h.close(); try? fm.removeItem(at: part) }
        var done: Int64 = 0, total: Int64 = 0, fails = 0
        while true {
            var stop: Error?
            let before = done
            let o = Web.get(u, headers: done > 0 ? ["Range": "bytes=\(done)-"] : [:], head: { r in
                guard (200..<300).contains(r.statusCode) else { return false }
                if done > 0, r.statusCode != 206 { done = 0; try? h.truncate(atOffset: 0) }
                let left = max(0, r.expectedContentLength)
                total = left > 0 ? done + left : 0
                self.sync { it.view.size = total }
                let free = (try? self.folder.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]))?.volumeAvailableCapacityForImportantUsage ?? .max
                if free < left + 500_000_000 { stop = Problem("Za mało miejsca na dysku Maca.", "The Mac doesn't have enough disk space."); return false }
                return true
            }, data: { d in
                do {
                    if done == 0, d.count >= 4 { try SendQueue.checkStart(d) }
                    try h.write(contentsOf: d)
                } catch { stop = error; return false }
                done += Int64(d.count)
                return self.sync {
                    it.view.bytes = done
                    self.measure(it, done)
                    return !it.cancelled && !it.wantPause && !self.stopped
                }
            })
            try checkCancel(it)
            if let e = stop {
                throw e is Problem ? e : Problem("Nie można zapisać pliku na Macu: \(e.localizedDescription)", "The file can't be saved on the Mac: \(e.localizedDescription)")
            }
            if o.error == nil, (200..<300).contains(o.status), done > 0, total == 0 || done >= total { break }
            if sync({ it.wantPause }) {
                try sync {
                    it.view.state = .paused; it.view.speed = 0
                    while it.wantPause && !it.cancelled && !stopped { lock.wait() }
                    if it.cancelled || stopped { throw Cancelled() }
                    it.view.state = .fetching; it.samples = []
                }
                continue
            }
            if o.status != 0 && o.status != 206 && o.status != 200 { try Web.check(o) }
            fails = done > before ? 1 : fails + 1
            if fails > 3 {
                if done == 0 { try Web.check(o) }
                throw Problem("Pobieranie z internetu zostało przerwane. Spróbuj ponownie.", "The download from the internet was interrupted. Try again.")
            }
            sync { _ = lock.wait(until: Date().addingTimeInterval(Double(fails) * tick)) }
        }
        try h.synchronize()
        let info = try PkgReader.read(file: part)
        let target = freeName(it.view.file)
        try fm.moveItem(at: part, to: target)
        let gone: Bool = sync {
            if it.cancelled { return true }
            it.path = target; it.own = true
            it.view.info = info; it.view.size = done; it.view.bytes = 0; it.view.speed = 0; it.samples = []
            it.view.state = .connecting
            save()
            return false
        }
        if gone { try? fm.removeItem(at: target); throw Cancelled() }
    }

    /// A free name in the copies folder.
    func freeName(_ name: String) -> URL {
        var n = String(name.map { "/\\:".contains($0) || $0.isNewline ? "_" : $0 }.suffix(180))
        while n.hasPrefix(".") { n.removeFirst() }
        if n.lowercased().hasSuffix(".pkg") { n = String(n.dropLast(4)) }
        if n.isEmpty { n = "plik" }
        var u = folder.appendingPathComponent(n + ".pkg"), k = 2
        while FileManager.default.fileExists(atPath: u.path) { u = folder.appendingPathComponent("\(n) (\(k)).pkg"); k += 1 }
        return u
    }

    private func measure(_ it: Item, _ bytes: Int64) {
        let now = ProcessInfo.processInfo.systemUptime
        if let l = it.samples.last, now - l.0 < 0.4 { return }
        it.samples.append((now, bytes))
        while it.samples.count > 2, now - it.samples[0].0 > 8 { it.samples.removeFirst() }
        let a = it.samples[0]
        it.view.speed = now - a.0 >= 1 ? max(0, Double(bytes - a.1) / (now - a.0)) : it.view.speed
    }

    private func send(_ it: Item, _ c: Console) throws {
        try checkCancel(it)
        var ps4 = client(c.address)
        ps4.settle = settle
        let path = sync { it.path }, source = sync { it.source }
        let urls: [String]
        if let path {
            let parts = sync { it.parts }
            guard ([path] + parts).allSatisfy({ FileManager.default.isReadableFile(atPath: $0.path) }) else {
                throw Problem("Nie można odczytać pliku. Mógł zostać przeniesiony albo jego dysk odłączono.", "The file can't be read. It may have been moved, or its disk disconnected.")
            }
            guard let me = Net.localIP(toward: c.ip) else { throw Problem("Mac nie jest połączony z siecią.", "The Mac isn't connected to a network.") }
            let token = SendQueue.newID()
            sync { it.token = token }
            urls = (0...parts.count).map { "http://\(me):\(serverPort)/pkg/\(token)\($0 == 0 ? "" : "_\($0)").pkg" }
        } else {
            // the installer on the console requires http
            urls = [(sync { it.direct } ?? source!).absoluteString.replacingOccurrences(of: "^https://", with: "http://", options: [.regularExpression, .caseInsensitive])]
        }
        sync { it.view.state = .connecting; it.view.note = nil }
        var r = try ps4.install(urls)
        // A duplicate task, or a leftover partial file from an interrupted send, blocks
        // a new task. Clear the old one for this package and try once more.
        if let c = r.code, c == PS4Client.duplicate || c == PS4Client.leftover {
            sync { it.view.note = Problem("Sprawdzam poprzednie zadanie tego pakietu na PS4…", "Checking this package's earlier task on the PS4…") }
            let cleared = try ps4.clearDuplicate(contentID: it.view.info.contentID)
            sync { it.view.note = nil }
            try checkCancel(it)
            if cleared { r = try ps4.install(urls) }
        }
        guard r.ok else {
            let known = [PS4Client.installed, PS4Client.duplicate, PS4Client.noSpace, PS4Client.leftover]
            if path == nil, r.code == nil || (sync({ it.direct }) != nil && !known.contains(r.code!)) {
                // the console can't download from this address, so the Mac does it
                try checkCancel(it)
                try fetch(it)
                guard approve(it, c) else { throw Cancelled() }
                return try send(it, c)
            }
            throw PS4Client.explain(r, link: path == nil)
        }
        guard let task = r.int("task_id"), task >= 0 else { throw PS4Client.alreadyInstalled }
        log("The PS4 accepted task \(task): \(it.view.file)")
        sync {
            it.view.state = .sending
            it.task = task; it.taskIP = c.address
            if it.view.info.title.isEmpty, let t = r.json["title"] as? String { it.view.info.title = t }
        }
        try watch(it, ps4, task, link: path == nil)
    }

    private func watch(_ it: Item, _ ps4: PS4Client, _ task: Int64, link: Bool, paused start: Bool = false) throws {
        var paused = start, last: Int64 = -1, moved = Date(), unknown = 0, cmdTries = 0, seen = Date()
        sync { it.view.direct = link }
        log(link ? "Route: the PS4 downloads from the internet itself" : "Route: the file is served from this Mac")
        while true {
            let (cancel, want, skip) = sync { () -> (Bool, Bool, Bool) in
                if !it.cancelled && !stopped && !it.skip && it.wantPause == paused { lock.wait(until: Date().addingTimeInterval(tick)) }
                return (it.cancelled, it.wantPause, it.skip)
            }
            if cancel {
                // Stop the task on the PS4 first and only then cut its connections, so the installer can clean up.
                ps4.drop(task)
                sync { it.token = "" }
                throw Cancelled()
            }
            if sync({ stopped }) { throw Cancelled() }
            if skip, paused { throw Parked() }
            if want != paused {
                // The console sometimes ignores the first pause right after a resume, so keep retrying instead of giving up.
                let ok = want ? ps4.pause(task) : ps4.resume(task)
                if ok {
                    sync {
                        paused = want
                        it.view.state = want ? .paused : .sending
                        it.view.speed = 0; it.samples = []; it.view.note = nil
                    }
                    cmdTries = 0
                } else {
                    cmdTries += 1
                    sync {
                        if cmdTries >= 4 {
                            it.noteUntil = Date().addingTimeInterval(6)
                            it.view.note = Problem("PS4 nie przyjęła polecenia (pauza/wznów). Pobieranie trwa dalej — jeśli to się powtarza, sprawdź, czy Remote PKG Installer jest otwarty na ekranie PS4.",
                                                   "The PS4 didn't take the command (pause/resume). The download continues — if it keeps happening, check that Remote PKG Installer is open on the PS4's screen.")
                        }
                        _ = lock.wait(until: Date().addingTimeInterval(min(Double(cmdTries), 3) * tick))
                    }
                }
                moved = Date()
                continue
            }
            var p: PS4Client.Progress?, online = true
            do { p = try ps4.progress(task) } catch { online = false }
            if let p {
                unknown = 0
                if p.error != 0, !paused {
                    ps4.drop(task)
                    if link, p.error != PS4Client.noSpace, sync({ it.direct }) != nil { throw DirectFailed() }
                    throw PS4Client.stopped(p.error, link: link)
                }
                if p.total > 0 {
                    sync { it.confirmed = max(it.confirmed, p.done); if link || it.view.size == 0 { it.view.size = p.total } }
                    if p.done >= p.total { return }
                }
            } else if online { unknown += 1 }
            let (now, full) = sync { () -> (Int64, Bool) in
                let b = SendQueue.bytes(it)
                if !paused { measure(it, b) }
                return (b, !link && it.view.size > 0 && it.coverage.total >= it.view.size)
            }
            let advanced = now != last
            if advanced || paused { last = now; moved = Date() }
            // Live progress always wins: if bytes are still arriving, clear any lingering
            // warning (e.g. a command the console ignored) and drop the note hold.
            if advanced, !paused { sync { it.view.note = nil; it.noteUntil = .distantPast }; cmdTries = 0 }
            if p == nil, full { return }
            // A long gap between checks means the Mac slept. That time says nothing about the
            // console, and the network may not be back yet.
            if Date().timeIntervalSince(seen) > 60 { moved = Date(); unknown = 0; log("The Mac was asleep; checking the PS4 again") }
            seen = Date()
            let still = Date().timeIntervalSince(moved)
            if unknown > 3, still > silence {
                if it.view.size > 0, Double(now) >= Double(it.view.size) * 0.99 { return }
                throw Problem("PS4 nie ma już tego zadania. Mogło zostać usunięte na konsoli.", "The PS4 no longer has this task. It may have been deleted on the console.")
            }
            if still > stalled { throw Problem("PS4 od dawna niczego nie pobiera. Spróbuj ponownie.", "The PS4 hasn't downloaded anything for a long time. Try again.") }
            sync {
                // The console sleeps the installer while another app is open. As long as data flows, that is no problem.
                it.view.background = !online && !paused && still <= 10 * tick
                if Date() < it.noteUntil { return }
                if it.view.background {
                    it.view.note = nil
                } else if !online {
                    it.view.speed = 0
                    it.view.note = Problem("Pobieranie stoi, a instalator na PS4 nie odpowiada. Wróć do niego na konsoli.", "The download has stopped and the installer on the PS4 isn't responding. Return to it on the console.")
                } else if still > 10 * tick {
                    it.view.speed = 0
                    it.view.note = Problem("PS4 teraz niczego nie pobiera. Sprawdź jej powiadomienia.", "The PS4 isn't downloading right now. Check its notifications.")
                } else { it.view.note = nil }
            }
        }
    }
}

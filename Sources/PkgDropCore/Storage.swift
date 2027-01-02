import Foundation

/// The size and free space of the console's drives, as read by the small program in console/.
public struct Storage: Equatable {
    public struct Volume: Equatable, Decodable {
        public var path: String, total: Int64, free: Int64
        public init(path: String, total: Int64, free: Int64) { self.path = path; self.total = total; self.free = free }
    }

    public var volumes: [Volume]
    public var date: Date
    public init(volumes: [Volume], date: Date = Date()) { self.volumes = volumes; self.date = date }

    public var main: Volume? { volumes.first { $0.path == "/user" } }
    /// Extended storage. Games may be installed there instead of on the internal drive.
    public var extended: Volume? { volumes.first { $0.path.hasPrefix("/mnt/ext") } }

    public static let loaderOff = Problem("Nie można połączyć się z BinLoaderem na PS4. Włącz go: GoldHEN → Server Settings → BinLoader (w nowszych wersjach PayLoader).",
                                          "Can't connect to BinLoader on the PS4. Turn it on: GoldHEN → Server Settings → BinLoader (PayLoader in newer versions).")
    public static let silent = Problem("PS4 przyjęła program, ale nie odpowiedziała. Nie ponawiaj od razu: uruchom PS4 i GoldHEN ponownie, a potem spróbuj jeszcze raz.",
                                       "The PS4 took the program but didn't answer. Don't retry right away: restart the PS4 and GoldHEN, then try again.")

    /// Asks the program that is already running on the console. nil when it isn't there.
    public static func ask(ip: String, port: UInt16 = 9095) -> Storage? {
        guard let s = Socket.connect(ip, port, timeout: 1.5) else { return nil }
        defer { s.close() }
        s.setTimeout(4)
        var d = Data()
        while d.count < 20_000, let x = s.read(4096), !x.isEmpty { d.append(x) }
        return parse(d)
    }

    /// Starts the program through the loader and waits for its first answer. It stays in the console's memory and ends by itself
    /// a minute after the last question. Never just tests the loader's port: some loaders take only one connection.
    public static func start(ip: String, loader: UInt16 = 9090, port: UInt16 = 9095, wait: Double = 15) throws -> Storage {
        if let s = ask(ip: ip, port: port) { return s }
        guard let s = Socket.connect(ip, loader, timeout: 3) else { throw loaderOff }
        let sent = s.write(StorageProgram.code)
        s.close()
        guard sent else { throw loaderOff }
        let end = Date().addingTimeInterval(wait)
        while Date() < end {
            Thread.sleep(forTimeInterval: 0.4)
            if let r = ask(ip: ip, port: port) { return r }
        }
        throw silent
    }

    static func parse(_ d: Data) -> Storage? {
        struct Reply: Decodable { var pkgdrop_storage: Int; var volumes: [Volume] }
        guard let r = try? JSONDecoder().decode(Reply.self, from: d), r.pkgdrop_storage == 1 else { return nil }
        let v = r.volumes.filter { $0.total > 0 && $0.free >= 0 && $0.free <= $0.total }
        let s = Storage(volumes: v)
        return s.main == nil ? nil : s
    }
}

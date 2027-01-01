import Foundation

public enum PkgKind: Int, Codable {
    case game = 0, patch, dlc, app, other

    /// Place in the queue: what an update or add-on needs comes before it.
    var order: Int {
        switch self {
        case .game, .app: return 0
        case .patch: return 1
        case .dlc: return 2
        case .other: return 3
        }
    }

    public var label: String {
        switch self {
        case .game: return tr("Gra", "Game")
        case .patch: return tr("Aktualizacja", "Update")
        case .dlc: return tr("Dodatek", "Add-on")
        case .app: return tr("Aplikacja", "App")
        case .other: return tr("Pakiet", "Package")
        }
    }
}

public struct PkgInfo: Equatable, Codable {
    public var contentID = ""
    public var title = ""
    public var titleID = ""
    public var version = ""
    public var kind = PkgKind.other
    /// Np. "5.05". Puste, gdy pakiet tego nie podaje.
    public var firmware = ""
    /// The size recorded in the package header.
    public var declaredSize: Int64 = 0
    public var icon: Data?

    public init() {}
}

/// Reads the package header, param.sfo and icon without loading the whole file.
public enum PkgReader {
    public static let magic = Data([0x7F, 0x43, 0x4E, 0x54])
    public typealias Fetch = (_ offset: Int64, _ count: Int) -> Data?

    public static let notPackage = Problem("To nie jest pakiet PS4. Sprawdź, czy plik pobrał się w całości.",
                                           "This is not a PS4 package. Check that the file downloaded completely.")

    public static func read(file: URL) throws -> PkgInfo {
        let h: FileHandle
        do { h = try FileHandle(forReadingFrom: file) } catch {
            throw Problem("Nie można odczytać pliku. Sprawdź, czy nadal istnieje i czy PkgDrop ma do niego dostęp.",
                          "The file can't be read. Check that it still exists and that PkgDrop can access it.")
        }
        defer { try? h.close() }
        return try read { off, n in
            guard (try? h.seek(toOffset: UInt64(off))) != nil else { return nil }
            return try? h.read(upToCount: n)
        }
    }

    public static func read(_ fetch: Fetch) throws -> PkgInfo {
        guard let head = fetch(0, 0x1000), head.count >= 0x64, head.prefix(4) == magic else { throw notPackage }
        var info = PkgInfo()
        info.contentID = ascii(head, 0x40, 36)
        info.declaredSize = head.count >= 0x438 ? Int64(clamping: head.be64(0x430)) : 0
        let count = Int(head.be32(0x10)), table = Int64(head.be32(0x18))
        guard (1...4096).contains(count), let t = fetch(table, count * 32), t.count == count * 32 else { return info }
        for i in 0..<count {
            let e = i * 32, id = t.be32(e), off = Int64(t.be32(e + 16)), size = Int(t.be32(e + 20))
            if id == 0x1000, (20...1_000_000).contains(size), let d = fetch(off, size), d.count == size {
                apply(sfo(d), to: &info)
            } else if id == 0x1200, (8...8_000_000).contains(size), let d = fetch(off, size), d.count == size,
                      d.prefix(4) == Data([0x89, 0x50, 0x4E, 0x47]) {
                info.icon = d
            }
        }
        return info
    }

    static func apply(_ v: [String: Any], to info: inout PkgInfo) {
        info.title = (v["TITLE"] as? String ?? "").replacingOccurrences(of: "\n", with: " ")
        info.titleID = v["TITLE_ID"] as? String ?? ""
        let cat = (v["CATEGORY"] as? String ?? "").lowercased()
        switch cat {
        case "gd": info.kind = .game
        case "gp": info.kind = .patch
        case "ac": info.kind = .dlc
        case let c where c.hasPrefix("gd"): info.kind = .app
        default: info.kind = .other
        }
        let app = v["APP_VER"] as? String ?? "", ver = v["VERSION"] as? String ?? ""
        info.version = clean(app.isEmpty ? ver : app)
        if let s = v["SYSTEM_VER"] as? UInt32, s >> 24 != 0 {
            info.firmware = String(format: "%x.%02x", s >> 24, (s >> 16) & 0xFF)
        }
    }

    /// "01.02" -> "1.02"
    static func clean(_ v: String) -> String {
        v.hasPrefix("0") && v.count > 1 && v.dropFirst().first != "." ? String(v.dropFirst()) : v
    }

    static func sfo(_ d: Data) -> [String: Any] {
        guard d.count >= 20, d.prefix(4) == Data([0, 0x50, 0x53, 0x46]) else { return [:] }
        let keys = Int(d.le32(8)), data = Int(d.le32(12)), n = Int(d.le32(16))
        guard n <= 512, 20 + n * 16 <= d.count else { return [:] }
        var out: [String: Any] = [:]
        for i in 0..<n {
            let e = 20 + i * 16
            let k = keys + Int(d.le16(e)), fmt = d.le16(e + 2), len = Int(d.le32(e + 4)), off = data + Int(d.le32(e + 12))
            guard k < d.count, len >= 0, off >= 0, off + len <= d.count else { continue }
            let key = ascii(d, k, min(64, d.count - k))
            if fmt == 0x0404, len == 4 {
                out[key] = d.le32(off)
            } else {
                let raw = d.at(off, len).prefix { $0 != 0 }
                out[key] = String(decoding: raw, as: UTF8.self)
            }
        }
        return out
    }

    static func ascii(_ d: Data, _ off: Int, _ n: Int) -> String {
        guard off + n <= d.count else { return "" }
        return String(decoding: d.at(off, n).prefix { $0 != 0 }.filter { (0x20..<0x7F).contains($0) }, as: UTF8.self)
    }
}

extension Data {
    func at(_ off: Int, _ n: Int) -> Data { subdata(in: startIndex + off ..< startIndex + off + n) }
    func be32(_ o: Int) -> UInt32 { at(o, 4).reduce(0) { $0 << 8 | UInt32($1) } }
    func be64(_ o: Int) -> UInt64 { at(o, 8).reduce(0) { $0 << 8 | UInt64($1) } }
    func le32(_ o: Int) -> UInt32 { at(o, 4).reversed().reduce(0) { $0 << 8 | UInt32($1) } }
    func le16(_ o: Int) -> UInt16 { at(o, 2).reversed().reduce(0) { $0 << 8 | UInt16($1) } }
}

public enum Firmware {
    /// "11.00" -> 1100. nil when the text is not a version.
    public static func number(_ s: String) -> Int? {
        let p = s.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".").split(separator: ".", omittingEmptySubsequences: false)
        guard p.count == 2, let a = Int(p[0]), let b = Int(p[1]), (1...99).contains(a), (1...2).contains(p[1].count), b >= 0 else { return nil }
        return a * 100 + (p[1].count == 1 ? b * 10 : b)
    }

    public static func tooOld(console: String, needs: String) -> Bool {
        guard let c = number(console), let n = number(needs) else { return false }
        return n > c
    }
}

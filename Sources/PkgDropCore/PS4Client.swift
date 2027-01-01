import Foundation

/// Rozmowa z Remote Package Installer na konsoli.
public struct PS4Client {
    public static let defaultPort: UInt16 = 12800
    static let duplicate: UInt32 = 0x8099_0015, installed: UInt32 = 0x8099_0088, noSpace: UInt32 = 0x8099_0085
    static let missingFile: UInt32 = 0x8099_1404
    // The installer can't register the task, usually because a partly-downloaded
    // file from an earlier, interrupted send is still on the console.
    static let leftover: UInt32 = 0x8099_0086

    public let ip: String
    public let port: UInt16
    /// How long a fully downloaded task must stand still before it counts as stuck.
    var settle = 20.0
    var ftpPort = FTP.port
    public init(ip: String, port: UInt16 = PS4Client.defaultPort) { self.ip = ip; self.port = port }

    public enum Status { case ready, closed, silent }

    /// Tells a working installer from a port that is merely open: a suspended app, or another program using it.
    public func status() -> Status {
        guard let s = Socket.connect(ip, port, timeout: 2) else { return .closed }
        s.close()
        let r = try? call("is_exists", ["title_id": "CUSA00000"], timeout: 5)
        return r?.json["status"] is String ? .ready : .silent
    }

    static let offline = Problem("Otwórz na PS4 Remote PKG Installer (np. NextGen) i zostaw go na ekranie. Jeśli już jest otwarty, sprawdź, czy PkgDrop ma dostęp do sieci lokalnej w Ustawieniach systemowych Maca.",
                                 "On the PS4, open Remote PKG Installer (e.g. NextGen) and leave it on screen. If it's already open, check that PkgDrop has Local Network access in the Mac's System Settings.")

    struct Reply {
        var json: [String: Any]
        var ok: Bool { json["status"] as? String == "success" }
        var code: UInt32? { (json["error_code"] as? NSNumber).map { UInt32(truncatingIfNeeded: $0.int64Value) } }
        func int(_ k: String) -> Int64? { (json[k] as? NSNumber)?.int64Value }
    }

    struct Progress: Equatable {
        var error: UInt32; var done: Int64; var total: Int64
        var preparing: Int64 = 0, copied: Int64 = 0
    }

    /// Free bytes on the console's internal drive, from GoldHEN's FTP server or else the installer. nil when neither gives a possible value.
    public func freeSpace() -> Int64? {
        if let n = FTP.quietSpace(ip: ip, port: ftpPort) { return n }
        guard let s = Socket.connect(ip, port, timeout: 3) else { return nil }
        defer { s.close() }
        s.setTimeout(5)
        guard s.write(Data("GET /api/v2/storage HTTP/1.1\r\nHost: \(ip):\(port)\r\nConnection: close\r\n\r\n".utf8)),
              let body = try? PS4Client.readBody(s), let r = try? PS4Client.parse(body), let d = r.json["data"] as? [String: Any],
              let free = (d["free"] as? NSNumber)?.int64Value, let total = (d["total"] as? NSNumber)?.int64Value,
              free > 0, free <= total, (50_000_000_000...20_000_000_000_000).contains(total) else { return nil }
        return free
    }

    func call(_ path: String, _ body: [String: Any], timeout: Double = 60) throws -> Reply {
        guard let s = Socket.connect(ip, port, timeout: min(timeout, 5)) else { throw PS4Client.offline }
        defer { s.close() }
        s.setTimeout(timeout)
        let json = try JSONSerialization.data(withJSONObject: body, options: .withoutEscapingSlashes)
        var out = Data("POST /api/\(path) HTTP/1.1\r\nHost: \(ip):\(port)\r\nAccept-Encoding: identity\r\nContent-Type: application/json\r\nContent-Length: \(json.count)\r\n\r\n".utf8)
        out.append(json)
        guard s.write(out) else { throw PS4Client.offline }
        return try PS4Client.parse(try PS4Client.readBody(s))
    }

    static func readBody(_ s: Socket) throws -> Data {
        var d = Data()
        let end = Data("\r\n\r\n".utf8)
        while d.count < 1_000_000 {
            if let r = d.range(of: end) {
                let head = String(decoding: d[..<r.lowerBound], as: UTF8.self).lowercased()
                if let l = head.components(separatedBy: "\r\n").first(where: { $0.hasPrefix("content-length:") }),
                   let n = Int(l.dropFirst(15).trimmingCharacters(in: .whitespaces)), d.count - r.upperBound >= n {
                    return Data(d[r.upperBound..<(r.upperBound + n)])
                }
            }
            guard let more = s.read(16_384) else { throw offline }
            if more.isEmpty { break }
            d.append(more)
        }
        guard let r = d.range(of: end) else { throw offline }
        return Data(d[r.upperBound...])
    }

    /// The installer returns some numbers as 0x..., which JSON does not allow.
    static func parse(_ d: Data) throws -> Reply {
        var t = String(decoding: d, as: UTF8.self)
        if let a = t.firstIndex(of: "{"), let b = t.lastIndex(of: "}"), a < b { t = String(t[a...b]) }
        let re = try! NSRegularExpression(pattern: ":\\s*0x([0-9a-fA-F]{1,16})")
        for m in re.matches(in: t, range: NSRange(t.startIndex..., in: t)).reversed() {
            guard let all = Range(m.range, in: t), let hex = Range(m.range(at: 1), in: t), let v = UInt64(t[hex], radix: 16) else { continue }
            t.replaceSubrange(all, with: ": \(v)")
        }
        if let o = try? JSONSerialization.jsonObject(with: Data(t.utf8)) as? [String: Any] { return Reply(json: o) }
        let s = String(t.prefix(150))
        throw Problem("PS4 odpowiedziała niezrozumiale: \(s.isEmpty ? "pusta odpowiedź" : s)", "The PS4 sent an unexpected reply: \(s.isEmpty ? "empty reply" : s)")
    }

    func install(_ urls: [String], timeout: Double = 90) throws -> Reply { try call("install", ["type": "direct", "packages": urls], timeout: timeout) }

    func exists(_ titleID: String) -> Bool {
        let e = (try? call("is_exists", ["title_id": titleID], timeout: 8))?.json["exists"]
        return e as? Bool ?? (e as? String == "true")
    }

    func progress(_ task: Int64) throws -> Progress? {
        let r = try call("get_task_progress", ["task_id": task], timeout: 8)
        guard r.ok else { return nil }
        return Progress(error: UInt32(truncatingIfNeeded: r.int("error") ?? 0),
                        done: r.int("transferred_total") ?? r.int("transferred") ?? 0,
                        total: r.int("length_total") ?? r.int("length") ?? 0,
                        preparing: r.int("preparing_percent") ?? 0, copied: r.int("local_copy_percent") ?? 0)
    }

    func pause(_ task: Int64, timeout: Double = 10) -> Bool { (try? call("pause_task", ["task_id": task], timeout: timeout))?.ok ?? false }

    func resume(_ task: Int64) -> Bool {
        if (try? call("resume_task", ["task_id": task], timeout: 10))?.ok ?? false { return true }
        return (try? call("start_task", ["task_id": task], timeout: 10))?.ok ?? false
    }

    @discardableResult
    func drop(_ task: Int64) -> Bool {
        _ = try? call("stop_task", ["task_id": task], timeout: 10)
        return (try? call("unregister_task", ["task_id": task], timeout: 10))?.ok ?? false
    }

    /// True when a fully downloaded task is still installing or has just finished; false when it stands still.
    private func finishing(_ task: Int64, _ start: Progress) throws -> Bool {
        for _ in 0..<5 {
            Thread.sleep(forTimeInterval: settle / 5)
            guard let now = try progress(task) else { return true }
            if now.error != 0 { return false }
            if now != start { return true }
        }
        return false
    }

    /// Removes an interrupted or stuck task for the same package from the PS4. Leaves a running download or installation alone.
    func clearDuplicate(contentID: String) throws -> Bool {
        guard contentID.count == 36 else { return false }
        for sub in [6, 8, 7, 9] {
            let r = try call("find_task", ["content_id": contentID, "sub_type": sub], timeout: 15)
            guard r.ok, let task = r.int("task_id"), task >= 0 else { continue }
            if let a = try progress(task), a.error == 0 {
                if a.total > 0, a.done >= a.total {
                    guard try finishing(task, a) else { return drop(task) }
                    throw Problem("PS4 już pobrała ten pakiet. Sprawdź w jej powiadomieniach, czy instalacja się skończyła.",
                                  "The PS4 has already downloaded this package. Check its notifications to see if the installation finished.")
                }
                Thread.sleep(forTimeInterval: 4)
                if let b = try progress(task), b.error == 0, b.done != a.done {
                    throw Problem("PS4 już pobiera ten pakiet. Postęp widać w jej powiadomieniach.",
                                  "The PS4 is already downloading this package. Its notifications show the progress.")
                }
            }
            return drop(task)
        }
        return false
    }

    static func hex(_ c: UInt32) -> String { String(format: "0x%08X", c) }

    static func explain(_ r: Reply, link: Bool) -> Problem {
        if let c = r.code {
            switch c {
            case installed: return alreadyInstalled
            case duplicate:
                return Problem("Ten pakiet jest już na liście pobierania PS4. Usuń go z jej powiadomień i spróbuj ponownie.",
                               "This package is already in the PS4's download list. Delete it from the PS4's notifications and try again.")
            case noSpace: return Problem("Na PS4 brakuje miejsca.", "The PS4 is out of storage space.")
            case leftover:
                return Problem("Na PS4 został niedokończony plik z poprzedniej próby. Usuń go w powiadomieniach PS4 (Powiadomienia → Pobieranie) i spróbuj ponownie.",
                               "A partly-downloaded file from an earlier attempt is still on the PS4. Delete it in the PS4's notifications (Notifications → Downloads) and try again.")
            default: return Problem("PS4 odrzuciła pakiet (kod \(hex(c))).", "The PS4 rejected the package (code \(hex(c))).")
            }
        }
        let e = r.json["error"] as? String ?? ""
        if e.contains("prerequisites") {
            return link
                ? Problem("PS4 nie może pobrać pliku z tego linku.", "The PS4 can't download the file from this link.")
                : Problem("PS4 nie może pobrać pliku z Maca. Sprawdź, czy zapora macOS nie blokuje PkgDrop.",
                          "The PS4 can't download the file from the Mac. Check that the macOS firewall isn't blocking PkgDrop.")
        }
        return Problem("PS4 odrzuciła pakiet: \(e)", "The PS4 rejected the package: \(e)")
    }

    static let alreadyInstalled = Problem("Ten pakiet jest już zainstalowany na PS4.", "This package is already installed on the PS4.")

    static func stopped(_ c: UInt32, link: Bool) -> Problem {
        if c == missingFile {
            return link ? Problem("Pod tym linkiem nie ma pliku. Sprawdź adres.", "There's no file at this link. Check the address.")
                : Problem("PS4 nie znalazła pliku na Macu. Wyślij go jeszcze raz.", "The PS4 couldn't find the file on the Mac. Send it again.")
        }
        return Problem("PS4 przerwała pobieranie (kod \(hex(c))).", "The PS4 stopped the download (code \(hex(c))).")
    }
}

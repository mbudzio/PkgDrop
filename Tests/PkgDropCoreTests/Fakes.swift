import Darwin
import Foundation
@testable import PkgDropCore

/// Buduje mały, poprawnie zbudowany pakiet testowy.
enum TestPkg {
    static func be(_ v: UInt64, _ n: Int) -> Data { Data((0..<n).reversed().map { UInt8(truncatingIfNeeded: v >> (UInt64($0) * 8)) }) }
    static func le(_ v: UInt32, _ n: Int) -> Data { Data((0..<n).map { UInt8(truncatingIfNeeded: v >> (UInt32($0) * 8)) }) }

    static func sfo(_ s: [(String, String)], system: UInt32) -> Data {
        var keys = Data(), vals = Data(), index = Data()
        let all: [(String, Data, UInt16)] = s.map { ($0.0, Data($0.1.utf8) + [0], 0x0204) } + [("SYSTEM_VER", le(system, 4), 0x0404)]
        for (k, v, f) in all {
            index += le(UInt32(keys.count), 2) + le(UInt32(f), 2) + le(UInt32(v.count), 4) + le(UInt32(v.count), 4) + le(UInt32(vals.count), 4)
            keys += Data(k.utf8) + [0]
            vals += v
        }
        let k = 20 + index.count
        return Data([0, 0x50, 0x53, 0x46, 1, 1, 0, 0]) + le(UInt32(k), 4) + le(UInt32(k + keys.count), 4) + le(UInt32(all.count), 4) + index + keys + vals
    }

    static func make(title: String = "Górski Szlak", id: String = "ABCD12345", cat: String = "gd", system: UInt32 = 0x05050000, size: Int = 300_000, declared: Int? = nil) -> Data {
        let sfo = sfo([("APP_VER", "01.02"), ("CATEGORY", cat), ("TITLE", title), ("TITLE_ID", id)], system: system)
        let png = Data([0x89, 0x50, 0x4E, 0x47, 1, 2, 3, 4, 5])
        var d = Data(count: 0x2000)
        func put(_ o: Int, _ x: Data) { d.replaceSubrange(o..<o + x.count, with: x) }
        put(0, PkgReader.magic); put(0x10, be(2, 4)); put(0x18, be(0x1000, 4))
        put(0x40, Data("XX0000-\(id)_00-0000000000000000".utf8))
        put(0x430, be(UInt64(declared ?? size), 8))
        put(0x1000, be(0x1000, 4)); put(0x1010, be(0x1800, 4) + be(UInt64(sfo.count), 4))
        put(0x1020, be(0x1200, 4)); put(0x1030, be(0x1C00, 4) + be(UInt64(png.count), 4))
        put(0x1800, sfo); put(0x1C00, png)
        while d.count < size { d.append(UInt8(truncatingIfNeeded: d.count &* 31 >> 3)) }
        return d
    }
}

/// Udaje Remote Package Installer: pobiera pakiet z podanego adresu, fragmentami i z dopisanymi parametrami.
final class FakePS4 {
    /// What happens to a task once it is downloaded.
    enum Finish { case stay, copy, leave, fail }
    var finish = Finish.stay
    var existing: Set<String> = []
    struct Task { var url = ""; var more: [String] = []; var sizes: [Int] = []; var data = Data(); var total = 0; var paused = false; var gone = false; var error = 0; var cid = ""; var installing = false; var copied = 0 }
    var server: HTTPServer!
    let lock = NSLock()
    var tasks: [Int: Task] = [:]
    var calls: [String] = []
    var next = 133
    var piece = 40_000
    var delay = 0.0
    var installReply: String?
    var duplicateOnce = false
    var muteProgress = false
    var maxActive = 0
    var space: (free: Int64, total: Int64)?

    init() throws {
        server = HTTPServer { [unowned self] q, c in self.handle(q, c) }
        try server.start(ports: [0])
    }

    func with<T>(_ f: () -> T) -> T { lock.lock(); defer { lock.unlock() }; return f() }
    static func get(_ url: String, _ a: Int, _ b: Int) -> (Int, Data) {
        var d = Data()
        let o = Web.get(URL(string: url)!, headers: ["Range": "bytes=\(a)-\(b)"]) { d.append($0); return true }
        return (o.status, d)
    }

    func handle(_ q: Request, _ c: Connection) {
        let o = (try? JSONSerialization.jsonObject(with: c.body(limit: 100_000) ?? Data())) as? [String: Any] ?? [:]
        let cmd = String(q.path.dropFirst(5)), id = o["task_id"] as? Int ?? -1
        with { calls.append(cmd) }
        c.keepAlive = false
        func say(_ s: String) { c.send(200, Data(s.utf8)) }
        let ok = "{ \"status\": \"success\" }\n"
        switch cmd {
        case "install":
            if let r = with({ installReply }) { return say(r) }
            if with({ let d = duplicateOnce; duplicateOnce = false; return d }) { return say("{ \"status\": \"fail\", \"error_code\": 0x80990015 }\n") }
            let url = (o["packages"] as? [String])?.first ?? ""
            let (st, head) = FakePS4.get(url, 0, 0x1FFF)
            guard st == 206, let info = try? PkgReader.read({ a, n in head.count >= Int(a) + n ? head.subdata(in: Int(a)..<Int(a) + n) : nil }) else {
                return say("{ \"status\": \"fail\", \"error\": \"Unable to set up prerequisites for package '\(url)'.\" }\n")
            }
            let t: Int = with { next += 1; tasks[next] = Task(url: url, more: Array(((o["packages"] as? [String]) ?? []).dropFirst()), total: Int(info.declaredSize), cid: info.contentID); return next }
            Thread { [weak self] in self?.download(t) }.start()
            say("{ \"status\": \"success\", \"task_id\": \(t), \"title\": \"\(info.title)\" }\n")
        case "get_task_progress":
            if with({ muteProgress }) { c.socket.shutdown(); return }
            guard let t = with({ () -> Task? in
                if tasks[id]?.installing == true { tasks[id]?.copied += 1 }
                if let t = tasks[id], t.total > 0, t.data.count >= t.total {
                    switch finish {
                    case .stay: break
                    case .copy: tasks[id]?.copied = min(100, t.copied + 20)
                    case .leave: tasks[id]?.copied += 1; if t.copied > 2 { tasks[id] = nil }
                    case .fail: tasks[id]?.error = 5
                    }
                }
                return tasks[id]
            }) else { return say("{ \"status\": \"fail\", \"error_code\": 0x80990010 }\n") }
            say(String(format: "{ \"status\": \"success\", \"bits\": 0x0, \"error\": %d, \"length\": 0x%X, \"transferred\": 0x%X, \"length_total\": 0x%X, \"transferred_total\": 0x%X, \"num_index\": 0, \"rest_sec\": 1, \"local_copy_percent\": %d }\n", t.error, t.total, t.data.count, t.total, t.data.count, t.copied))
        case "v2/storage":
            guard let s = with({ space }) else { c.send(404); return }
            say("{\"status\":\"success\",\"data\":{\"free\":\(s.free),\"total\":\(s.total)}}")
        case "is_exists":
            let t = o["title_id"] as? String ?? ""
            say("{ \"status\": \"success\", \"exists\": \"\(with { existing.contains(t) })\" }")
        case "find_task": say("{ \"status\": \"success\", \"task_id\": 77 }")
        case "pause_task": with { tasks[id]?.paused = true }; say(ok)
        case "resume_task":
            let failed: Bool = with { let e = tasks[id].map { $0.error != 0 } ?? false; tasks[id]?.paused = false; tasks[id]?.error = 0; return e }
            if failed { Thread { [weak self] in self?.download(id) }.start() }
            say(ok)
        case "unregister_task": with { tasks[id] = nil }; say(ok)
        default: say(ok)
        }
    }

    func download(_ id: Int) {
        while let t = with({ tasks[id] }), t.data.count < t.total, t.error == 0 {
            if t.paused { usleep(20_000); continue }
            with { maxActive = max(maxActive, tasks.values.filter { $0.data.count < $0.total && $0.error == 0 }.count) }
            // the parts of a split package follow each other
            let urls = [t.url] + t.more, done = t.sizes.reduce(0, +)
            if t.sizes.count < urls.count, t.sizes.isEmpty || t.data.count == done {
                var n = 0
                _ = Web.get(URL(string: urls[t.sizes.count])!, headers: ["Range": "bytes=0-0"], head: { r in
                    n = Int(r.value(forHTTPHeaderField: "Content-Range")?.split(separator: "/").last ?? "") ?? 0
                    return true
                }) { _ in true }
                guard n > 0 else { with { tasks[id]?.error = -2137452540 }; continue }
                with { tasks[id]?.sizes.append(n) }
                continue
            }
            let at = t.sizes.count - 1, start = done - t.sizes[at]
            let a = t.data.count - start, b = min(a + piece, t.sizes[at]) - 1
            let (st, d) = FakePS4.get(urls[at] + "?product=0123&downloadId=00000\(id)&du=000", a, b)
            with {
                if st == 206 { tasks[id]?.data.append(d) } else { tasks[id]?.error = -2137452540 }
            }
            if delay > 0 { Thread.sleep(forTimeInterval: delay) }
        }
    }
}

/// Stands in for GoldHEN's BinLoader: takes one program, then answers once on the second port.
final class FakeLoader {
    private(set) var port: UInt16 = 0
    private(set) var answerPort: UInt16 = 0
    private let lock = NSLock()
    private var data = Data()
    var received: Data { lock.lock(); defer { lock.unlock() }; return data }

    private static func listener(_ port: inout UInt16) -> Int32 {
        let fd = Darwin.socket(AF_INET, SOCK_STREAM, 0)
        var on: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &on, socklen_t(MemoryLayout<Int32>.size))
        var a = Socket.address("127.0.0.1", port)!
        var n = socklen_t(MemoryLayout<sockaddr_in>.size)
        withUnsafeMutablePointer(to: &a) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { p in
            _ = Darwin.bind(fd, p, n); _ = Darwin.listen(fd, 1); _ = getsockname(fd, p, &n)
        } }
        port = UInt16(bigEndian: a.sin_port)
        return fd
    }

    /// A program that is already running. Gives its port.
    static func answering(_ text: String) -> UInt16 {
        var p: UInt16 = 0
        let fd = listener(&p)
        Thread {
            let c = Socket(fd: Darwin.accept(fd, nil, nil))
            _ = c.write(Data(text.utf8))
            c.close(); Darwin.close(fd)
        }.start()
        return p
    }

    init(answer: String?) {
        var p: UInt16 = 0, q: UInt16 = 0
        let fd = FakeLoader.listener(&p)
        Darwin.close(FakeLoader.listener(&q))
        port = p; answerPort = q
        Thread { [self] in
            let s = Socket(fd: Darwin.accept(fd, nil, nil))
            while let d = s.read(4096), !d.isEmpty { lock.lock(); data.append(d); lock.unlock() }
            s.close(); Darwin.close(fd)
            guard let answer else { return }
            usleep(600_000)
            let f = FakeLoader.listener(&q)
            let c = Socket(fd: Darwin.accept(f, nil, nil))
            _ = c.write(Data(answer.utf8))
            c.close(); Darwin.close(f)
        }.start()
    }
}

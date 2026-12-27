import Darwin
import Foundation

public struct Request {
    public var method = ""
    public var target = ""
    public var headers: [String: String] = [:]
    public var client = ""
    public var path: String { String(target.prefix { $0 != "?" }) }
    public var length: Int64? { headers["content-length"].flatMap { Int64($0) } }
}

/// One connection. Handled on its own thread.
public final class Connection {
    let socket: Socket
    private var buffer = Data()
    private(set) var bodyLeft: Int64 = 0
    var keepAlive = true

    init(_ s: Socket) { socket = s }

    func readRequest(client: String) -> Request? {
        while true {
            if let r = buffer.range(of: Data("\r\n\r\n".utf8)) {
                let text = String(decoding: buffer[buffer.startIndex..<r.lowerBound], as: UTF8.self)
                buffer = Data(buffer[r.upperBound...])
                let lines = text.components(separatedBy: "\r\n")
                let first = lines[0].split(separator: " ")
                guard first.count >= 2 else { return nil }
                var q = Request(method: String(first[0]), target: String(first[1]), headers: [:], client: client)
                for l in lines.dropFirst() {
                    guard let c = l.firstIndex(of: ":") else { continue }
                    q.headers[l[..<c].lowercased()] = l[l.index(after: c)...].trimmingCharacters(in: .whitespaces)
                }
                bodyLeft = max(0, q.length ?? 0)
                keepAlive = (first.count > 2 && first[2] == "HTTP/1.1") && q.headers["connection"]?.lowercased() != "close"
                if q.headers["transfer-encoding"] != nil { keepAlive = false }
                return q
            }
            guard buffer.count < 32_768, let d = socket.read(8192), !d.isEmpty else { return nil }
            buffer.append(d)
        }
    }

    /// The next chunk of the body. nil on error, empty data at the end.
    func readBody(_ max: Int) -> Data? {
        guard bodyLeft > 0 else { return Data() }
        let want = Int(min(Int64(max), bodyLeft))
        let d: Data
        if buffer.isEmpty {
            guard let r = socket.read(want), !r.isEmpty else { return nil }
            d = r
        } else {
            d = Data(buffer.prefix(want))
            buffer = Data(buffer.dropFirst(want))
        }
        bodyLeft -= Int64(d.count)
        return d
    }

    func body(limit: Int) -> Data? {
        guard bodyLeft <= Int64(limit) else { return nil }
        var out = Data()
        while bodyLeft > 0 {
            guard let d = readBody(65_536) else { return nil }
            out.append(d)
        }
        return out
    }

    @discardableResult
    func send(_ code: Int, _ body: Data = Data(), type: String = "application/json; charset=utf-8",
              headers: [String: String] = [:], head: Bool = false, length: Int64? = nil) -> Bool {
        if bodyLeft > 0 { keepAlive = false }
        let names = [200: "OK", 206: "Partial Content", 303: "See Other", 400: "Bad Request", 401: "Unauthorized", 403: "Forbidden",
                     404: "Not Found", 413: "Payload Too Large", 416: "Range Not Satisfiable", 429: "Too Many Requests", 507: "Insufficient Storage"]
        var t = "HTTP/1.1 \(code) \(names[code] ?? "Error")\r\nContent-Type: \(type)\r\nContent-Length: \(length ?? Int64(body.count))\r\n"
        for (k, v) in headers { t += "\(k): \(v)\r\n" }
        t += "Connection: \(keepAlive ? "keep-alive" : "close")\r\n\r\n"
        var out = Data(t.utf8)
        if !head { out.append(body) }
        let ok = socket.write(out)
        if !ok { keepAlive = false }
        return ok
    }
}

public final class HTTPServer {
    public typealias Handler = (Request, Connection) -> Void
    public private(set) var port: UInt16 = 0
    private let handler: Handler
    private var fd: Int32 = -1
    private let lock = NSLock()
    private var open: [ObjectIdentifier: Socket] = [:]
    private var running = false

    public init(handler: @escaping Handler) { self.handler = handler }

    /// Zajmuje pierwszy wolny port z listy. 0 oznacza dowolny.
    public func start(ports: [UInt16]) throws {
        for p in ports {
            let f = socket(AF_INET, SOCK_STREAM, 0)
            guard f >= 0 else { continue }
            var on: Int32 = 1
            setsockopt(f, SOL_SOCKET, SO_REUSEADDR, &on, socklen_t(MemoryLayout<Int32>.size))
            _ = fcntl(f, F_SETFD, FD_CLOEXEC)
            var a = Socket.address("0.0.0.0", p)!
            var n = socklen_t(MemoryLayout<sockaddr_in>.size)
            let ok = withUnsafePointer(to: &a) {
                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(f, $0, n) == 0 }
            }
            guard ok, listen(f, 64) == 0 else { Darwin.close(f); continue }
            _ = withUnsafeMutablePointer(to: &a) {
                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { getsockname(f, $0, &n) }
            }
            port = UInt16(bigEndian: a.sin_port)
            fd = f
            running = true
            let t = Thread { [weak self] in self?.accept(f) }
            t.name = "http-accept"
            t.start()
            return
        }
        throw Problem("Nie można uruchomić serwera plików: porty 8090–8099 są zajęte.",
                      "The file server can't start: ports 8090–8099 are in use.")
    }

    public func stop() {
        lock.lock()
        running = false
        let all = Array(open.values)
        lock.unlock()
        if fd >= 0 { Darwin.close(fd); fd = -1 }
        all.forEach { $0.shutdown() }
    }

    private func accept(_ f: Int32) {
        while true {
            var a = sockaddr_in()
            var n = socklen_t(MemoryLayout<sockaddr_in>.size)
            let c = withUnsafeMutablePointer(to: &a) {
                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { Darwin.accept(f, $0, &n) }
            }
            lock.lock()
            let alive = running, busy = open.count
            lock.unlock()
            guard alive else { if c >= 0 { Darwin.close(c) }; return }
            guard c >= 0 else { usleep(50_000); continue }
            guard busy < 96 else { Darwin.close(c); continue }
            let s = Socket(fd: c), ip = Net.text(a.sin_addr)
            s.setTimeout(120)
            lock.lock(); open[ObjectIdentifier(s)] = s; lock.unlock()
            let t = Thread { [weak self] in
                self?.serve(s, ip)
                s.close()
                guard let self else { return }
                self.lock.lock(); self.open[ObjectIdentifier(s)] = nil; self.lock.unlock()
            }
            t.qualityOfService = .userInitiated
            t.start()
        }
    }

    private func serve(_ s: Socket, _ ip: String) {
        let c = Connection(s)
        while let q = c.readRequest(client: ip) {
            autoreleasepool { handler(q, c) }
            if !c.keepAlive || c.bodyLeft > 0 { return }
        }
    }
}

/// Sends a file or a byte range of it.
enum FileSender {
    static func range(_ header: String?, size: Int64) -> (start: Int64, end: Int64, partial: Bool)? {
        guard let h = header?.trimmingCharacters(in: .whitespaces), h.hasPrefix("bytes="), !h.contains(",") else { return (0, size - 1, false) }
        let p = h.dropFirst(6).split(separator: "-", omittingEmptySubsequences: false)
        guard p.count == 2 else { return (0, size - 1, false) }
        if p[0].isEmpty {
            guard let n = Int64(p[1]), n > 0 else { return nil }
            return (max(0, size - n), size - 1, true)
        }
        guard let a = Int64(p[0]), a >= 0, a < size else { return nil }
        let b = p[1].isEmpty ? size - 1 : min(Int64(p[1]) ?? size - 1, size - 1)
        return a <= b ? (a, b, true) : nil
    }

    static func send(_ file: URL, _ q: Request, _ c: Connection, progress: (_ from: Int64, _ count: Int64) -> Bool) {
        let fd = open(file.path, O_RDONLY)
        guard fd >= 0 else { c.send(404); return }
        defer { Darwin.close(fd) }
        var st = stat()
        fstat(fd, &st)
        let size = Int64(st.st_size)
        guard size > 0, let r = range(q.headers["range"], size: size) else {
            c.send(416, headers: ["Content-Range": "bytes */\(size)"])
            return
        }
        var h = ["Accept-Ranges": "bytes"]
        if r.partial { h["Content-Range"] = "bytes \(r.start)-\(r.end)/\(size)" }
        let head = q.method == "HEAD"
        guard c.send(r.partial ? 206 : 200, type: "application/octet-stream", headers: h, head: true, length: r.end - r.start + 1), !head else { return }
        let chunk = 1 << 20
        let buf = UnsafeMutableRawPointer.allocate(byteCount: chunk, alignment: 16_384)
        defer { buf.deallocate() }
        var pos = r.start
        while pos <= r.end {
            let n = pread(fd, buf, Int(min(Int64(chunk), r.end - pos + 1)), pos)
            guard n > 0, c.socket.write(buf, n), progress(pos, Int64(n)) else { c.keepAlive = false; return }
            pos += Int64(n)
        }
    }
}

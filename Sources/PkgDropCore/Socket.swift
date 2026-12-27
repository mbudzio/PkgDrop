import Darwin
import Foundation

/// Cienka warstwa na gniazda TCP z limitami czasu.
public final class Socket {
    let fd: Int32
    private var closed = false
    private let lock = NSLock()

    init(fd: Int32) {
        self.fd = fd
        var on: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
        setsockopt(fd, IPPROTO_TCP, TCP_NODELAY, &on, socklen_t(MemoryLayout<Int32>.size))
    }

    deinit { close() }

    func close() {
        lock.lock(); defer { lock.unlock() }
        if !closed { closed = true; Darwin.close(fd) }
    }

    /// Breaks off a read or write that is running on another thread.
    func shutdown() {
        lock.lock(); defer { lock.unlock() }
        if !closed { Darwin.shutdown(fd, SHUT_RDWR) }
    }

    func setTimeout(_ seconds: Double) {
        var tv = timeval(tv_sec: Int(seconds), tv_usec: Int32((seconds - floor(seconds)) * 1_000_000))
        let n = socklen_t(MemoryLayout<timeval>.size)
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, n)
        setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &tv, n)
    }

    static func address(_ ip: String, _ port: UInt16) -> sockaddr_in? {
        var a = sockaddr_in()
        a.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        a.sin_family = sa_family_t(AF_INET)
        a.sin_port = port.bigEndian
        return inet_pton(AF_INET, ip, &a.sin_addr) == 1 ? a : nil
    }

    static func connect(_ ip: String, _ port: UInt16, timeout: Double) -> Socket? {
        guard var a = address(ip, port) else { return nil }
        let fd = Darwin.socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else { return nil }
        let s = Socket(fd: fd)
        let flags = fcntl(fd, F_GETFL, 0)
        _ = fcntl(fd, F_SETFL, flags | O_NONBLOCK)
        let r = withUnsafePointer(to: &a) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.connect(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        if r != 0 {
            guard errno == EINPROGRESS else { return nil }
            var p = pollfd(fd: fd, events: Int16(POLLOUT), revents: 0)
            guard poll(&p, 1, Int32(timeout * 1000)) == 1 else { return nil }
            var err: Int32 = 0
            var n = socklen_t(MemoryLayout<Int32>.size)
            getsockopt(fd, SOL_SOCKET, SO_ERROR, &err, &n)
            guard err == 0 else { return nil }
        }
        _ = fcntl(fd, F_SETFL, flags)
        s.setTimeout(timeout)
        return s
    }

    /// nil: error or timeout. Empty data: the other side closed the connection.
    func read(_ max: Int) -> Data? {
        var buf = [UInt8](repeating: 0, count: max)
        while true {
            let n = recv(fd, &buf, max, 0)
            if n >= 0 { return Data(buf[0..<n]) }
            if errno != EINTR { return nil }
        }
    }

    func write(_ p: UnsafeRawPointer, _ count: Int) -> Bool {
        var done = 0
        while done < count {
            let n = send(fd, p + done, count - done, 0)
            if n > 0 { done += n } else if n < 0 && errno == EINTR { continue } else { return false }
        }
        return true
    }

    func write(_ data: Data) -> Bool {
        data.isEmpty || data.withUnsafeBytes { write($0.baseAddress!, data.count) }
    }
}

public enum Net {
    /// The Mac's address as seen from the network that holds the given console.
    public static func localIP(toward ip: String) -> String? {
        guard var a = Socket.address(ip, 9) else { return nil }
        let fd = Darwin.socket(AF_INET, SOCK_DGRAM, 0)
        guard fd >= 0 else { return nil }
        defer { Darwin.close(fd) }
        var n = socklen_t(MemoryLayout<sockaddr_in>.size)
        let ok = withUnsafePointer(to: &a) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { Darwin.connect(fd, $0, n) }
        }
        guard ok == 0 else { return nil }
        var me = sockaddr_in()
        _ = withUnsafeMutablePointer(to: &me) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { getsockname(fd, $0, &n) }
        }
        return text(me.sin_addr)
    }

    static func text(_ a: in_addr) -> String {
        var a = a
        var buf = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
        inet_ntop(AF_INET, &a, &buf, socklen_t(INET_ADDRSTRLEN))
        return String(cString: buf)
    }

    /// Prywatne adresy IPv4 tego Maca (Wi-Fi i Ethernet).
    public static func localAddresses() -> [String] {
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0 else { return [] }
        defer { freeifaddrs(list) }
        var out: [String] = []
        var p = list
        while let i = p {
            if let sa = i.pointee.ifa_addr, sa.pointee.sa_family == UInt8(AF_INET),
               String(cString: i.pointee.ifa_name).hasPrefix("en"), i.pointee.ifa_flags & UInt32(IFF_UP) != 0 {
                let ip = sa.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { text($0.pointee.sin_addr) }
                if isPrivate(ip), !out.contains(ip) { out.append(ip) }
            }
            p = i.pointee.ifa_next
        }
        return out
    }

    public static func octets(_ ip: String) -> [Int]? {
        let p = ip.split(separator: ".", omittingEmptySubsequences: false)
        guard p.count == 4 else { return nil }
        let n = p.compactMap { s -> Int? in
            guard !s.isEmpty, s.count <= 3, s.allSatisfy({ $0.isASCII && $0.isNumber }), let v = Int(s), v < 256 else { return nil }
            return v
        }
        return n.count == 4 ? n : nil
    }

    public static func isPrivate(_ ip: String) -> Bool {
        guard let o = octets(ip) else { return false }
        return o[0] == 10 || o[0] == 127 || (o[0] == 192 && o[1] == 168) || (o[0] == 172 && (16...31).contains(o[1])) || (o[0] == 169 && o[1] == 254)
    }

    public static func isOpen(_ ip: String, _ port: UInt16, timeout: Double = 0.8) -> Bool {
        guard let s = Socket.connect(ip, port, timeout: timeout) else { return false }
        s.close()
        return true
    }

    /// Looks for devices with the installer port open on this Mac's networks.
    public static func findConsoles(port: UInt16) -> [String] {
        let mine = localAddresses()
        var targets: [String] = []
        for ip in mine {
            let base = ip.split(separator: ".").prefix(3).joined(separator: ".")
            for n in 1...254 where !mine.contains("\(base).\(n)") && !targets.contains("\(base).\(n)") {
                targets.append("\(base).\(n)")
            }
        }
        let lock = NSLock()
        var hits: [String] = []
        let queue = OperationQueue()
        queue.maxConcurrentOperationCount = 48
        for ip in targets {
            queue.addOperation {
                if isOpen(ip, port) { lock.lock(); hits.append(ip); lock.unlock() }
            }
        }
        queue.waitUntilAllOperationsAreFinished()
        return hits.sorted { ($0 as NSString).compare($1, options: .numeric) == .orderedAscending }
    }
}

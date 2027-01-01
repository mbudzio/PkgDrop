import Foundation

/// Asks GoldHEN's FTP server for the free space on the console's drive. Uses only the control connection and changes nothing on the console.
public struct FTP {
    public static let port: UInt16 = 2121
    /// The partition that packages are installed on.
    static let drive = "/user"

    public enum Space: Equatable {
        case free(Int64)
        /// The server answered, but not with a usable number. Holds its exact reply.
        case refused(String)
        /// Nothing answers on the port: the FTP server is off.
        case closed
    }

    struct Reply: Equatable { var code: Int; var text: String }

    private let socket: Socket
    private var rest = Data()
    private init(_ s: Socket) { socket = s }

    public static func space(ip: String, port: UInt16 = FTP.port) -> Space {
        guard let s = Socket.connect(ip, port, timeout: 1.5) else { return .closed }
        defer { s.close() }
        s.setTimeout(3)
        var f = FTP(s)
        guard let hello = f.reply() else { return .refused("") }
        guard hello.code == 220 else { return .refused(hello.text) }
        guard var r = f.ask("USER anonymous") else { return .refused("") }
        if r.code == 331 { guard let p = f.ask("PASS anonymous") else { return .refused("") }; r = p }
        guard r.code == 230 else { return .refused(r.text) }
        // Some servers ignore the path and answer for the current folder, which would be the small system partition.
        guard let c = f.ask("CWD \(drive)") else { return .refused("") }
        guard (200..<300).contains(c.code) else { return .refused(c.text) }
        guard let a = f.ask("AVBL \(drive)") else { return .refused("") }
        _ = s.write(Data("QUIT\r\n".utf8))
        return bytes(a).map(Space.free) ?? .refused(a.text)
    }

    /// "213 123456" gives the bytes. Impossible values give nil.
    static func bytes(_ r: Reply) -> Int64? {
        guard r.code == 213 else { return nil }
        let words = r.text.dropFirst(3).split { !($0.isASCII && $0.isNumber) }
        guard words.count == 1, let n = Int64(words[0]), n > 0, n <= 20_000_000_000_000 else { return nil }
        return n
    }

    private mutating func ask(_ command: String) -> Reply? {
        socket.write(Data((command + "\r\n").utf8)) ? reply() : nil
    }

    /// The last line of a reply. Lines before it ("220-…") are skipped.
    private mutating func reply() -> Reply? {
        for _ in 0..<100 {
            while !rest.contains(10) {
                guard rest.count < 20_000, let d = socket.read(2048), !d.isEmpty else { return nil }
                rest.append(d)
            }
            let end = rest.firstIndex(of: 10)!
            let line = String(decoding: rest[rest.startIndex..<end], as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            rest = Data(rest[rest.index(after: end)...])
            let code = line.prefix(3)
            if code.count == 3, let n = Int(code), n >= 100, line.count == 3 || line.dropFirst(3).first == " " {
                return Reply(code: n, text: String(line.prefix(200)))
            }
        }
        return nil
    }

    // MARK: Background checks

    private static let lock = NSLock()
    private static var refusals: [String: String] = [:]

    /// For regular checks: a console that refused once isn't asked again until PkgDrop restarts.
    static func quietSpace(ip: String, port: UInt16) -> Int64? {
        let key = "\(ip):\(port)"
        lock.lock(); let known = refusals[key] != nil; lock.unlock()
        if known { return nil }
        switch space(ip: ip, port: port) {
        case .free(let n): return n
        case .closed: return nil
        case .refused(let t):
            // No reply at all may be a passing network problem.
            guard !t.isEmpty else { return nil }
            lock.lock(); refusals[key] = t; lock.unlock()
            log("FTP \(key) AVBL: \(t)")
            return nil
        }
    }
}

import Foundation

public final class Log {
    public static let shared = Log()
    private let lock = NSLock()
    private var lines: [String] = []
    private var handle: FileHandle?
    public private(set) var url: URL?
    private let stamp: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return f
    }()

    public func open(_ url: URL) {
        lock.lock(); defer { lock.unlock() }
        let fm = FileManager.default
        try? fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let size = (try? fm.attributesOfItem(atPath: url.path)[.size] as? Int) ?? 0
        if size > 2_000_000 { try? fm.removeItem(at: url) }
        if !fm.fileExists(atPath: url.path) { fm.createFile(atPath: url.path, contents: nil) }
        handle = try? FileHandle(forWritingTo: url)
        _ = try? handle?.seekToEnd()
        self.url = url
    }

    public func add(_ text: String) {
        lock.lock(); defer { lock.unlock() }
        let line = stamp.string(from: Date()) + "  " + text
        lines.append(line)
        if lines.count > 500 { lines.removeFirst(lines.count - 500) }
        try? handle?.write(contentsOf: Data((line + "\n").utf8))
    }

    public var recent: [String] {
        lock.lock(); defer { lock.unlock() }
        return lines
    }
}

func log(_ text: String) { Log.shared.add(text) }

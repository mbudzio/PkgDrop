import CryptoKit
import Foundation

/// A newer release found on GitHub.
public struct Update: Sendable {
    public let version: String
    public let notes: String
    public let page: URL
    public let zip: URL
    public let sha256: URL?
}

/// Checks GitHub Releases for a newer build and installs it in place.
public enum Updater {
    public static let repo = "mbudzio/PkgDrop"

    /// Returns the latest release only if it is newer than `current`.
    public static func check(current: String) async -> Update? {
        guard let url = URL(string: "https://api.github.com/repos/\(repo)/releases/latest") else { return nil }
        var req = URLRequest(url: url)
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        req.setValue("PkgDrop/\(current)", forHTTPHeaderField: "User-Agent")
        req.timeoutInterval = 15
        guard let (data, resp) = try? await URLSession.shared.data(for: req),
              (resp as? HTTPURLResponse)?.statusCode == 200,
              let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let rawTag = o["tag_name"] as? String,
              let assets = o["assets"] as? [[String: Any]] else { return nil }
        let tag = rawTag.trimmingCharacters(in: CharacterSet(charactersIn: "vV "))
        guard isNewer(tag, than: current) else { return nil }
        func asset(_ suffix: String) -> URL? {
            for a in assets {
                if let n = a["name"] as? String, n.hasSuffix(suffix),
                   let u = a["browser_download_url"] as? String, let url = URL(string: u) { return url }
            }
            return nil
        }
        guard let zip = asset(".zip") else { return nil }
        let page = (o["html_url"] as? String).flatMap(URL.init) ?? URL(string: "https://github.com/\(repo)/releases/latest")!
        return Update(version: tag, notes: (o["body"] as? String) ?? "", page: page, zip: zip, sha256: asset(".zip.sha256"))
    }

    /// True when version string `a` is higher than `b` (numeric, dot-separated).
    static func isNewer(_ a: String, than b: String) -> Bool {
        func parts(_ s: String) -> [Int] { s.split(separator: ".").map { Int(String($0.filter(\.isNumber))) ?? 0 } }
        let x = parts(a), y = parts(b)
        for i in 0..<max(x.count, y.count) {
            let l = i < x.count ? x[i] : 0, r = i < y.count ? y[i] : 0
            if l != r { return l > r }
        }
        return false
    }

    /// Downloads and verifies the update, returning the unpacked PkgDrop.app.
    public static func fetch(_ u: Update) async throws -> URL {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("PkgDropUpdate-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        // Download via URLSession, so the file carries no quarantine flag.
        let (tmp, resp) = try await URLSession.shared.download(from: u.zip)
        guard (resp as? HTTPURLResponse)?.statusCode == 200 else { throw problem }
        let zip = dir.appendingPathComponent("PkgDrop.zip")
        try fm.moveItem(at: tmp, to: zip)
        // Verify against the published checksum when present.
        if let s = u.sha256, let (shaData, shaResp) = try? await URLSession.shared.data(from: s),
           (shaResp as? HTTPURLResponse)?.statusCode == 200 {
            let expected = String(decoding: shaData, as: UTF8.self)
                .split(whereSeparator: { $0 == " " || $0 == "\n" || $0 == "\t" }).first.map(String.init)?.lowercased()
            let actual = try sha256(of: zip)
            if let expected, !expected.isEmpty, expected != actual {
                throw Problem("Pobrany plik nie zgadza się z sumą kontrolną. Spróbuj ponownie.",
                              "The downloaded file doesn't match its checksum. Try again.")
            }
        }
        try run("/usr/bin/ditto", ["-x", "-k", zip.path, dir.path])
        let items = try fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)
        guard let app = items.first(where: { $0.pathExtension == "app" }) else { throw problem }
        return app
    }

    /// Replaces the running app with `newApp` and relaunches it. Call NSApp.terminate after.
    public static func apply(newApp: URL) throws {
        let current = Bundle.main.bundleURL
        guard current.pathExtension == "app" else { throw problem }
        let parent = current.deletingLastPathComponent().path
        guard FileManager.default.isWritableFile(atPath: parent) else {
            throw Problem("Brak uprawnień do podmiany aplikacji w tym miejscu. Przenieś PkgDrop do folderu Programy i spróbuj ponownie.",
                          "No permission to replace the app here. Move PkgDrop to your Applications folder and try again.")
        }
        let pid = ProcessInfo.processInfo.processIdentifier
        func q(_ s: String) -> String { "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'" }
        let script = [
            "while kill -0 \(pid) 2>/dev/null; do sleep 0.3; done",
            "/bin/rm -rf \(q(current.path))",
            "/bin/mv \(q(newApp.path)) \(q(current.path))",
            "/usr/bin/xattr -dr com.apple.quarantine \(q(current.path)) 2>/dev/null || true",
            "/usr/bin/open \(q(current.path))",
        ].joined(separator: "\n")
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", script]
        try p.run()
    }

    static func sha256(of url: URL) throws -> String {
        let d = try Data(contentsOf: url)
        return SHA256.hash(data: d).map { String(format: "%02x", $0) }.joined()
    }

    static func run(_ path: String, _ args: [String]) throws {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = args
        try p.run()
        p.waitUntilExit()
        if p.terminationStatus != 0 { throw problem }
    }

    static let problem = Problem("Nie udało się pobrać aktualizacji.", "The update couldn't be downloaded.")
}

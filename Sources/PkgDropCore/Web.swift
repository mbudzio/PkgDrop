import Foundation

/// Pobieranie z internetu przez Maca, z wznawianiem.
final class Web: NSObject, URLSessionDataDelegate {
    static let agent = "PkgDrop/1.0"

    struct Outcome { var status: Int; var total: Int64; var error: Error? }

    private let done = DispatchSemaphore(value: 0)
    private var onHead: (HTTPURLResponse) -> Bool
    private var onData: (Data) -> Bool
    private var out = Outcome(status: 0, total: 0, error: nil)

    private init(head: @escaping (HTTPURLResponse) -> Bool, data: @escaping (Data) -> Bool) { onHead = head; onData = data }

    static func get(_ url: URL, headers: [String: String] = [:], head: @escaping (HTTPURLResponse) -> Bool = { _ in true },
                    data: @escaping (Data) -> Bool) -> Outcome {
        let w = Web(head: head, data: data)
        let conf = URLSessionConfiguration.ephemeral
        conf.timeoutIntervalForRequest = 45
        conf.timeoutIntervalForResource = 7 * 86_400
        let q = OperationQueue()
        q.maxConcurrentOperationCount = 1
        let s = URLSession(configuration: conf, delegate: w, delegateQueue: q)
        var r = URLRequest(url: url)
        r.setValue(agent, forHTTPHeaderField: "User-Agent")
        r.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
        headers.forEach { r.setValue($1, forHTTPHeaderField: $0) }
        s.dataTask(with: r).resume()
        w.done.wait()
        s.invalidateAndCancel()
        return w.out
    }

    func urlSession(_ s: URLSession, dataTask: URLSessionDataTask, didReceive r: URLResponse, completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        guard let h = r as? HTTPURLResponse else { return completionHandler(.cancel) }
        out.status = h.statusCode
        out.total = max(0, h.expectedContentLength)
        completionHandler(onHead(h) ? .allow : .cancel)
    }

    func urlSession(_ s: URLSession, dataTask: URLSessionDataTask, didReceive d: Data) {
        if !onData(d) { dataTask.cancel() }
    }

    func urlSession(_ s: URLSession, task: URLSessionTask, didCompleteWithError e: Error?) {
        out.error = e
        done.signal()
    }

    static func check(_ o: Outcome) throws {
        switch o.status {
        case 200..<300: return
        case 0:
            let why = o.error?.localizedDescription ?? ""
            throw Problem("Mac nie może połączyć się z tą stroną. \(why)", "The Mac can't connect to this site. \(why)")
        case 404: throw Problem("Pod tym linkiem nie ma pliku. Sprawdź adres.", "There's no file at this link. Check the address.")
        case 401, 403, 429:
            throw Problem("Strona nie pozwala pobrać tego pliku bez logowania albo chwilowo blokuje pobieranie (błąd \(o.status)).",
                          "The site requires a sign-in for this file or is temporarily blocking downloads (error \(o.status)).")
        default: throw Problem("Strona zwróciła błąd \(o.status).", "The site returned error \(o.status).")
        }
    }

    /// A byte range from the internet. nil when the server does not support ranges.
    static func piece(_ url: URL, _ off: Int64, _ n: Int) -> Data? {
        var d = Data()
        let o = get(url, headers: ["Range": "bytes=\(off)-\(off + Int64(n) - 1)"], head: { $0.statusCode == 206 }) { d.append($0); return d.count <= n }
        return o.status == 206 && !d.isEmpty ? Data(d.prefix(n)) : nil
    }
}

public enum Links {
    public static func parse(_ text: String) throws -> URL {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let u = URL(string: t), let s = u.scheme?.lowercased(), ["http", "https"].contains(s), let h = u.host, !h.isEmpty,
              t.rangeOfCharacter(from: .whitespacesAndNewlines) == nil else {
            throw Problem("Wklej pełny link, który zaczyna się od http:// lub https://.", "Paste a full link that starts with http:// or https://.")
        }
        return u
    }

    static var gitHubHosts = ["github.com", "www.github.com"]
    static func isGitHub(_ u: URL) -> Bool { gitHubHosts.contains(u.host?.lowercased() ?? "") }

    /// The address a file on GitHub is really served from, over plain http, because the installer
    /// on the console can't use https. It is signed and stops working after about an hour.
    /// nil when the file isn't available that way; then the Mac has to pass it on.
    static func direct(_ file: URL) -> URL? {
        var last: URL?
        _ = Web.get(file, headers: ["Range": "bytes=0-4095"], head: { r in
            if r.statusCode == 206 { last = r.url }
            return false
        }) { _ in false }
        guard let last, !isGitHub(last) || last != file, var c = URLComponents(url: last, resolvingAgainstBaseURL: false) else { return nil }
        c.scheme = "http"
        guard let u = c.url else { return nil }
        // a redirect back to https is no use to the console
        var plain = false
        _ = Web.get(u, headers: ["Range": "bytes=0-4095"], head: { r in
            plain = r.statusCode == 206 && r.url?.scheme == "http"
            return false
        }) { _ in false }
        return plain ? u : nil
    }

    static func name(_ u: URL) -> String {
        let n = u.lastPathComponent
        return n.isEmpty || n == "/" ? (u.host ?? "link") : n
    }

    enum GitHubTarget: Equatable { case file(URL), releases(String) }

    static func github(_ u: URL) throws -> GitHubTarget {
        let p = u.path.split(separator: "/").map(String.init)
        guard p.count >= 2 else {
            throw Problem("To nie jest link do projektu ani pliku na GitHubie.", "This isn't a link to a GitHub project or file.")
        }
        let repo = p[0] + "/" + p[1], rest = Array(p.dropFirst(2))
        let enc = { (s: [String]) in s.map { $0.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? $0 }.joined(separator: "/") }
        if rest.first == "blob", rest.count > 2 { return .file(URL(string: "https://github.com/\(repo)/raw/" + enc(Array(rest.dropFirst())))!) }
        if rest.isEmpty || rest == ["releases"] || rest == ["releases", "latest"] { return .releases("https://api.github.com/repos/\(repo)/releases?per_page=10") }
        if rest.count > 2, rest[0] == "releases", rest[1] == "tag" {
            return .releases("https://api.github.com/repos/\(repo)/releases/tags/" + enc(Array(rest.dropFirst(2))))
        }
        return .file(u)
    }

    static func pickAsset(_ json: Data) throws -> URL {
        let o = try? JSONSerialization.jsonObject(with: json)
        let list = (o as? [[String: Any]]) ?? (o as? [String: Any]).map { [$0] } ?? []
        for rel in list {
            let found = (rel["assets"] as? [[String: Any]] ?? []).filter { ($0["name"] as? String ?? "").lowercased().hasSuffix(".pkg") }
            if found.count == 1, let s = found[0]["browser_download_url"] as? String, let u = URL(string: s) { return u }
            if !found.isEmpty {
                let names = found.prefix(6).compactMap { $0["name"] as? String }.joined(separator: ", ")
                throw Problem("Jest tu kilka plików PKG: \(names). Wklej link do wybranego.", "There are several PKG files here: \(names). Paste a link to the one you want.")
            }
        }
        throw Problem("W wydaniach tego projektu nie ma pliku .pkg. Może być spakowany w ZIP: pobierz go i rozpakuj na Macu.",
                      "This project's releases have no .pkg file. It may be inside a ZIP: download and unpack it on the Mac.")
    }

    /// Zamienia adres strony na GitHubie na adres samego pliku.
    static func resolve(_ u: URL) throws -> URL {
        guard isGitHub(u) else { return u }
        switch try github(u) {
        case .file(let f): return f
        case .releases(let api):
            var d = Data()
            let o = Web.get(URL(string: api)!, headers: ["Accept": "application/vnd.github+json"]) { d.append($0); return d.count < 10_000_000 }
            try Web.check(o)
            return try pickAsset(d)
        }
    }
}

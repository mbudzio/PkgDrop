import XCTest
@testable import PkgDropCore

final class UpdaterTests: XCTestCase {
    private var dir: URL!

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("Updater's test \(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }
    override func tearDown() { try? FileManager.default.removeItem(at: dir) }

    private func app(_ name: String, _ text: String) throws -> URL {
        let u = dir.appendingPathComponent(name)
        try FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        try Data(text.utf8).write(to: u.appendingPathComponent("v"))
        return u
    }
    private func text(_ u: URL) -> String? { try? String(contentsOf: u.appendingPathComponent("v"), encoding: .utf8) }

    func testVersions() {
        XCTAssertTrue(Updater.isNewer("1.0.10", than: "1.0.9"))
        XCTAssertTrue(Updater.isNewer("1.1", than: "1.0.9"))
        XCTAssertFalse(Updater.isNewer("1.0", than: "1.0.0"))
        XCTAssertFalse(Updater.isNewer("1.0.6", than: "1.0.7"))
    }

    func testSwapWaitsForTheOldAppAndReplacesIt() throws {
        let current = try app("PkgDrop.app", "old"), new = try app("new.app", "new")
        let running = Process()
        running.executableURL = URL(fileURLWithPath: "/bin/sleep"); running.arguments = ["2"]
        try running.run()
        let start = Date()
        try Updater.run("/bin/sh", ["-c", Updater.swapScript(pid: running.processIdentifier, current: current, newApp: new, open: "/bin/ls")])
        XCTAssertGreaterThan(Date().timeIntervalSince(start), 1.5)
        XCTAssertEqual(text(current), "new")
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: dir.path), ["PkgDrop.app"])
    }

    func testFailedSwapKeepsTheOldApp() throws {
        let current = try app("PkgDrop.app", "old")
        try Updater.run("/bin/sh", ["-c", Updater.swapScript(pid: 999_999, current: current, newApp: dir.appendingPathComponent("missing.app"), open: "/bin/ls")])
        XCTAssertEqual(text(current), "old")
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: dir.path), ["PkgDrop.app"])
    }

    /// Downloads the real latest release: checksum, unpacking and signature.
    func testDownloadsPublishedRelease() async throws {
        let found: Update?
        do { found = try await Updater.check(current: "0.1") } catch { throw XCTSkip("GitHub isn't reachable or limits requests") }
        let u = try XCTUnwrap(found)
        let new = try await Updater.fetch(u)
        defer { try? FileManager.default.removeItem(at: new.deletingLastPathComponent()) }
        XCTAssertEqual(Bundle(url: new)?.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String, u.version)
        let bad = Update(version: u.version, notes: "", page: u.page, zip: u.zip, sha256: u.zip)
        do { _ = try await Updater.fetch(bad); XCTFail("Installed with a wrong checksum") } catch {}
        print("AKTUALIZACJA: pobrano i sprawdzono \(u.version)")
    }
}

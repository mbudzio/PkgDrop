import XCTest
@testable import PkgDropCore

final class StorageTests: XCTestCase {
    // As on a PS4 with system 13.50, whose settings show 408.5 GB and 74.52 GB free.
    let real = #"{"pkgdrop_storage":1,"volumes":[{"path":"/user","total":408485543936,"free":74515877888}]}"# + "\n"

    func testReadsTheDrives() throws {
        let l = FakeLoader(answer: real)
        let s = try Storage.start(ip: "127.0.0.1", loader: l.port, port: l.answerPort, wait: 5)
        XCTAssertEqual(s.main, .init(path: "/user", total: 408_485_543_936, free: 74_515_877_888))
        XCTAssertNil(s.extended)
        XCTAssertEqual(l.received, StorageProgram.code)
    }

    func testRunningProgramIsntStartedAgain() throws {
        let running = FakeLoader.answering(real)
        XCTAssertEqual(try Storage.start(ip: "127.0.0.1", loader: 1, port: running).main?.free, 74_515_877_888)
    }

    func testProblems() {
        func problem(_ f: () throws -> Storage) -> Problem? { do { _ = try f(); return nil } catch { return error as? Problem } }
        XCTAssertEqual(problem { try Storage.start(ip: "127.0.0.1", loader: 1, port: 1) }, Storage.loaderOff)
        let quiet = FakeLoader(answer: nil)
        XCTAssertEqual(problem { try Storage.start(ip: "127.0.0.1", loader: quiet.port, port: quiet.answerPort, wait: 1) }, Storage.silent)
    }

    func testParsing() {
        func p(_ v: String) -> Storage? { Storage.parse(Data("{\"pkgdrop_storage\":1,\"volumes\":[\(v)]}".utf8)) }
        let user = #"{"path":"/user","total":100,"free":5}"#
        XCTAssertEqual(p(user + #",{"path":"/mnt/ext0","total":200,"free":150}"#)?.extended?.free, 150)
        XCTAssertNil(p(#"{"path":"/user","total":100,"free":500}"#))
        XCTAssertNil(Storage.parse(Data("hello".utf8)))
    }

    /// The program in the app must be the one built from console/storage.c.
    func testProgramMatchesTheBuiltFile() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        XCTAssertEqual(StorageProgram.code, try Data(contentsOf: root.appendingPathComponent("console/pkgdrop-storage.bin")))
    }
}

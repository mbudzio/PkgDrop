import XCTest
@testable import PkgDropCore

final class FTPTests: XCTestCase {
    private let login = ["USER anonymous": "331 Password needed", "PASS anonymous": "230 User logged in", "CWD /user": "250 OK"]

    func testReadsFreeSpace() {
        let f = FakeFTP(hello: "220-Hello\r\n220 Ready", login.merging(["AVBL /user": "213 421640000000"]) { $1 })
        XCTAssertEqual(FTP.space(ip: "127.0.0.1", port: f.port), .free(421_640_000_000))
        XCTAssertEqual(Array(f.commands.prefix(4)), ["USER anonymous", "PASS anonymous", "CWD /user", "AVBL /user"])
        var c = PS4Client(ip: "127.0.0.1", port: 1); c.ftpPort = f.port
        XCTAssertEqual(c.freeSpace(), 421_640_000_000)
    }

    func testUnsupportedCommandIsReportedAndAskedOnce() {
        let f = FakeFTP(login)
        XCTAssertEqual(FTP.space(ip: "127.0.0.1", port: f.port), .refused("502 Sorry, command not implemented. :("))
        XCTAssertNil(FTP.quietSpace(ip: "127.0.0.1", port: f.port))
        XCTAssertNil(FTP.quietSpace(ip: "127.0.0.1", port: f.port))
        XCTAssertEqual(f.commands.filter { $0.hasPrefix("AVBL") }.count, 2)
    }

    func testFallsBackToTheInstaller() throws {
        let f = FakeFTP(login), ps4 = try FakePS4()
        ps4.space = (100_000_000_000, 900_000_000_000)
        var c = PS4Client(ip: "127.0.0.1", port: ps4.server.port); c.ftpPort = f.port
        XCTAssertEqual(c.freeSpace(), 100_000_000_000)
    }

    func testClosedPort() { XCTAssertEqual(FTP.space(ip: "127.0.0.1", port: 1), .closed) }

    func testNumbers() {
        func b(_ s: String) -> Int64? { FTP.bytes(.init(code: Int(s.prefix(3))!, text: s)) }
        XCTAssertEqual(b("213 5000"), 5000)
        XCTAssertNil(b("213 0"))
        XCTAssertNil(b("213 8735234811112718336"))
        XCTAssertNil(b("213 10 of 20"))
        XCTAssertNil(b("200 5000"))
    }
}

import XCTest
@testable import PkgDropCore

final class CoreTests: XCTestCase {
    var dir: URL!
    var ps4: FakePS4!
    var queue: SendQueue!
    var remote: Remote!

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("pkgdrop-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        ps4 = try FakePS4()
        queue = SendQueue(folder: dir.appendingPathComponent("kopie"))
        queue.ps4Port = ps4.server.port
        queue.tick = 0.05; queue.retryDelay = 0.2; queue.silence = 0.5; queue.keepOwn = 0.1; queue.settle = 0.5; queue.confirmTime = 0.2
        remote = Remote(queue: queue)
        try remote.start(ports: [0])
        queue.use(Console(name: "Test", ip: "127.0.0.1", firmware: "9.00"))
        queue.start()
    }

    override func tearDown() {
        queue.stop(); remote.stop(); ps4.server.stop()
        try? FileManager.default.removeItem(at: dir)
    }

    func file(_ name: String, _ d: Data) throws -> URL {
        let u = dir.appendingPathComponent(name)
        try d.write(to: u)
        return u
    }

    @discardableResult
    func wait(_ s: ItemState, _ i: Int = 0, _ seconds: Double = 15, line: UInt = #line) -> QueueItem {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end {
            let all = queue.snapshot()
            if all.count > i, all[i].state == s { return all[i] }
            usleep(10_000)
        }
        XCTFail("Brak stanu \(s): \(queue.snapshot().map { "\($0.state) \($0.error?.pl ?? "") \($0.note?.pl ?? "")" })", line: line)
        return queue.snapshot().first ?? QueueItem()
    }

    func testReadsPackage() throws {
        let i = try PkgReader.read(file: file("a.pkg", TestPkg.make()))
        XCTAssertEqual(i.title, "Górski Szlak")
        XCTAssertEqual(i.titleID, "ABCD12345")
        XCTAssertEqual(i.version, "1.02")
        XCTAssertEqual(i.firmware, "5.05")
        XCTAssertEqual(i.kind, .game)
        XCTAssertEqual(i.contentID, "XX0000-ABCD12345_00-0000000000000000")
        XCTAssertEqual(i.declaredSize, 300_000)
        XCTAssertNotNil(i.icon)
        XCTAssertThrowsError(try PkgReader.read(file: file("b.pkg", Data("<html>".utf8))))
    }

    func testDamagedPackagesDontCrash() throws {
        let good = TestPkg.make(size: 0x2000)
        for k in 0..<3000 {
            var d = good
            for _ in 0..<8 { d[Int.random(in: 4..<d.count)] = UInt8.random(in: 0...255) }
            if k % 3 == 0 { d = d.prefix(Int.random(in: 0..<d.count)) }
            _ = try? PkgReader.read { a, n in a >= 0 && a < Int64(d.count) ? Data(d.dropFirst(Int(a)).prefix(n)) : nil }
        }
    }

    func testFirmware() {
        XCTAssertTrue(Firmware.tooOld(console: "9.00", needs: "11.00"))
        XCTAssertFalse(Firmware.tooOld(console: "11.00", needs: "9.00"))
        XCTAssertFalse(Firmware.tooOld(console: "9.00", needs: "9.00"))
        XCTAssertFalse(Firmware.tooOld(console: "", needs: "11.00"))
        XCTAssertNil(Firmware.number("abc"))
    }

    func testSendsWholeFileUnchanged() throws {
        let d = TestPkg.make(size: 900_001)
        XCTAssertEqual(queue.add(files: [try file("gra ze spacją.pkg", d)]), [])
        XCTAssertEqual(wait(.done).fraction, 1)
        XCTAssertEqual(ps4.with { ps4.tasks.values.first?.data }, d)
    }

    func testQueueSendsOneAtATimeInOrder() throws {
        ps4.delay = 0.02
        let a = try file("1 dodatek.pkg", TestPkg.make(title: "DLC", cat: "ac"))
        let b = try file("2 latka.pkg", TestPkg.make(title: "Patch", cat: "gp"))
        let c = try file("3 gra.pkg", TestPkg.make(title: "Gra"))
        queue.add(files: [a, b, c])
        XCTAssertEqual(queue.snapshot().map(\.title), ["Gra", "Patch", "DLC"])
        wait(.done, 2)
        XCTAssertEqual(ps4.with { ps4.maxActive }, 1)
        XCTAssertEqual(ps4.with { ps4.tasks.count }, 3)
    }

    func testPauseResumeCancel() throws {
        ps4.delay = 0.05
        queue.add(files: [try file("a.pkg", TestPkg.make(size: 2_000_000))])
        let id = wait(.sending).id
        queue.pause(id)
        wait(.paused)
        usleep(200_000)
        let n = queue.snapshot()[0].bytes
        usleep(400_000)
        XCTAssertEqual(queue.snapshot()[0].bytes, n)
        queue.resume(id)
        wait(.sending)
        queue.remove(id)
        XCTAssertTrue(queue.snapshot().isEmpty)
        let end = Date().addingTimeInterval(5)
        while Date() < end, !ps4.with({ ps4.tasks.isEmpty }) { usleep(20_000) }
        XCTAssertTrue(ps4.with { ps4.tasks.isEmpty })
        XCTAssertTrue(ps4.with { ps4.calls.contains("stop_task") })
    }

    func testStoppedPackageStaysAndCanBeSentAgain() throws {
        ps4.delay = 0.05
        let d = TestPkg.make(size: 2_000_000)
        queue.add(files: [try file("a.pkg", d)])
        let id = wait(.sending).id
        queue.cancel(id)
        XCTAssertTrue(wait(.failed).error?.en.contains("Sending stopped") ?? false)
        XCTAssertTrue(ps4.with { ps4.tasks.isEmpty })
        ps4.delay = 0
        try queue.retry(id)
        wait(.done)
        XCTAssertEqual(ps4.with { ps4.tasks.values.first?.data }, d)
        queue.cancel(id)
        XCTAssertTrue(queue.snapshot().isEmpty)
    }

    func titles() -> [String] { queue.snapshot().map(\.title) }

    func testPackagesOfOneTitleStayTogether() throws {
        queue.holdAll(true)
        queue.add(files: [try file("a.pkg", TestPkg.make(title: "A", id: "AAAA00001")), try file("b.pkg", TestPkg.make(title: "B", id: "BBBB00001"))])
        queue.add(files: [try file("ad.pkg", TestPkg.make(title: "A dlc", id: "AAAA00001", cat: "ac"))])
        queue.add(files: [try file("ap.pkg", TestPkg.make(title: "A patch", id: "AAAA00001", cat: "gp"))])
        XCTAssertEqual(titles(), ["A", "A patch", "A dlc", "B"])
        let ids = queue.snapshot().map(\.id)
        queue.move(ids[3], to: ids[0])
        XCTAssertEqual(titles(), ["B", "A", "A patch", "A dlc"])
        queue.move(ids[3], to: ids[2])
        XCTAssertEqual(titles(), ["A", "A patch", "A dlc", "B"])
    }

    func testUpdateWaitsForItsGame() throws {
        queue.add(files: [try file("a.pkg", TestPkg.make(title: "A", id: "AAAA00001", system: 0x11000000)),
                          try file("ap.pkg", TestPkg.make(title: "A patch", id: "AAAA00001", cat: "gp")),
                          try file("b.pkg", TestPkg.make(title: "B", id: "BBBB00001"))])
        func item(_ t: String) -> QueueItem { queue.snapshot().first { $0.title == t }! }
        let end = Date().addingTimeInterval(10)
        while Date() < end, item("B").state != .done { usleep(20_000) }
        XCTAssertEqual(item("B").state, .done)
        XCTAssertEqual(item("A").state, .held)
        XCTAssertEqual(item("A patch").state, .waiting)
        XCTAssertTrue(item("A patch").blocked)
        XCTAssertEqual(QueueGroup.split(queue.snapshot()).map(\.group), [.attention, .next, .sent])
        queue.sendAnyway(item("A").id)
        while Date() < end, item("A patch").state != .done { usleep(20_000) }
        XCTAssertEqual(item("A").state, .done)
        XCTAssertEqual(item("A patch").state, .done)
        XCTAssertLessThan(item("A").finishedAt!, item("A patch").finishedAt!)
    }

    func testUpdateCanBeSentWithoutItsGame() throws {
        queue.add(files: [try file("a.pkg", TestPkg.make(title: "A", system: 0x11000000)), try file("ap.pkg", TestPkg.make(title: "A patch", cat: "gp"))])
        wait(.held)
        XCTAssertTrue(queue.snapshot()[1].blocked)
        queue.sendAnyway(queue.snapshot()[1].id)
        let end = Date().addingTimeInterval(10)
        while Date() < end, !queue.snapshot().contains(where: { $0.title == "A patch" && $0.state == .done }) { usleep(20_000) }
        XCTAssertEqual(queue.snapshot().first { $0.title == "A patch" }?.state, .done)
        XCTAssertEqual(queue.snapshot().first { $0.title == "A" }?.state, .held)
    }

    func testSkipPausedAndReturnToIt() throws {
        ps4.delay = 0.05
        let d = TestPkg.make(title: "A", id: "AAAA00001", size: 2_000_000)
        queue.add(files: [try file("a.pkg", d), try file("b.pkg", TestPkg.make(title: "B", id: "BBBB00001"))])
        let id = wait(.sending).id
        queue.pause(id)
        XCTAssertTrue(wait(.paused).canSkip)
        queue.skip(id)
        wait(.done, 1)
        XCTAssertEqual(queue.snapshot()[0].state, .parked)
        XCTAssertGreaterThan(queue.snapshot()[0].bytes, 0)
        queue.resume(id)
        wait(.done)
        XCTAssertEqual(ps4.with { ps4.calls.filter { $0 == "install" }.count }, 2)
        XCTAssertTrue(ps4.with { ps4.tasks.values.contains { $0.data == d } })
    }

    func testRemovingSkippedStopsItOnThePS4() throws {
        ps4.delay = 0.05
        queue.add(files: [try file("a.pkg", TestPkg.make(title: "A", id: "AAAA00001", size: 2_000_000)), try file("b.pkg", TestPkg.make(title: "B", id: "BBBB00001"))])
        let id = wait(.sending).id
        queue.pause(id)
        wait(.paused)
        queue.skip(id)
        wait(.parked)
        queue.cancel(id)
        let end = Date().addingTimeInterval(5)
        while Date() < end, !ps4.with({ ps4.calls.contains("unregister_task") }) { usleep(20_000) }
        XCTAssertTrue(ps4.with { ps4.calls.contains("unregister_task") })
    }

    func testFreeSpace() throws {
        ps4.space = (100_000, 500_000_000_000)
        queue.add(files: [try file("a.pkg", TestPkg.make())])
        let i = wait(.held)
        XCTAssertTrue(i.error?.pl.contains("brakuje 200 KB") ?? false, i.error?.pl ?? "")
        queue.sendAnyway(i.id)
        wait(.done)
        // an impossible answer is ignored
        ps4.with { ps4.space = (421_640_000_000_000, 500_000_000_000_000) }
        queue.clearFinished()
        queue.add(files: [try file("b.pkg", TestPkg.make())])
        wait(.done)
    }

    func testSpaceReader() throws {
        queue.readSpace(with: { $0 == "127.0.0.1" ? 100_000 : nil })
        queue.add(files: [try file("a.pkg", TestPkg.make())])
        XCTAssertTrue(wait(.held).error?.pl.contains("brakuje 200 KB") ?? false)
        queue.readSpace(with: nil)
        try queue.retry(queue.snapshot()[0].id)
        wait(.done)
    }

    func testRetryIsNext() throws {
        ps4.installReply = "{ \"status\": \"fail\", \"error_code\": 0x80990085 }"
        queue.add(files: [try file("a.pkg", TestPkg.make(title: "A", id: "AAAA00001"))])
        wait(.failed)
        queue.holdAll(true)
        queue.add(files: [try file("b.pkg", TestPkg.make(title: "B", id: "BBBB00001"))])
        queue.add(files: [try file("c.pkg", TestPkg.make(title: "C", id: "CCCC00001"))])
        try queue.retry(queue.snapshot()[0].id)
        XCTAssertEqual(titles(), ["A", "B", "C"])
        let all = queue.snapshot()
        queue.move(all[0].id, to: all[2].id)
        XCTAssertEqual(titles(), ["B", "C", "A"])
    }

    func testQueueSurvivesRestart() throws {
        let a = try file("a.pkg", TestPkg.make(title: "A")), b = try file("b.pkg", TestPkg.make(title: "B"))
        queue.add(files: [a])
        wait(.done)
        queue.holdAll(true)
        queue.add(files: [b])
        try queue.add(link: "http://192.168.0.9/c.pkg")
        queue.stop()
        let again = SendQueue(folder: queue.folder)
        XCTAssertEqual(again.snapshot().map(\.title), ["A", "B", "c.pkg"])
        XCTAssertEqual(again.snapshot().map(\.state), [.done, .waiting, .waiting])
        XCTAssertTrue(again.isHeld)
        // after resuming, the restored package is really sent
        remote.stop()
        let server = Remote(queue: again)
        try server.start(ports: [0])
        again.ps4Port = ps4.server.port; again.tick = 0.05; again.retryDelay = 0.2; again.confirmTime = 0.2
        again.use(Console(name: "Test", ip: "127.0.0.1", firmware: "9.00"))
        again.start()
        again.holdAll(false)
        let end = Date().addingTimeInterval(10)
        while Date() < end, again.snapshot()[1].state != .done { usleep(20_000) }
        XCTAssertEqual(again.snapshot()[1].state, .done)
        XCTAssertNotNil(again.snapshot()[1].info.icon)
        again.stop(); server.stop()
    }

    func testInterruptedPackageWaitsAfterRestart() throws {
        ps4.delay = 0.05
        queue.add(files: [try file("a.pkg", TestPkg.make(size: 2_000_000))])
        wait(.sending)
        queue.stop()
        usleep(300_000)
        XCTAssertEqual(SendQueue(folder: queue.folder).snapshot().map(\.state), [.waiting])
    }

    func testInstallationIsConfirmed() throws {
        ps4.finish = .copy
        queue.confirmTime = 5
        queue.add(files: [try file("a.pkg", TestPkg.make())])
        let end = Date().addingTimeInterval(5)
        while Date() < end, !queue.snapshot()[0].installing { usleep(5_000) }
        XCTAssertTrue(queue.snapshot()[0].installing)
        XCTAssertTrue(wait(.done).installed)
    }

    func testFinishedTaskThatLeavesThePS4IsInstalled() throws {
        ps4.finish = .leave
        queue.confirmTime = 5
        queue.add(files: [try file("a.pkg", TestPkg.make())])
        XCTAssertTrue(wait(.done).installed)
    }

    func testUnconfirmedInstallationIsOnlySent() throws {
        queue.add(files: [try file("a.pkg", TestPkg.make())])
        XCTAssertFalse(wait(.done).installed)
        ps4.with { ps4.existing = ["ABCD12345"] }
        queue.clearFinished()
        queue.add(files: [try file("b.pkg", TestPkg.make())])
        XCTAssertTrue(wait(.done).installed)
        queue.clearFinished()
        queue.add(files: [try file("p.pkg", TestPkg.make(cat: "gp"))])
        XCTAssertFalse(wait(.done).installed)
    }

    func testInstallationErrorIsReported() throws {
        ps4.finish = .fail
        queue.confirmTime = 5
        queue.add(files: [try file("a.pkg", TestPkg.make())])
        XCTAssertNotNil(wait(.failed).error)
    }

    func testSplitPackage() throws {
        let d = TestPkg.make(size: 1_000_000)
        let a = try file("Gra_0.pkg", d.prefix(400_000)), b = try file("Gra_1.pkg", d.subdata(in: 400_000..<800_000)), c = try file("Gra_2.pkg", d.subdata(in: 800_000..<1_000_000))
        queue.holdAll(true)
        XCTAssertEqual(queue.add(files: [b, a, c]), [])
        XCTAssertEqual(queue.snapshot().count, 1)
        XCTAssertEqual(queue.snapshot()[0].pieces, 3)
        XCTAssertEqual(queue.snapshot()[0].size, 1_000_000)
        XCTAssertEqual(SendQueue(folder: queue.folder).snapshot()[0].pieces, 3)
        queue.holdAll(false)
        wait(.done)
        XCTAssertEqual(ps4.with { ps4.tasks.values.first?.data }, d)
        // packages that only have numbered names stay separate
        let x = try file("Inna_0.pkg", TestPkg.make(id: "AAAA00001")), y = try file("Inna_1.pkg", TestPkg.make(id: "BBBB00001"))
        XCTAssertEqual(SendQueue.pieces(x), [x])
        XCTAssertEqual(SendQueue.pieces(y), [y])
    }

    func testSplitPackageWithAMissingPart() throws {
        let d = TestPkg.make(size: 1_000_000)
        queue.add(files: [try file("Gra_0.pkg", d.prefix(400_000))])
        XCTAssertTrue(wait(.held).error?.en.contains("incomplete") ?? false)
    }

    func testThePS4CanReachTheMac() throws {
        let client = PS4Client(ip: "127.0.0.1", port: ps4.server.port)
        XCTAssertTrue(remote.reachable(from: client))
        XCTAssertTrue(ps4.with { ps4.tasks.isEmpty })
        ps4.installReply = "{ \"status\": \"fail\", \"error\": \"x\" }"
        XCTAssertFalse(remote.reachable(from: client))
    }

    func testConsoleAddress() {
        XCTAssertEqual(Console.parse(address: " 192.168.1.2 ")?.ip, "192.168.1.2")
        XCTAssertNil(Console.parse(address: "192.168.1.2")?.port)
        XCTAssertNil(Console.parse(address: "192.168.1.2:12800")?.port)
        XCTAssertEqual(Console.parse(address: "192.168.1.2:1234")?.port, 1234)
        for bad in ["8.8.8.8", "192.168.1.2:", "192.168.1.2:0", "192.168.1.2:99999", "192.168.1.2:12:3", "abc"] { XCTAssertNil(Console.parse(address: bad), bad) }
        let old = #"{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","name":"PS4","ip":"192.168.1.2","firmware":""}"#
        XCTAssertEqual(try? JSONDecoder().decode(Console.self, from: Data(old.utf8)).address, "192.168.1.2")
    }

    func testAnotherPort() throws {
        queue.ps4Port = 1
        queue.use(Console(name: "Test", ip: "127.0.0.1", firmware: "9.00", port: ps4.server.port))
        queue.add(files: [try file("a.pkg", TestPkg.make())])
        wait(.done)
    }

    /// Sends part of a package, closes PkgDrop, runs `between` and opens it again.
    private func reopen(_ d: Data, between: (Int) -> Void = { _ in }) throws -> (SendQueue, Remote) {
        ps4.delay = 0.05
        queue.add(files: [try file("a.pkg", d)])
        wait(.sending)
        let end = Date().addingTimeInterval(5)
        while Date() < end, queue.snapshot()[0].bytes < 200_000 { usleep(10_000) }
        let port = remote.port
        queue.stop()
        remote.stop()
        usleep(200_000)
        between(ps4.with { ps4.tasks.keys.first! })
        ps4.delay = 0
        let again = SendQueue(folder: queue.folder), server = Remote(queue: again)
        try server.start(ports: [port])
        again.ps4Port = ps4.server.port; again.tick = 0.05; again.retryDelay = 0.2; again.settle = 0.5; again.confirmTime = 0.2
        XCTAssertGreaterThan(again.snapshot()[0].bytes, 0)
        again.use(Console(name: "Test", ip: "127.0.0.1", firmware: "9.00"))
        again.start()
        return (again, server)
    }

    private func finish(_ q: SendQueue, _ s: Remote, installs: Int, _ d: Data, line: UInt = #line) {
        let end = Date().addingTimeInterval(15)
        while Date() < end, ![.done, .failed].contains(q.snapshot()[0].state) { usleep(20_000) }
        XCTAssertEqual(q.snapshot()[0].state, .done, q.snapshot()[0].error?.en ?? "", line: line)
        XCTAssertEqual(ps4.with { ps4.calls.filter { $0 == "install" }.count }, installs, line: line)
        XCTAssertTrue(ps4.with { ps4.tasks.values.contains { $0.data == d } }, line: line)
        q.stop(); s.stop()
    }

    func testDownloadContinuesAfterReopening() throws {
        let d = TestPkg.make(size: 2_000_000)
        let (q, s) = try reopen(d) { id in
            XCTAssertTrue(self.ps4.with { self.ps4.tasks[id]!.paused })
            XCTAssertLessThan(self.ps4.with { self.ps4.tasks[id]!.data.count }, 2_000_000)
        }
        finish(q, s, installs: 1, d)
    }

    func testFailedDownloadContinuesAfterReopening() throws {
        let d = TestPkg.make(size: 2_000_000)
        let (q, s) = try reopen(d) { id in self.ps4.with { self.ps4.tasks[id]!.error = 5 }; usleep(100_000) }
        finish(q, s, installs: 1, d)
    }

    func testFileIsSentAgainWhenThePS4ForgotIt() throws {
        let d = TestPkg.make(size: 2_000_000)
        let (q, s) = try reopen(d) { id in self.ps4.with { self.ps4.tasks[id] = nil } }
        finish(q, s, installs: 2, d)
    }

    func testAnotherPackagesTaskIsLeftAlone() throws {
        let d = TestPkg.make(size: 2_000_000)
        var old = 0
        let (q, s) = try reopen(d) { id in old = id; self.ps4.with { self.ps4.tasks[id] = .init(data: Data(count: 5), total: 999, paused: true) } }
        finish(q, s, installs: 2, d)
        XCTAssertEqual(ps4.with { ps4.tasks[old]?.total }, 999)
        XCTAssertTrue(ps4.with { ps4.tasks[old]!.paused })
    }

    func testSkippedPackageSurvivesRestart() throws {
        ps4.delay = 0.05
        queue.add(files: [try file("a.pkg", TestPkg.make(title: "A", id: "AAAA00001", size: 2_000_000)), try file("b.pkg", TestPkg.make(title: "B", id: "BBBB00001"))])
        let id = wait(.sending).id
        queue.pause(id)
        wait(.paused)
        queue.skip(id)
        wait(.done, 1)
        queue.stop()
        let again = SendQueue(folder: queue.folder)
        XCTAssertEqual(again.snapshot().map(\.state), [.parked, .done])
        XCTAssertFalse(again.isHeld)
    }

    func testSameFileIsQueuedOnce() throws {
        let a = try file("a.pkg", TestPkg.make())
        queue.holdAll(true)
        XCTAssertEqual(queue.add(files: [a]), [])
        XCTAssertEqual(queue.add(files: [a]).count, 1)
        XCTAssertEqual(queue.snapshot().count, 1)
        queue.holdAll(false)
        wait(.done)
        XCTAssertEqual(queue.add(files: [a]), [])
        XCTAssertEqual(queue.snapshot().count, 1)
        wait(.done)
    }

    func testDuplicateIsClearedAndSentAgain() throws {
        ps4.duplicateOnce = true
        queue.add(files: [try file("a.pkg", TestPkg.make())])
        wait(.done)
        XCTAssertTrue(ps4.with { ps4.calls.contains("unregister_task") })
        XCTAssertEqual(ps4.with { ps4.calls.filter { $0 == "install" }.count }, 2)
    }

    func testStuckFinishedTaskIsClearedAndSentAgain() throws {
        ps4.duplicateOnce = true
        ps4.tasks[77] = .init(data: Data(count: 10), total: 10)
        queue.add(files: [try file("a.pkg", TestPkg.make())])
        wait(.done)
        XCTAssertNil(ps4.with { ps4.tasks[77] })
        XCTAssertEqual(ps4.with { ps4.calls.filter { $0 == "install" }.count }, 2)
    }

    func testRunningInstallationIsLeftAlone() throws {
        ps4.duplicateOnce = true
        ps4.tasks[77] = .init(data: Data(count: 10), total: 10, installing: true)
        queue.add(files: [try file("a.pkg", TestPkg.make())])
        XCTAssertTrue(wait(.failed).error?.en.contains("already downloaded") ?? false)
        XCTAssertNotNil(ps4.with { ps4.tasks[77] })
        XCTAssertFalse(ps4.with { ps4.calls.contains("unregister_task") })
    }

    func testInstallerStatus() throws {
        XCTAssertEqual(PS4Client(ip: "127.0.0.1", port: ps4.server.port).status(), .ready)
        let other = HTTPServer { _, c in c.keepAlive = false; c.send(200, Data("hello".utf8)) }
        try other.start(ports: [0])
        XCTAssertEqual(PS4Client(ip: "127.0.0.1", port: other.port).status(), .silent)
        let port = other.port
        other.stop()
        XCTAssertEqual(PS4Client(ip: "127.0.0.1", port: port).status(), .closed)
    }

    func testErrorsAreExplained() throws {
        ps4.installReply = "{ \"status\": \"fail\", \"error_code\": 0x80990085 }"
        queue.add(files: [try file("a.pkg", TestPkg.make())])
        XCTAssertEqual(wait(.failed).error?.pl, "Na PS4 brakuje miejsca.")
        ps4.with { ps4.installReply = nil }
        try queue.retry(queue.snapshot()[0].id)
        wait(.done)
    }

    func testNewerFirmwareAsksFirst() throws {
        queue.add(files: [try file("a.pkg", TestPkg.make(system: 0x11000000))])
        let i = wait(.held)
        XCTAssertTrue(i.error!.pl.contains("11.00"))
        XCTAssertFalse(ps4.with { ps4.calls.contains("install") })
        queue.sendAnyway(i.id)
        wait(.done)
    }

    func testIncompleteFileAsksFirst() throws {
        queue.add(files: [try file("a.pkg", TestPkg.make(declared: 5_000_000))])
        wait(.held)
    }

    func testWaitsForConsoleAndThenSends() throws {
        let port = ps4.server.port
        ps4.server.stop()
        usleep(200_000)
        queue.add(files: [try file("a.pkg", TestPkg.make())])
        usleep(600_000)
        XCTAssertEqual(queue.snapshot()[0].state == .failed, false)
        let again = try FakePS4()
        queue.ps4Port = again.server.port
        XCTAssertNotEqual(port, 0)
        wait(.done)
        ps4 = again
    }

    func testDownloadInTheBackgroundIsNoProblem() throws {
        ps4.delay = 0.05
        queue.add(files: [try file("a.pkg", TestPkg.make(size: 4_000_000))])
        wait(.sending)
        ps4.with { ps4.muteProgress = true }
        func until(_ f: (QueueItem) -> Bool) -> Bool {
            let end = Date().addingTimeInterval(4)
            while Date() < end { if f(queue.snapshot()[0]) { return true }; usleep(10_000) }
            return false
        }
        XCTAssertTrue(until { $0.background })
        for _ in 0..<30 { XCTAssertNil(queue.snapshot()[0].note?.en); usleep(20_000) }
        // now it really stops
        ps4.with { for k in ps4.tasks.keys { ps4.tasks[k]!.paused = true } }
        XCTAssertTrue(until { $0.note?.en.contains("has stopped") ?? false })
        XCTAssertFalse(queue.snapshot()[0].background)
        ps4.with { for k in ps4.tasks.keys { ps4.tasks[k]!.paused = false }; ps4.muteProgress = false; ps4.delay = 0 }
        wait(.done)
        XCTAssertFalse(queue.snapshot()[0].background)
    }

    func testInstallerInBackgroundStillFinishes() throws {
        ps4.muteProgress = true
        queue.add(files: [try file("a.pkg", TestPkg.make(size: 1_000_000))])
        wait(.done, 0, 30)
    }

    func testMacHelperFilesAreRejected() throws {
        XCTAssertEqual(queue.add(files: [try file("._a.pkg", TestPkg.make())]).count, 1)
        XCTAssertTrue(queue.snapshot().isEmpty)
    }

    func testLinkFallsBackToMac() throws {
        // PS4 odrzuca link, więc Mac pobiera plik i podaje go sam
        let d = TestPkg.make(size: 700_000)
        let web = HTTPServer { q, c in
            let u = self.dir.appendingPathComponent("web.pkg")
            if q.headers["user-agent"]?.hasPrefix("PkgDrop") == true, q.headers["range"] == nil || q.headers["range"] == "bytes=0-4095" { FileSender.send(u, q, c) { _, _ in true } } else { c.send(404) }
        }
        _ = try file("web.pkg", d)
        try web.start(ports: [0])
        defer { web.stop() }
        try queue.add(link: "http://127.0.0.1:\(web.port)/plik%20testowy.pkg")
        wait(.done, 0, 20)
        XCTAssertEqual(ps4.with { ps4.tasks.values.first?.data }, d)
        XCTAssertEqual(queue.snapshot().first?.direct, false, "Plik poszedł przez Maca")
        usleep(500_000)
        let left = try FileManager.default.contentsOfDirectory(atPath: queue.folder.path)
        XCTAssertEqual(left, [], "Kopia powinna zniknąć po wysłaniu")
    }

    /// A stand-in for GitHub: the page address redirects to a signed one.
    private func gitHub(_ d: Data, serves: @escaping (String?) -> Bool) throws -> HTTPServer {
        let u = try file("asset.pkg", d)
        let web = HTTPServer { q, c in
            if q.path.hasPrefix("/asset") { if serves(q.headers["range"]) { FileSender.send(u, q, c) { _, _ in true } } else { c.send(404) } }
            else { c.keepAlive = false; c.send(303, headers: ["Location": "/asset.pkg?sig=1"]) }
        }
        try web.start(ports: [0])
        Links.gitHubHosts = ["127.0.0.1"]
        return web
    }

    func testGitHubGoesStraightToPS4() throws {
        let d = TestPkg.make(size: 700_000)
        let web = try gitHub(d) { _ in true }
        defer { web.stop(); Links.gitHubHosts = ["github.com", "www.github.com"] }
        try queue.add(link: "http://127.0.0.1:\(web.port)/a/b/releases/download/v1/x.pkg")
        let i = wait(.done, 0, 20)
        XCTAssertTrue(i.direct, "PS4 powinna pobrać plik sama")
        XCTAssertEqual(i.file, "x.pkg")
        XCTAssertEqual(ps4.with { ps4.tasks.values.first?.data }, d)
    }

    func testGitHubFallsBackToMac() throws {
        // the console gets the start of the file, then the address stops working
        let d = TestPkg.make(size: 700_000)
        let web = try gitHub(d) { [nil, "bytes=0-4095", "bytes=0-8191"].contains($0) }
        defer { web.stop(); Links.gitHubHosts = ["github.com", "www.github.com"] }
        try queue.add(link: "http://127.0.0.1:\(web.port)/a/b/releases/download/v1/x.pkg")
        let i = wait(.done, 0, 20)
        XCTAssertFalse(i.direct, "Plik powinien pójść przez Maca")
        XCTAssertTrue(ps4.with { ps4.tasks.values.contains { $0.data == d } })
    }

    func testLinkToPageAndZip() throws {
        let web = HTTPServer { q, c in c.keepAlive = false; c.send(200, q.path == "/a" ? Data("<html>".utf8) : Data("PK\u{3}\u{4}xxxx".utf8)) }
        try web.start(ports: [0])
        defer { web.stop() }
        try queue.add(link: "http://127.0.0.1:\(web.port)/a")
        XCTAssertTrue(wait(.failed).error!.pl.contains("strony"))
        try queue.add(link: "http://127.0.0.1:\(web.port)/b")
        XCTAssertTrue(wait(.failed, 1).error!.pl.contains("ZIP"))
        XCTAssertThrowsError(try queue.add(link: "ftp://x/y"))
        XCTAssertThrowsError(try queue.add(link: "abc"))
    }

    func testGitHubLinks() throws {
        XCTAssertEqual(try Links.github(URL(string: "https://github.com/a/b/blob/main/x/y.pkg")!), .file(URL(string: "https://github.com/a/b/raw/main/x/y.pkg")!))
        XCTAssertEqual(try Links.github(URL(string: "https://github.com/a/b")!), .releases("https://api.github.com/repos/a/b/releases?per_page=10"))
        XCTAssertEqual(try Links.github(URL(string: "https://github.com/a/b/releases/tag/v1")!), .releases("https://api.github.com/repos/a/b/releases/tags/v1"))
        XCTAssertThrowsError(try Links.github(URL(string: "https://github.com/a")!))
        let one = #"[{"assets":[{"name":"a.zip","browser_download_url":"https://x/a.zip"},{"name":"A.PKG","browser_download_url":"https://x/A.PKG"}]}]"#
        XCTAssertEqual(try Links.pickAsset(Data(one.utf8)).absoluteString, "https://x/A.PKG")
        XCTAssertThrowsError(try Links.pickAsset(Data("[]".utf8)))
    }

    func testRanges() {
        XCTAssertTrue(FileSender.range("bytes=0-9", size: 100)! == (0, 9, true))
        XCTAssertTrue(FileSender.range("bytes=90-", size: 100)! == (90, 99, true))
        XCTAssertTrue(FileSender.range("bytes=-10", size: 100)! == (90, 99, true))
        XCTAssertTrue(FileSender.range(nil, size: 100)! == (0, 99, false))
        XCTAssertNil(FileSender.range("bytes=100-", size: 100))
        var c = Coverage()
        c.add(0, 10); c.add(20, 30); c.add(5, 22); c.add(5, 6)
        XCTAssertEqual(c.total, 30)
        XCTAssertEqual(c.parts.count, 1)
    }

    // MARK: Strona na telefon

    func call(_ method: String, _ path: String, _ body: Data = Data("{}".utf8), cookie: String = "", mark: Bool = true, host: String = "127.0.0.1") -> (Int, String, String) {
        let s = Socket.connect("127.0.0.1", remote.port, timeout: 5)!
        _ = s.write(Data("\(method) \(path) HTTP/1.1\r\nHost: \(host)\r\nConnection: close\r\n\(mark ? "X-PkgDrop: 1\r\n" : "")\(cookie.isEmpty ? "" : "Cookie: \(cookie)\r\n")Content-Length: \(body.count)\r\n\r\n".utf8) + body)
        var d = Data()
        while let x = s.read(65_536), !x.isEmpty { d.append(x) }
        let t = String(decoding: d, as: UTF8.self), code = Int(t.split(separator: " ").dropFirst().first ?? "0") ?? 0
        let set = t.components(separatedBy: "Set-Cookie: ").dropFirst().first?.prefix { $0 != ";" } ?? ""
        return (code, String(set), t)
    }

    func testPhonePageNeedsPIN() throws {
        XCTAssertEqual(call("GET", "/").0, 404, "Wyłączona strona nie istnieje")
        remote.update(access: .init(enabled: true, pin: "482913"))
        XCTAssertEqual(call("GET", "/").0, 200)
        XCTAssertEqual(call("GET", "/", host: "evil.example").0, 404)
        XCTAssertEqual(call("GET", "/api/state").0, 401)
        XCTAssertEqual(call("POST", "/api/link", Data(#"{"url":"http://x/a.pkg"}"#.utf8)).0, 401)
        XCTAssertEqual(call("PUT", "/api/upload/a.pkg", TestPkg.make()).0, 401)
        XCTAssertEqual(call("POST", "/api/login", Data(#"{"pin":"482913"}"#.utf8), mark: false).0, 403)
        XCTAssertEqual(call("POST", "/api/login", Data(#"{"pin":"000000"}"#.utf8)).0, 401)
        let (code, cookie, _) = call("POST", "/api/login", Data(#"{"pin":"482 913"}"#.utf8))
        XCTAssertEqual(code, 200)
        XCTAssertEqual(call("GET", "/api/state", cookie: cookie).0, 200)
        let d = TestPkg.make(size: 500_000)
        XCTAssertEqual(call("PUT", "/api/upload/..%2F..%2Fz%20telefonu.pkg", d, cookie: cookie).0, 200)
        wait(.done)
        XCTAssertEqual(ps4.with { ps4.tasks.values.first?.data }, d)
        XCTAssertFalse(FileManager.default.fileExists(atPath: dir.appendingPathComponent("z telefonu.pkg").path))
        XCTAssertEqual(call("PUT", "/api/upload/a.pkg", Data(count: 200), cookie: cookie).0, 400)
        remote.update(access: .init(enabled: true, pin: "111111"))
        XCTAssertEqual(call("GET", "/api/state", cookie: cookie).0, 401, "Nowy PIN wylogowuje")
    }

    func testPINIsLockedAfterFiveTries() {
        remote.update(access: .init(enabled: true, pin: "482913"))
        for _ in 0..<5 { XCTAssertEqual(call("POST", "/api/login", Data(#"{"pin":"1"}"#.utf8)).0, 401) }
        XCTAssertEqual(call("POST", "/api/login", Data(#"{"pin":"482913"}"#.utf8)).0, 429)
    }

    func testReplyWithHexNumbers() throws {
        let r = try PS4Client.parse(Data("{ \"status\": \"success\", \"error\": 0, \"length_total\": 0xFFFFFFFFF }".utf8))
        XCTAssertEqual(r.int("length_total"), 0xFFFFFFFFF)
        XCTAssertEqual(try PS4Client.parse(Data("{ \"status\": \"fail\", \"error_code\": 0x80990015 }".utf8)).code, PS4Client.duplicate)
        XCTAssertThrowsError(try PS4Client.parse(Data()))
    }

    func testLocalSpeed() throws {
        ps4.piece = 40_000_000
        let d = TestPkg.make(size: 0x2000, declared: 400_000_000) + Data(count: 400_000_000 - 0x2000)
        queue.add(files: [try file("duzy.pkg", d)])
        let t = Date()
        wait(.done, 0, 60)
        print("PREDKOSC: \(Int(400 / Date().timeIntervalSince(t))) MB/s")
    }
}

// The whole app driven frame by frame, and its logs pinned: a changed line anywhere (state,
// drawing, sound, rumble) shows here. Pin new values only when the change was meant, and look
// at the pictures first. Up to version 2.2 the pins were the logs of the v1.0 Rust version;
// version 2.3 gave the game the BBC's own landscapes, view, heights and enemies, which
// PlayTests checks directly. The new title page of December 2026 changed the drawing of the title's frames alone;
// the quicker stick, and the sights staying up on moving to another robot, changed what follows those alone. Each hash is the FNV-1a hash of the log's lines, each followed by
// a newline. The scripts are in Tests/TraceScripts.

import Foundation
import XCTest
import SentinelCore

func fnv(_ lines: [String]) -> String {
    var h: UInt64 = 0xcbf2_9ce4_8422_2325
    for l in lines {
        for c in l.utf8 { h ^= UInt64(c); h = h &* 0x100_0000_01b3 }
        h ^= 10; h = h &* 0x100_0000_01b3
    }
    let s = String(h, radix: 16)
    return String(repeating: "0", count: 16 - s.count) + s
}

final class ScriptTests: XCTestCase {
    private var work: URL!

    override func setUpWithError() throws {
        work = FileManager.default.temporaryDirectory.appendingPathComponent("sentinel-trace-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
    }

    override func tearDown() { try? FileManager.default.removeItem(at: work) }

    /// With PIN=1 in the environment, prints the values to pin instead of checking them.
    private func check(_ what: String, _ log: [String], _ count: Int, _ hash: String) {
        if ProcessInfo.processInfo.environment["PIN"] != nil { print("PIN \(what) \(log.count) \(fnv(log))"); return }
        XCTAssertEqual(log.count, count, what)
        XCTAssertEqual(fnv(log), hash, what)
    }

    private func play(_ name: String, _ frames: Int) throws -> [String] {
        let scripts = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("TraceScripts")
        return Trace.run(script: try String(contentsOf: scripts.appendingPathComponent(name + ".txt"), encoding: .utf8), frames: frames, work: work)
    }

    func testEveryLandscape() { check("gen", Trace.gen(), 10554, "407075dccb7c83a8") }

    func testGameLogicScenarios() { check("sim", Trace.sim(), 24797, "7482b6679f11b3a5") }

    /// Title, secret codes, play, panning, sights, actions, pause, function keys, the lab,
    /// a controller, key-strip clicks, Hi-Res and other frame rates.
    func testScriptedPlay() throws { check("ui", try play("ui", 3200), 73556, "b2dfac69f36ab9e6") }

    /// A forced win and the records it saves, then a fresh start that reads them back.
    func testWinAndRecords() throws {
        check("ui2", try play("ui2", 1650), 48704, "ab16f2f041f8d251")
        check("ui3", try play("ui3", 30), 778, "163ef2e4399d9da3")
    }

    /// Landscape 4321 by its code, left to the enemies: game over, rumble, retry.
    func testGameOver() throws { check("ui4", try play("ui4", 1330), 43444, "740b2cb5ddff9644") }

    /// Landscape 0000 played and won with the game's own keys.
    func testWinningByPlay() throws {
        let log = try play("ui5", 1854)
        XCTAssertTrue(log.contains { $0.contains("LANDSCAPE 0000 CONQUERED!") })
        check("ui5", log, 43691, "ab074af85a4af792")
    }
}

// The proof that the Swift version is the v1.0 Rust version. Each pinned hash is the FNV-1a
// hash of the log the Rust trace harness printed for the v1.0 code (each line followed by a
// newline), with its line count. The scripts are in Tests/TraceScripts.

import Foundation
import XCTest
import SentinelCore

private func fnv(_ lines: [String]) -> String {
    var h: UInt64 = 0xcbf2_9ce4_8422_2325
    for l in lines {
        for c in l.utf8 { h ^= UInt64(c); h = h &* 0x100_0000_01b3 }
        h ^= 10; h = h &* 0x100_0000_01b3
    }
    let s = String(h, radix: 16)
    return String(repeating: "0", count: 16 - s.count) + s
}

private let scripts = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    .appendingPathComponent("TraceScripts")

private func runScript(_ name: String, _ frames: Int, _ work: URL) throws -> [String] {
    let text = try String(contentsOf: scripts.appendingPathComponent(name + ".txt"), encoding: .utf8)
    return Trace.run(script: text, frames: frames, work: work)
}

private func tempDir() throws -> URL {
    let u = FileManager.default.temporaryDirectory.appendingPathComponent("sentinel-trace-" + UUID().uuidString)
    try FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
    return u
}

final class SentinelCoreTests: XCTestCase {
    func testEveryLandscape() {
        let log = Trace.gen()
        XCTAssertEqual(log.count, 10537)
        XCTAssertEqual(fnv(log), "1d792d91122ad0a5")
    }

    func testGameLogicScenarios() {
        let log = Trace.sim()
        XCTAssertEqual(log.count, 13996)
        XCTAssertEqual(fnv(log), "e7af8f8ca5e27dca")
    }

    func testLandscapeZeroCode() {
        XCTAssertEqual(landscapeSecretCode(0), landscape0000SecretCode)
        XCTAssertTrue(verifySecretCode(0, "06045387"))
        XCTAssertFalse(verifySecretCode(42, "11111111"))
    }

    /// Title, secret codes, play, panning, sights, actions, pause, function keys, the lab,
    /// a controller, key-strip clicks, Hi-Res and other frame rates.
    func testScriptedPlay() throws {
        let work = try tempDir()
        defer { try? FileManager.default.removeItem(at: work) }
        let log = try runScript("ui", 3200, work)
        XCTAssertEqual(log.count, 113_904)
        XCTAssertEqual(fnv(log), "62975073a2e044f4")
    }

    /// A win and the records it saves, then a fresh start that reads them back.
    func testWinAndRecords() throws {
        let work = try tempDir()
        defer { try? FileManager.default.removeItem(at: work) }
        let won = try runScript("ui2", 1650, work)
        XCTAssertEqual(won.count, 51260)
        XCTAssertEqual(fnv(won), "e977fe4f4f42277b")
        let again = try runScript("ui3", 30, work)
        XCTAssertEqual(again.count, 898)
        XCTAssertEqual(fnv(again), "d75d251f13cd0174")
    }

    /// Landscape 4321 by its code, left to the enemies: game over, rumble, retry.
    func testGameOver() throws {
        let work = try tempDir()
        defer { try? FileManager.default.removeItem(at: work) }
        let log = try runScript("ui4", 1330, work)
        XCTAssertEqual(log.count, 49028)
        XCTAssertEqual(fnv(log), "4c53a51764d971fc")
    }
}

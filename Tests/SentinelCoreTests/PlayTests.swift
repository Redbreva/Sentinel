// The game played by its own rules: the BBC's landscapes and codes, step heights and enemies,
// and a simple player that climbs until it can take the Sentinel.

import XCTest
@testable import SentinelCore

final class PlayTests: XCTestCase {
    /// The two codes shown on thesentinel.bbcelite.com. A code comes at the very end of the
    /// landscape's stream of numbers, so it is right only if everything before it is.
    func testCodesAreTheBBCs() {
        XCTAssertEqual(landscapeSecretCode(0), "06045387")
        XCTAssertEqual(landscapeSecretCode(2), "88534263")
        XCTAssertTrue(verifySecretCode(2, " 88534263 "))
        XCTAssertFalse(verifySecretCode(2, "06045387"))
    }

    func testLandscapeZero() {
        let l = generateLandscape(0)
        XCTAssertEqual(l.enemyCount, 1)
        XCTAssertEqual(l.tiles.joined().filter(\.isFlat).count, 462)
        XCTAssertEqual(l.sentinelTile.0, 12)
        XCTAssertEqual(l.sentinelTile.1, 4)
        XCTAssertEqual(l.playerStartTile.0, 8)
        XCTAssertEqual(l.playerStartTile.1, 17)
    }

    func testEveryLandscapeMakesSense() {
        for n in 0 ..< 10000 {
            let l = generateLandscape(n), o = l.initialObjects
            XCTAssertEqual(o.filter { $0.objType == .sentinel }.count, 1, l.landscapeStr)
            XCTAssertEqual(o.filter { $0.objType == .robot }.count, 1, l.landscapeStr)
            XCTAssertEqual(o.filter(\.isEnemy).count, l.enemyCount, l.landscapeStr)
            XCTAssertTrue(o.allSatisfy { l.tiles[$0.tz][$0.tx].isFlat }, l.landscapeStr)
            XCTAssertEqual(l.secretCode.count, 8)
        }
    }

    /// Boulders lift by half a step and can be stacked from below, by the side of the top one.
    func testStacking() {
        let s = SentinelGameplay(0, authenticFPS: false, trainingMode: false)
        s.toggleSights()
        s.playerEnergy = 30
        let t = s.landscape.tiles.joined().first { $0.isFlat && Double($0.baseAltitude) == s.playerStandingAltitude() && s.objectsOnTile($0.tx, $0.tz).isEmpty && s.canSeeTileSurface($0.tx, $0.tz) }!
        for i in 1 ... 5 {
            s.aimAtTile(t.tx, t.tz, false)
            XCTAssertNotNil(s.actionCreate(.boulder), s.statusMessage)
            XCTAssertEqual(s.stackSurfaceAltitude(t.tx, t.tz), Double(t.baseAltitude) + Double(i) * 0.5)
        }
        s.aimAtTile(t.tx, t.tz, false)
        XCTAssertNotNil(s.actionCreate(.robot), s.statusMessage)
        s.aimAtTile(t.tx, t.tz, true)
        XCTAssertTrue(s.actionTransfer(), s.statusMessage)
        XCTAssertEqual(s.playerEyeAltitude(), Double(t.baseAltitude) + 2.5 + 0.875)
        XCTAssertEqual(s.playerEnergy, 30 - 5 * 2 - 3)
    }

    // MARK: Enemies

    /// The player on a flat tile the Sentinel can see, with it turned to face them and nobody
    /// else about; or with only their head in sight, and a tree it can see near by.
    private func watched(half: Bool = false) -> SentinelGameplay {
        for n in 0 ..< 200 {
            let s = SentinelGameplay(n, authenticFPS: false, trainingMode: false)
            s.objects.removeAll { $0.objType == .sentry || (!half && $0.objType == .tree) }
            let e = s.objects.firstIndex { $0.objType == .sentinel }!, p = s.objects.firstIndex { $0.objId == s.playerRobotId }!
            s.objects[e].tacticTimer = 1
            for t in s.landscape.tiles.joined() where t.isFlat && s.objectsOnTile(t.tx, t.tz).isEmpty {
                s.playerTx = t.tx; s.playerTz = t.tz
                s.objects[p].tx = t.tx; s.objects[p].tz = t.tz; s.objects[p].baseAltitude = Double(t.baseAltitude)
                s.objects[e].yaw = atan2_256(Double(t.tx - s.objects[e].tx), Double(t.tz - s.objects[e].tz))
                let sight = s.look(from: e, to: p, 10)
                if sight.treeInFront || !sight.any || sight.tile == half { continue }
                if !half || s.objects.indices.contains(where: { m in
                    s.objects[m].objType == .tree && abs(s.objects[m].tx - t.tx) < 10 && abs(s.objects[m].tz - t.tz) < 10
                        && s.look(from: e, to: m, 20).tile && s.look(from: m, to: p, 128).any
                }) { return s }
            }
        }
        fatalError("nowhere to stand")
    }

    private func run(_ s: SentinelGameplay, _ seconds: Double, until done: () -> Bool = { false }) -> Double {
        var t = 0.0
        while t < seconds, !done() { s.update(1.0 / 60.0); t += 1.0 / 60.0 }
        return t
    }

    func testNothingStirsUntilThePlayerActs() {
        let s = watched()
        _ = run(s, 60)
        XCTAssertEqual(s.playerEnergy, 10)
        XCTAssertEqual(s.exposureLevel, 0)
        s.uTurn()
        _ = run(s, 1)
        XCTAssertEqual(s.exposureLevel, 2)
    }

    /// Seven seconds' grace, then a unit every 1.92 seconds (1.74 and the turn it takes to plant
    /// the tree), then the end.
    func testDraining() {
        let s = watched()
        s.uTurn()
        let first = run(s, 60) { s.playerEnergy < 10 }
        XCTAssertEqual(first, 7.3, accuracy: 0.35)
        let nine = run(s, 60) { s.playerEnergy == 0 }
        XCTAssertEqual(nine, 9 * 1.92, accuracy: 0.4)
        XCTAssertFalse(s.gameOver)
        _ = run(s, 5)
        XCTAssertTrue(s.gameOver)
        XCTAssertGreaterThanOrEqual(s.objects.filter { $0.objType == .tree }.count, 8)
    }

    func testTurning() {
        let s = SentinelGameplay(0, authenticFPS: false, trainingMode: false)
        s.objects.removeAll { ![.sentinel, .pedestal, .robot].contains($0.objType) }
        s.uTurn()
        var steps = 0
        for _ in 0 ..< 60 * 60 {
            s.update(1.0 / 60.0)
            steps += s.soundEvents.filter { $0 == "enemy_step" }.count
            s.soundEvents = []
            s.playerEnergy = 10
        }
        XCTAssertLessThanOrEqual(steps, 6)
        XCTAssertGreaterThanOrEqual(steps, 3)
    }

    /// Only the head in sight: no draining, but a tree near by becomes a meanie, turns to find
    /// the player and throws them across the landscape for three units of energy.
    func testMeanie() {
        let s = watched(half: true)
        s.uTurn()
        let at = (s.playerTx, s.playerTz)
        let waited = run(s, 60) { s.activeMeanieId != nil }
        XCTAssertEqual(waited, 7.3, accuracy: 0.6)
        XCTAssertEqual(s.exposureLevel, 1)
        XCTAssertEqual(s.playerEnergy, 10)
        _ = run(s, 30) { s.playerTx != at.0 || s.playerTz != at.1 }
        XCTAssertEqual(s.playerEnergy, 7)
        _ = run(s, 10) { s.activeMeanieId == nil }
        XCTAssertNil(s.activeMeanieId, "a tree again once the player has gone")
    }

    // MARK: Sights, stick and rumble

    /// The sights go up and down when the player says so, and not by themselves on moving to another robot.
    func testSightsStayUp() {
        let s = watched()
        s.playerEnergy = 30
        let t = s.landscape.tiles.joined().first { $0.isFlat && s.objectsOnTile($0.tx, $0.tz).isEmpty && s.canSeeTileSurface($0.tx, $0.tz) }!
        s.toggleSights()
        s.aimAtTile(t.tx, t.tz, false)
        XCTAssertNotNil(s.actionCreate(.robot), s.statusMessage)
        _ = run(s, 1)
        XCTAssertGreaterThan(s.scan, 0)
        s.aimAtTile(t.tx, t.tz, true)
        XCTAssertTrue(s.actionTransfer(), s.statusMessage)
        XCTAssertTrue(s.sightsVisible)
        XCTAssertEqual([s.sightsX, s.sightsY, s.scan], [0, 0, 0])
        XCTAssertTrue(s.actionHyperspace(), s.statusMessage)
        XCTAssertTrue(s.sightsVisible)
        s.toggleSights()
        XCTAssertTrue(s.actionHyperspace(), s.statusMessage)
        XCTAssertFalse(s.sightsVisible)
    }

    /// Seconds for a full turn, with the sights down and with them at the edge. A stick pushed all the way is much
    /// quicker than the keys; pushed a little, or with L2 held, it is as fine as it was.
    func testStickTurning() {
        func turn(sights: Bool, stick: Float, l2: Float = 0) -> Double {
            let c = SentinelController(deadzone: 0.10), s = SentinelGameplay(0, authenticFPS: false, trainingMode: false)
            var pad = GamepadState()
            pad.connected = true; pad.lx = stick; pad.l2 = l2
            c.source = { pad }
            _ = c.pollGamepadActions()
            if sights { s.toggleSights(); s.sightsX = 0.72 }
            var i = FrameInput()
            if stick == 0 { i.keysDown = [.right] }
            var by = 0.0
            for _ in 0 ..< 60 {
                let yaw = s.cameraYaw, (x, y, haste) = c.panAxes(i, 1.0 / 60)
                s.panOrMoveSights(x, y, 1.0 / 60, haste: haste)
                by += remEuclid(s.cameraYaw - yaw, 256)
            }
            return 256 / by
        }
        XCTAssertEqual(turn(sights: false, stick: 1), 3.95, accuracy: 0.05)
        XCTAssertEqual(turn(sights: true, stick: 1), 5.3, accuracy: 0.1)
        XCTAssertEqual(turn(sights: false, stick: 0), 11.5, accuracy: 0.5)
        XCTAssertEqual(turn(sights: true, stick: 0), 18.4, accuracy: 0.8)
        XCTAssertGreaterThan(turn(sights: false, stick: 0.4), 45)          // 50 without the haste
        XCTAssertGreaterThan(turn(sights: false, stick: 1, l2: 1), 30)
    }

    /// The rumble starts low when an enemy first sees the player's square, climbs through its seven seconds' wait and is
    /// at its strongest when the draining starts. It is there whenever the scanner shows something, and only then.
    func testScanClimbs() {
        let s = watched()
        s.uTurn()
        var last = 0.0, levels: [Double] = []
        while s.playerEnergy == 10 {
            _ = run(s, 1.0 / 60)
            XCTAssertEqual(s.scan > 0, s.exposureLevel > 0)
            XCTAssertGreaterThanOrEqual(s.scan, last)
            last = s.scan
            if last > 0, last != levels.last { levels.append(last) }
        }
        XCTAssertEqual(levels.first!, 0.2, accuracy: 0.02)
        XCTAssertEqual(last, 1)
        XCTAssertGreaterThan(levels.count, 100)
        XCTAssertLessThan(zip(levels, levels.dropFirst()).map { $1 - $0 }.max()!, 0.03)
        _ = run(s, 4)
        XCTAssertEqual(s.scan, 1)

        let h = watched(half: true)
        h.uTurn()
        var most = 0.0
        _ = run(h, 20) { most = max(most, h.scan); return h.activeMeanieId != nil }
        XCTAssertEqual(most, 0.5, accuracy: 0.02)
    }

    /// The controller hums while its player is in sight: not when paused, back at the title, or playing with the keys.
    func testHumming() {
        let app = SentinelApp(savesDir: nil, initialHires: false, initialLandscape: 0, soundOutput: nil)
        var pad = GamepadState(), hum: Float = -1
        app.controller.source = { pad }
        app.controller.humSink = { hum = $0 }
        func frame(_ k: GameKey? = nil) {
            var i = FrameInput()
            if let k { i.presses = [k] }
            app.frame(i, TracePainter(), FRect.fromMinSize(Pos2(0, 0), windowW, windowH), 1.0 / 60)
        }
        app.startLandscape(0)
        app.state = .playing
        frame(); XCTAssertEqual(hum, 0)
        let e = app.sim.objects.firstIndex { $0.objType == .sentinel }!
        app.sim.objects[e].seeingPlayerTile = true
        app.sim.objects[e].seeingPlayerRobot = true
        frame(); XCTAssertEqual(hum, 0, "no controller")
        pad.connected = true
        frame(); XCTAssertEqual(hum, 0, "not used yet")
        pad.lx = 0.9
        frame(); XCTAssertEqual(hum, 0.2, accuracy: 0.001)
        pad.lx = 0
        frame(); XCTAssertEqual(hum, 0.2, accuracy: 0.001)
        app.paused = true
        frame(); XCTAssertEqual(hum, 0, "paused")
        app.paused = false
        frame(); XCTAssertGreaterThan(hum, 0)
        frame(.u); XCTAssertEqual(hum, 0, "on the keys")
        pad.buttons = 1 << 11
        frame()
        app.state = .title
        frame(); XCTAssertEqual(hum, 0, "at the title")
    }

    func testBareBoulderIsDrained() {
        let s = watched()
        let p = s.objects.firstIndex { $0.objId == s.playerRobotId }!
        let spot = (s.objects[p].tx, s.objects[p].tz, s.objects[p].baseAltitude)
        s.objects.remove(at: p)
        s.objects.append(WorldObject(900, .boulder, spot.0, spot.1, spot.2, 0))
        s.enemiesAwake = true
        _ = run(s, 1.5)
        XCTAssertEqual(s.objects.first { $0.objId == 900 }?.objType, .tree)
    }

    // MARK: Winning

    /// Takes what it can see, builds on the best tile it can see, moves there and takes back
    /// what it left, keeping out of the enemies' sight. Every action takes it 0.9 seconds.
    private func play(_ n: Int) -> (won: Bool, energy: Int, seconds: Double) {
        let s = SentinelGameplay(n, authenticFPS: false, trainingMode: false)
        s.toggleSights()
        var clock = 0.0, visits: [Int: Int] = [:]
        var over: Bool { s.gameOver || s.levelWon }
        func aimed(_ x: Int, _ z: Int, _ top: Bool, _ act: () -> Bool) -> Bool {
            clock += run(s, 0.9) { over }
            if over { return false }
            s.aimAtTile(x, z, top)
            return act()
        }
        /// How soon an enemy would be looking at something this high on a tile.
        func danger(_ t: TileInfo, _ height: Double) -> Double {
            s.objects.filter(\.isEnemy).reduce(0) { sum, e in
                let eye = e.baseAltitude + eyeHeightAboveSurface
                let ex = Double(e.tx) + 0.5, ez = Double(e.tz) + 0.5, x = Double(t.tx) + 0.5, z = Double(t.tz) + 0.5
                guard eye > height, s.rayClearBetween(ex, eye, ez, x, height + 0.05, z, [tileKey(e.tx, e.tz), tileKey(t.tx, t.tz)]) else { return sum }
                var turns = 0.0, yaw = e.yaw
                while turns < 13, abs(angleDiffS8(atan2_256(x - ex, z - ez), yaw)) > 10 { yaw += e.yawStep; turns += 1 }
                return sum + 3 / (1 + turns)
            }
        }
        let (sx, sz) = s.landscape.sentinelTile
        while clock < 1800, !over {
            let hurry = s.exposureLevel > 0
            if !s.objects.contains(where: { $0.objType == .sentinel }), s.playerEnergy >= 3, s.canSeeTileSurface(sx, sz) {
                _ = aimed(sx, sz, false) { s.actionCreate(.robot) != nil }
                _ = aimed(sx, sz, true) { s.actionTransfer() }
                continue
            }
            // Take the most valuable thing in reach, unless being watched with enough to leave.
            let reach = s.objects.filter { o in
                o.objId != s.playerRobotId && o.objType != .pedestal && s.topObjectOnTile(o.tx, o.tz)?.objId == o.objId
                    && s.canSeeTileSurface(o.tx, o.tz)
            }.max { $0.energyValue < $1.energyValue }
            if let o = reach, !hurry || s.playerEnergy < 5 || o.objType == .sentinel {
                if aimed(o.tx, o.tz, true, { s.actionAbsorb() }) || over { continue }
            }
            var best: (Double, TileInfo, Int)?
            for t in s.landscape.tiles.joined() where t.isFlat && s.objectsOnTile(t.tx, t.tz).isEmpty && s.canSeeTileSurface(t.tx, t.tz) {
                for b in 0 ... (hurry ? 1 : 5) where s.playerEnergy >= 3 + 2 * b {
                    let height = Double(t.baseAltitude) + Double(b) * 0.5
                    let score = height - 0.1 * Double(b) - danger(t, height) - 0.7 * Double(visits[t.tz * 31 + t.tx] ?? 0)
                    if score > best?.0 ?? -99 { best = (score, t, b) }
                }
            }
            guard let (_, t, boulders) = best else {
                if !s.actionHyperspace() { clock += run(s, 2) { over } }
                continue
            }
            let old = (s.playerTx, s.playerTz)
            visits[t.tz * 31 + t.tx, default: 0] += 1
            for _ in 0 ..< boulders { _ = aimed(t.tx, t.tz, false) { s.actionCreate(.boulder) != nil } }
            _ = aimed(t.tx, t.tz, false) { s.actionCreate(.robot) != nil }
            if aimed(t.tx, t.tz, true, { s.actionTransfer() }) {
                while let o = s.topObjectOnTile(old.0, old.1), o.objType != .pedestal, aimed(old.0, old.1, true, { s.actionAbsorb() }) {}
            }
        }
        return (s.levelWon, s.playerEnergy, clock)
    }

    func testLandscapesCanBeWon() {
        for n in [0, 1, 2, 3, 5, 8, 13, 42, 100, 1000, 4321, 9999] {
            let r = play(n)
            XCTAssertTrue(r.won, "\(n): energy \(r.energy) after \(r.seconds) seconds")
        }
    }

    /// F6 and F7 open pages from the title, which close with Escape, on starting and on leaving the title.
    func testTheTitlesOtherPages() {
        let app = SentinelApp(savesDir: nil, initialHires: false, initialLandscape: 42, soundOutput: nil)
        func press(_ k: GameKey) {
            var i = FrameInput()
            i.presses = [k]
            app.frame(i, TracePainter(), FRect.fromMinSize(Pos2(0, 0), windowW, windowH), 1.0 / 60)
        }
        var closed = false
        app.onClose = { closed = true }
        press(.f6); XCTAssertEqual(app.titlePage, .controls)
        press(.f7); XCTAssertEqual(app.titlePage, .briefing)
        press(.escape); XCTAssertEqual(app.titlePage, .title); XCTAssertFalse(closed)
        press(.f6); press(.space)
        XCTAssertEqual(app.state, .preview)
        XCTAssertEqual(app.sim.landscape.landscapeStr, "0042")
        XCTAssertEqual(app.titlePage, .title)
    }
}

// The proof log: the same lines the Rust trace harness prints for the v1.0 code, so the two
// can be compared byte for byte. `gen` covers every landscape, `sim` the game logic, and a
// script drives the whole app frame by frame (input, game, drawing, sound, rumble).

import Foundation

func fnvLines(_ lines: [String]) -> UInt64 {
    var h = FNV()
    for l in lines {
        h.add(bytes: l.utf8)
        h.add(10)
    }
    return h.h
}

private func opt(_ v: Int?) -> String { v.map(String.init) ?? "-" }
private func b(_ v: Bool) -> String { v ? "1" : "0" }

private func objLine(_ o: WorldObject) -> String {
    "O \(o.objId) \(o.objType.name) \(o.tx),\(o.tz) \(bitsD(o.baseAltitude)) \(bitsD(o.yaw)) \(bitsD(o.yawStep)) "
        + "\(o.rotateTimer) \(o.tacticTimer) \(o.drainTimer) \(bitsD(o.ditherProgress)) "
        + "\(b(o.targetLocked)) \(b(o.seeingPlayerTile))\(b(o.seeingPlayerRobot))+\(o.stored)"
}

public enum Trace {
    public static func gen(_ range: Range<Int> = 0 ..< 10000) -> [String] {
        var out: [String] = []
        for n in range {
            let l = generateLandscape(n)
            let cs = l.corners.map { $0.map(String.init).joined(separator: ",") }
            let objs = l.initialObjects.map(objLine)
            out.append("\(l.landscapeStr) \(l.secretCode) \(l.tileDataMultiplier) \(l.enemyCount) \(l.paletteIndex) "
                + "p\(l.playerStartTile.0),\(l.playerStartTile.1) \(bitsD(l.playerStartYaw)) s\(l.sentinelTile.0),\(l.sentinelTile.1) "
                + "c\(hex16(fnvLines(cs))) o\(objs.count) \(hex16(fnvLines(objs)))")
            if n % 500 == 0 { for o in objs { out.append("  \(o)") } }
        }
        return out
    }

    private static func simState(_ s: SentinelGameplay, _ out: inout [String], _ tag: String) {
        let lf = "[" + s.lfsr.bytes.map(String.init).joined(separator: ", ") + "]"
        out.append("S \(tag) L\(s.landscape.landscapeStr) e\(s.playerEnergy) pr\(s.playerRobotId) at\(s.playerTx),\(s.playerTz) "
            + "yaw\(bitsD(s.cameraYaw)) pit\(bitsD(s.cameraPitch)) sv\(b(s.sightsVisible)) ex\(s.exposureLevel) mn\(opt(s.activeMeanieId)) "
            + "st[\(s.statusMessage)] won\(b(s.levelWon)) go\(b(s.gameOver)) [\(s.gameOverReason)] nx\(s.nextLandscapeNum) "
            + "[\(s.nextSecretCode)] lfsr\(lf) snd[\(s.soundEvents.joined(separator: ","))]")
        for o in s.objects { out.append("  \(objLine(o))") }
    }

    private static func firstTarget(_ s: SentinelGameplay) -> (Int, Int)? {
        for tz in 0 ..< gridTiles {
            for tx in 0 ..< gridTiles {
                if tx == s.playerTx && tz == s.playerTz { continue }
                let t = s.landscape.tiles[tz][tx]
                if t.isFlat && s.objectsOnTile(t.tx, t.tz).isEmpty && s.canSeeTileSurface(t.tx, t.tz) { return (t.tx, t.tz) }
            }
        }
        return nil
    }

    public static func sim() -> [String] {
        var out: [String] = []
        for (n, training) in [(0, false), (7, false), (25, true), (123, false), (4321, false), (9999, true)] {
            var s = SentinelGameplay(n, authenticFPS: false, trainingMode: training)
            simState(s, &out, "start")
            for step in 0 ..< 6 {
                guard let (tx, tz) = firstTarget(s) else { break }
                s.aimAtTile(tx, tz, false)
                let bo = s.actionCreate(.boulder)?.objId
                s.aimAtTile(tx, tz, false)
                let r = s.actionCreate(.robot)?.objId
                let (ox, oz) = (s.playerTx, s.playerTz)
                s.aimAtTile(tx, tz, true)
                let t = s.actionTransfer()
                s.aimAtTile(ox, oz, true)
                let a = s.actionAbsorb()
                out.append("climb \(n) \(step) \(tx),\(tz) b\(opt(bo)) r\(opt(r)) t\(b(t)) a\(b(a))")
                simState(s, &out, "climb")
                s.soundEvents.removeAll()
                for k in 0 ..< 40 {
                    s.update(0.08)
                    if k % 8 == 0 { simState(s, &out, "upd") }
                }
                s.soundEvents.removeAll()
                if s.gameOver { break }
            }
            s.toggleSights()
            for i in 0 ..< 24 {
                s.panOrMoveSights(i % 3 == 0 ? 1.0 : -0.4, i % 4 == 0 ? 0.7 : -0.9, 0.25)
                let h = s.followGazeVector()
                out.append("gaze \(i) \(b(h.hitValid)) \(h.tx),\(h.tz) \(b(h.surfaceVisible)) \(opt(h.topObject?.objId)) \(bitsD(h.distance))")
            }
            s.uTurn()
            s.actionCreate(.tree)
            s.actionHyperspace()
            simState(s, &out, "hyper")
            let (stx, stz) = s.landscape.sentinelTile
            let pedAlt = s.landscape.tiles[stz][stx].baseAltitude
            let pid = s.playerRobotId
            for i in s.objects.indices where s.objects[i].objId == pid { s.objects[i].baseAltitude = Double(pedAlt + 2) }
            s.aimAtTile(stx, stz, true)
            let a = s.actionAbsorb()
            s.aimAtTile(stx, stz, true)
            let t = s.actionTransfer()
            out.append("win \(n) a\(b(a)) t\(b(t))")
            simState(s, &out, "won")

            s = SentinelGameplay(n, authenticFPS: false, trainingMode: training)
            s.sightsVisible = false
            for k in 0 ..< 6000 {
                s.update(0.1)
                if k % 50 == 0 || s.gameOver {
                    simState(s, &out, "drain")
                    s.soundEvents.removeAll()
                }
                if s.gameOver { break }
            }
            var flats = 0
            for tz in 0 ..< gridTiles {
                for tx in 0 ..< gridTiles where s.landscape.tiles[tz][tx].isFlat && s.canSeeTileSurface(tx, tz) { flats += 1 }
            }
            out.append("visible \(n) \(flats)")
        }
        return out
    }

    // MARK: - The scripted run

    private final class LogSound: SoundOutput {
        let p: TracePainter
        init(_ p: TracePainter) { self.p = p }
        func register(_ id: Int, _ wav: [UInt8]) {
            var h = FNV()
            h.add(bytes: wav)
            p.lines.append("WAV \(id >= 20 ? id - 6 : id) \(wav.count) \(hex16(h.h))")
        }
        func play(_ id: Int, volume: Float) { p.lines.append("SND \(id)") }
    }

    static func key(_ name: String) -> GameKey {
        switch name {
        case "openbracket": return .openBracket
        case "closebracket": return .closeBracket
        case "0", "1", "2", "3", "4", "5", "6", "7", "8", "9": return GameKey(rawValue: "num" + name)!
        default:
            guard let k = GameKey(rawValue: name) else { fatalError("key \(name)") }
            return k
        }
    }

    private enum Ev { case key(GameKey, Bool), text(String), move(Pos2), button(Pos2, Bool) }

    /// Runs a script for `frames` frames, saving records under `work`/SAVES.
    /// `painterFor` lets the app draw chosen frames with its own painter (for screenshots);
    /// those frames' drawing is then left out of the log.
    public static func run(script: String, frames: Int, work: URL, dumpDraw: Int? = nil,
                           painterFor: ((Int) -> Painter?)? = nil, afterFrame: ((Int) -> Void)? = nil) -> [String] {
        var events: [Int: [[String]]] = [:]
        for raw in script.split(separator: "\n", omittingEmptySubsequences: false) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("#") { continue }
            let parts = line.split(whereSeparator: { $0 == " " || $0 == "\t" }).map(String.init)
            events[Int(parts[0])!, default: []].append(Array(parts.dropFirst()))
        }

        var out: [String] = []
        let painter = TracePainter()
        let sound = LogSound(painter)
        var pad = GamepadState()
        let app = SentinelApp(savesDir: work.appendingPathComponent("SAVES"), initialHires: false, initialLandscape: 0, soundOutput: sound)
        app.controller.source = { pad }
        app.controller.rumbleSink = { lo, hi, ms in painter.lines.append("RUMBLE \(bitsF(lo)) \(bitsF(hi)) \(ms)") }
        var hum: Float = 0
        app.controller.humSink = { level in
            if level != hum { painter.lines.append("HUM \(bitsF(level))") }
            hum = level
        }
        out += painter.lines
        painter.lines.removeAll()

        let win = FRect.fromMinSize(Pos2(0, 0), windowW, windowH)
        var dt = 1.0 / 60.0
        var shift = false
        var pending: [Ev] = []
        var keysDown = Set<GameKey>()
        var pointer: Pos2?
        var pressOrigin: Pos2?

        for fr in 0 ..< frames {
            var evs = pending
            pending.removeAll()
            for cmd in events[fr] ?? [] {
                switch cmd[0] {
                case "key":
                    let k = key(cmd[1]); evs.append(.key(k, true)); pending.append(.key(k, false))
                case "hold": evs.append(.key(key(cmd[1]), true))
                case "rel": evs.append(.key(key(cmd[1]), false))
                case "digit":
                    let k = key(cmd[1]); evs.append(.key(k, true)); evs.append(.text(cmd[1])); pending.append(.key(k, false))
                case "text": evs.append(.text(cmd[1]))
                case "shift": shift = cmd[1] == "1"
                case "move": evs.append(.move(Pos2(Float(cmd[1])!, Float(cmd[2])!)))
                case "click":
                    let m = Pos2(Float(cmd[1])!, Float(cmd[2])!)
                    evs.append(.move(m)); evs.append(.button(m, true)); pending.append(.button(m, false))
                case "dt": dt = 1.0 / Double(cmd[1])!
                case "aim":
                    // The sights put on a tile, or on what stands on it.
                    if app.sim.sightsVisible { app.sim.aimAtTile(Int(cmd[1])!, Int(cmd[2])!, cmd[3] == "top") }
                case "win":
                    // The forced win the sim scenarios use: up to the pedestal's height, absorb, transfer.
                    let s = app.sim
                    let (stx, stz) = s.landscape.sentinelTile
                    let pedAlt = s.landscape.tiles[stz][stx].baseAltitude
                    for i in s.objects.indices where s.objects[i].objId == s.playerRobotId { s.objects[i].baseAltitude = Double(pedAlt + 2) }
                    s.aimAtTile(stx, stz, true)
                    s.actionAbsorb()
                    s.aimAtTile(stx, stz, true)
                    s.actionTransfer()
                case "pad":
                    switch cmd[1] {
                    case "conn": pad.connected = true; pad.name = cmd[2...].joined(separator: " ")
                    case "off": pad = GamepadState()
                    case "axes":
                        let v = cmd[2 ... 7].map { Float($0)! }
                        (pad.lx, pad.ly, pad.rx, pad.ry, pad.l2, pad.r2) = (v[0], v[1], v[2], v[3], v[4], v[5])
                    case "btn": pad.buttons = UInt32(cmd[2])!
                    default: fatalError("pad \(cmd[1])")
                    }
                default: fatalError("cmd \(cmd[0])")
                }
            }

            // egui's rules: pressed = any press event this frame; down = pressed and not yet released;
            // a click is a release of the primary button after a press, at the latest pointer position.
            var input = FrameInput()
            input.shift = shift
            for e in evs {
                switch e {
                case let .key(k, down):
                    if down { input.presses.append(k); keysDown.insert(k) } else { keysDown.remove(k) }
                case let .text(t): input.texts.append(t)
                case let .move(m): pointer = m
                case let .button(m, down):
                    pointer = m
                    if down { pressOrigin = m } else if pressOrigin != nil { input.click = m; pressOrigin = nil }
                }
            }
            input.keysDown = keysDown
            input.hover = pointer

            app.frame(input, painterFor?(fr) ?? painter, win, dt)
            afterFrame?(fr)
            let draw = painter.lines
            painter.lines.removeAll()

            let s = app.sim
            out.append("F \(fr) \(app.state.rawValue) p\(b(app.paused)) sel\(app.selectedLandscape) tr\(b(app.trainingMode)) "
                + "fps\(b(app.authenticFPS)) fs\(b(app.fullscreen)) hr\(b(app.renderer.hiresMode)) snd\(b(app.sound.enabled)) "
                + "pad[\(app.controller.controllerName)] sens\(bitsD(app.controller.aimSensitivity)) tt\(bitsD(app.turntableYaw)) "
                + "lab\(app.labObjType.name) li[\(app.landscapeInput)] ci[\(app.codeInput)] ed\(app.editingField) "
                + "err[\(app.codeErrorMsg)] hi\(app.highestLandscape) cq\(app.conqueredCount)")
            let codes = app.unlockedCodes.map { "\($0.key)=\($0.value)" }.sorted { Array($0.utf8).lexicographicallyPrecedes(Array($1.utf8)) }
            out.append("  codes \(codes.joined(separator: ","))")
            out.append("  sim L\(s.landscape.landscapeStr) e\(s.playerEnergy) pr\(s.playerRobotId) at\(s.playerTx),\(s.playerTz) "
                + "yaw\(bitsD(s.cameraYaw)) pit\(bitsD(s.cameraPitch)) sv\(b(s.sightsVisible)) sx\(bitsD(s.sightsX)) sy\(bitsD(s.sightsY)) "
                + "ex\(s.exposureLevel) mn\(opt(s.activeMeanieId)) st[\(s.statusMessage)] stt\(bitsD(s.statusTimer)) won\(b(s.levelWon)) "
                + "go\(b(s.gameOver)) [\(s.gameOverReason)] nx\(s.nextLandscapeNum) [\(s.nextSecretCode)] tm\(b(s.trainingMode)) "
                + "ut\(b(s.usedTrainingOnLevel)) tda\(bitsD(s.trainingDrainAccum)) lfsr\(s.lfsr.bytes.map(String.init).joined(separator: ",")) "
                + "nid\(s.nextObjId)")
            if let h = s.lastGazeHit {
                out.append("  gaze \(b(h.hitValid)) \(h.tx),\(h.tz) \(h.tileBaseAltitude) \(b(h.tileIsFlat)) \(bitsD(h.stackTopAltitude)) "
                    + "\(b(h.surfaceVisible)) top\(opt(h.topObject?.objId)) rob\(opt(h.hitRobot?.objId)) ped\(opt(h.hitPedestal?.objId)) "
                    + "\(bitsD(h.distance))")
            }
            for o in s.objects {
                let dm = o.ditherMode == .none ? "N" : o.ditherMode == .materialize ? "M" : "A"
                out.append("  O \(o.objId) \(o.objType.name) \(o.tx),\(o.tz) \(bitsD(o.baseAltitude)) \(bitsD(o.yaw)) \(bitsD(o.pitch)) "
                    + "\(bitsD(o.yawStep)) \(o.rotateTimer) \(o.tacticTimer) \(o.drainTimer) "
                    + "\(bitsD(o.ditherProgress)) \(dm) \(b(o.targetLocked))\(b(o.seeingPlayerTile))\(b(o.seeingPlayerRobot)) "
                    + "+\(o.stored)")
            }
            for l in draw where l.hasPrefix("SND") || l.hasPrefix("RUMBLE") || l.hasPrefix("HUM") || l.hasPrefix("FB") { out.append("  \(l)") }
            out.append("  draw \(draw.count) \(hex16(fnvLines(draw)))")
            if dumpDraw == fr { for l in draw { out.append("    \(l)") } }
        }
        return out
    }
}

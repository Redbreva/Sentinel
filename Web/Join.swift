import AppleShims
import BBCController
import SentinelCore

/// What the Mac's AppDelegate keeps between frames. The rest of it, from main.swift, is the class AppDelegate made from this one.
class Player {
    static let saves = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Sentinel")
    let game: SentinelApp
    let audio = Audio()
    let pad = Gamepad()
    lazy var controllerSession = BBCControllerSession(monitor: pad.controllerMonitor, allowedModes: [.keys, .joystick],
                                                      defaultsKey: "sentinel.controlMode", selectsControllerOnConnect: true)
    var lastFrame = 0.0
    var presses: [GameKey] = []
    var keysDown = Set<GameKey>()
    var released = Set<GameKey>()
    var texts: [String] = []
    var shift = false
    var hover: Pos2?
    var pressed = false
    var click: Pos2?
    var size = CGSize.zero
    /// How far the player has turned to the right, for the tests.
    var turned = 0.0

    init() {
        game = SentinelApp(savesDir: Player.saves, initialHires: UserDefaults.standard.bool(forKey: "hiresMode"), initialLandscape: 0, soundOutput: audio)
        game.controller.source = { [weak self] in self?.pad.read() ?? GamepadState() }
        game.controller.rumbleSink = { [weak self] lo, hi, ms in self?.pad.rumble(low: lo, high: hi, ms: ms) }
        game.controller.humSink = { [weak self] level in self?.hum(level) }
        game.onFullscreen = { _ in js_fullscreen() }
    }

    /// The steady rumble. A browser can only be asked for one of a set length, each taking over from the last, so it is asked for
    /// again before that has run out.
    func hum(_ level: Float) {
        humming = level
        guard level > 0, WebClock.now >= humDue || WebClock.now < humDue - 1 else { return }
        humDue = WebClock.now + 0.1
        pad.rumble(low: level, high: level * 0.25, ms: 250)
    }
    var humming: Float = 0, humDue = 0.0
}

func makeGame() -> PaintedGame { AppDelegate() }

/// What the Mac's GameView and window do.
extension AppDelegate: PaintedGame {
    /// The page keeps what it last drew, so when the game has no new frame there is nothing to do.
    func drawFrame(_ ctx: CGContext, _ size: CGSize) {
        let due = tick(WebClock.now)
        guard due || size != self.size else { return }
        self.size = size
        let yaw = game.sim.cameraYaw
        runFrame(CGPainter(ctx), size)
        var by = game.sim.cameraYaw - yaw
        if by > 128 { by -= 256 } else if by < -128 { by += 256 }
        if abs(by) < 60 { turned += by }
        drawControllerPill(in: ctx, size: size)
    }

    func modifiers(shift: Bool, control: Bool) { self.shift = shift }
    func mouse(_ kind: Int32, _ button: Int, _ p: CGPoint) {
        let at = Pos2(Float(p.x), Float(p.y))
        hover = kind == 3 ? nil : at
        guard button == 0 else { return }
        if kind == 1 { pressed = true }
        if kind == 2 {
            if pressed { click = at }
            pressed = false
        }
    }

    /// The two shortcuts in the Mac's menus: Pause / Resume, and Toggle Full Screen.
    func command(_ letter: String) -> Bool {
        switch letter {
        case "p": menuPause()
        case "f": js_fullscreen()
        default: return false
        }
        return true
    }

    /// Pauses too, which the Mac game doesn't: a browser stops drawing a page that is out of sight.
    func leave() {
        keysDown.removeAll()
        shift = false
        if game.state == .playing { game.paused = true }
    }
    func fullscreen(_ on: Bool) { game.fullscreenChangedByWindow(on) }

    /// The digits type a secret code, and choose what the lab shows.
    var numberKeysInPlay: Int { game.state == .secretCode || game.state == .lab ? 10 : 0 }

    /// 0 the landscapes conquered, 1 the energy, 2 the landscape, 3 the things standing on it, 8 the page: title, code, preview, playing, outcome or
    /// lab; 9 how far up the player looks, 10 whether the sights are up, 11 the aiming speed in hundredths, 12 whether training, 13 the
    /// frames a second, 14 whether the sound is on, 15 which page is over the title, 16 how many secret codes are known, 17 whether it was won, 18 how strongly the controller
    /// hums, 19 what the scanner shows.
    func testState(_ which: Int32) -> Double {
        let s = game.sim
        switch which {
        case 0: return Double(game.conqueredCount)
        case 1: return Double(s.playerEnergy)
        case 2: return Double(game.selectedLandscape)
        case 3: return Double(s.objects.count)
        case 4: return game.state == .title ? 0 : game.state == .outcome ? 3 : 1
        case 5: return game.renderer.hiresMode ? 0 : 2
        case 6: return game.paused ? 1 : 0
        case 7: return turned
        case 8: return Double([GameState.title, .secretCode, .preview, .playing, .outcome, .lab].firstIndex(of: game.state)!)
        case 9: return s.cameraPitch
        case 10: return s.sightsVisible ? 1 : 0
        case 11: return Double(game.controller.sensitivityPercent())
        case 12: return game.trainingMode ? 1 : 0
        case 13: return Double(game.targetFPS)
        case 14: return game.sound.enabled ? 1 : 0
        case 15: return Double([FrontPage.Page.title, .controls, .briefing].firstIndex(of: game.titlePage)!)
        case 16: return Double(game.unlockedCodes.count)
        case 17: return s.levelWon ? 1 : 0
        case 18: return Double(humming)
        case 19: return Double(s.exposureLevel)
        default: return 0
        }
    }

    /// 0 plays a landscape, 1 puts the sights on a square the player can see and can build on, 2 on the Sentinel, 3 lifts the player as high
    /// as its tower, 4 has the Sentinel absorb the player, 5 goes to the title.
    func testSet(_ which: Int32, _ value: Int) {
        let s = game.sim, (x, z) = s.landscape.sentinelTile
        switch which {
        case 0: game.startLandscape(value); game.state = .playing
        case 1:
            s.sightsVisible = true
            for z in 0..<31 {
                for x in 0..<31 where s.landscape.tiles[z][x].isFlat && s.objectsOnTile(x, z).isEmpty && s.canSeeTileSurface(x, z) {
                    s.aimAtTile(x, z, false)
                    return
                }
            }
        case 2: s.sightsVisible = true; s.aimAtTile(x, z, true)
        case 3:
            for i in s.objects.indices where s.objects[i].objId == s.playerRobotId { s.objects[i].baseAltitude = Double(s.landscape.tiles[z][x].baseAltitude + 2) }
        case 4: s.gameOver = true
        default: game.paused = false; game.state = .title
        }
    }
}

// MARK: The Mac's proofs, run in the browser

/// Where a script keeps its records: a folder with none in it yet.
private func fresh() -> URL {
    WebStore.save("/tests/SAVES/sentinel_records.json", "")
    return URL(fileURLWithPath: "/tests")
}

/// Draws the frame of the Mac's --snapshot script that it saves as the n-th picture, counting from 1, and says how many there are.
@_expose(wasm, "test_picture") @_cdecl("test_picture")
public func testPicture(_ n: Int32) -> Int32 {
    let frames = Snapshot.shots.keys.sorted()
    guard n >= 1, n <= frames.count else { return Int32(frames.count) }
    let wanted = frames[Int(n) - 1]
    _ = Trace.run(script: Snapshot.script, frames: wanted + 1, work: fresh(), painterFor: { f in
        guard f == wanted else { return nil }
        canvas.begin(scaleX: 2, scaleY: 2)
        return CGPainter(canvas)
    }, afterFrame: { f in if f == wanted { canvas.show() } })
    return Int32(frames.count)
}

nonisolated(unsafe) var traced: [UInt8] = []
/// Leaves a part of what the Mac's sentinel-trace prints in the inbox, in parts of 256 KB from 0. For part 0, which 0 is every landscape,
/// 1 the rules' scenes, and anything more the script in the inbox, that many bytes long, for so many frames.
@_expose(wasm, "test_trace") @_cdecl("test_trace")
public func testTrace(_ which: Int32, _ part: Int32, _ frames: Int32) -> Int32 {
    if part == 0 {
        let lines = which == 0 ? Trace.gen() : which == 1 ? Trace.sim()
            : Trace.run(script: inboxText(which), frames: Int(frames), work: fresh())
        traced = Array((lines.joined(separator: "\n") + "\n").utf8)
    }
    let some = traced.dropFirst(Int(part) << 18).prefix(1 << 18)
    some.withUnsafeBytes { if $0.count > 0 { inbox.copyMemory(from: $0.baseAddress!, byteCount: $0.count) } }
    return Int32(some.count)
}

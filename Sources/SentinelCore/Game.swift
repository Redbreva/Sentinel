// The game's screens, keys, function keys and records. From RUST/src/game.rs (v1.0).

import Foundation

public enum GameKey: String, CaseIterable {
    case space, enter, escape, tab, backspace, up, down, left, right
    case minus, equals, plus, openBracket, closeBracket, comma
    case a, b, c, d, h, l, n, p, q, r, s, t, u
    case num0, num1, num2, num3, num4, num5, num6, num7, num8, num9
    case f1, f2, f3, f4, f5, f6, f7, f8, f9, f10, f11, f12
}

/// One frame's input, with egui's rules: a key counts as pressed on any frame with a press
/// event for it (key repeats included), and as down from its press until its release.
public struct FrameInput {
    public var presses: [GameKey] = []
    public var keysDown: Set<GameKey> = []
    public var shift = false
    public var texts: [String] = []
    public var hover: Pos2?
    public var click: Pos2?
    public init() {}

    public func pressed(_ k: GameKey) -> Bool { presses.contains(k) }
    public func down(_ k: GameKey) -> Bool { keysDown.contains(k) }
}

public enum GameState: String { case title = "Title", secretCode = "SecretCode", preview = "Preview", playing = "Playing", outcome = "Outcome", lab = "Lab" }

struct SentinelRecords: Codable {
    var highest_landscape: Int
    var conquered_count: Int
    var unlocked_codes: [String: String]
    var aim_sensitivity: Double
}

public final class SentinelApp {
    public let savesDir: URL?
    var recordsURL: URL? { savesDir?.appendingPathComponent("sentinel_records.json") }

    public let renderer = SentinelRenderer()
    public let sound: SentinelSound
    public let controller = SentinelController(deadzone: 0.10)

    public var highestLandscape = 0
    public var conqueredCount = 0
    public var unlockedCodes: [String: String] = ["0000": landscape0000SecretCode]

    public var state: GameState = .title { didSet { if state != .title { titlePage = .title } } }
    /// The page of information open over the title, if any.
    public var titlePage = FrontPage.Page.title
    public var returnStateFromLab: GameState = .title
    public var authenticFPS = false
    public var trainingMode = false
    public var fullscreen = false
    public var paused = false

    public var selectedLandscape: Int
    public let sim: SentinelGameplay

    public var landscapeInput = "0000"
    public var codeInput = landscape0000SecretCode
    public var editingField = 0
    public var codeErrorMsg = ""

    public var turntableYaw = 0.0
    public var labObjType: ObjectType = .sentinel

    /// Window requests: full screen on or off, and quit (Escape on the title screen).
    public var onFullscreen: (Bool) -> Void = { _ in }
    public var onClose: () -> Void = {}

    public init(savesDir: URL?, initialHires: Bool, initialLandscape: Int, soundOutput: SoundOutput?) {
        self.savesDir = savesDir
        sound = SentinelSound(enabled: true, modernMode: initialHires, output: soundOutput)
        selectedLandscape = remEuclid(initialLandscape, 10000)
        sim = SentinelGameplay(initialLandscape, authenticFPS: false, trainingMode: false)
        renderer.hiresMode = initialHires
        loadRecords()
        renderer.aimSensitivityPct = controller.sensitivityPercent()
    }

    func loadRecords() {
        guard let url = recordsURL, let data = try? Data(contentsOf: url),
              let r = try? JSONDecoder().decode(SentinelRecords.self, from: data) else { return }
        highestLandscape = r.highest_landscape
        conqueredCount = r.conquered_count
        for (k, v) in r.unlocked_codes { unlockedCodes[k] = v }
        if r.aim_sensitivity > 0 { controller.setSensitivity(r.aim_sensitivity) }
    }

    func saveRecords() {
        guard let dir = savesDir, let url = recordsURL else { return }
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let r = SentinelRecords(highest_landscape: highestLandscape, conquered_count: conqueredCount,
                                unlocked_codes: unlockedCodes, aim_sensitivity: controller.aimSensitivity)
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? enc.encode(r) { try? data.write(to: url) }
    }

    func changeAimSensitivity(_ delta: Int) {
        controller.adjustSensitivity(delta)
        renderer.aimSensitivityPct = controller.sensitivityPercent()
        sim.setStatus("AIM SENSITIVITY: \(controller.sensitivityLabel())", 2.2)
        saveRecords()
        sound.play("sights_on")
    }

    @discardableResult public func toggleTrainingMode() -> Bool {
        trainingMode.toggle()
        renderer.trainingMode = trainingMode
        sim.setTrainingMode(trainingMode)
        sound.play("sights_on")
        return trainingMode
    }

    @discardableResult public func toggleFullscreen(host: Bool) -> Bool {
        fullscreen.toggle()
        if host { onFullscreen(fullscreen) }
        sim.setStatus("DISPLAY: \(fullscreen ? "FULL SCREEN ON (F10 TO EXIT)" : "WINDOWED MODE")", 2.2)
        sound.play("sights_on")
        return fullscreen
    }

    /// The window left or entered full screen by itself (the green button, Ctrl-Cmd-F).
    public func fullscreenChangedByWindow(_ on: Bool) { fullscreen = on }

    public func startLandscape(_ num: Int) {
        selectedLandscape = remEuclid(num, 10000)
        sim.trainingMode = trainingMode
        sim.loadLandscape(selectedLandscape)
        if !trainingMode {
            unlockedCodes[zeroPad(selectedLandscape, 4)] = sim.landscape.secretCode
            if selectedLandscape > highestLandscape { highestLandscape = selectedLandscape }
            saveRecords()
        }
        paused = false
        state = .preview
    }

    func openSecretCodeScreen() {
        landscapeInput = zeroPad(selectedLandscape, 4)
        codeInput = landscapeSecretCode(selectedLandscape)
        editingField = 0
        codeErrorMsg = ""
        state = .secretCode
    }

    public func triggerFunctionKey(_ f: Int, host: Bool = true) {
        switch f {
        case 1: startLandscape(0)
        case 2: openSecretCodeScreen()
        case 3:
            if state == .lab { state = returnStateFromLab } else { returnStateFromLab = state; state = .lab }
        case 4: sound.toggle()
        case 5:
            authenticFPS.toggle()
            sim.authenticFPS = authenticFPS
        case 6: if state == .playing { sim.toggleSights() } else if state == .title { titlePage = titlePage == .controls ? .title : .controls }
        case 7: if state == .playing { sim.actionAbsorb() } else if state == .title { titlePage = titlePage == .briefing ? .title : .briefing }
        case 8: if state == .playing { sim.actionTransfer() }
        case 9: if state == .playing { sim.actionHyperspace() }
        case 10: toggleFullscreen(host: host)
        case 11: toggleTrainingMode()
        case 12: sound.modernMode = renderer.toggleRendererMode()
        default: break
        }
    }

    private func advanceFromOutcome() {
        startLandscape(sim.levelWon ? sim.nextLandscapeNum : sim.landscape.landscapeNum)
    }

    private func dispatchGamepadAction(_ action: String) {
        if state == .title || state == .preview || state == .outcome {
            if action == "sights" || action == "pause" {
                switch state {
                case .title: startLandscape(selectedLandscape)
                case .preview:
                    state = .playing
                    sound.play("transfer")
                case .outcome: advanceFromOutcome()
                default: break
                }
            }
            return
        }
        if state == .playing {
            if action == "pause" { paused.toggle(); return }
            if paused {
                if action == "sights" { paused = false }
                return
            }
            switch action {
            case "sights": sim.toggleSights()
            case "boulder": sim.actionCreate(.boulder)
            case "absorb": sim.actionAbsorb()
            case "robot": sim.actionCreate(.robot)
            case "tree": sim.actionCreate(.tree)
            case "transfer": sim.actionTransfer()
            case "hyperspace": sim.actionHyperspace()
            case "uturn": sim.uTurn()
            default: break
            }
        }
    }

    private static let fKeys: [(GameKey, Int)] = [(.f1, 1), (.f2, 2), (.f3, 3), (.f4, 4), (.f5, 5), (.f6, 6),
                                                  (.f7, 7), (.f8, 8), (.f9, 9), (.f10, 10), (.f11, 11), (.f12, 12)]

    func handleKeyboard(_ i: FrameInput) {
        if !i.presses.isEmpty { controller.inUse = false }
        for (k, f) in Self.fKeys where i.pressed(k) {
            triggerFunctionKey(f)
            return
        }
        if state != .secretCode {
            if i.pressed(.minus) || i.pressed(.openBracket) { changeAimSensitivity(-1); return }
            if i.pressed(.equals) || i.pressed(.plus) || i.pressed(.closeBracket) { changeAimSensitivity(1); return }
        }
        switch state {
        case .title:
            if i.pressed(.space) || i.pressed(.enter) { startLandscape(selectedLandscape) }
            else if i.pressed(.c) { openSecretCodeScreen() }
            else if i.pressed(.escape) { if titlePage != .title { titlePage = .title } else { onClose() } }
        case .preview:
            if i.pressed(.space) || i.pressed(.enter) {
                state = .playing
                sound.play("transfer")
            } else if i.pressed(.escape) {
                state = .title
            }
        case .secretCode:
            handleSecretCodeKeys(i)
        case .playing:
            if i.pressed(.escape) { state = .title; return }
            if i.pressed(.p) { paused.toggle(); return }
            if paused {
                if i.pressed(.space) { paused = false }
                return
            }
            if i.pressed(.space) { sim.toggleSights() }
            else if i.pressed(.u) { sim.uTurn() }
            else if i.pressed(.a) { sim.actionAbsorb() }
            else if i.pressed(.t) { sim.actionCreate(.tree) }
            else if i.pressed(.b) { sim.actionCreate(.boulder) }
            else if i.pressed(.r) { sim.actionCreate(.robot) }
            else if i.pressed(.q) { sim.actionTransfer() }
            else if i.pressed(.h) { sim.actionHyperspace() }
        case .outcome:
            if i.pressed(.space) || i.pressed(.enter) { advanceFromOutcome() }
            else if i.pressed(.escape) { state = .title }
        case .lab:
            if i.pressed(.escape) {
                state = returnStateFromLab
            } else if i.pressed(.n) {
                sim.loadLandscape(remEuclid(sim.landscape.landscapeNum + 1, 10000))
            } else if i.pressed(.p) {
                sim.loadLandscape(remEuclid(sim.landscape.landscapeNum - 1, 10000))
            } else {
                let nums: [(GameKey, Int)] = [(.num1, 0), (.num2, 1), (.num3, 2), (.num4, 3), (.num5, 4), (.num6, 5), (.num7, 6)]
                for (k, idx) in nums where i.pressed(k) {
                    if let t = ObjectType(rawValue: idx) { labObjType = t }
                }
            }
        }
    }

    private func handleSecretCodeKeys(_ i: FrameInput) {
        if i.pressed(.escape) { state = .title; return }
        if i.pressed(.tab) {
            let num = parseI32(landscapeInput)
            landscapeInput = zeroPad(remEuclid(num, 10000), 4)
            codeInput = landscapeSecretCode(num)
            editingField = 1
            codeErrorMsg = ""
            return
        }
        if i.pressed(.up) || i.pressed(.down) { editingField = 1 - editingField; return }
        if i.pressed(.backspace) {
            if editingField == 0 { if !landscapeInput.isEmpty { landscapeInput.removeLast() } }
            else if !codeInput.isEmpty { codeInput.removeLast() }
            return
        }
        if i.pressed(.enter) {
            let num = parseI32(landscapeInput)
            if editingField == 0 && !landscapeInput.isEmpty {
                landscapeInput = zeroPad(remEuclid(num, 10000), 4)
                if codeInput.utf8.count == 8 && verifySecretCode(num, codeInput) { startLandscape(num) } else { editingField = 1 }
                return
            }
            if verifySecretCode(num, codeInput) {
                startLandscape(num)
            } else {
                codeErrorMsg = "INVALID SECRET CODE FOR LANDSCAPE!"
                sound.play("error")
            }
            return
        }
        for txt in i.texts {
            for ch in txt where ch.isASCII && ch.isNumber {
                if editingField == 0 {
                    if landscapeInput.utf8.count >= 4 { landscapeInput = "" }
                    landscapeInput.append(ch)
                    if landscapeInput.utf8.count == 4 {
                        let k = zeroPad(parseI32(landscapeInput), 4)
                        if let known = unlockedCodes[k] { codeInput = known }
                        editingField = 1
                    }
                } else {
                    if codeInput.utf8.count >= 8 { codeInput = "" }
                    codeInput.append(ch)
                }
            }
        }
    }

    public func stepFrame(_ i: FrameInput?, _ dt: Double) {
        turntableYaw = remEuclid(turntableYaw + 26.0 * dt, 256.0)
        sound.modernMode = renderer.hiresMode

        for act in controller.pollGamepadActions() { dispatchGamepadAction(act) }

        if state == .playing && !paused {
            if let i {
                let (yawIn, pitchIn, haste) = controller.panAxes(i, dt)
                sim.panOrMoveSights(yawIn, pitchIn, dt, haste: haste)
            }
            sim.update(dt)
            sound.flushEvents(&sim.soundEvents)

            if sim.levelWon {
                selectedLandscape = sim.nextLandscapeNum
                if !trainingMode && !sim.usedTrainingOnLevel {
                    conqueredCount += 1
                    unlockedCodes[zeroPad(sim.nextLandscapeNum, 4)] = sim.nextSecretCode
                    if sim.nextLandscapeNum > highestLandscape { highestLandscape = sim.nextLandscapeNum }
                    saveRecords()
                }
                state = .outcome
            } else if sim.gameOver {
                controller.rumble(0.8, 0.9, 300)
                state = .outcome
            }
        }
        controller.hum(state == .playing && !paused ? sim.scan : 0)
    }

    /// The collection's standard frame: 1024x832 scaled to fit the window and centred, a
    /// 1024x768 screen on top and the key strip below it.
    public static func layout(_ win: FRect) -> (game: FRect, strip: FRect) {
        let scale = fmaxF(fminF(win.width / windowW, win.height / windowH), 0.1)
        let tw = windowW * scale, th = windowH * scale
        let ox = win.left + (win.width - tw) * 0.5
        let oy = win.top + (win.height - th) * 0.5
        let game = FRect.fromMinSize(Pos2(ox, oy), frameW * scale, frameH * scale)
        let strip = FRect.fromMinSize(Pos2(ox, oy + frameH * scale), windowW * scale, stripHeight * scale)
        return (game, strip)
    }

    /// One frame: input, the game, then the drawing (the Rust version's `ui`).
    public func frame(_ i: FrameInput, _ p: Painter, _ win: FRect, _ dt: Double) {
        handleKeyboard(i)
        stepFrame(i, dt)

        p.rectFilled(win, 0, .black)
        let (gameRect, stripRect) = Self.layout(win)

        if let pos = i.click, let f = BBCKeyStrip.hitTest(stripRect, pos) { triggerFunctionKey(f) }

        switch state {
        case .title:
            var page = FrontPage()
            page.page = titlePage
            page.hires = renderer.hiresMode
            // The turntable takes ten seconds to go round, so this is a blink a second
            page.bright = titlePage != .title || remEuclid(turntableYaw, 26.0) < 13.0
            page.landscape = zeroPad(selectedLandscape, 4)
            page.secretCode = landscapeSecretCode(selectedLandscape)
            page.highest = zeroPad(highestLandscape, 4)
            page.conquered = conqueredCount
            page.controller = controller.controllerName
            renderer.renderTitleScreen(p, gameRect, landscape: selectedLandscape, turntableYaw: turntableYaw, page: page)
        case .secretCode:
            renderer.renderSecretCodeScreen(p, gameRect, landscapeInput: landscapeInput, codeInput: codeInput, editingField: editingField,
                                            errorMsg: codeErrorMsg, hintCode: landscapeSecretCode(parseI32(landscapeInput)))
        case .preview:
            renderer.renderPreviewScreen(p, gameRect, sim)
        case .playing:
            renderer.renderGameplay(p, gameRect, sim, paused: paused)
        case .outcome:
            renderer.renderVictoryOrGameOver(p, gameRect, sim)
        case .lab:
            renderer.renderLabScreen(p, gameRect, sim, labObjType, turntableYaw)
        }

        let status: [String: String] = [
            "f1": "RESET",
            "f2": "L:\(zeroPad(selectedLandscape, 4))",
            "f3": state == .lab ? "ACTIVE" : "OPEN",
            "sound": sound.enabled ? "ON" : "OFF",
            "fps": authenticFPS ? "12.5Hz" : "60 FPS",
            "sights": sim.sightsVisible ? "ON" : "OFF",
            "absorb": "E:\(zeroPad(sim.playerEnergy, 2))",
            "transfer": "A:\(asI32(sim.playerStandingAltitude()))",
            "hyperspace": "-3 E",
            "fullscreen": fullscreen ? "ON" : "WINDOW",
            "training": trainingMode ? "ON" : "OFF",
            "renderer": renderer.hiresMode ? "HI-RES" : "BBC 86",
        ]
        BBCKeyStrip.draw(p, stripRect, status, i.hover, title: state == .title ? titlePage : nil)
    }

    /// Frames per second the Rust version asked egui for: 13 (12.5 Hz mode) or 60.
    public var targetFPS: Int { authenticFPS ? 13 : 60 }
}

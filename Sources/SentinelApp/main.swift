import AppKit
import BBCAppShell
import BBCController
import QuartzCore
import SentinelCore

/// Mac key events to the game's keys. Letters and punctuation follow the keyboard layout,
/// Shift included (egui's logical keys: Shift and = gives +); the rest go by key code.
enum KeyMap {
    static let codes: [UInt16: GameKey] = [
        122: .f1, 120: .f2, 99: .f3, 118: .f4, 96: .f5, 97: .f6, 98: .f7, 100: .f8, 101: .f9, 109: .f10, 103: .f11, 111: .f12,
        123: .left, 124: .right, 125: .down, 126: .up,
        36: .enter, 76: .enter, 49: .space, 53: .escape, 48: .tab, 51: .backspace,
        82: .num0, 83: .num1, 84: .num2, 85: .num3, 86: .num4, 87: .num5, 88: .num6, 89: .num7, 91: .num8, 92: .num9,
    ]

    static func key(_ e: NSEvent) -> GameKey? {
        if let k = codes[e.keyCode] { return k }
        guard let ch = e.charactersIgnoringModifiers?.lowercased().first else { return nil }
        switch ch {
        case "-": return .minus
        case "=": return .equals
        case "+": return .plus
        case "[": return .openBracket
        case "]": return .closeBracket
        case ",": return .comma
        case "0" ... "9": return GameKey(rawValue: "num\(ch)")
        default:
            if ch.isASCII, ch.isLetter { return GameKey(rawValue: String(ch)) }
            return nil
        }
    }
}

/// The game view: runs and draws one frame each time it is drawn, with the input gathered
/// since the last frame (as egui ran the Rust version's `ui` once per repaint).
final class GameView: NSView {
    weak var app: AppDelegate?

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        guard let app, let ctx = NSGraphicsContext.current?.cgContext else { return }
        app.runFrame(CGPainter(ctx), bounds.size)
        app.drawControllerPill(in: ctx, size: bounds.size)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        for t in trackingAreas { removeTrackingArea(t) }
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseMoved, .activeAlways, .inVisibleRect, .mouseEnteredAndExited],
                                       owner: self, userInfo: nil))
    }

    override func keyDown(with event: NSEvent) {
        if event.modifierFlags.contains(.command) { super.keyDown(with: event); return }
        app?.keyDown(event)
    }

    override func keyUp(with event: NSEvent) { app?.keyUp(event) }
    override func flagsChanged(with event: NSEvent) { app?.shift = event.modifierFlags.contains(.shift) }

    private func point(_ e: NSEvent) -> Pos2 {
        let p = convert(e.locationInWindow, from: nil)
        return Pos2(Float(p.x), Float(p.y))
    }
    override func mouseMoved(with event: NSEvent) { app?.hover = point(event) }
    override func mouseDragged(with event: NSEvent) { app?.hover = point(event) }
    override func mouseExited(with event: NSEvent) { app?.hover = nil }
    override func mouseDown(with event: NSEvent) { app?.hover = point(event); app?.pressed = true }
    override func mouseUp(with event: NSEvent) {
        let p = point(event)
        app?.hover = p
        if app?.pressed == true { app?.click = p }
        app?.pressed = false
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    var window: NSWindow!
    var view: GameView!
    let game: SentinelApp
    let audio = Audio()
    let pad = Gamepad()
    private lazy var controllerSession = BBCControllerSession(
        monitor: pad.controllerMonitor,
        allowedModes: [.keys, .joystick],
        defaultsKey: "sentinel.controlMode",
        selectsControllerOnConnect: true
    )
    private var displayLink: CADisplayLink?
    private var lastFrame: CFTimeInterval = 0

    // Input since the last frame, with egui's rules (see FrameInput).
    private var presses: [GameKey] = []
    private var keysDown = Set<GameKey>()
    private var released = Set<GameKey>()
    private var texts: [String] = []
    var shift = false
    var hover: Pos2?
    var pressed = false
    var click: Pos2?

    init(hires: Bool, landscape: Int) {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        game = SentinelApp(savesDir: support.appendingPathComponent("Sentinel"), initialHires: hires,
                           initialLandscape: landscape, soundOutput: audio)
        super.init()
        game.controller.source = { [weak self] in self?.pad.read() ?? GamepadState() }
        game.controller.rumbleSink = { [weak self] lo, hi, ms in self?.pad.rumble(low: lo, high: hi, ms: ms) }
        game.controller.humSink = { [weak self] level in self?.pad.hum(level) }
        game.onFullscreen = { [weak self] on in
            guard let w = self?.window else { return }
            if w.styleMask.contains(.fullScreen) != on { w.toggleFullScreen(nil) }
        }
        game.onClose = { NSApp.terminate(nil) }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        buildMenu()
        // The collection's standard 1024x832 frame, enlarged to suit the screen
        window = BBCAppShell.makeWindow(BBCWindowConfig(title: "Sentinel"), delegate: self)

        view = GameView(frame: NSRect(origin: .zero, size: window.contentLayoutRect.size))
        view.app = self
        view.autoresizingMask = [.width, .height]
        window.contentView = view
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(view)

        let link = view.displayLink(target: self, selector: #selector(tick(_:)))
        link.add(to: .main, forMode: .common)
        displayLink = link
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    /// Keys held when the window loses focus are let go, as egui did.
    func applicationDidResignActive(_ notification: Notification) {
        keysDown.removeAll()
        shift = false
    }

    func windowDidEnterFullScreen(_ notification: Notification) { game.fullscreenChangedByWindow(true) }
    func windowDidExitFullScreen(_ notification: Notification) { game.fullscreenChangedByWindow(false) }

    private func buildMenu() {
        let main = NSMenu()
        let appItem = NSMenuItem()
        main.addItem(appItem)
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "About Sentinel", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Hide Sentinel", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Quit Sentinel", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu

        let gameItem = NSMenuItem()
        main.addItem(gameItem)
        let gameMenu = NSMenu(title: "Game")
        gameMenu.addItem(withTitle: "Pause / Resume (P)", action: #selector(menuPause), keyEquivalent: "p")
        gameMenu.addItem(withTitle: "Return to Title", action: #selector(menuTitle), keyEquivalent: "")
        gameMenu.addItem(.separator())
        gameMenu.addItem(withTitle: "Show Records in Finder", action: #selector(menuRecords), keyEquivalent: "")
        gameItem.submenu = gameMenu

        let viewItem = NSMenuItem()
        main.addItem(viewItem)
        let viewMenu = NSMenu(title: "View")
        let fs = viewMenu.addItem(withTitle: "Toggle Full Screen", action: #selector(menuFullScreen), keyEquivalent: "f")
        fs.keyEquivalentModifierMask = [.command, .control]
        viewItem.submenu = viewMenu
        NSApp.mainMenu = main
    }

    @objc func menuPause() { if game.state == .playing { game.paused.toggle() } }
    @objc func menuTitle() { if game.state != .title { game.state = .title; game.paused = false } }
    @objc func menuRecords() {
        guard let dir = game.savesDir else { return }
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        NSWorkspace.shared.activateFileViewerSelecting([dir])
    }

    @objc func menuFullScreen() { window.toggleFullScreen(nil) }

    // MARK: Keys

    func keyDown(_ e: NSEvent) {
        if let t = e.characters, !t.isEmpty, e.modifierFlags.intersection([.control, .option]).isEmpty,
           t.unicodeScalars.allSatisfy({ $0.value >= 32 && $0.value != 127 && !(0xF700 ... 0xF8FF).contains($0.value) }) {
            texts.append(t)
        }
        shift = e.modifierFlags.contains(.shift)
        guard let k = KeyMap.key(e) else { return }
        // A key repeat counts as another press, as it did in egui, but not for Space and Return: the one that starts a
        // landscape should not go on to work the sights.
        if e.isARepeat, k == .space || k == .enter { return }
        presses.append(k)
        keysDown.insert(k)
        released.remove(k)
    }

    func keyUp(_ e: NSEvent) {
        guard let k = KeyMap.key(e) else { return }
        if presses.contains(k) { released.insert(k) } else { keysDown.remove(k) }
    }

    // MARK: Frames

    /// Asks for a frame at the rate the Rust version asked egui for (60, or 13 in 12.5 Hz mode).
    @objc func tick(_ link: CADisplayLink) {
        let now = link.timestamp
        let period = 1.0 / Double(game.targetFPS)
        if lastFrame != 0 && now - lastFrame < period * 0.9 { return }
        view.needsDisplay = true
    }

    func runFrame(_ painter: Painter, _ size: CGSize) {
        let now = CACurrentMediaTime()
        let dt = lastFrame == 0 ? 1.0 / 60 : min(max(now - lastFrame, 0.001), 0.12)
        lastFrame = now

        var input = FrameInput()
        input.presses = presses
        input.keysDown = keysDown
        input.shift = shift
        input.texts = texts
        input.hover = hover
        input.click = click
        // A key pressed and let go between frames still counts as pressed, then is let go.
        for k in released { keysDown.remove(k) }
        presses.removeAll()
        released.removeAll()
        texts.removeAll()
        click = nil

        pad.controllerMonitor.refreshController()
        let tick = controllerSession.tick(
            dt: dt,
            isPlaying: game.state == .playing,
            isPaused: game.paused,
            allowBatteryPopup: true
        )
        if tick.shouldAutoPause && !game.paused {
            game.paused = true
        }
        if !game.paused && controllerSession.pauseBanner != .none {
            controllerSession.clearPauseBanner()
        }

        let wasHires = game.renderer.hiresMode
        game.frame(input, painter, FRect.fromMinSize(Pos2(0, 0), Float(size.width), Float(size.height)), dt)
        if game.renderer.hiresMode != wasHires { UserDefaults.standard.set(!wasHires, forKey: "hiresMode") }
    }

    func drawControllerPill(in ctx: CGContext, size: CGSize) {
        let text: String
        let accent: NSColor
        if game.paused && controllerSession.pauseBanner == .disconnected {
            text = "CONTROLLER DISCONNECTED — PAUSED"
            accent = .systemOrange
        } else if game.paused && controllerSession.pauseBanner == .reconnected {
            text = "CONTROLLER RECONNECTED — RESUME WHEN READY"
            accent = .systemGreen
        } else if controllerSession.showLowBatteryBanner {
            text = "CONTROLLER BATTERY LOW (\(controllerSession.lowBatteryToastPercent)%)"
            accent = .systemOrange
        } else {
            return
        }
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedSystemFont(ofSize: 13, weight: .bold),
            .foregroundColor: NSColor.white,
        ]
        let attr = NSAttributedString(string: text, attributes: attrs)
        let textSize = attr.size()
        let padX: CGFloat = 16, padY: CGFloat = 8
        let pillW = textSize.width + padX * 2
        let pillH = textSize.height + padY * 2
        let rect = CGRect(x: (size.width - pillW) * 0.5, y: 18, width: pillW, height: pillH)
        let path = CGPath(roundedRect: rect, cornerWidth: pillH * 0.5, cornerHeight: pillH * 0.5, transform: nil)
        ctx.saveGState()
        ctx.setFillColor(NSColor(white: 0.06, alpha: 0.88).cgColor)
        ctx.addPath(path)
        ctx.fillPath()
        ctx.setStrokeColor(accent.withAlphaComponent(0.95).cgColor)
        ctx.setLineWidth(2)
        ctx.addPath(path)
        ctx.strokePath()
        ctx.restoreGState()
        attr.draw(at: CGPoint(x: rect.minX + padX, y: rect.minY + padY))
    }
}

// MARK: - Entry

// Classic the first time the game is run, then the display last chosen
var hires = UserDefaults.standard.bool(forKey: "hiresMode")
var landscape = 0
var args = CommandLine.arguments.dropFirst().makeIterator()
while let a = args.next() {
    switch a {
    case "--hires": hires = true
    case "--landscape": landscape = args.next().flatMap { Int($0) } ?? 0
    case "--check":
        // Draws one Hi-Res scene; the build script runs it to be sure that the app has all it needs.
        let ok = SceneRenderer.shared?.image(.icon(), width: 256, height: 256) != nil
        print(ok ? "Hi-Res display: OK" : "Hi-Res display: FAILED")
        exit(ok ? 0 : 1)
    case "--icon":
        if let path = args.next() { Snapshot.writeIcon(to: path) }
        exit(0)
    case "--snapshot-script":
        // --snapshot-script SCRIPT DIR FRAME[,FRAME...]: shots named f<frame>.png
        if let file = args.next(), let dir = args.next(), let list = args.next(),
           let text = try? String(contentsOfFile: file, encoding: .utf8) {
            var shots: [Int: String] = [:]
            for f in list.split(separator: ",") { if let n = Int(f) { shots[n] = "f\(n)" } }
            Snapshot.run(script: text, shots: shots, outputDirectory: dir)
        }
        exit(0)
    case "--snapshot":
        if let dir = args.next() { Snapshot.run(outputDirectory: dir) }
        exit(0)
    default: break
    }
}

let app = NSApplication.shared
app.setActivationPolicy(.regular)
let delegate = AppDelegate(hires: hires, landscape: landscape)
app.delegate = delegate
app.run()

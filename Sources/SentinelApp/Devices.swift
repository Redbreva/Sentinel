import AVFoundation
import CoreHaptics
import GameController
import SentinelCore

/// The two sound banks, three players per sound so quick repeats overlap, as the audio
/// half of RUST/src/macos_bridge.m did.
final class Audio: SoundOutput {
    private var pools: [Int: [AVAudioPlayer]] = [:]
    private var cursor: [Int: Int] = [:]

    func register(_ id: Int, _ wav: [UInt8]) {
        let data = Data(wav)
        pools[id] = (0 ..< 3).compactMap { _ in
            guard let p = try? AVAudioPlayer(data: data) else { return nil }
            p.volume = 0.55
            p.prepareToPlay()
            return p
        }
        cursor[id] = 0
    }

    func play(_ id: Int, volume: Float) {
        guard let pool = pools[id], !pool.isEmpty else { return }
        let i = (cursor[id] ?? 0) % pool.count
        cursor[id] = (i + 1) % pool.count
        let p = pool[i]
        if p.isPlaying { p.stop() }
        p.currentTime = 0
        p.volume = volume
        p.play()
    }
}

/// PlayStation and Xbox controllers through GameController, read as the controller half of
/// RUST/src/macos_bridge.m did, with rumble through CoreHaptics.
final class Gamepad {
    private var discoveryStarted = false
    private var hapticEngine: CHHapticEngine?
    private weak var hapticController: GCController?

    private func current() -> GCController? {
        if !discoveryStarted {
            discoveryStarted = true
            GCController.shouldMonitorBackgroundEvents = true
            GCController.startWirelessControllerDiscovery(completionHandler: nil)
        }
        if let c = GCController.current, c.extendedGamepad != nil { return c }
        return GCController.controllers().first { $0.extendedGamepad != nil }
    }

    func read() -> GamepadState {
        var p = GamepadState()
        guard let c = current(), let gp = c.extendedGamepad else { return p }
        p.connected = true
        let vendor = c.vendorName ?? "", cat = c.productCategory
        var name = vendor
        if name.isEmpty {
            name = cat.isEmpty ? "Gamepad" : cat
        } else if cat.range(of: "Xbox", options: .caseInsensitive) != nil && name.range(of: "Xbox", options: .caseInsensitive) == nil {
            name = "\(name) (\(cat))"
        }
        p.name = String(name.prefix(63))
        // Stick y is +1 up in GameController; the game expects +1 down.
        p.lx = gp.leftThumbstick.xAxis.value
        p.ly = -gp.leftThumbstick.yAxis.value
        p.rx = gp.rightThumbstick.xAxis.value
        p.ry = -gp.rightThumbstick.yAxis.value
        p.l2 = gp.leftTrigger.value
        p.r2 = gp.rightTrigger.value
        var m: UInt32 = 0
        func set(_ on: Bool?, _ bit: Int) { if on == true { m |= 1 << UInt32(bit) } }
        set(gp.buttonA.isPressed, 0)
        set(gp.buttonB.isPressed, 1)
        set(gp.buttonX.isPressed, 2)
        set(gp.buttonY.isPressed, 3)
        set(gp.buttonOptions?.isPressed, 4)
        set(gp.buttonHome?.isPressed, 5)
        set(gp.buttonMenu.isPressed, 6)
        set(gp.leftThumbstickButton?.isPressed, 7)
        set(gp.rightThumbstickButton?.isPressed, 8)
        set(gp.leftShoulder.isPressed, 9)
        set(gp.rightShoulder.isPressed, 10)
        set(gp.dpad.up.isPressed, 11)
        set(gp.dpad.down.isPressed, 12)
        set(gp.dpad.left.isPressed, 13)
        set(gp.dpad.right.isPressed, 14)
        let share = c.physicalInputProfile.buttons["Button Share"]?.isPressed ?? false
        let touch = c.physicalInputProfile.buttons["Touchpad Button"]?.isPressed ?? false
        set(share || touch, 15)
        p.buttons = m
        return p
    }

    func rumble(low: Float, high: Float, ms: Int) {
        guard let c = current(), let haptics = c.haptics else { return }
        if hapticEngine == nil || hapticController !== c {
            hapticEngine = haptics.createEngine(withLocality: .default)
            hapticController = c
            guard let engine = hapticEngine else { return }
            engine.stoppedHandler = { [weak self] _ in self?.hapticEngine = nil }
            do { try engine.start() } catch { hapticEngine = nil; return }
        }
        guard let engine = hapticEngine else { return }
        let lo = max(0, min(1, low)), hi = max(0, min(1, high))
        let intensity = max(lo, hi)
        let sharpness = (lo + hi) > 0.001 ? hi / (lo + hi) : 0.5
        let ev = CHHapticEvent(eventType: .hapticContinuous,
                               parameters: [CHHapticEventParameter(parameterID: .hapticIntensity, value: intensity),
                                            CHHapticEventParameter(parameterID: .hapticSharpness, value: sharpness)],
                               relativeTime: 0, duration: max(0.01, Double(ms) / 1000))
        do {
            let player = try engine.makePlayer(with: CHHapticPattern(events: [ev], parameters: []))
            try player.start(atTime: CHHapticTimeImmediate)
        } catch {
            hapticEngine = nil
        }
    }
}

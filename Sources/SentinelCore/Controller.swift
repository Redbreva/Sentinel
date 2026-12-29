// Keyboard panning and PlayStation / Xbox controllers. From RUST/src/controller.rs (v1.0).
// The app reads the controller through Apple's GameController framework and hands the
// state over in a GamepadState, as the Rust version's Objective-C bridge did.

import Foundation

public let aimSensitivitySteps: [Double] = [0.25, 0.50, 0.75, 1.00, 1.25, 1.50, 2.00]

/// One reading of the controller. Buttons: 0 Cross/A, 1 Circle/B, 2 Square/X, 3 Triangle/Y,
/// 4 Create/View, 5 PS/Guide, 6 Options/Menu, 7 L3, 8 R3, 9 L1/LB, 10 R1/RB, 11-14 d-pad
/// up/down/left/right, 15 Share or touchpad click. Stick y is +1 down.
public struct GamepadState {
    public var connected = false
    public var name = ""
    public var lx: Float = 0, ly: Float = 0, rx: Float = 0, ry: Float = 0
    public var l2: Float = 0, r2: Float = 0
    public var buttons: UInt32 = 0
    public init() {}
}

public func shortControllerName(_ raw: String?) -> String {
    guard let raw, !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return "NONE" }
    let up = raw.uppercased()
    if up.contains("DUALSENSE") || up.contains("PS5") { return "PS5 DUALSENSE" }
    if up.contains("DUALSHOCK") || up.contains("PS4") { return "PS4 DUALSHOCK" }
    if up.contains("XBOX") { return "XBOX CONTROLLER" }
    if up.contains("NINTENDO") || up.contains("PRO CONTROLLER") { return "SWITCH PRO" }
    return String(up.prefix(16))
}

public final class SentinelController {
    public var deadzone: Double
    public var controllerName = "NONE"
    var sensIndex = 3
    public var aimSensitivity = aimSensitivitySteps[3]
    var keyHoldYaw = 0.0
    var keyHoldPitch = 0.0
    var prevButtons: UInt32 = 0
    var raw = GamepadState()
    /// Reads the controller (the app's GameController reader, or the trace's script).
    public var source: () -> GamepadState = { GamepadState() }
    public var rumbleSink: (Float, Float, Int) -> Void = { _, _, _ in }
    /// Told every frame how strongly to rumble until the next one, 0 to 1.
    public var humSink: (Float) -> Void = { _ in }
    /// Whether the player last used the controller, not the keyboard: one left on the desk should not hum.
    var inUse = false

    public init(deadzone: Double) { self.deadzone = deadzone }

    public func sensitivityPercent() -> Int { asI32((aimSensitivity * 100.0).rounded()) }

    public func sensitivityLabel() -> String {
        let pct = sensitivityPercent()
        let tag = pct <= 25 ? "FINE" : pct <= 50 ? "LOW" : pct <= 75 ? "MED" : pct == 100 ? "NORM" : "FAST"
        return "\(pct)% (\(tag))"
    }

    @discardableResult public func adjustSensitivity(_ delta: Int) -> Double {
        sensIndex = clampI(sensIndex + delta, 0, aimSensitivitySteps.count - 1)
        aimSensitivity = aimSensitivitySteps[sensIndex]
        return aimSensitivity
    }

    @discardableResult public func setSensitivity(_ value: Double) -> Double {
        aimSensitivity = clampD(value, 0.15, 2.50)
        var bestI = 0, bestD = 999.0
        for (i, s) in aimSensitivitySteps.enumerated() {
            let d = abs(s - aimSensitivity)
            if d < bestD { bestD = d; bestI = i }
        }
        sensIndex = bestI
        return aimSensitivity
    }

    public func applyProportionalStickCurve(_ x: Double, _ y: Double) -> (Double, Double) {
        let mag = hypot(x, y)
        if mag < deadzone { return (0, 0) }
        let norm = fminD((mag - deadzone) / fmaxD(1.0 - deadzone, 1e-6), 1.0)
        let shaped = 0.45 * norm + 0.55 * (norm * norm)
        let scale = shaped / mag
        return (x * scale, y * scale)
    }

    func pollDevice() {
        raw = source()
        controllerName = raw.connected ? shortControllerName(raw.name) : "NONE"
        if !raw.connected { inUse = false }
        else if raw.buttons != 0 || [raw.lx, raw.ly, raw.rx, raw.ry, raw.l2, raw.r2].contains(where: { abs($0) > 0.25 }) { inUse = true }
    }

    /// Keyboard (held S/D/L/, or arrows, Shift for fine aim) and controller panning, and how far a stick is pushed each way.
    func panAxes(_ input: FrameInput, _ dt: Double) -> (yaw: Double, pitch: Double, haste: (yaw: Double, pitch: Double)) {
        var haste = (yaw: 0.0, pitch: 0.0)
        var kbYaw = 0.0, kbPitch = 0.0
        if input.down(.s) || input.down(.left) { kbYaw -= 1 }
        if input.down(.d) || input.down(.right) { kbYaw += 1 }
        if input.down(.l) || input.down(.up) { kbPitch += 1 }
        if input.down(.comma) || input.down(.down) { kbPitch -= 1 }

        let rampYaw: Double
        if kbYaw != 0 {
            keyHoldYaw = fminD(keyHoldYaw + dt, 0.24)
            rampYaw = 0.35 + 0.65 * (keyHoldYaw / 0.24)
        } else {
            keyHoldYaw = 0
            rampYaw = 0
        }
        let rampPitch: Double
        if kbPitch != 0 {
            keyHoldPitch = fminD(keyHoldPitch + dt, 0.24)
            rampPitch = 0.35 + 0.65 * (keyHoldPitch / 0.24)
        } else {
            keyHoldPitch = 0
            rampPitch = 0
        }
        let clutch = input.shift ? 0.32 : 1.0
        var yaw = kbYaw * rampYaw * clutch * aimSensitivity
        var pitch = kbPitch * rampPitch * clutch * aimSensitivity

        if raw.connected {
            let (lx, ly) = applyProportionalStickCurve(Double(raw.lx), -Double(raw.ly))
            let (rx, ry) = applyProportionalStickCurve(Double(raw.rx), -Double(raw.ry))
            let stickX = abs(lx) >= abs(rx * 0.75) ? lx : rx * 0.75
            let stickY = abs(ly) >= abs(ry * 0.75) ? ly : ry * 0.75
            let l2 = fmaxD(Double(raw.l2), 0), r2 = fmaxD(Double(raw.r2), 0)
            let careful = 1.0 - 0.70 * l2
            let trig = careful * (1.0 + 0.50 * r2)
            let stickYaw = stickX * trig * aimSensitivity
            let stickPitch = stickY * trig * aimSensitivity
            if abs(stickYaw) > abs(yaw) { yaw = stickYaw; haste.yaw = fminD(abs(stickX) * careful, 1.0) }
            if abs(stickPitch) > abs(pitch) { pitch = stickPitch; haste.pitch = fminD(abs(stickY) * careful, 1.0) }
            let b = raw.buttons
            var dx = 0.0, dy = 0.0
            if b & (1 << 11) != 0 { dy += 1 }
            if b & (1 << 12) != 0 { dy -= 1 }
            if b & (1 << 13) != 0 { dx -= 1 }
            if b & (1 << 14) != 0 { dx += 1 }
            if dx != 0 { yaw = dx * 0.40 * aimSensitivity; haste.yaw = 0 }
            if dy != 0 { pitch = dy * 0.40 * aimSensitivity; haste.pitch = 0 }
        }
        return (clampD(yaw, -2.0, 2.0), clampD(pitch, -2.0, 2.0), haste)
    }

    func pollGamepadActions() -> [String] {
        pollDevice()
        var actions: [String] = []
        if !raw.connected {
            prevButtons = 0
            return actions
        }
        let curr = raw.buttons
        let newly = curr & ~prevButtons
        if newly & (1 << 0) != 0 { actions.append("sights") }
        if newly & (1 << 1) != 0 { actions.append("boulder") }
        if newly & (1 << 2) != 0 { actions.append("absorb") }
        if newly & (1 << 3) != 0 { actions.append("robot") }
        if newly & (1 << 4) != 0 { actions.append("tree") }
        if newly & (1 << 6) != 0 { actions.append("pause") }
        if newly & ((1 << 5) | (1 << 7) | (1 << 8) | (1 << 15)) != 0 { actions.append("uturn") }
        if newly & (1 << 9) != 0 { actions.append("transfer") }
        if newly & (1 << 10) != 0 { actions.append("hyperspace") }
        prevButtons = curr
        return actions
    }

    func rumble(_ low: Float, _ high: Float, _ ms: Int) { rumbleSink(low, high, ms) }
    func hum(_ level: Double) { humSink(inUse ? Float(level) : 0) }
}

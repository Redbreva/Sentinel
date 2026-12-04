// The two sound banks, synthesised as WAV files at start-up: the BBC set (square waves and
// SN76489-style LFSR noise) and the Hi-Res set (soft sine chords). From RUST/src/sound.rs (v1.0).

import Foundation

let sampleRate = 22050

private func pcmToWAV(_ samples: [Int16]) -> [UInt8] {
    let dataLen = UInt32(samples.count * 2)
    var w: [UInt8] = []
    w.reserveCapacity(44 + Int(dataLen))
    func u32(_ v: UInt32) { withUnsafeBytes(of: v.littleEndian) { w.append(contentsOf: $0) } }
    func u16(_ v: UInt16) { withUnsafeBytes(of: v.littleEndian) { w.append(contentsOf: $0) } }
    w.append(contentsOf: Array("RIFF".utf8)); u32(36 + dataLen)
    w.append(contentsOf: Array("WAVE".utf8))
    w.append(contentsOf: Array("fmt ".utf8)); u32(16); u16(1); u16(1)
    u32(UInt32(sampleRate)); u32(UInt32(sampleRate * 2)); u16(2); u16(16)
    w.append(contentsOf: Array("data".utf8)); u32(dataLen)
    for s in samples { u16(UInt16(bitPattern: s)) }
    return w
}

/// Rust `f64 as i16` after a clamp to ±32000.
@inline(__always) private func asI16(_ v: Double) -> Int16 {
    if v.isNaN { return 0 }
    return Int16(v)
}

private func makeBBCSequence(_ notes: [(Double, Double, Double)], _ volume: Double) -> [UInt8] {
    var samples: [Int16] = []
    var lfsr: UInt32 = 0x4000
    var phase = 0.0
    for (freq, dur, noiseMix) in notes {
        let n = max(Int(Double(sampleRate) * dur), 1)
        for i in 0 ..< n {
            let env = 1.0 - 0.35 * (Double(i) / Double(n))
            var sq = 0.0
            if freq > 0 {
                phase = remEuclid(phase + freq / Double(sampleRate), 1.0)
                sq = phase < 0.5 ? 1.0 : -1.0
            }
            if i & 3 == 0 {
                let bit = (lfsr ^ (lfsr >> 1)) & 1
                lfsr = (lfsr >> 1) | (bit << 14)
            }
            let nz = lfsr & 1 != 0 ? 1.0 : -1.0
            let val = ((1.0 - noiseMix) * sq + noiseMix * nz) * volume * env
            samples.append(asI16(clampD(val * 32000.0, -32000.0, 32000.0)))
        }
    }
    return pcmToWAV(samples)
}

private func makeModernChords(_ segments: [([Double], Double, Double)], _ volume: Double, _ warmth: Double) -> [UInt8] {
    var samples: [Int16] = []
    let twoPi = 2.0 * Double.pi
    for (freqs, dur, glide) in segments {
        let n = max(Int(Double(sampleRate) * dur), 1)
        let attack = max(min(Int(Double(sampleRate) * 0.018), n / 3), 1)
        let release = max(min(Int(Double(sampleRate) * 0.045), n / 2), 1)
        let nVoices = Double(max(freqs.count, 1))
        for i in 0 ..< n {
            let t = Double(i) / Double(sampleRate)
            let frac = Double(i) / Double(n)
            var env: Double
            if i < attack {
                env = 0.5 * (1.0 - cos(Double.pi * Double(i) / Double(attack)))
            } else if i > n - release {
                env = 0.5 * (1.0 - cos(Double.pi * Double(n - i) / Double(release)))
            } else {
                env = 1.0
            }
            env *= exp(-1.6 * frac)
            var sig = 0.0
            for f0 in freqs where f0 > 0 {
                let fInst = f0 * (1.0 + (glide - 1.0) * frac)
                let ph = twoPi * fInst * t
                sig += sin(ph) + warmth * sin(2.0 * ph) * 0.5
            }
            sig /= nVoices * (1.0 + warmth * 0.5)
            samples.append(asI16(clampD(sig * volume * env * 32000.0, -32000.0, 32000.0)))
        }
    }
    return pcmToWAV(samples)
}

public let soundNames = ["enemy_step", "sights_on", "sights_off", "u_turn", "absorb", "create", "transfer",
                         "hyperspace", "meanie", "meanie_step", "drain", "error", "victory", "game_over"]

/// Something that plays the banks: the app's AVAudioPlayer pool, or the trace's log.
public protocol SoundOutput: AnyObject {
    /// Ids 0-13 are the BBC bank, 20-33 the Hi-Res bank.
    func register(_ id: Int, _ wav: [UInt8])
    func play(_ id: Int, volume: Float)
}

public final class SentinelSound {
    public var enabled: Bool
    public var modernMode: Bool
    public let bankBBC: [[UInt8]]
    public let bankModern: [[UInt8]]
    let output: SoundOutput?

    public init(enabled: Bool, modernMode: Bool, output: SoundOutput?) {
        self.enabled = enabled
        self.modernMode = modernMode
        self.output = output

        let absorbBBC = (0 ..< 10).map { (260.0 + Double($0) * 55.0, 0.024, 0.25) }
        let createBBC = (0 ..< 10).map { (780.0 - Double($0) * 48.0, 0.024, 0.25) }
        let hyperBBC = (0 ..< 16).map { (920.0 - Double($0) * 42.0, 0.028, 0.45) }
        bankBBC = [
            makeBBCSequence([(110.0, 0.032, 0.35), (75.0, 0.025, 0.50)], 0.16),
            makeBBCSequence([(880.0, 0.035, 0.0), (1320.0, 0.045, 0.0)], 0.20),
            makeBBCSequence([(1320.0, 0.035, 0.0), (880.0, 0.045, 0.0)], 0.18),
            makeBBCSequence([(440.0, 0.04, 0.1), (660.0, 0.05, 0.1)], 0.22),
            makeBBCSequence(absorbBBC, 0.25),
            makeBBCSequence(createBBC, 0.25),
            makeBBCSequence([(523.25, 0.06, 0.05), (659.25, 0.06, 0.05), (783.99, 0.08, 0.05), (1046.5, 0.12, 0.05)], 0.26),
            makeBBCSequence(hyperBBC, 0.28),
            makeBBCSequence([(980.0, 0.05, 0.15), (620.0, 0.05, 0.15), (980.0, 0.05, 0.15), (620.0, 0.06, 0.15)], 0.24),
            makeBBCSequence([(740.0, 0.03, 0.20), (540.0, 0.03, 0.20)], 0.20),
            makeBBCSequence([(310.0, 0.08, 0.40), (195.0, 0.10, 0.45), (310.0, 0.08, 0.40)], 0.28),
            makeBBCSequence([(145.0, 0.09, 0.20), (110.0, 0.11, 0.25)], 0.22),
            makeBBCSequence([(523.25, 0.10, 0.0), (659.25, 0.10, 0.0), (783.99, 0.10, 0.0), (1046.5, 0.16, 0.0), (783.99, 0.10, 0.0), (1046.5, 0.30, 0.0)], 0.28),
            makeBBCSequence([(293.66, 0.16, 0.30), (246.94, 0.16, 0.35), (196.0, 0.18, 0.40), (146.83, 0.22, 0.45), (98.0, 0.38, 0.55)], 0.28),
        ]

        let absorbSegs = [261.63, 293.66, 329.63, 392.0, 440.0, 523.25, 659.25].map { ([$0, $0 * 1.5], 0.042, 1.02) }
        let createSegs = [523.25, 440.0, 392.0, 329.63, 293.66, 261.63].map { ([$0, $0 * 1.25], 0.046, 0.98) }
        bankModern = [
            makeModernChords([([62.0, 93.0], 0.085, 0.82)], 0.065, 0.15),
            makeModernChords([([523.25, 783.99], 0.055, 1.0), ([659.25, 1046.5], 0.085, 1.0)], 0.13, 0.20),
            makeModernChords([([659.25, 1046.5], 0.055, 1.0), ([523.25, 783.99], 0.085, 1.0)], 0.12, 0.20),
            makeModernChords([([220.0, 330.0], 0.07, 1.15), ([293.66, 440.0], 0.09, 1.0)], 0.14, 0.25),
            makeModernChords(absorbSegs, 0.16, 0.20),
            makeModernChords(createSegs, 0.16, 0.30),
            makeModernChords([([261.63, 392.0, 493.88], 0.09, 1.0), ([293.66, 440.0, 587.33, 659.25], 0.18, 1.01)], 0.18, 0.25),
            makeModernChords([([220.0, 330.0, 440.0], 0.14, 0.65), ([146.83, 220.0, 293.66], 0.18, 0.60), ([98.0, 147.0, 196.0], 0.22, 0.85)], 0.20, 0.30),
            makeModernChords([([329.63, 493.88], 0.08, 0.96), ([293.66, 440.0], 0.10, 0.96)], 0.13, 0.15),
            makeModernChords([([293.66, 440.0], 0.055, 0.95)], 0.09, 0.15),
            makeModernChords([([98.0, 146.83, 196.0], 0.14, 0.92), ([87.31, 130.81, 174.61], 0.16, 0.92)], 0.17, 0.25),
            makeModernChords([([174.61, 261.63], 0.075, 0.88), ([146.83, 220.0], 0.095, 0.88)], 0.12, 0.15),
            makeModernChords([([261.63, 329.63, 392.0], 0.12, 1.0), ([329.63, 392.0, 523.25], 0.12, 1.0),
                              ([392.0, 493.88, 587.33], 0.14, 1.0), ([261.63, 392.0, 523.25, 659.25], 0.36, 1.0)], 0.20, 0.30),
            makeModernChords([([220.0, 261.63, 329.63], 0.20, 0.98), ([196.0, 246.94, 293.66], 0.22, 0.98),
                              ([146.83, 220.0, 261.63], 0.26, 0.96), ([110.0, 164.81, 220.0], 0.45, 0.94)], 0.19, 0.30),
        ]

        if let out = output {
            for (i, w) in bankBBC.enumerated() { out.register(i, w) }
            for (i, w) in bankModern.enumerated() { out.register(20 + i, w) }
        }
    }

    @discardableResult public func toggle() -> Bool {
        enabled.toggle()
        return enabled
    }

    public func play(_ name: String) {
        if !enabled { return }
        guard let idx = soundNames.firstIndex(of: name) else { return }
        output?.play(modernMode ? 20 + idx : idx, volume: 0.65)
    }

    public func flushEvents(_ events: inout [String]) {
        let evs = events
        events.removeAll()
        for e in evs { play(e) }
    }
}

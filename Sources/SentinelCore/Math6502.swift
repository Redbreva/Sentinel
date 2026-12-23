// 6502 fixed-point arithmetic, BCD maths, 256-unit angle trigonometry and the 40-bit LFSR.
// From RUST/src/cpu6502_math.rs (v1.0).

import Foundation

func wrapS8(_ val: Int) -> Int {
    let v = val & 0xFF
    return v >= 0x80 ? v - 0x100 : v
}

func intToBCD8(_ val: Int) -> UInt8 {
    let v = clampI(val, 0, 99)
    return UInt8(((v / 10) << 4) | (v % 10))
}

func bcd8ToInt(_ bcd: UInt8) -> Int { Int((bcd >> 4) & 0x0F) * 10 + Int(bcd & 0x0F) }

func intToBCD16(_ landscapeNum: Int) -> UInt16 {
    let n = remEuclid(landscapeNum, 10000)
    let hi = UInt16(intToBCD8(n / 100))
    let lo = UInt16(intToBCD8(n % 100))
    return (hi << 8) | lo
}

func bcd16ToInt(_ bcd16: UInt16) -> Int {
    bcd8ToInt(UInt8((bcd16 >> 8) & 0xFF)) * 100 + bcd8ToInt(UInt8(bcd16 & 0xFF))
}

func formatLandscapeNumber(_ n: Int) -> String { zeroPad(remEuclid(n, 10000), 4) }

func adcBCD16(_ a: UInt16, _ b: UInt16) -> UInt16 {
    let total = bcd16ToInt(a) + bcd16ToInt(b)
    return intToBCD16(total % 10000)
}

/// sin of a 256-unit circle angle (fractional angles interpolate).
public func sinAngle(_ angle256: Double) -> Double {
    let a = remEuclid(angle256, 256.0)
    let idx = Int(a.rounded(.down)) & 0xFF
    let frac = a - Double(idx)
    let s0 = sin(Double(idx) * 2.0 * Double.pi / 256.0)
    if frac == 0.0 { return s0 }
    let nxt = (idx + 1) & 0xFF
    let s1 = sin(Double(nxt) * 2.0 * Double.pi / 256.0)
    return s0 * (1.0 - frac) + s1 * frac
}

public func cosAngle(_ angle256: Double) -> Double {
    let a = remEuclid(angle256, 256.0)
    let idx = Int(a.rounded(.down)) & 0xFF
    let frac = a - Double(idx)
    let c0 = cos(Double(idx) * 2.0 * Double.pi / 256.0)
    if frac == 0.0 { return c0 }
    let nxt = (idx + 1) & 0xFF
    let c1 = cos(Double(nxt) * 2.0 * Double.pi / 256.0)
    return c0 * (1.0 - frac) + c1 * frac
}

/// Shortest signed difference (target - source) on the 256-unit circle, in [-128, 128).
func angleDiffS8(_ target: Double, _ source: Double) -> Double {
    var diff = remEuclid(target - source, 256.0)
    if diff >= 128.0 { diff -= 256.0 }
    return diff
}

/// World vector (dx, dz) to a 256-unit yaw in [0, 256).
func atan2_256(_ dx: Double, _ dz: Double) -> Double {
    let rad = atan2(dx, dz)
    return remEuclid(rad * 256.0 / (2.0 * Double.pi), 256.0)
}

/// The original's seed numbers (GetNextSeedNumber): a shift register of 33 bits held in five
/// bytes, fed back from bits 19 and 32. Versions 1 and 2 tapped the bits next door, 20 and 33,
/// so their landscapes were not the BBC's.
public struct SeedLFSR {
    public var bytes: [UInt8] = [0, 0, 1, 0, 0]

    init(_ landscapeNum: Int) { initialiseSeeds(landscapeNum) }

    mutating func initialiseSeeds(_ landscapeNum: Int) {
        let bcd16 = intToBCD16(landscapeNum)
        bytes[0] = UInt8(bcd16 & 0xFF)
        bytes[1] = UInt8((bcd16 >> 8) & 0xFF)
        bytes[2] = 0x01
        bytes[3] = 0x00
        bytes[4] = 0x00
    }

    @discardableResult mutating func nextSeedNumber() -> UInt8 {
        for _ in 0 ..< 8 {
            var carry = (bytes[2] >> 3 ^ bytes[4]) & 1
            for i in 0 ..< 5 {
                let out = bytes[i] >> 7
                bytes[i] = bytes[i] << 1 | carry
                carry = out
            }
        }
        return bytes[4]
    }

    mutating func next() -> Int { Int(nextSeedNumber()) }

    mutating func upTo22() -> Int { let a = next(); return a & 7 + (a >> 3) & 15 }

    mutating func upTo30() -> Int {
        while true { let a = next() & 31; if a < 31 { return a } }
    }

    /// Two decimal digits.
    mutating func digits() -> String {
        let a = next()
        return [a >> 4, a & 15].map { String($0 > 9 ? $0 - 6 : $0) }.joined()
    }
}

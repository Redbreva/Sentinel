// Rust's numeric rules, so every routine gives the same bits as the Rust version (v1.0):
// saturating float-to-integer casts, Euclidean remainders, NaN-ignoring min/max, stable sorts.

import Foundation

@inline(__always) func remEuclid(_ a: Double, _ b: Double) -> Double {
    let r = a.truncatingRemainder(dividingBy: b)
    return r < 0 ? r + abs(b) : r
}

@inline(__always) func remEuclid(_ a: Float, _ b: Float) -> Float {
    let r = a.truncatingRemainder(dividingBy: b)
    return r < 0 ? r + abs(b) : r
}

@inline(__always) func remEuclid(_ a: Int, _ b: Int) -> Int {
    let r = a % b
    return r < 0 ? r + abs(b) : r
}

@inline(__always) func divEuclid(_ a: Int, _ b: Int) -> Int {
    let q = a / b
    if a % b < 0 { return b > 0 ? q - 1 : q + 1 }
    return q
}

/// Rust `f64 as i32`: truncates, saturates, NaN is 0.
@inline(__always) func asI32(_ v: Double) -> Int {
    if v.isNaN { return 0 }
    if v >= 2_147_483_647 { return 2_147_483_647 }
    if v <= -2_147_483_648 { return -2_147_483_648 }
    return Int(v)
}

@inline(__always) func asI32(_ v: Float) -> Int { asI32(Double(v)) }

/// Rust `f64 as u8`: truncates, saturates to 0...255, NaN is 0.
@inline(__always) func asU8(_ v: Double) -> UInt8 {
    if v.isNaN || v <= 0 { return 0 }
    if v >= 255 { return 255 }
    return UInt8(v)
}

@inline(__always) func asU8(_ v: Float) -> UInt8 { asU8(Double(v)) }

/// Rust `i32 as u8` (wraps).
@inline(__always) func wrapU8(_ v: Int) -> UInt8 { UInt8(truncatingIfNeeded: v) }

/// Rust `f64::clamp` (NaN stays NaN).
@inline(__always) func clampD(_ x: Double, _ lo: Double, _ hi: Double) -> Double {
    var x = x
    if x < lo { x = lo }
    if x > hi { x = hi }
    return x
}

@inline(__always) func clampF(_ x: Float, _ lo: Float, _ hi: Float) -> Float {
    var x = x
    if x < lo { x = lo }
    if x > hi { x = hi }
    return x
}

@inline(__always) func clampI(_ x: Int, _ lo: Int, _ hi: Int) -> Int { Swift.max(lo, Swift.min(hi, x)) }

/// Rust `f64::max` / `f64::min` (a NaN argument is ignored).
@inline(__always) func fmaxD(_ a: Double, _ b: Double) -> Double { Double.maximum(a, b) }
@inline(__always) func fminD(_ a: Double, _ b: Double) -> Double { Double.minimum(a, b) }
@inline(__always) func fmaxF(_ a: Float, _ b: Float) -> Float { Float.maximum(a, b) }
@inline(__always) func fminF(_ a: Float, _ b: Float) -> Float { Float.minimum(a, b) }

/// Rust `f64::to_radians` / `to_degrees`.
@inline(__always) func toRadians(_ v: Double) -> Double { v * (Double.pi / 180.0) }
@inline(__always) func toDegrees(_ v: Double) -> Double { v * (180.0 / Double.pi) }

@inline(__always) func saturatingAddU8(_ a: UInt8, _ b: UInt8) -> UInt8 {
    let (r, o) = a.addingReportingOverflow(b)
    return o ? 255 : r
}

extension Array {
    /// Rust's `sort_by` (a stable sort).
    func stableSorted(by less: (Element, Element) -> Bool) -> [Element] {
        enumerated().sorted { a, b in
            if less(a.element, b.element) { return true }
            if less(b.element, a.element) { return false }
            return a.offset < b.offset
        }.map(\.element)
    }
}

/// `{:0N}` for non-negative and negative integers, as Rust formats them.
func zeroPad(_ v: Int, _ width: Int) -> String {
    let neg = v < 0
    let digits = String(abs(v))
    let w = neg ? width - 1 : width
    let pad = String(repeating: "0", count: Swift.max(0, w - digits.count))
    return (neg ? "-" : "") + pad + digits
}

func padRight(_ s: String, _ width: Int, _ fill: Character) -> String {
    s.count >= width ? s : s + String(repeating: fill, count: width - s.count)
}

func padLeft(_ s: String, _ width: Int, _ fill: Character) -> String {
    s.count >= width ? s : String(repeating: fill, count: width - s.count) + s
}

/// Rust `str::parse::<i32>().unwrap_or(0)` for the short digit strings typed in the game.
func parseI32(_ s: String) -> Int {
    if s.isEmpty { return 0 }
    var body = Substring(s)
    var neg = false
    if body.first == "+" || body.first == "-" {
        neg = body.first == "-"
        body = body.dropFirst()
        if body.isEmpty { return 0 }
    }
    var v: Int64 = 0
    for ch in body {
        guard let d = ch.wholeNumberValue, ch.isASCII else { return 0 }
        v = v * 10 + Int64(d)
        if v > 2_147_483_648 { return 0 }
    }
    if neg { v = -v }
    if v > 2_147_483_647 || v < -2_147_483_648 { return 0 }
    return Int(v)
}

/// FNV-1a, 64-bit, as the trace logs use it.
struct FNV {
    var h: UInt64 = 0xcbf2_9ce4_8422_2325
    mutating func add(_ b: UInt8) { h ^= UInt64(b); h = h &* 0x100_0000_01b3 }
    mutating func add<S: Sequence>(bytes: S) where S.Element == UInt8 { for b in bytes { add(b) } }
}

func hex16(_ v: UInt64) -> String { padLeft(String(v, radix: 16), 16, "0") }
func hex8(_ v: UInt32) -> String { padLeft(String(v, radix: 16), 8, "0") }
func bitsD(_ v: Double) -> String { hex16(v.bitPattern) }
func bitsF(_ v: Float) -> String { hex8(v.bitPattern) }

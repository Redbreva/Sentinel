// The drawing calls the Rust version made on egui's painter, with egui's own geometry
// (f32 positions). The app draws them with Core Graphics; the trace logs them.

import Foundation

public struct Pos2: Equatable {
    public var x: Float, y: Float
    public init(_ x: Float, _ y: Float) { self.x = x; self.y = y }
}

public struct FRect: Equatable {
    public var min: Pos2, max: Pos2
    public init(min: Pos2, max: Pos2) { self.min = min; self.max = max }
    public static func fromMinSize(_ min: Pos2, _ w: Float, _ h: Float) -> FRect {
        FRect(min: min, max: Pos2(min.x + w, min.y + h))
    }
    public var width: Float { max.x - min.x }
    public var height: Float { max.y - min.y }
    public var left: Float { min.x }
    public var top: Float { min.y }
    public var right: Float { max.x }
    public var bottom: Float { max.y }
    public var center: Pos2 { Pos2((min.x + max.x) / 2, (min.y + max.y) / 2) }
    public func contains(_ p: Pos2) -> Bool { min.x <= p.x && p.x <= max.x && min.y <= p.y && p.y <= max.y }
    public func expand(_ a: Float) -> FRect { FRect(min: Pos2(min.x - a, min.y - a), max: Pos2(max.x + a, max.y + a)) }
}

public struct Color32: Equatable {
    public var r: UInt8, g: UInt8, b: UInt8, a: UInt8
    public init(_ r: UInt8, _ g: UInt8, _ b: UInt8, _ a: UInt8 = 255) { self.r = r; self.g = g; self.b = b; self.a = a }
    public init(_ c: RGB) { self.init(c.r, c.g, c.b) }
    public static let black = Color32(0, 0, 0)
    public static let white = Color32(255, 255, 255)
    public static let transparent = Color32(0, 0, 0, 0)
}

public enum Align2 { case leftTop, centerTop, rightTop }

/// The title page's words, and the two pages of information in front of it. The app sets them out.
public struct FrontPage: Equatable {
    public enum Page: String { case title, controls, briefing }
    public var page = Page.title
    public var hires = false
    /// The prompt's blink
    public var bright = true
    public var landscape = "0000"
    public var secretCode = ""
    public var highest = "0000"
    public var conquered = 0
    public var controller = ""
    public init() {}
}

public protocol Painter: AnyObject {
    func rectFilled(_ r: FRect, _ corner: UInt8, _ c: Color32)
    /// Stroke drawn inside the rectangle (egui StrokeKind::Inside).
    func rectStroke(_ r: FRect, _ corner: UInt8, _ width: Float, _ c: Color32)
    func lineSegment(_ a: Pos2, _ b: Pos2, _ width: Float, _ c: Color32)
    func circleFilled(_ center: Pos2, _ radius: Float, _ c: Color32)
    /// Monospaced text, `size` in points, anchored at `p` by `align`.
    func text(_ p: Pos2, _ align: Align2, _ s: String, _ size: Float, _ c: Color32)
    /// A closed path: filled (when fill is not transparent) and stroked on its centre line.
    func path(_ pts: [Pos2], fill: Color32, strokeWidth: Float, stroke: Color32)
    /// The BBC picture, three lines to a pixel row with scanlines, filling `rect`.
    func bbcImage(_ rect: FRect, _ fb: PixelBuffer, scanlines: Bool)
    /// A Hi-Res view in three dimensions, its frame laid out on `rect` as a 1024-wide screen.
    func scene(_ rect: FRect, _ s: Scene3D)
    /// The title page's lettering, over the picture in `rect`.
    func frontPage(_ rect: FRect, _ f: FrontPage)
}

/// The BBC picture as 600 lines of half pixels: three lines to a pixel row, the third dimmed
/// to 77% when scanlines are on.
public func bbcPresentPixels(_ fb: PixelBuffer, scanlines: Bool, _ body: (Int, Int, RGB) -> Void) {
    for ly in 0 ..< fb.h {
        for lx in 0 ..< fb.w {
            let c = fb.pixels[ly * fb.w + lx]
            let dim = scanlines ? RGB(asU8(Float(c.r) * 0.77), asU8(Float(c.g) * 0.77), asU8(Float(c.b) * 0.77)) : c
            for dy in 0 ..< 3 {
                let row = (dy == 2 && scanlines) ? dim : c
                body(ly * 3 + dy, lx, row)
            }
        }
    }
}

/// Logs every call in the same text as the Rust harness's painter.
public final class TracePainter: Painter {
    public var lines: [String] = []
    public init() {}

    private func p(_ v: Pos2) -> String { "\(bitsF(v.x)),\(bitsF(v.y))" }
    private func r(_ v: FRect) -> String { "\(bitsF(v.min.x)),\(bitsF(v.min.y)),\(bitsF(v.max.x)),\(bitsF(v.max.y))" }
    private func c(_ v: Color32) -> String {
        [v.r, v.g, v.b, v.a].map { padLeft(String($0, radix: 16), 2, "0") }.joined()
    }

    public func rectFilled(_ rect: FRect, _ corner: UInt8, _ col: Color32) { lines.append("RF \(r(rect)) \(corner) \(c(col))") }
    public func rectStroke(_ rect: FRect, _ corner: UInt8, _ width: Float, _ col: Color32) {
        lines.append("RS \(r(rect)) \(corner) \(bitsF(width)) \(c(col)) I")
    }
    public func lineSegment(_ a: Pos2, _ b: Pos2, _ width: Float, _ col: Color32) {
        lines.append("LS \(p(a)) \(p(b)) \(bitsF(width)) \(c(col))")
    }
    public func circleFilled(_ center: Pos2, _ radius: Float, _ col: Color32) {
        lines.append("CF \(p(center)) \(bitsF(radius)) \(c(col))")
    }
    public func text(_ pos: Pos2, _ align: Align2, _ s: String, _ size: Float, _ col: Color32) {
        let a = align == .leftTop ? "LT" : align == .centerTop ? "CT" : "RT"
        lines.append("TX \(p(pos)) \(a) \(bitsF(size)) \(c(col)) [\(s)]")
    }
    public func path(_ pts: [Pos2], fill: Color32, strokeWidth: Float, stroke: Color32) {
        lines.append("PA 1 \(c(fill)) \(bitsF(strokeWidth)) \(c(stroke)) [\(pts.map(p).joined(separator: " "))]")
    }
    public func scene(_ rect: FRect, _ s: Scene3D) { lines.append(s.described) }
    public func frontPage(_ rect: FRect, _ f: FrontPage) {
        lines.append("FP \(r(rect)) \(f.page.rawValue) \(f.hires) \(f.bright) \(f.landscape) \(f.secretCode) \(f.highest) \(f.conquered) [\(f.controller)]")
    }
    public func bbcImage(_ rect: FRect, _ fb: PixelBuffer, scanlines: Bool) {
        var rows = [[RGB]](repeating: [RGB](repeating: RGB(0, 0, 0), count: fb.w), count: fb.h * 3)
        bbcPresentPixels(fb, scanlines: scanlines) { y, lx, col in rows[y][lx] = col }
        var h = FNV()
        for row in rows {
            for col in row { h.add(col.r); h.add(col.g); h.add(col.b) }
        }
        lines.append("FB \(hex16(h.h))")
        lines.append("IM \(r(rect))")
    }
}

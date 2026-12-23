// The Sentinel's own BBC screen: Mode 5 cut down to 25 character rows, 160 wide pixels by 200
// (thesentinel.bbcelite.com, "The custom screen mode"). A Mode 5 pixel is about twice as wide
// as it is high, so the picture is 1024x600 in shape. The buffer holds half pixels (320x200):
// the picture is drawn in whole ones, and only the lettering uses the halves.

import Foundation

public final class PixelBuffer {
    /// Half pixels stored across, and rows.
    public let w: Int, h: Int
    /// Whole Mode 5 pixels across: what every drawing call but `drawText` counts in.
    let wide: Int
    public var pixels: [RGB]

    init(_ w: Int, _ h: Int) {
        self.w = w; self.h = h; wide = w / 2
        pixels = Array(repeating: RGB(0, 0, 0), count: w * h)
    }

    func fill(_ c: RGB) { for i in pixels.indices { pixels[i] = c } }

    @inline(__always) func setAt(_ x: Int, _ y: Int, _ c: RGB) {
        if x >= 0 && x < wide && y >= 0 && y < h {
            let o = y * w + x * 2
            pixels[o] = c; pixels[o + 1] = c
        }
    }

    @inline(__always) private func setHalf(_ x: Int, _ y: Int, _ c: RGB) {
        if x >= 0 && x < w && y >= 0 && y < h { pixels[y * w + x] = c }
    }

    func fillRect(_ x: Int, _ y: Int, _ rw: Int, _ rh: Int, _ c: RGB) {
        let x0 = max(x, 0), y0 = max(y, 0)
        let x1 = min(x + rw, wide), y1 = min(y + rh, h)
        if x0 >= x1 || y0 >= y1 { return }
        for py in y0 ..< y1 {
            let row = py * w
            for px in x0 * 2 ..< x1 * 2 { pixels[row + px] = c }
        }
    }

    func drawRectOutline(_ x: Int, _ y: Int, _ rw: Int, _ rh: Int, _ c: RGB) {
        if rw <= 0 || rh <= 0 { return }
        drawLine(x, y, x + rw - 1, y, c)
        drawLine(x, y + rh - 1, x + rw - 1, y + rh - 1, c)
        drawLine(x, y, x, y + rh - 1, c)
        drawLine(x + rw - 1, y, x + rw - 1, y + rh - 1, c)
    }

    func drawLine(_ x0In: Int, _ y0In: Int, _ x1: Int, _ y1: Int, _ c: RGB) {
        var x0 = x0In, y0 = y0In
        let dx = abs(x1 - x0), sx = x0 < x1 ? 1 : -1
        let dy = -abs(y1 - y0), sy = y0 < y1 ? 1 : -1
        var err = dx + dy
        while true {
            setAt(x0, y0, c)
            if x0 == x1 && y0 == y1 { break }
            let e2 = 2 * err
            if e2 >= dy { err += dy; x0 += sx }
            if e2 <= dx { err += dx; y0 += sy }
        }
    }

    func drawPolygonFilled(_ pts: [(Int, Int)], _ fillC: RGB, _ outline: RGB) {
        if pts.count < 3 { return }
        var minY = Int(Int32.max), maxY = Int(Int32.min)
        for (_, y) in pts { minY = min(minY, y); maxY = max(maxY, y) }
        minY = max(minY, 0)
        maxY = min(maxY, h - 1)
        let n = pts.count
        var nodes: [Int] = []
        nodes.reserveCapacity(n)
        if minY <= maxY {
            for y in minY ... maxY {
                nodes.removeAll(keepingCapacity: true)
                let yf = Float(y) + 0.5
                var j = n - 1
                for i in 0 ..< n {
                    let xi = Float(pts[i].0), yi = Float(pts[i].1)
                    let xj = Float(pts[j].0), yj = Float(pts[j].1)
                    if (yi < yf && yj >= yf) || (yj < yf && yi >= yf) {
                        let x = xi + (yf - yi) / (yj - yi) * (xj - xi)
                        nodes.append(asI32(x.rounded()))
                    }
                    j = i
                }
                nodes.sort()
                var idx = 0
                while idx + 1 < nodes.count {
                    let xs = max(nodes[idx], 0)
                    let xe = min(nodes[idx + 1], wide - 1)
                    let row = y * w
                    if xs <= xe { for x in xs * 2 ... xe * 2 + 1 { pixels[row + x] = fillC } }
                    idx += 2
                }
            }
        }
        drawPolygonOutline(pts, outline)
    }

    func drawPolygonOutline(_ pts: [(Int, Int)], _ c: RGB) {
        if pts.count < 2 { return }
        for i in 0 ..< pts.count {
            let p0 = pts[i], p1 = pts[(i + 1) % pts.count]
            drawLine(p0.0, p0.1, p1.0, p1.1, c)
        }
    }

    func drawCircleFilled(_ cx: Int, _ cy: Int, _ r: Int, _ c: RGB) {
        for dy in -r ... r {
            for dx in -r ... r where dx * dx + dy * dy <= r * r { setAt(cx + dx, cy + dy, c) }
        }
    }

    /// A small shape: one string a row, "0" to "3" the palette's colours, anything else left alone.
    func drawShape(_ rows: [String], _ x: Int, _ y: Int, _ pal: Palette) {
        let colours = [pal.0, pal.1, pal.2, pal.3]
        for (ry, row) in rows.enumerated() {
            for (rx, ch) in row.enumerated() {
                if let n = ch.wholeNumberValue { setAt(x + rx, y + ry, colours[n]) }
            }
        }
    }

    /// Lettering, placed in half pixels (0 to 319).
    func drawText(_ text: String, _ xIn: Int, _ y: Int, _ c: RGB, _ scale: Int, _ centerX: Bool) {
        if text.isEmpty { return }
        let pitch = 7 * scale
        var x = xIn
        // M and W are a dot wider than the rest.
        let wide = text.reduce(0) { $0 + ($1 == "M" || $1 == "W" ? scale : 0) }
        if centerX { x -= (text.count * pitch + wide) / 2 }
        var cx = x
        for ch in text {
            if ch != " " {
                let rows = bbcGlyph8x8(ch)
                for (ry, rowByte) in rows.enumerated() where rowByte != 0 {
                    let shifted = rowByte << 1
                    for rx in 0 ..< 8 where shifted & (0x80 >> UInt8(rx)) != 0 {
                        if scale == 1 {
                            setHalf(cx + rx, y + ry, c)
                        } else {
                            for sy in 0 ..< scale {
                                for sx in 0 ..< scale { setHalf(cx + rx * scale + sx, y + ry * scale + sy, c) }
                            }
                        }
                    }
                }
            }
            cx += pitch + (ch == "M" || ch == "W" ? scale : 0)
        }
    }
}

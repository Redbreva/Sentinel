import AppKit
import SentinelCore

/// The core's drawing calls made with Core Graphics, standing in for the egui painter the
/// Rust version used. The context must be flipped (y down), in window points.
final class CGPainter: Painter {
    let ctx: CGContext
    init(_ ctx: CGContext) { self.ctx = ctx }

    static func color(_ c: Color32) -> CGColor {
        CGColor(srgbRed: CGFloat(c.r) / 255, green: CGFloat(c.g) / 255, blue: CGFloat(c.b) / 255, alpha: CGFloat(c.a) / 255)
    }

    private func cg(_ r: FRect) -> CGRect { CGRect(x: CGFloat(r.left), y: CGFloat(r.top), width: CGFloat(r.width), height: CGFloat(r.height)) }
    private func pt(_ p: Pos2) -> CGPoint { CGPoint(x: CGFloat(p.x), y: CGFloat(p.y)) }

    private func rounded(_ r: CGRect, _ corner: CGFloat) -> CGPath {
        let c = min(corner, r.width / 2, r.height / 2)
        return c > 0 ? CGPath(roundedRect: r, cornerWidth: c, cornerHeight: c, transform: nil) : CGPath(rect: r, transform: nil)
    }

    func rectFilled(_ r: FRect, _ corner: UInt8, _ c: Color32) {
        let rr = cg(r)
        guard rr.width > 0, rr.height > 0 else { return }
        ctx.setFillColor(CGPainter.color(c))
        ctx.addPath(rounded(rr, CGFloat(corner)))
        ctx.fillPath()
    }

    func rectStroke(_ r: FRect, _ corner: UInt8, _ width: Float, _ c: Color32) {
        let w = CGFloat(width)
        let rr = cg(r).insetBy(dx: w / 2, dy: w / 2)
        guard w > 0, rr.width > 0, rr.height > 0 else { return }
        ctx.setStrokeColor(CGPainter.color(c))
        ctx.setLineWidth(w)
        ctx.addPath(rounded(rr, max(CGFloat(corner) - w / 2, 0)))
        ctx.strokePath()
    }

    func lineSegment(_ a: Pos2, _ b: Pos2, _ width: Float, _ c: Color32) {
        guard width > 0 else { return }
        ctx.setStrokeColor(CGPainter.color(c))
        ctx.setLineWidth(CGFloat(width))
        ctx.setLineCap(.butt)
        ctx.beginPath()
        ctx.move(to: pt(a))
        ctx.addLine(to: pt(b))
        ctx.strokePath()
    }

    func circleFilled(_ center: Pos2, _ radius: Float, _ c: Color32) {
        guard radius > 0 else { return }
        let r = CGFloat(radius)
        ctx.setFillColor(CGPainter.color(c))
        ctx.fillEllipse(in: CGRect(x: CGFloat(center.x) - r, y: CGFloat(center.y) - r, width: 2 * r, height: 2 * r))
    }

    private static var fontCache: [Int: NSFont] = [:]

    /// Menlo Italic: the Rust version loaded face 2 of Menlo.ttc as its monospace font.
    /// egui 0.36 sizes fonts by the em, as Core Graphics does.
    static func mono(_ size: CGFloat) -> NSFont {
        let key = Int((size * 16).rounded())
        if let f = fontCache[key] { return f }
        let f = NSFont(name: "Menlo-Italic", size: size) ?? NSFont.monospacedSystemFont(ofSize: size, weight: .regular)
        fontCache[key] = f
        return f
    }

    func text(_ p: Pos2, _ align: Align2, _ s: String, _ size: Float, _ c: Color32) {
        guard size > 0.5, !s.isEmpty else { return }
        let attrs: [NSAttributedString.Key: Any] = [.font: CGPainter.mono(CGFloat(size)),
                                                    .foregroundColor: NSColor(cgColor: CGPainter.color(c)) ?? .white]
        let str = NSAttributedString(string: s, attributes: attrs)
        let w = str.size().width
        let x: CGFloat
        switch align {
        case .leftTop: x = CGFloat(p.x)
        case .centerTop: x = CGFloat(p.x) - w / 2
        case .rightTop: x = CGFloat(p.x) - w
        }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
        str.draw(at: CGPoint(x: x, y: CGFloat(p.y)))
        NSGraphicsContext.restoreGraphicsState()
    }

    func path(_ pts: [Pos2], fill: Color32, strokeWidth: Float, stroke: Color32) {
        guard pts.count >= 2 else { return }
        ctx.beginPath()
        ctx.move(to: pt(pts[0]))
        for p in pts.dropFirst() { ctx.addLine(to: pt(p)) }
        ctx.closePath()
        let doFill = fill.a > 0 && pts.count >= 3
        let doStroke = strokeWidth > 0 && stroke.a > 0
        if doFill { ctx.setFillColor(CGPainter.color(fill)) }
        if doStroke {
            ctx.setStrokeColor(CGPainter.color(stroke))
            ctx.setLineWidth(CGFloat(strokeWidth))
            ctx.setLineJoin(.miter)
        }
        if doFill && doStroke { ctx.drawPath(using: .fillStroke) }
        else if doFill { ctx.fillPath() }
        else if doStroke { ctx.strokePath() }
        else { ctx.beginPath() }
    }

    /// The BBC picture as a 1024x992 image drawn without smoothing (egui's NEAREST texture).
    func bbcImage(_ rect: FRect, _ fb: PixelBuffer, scanlines: Bool) {
        let w = fb.w * 4, h = fb.h * 4
        var bytes = [UInt8](repeating: 255, count: w * h * 4)
        bbcPresentPixels(fb, scanlines: scanlines) { y, lx, col in
            var o = (y * w + lx * 4) * 4
            for _ in 0 ..< 4 {
                bytes[o] = col.r; bytes[o + 1] = col.g; bytes[o + 2] = col.b
                o += 4
            }
        }
        guard let provider = CGDataProvider(data: Data(bytes) as CFData),
              let img = CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                                provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent) else { return }
        let r = cg(rect)
        // An image is the right way up in a flipped context only if drawn upside down.
        ctx.saveGState()
        ctx.interpolationQuality = .none
        ctx.translateBy(x: r.minX, y: r.maxY)
        ctx.scaleBy(x: 1, y: -1)
        ctx.draw(img, in: CGRect(x: 0, y: 0, width: r.width, height: r.height))
        ctx.restoreGState()
    }
}

import AppKit
import BBCFrame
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

    /// A Hi-Res scene, drawn by Metal at the display's own sharpness.
    func scene(_ rect: FRect, _ s: Scene3D) {
        let k = rect.width / frameW
        let r = CGRect(x: CGFloat(rect.left + s.frame.x * k), y: CGFloat(rect.top + s.frame.y * k),
                       width: CGFloat((s.frame.z - s.frame.x) * k), height: CGFloat((s.frame.w - s.frame.y) * k))
        guard r.width >= 1, r.height >= 1 else { return }
        let sharp = min(abs(ctx.userSpaceToDeviceSpaceTransform.a), 2600 / r.width)
        let picture = SceneRenderer.shared?.image(s, width: Int((r.width * sharp).rounded()), height: Int((r.height * sharp).rounded()))
        guard let img = s.soft ? picture.flatMap(TitleBackdrop.soften) : picture else {
            let c = moods[s.mood].low
            ctx.setFillColor(CGColor(srgbRed: CGFloat(c.x.squareRoot()), green: CGFloat(c.y.squareRoot()), blue: CGFloat(c.z.squareRoot()), alpha: 1))
            ctx.fill(r)
            return
        }
        ctx.saveGState()
        ctx.interpolationQuality = .medium
        ctx.translateBy(x: r.minX, y: r.maxY)
        ctx.scaleBy(x: 1, y: -1)
        ctx.draw(img, in: CGRect(origin: .zero, size: r.size))
        ctx.restoreGState()
    }

    private static let logo: CGImage? = {
        func c(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> CGColor { CGColor(srgbRed: r, green: g, blue: b, alpha: 1) }
        return TitleLogo.image("THE SENTINEL", width: 1720, height: 330, style: TitleLogo.Style(
            fade: [(0, c(1, 1, 0.9)), (0.45, c(1, 0.84, 0.3)), (0.56, c(0.95, 0.42, 0.16)), (1, c(0.55, 0.08, 0.1))],
            glow: c(1, 0.4, 0.2)))
    }()

    func frontPage(_ rect: FRect, _ f: FrontPage) {
        PagePainter.draw(in: ctx, picture: cg(rect), flipped: true, hires: f.hires) { page in
            switch f.page {
            case .title:
                let (r, y) = (BBCTitle.red, BBCTitle.yellow)
                page.draw(TitlePage(
                    title: "SENTINEL", titleRows: [y, y, y, y, r, r, r, r],
                    credit: "FIREBIRD 1986   ·   BY GEOFF CRAMMOND",
                    tagline: "ABSORB IT.  BEFORE IT SEES YOU.",
                    prompt: "PRESS SPACE TO PLAY LANDSCAPE \(f.landscape)",
                    rows: [.init("SECRET CODE", f.secretCode), .init("HIGHEST LANDSCAPE", f.highest),
                           .init("LANDSCAPES CONQUERED", String(f.conquered))],
                    numbered: false, hint: "F2 SECRET CODE   ·   F6 CONTROLS   ·   F7 BRIEFING"),
                    logo: Self.logo, bright: f.bright)
            case .controls: page.draw(Self.controls(f.controller))
            case .briefing: page.draw(Self.briefing)
            }
        }
    }

    private static func controls(_ controller: String) -> InfoPage {
        InfoPage("CONTROLS", sections: [
            .init("KEYBOARD", rows: [
                .init("TURN LEFT, RIGHT", "S  D,  OR ARROWS"),
                .init("LOOK UP, DOWN", "L  <,  OR ARROWS"),
                .init("SIGHTS ON OR OFF", "SPACE"),
                .init("ABSORB WHAT THE SIGHTS ARE ON", "A"),
                .init("CREATE A TREE, BOULDER, ROBOT", "T  B  R"),
                .init("TRANSFER TO A ROBOT", "Q"),
                .init("HYPERSPACE,  U-TURN", "H  U"),
                .init("AIM SLOWLY,  AIMING SPEED", "SHIFT,  -  +"),
                .init("PAUSE,  TITLE", "P  ESC"),
            ]),
            .init("CONTROLLER: " + controller.uppercased(), rows: [
                .init("TURN AND LOOK", "LEFT STICK"),
                .init("SIGHTS,  ABSORB", "A / CROSS,  X / SQUARE"),
                .init("CREATE A BOULDER, ROBOT, TREE", "B / CIRCLE,  Y / TRIANGLE,  VIEW"),
                .init("TRANSFER,  HYPERSPACE,  U-TURN", "L1,  R1,  STICK CLICK"),
                .init("SLOWER, FASTER AIMING", "L2  R2"),
                .init("PAUSE", "MENU / OPTIONS"),
            ]),
        ], foot: "F6 OR ESC TO GO BACK   ·   SPACE TO PLAY")
    }

    private static let briefing = InfoPage("BRIEFING", sections: [
        .init(text: [
            "The Sentinel stands on the highest point of the land and turns",
            "slowly, draining the energy of all it sees. Climb above it,",
            "absorb it, and take its place.",
        ]),
        .init("HOW TO CLIMB", text: [
            "Put the sights on a square you can see. Create a boulder there and",
            "a robot on top, transfer to the robot, then turn round and absorb",
            "the one you left. You can only absorb what stands on a square",
            "whose surface you can see.",
            "To win, absorb the Sentinel, put a robot on its tower, and transfer.",
        ]),
        .init("ENERGY", rows: [
            .init("TREE OR MEANIE", "1"), .init("BOULDER", "2"), .init("ROBOT", "3"), .init("SENTRY OR SENTINEL", "4"),
            .init("HYPERSPACE COSTS", "3"),
        ]),
        .init("ENEMIES", rows: [
            .init("SENTRIES", "turn and drain, like the Sentinel"),
            .init("MEANIES", "trees that wake and force you to hyperspace"),
        ]),
    ], foot: "F7 OR ESC TO GO BACK   ·   SPACE TO PLAY")

    /// The BBC picture, stretched to its shape without smoothing.
    func bbcImage(_ rect: FRect, _ fb: PixelBuffer, scanlines: Bool) {
        let w = fb.w, h = fb.h * 3
        var bytes = [UInt8](repeating: 255, count: w * h * 4)
        bbcPresentPixels(fb, scanlines: scanlines) { y, lx, col in
            let o = (y * w + lx) * 4
            bytes[o] = col.r; bytes[o + 1] = col.g; bytes[o + 2] = col.b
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

import AppKit
import BBCIconMask
import ImageIO
import SentinelCore
import UniformTypeIdentifiers

/// Renders scripted moments of the game to PNG files without opening a window
/// (`Sentinel --snapshot <dir>`), for the README and the user guide, and the app icon
/// (`--icon <file>`). The script runs through the same code as the proof trace.
enum Snapshot {
    static let shots: [Int: String] = [
        40: "00_bbc_title",
        90: "01_hires_title",
        140: "02_secret_code",
        190: "03_bbc_preview",
        230: "04_hires_preview",
        570: "05_bbc_landscape",
        640: "06_hires_sights",
        700: "07_hires_lab",
        740: "08_bbc_lab",
        800: "09_hires_victory",
    ]

    static let script = """
    50 key f12
    100 key f12
    110 key c
    120 digit 0
    122 digit 0
    124 digit 4
    126 digit 2
    130 key tab
    150 key escape
    160 key f1
    200 key f12
    240 key f12
    250 key space
    270 hold d
    540 rel d
    580 key space
    610 key f12
    650 key f3
    660 key 6
    710 key f12
    750 key escape
    760 key f12
    770 win
    """

    static func makeContext(scale: CGFloat) -> CGContext? {
        let w = Int(CGFloat(windowW) * scale), h = Int(CGFloat(windowH) * scale)
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.translateBy(x: 0, y: CGFloat(h))
        ctx.scaleBy(x: scale, y: -scale)
        return ctx
    }

    static func write(_ img: CGImage, _ url: URL) {
        guard let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else { return }
        CGImageDestinationAddImage(dest, img, nil)
        CGImageDestinationFinalize(dest)
        print("wrote \(url.path)")
    }

    static func run(outputDirectory: String) { run(script: script, shots: shots, outputDirectory: outputDirectory) }

    /// Any script in the trace format, photographed at the given frames.
    static func run(script: String, shots: [Int: String], outputDirectory: String) {
        let dir = URL(fileURLWithPath: outputDirectory)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let work = FileManager.default.temporaryDirectory.appendingPathComponent("sentinel-snapshot-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: work) }
        var ctx: CGContext?
        _ = Trace.run(script: script, frames: (shots.keys.max() ?? 0) + 1, work: work,
                      painterFor: { fr in
                          guard shots[fr] != nil, let c = makeContext(scale: 2) else { return nil }
                          ctx = c
                          return CGPainter(c)
                      },
                      afterFrame: { fr in
                          guard let name = shots[fr], let c = ctx, let img = c.makeImage() else { return }
                          write(img, dir.appendingPathComponent(name + ".png"))
                          ctx = nil
                      })
    }

    /// Renders the `1024×1024` macOS App Icon (`Sentinel --icon <file.png>`):
    /// Moody twilight alien sky, stepped checkerboard emerald/slate mountain peak,
    /// and a towering 3D faceted Sentinel monolith radiating a golden-amber diamond aura.
    static func writeIcon(to path: String) {
        func col(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1.0) -> CGColor {
            CGColor(srgbRed: r / 255.0, green: g / 255.0, blue: b / 255.0, alpha: a)
        }
        func radial(_ ctx: CGContext, _ cs: CGColorSpace, _ colors: [CGColor], _ locs: [CGFloat], _ c: CGPoint, _ r: CGFloat) {
            if let g = CGGradient(colorsSpace: cs, colors: colors as CFArray, locations: locs) {
                ctx.drawRadialGradient(g, startCenter: c, startRadius: 0, endCenter: c, endRadius: r, options: [])
            }
        }
        func poly(_ ctx: CGContext, _ pts: [CGPoint], fill: CGColor? = nil, stroke: CGColor? = nil, lineWidth: CGFloat = 0) {
            guard let first = pts.first else { return }
            ctx.beginPath()
            ctx.move(to: first)
            for p in pts.dropFirst() { ctx.addLine(to: p) }
            ctx.closePath()
            if let fill {
                ctx.setFillColor(fill)
                if let stroke, lineWidth > 0 {
                    ctx.setStrokeColor(stroke)
                    ctx.setLineWidth(lineWidth)
                    ctx.setLineJoin(.round)
                    ctx.drawPath(using: .fillStroke)
                } else {
                    ctx.fillPath()
                }
            } else if let stroke, lineWidth > 0 {
                ctx.setStrokeColor(stroke)
                ctx.setLineWidth(lineWidth)
                ctx.setLineJoin(.round)
                ctx.strokePath()
            }
        }

        let cs = CGColorSpace(name: CGColorSpace.sRGB)!
        BBCIconMask.render(to: URL(fileURLWithPath: path), backgroundColor: col(14, 16, 42)) { ctx, rect in
            let cx = rect.midX

            // 1. Moody twilight indigo-violet alien sky
            if let sky = CGGradient(
                colorsSpace: cs,
                colors: [col(12, 16, 46), col(42, 26, 84), col(102, 46, 98), col(54, 72, 112)] as CFArray,
                locations: [0.0, 0.36, 0.68, 1.0]
            ) {
                ctx.drawLinearGradient(
                    sky,
                    start: CGPoint(x: cx, y: rect.maxY),
                    end: CGPoint(x: cx, y: rect.minY + rect.height * 0.25),
                    options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
                )
            }

            // Crisp stars in upper twilight sky
            var rng: UInt64 = 0x1986_5E17_1E10_0003
            func nextUnit() -> CGFloat {
                rng ^= rng >> 12; rng ^= rng << 25; rng ^= rng >> 27
                let v = (rng &* 0x2545F4914F6CDD1D) >> 40
                return CGFloat(v) / CGFloat(1 << 24)
            }
            for _ in 0..<85 {
                let x = rect.minX + nextUnit() * rect.width
                let y = rect.minY + rect.height * (0.48 + nextUnit() * 0.50)
                let r: CGFloat = 0.8 + nextUnit() * 1.4
                ctx.setFillColor(col(245, 240, 255, 0.45 + nextUnit() * 0.45))
                ctx.fillEllipse(in: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2))
            }

            // Distant misty geometric mountain ridge silhouettes
            let ridge1: [CGPoint] = [
                CGPoint(x: rect.minX, y: rect.minY),
                CGPoint(x: rect.minX, y: rect.minY + 340),
                CGPoint(x: rect.minX + 140, y: rect.minY + 410),
                CGPoint(x: rect.minX + 275, y: rect.minY + 355),
                CGPoint(x: rect.minX + 550, y: rect.minY + 370),
                CGPoint(x: rect.minX + 695, y: rect.minY + 430),
                CGPoint(x: rect.maxX, y: rect.minY + 360),
                CGPoint(x: rect.maxX, y: rect.minY),
            ]
            poly(ctx, ridge1, fill: col(34, 34, 68, 0.85))
            let ridge2: [CGPoint] = [
                CGPoint(x: rect.minX, y: rect.minY),
                CGPoint(x: rect.minX, y: rect.minY + 260),
                CGPoint(x: rect.minX + 185, y: rect.minY + 340),
                CGPoint(x: rect.minX + 410, y: rect.minY + 280),
                CGPoint(x: rect.minX + 635, y: rect.minY + 350),
                CGPoint(x: rect.maxX, y: rect.minY + 275),
                CGPoint(x: rect.maxX, y: rect.minY),
            ]
            poly(ctx, ridge2, fill: col(24, 38, 62, 0.92))

            // 2. Stepped geometric checkerboard alien mountain peak (iconic 1986 Sentinel terraces!)
            func drawTerrace(centerX: CGFloat, topY: CGFloat, halfW: CGFloat, topH: CGFloat, sideH: CGFloat, cols: Int, lightLeft: Bool = true) {
                let left = CGPoint(x: centerX - halfW, y: topY)
                let back = CGPoint(x: centerX, y: topY + topH)
                let right = CGPoint(x: centerX + halfW, y: topY)
                let front = CGPoint(x: centerX, y: topY - topH)

                // Lower cliff faces (sunlit left, shadowed right)
                poly(ctx, [left, front, CGPoint(x: front.x, y: front.y - sideH), CGPoint(x: left.x, y: left.y - sideH)],
                     fill: lightLeft ? col(24, 96, 86) : col(28, 72, 92))
                poly(ctx, [front, right, CGPoint(x: right.x, y: right.y - sideH), CGPoint(x: front.x, y: front.y - sideH)],
                     fill: col(16, 46, 58))

                // Top checkerboard tiles
                for i in 0..<cols {
                    for j in 0..<cols {
                        func pt(_ u: CGFloat, _ v: CGFloat) -> CGPoint {
                            CGPoint(
                                x: left.x + (right.x - left.x) * (u + v) * 0.5,
                                y: left.y + (back.y - left.y) * u + (front.y - left.y) * v
                            )
                        }
                        let u0 = CGFloat(i) / CGFloat(cols), u1 = CGFloat(i + 1) / CGFloat(cols)
                        let v0 = CGFloat(j) / CGFloat(cols), v1 = CGFloat(j + 1) / CGFloat(cols)
                        let even = (i + j) % 2 == 0
                        poly(ctx, [pt(u0, v0), pt(u1, v0), pt(u1, v1), pt(u0, v1)],
                             fill: even ? col(46, 174, 128) : col(32, 98, 108),
                             stroke: col(18, 42, 54, 0.35), lineWidth: 1.5)
                    }
                }
                // Crisp sunlit ridge edge
                ctx.setStrokeColor(col(122, 232, 186, 0.42))
                ctx.setLineWidth(2.5)
                ctx.move(to: left); ctx.addLine(to: back); ctx.addLine(to: right); ctx.strokePath()
            }

            drawTerrace(centerX: cx, topY: rect.minY + 135, halfW: 480, topH: 135, sideH: 210, cols: 6)
            drawTerrace(centerX: cx, topY: rect.minY + 235, halfW: 320, topH: 88, sideH: 120, cols: 4)
            drawTerrace(centerX: cx, topY: rect.minY + 322, halfW: 196, topH: 52, sideH: 88, cols: 4)

            // 3. Menacing golden-amber scanning gaze aura radiating behind the Sentinel head
            let headCenter = CGPoint(x: cx, y: rect.minY + 716)
            radial(
                ctx, cs,
                [col(255, 224, 92, 0.72), col(255, 168, 42, 0.28), col(255, 110, 30, 0.0)],
                [0.0, 0.38, 1.0],
                headCenter,
                320
            )
            // Subtle diagonal energy gaze beams sweeping downward-left & downward-right
            poly(ctx, [
                headCenter,
                CGPoint(x: rect.minX, y: rect.minY + 380),
                CGPoint(x: rect.minX, y: rect.minY + 510),
            ], fill: col(255, 210, 80, 0.09))
            poly(ctx, [
                headCenter,
                CGPoint(x: rect.maxX, y: rect.minY + 410),
                CGPoint(x: rect.maxX, y: rect.minY + 520),
            ], fill: col(255, 210, 80, 0.07))

            // Ground shadow cast across top terrace
            ctx.saveGState()
            ctx.translateBy(x: cx + 10, y: rect.minY + 326)
            ctx.scaleBy(x: 1.0, y: 0.28)
            radial(ctx, cs, [col(6, 12, 22, 0.72), col(6, 12, 22, 0.0)], [0.0, 1.0], .zero, 155)
            ctx.restoreGState()

            // 4. Towering 3D Faceted Sentinel Monolith
            let baseY = rect.minY + 328
            // Heavy bevelled gunmetal pedestal plinth
            poly(ctx, [
                CGPoint(x: cx - 122, y: baseY),
                CGPoint(x: cx - 104, y: baseY + 62),
                CGPoint(x: cx, y: baseY + 46),
                CGPoint(x: cx, y: baseY - 14),
            ], fill: col(138, 150, 174), stroke: col(42, 48, 66), lineWidth: 2.5)
            poly(ctx, [
                CGPoint(x: cx + 122, y: baseY),
                CGPoint(x: cx + 104, y: baseY + 62),
                CGPoint(x: cx, y: baseY + 46),
                CGPoint(x: cx, y: baseY - 14),
            ], fill: col(78, 86, 110), stroke: col(34, 38, 56), lineWidth: 2.5)
            poly(ctx, [
                CGPoint(x: cx - 104, y: baseY + 62),
                CGPoint(x: cx, y: baseY + 86),
                CGPoint(x: cx + 104, y: baseY + 62),
                CGPoint(x: cx, y: baseY + 46),
            ], fill: col(182, 194, 216))

            // Obsidian-indigo lower torso spire
            poly(ctx, [
                CGPoint(x: cx - 78, y: baseY + 62),
                CGPoint(x: cx - 34, y: baseY + 198),
                CGPoint(x: cx, y: baseY + 186),
                CGPoint(x: cx, y: baseY + 48),
            ], fill: col(102, 78, 134))
            poly(ctx, [
                CGPoint(x: cx + 78, y: baseY + 62),
                CGPoint(x: cx + 34, y: baseY + 198),
                CGPoint(x: cx, y: baseY + 186),
                CGPoint(x: cx, y: baseY + 48),
            ], fill: col(54, 40, 82))

            // Angular crimson-bronze faceted chest armour (iconic Sentinel silhouette!)
            poly(ctx, [
                CGPoint(x: cx - 34, y: baseY + 198),
                CGPoint(x: cx - 98, y: baseY + 298),
                CGPoint(x: cx, y: baseY + 286),
                CGPoint(x: cx, y: baseY + 186),
            ], fill: col(218, 88, 54), stroke: col(255, 168, 118, 0.50), lineWidth: 2.5)
            poly(ctx, [
                CGPoint(x: cx + 34, y: baseY + 198),
                CGPoint(x: cx + 98, y: baseY + 298),
                CGPoint(x: cx, y: baseY + 286),
                CGPoint(x: cx, y: baseY + 186),
            ], fill: col(138, 42, 34), stroke: col(90, 26, 22, 0.65), lineWidth: 2.5)

            // Shoulder collar bevel
            poly(ctx, [
                CGPoint(x: cx - 98, y: baseY + 298),
                CGPoint(x: cx, y: baseY + 322),
                CGPoint(x: cx + 98, y: baseY + 298),
                CGPoint(x: cx, y: baseY + 286),
            ], fill: col(242, 134, 78))

            // Neck column
            poly(ctx, [CGPoint(x: cx - 22, y: baseY + 300), CGPoint(x: cx, y: baseY + 306), CGPoint(x: cx, y: baseY + 332), CGPoint(x: cx - 18, y: baseY + 330)], fill: col(118, 98, 128))
            poly(ctx, [CGPoint(x: cx + 22, y: baseY + 300), CGPoint(x: cx, y: baseY + 306), CGPoint(x: cx, y: baseY + 332), CGPoint(x: cx + 18, y: baseY + 330)], fill: col(62, 50, 76))

            // Glowing golden-amber faceted diamond prism head
            let hTop = CGPoint(x: cx, y: headCenter.y + 102)
            let hLeft = CGPoint(x: cx - 84, y: headCenter.y - 2)
            let hRight = CGPoint(x: cx + 84, y: headCenter.y - 2)
            let hBot = CGPoint(x: cx, y: headCenter.y - 78)
            let hMid = CGPoint(x: cx, y: headCenter.y - 16)

            poly(ctx, [hTop, hLeft, hMid], fill: col(255, 240, 128), stroke: col(255, 252, 210, 0.78), lineWidth: 2.5)
            poly(ctx, [hTop, hMid, hRight], fill: col(236, 168, 36))
            poly(ctx, [hLeft, hBot, hMid], fill: col(244, 184, 52))
            poly(ctx, [hMid, hBot, hRight], fill: col(172, 92, 16))

            // Bright eerie inner golden eye spark
            radial(ctx, cs, [col(255, 255, 232, 1.0), col(255, 216, 80, 0.65), col(255, 160, 20, 0.0)], [0.0, 0.4, 1.0],
                   CGPoint(x: cx, y: headCenter.y - 8), 38)
        }
    }
}

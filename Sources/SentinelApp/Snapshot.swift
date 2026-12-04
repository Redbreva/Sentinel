import AppKit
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

    /// The Rust version's window icon (a 64x64 Sentinel badge drawn in code), at 1024x1024.
    static func writeIcon(to path: String) {
        let size = 1024, k = Double(size) / 64
        var rgba = [UInt8](repeating: 0, count: size * size * 4)
        for py in 0 ..< size {
            for px in 0 ..< size {
                let x = (Double(px) + 0.5) / k, y = (Double(py) + 0.5) / k
                let dx = x - 32, dy = y - 32
                let rBox = max(abs(dx), abs(dy))
                if rBox > 30 { continue }
                var c: (UInt8, UInt8, UInt8) = rBox > 28 ? (248, 212, 54) : rBox > 26.5 ? (0, 215, 235) : (10, 18, 52)
                if y >= 10, y < 53 {
                    let ny = (y - 0.5 - 10) / 42
                    let halfW = ny < 0.25 ? ny * 36 : ny < 0.55 ? 9 - (ny - 0.25) * 16 : ny < 0.78 ? 4.2 + (ny - 0.55) * 14 : 12
                    if abs(dx) <= halfW {
                        c = ny < 0.30 ? (250, 210, 70) : ny < 0.55 ? (210, 75, 45) : ny < 0.78 ? (95, 72, 115) : (148, 158, 178)
                    }
                }
                let i = (py * size + px) * 4
                (rgba[i], rgba[i + 1], rgba[i + 2], rgba[i + 3]) = (c.0, c.1, c.2, 255)
            }
        }
        guard let provider = CGDataProvider(data: Data(rgba) as CFData),
              let img = CGImage(width: size, height: size, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: size * 4,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue),
                                provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent) else { return }
        write(img, URL(fileURLWithPath: path))
    }
}

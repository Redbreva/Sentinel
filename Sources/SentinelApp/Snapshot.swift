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
        97: "13_controls",
        103: "14_briefing",
        140: "02_secret_code",
        170: "04_hires_preview",
        190: "03_bbc_preview",
        230: "05_bbc_landscape",
        250: "06_hires_sights",
        330: "07_hires_lab",
        338: "08_bbc_lab",
        390: "09_hires_victory",
        470: "11_hires_vista",
        490: "10_bbc_vista",
        1500: "12_hires_game_over",
    ]

    static let script = """
    50 key f12
    95 key f6
    100 key f7
    106 key escape
    110 key c
    120 digit 0
    122 digit 0
    124 digit 4
    126 digit 2
    130 key tab
    150 key escape
    160 key f1
    180 key f12
    200 key space
    210 key space
    220 aim 12 4 top
    240 key f12
    260 key f3
    270 key 3
    332 key f12
    334 key 6
    342 key f12
    344 key escape
    360 win
    400 key escape
    410 key c
    420 digit 6
    422 digit 5
    424 digit 0
    426 digit 0
    430 key tab
    436 key enter
    444 key space
    450 key space
    456 aim 13 22 top
    480 key f12
    500 key f12
    505 key escape
    510 key c
    520 digit 4
    522 digit 3
    524 digit 2
    526 digit 1
    530 key tab
    536 key enter
    544 key space
    550 key u
    560 dt 10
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

    /// The app icon ("Sentinel --icon <file.png>"): the Sentinel on its tower, as the Hi-Res
    /// display draws it.
    static func writeIcon(to path: String) {
        let sky = moods[0].top
        let back = CGColor(srgbRed: CGFloat(sky.x), green: CGFloat(sky.y), blue: CGFloat(sky.z), alpha: 1)
        BBCIconMask.render(to: URL(fileURLWithPath: path), backgroundColor: back) { ctx, rect in
            guard let img = SceneRenderer.shared?.image(.icon(), width: 2048, height: 2048) else { return }
            ctx.interpolationQuality = .high
            ctx.draw(img, in: rect)
        }
    }
}

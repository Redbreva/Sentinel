// The two renderers: the BBC Mode 5 picture (160x200 wide pixels) and the Hi-Res view.
// Both show the landscape 1024x600 in shape, as the BBC's 25-row screen was, in the middle of
// the collection's standard 1024x768 screen. Everything is laid out in that screen's points.

import Foundation

public let logicalW = 320
public let logicalH = 200
public let frameW: Float = 1024
public let frameH: Float = 768
/// The landscape view, and the BBC picture: 1024x600, with 84 above and below.
public let viewH: Float = 600
public let viewTop: Float = 84
public let windowW: Float = 1024
public let windowH: Float = 832
/// One Mode 5 pixel on that screen.
let pixW: Float = 6.4, pixH: Float = 3

typealias Palette = (RGB, RGB, RGB, RGB)

private let blue = RGB(0, 0, 255), black = RGB(0, 0, 0), red = RGB(255, 0, 0), green = RGB(0, 255, 0)
private let yellow = RGB(255, 255, 0), cyan = RGB(0, 255, 255), white = RGB(255, 255, 255)

/// The BBC's colours by the number of enemies: always blue and black, then two more, which
/// also do for the lettering. (Colours 0, 1, 2 and 3: thesentinel.bbcelite.com, "Colours and palettes".)
let bbcPalettes: [Palette] = [
    (blue, black, white, green), (blue, black, yellow, red), (blue, black, cyan, yellow), (blue, black, red, cyan),
    (blue, black, white, red), (blue, black, yellow, cyan), (blue, black, cyan, red), (blue, black, red, yellow),
]

public final class SentinelRenderer {
    public var hiresMode = false
    public var scanlinesEnabled = true
    public var aimSensitivityPct = 100
    public var trainingMode = false
    public let fb = PixelBuffer(logicalW, logicalH)
    var rngState: UInt32 = 1986

    public init() {}

    /// The landscape last shown behind the title or the code screen.
    private var backdrop: LandscapeData?

    private func landscape(_ number: Int) -> LandscapeData {
        if let l = backdrop, l.landscapeNum == number { return l }
        let l = generateLandscape(number)
        backdrop = l
        return l
    }

    private func nextRand() -> Float {
        var x = rngState
        x ^= x << 13
        x ^= x >> 17
        x ^= x << 5
        rngState = x
        return Float(x) / Float(UInt32.max)
    }

    @discardableResult public func toggleRendererMode() -> Bool {
        hiresMode.toggle()
        return hiresMode
    }

    /// Hi-Res lettering: black, then the landscape's three inks.
    static func palette(_ idx: Int) -> Palette {
        let (a, b, c) = moods[idx % moods.count].inks
        return (black, a, b, c)
    }

    /// Classic lettering is in the two colours that are not blue or black.
    private static func inks(_ idx: Int) -> Palette {
        let (blue, _, c2, c3) = bbcPalettes[idx % bbcPalettes.count]
        return (blue, c2, c3, c2)
    }

    @inline(__always) static func c32(_ c: RGB) -> Color32 { Color32(c.r, c.g, c.b) }

    @inline(__always) static func mapPt(_ rect: FRect, _ hx: Float, _ hy: Float) -> Pos2 {
        let s = rect.width / frameW
        return Pos2(rect.left + hx * s, rect.top + hy * s)
    }

    static func drawHiresText(_ p: Painter, _ rect: FRect, _ text: String, _ x: Float, _ y: Float, _ col: RGB, _ size: Float, _ align: Align2) {
        if text.isEmpty { return }
        let s = rect.width / frameW
        p.text(mapPt(rect, x, y), align, text, size * s * 1.15, c32(col))
    }

    /// Where the player's eyes are and which way they look, and the picture they are drawn in.
    struct Camera {
        var x: Double, y: Double, z: Double
        var sinYaw: Double, cosYaw: Double, sinPitch: Double, cosPitch: Double
        /// Straight ahead on the screen, and the distance the screen is seen from.
        var cx: Double, cy: Double, focal: Double
        /// The part of the screen drawn in: left, top, right, bottom.
        var clip: (Double, Double, Double, Double)

        /// Across, up and away from the eyes.
        func seen(_ wx: Double, _ wy: Double, _ wz: Double) -> SIMD3<Double> {
            let dx = wx - x, dy = wy - y, dz = wz - z
            let rz = dx * sinYaw + dz * cosYaw
            return SIMD3(dx * cosYaw - dz * sinYaw, dy * cosPitch - rz * sinPitch, dy * sinPitch + rz * cosPitch)
        }

        /// A polygon on the screen, cut off just in front of the eyes and at the picture's edges.
        func polygon(_ pts: [SIMD3<Double>]) -> [(Float, Float)] {
            let near = 0.05
            var front: [SIMD3<Double>] = []
            front.reserveCapacity(pts.count + 1)
            for i in 0 ..< pts.count {
                let a = pts[i], b = pts[(i + 1) % pts.count]
                if a.z >= near { front.append(a) }
                if (a.z >= near) != (b.z >= near) { front.append(a + (b - a) * ((near - a.z) / (b.z - a.z))) }
            }
            var poly = front.map { SIMD2(cx + $0.x * focal / $0.z, cy - $0.y * focal / $0.z) }
            // Eight points outside, so the outline drawn along a cut edge is out of sight.
            func cut(_ axis: Int, _ limit: Double, _ sign: Double) {
                if poly.count < 3 { poly = []; return }
                if poly.allSatisfy({ ($0[axis] - limit) * sign >= 0 }) { return }
                var out: [SIMD2<Double>] = []
                for i in 0 ..< poly.count {
                    let a = poly[i], b = poly[(i + 1) % poly.count]
                    let da = (a[axis] - limit) * sign, db = (b[axis] - limit) * sign
                    if da >= 0 { out.append(a) }
                    if (da >= 0) != (db >= 0) { out.append(a + (b - a) * (da / (da - db))) }
                }
                poly = out
            }
            cut(0, clip.0 - 8, 1); cut(0, clip.2 + 8, -1); cut(1, clip.1 - 8, 1); cut(1, clip.3 + 8, -1)
            return poly.count < 3 ? [] : poly.map { (Float($0.x), Float($0.y)) }
        }
    }

    private func presentBBC(_ p: Painter, _ rect: FRect) {
        let s = rect.width / frameW
        p.bbcImage(FRect.fromMinSize(Self.mapPt(rect, 0, viewTop), frameW * s, viewH * s), fb, scanlines: scanlinesEnabled)
    }

    /// A point of the BBC picture's 1024x600 in its own pixels.
    @inline(__always) private static func pix(_ p: (Float, Float)) -> (Int, Int) {
        (asI32((p.0 / pixW).rounded(.down)), asI32((p.1 / pixH).rounded(.down)))
    }

    private func drawPoly(_ p: Painter, _ rect: FRect, _ pts: [(Float, Float)], _ fillC: RGB, _ outline: RGB, _ strokeW: Float) {
        if hiresMode {
            let s = rect.width / frameW
            p.path(pts.map { Self.mapPt(rect, $0.0, $0.1) }, fill: Self.c32(fillC), strokeWidth: fmaxF(strokeW * s, 0.8), stroke: Self.c32(outline))
        } else {
            fb.drawPolygonFilled(pts.map(Self.pix), fillC, outline)
        }
    }

    // MARK: - 1. The landscape and the HUD

    public func renderGameplay(_ p: Painter, _ rect: FRect, _ sim: SentinelGameplay, paused: Bool) {
        render3DScene(p, rect, sim)
        renderHUD(p, rect, sim, paused)
        if !hiresMode { presentBBC(p, rect) }
    }

    /// The BBC's top character row, the energy icons and scanner, above its 24 rows of landscape.
    private static let bbcHudRows = 8

    /// The view from the player's eyes.
    func playerCamera(_ sim: SentinelGameplay) -> Camera {
        let top = Double(hiresMode ? viewTop : Float(Self.bbcHudRows) * pixH)
        let bottom = Double(hiresMode ? viewTop + viewH : viewH)
        let pitch = toRadians(sim.cameraPitch)
        return Camera(x: Double(sim.playerTx) + 0.5, y: sim.playerEyeAltitude(), z: Double(sim.playerTz) + 0.5,
                      sinYaw: sinAngle(sim.cameraYaw), cosYaw: cosAngle(sim.cameraYaw), sinPitch: sin(pitch), cosPitch: cos(pitch),
                      cx: Double(frameW) / 2, cy: (top + bottom) / 2, focal: Double(frameW) / 2 / View.halfWidth,
                      clip: (0, top, Double(frameW), bottom))
    }

    private func render3DScene(_ p: Painter, _ rect: FRect, _ sim: SentinelGameplay) {
        let cam = playerCamera(sim)
        let aimed = sim.sightsVisible ? sim.lastGazeHit : nil
        if hiresMode {
            var scene = Scene3D(cam, land: sim.landscape, mood: sim.landscape.paletteIndex, figures: sim.objects.map {
                var f = Scene3D.Figure($0)
                f.shadowOnly = $0.objId == sim.playerRobotId
                return f
            })
            if let a = aimed, a.hitValid { scene.aim = .init(tx: a.tx, tz: a.tz, clear: a.surfaceVisible) }
            p.scene(rect, scene)
        } else {
            bbcSky()
            drawLand(sim.landscape, sim.objects.filter { $0.objId != sim.playerRobotId }, cam, aimed: aimed)
        }
        if sim.sightsVisible { drawSights(p, rect, sim, cam, hiresMode ? RGB(255, 255, 255) : bbcPalettes[sim.landscape.paletteIndex].2) }
    }

    /// Blue and black lines by turns.
    private func bbcSky() {
        for y in 0 ..< logicalH { fb.fillRect(0, y, logicalW / 2, 1, y & 1 == 0 ? black : blue) }
    }

    /// The BBC's land and everything on it, farthest first.
    private func drawLand(_ land: LandscapeData, _ objects: [WorldObject], _ cam: Camera, aimed: GazeHit?, preview: Bool = false) {
        // Looking steeply down, the tiles just behind the player are in sight as well.
        var queue: [(Double, TileInfo)] = []
        for tz in 0 ..< gridTiles {
            for tx in 0 ..< gridTiles {
                let dx = (Double(tx) + 0.5) - cam.x, dz = (Double(tz) + 0.5) - cam.z
                if dx * cam.sinYaw + dz * cam.cosYaw < -3.0 { continue }
                queue.append((dx * dx + dz * dz, land.tiles[tz][tx]))
            }
        }
        queue = queue.stableSorted { $0.0 > $1.0 }
        let standing = Dictionary(grouping: objects) { $0.tz * gridTiles + $0.tx }

        for (_, tile) in queue {
            let isAimed = aimed.map { $0.hitValid && $0.tx == tile.tx && $0.tz == tile.tz } ?? false
            bbcTile(tile, cam, bbcPalettes[land.paletteIndex], outlined: isAimed && aimed!.surfaceVisible)
            for o in (standing[tile.tz * gridTiles + tile.tx] ?? []).stableSorted(by: { $0.baseAltitude < $1.baseAltitude }) {
                drawWorldObject(o, cam, land.paletteIndex, scale: preview && o.objType != .pedestal ? 2 : 1)
            }
        }
    }

    /// The tile's corners as the player faces it: front left, front right, back right, back left.
    /// As on the BBC, the direction is taken to the nearest quarter turn.
    private static func cornersFaced(_ quarter: Int) -> [(Int, Int)] {
        let round = [(0, 0), (1, 0), (1, 1), (0, 1)]
        return (0 ..< 4).map { round[($0 + 4 - quarter) & 3] }
    }

    /// The BBC's tiles (tileShapeColour): flat ones chequered blue and colour 3, slopes black
    /// towards and away from the player and colour 2 across, with blue edges. A tile that is
    /// neither is two triangles, split at its odd corner.
    private func bbcTile(_ tile: TileInfo, _ cam: Camera, _ pal: Palette, outlined: Bool) {
        let (blue, black, c2, c3) = pal
        let quarter = cam.sinYaw.magnitude > cam.cosYaw.magnitude ? (cam.sinYaw > 0 ? 1 : 3) : (cam.cosYaw > 0 ? 0 : 2)
        let heights = [[tile.c00, tile.c10], [tile.c01, tile.c11]]
        let at = Self.cornersFaced(quarter)
        let h = at.map { heights[$0.1][$0.0] }
        let seen = at.enumerated().map { cam.seen(Double(tile.tx + $1.0), Double(h[$0]), Double(tile.tz + $1.1)) }
        let (s, v, u, t) = (h[0], h[1], h[2], h[3])

        func face(_ corners: [Int], _ fill: RGB, _ edge: RGB) {
            let pts = cam.polygon(corners.map { seen[$0] })
            if !pts.isEmpty { fb.drawPolygonFilled(pts.map(Self.pix), fill, edge) }
        }
        if tile.isFlat {
            let c = (tile.tx + tile.tz) & 1 == 0 ? c3 : blue
            face([0, 1, 2, 3], c, c)
        } else if s == v, u == t {
            face([0, 1, 2, 3], black, blue)
        } else if s == t, u == v {
            face([0, 1, 2, 3], c2, blue)
        } else if s == u && (s == v || s == t) {
            // The front right or back left corner is the odd one out.
            face([0, 1, 3], v == s ? black : c2, blue)
            face([1, 2, 3], v == s ? c2 : black, blue)
        } else if v == t && (v == s || v == u) {
            // The front left or back right.
            face([0, 1, 2], v == s ? black : c2, blue)
            face([0, 2, 3], v == s ? c2 : black, blue)
        } else {
            let c = s == t || u == v ? c2 : black
            face([0, 1, 2], c, blue)
            face([0, 2, 3], c, blue)
        }
        if outlined {
            let pts = cam.polygon(seen)
            if !pts.isEmpty { fb.drawPolygonOutline(pts.map(Self.pix), c2) }
        }
    }

    private func drawWorldObject(_ obj: WorldObject, _ cam: Camera, _ palette: Int, scale: Double = 1) {
        let bp = bbcBlueprint(obj.objType)
        let cxObj = Double(obj.tx) + 0.5, czObj = Double(obj.tz) + 0.5
        let seen = bp.worldVertices(cxObj, obj.baseAltitude, czObj, obj.yaw).map {
            cam.seen(cxObj + ($0.0 - cxObj) * scale, obj.baseAltitude + ($0.1 - obj.baseAltitude) * scale, czObj + ($0.2 - czObj) * scale)
        }
        let bbc = bbcPalettes[palette % bbcPalettes.count]
        var polyList: [(Double, [(Float, Float)], RGB)] = []
        for poly in bp.polygons {
            let corners = poly.vertexIndices.map { seen[$0] }
            let pts = cam.polygon(corners)
            if pts.isEmpty || Self.turnedAway(pts) { continue }
            let avgDepth = corners.reduce(0.0) { $0 + $1.z } / Double(corners.count)
            polyList.append((avgDepth, pts, [bbc.0, bbc.1, bbc.2, bbc.3][Int(poly.colourRole)]))
        }
        polyList = polyList.stableSorted { $0.0 > $1.0 }
        for (_, pts, fill) in polyList {
            if obj.ditherProgress > 0.0 && nextRand() < Float(obj.ditherProgress) * 0.55 { continue }
            fb.drawPolygonFilled(pts.map(Self.pix), fill, fill)
        }
    }

    /// Whether a side's back is towards the camera: its corners run clockwise seen from outside.
    private static func turnedAway(_ pts: [(Float, Float)]) -> Bool {
        var area: Float = 0
        for i in 0 ..< pts.count {
            let a = pts[i], b = pts[(i + 1) % pts.count]
            area += a.0 * b.1 - b.0 * a.1
        }
        return area <= 0
    }

    private func drawSights(_ p: Painter, _ rect: FRect, _ sim: SentinelGameplay, _ cam: Camera, _ col: RGB) {
        let sx = Float(cam.cx + sim.sightsX * View.gainX * cam.focal)
        let sy = Float(cam.cy - sim.sightsY * View.gainY * cam.focal)
        if hiresMode {
            let s = rect.width / frameW
            let arm: Float = 16, gap: Float = 5
            let w = fmaxF(2.0 * s, 1.0)
            let c = Self.c32(col)
            p.lineSegment(Self.mapPt(rect, sx - arm, sy), Self.mapPt(rect, sx - gap, sy), w, c)
            p.lineSegment(Self.mapPt(rect, sx + gap, sy), Self.mapPt(rect, sx + arm, sy), w, c)
            p.lineSegment(Self.mapPt(rect, sx, sy - arm), Self.mapPt(rect, sx, sy - gap), w, c)
            p.lineSegment(Self.mapPt(rect, sx, sy + gap), Self.mapPt(rect, sx, sy + arm), w, c)
        } else {
            let (ix, iy) = Self.pix((sx, sy))
            fb.drawLine(ix - 3, iy, ix - 1, iy, col)
            fb.drawLine(ix + 1, iy, ix + 3, iy, col)
            fb.drawLine(ix, iy - 6, ix, iy - 2, col)
            fb.drawLine(ix, iy + 2, ix, iy + 6, col)
        }
    }

    private func renderHUD(_ p: Painter, _ rect: FRect, _ sim: SentinelGameplay, _ paused: Bool) {
        let index = sim.landscape.paletteIndex
        let pal = hiresMode ? Self.palette(index) : Self.inks(index)
        if hiresMode { hiresHUD(p, rect, sim, pal) } else { bbcHUD(sim, pal) }
        if paused { drawPauseOverlay(p, rect, pal) }
    }

    /// The message line: what just happened, and a reminder in training mode.
    private func banner(_ sim: SentinelGameplay) -> String {
        guard sim.trainingMode else { return sim.statusMessage }
        if sim.statusMessage.isEmpty {
            return hiresMode ? "TRAINING MODE — +5 LIVES & 10% DRAIN (HIGH SCORES DO NOT COUNT)" : "TRAINING MODE (10% DRAIN / NO SAVE)"
        }
        return sim.statusMessage.uppercased().contains("TRAINING MODE") ? sim.statusMessage : "TRAINING MODE: \(sim.statusMessage)"
    }

    /// 0 to 3 are the BBC's colours.
    private static let bbcIcons: [String: [String]] = [
        "golden_robot": [".33.", "....", "3333", "3..3", ".33.", ".33."],
        "robot": [".33.", "....", "0000", "0..0", ".00.", ".00."],
        "boulder": [".....", ".222.", "22.22", "2...2", "2...2", "....."],
        "tree": ["..3..", "..3..", ".232.", ".232.", "32323", "..2.."],
    ]

    /// The energy as the BBC counts it out: golden robots, robots, boulders and trees.
    private static func iconRow(_ sim: SentinelGameplay) -> [String] {
        let (golden, robots, boulders, trees) = sim.energyIcons()
        return [("golden_robot", golden), ("robot", robots), ("boulder", boulders), ("tree", trees)]
            .flatMap { Array(repeating: $0.0, count: max($0.1, 0)) }
    }

    /// The BBC's top row, with the numbers between its icons and scanner, and the message line.
    private func bbcHUD(_ sim: SentinelGameplay, _ pal: Palette) {
        let (_, col1, col2, col3) = pal
        fb.fillRect(0, 0, logicalW / 2, Self.bbcHudRows, RGB(0, 0, 0))
        for (i, kind) in Self.iconRow(sim).prefix(6).enumerated() {
            fb.drawShape(Self.bbcIcons[kind]!, 2 + i * 6, 1, bbcPalettes[sim.landscape.paletteIndex])
        }

        let scanX = 134, scanW = 25, scanH = 7
        fb.drawRectOutline(scanX, 0, scanW, scanH, sim.exposureLevel < 2 ? col1 : col3)
        if sim.exposureLevel > 0 {
            let density: Float = sim.exposureLevel == 1 ? 0.38 : 0.65
            for py in (sim.exposureLevel == 1 ? 3 : 1) ..< scanH - 1 {
                for px in scanX + 1 ..< scanX + scanW - 1 where nextRand() < density {
                    fb.setAt(px, py, nextRand() < 0.6 ? col1 : col3)
                }
            }
        }

        let base = "L:\(sim.landscape.landscapeStr) E:\(zeroPad(sim.playerEnergy, 2)) A:\(asI32(sim.playerStandingAltitude()))"
        fb.drawText(sim.trainingMode ? base + " TRAIN" : base, logicalW / 2 + 8, 0, col1, 1, true)

        let text = banner(sim)
        if !text.isEmpty {
            fb.fillRect(0, logicalH - 11, logicalW / 2, 11, RGB(0, 0, 0))
            fb.drawText(String(text.prefix(44)), logicalW / 2, logicalH - 9, col1, 1, true)
        }
    }

    /// The band above the view holds the energy, the numbers and the scanner; the one below, messages.
    private func hiresHUD(_ p: Painter, _ rect: FRect, _ sim: SentinelGameplay, _ pal: Palette) {
        let (_, col1, _, col3) = pal
        let s = rect.width / frameW
        func box(_ x: Float, _ y: Float, _ w: Float, _ h: Float) -> FRect { FRect.fromMinSize(Self.mapPt(rect, x, y), w * s, h * s) }
        let foot = viewTop + viewH
        p.rectFilled(box(0, 0, frameW, viewTop), 0, .black)
        p.rectFilled(box(0, foot, frameW, frameH - foot), 0, .black)

        for (i, kind) in Self.iconRow(sim).prefix(9).enumerated() { drawEnergyIcon(p, rect, kind, 16 + Float(i) * 30, 22) }

        let scan = box(898, 26, 110, 32)
        p.rectFilled(scan, 0, Color32(10, 10, 16))
        p.rectStroke(scan, 0, fmaxF(2.0 * s, 1.0), Self.c32(sim.exposureLevel < 2 ? col1 : RGB(255, 65, 55)))
        if sim.exposureLevel > 0 {
            let density: Float = sim.exposureLevel == 1 ? 0.38 : 0.65
            var py: Float = sim.exposureLevel == 1 ? 42 : 28
            while py < 56 {
                var px: Float = 900
                while px < 1006 {
                    if nextRand() < density { p.rectFilled(box(px, py, 2, 2), 0, Self.c32(nextRand() < 0.6 ? col1 : col3)) }
                    px += 2
                }
                py += 2
            }
        }
        let (lbl, lcol): (String, RGB) = sim.exposureLevel == 0 ? ("SAFE", RGB(140, 210, 155))
            : sim.exposureLevel == 1 ? ("EXPOSED", RGB(255, 215, 70)) : ("DRAIN!", RGB(255, 85, 75))
        Self.drawHiresText(p, rect, lbl, 888, 34, lcol, 13, .rightTop)

        let tag = sim.trainingMode ? "   TRAINING" : ""
        let txt = "LANDSCAPE \(sim.landscape.landscapeStr)   ENERGY \(zeroPad(sim.playerEnergy, 2))   HEIGHT \(asI32(sim.playerStandingAltitude()))   AIM \(aimSensitivityPct)%\(tag)"
        Self.drawHiresText(p, rect, txt, 550, 33, col1, 14, .centerTop)
        Self.drawHiresText(p, rect, String(banner(sim).prefix(70)), frameW / 2, foot + 32, col1, 16, .centerTop)
    }

    private func drawEnergyIcon(_ p: Painter, _ rect: FRect, _ kind: String, _ x: Float, _ y: Float) {
        let s: Float = 4, sc = rect.width / frameW
        func shape(_ pts: [(Float, Float)], _ c: RGB) { drawPoly(p, rect, pts.map { (x + $0.0 * s, y + $0.1 * s) }, c, c, 0.5) }
        func block(_ bx: Float, _ by: Float, _ bw: Float, _ bh: Float, _ c: RGB) {
            p.rectFilled(FRect.fromMinSize(Self.mapPt(rect, x + bx * s, y + by * s), bw * s * sc, bh * s * sc), 0, Self.c32(c))
        }
        /// The robot's long face: brow, drooping eyes, nose and mouth.
        func head(_ metal: RGB, _ bright: RGB) {
            shape([(0.3, 0.6), (5.7, 0.6), (5.5, 4), (6, 10), (0, 10), (0.5, 4)], metal)
            block(0, 0.4, 6, 1.9, bright)
            for side: Float in [-1, 1] { shape([(3 + side * 0.8, 3.1), (3 + side * 0.8, 5.0), (3 + side * 2.4, 5.6)], RGB(255, 60, 30)) }
            block(2.6, 2.2, 0.8, 3.9, bright)
            shape([(1.5, 7.2), (4.5, 7.2), (5.2, 8.5), (0.8, 8.5)], RGB(30, 30, 36))
        }
        switch kind {
        case "golden_robot": head(RGB(250, 208, 68), RGB(255, 236, 150))
        case "robot": head(RGB(160, 166, 178), RGB(214, 220, 230))
        case "boulder":
            shape([(1.2, 4), (4.8, 4), (6, 6.4), (5, 10), (1, 10), (0, 6.6)], RGB(140, 120, 104))
            shape([(1.2, 4), (4.8, 4), (3.9, 6), (1.7, 6)], RGB(206, 186, 164))
            shape([(4.8, 4), (6, 6.4), (5, 10), (3.9, 6)], RGB(176, 154, 134))
        default:
            shape([(3, 1), (6, 7), (0, 7)], RGB(56, 178, 68))
            block(2, 7, 2, 3, RGB(124, 78, 40))
        }
    }

    private func drawPauseOverlay(_ p: Painter, _ rect: FRect, _ pal: Palette) {
        let (_, col1, _, col3) = pal
        if hiresMode {
            let s = rect.width / frameW
            let pr = FRect.fromMinSize(Self.mapPt(rect, (frameW - 340.0) * 0.5, (frameH - 90.0) * 0.5), 340.0 * s, 90.0 * s)
            p.rectFilled(pr, 0, .black)
            p.rectStroke(pr, 0, 2.0 * s, Self.c32(col1))
            Self.drawHiresText(p, rect, "GAME PAUSED", frameW * 0.5, (frameH - 90.0) * 0.5 + 20.0, col1, 20.0, .centerTop)
            Self.drawHiresText(p, rect, "PRESS P OR SPACE TO RESUME", frameW * 0.5, (frameH - 90.0) * 0.5 + 52.0, col3, 14.0, .centerTop)
        } else {
            let y = (logicalH - 36) / 2
            fb.fillRect(45, y, 70, 36, RGB(0, 0, 0))
            fb.drawRectOutline(45, y, 70, 36, col1)
            fb.drawText("GAME PAUSED", logicalW / 2, y + 8, col1, 1, true)
            fb.drawText("PRESS P TO RESUME", logicalW / 2, y + 22, col3, 1, true)
        }
    }

    // MARK: - 2. Title, preview, secret code, outcome and the lab

    /// The land seen from a point circling the tower at that heading, with someone on top
    /// facing the player. The tower's foot falls 184 points below cy when 7 tiles away.
    private func towerScene(_ p: Painter, _ rect: FRect, _ land: LandscapeData, _ who: ObjectType, from yaw: Double,
                            distance: Double, height: Double, cy: Double) {
        let (tx, tz) = land.sentinelTile
        let foot = Double(land.corners[tz][tx])
        let cam = Camera(x: Double(tx) + 0.5 - distance * sinAngle(yaw), y: foot + height, z: Double(tz) + 0.5 - distance * cosAngle(yaw),
                         sinYaw: sinAngle(yaw), cosYaw: cosAngle(yaw), sinPitch: 0, cosPitch: 1,
                         cx: Double(frameW) / 2, cy: cy, focal: 1290, clip: (0, 0, Double(frameW), Double(frameH)))
        let others = land.initialObjects.filter { ![.sentinel, .robot].contains($0.objType) }
        let top = WorldObject(0, who, tx, tz, foot + pedestalHeight, yaw + 128)
        p.scene(rect, Scene3D(cam, land: land, mood: land.paletteIndex, figures: (others + [top]).map { Scene3D.Figure($0) }))
    }

    /// The whole land from the BBC's viewpoint: 62 tiles in front, 33 up, its pitch angle -22.
    private func overviewCamera() -> Camera {
        let pitch = (-22.0 + View.middlePitch) / 128.0 * Double.pi
        return Camera(x: 15.5, y: 33, z: -61.5, sinYaw: 0, cosYaw: 1, sinPitch: sin(pitch), cosPitch: cos(pitch),
                      cx: Double(frameW) / 2, cy: hiresMode ? 384 : 300, focal: Double(frameW) / 2 / View.halfWidth,
                      clip: (0, 0, Double(frameW), Double(hiresMode ? frameH : viewH)))
    }

    /// The land with its enemies, twice their size, facing the player.
    private func overview(_ p: Painter, _ rect: FRect, _ land: LandscapeData) {
        let onShow = land.initialObjects.filter { [.sentinel, .sentry, .pedestal].contains($0.objType) }.map {
            var o = $0
            o.yaw = 128
            return o
        }
        if hiresMode {
            var scene = Scene3D(overviewCamera(), land: land, mood: land.paletteIndex,
                                figures: onShow.map { Scene3D.Figure($0, scale: $0.objType == .pedestal ? 1 : 2) })
            scene.haze = 0.0012
            scene.dip = 0.33
            scene.focus = 0
            p.scene(rect, scene)
        } else {
            drawLand(land, onShow, overviewCamera(), aimed: nil, preview: true)
        }
    }

    /// Darkens a band across the screen, for lettering to stand on, fading out over 24 points
    /// at an edge that is not the screen's own.
    private static func shade(_ p: Painter, _ rect: FRect, _ top: Float, _ bottom: Float, _ alpha: Float = 150) {
        let s = rect.width / frameW
        func band(_ a: Float, _ b: Float, _ strength: Float) {
            p.rectFilled(FRect.fromMinSize(mapPt(rect, 0, a), frameW * s, (b - a) * s), 0, Color32(0, 0, 0, UInt8(alpha * strength)))
        }
        let steps = 12
        for i in 0 ..< steps {
            let t = (Float(i) + 0.5) / Float(steps), at = Float(i) * 2
            if top > 0 { band(top - 24 + at, top - 22 + at, t * t * (3 - 2 * t)) }
            if bottom < frameH { band(bottom + 22 - at, bottom + 24 - at, t * t * (3 - 2 * t)) }
        }
        band(top, bottom, 1)
    }

    public func renderTitleScreen(_ p: Painter, _ rect: FRect, selectedLandscape: Int, secretCode: String, turntableYaw: Double,
                                  highLandscape: Int, conqueredCount: Int, controllerName: String) {
        let hires = hiresMode
        let (_, col1, col2, col3) = Self.palette(hires ? landscape(remEuclid(selectedLandscape, 10000)).paletteIndex : 0)
        let land = zeroPad(selectedLandscape, 4)
        if hires {
            // Swinging round the Sentinel on the landscape chosen. It keeps its eyes on the player.
            towerScene(p, rect, landscape(remEuclid(selectedLandscape, 10000)), .sentinel, from: 26 + 34 * sinAngle(turntableYaw), distance: 7, height: 1.15, cy: 330)
            Self.shade(p, rect, 0, 128)
            Self.shade(p, rect, 552, frameH)
            Self.drawHiresText(p, rect, "ACORNSOFT / FIREBIRD (1986)", frameW * 0.5, 22.0, col2, 16.0, .centerTop)
            Self.drawHiresText(p, rect, "T H E   S E N T I N E L", frameW * 0.5, 50.0, col1, 36.0, .centerTop)
            Self.drawHiresText(p, rect, "BY GEOFF CRAMMOND — BBC MICRO MODEL B EDITION", frameW * 0.5, 98.0, col3, 15.0, .centerTop)
            let modeTag = trainingMode ? "   |   TRAINING MODE ON (F11)" : ""
            Self.drawHiresText(p, rect, "CURRENT LANDSCAPE: \(land)   SECRET CODE: \(secretCode)\(modeTag)", frameW * 0.5, frameH - 210.0, col1, 18.0, .centerTop)
            Self.drawHiresText(p, rect, "HIGHEST LANDSCAPE: \(zeroPad(highLandscape, 4))   CONQUERED: \(conqueredCount)   AIM SENSITIVITY: \(aimSensitivityPct)% (-/+)",
                               frameW * 0.5, frameH - 176.0, col2, 15.0, .centerTop)
            let lines = [
                "SPACE / RETURN : LAUNCH LANDSCAPE      F2 / C : ENTER LANDSCAPE & SECRET CODE",
                "S/D/L/, : PAN & AIM   -/+ : AIM SENS   SHIFT : FINE AIM   A : ABSORB   T/B/R : CREATE",
                "Q : TRANSFER   H : HYPERSPACE   U : U-TURN   F3 : EXP LAB   PAD: \(controllerName)",
            ]
            for (i, line) in lines.enumerated() {
                Self.drawHiresText(p, rect, line, frameW * 0.5, frameH - 126.0 + Float(i) * 28.0, RGB(235, 235, 235), 14.0, .centerTop)
            }
        } else {
            let cam = Camera(x: 0.5, y: 1.6, z: -5.2, sinYaw: 0, cosYaw: 1, sinPitch: -0.05, cosPitch: 0.9987,
                             cx: 880, cy: 170, focal: 950, clip: (0, 0, Double(frameW), Double(viewH)))
            fb.fill(blue)
            drawWorldObject(WorldObject(1, .pedestal, 0, 0, 0.0, 128), cam, 7)
            drawWorldObject(WorldObject(2, .sentinel, 0, 0, pedestalHeight, 128 + 16 * sinAngle(turntableYaw)), cam, 7)
            fb.drawText("ACORNSOFT / FIREBIRD 1986", 12, 6, yellow, 1, false)
            for (i, word) in ["THE", "SENTINEL"].enumerated() {
                let y = 24 + i * 38
                for d in [4, 3, 2, 1] { fb.drawText(word, 12 + d, y + d, d == 4 ? black : red, 4, false) }
                fb.drawText(word, 12, y, yellow, 4, false)
            }
            fb.drawText("BY GEOFF CRAMMOND", 12, 104, yellow, 1, false)
            fb.fillRect(0, 124, logicalW / 2, logicalH - 124, black)
            let top = trainingMode ? "TRAINING MODE  LANDSCAPE \(land)  \(secretCode)" : "LANDSCAPE \(land)   CODE \(secretCode)"
            fb.drawText(top, logicalW / 2, 131, yellow, 1, true)
            fb.drawText("BEST:\(zeroPad(highLandscape, 4))  AIM:\(aimSensitivityPct)%  PAD:\(String(controllerName.prefix(12)))", logicalW / 2, 143, red, 1, true)
            fb.drawText("SPACE:START   F2/C:CODE   -/+:AIM SPEED", logicalW / 2, 160, yellow, 1, true)
            fb.drawText("S/D/L/,:PAN   A:ABSORB   T/B/R:MAKE", logicalW / 2, 172, yellow, 1, true)
            fb.drawText("Q:TRANSFER   H:HYPERSPACE   U:TURN", logicalW / 2, 184, yellow, 1, true)
            presentBBC(p, rect)
        }
    }

    public func renderPreviewScreen(_ p: Painter, _ rect: FRect, _ sim: SentinelGameplay) {
        let hires = hiresMode
        let (_, col1, col2, col3) = hires ? Self.palette(sim.landscape.paletteIndex) : Self.inks(sim.landscape.paletteIndex)
        if !hires {
            fb.fill(black)
            var stars = SeedLFSR(sim.landscape.landscapeNum)
            for _ in 0 ..< 120 {
                let x = stars.next() * 4 + stars.next() & 3, y = stars.next() * 3 + stars.next() & 3
                fb.setAt(x * 5 / 32, y / 3, col1)
            }
        }
        overview(p, rect, sim.landscape)

        let enemies = sim.landscape.enemyCount > 1 ? "THE SENTINEL + \(sim.landscape.enemyCount - 1) SENTR\(sim.landscape.enemyCount == 2 ? "Y" : "IES")" : "THE SENTINEL ONLY (NO SENTRIES)"
        if hires {
            Self.shade(p, rect, 0, 104)
            Self.shade(p, rect, frameH - 66, frameH)
            Self.drawHiresText(p, rect, "LANDSCAPE \(sim.landscape.landscapeStr)", frameW * 0.5, 28.0, col1, 28.0, .centerTop)
            Self.drawHiresText(p, rect, "SECRET CODE: \(sim.landscape.secretCode)   |   \(enemies)", frameW * 0.5, 68.0, col2, 16.0, .centerTop)
            Self.drawHiresText(p, rect, "PRESS SPACE OR RETURN TO ENTER LANDSCAPE", frameW * 0.5, frameH - 46.0, col1, 18.0, .centerTop)
        } else {
            fb.drawText("LANDSCAPE \(sim.landscape.landscapeStr)", logicalW / 2, 4, col1, 2, true)
            fb.drawText("SECRET CODE \(sim.landscape.secretCode)", logicalW / 2, 23, col2, 1, true)
            fb.drawText(String(enemies.prefix(44)), logicalW / 2, 33, col3, 1, true)
            fb.drawText("PRESS SPACE TO ENTER LANDSCAPE", logicalW / 2, logicalH - 11, col1, 1, true)
            presentBBC(p, rect)
        }
    }

    public func renderSecretCodeScreen(_ p: Painter, _ rect: FRect, landscapeInput: String, codeInput: String, editingField: Int,
                                       errorMsg: String, hintCode: String) {
        let hires = hiresMode
        let typed = landscape(remEuclid(Int(landscapeInput) ?? 0, 10000))
        let (_, col1, col2, col3) = hires ? Self.palette(typed.paletteIndex) : Self.inks(7)
        if hires {
            overview(p, rect, typed)
            Self.shade(p, rect, 0, frameH, 165)
        } else {
            fb.fill(RGB(0, 0, 0))
        }

        let landPadded = padRight(landscapeInput, 4, "_")
        let codePadded = padRight(codeInput, 8, "_")
        let zfill = landscapeInput.utf8.count >= 4 ? landscapeInput : padLeft(landscapeInput, 4, "0")
        let cLand = editingField == 0 ? col1 : col2
        let cCode = editingField == 1 ? col1 : col2

        if hires {
            Self.drawHiresText(p, rect, "LANDSCAPE ACCESS & SECRET CODE", frameW * 0.5, 70.0, col1, 28.0, .centerTop)
            Self.drawHiresText(p, rect, "LANDSCAPE NUMBER (0000-9999):   [ \(landPadded) ]", frameW * 0.5, 180.0, cLand, 22.0, .centerTop)
            Self.drawHiresText(p, rect, "8-DIGIT BCD SECRET CODE:        [ \(codePadded) ]", frameW * 0.5, 240.0, cCode, 22.0, .centerTop)
            Self.drawHiresText(p, rect, "VALID CODE FOR LANDSCAPE \(zfill): \(hintCode)  (PRESS TAB TO AUTO-FILL)", frameW * 0.5, 330.0, col3, 15.0, .centerTop)
            if !errorMsg.isEmpty {
                Self.drawHiresText(p, rect, errorMsg, frameW * 0.5, 390.0, RGB(255, 80, 80), 18.0, .centerTop)
            }
            Self.drawHiresText(p, rect, "TYPE DIGITS 0-9   |   RETURN : CONFIRM   |   ESC : BACK TO TITLE", frameW * 0.5, frameH - 80.0, col2, 15.0, .centerTop)
        } else {
            fb.drawText("SECRET CODE ENTRY", logicalW / 2, 16, col1, 2, true)
            fb.drawText("LANDSCAPE (0000-9999): [\(landPadded)]", logicalW / 2, 54, cLand, 1, true)
            fb.drawText("SECRET CODE (8 DIGITS): [\(codePadded)]", logicalW / 2, 74, cCode, 1, true)
            fb.drawText("CODE FOR \(zfill): \(hintCode)", logicalW / 2, 104, col3, 1, true)
            fb.drawText("PRESS TAB TO AUTO-FILL CODE", logicalW / 2, 118, col2, 1, true)
            if !errorMsg.isEmpty { fb.drawText(String(errorMsg.prefix(44)), logicalW / 2, 146, col3, 1, true) }
            fb.drawText("0-9:TYPE  RET:ACCEPT  ESC:BACK", logicalW / 2, logicalH - 20, col1, 1, true)
            presentBBC(p, rect)
        }
    }

    public func renderVictoryOrGameOver(_ p: Painter, _ rect: FRect, _ sim: SentinelGameplay) {
        let hires = hiresMode
        let (_, col1, col2, col3) = hires ? Self.palette(sim.landscape.paletteIndex) : Self.inks(sim.landscape.paletteIndex)
        if hires {
            // The robot in the Sentinel's place, or the Sentinel close to.
            if sim.levelWon {
                towerScene(p, rect, sim.landscape, .robot, from: 26, distance: 7, height: 1.15, cy: 200)
            } else {
                towerScene(p, rect, sim.landscape, .sentinel, from: 26, distance: 3.4, height: 1.2, cy: 425)
            }
            Self.shade(p, rect, sim.levelWon ? 416 : 486, frameH, 170)
        } else {
            fb.fill(RGB(0, 0, 0))
        }

        if sim.levelWon {
            let next = zeroPad(sim.nextLandscapeNum, 4)
            if hires {
                Self.drawHiresText(p, rect, "LANDSCAPE \(sim.landscape.landscapeStr) CONQUERED!", frameW * 0.5, 434.0, col1, 32.0, .centerTop)
                Self.drawHiresText(p, rect, "REMAINING ENERGY BONUS: +\(sim.playerEnergy) LANDSCAPES", frameW * 0.5, 488.0, col2, 20.0, .centerTop)
                Self.drawHiresText(p, rect, "NEXT LANDSCAPE: \(next)", frameW * 0.5, 526.0, col3, 26.0, .centerTop)
                Self.drawHiresText(p, rect, "SECRET CODE: \(sim.nextSecretCode)", frameW * 0.5, 568.0, col1, 30.0, .centerTop)
                if sim.usedTrainingOnLevel || sim.trainingMode {
                    Self.drawHiresText(p, rect, "TRAINING MODE — HIGH SCORE NOT RECORDED", frameW * 0.5, 622.0, col3, 18.0, .centerTop)
                }
                Self.drawHiresText(p, rect, "PRESS SPACE OR RETURN TO ADVANCE TO NEXT LANDSCAPE", frameW * 0.5, frameH - 80.0, col2, 16.0, .centerTop)
            } else {
                fb.drawText("LANDSCAPE \(sim.landscape.landscapeStr) WON!", logicalW / 2, 24, col1, 2, true)
                fb.drawText("ENERGY SKIP: +\(sim.playerEnergy) LEVELS", logicalW / 2, 56, col2, 1, true)
                fb.drawText("NEXT: \(next)", logicalW / 2, 78, col3, 2, true)
                fb.drawText("SECRET CODE:", logicalW / 2, 112, col2, 1, true)
                fb.drawText(sim.nextSecretCode, logicalW / 2, 126, col1, 2, true)
                if sim.usedTrainingOnLevel || sim.trainingMode {
                    fb.drawText("TRAINING MODE - NO HIGH SCORE", logicalW / 2, 156, col3, 1, true)
                }
                fb.drawText("PRESS SPACE FOR NEXT LEVEL", logicalW / 2, logicalH - 22, col1, 1, true)
            }
        } else if hires {
            Self.drawHiresText(p, rect, "Y O U   H A V E   B E E N   A B S O R B E D", frameW * 0.5, 508.0, col3, 28.0, .centerTop)
            Self.drawHiresText(p, rect, sim.gameOverReason, frameW * 0.5, 566.0, col1, 18.0, .centerTop)
            Self.drawHiresText(p, rect, "LANDSCAPE \(sim.landscape.landscapeStr) SECRET CODE: \(sim.landscape.secretCode)", frameW * 0.5, 606.0, col2, 18.0, .centerTop)
            Self.drawHiresText(p, rect, "PRESS SPACE TO RETRY LANDSCAPE   |   ESC FOR TITLE", frameW * 0.5, frameH - 80.0, col1, 16.0, .centerTop)
        } else {
            fb.drawText("ABSORBED!", logicalW / 2, 36, col3, 2, true)
            fb.drawText(String(sim.gameOverReason.prefix(44)), logicalW / 2, 76, col1, 1, true)
            fb.drawText("CODE FOR \(sim.landscape.landscapeStr): \(sim.landscape.secretCode)", logicalW / 2, 104, col2, 1, true)
            fb.drawText("SPACE:RETRY   ESC:TITLE", logicalW / 2, logicalH - 22, col1, 1, true)
        }
        if !hires { presentBBC(p, rect) }
    }

    public func renderLabScreen(_ p: Painter, _ rect: FRect, _ sim: SentinelGameplay, _ labType: ObjectType, _ labYaw: Double) {
        let prevHires = hiresMode
        hiresMode = true
        defer { hiresMode = prevHires }

        p.rectFilled(rect, 0, Color32(10, 14, 22))
        let pal = Self.palette(sim.landscape.paletteIndex)
        let (_, col1, col2, _) = pal
        let s = rect.width / frameW

        Self.drawHiresText(p, rect, "6502 ALGORITHM EXPERIMENT LAB — CRAMMOND'S SENTINEL ENGINE", frameW * 0.5, 20.0, col1, 22.0, .centerTop)

        let mapX: Float = 48, mapY: Float = 86, cell: Float = 13
        var flatCount = 0
        for tz in 0 ..< gridTiles {
            for tx in 0 ..< gridTiles {
                let t = sim.landscape.tiles[tz][tx]
                let c: RGB
                if t.isFlat {
                    flatCount += 1
                    c = RGB(40, wrapU8(min(65 + t.baseAltitude * 16, 255)), 110)
                } else {
                    let v = wrapU8(min(40 + t.baseAltitude * 14, 255))
                    c = RGB(v, asU8(Float(v) * 0.65), 40)
                }
                p.rectFilled(FRect.fromMinSize(Self.mapPt(rect, mapX + Float(tx) * (cell + 1.0), mapY + Float(tz) * (cell + 1.0)), cell * s, cell * s), 0, Self.c32(c))
            }
        }
        let (stx, stz) = sim.landscape.sentinelTile
        p.rectStroke(FRect.fromMinSize(Self.mapPt(rect, mapX + Float(stx) * (cell + 1.0), mapY + Float(stz) * (cell + 1.0)), cell * s, cell * s), 0, 2.0 * s, Color32(255, 60, 60))
        p.rectStroke(FRect.fromMinSize(Self.mapPt(rect, mapX + Float(sim.playerTx) * (cell + 1.0), mapY + Float(sim.playerTz) * (cell + 1.0)), cell * s, cell * s), 0, 2.0 * s, .white)

        Self.drawHiresText(p, rect, "31x31 TILE GRID — FLAT PLATEAU TILES (GREEN): \(flatCount) / \(gridTiles * gridTiles)",
                           mapX, mapY + Float(gridTiles) * (cell + 1.0) + 12.0, col2, 12.0, .leftTop)

        let rx: Float = 520
        let bpH = hiresHeight(labType)
        let lfsrHex = sim.lfsr.bytes.map { "0x" + padLeft(String($0, radix: 16, uppercase: true), 2, "0") }
        let info = [
            "LANDSCAPE NUMBER (BCD):  \(sim.landscape.landscapeStr) (0x\(zeroPad(sim.landscape.landscapeNum, 4)))",
            "8-DIGIT SECRET CODE:     \(sim.landscape.secretCode)",
            "TILE DATA MULTIPLIER:    \(sim.landscape.tileDataMultiplier) (RANGE 14..36)",
            "ENEMY COUNT:             \(sim.landscape.enemyCount) (PALETTE #\(sim.landscape.paletteIndex))",
            "SEED REGISTER:           [\(lfsrHex.joined(separator: ", "))]",
            "INSPECTING OBJECT (1-7): \(labType.rawValue) = \(labType.name) (HEIGHT: \(String(format: "%.2f", bpH))H)",
        ]
        for (i, line) in info.enumerated() {
            Self.drawHiresText(p, rect, line, rx, 90.0 + Float(i) * 28.0, RGB(230, 235, 245), 12.0, .leftTop)
        }

        let preview = FRect.fromMinSize(Self.mapPt(rect, rx, 280.0), 440.0 * s, 380.0 * s)
        p.rectFilled(preview, 6, Color32(4, 6, 12))
        p.rectStroke(preview, 6, 2.0 * s, Self.c32(col1))

        let demo = WorldObject(999, labType, 0, 0, 0.0, labYaw)
        // Drawn as a 1024-wide screen of its own, shrunk into the panel.
        let zoom = 1024.0 / 440.0
        let cam = Camera(x: 0.5, y: 0.90, z: -1.95, sinYaw: 0, cosYaw: 1, sinPitch: sin(-0.13), cosPitch: cos(-0.13),
                         cx: 512, cy: 190 * zoom, focal: 660 * zoom, clip: (8, 8, 1016, 380 * zoom - 8))
        p.scene(preview, Scene3D(cam, land: nil, mood: sim.landscape.paletteIndex, figures: [Scene3D.Figure(demo)]))

        Self.drawHiresText(p, rect, "KEYS 1-7 : SELECT 3D OBJECT BLUEPRINT   |   N / P : NEXT / PREV LANDSCAPE   |   ESC / F3 : RETURN",
                           frameW * 0.5, frameH - 42.0, col1, 14.0, .centerTop)
    }
}

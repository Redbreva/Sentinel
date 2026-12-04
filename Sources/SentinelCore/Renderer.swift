// The two renderers: the BBC Mode 5 picture (256x248 pixels, shown 4x with scanlines) and
// the Hi-Res polygon view. From RUST/src/renderer.rs (v1.0).

import Foundation

public let logicalW = 256
public let logicalH = 248
public let viewportW: Float = 1024
public let viewportH: Float = 992
public let windowW: Float = 1024
public let windowH: Float = 1056

typealias Palette = (RGB, RGB, RGB, RGB)

let bbcPalettes: [Palette] = [
    (RGB(0, 0, 56), RGB(255, 255, 0), RGB(0, 210, 220), RGB(230, 55, 45)),
    (RGB(8, 8, 16), RGB(40, 245, 60), RGB(240, 220, 30), RGB(45, 110, 250)),
    (RGB(0, 0, 64), RGB(255, 255, 255), RGB(225, 50, 215), RGB(0, 215, 220)),
    (RGB(10, 6, 12), RGB(255, 245, 40), RGB(30, 210, 65), RGB(235, 50, 50)),
    (RGB(0, 28, 42), RGB(255, 65, 55), RGB(235, 240, 255), RGB(45, 115, 245)),
    (RGB(18, 0, 48), RGB(0, 245, 245), RGB(245, 230, 40), RGB(215, 45, 200)),
    (RGB(6, 12, 10), RGB(250, 65, 240), RGB(0, 215, 215), RGB(40, 215, 70)),
    (RGB(28, 0, 8), RGB(255, 255, 255), RGB(250, 220, 35), RGB(225, 40, 40)),
]

public final class SentinelRenderer {
    public var hiresMode = false
    public var scanlinesEnabled = true
    public var aimSensitivityPct = 100
    public var trainingMode = false
    public let fb = PixelBuffer(logicalW, logicalH)
    var rngState: UInt32 = 1986

    public init() {}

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

    static func palette(_ idx: Int) -> Palette { bbcPalettes[idx % bbcPalettes.count] }

    @inline(__always) static func c32(_ c: RGB) -> Color32 { Color32(c.r, c.g, c.b) }

    @inline(__always) static func mapPt(_ rect: FRect, _ hx: Float, _ hy: Float) -> Pos2 {
        let s = rect.width / viewportW
        return Pos2(rect.left + hx * s, rect.top + hy * s)
    }

    static func drawHiresText(_ p: Painter, _ rect: FRect, _ text: String, _ x: Float, _ y: Float, _ col: RGB, _ size: Float, _ align: Align2) {
        if text.isEmpty { return }
        let s = rect.width / viewportW
        p.text(mapPt(rect, x, y), align, text, size * s * 1.15, c32(col))
    }

    static func projectPoint(_ wx: Double, _ wy: Double, _ wz: Double, _ camX: Double, _ camY: Double, _ camZ: Double,
                             _ sinYaw: Double, _ cosYaw: Double, _ sinPitch: Double, _ cosPitch: Double,
                             _ cw: Double, _ horizonY: Double, _ fov: Double) -> (Float, Float, Double)? {
        let dx = wx - camX, dy = wy - camY, dz = wz - camZ
        let rx = dx * cosYaw - dz * sinYaw
        let rz = dx * sinYaw + dz * cosYaw
        let ry = dy * cosPitch - rz * sinPitch
        let cz = dy * sinPitch + rz * cosPitch
        if cz < 0.28 { return nil }
        let invZ = fov / cz
        return (Float(cw * 0.5 + rx * invZ), Float(horizonY - ry * invZ), cz)
    }

    private func presentBBC(_ p: Painter, _ rect: FRect) { p.bbcImage(rect, fb, scanlines: scanlinesEnabled) }

    private func drawPoly(_ p: Painter, _ rect: FRect, _ pts: [(Float, Float)], _ fillC: RGB, _ outline: RGB, _ strokeW: Float) {
        if hiresMode {
            let s = rect.width / viewportW
            p.path(pts.map { Self.mapPt(rect, $0.0, $0.1) }, fill: Self.c32(fillC), strokeWidth: fmaxF(strokeW * s, 0.8), stroke: Self.c32(outline))
        } else {
            fb.drawPolygonFilled(pts.map { (asI32($0.0), asI32($0.1)) }, fillC, outline)
        }
    }

    private func drawPolyOutline(_ p: Painter, _ rect: FRect, _ pts: [(Float, Float)], _ col: RGB, _ strokeW: Float) {
        if hiresMode {
            let s = rect.width / viewportW
            p.path(pts.map { Self.mapPt(rect, $0.0, $0.1) }, fill: .transparent, strokeWidth: fmaxF(strokeW * s, 1.0), stroke: Self.c32(col))
        } else {
            fb.drawPolygonOutline(pts.map { (asI32($0.0), asI32($0.1)) }, col)
        }
    }

    // MARK: - 1. The landscape and the HUD

    public func renderGameplay(_ p: Painter, _ rect: FRect, _ sim: SentinelGameplay, paused: Bool) {
        render3DScene(p, rect, sim)
        renderHUD(p, rect, sim, paused)
        if !hiresMode { presentBBC(p, rect) }
    }

    private func render3DScene(_ p: Painter, _ rect: FRect, _ sim: SentinelGameplay) {
        let hires = hiresMode
        let cw = hires ? Double(viewportW) : Double(logicalW)
        let ch = hires ? Double(viewportH) : Double(logicalH)
        let hudH = hires ? 44.0 : 18.0
        let centerY = hudH + (ch - hudH) * 0.5
        let fov = cw * 0.92

        let pal = Self.palette(sim.landscape.paletteIndex)
        let (sky, col1, col2, col3) = pal
        if hires { p.rectFilled(rect, 0, Self.c32(sky)) } else { fb.fill(sky) }

        let camX = Double(sim.playerTx) + 0.5
        let camY = sim.playerEyeAltitude()
        let camZ = Double(sim.playerTz) + 0.5
        let sinYaw = sinAngle(sim.cameraYaw), cosYaw = cosAngle(sim.cameraYaw)
        let pitchRad = toRadians(sim.cameraPitch)
        let sinPitch = sin(pitchRad), cosPitch = cos(pitchRad)

        var queue: [(Double, TileInfo)] = []
        let maxDistSq = 24.0 * 24.0
        for tz in 0 ..< gridTiles {
            for tx in 0 ..< gridTiles {
                let dx = (Double(tx) + 0.5) - camX
                let dz = (Double(tz) + 0.5) - camZ
                let fwdZ = dx * sinYaw + dz * cosYaw
                if fwdZ < -1.0 { continue }
                let latX = abs(dx * cosYaw - dz * sinYaw)
                if latX > fwdZ * 1.35 + 2.0 { continue }
                let distSq = dx * dx + dz * dz
                if distSq > maxDistSq { continue }
                queue.append((distSq, sim.landscape.tiles[tz][tx]))
            }
        }
        queue = queue.stableSorted { $0.0 > $1.0 }
        let hit = sim.lastGazeHit

        for (_, tile) in queue {
            let tx = tile.tx, tz = tile.tz
            func pp(_ x: Double, _ y: Double, _ z: Double) -> (Float, Float, Double)? {
                Self.projectPoint(x, y, z, camX, camY, camZ, sinYaw, cosYaw, sinPitch, cosPitch, cw, centerY, fov)
            }
            let p00 = pp(Double(tx), Double(tile.c00), Double(tz))
            let p10 = pp(Double(tx) + 1.0, Double(tile.c10), Double(tz))
            let p11 = pp(Double(tx) + 1.0, Double(tile.c11), Double(tz) + 1.0)
            let p01 = pp(Double(tx), Double(tile.c01), Double(tz) + 1.0)

            if let a = p00, let b = p10, let c = p11, let d = p01 {
                let pts: [(Float, Float)] = [(a.0, a.1), (b.0, b.1), (c.0, c.1), (d.0, d.1)]
                let fillC: RGB
                if tile.isFlat {
                    let checker = (tx + tz) & 1
                    if hires {
                        let boost = wrapU8(min(tile.baseAltitude * 4, 45))
                        let base = checker == 0 ? col3 : col2
                        fillC = RGB(saturatingAddU8(base.r, boost), saturatingAddU8(base.g, boost), saturatingAddU8(base.b, boost))
                    } else {
                        fillC = checker == 0 ? col3 : col2
                    }
                } else {
                    let slopeDx = (tile.c10 + tile.c11) - (tile.c00 + tile.c01)
                    let slopeDz = (tile.c01 + tile.c11) - (tile.c00 + tile.c10)
                    if hires {
                        let shade = clampD(0.62 + 0.08 * Double(slopeDx) - 0.06 * Double(slopeDz), 0.42, 0.88)
                        fillC = RGB(asU8(Double(col2.r) * shade), asU8(Double(col2.g) * shade), asU8(Double(col2.b) * shade))
                    } else {
                        fillC = slopeDx + slopeDz > 0 ? col1 : col2
                    }
                }
                drawPoly(p, rect, pts, fillC, sky, 1.0)
                if sim.sightsVisible, let h = hit, h.hitValid && h.tx == tx && h.tz == tz {
                    let hiCol = h.surfaceVisible ? col1 : RGB(255, 80, 80)
                    drawPolyOutline(p, rect, pts, hiCol, hires ? 2.0 : 1.0)
                }
            }

            let tileObjs = sim.objects.filter { $0.objId != sim.playerRobotId && $0.tx == tx && $0.tz == tz }
                .stableSorted { $0.baseAltitude < $1.baseAltitude }
            for o in tileObjs {
                drawWorldObject(p, rect, o, camX, camY, camZ, sinYaw, cosYaw, sinPitch, cosPitch, cw, centerY, fov, pal)
            }
        }

        if sim.sightsVisible { drawSights(p, rect, sim, Float(cw), Float(ch), Float(centerY), pal) }
    }

    private func drawWorldObject(_ p: Painter, _ rect: FRect, _ obj: WorldObject, _ camX: Double, _ camY: Double, _ camZ: Double,
                                 _ sinYaw: Double, _ cosYaw: Double, _ sinPitch: Double, _ cosPitch: Double,
                                 _ cw: Double, _ centerY: Double, _ fov: Double, _ pal: Palette) {
        let hires = hiresMode
        let bp = hires ? hiresBlueprint(obj.objType) : bbcBlueprint(obj.objType)
        let cxObj = Double(obj.tx) + 0.5, czObj = Double(obj.tz) + 0.5
        let wVerts = bp.worldVertices(cxObj, obj.baseAltitude, czObj, obj.yaw)
        let proj = wVerts.map { Self.projectPoint($0.0, $0.1, $0.2, camX, camY, camZ, sinYaw, cosYaw, sinPitch, cosPitch, cw, centerY, fov) }
        let (sky, col1, col2, col3) = pal
        var polyList: [(Double, [(Float, Float)], RGB, RGB)] = []

        for poly in bp.polygons {
            var pts: [(Float, Float)] = []
            var depthSum = 0.0
            var valid = true
            for vi in poly.vertexIndices {
                if let (sx, sy, cz) = proj[vi] {
                    pts.append((sx, sy))
                    depthSum += cz
                } else {
                    valid = false
                    break
                }
            }
            if !valid || pts.count < 3 { continue }
            let avgDepth = depthSum / Double(pts.count)

            let fillC: RGB, edgeC: RGB
            if hires {
                if let baseOrig = poly.hiresRGB {
                    let v0 = wVerts[poly.vertexIndices[0]], v1 = wVerts[poly.vertexIndices[1]], v2 = wVerts[poly.vertexIndices[2]]
                    let e1 = (v1.0 - v0.0, v1.1 - v0.1, v1.2 - v0.2)
                    let e2 = (v2.0 - v0.0, v2.1 - v0.1, v2.2 - v0.2)
                    var nx = e1.1 * e2.2 - e1.2 * e2.1
                    var ny = e1.2 * e2.0 - e1.0 * e2.2
                    var nz = e1.0 * e2.1 - e1.1 * e2.0
                    let nLen = (nx * nx + ny * ny + nz * nz).squareRoot()
                    if nLen > 1e-6 {
                        nx /= nLen; ny /= nLen; nz /= nLen
                        let mx = (v0.0 + v1.0 + v2.0) / 3.0 - cxObj
                        let my = (v0.1 + v1.1 + v2.1) / 3.0 - obj.baseAltitude
                        let mz = (v0.2 + v1.2 + v2.2) / 3.0 - czObj
                        if mx * nx + my * ny + mz * nz < 0.0 { nx = -nx; ny = -ny; nz = -nz }
                    } else {
                        nx = 0; ny = 1; nz = 0
                    }
                    let sunDot = nx * 0.56 + ny * 0.66 - nz * 0.50
                    let shade = clampD(0.76 + 0.36 * sunDot + 0.08 * ny, 0.46, 1.24)
                    let base = (poly.isFrontFace && obj.targetLocked) ? RGB(255, 240, 90) : baseOrig
                    let r = asU8(clampD(Double(base.r) * shade, 0, 255))
                    let g = asU8(clampD(Double(base.g) * shade, 0, 255))
                    let b = asU8(clampD(Double(base.b) * shade, 0, 255))
                    fillC = RGB(r, g, b)
                    edgeC = RGB(asU8(Float(r) * 0.80), asU8(Float(g) * 0.80), asU8(Float(b) * 0.80))
                } else {
                    fillC = col3; edgeC = sky
                }
            } else {
                var fc: RGB
                switch poly.colourRole {
                case 1: fc = col1
                case 2: fc = col2
                default: fc = col3
                }
                if poly.isFrontFace && obj.targetLocked { fc = col1 }
                fillC = fc; edgeC = sky
            }
            polyList.append((avgDepth, pts, fillC, edgeC))
        }

        polyList = polyList.stableSorted { $0.0 > $1.0 }
        for (_, pts, fillC, edgeC) in polyList {
            if obj.ditherProgress > 0.0 && nextRand() < Float(obj.ditherProgress) * 0.55 { continue }
            drawPoly(p, rect, pts, fillC, edgeC, 1.0)
        }
    }

    private func drawSights(_ p: Painter, _ rect: FRect, _ sim: SentinelGameplay, _ cw: Float, _ ch: Float, _ centerY: Float, _ pal: Palette) {
        let sx = cw * 0.5 + Float(sim.sightsX) * (cw * 0.36)
        let sy = centerY - Float(sim.sightsY) * (ch * 0.34)
        let col = pal.1
        if hiresMode {
            let s = rect.width / viewportW
            let arm: Float = 16, gap: Float = 5
            let w = fmaxF(2.0 * s, 1.0)
            let c = Self.c32(col)
            p.lineSegment(Self.mapPt(rect, sx - arm, sy), Self.mapPt(rect, sx - gap, sy), w, c)
            p.lineSegment(Self.mapPt(rect, sx + gap, sy), Self.mapPt(rect, sx + arm, sy), w, c)
            p.lineSegment(Self.mapPt(rect, sx, sy - arm), Self.mapPt(rect, sx, sy - gap), w, c)
            p.lineSegment(Self.mapPt(rect, sx, sy + gap), Self.mapPt(rect, sx, sy + arm), w, c)
        } else {
            let ix = asI32(sx), iy = asI32(sy)
            fb.drawLine(ix - 5, iy, ix - 2, iy, col)
            fb.drawLine(ix + 2, iy, ix + 5, iy, col)
            fb.drawLine(ix, iy - 5, ix, iy - 2, col)
            fb.drawLine(ix, iy + 2, ix, iy + 5, col)
        }
    }

    private func renderHUD(_ p: Painter, _ rect: FRect, _ sim: SentinelGameplay, _ paused: Bool) {
        let hires = hiresMode
        let pal = Self.palette(sim.landscape.paletteIndex)
        let (_, col1, _, col3) = pal
        let cw: Float = hires ? viewportW : Float(logicalW)
        let ch: Float = hires ? viewportH : Float(logicalH)
        let hudH: Float = hires ? 44 : 16

        if hires {
            let s = rect.width / viewportW
            p.rectFilled(FRect.fromMinSize(rect.min, rect.width, hudH * s), 0, .black)
            p.lineSegment(Self.mapPt(rect, 0, hudH), Self.mapPt(rect, cw, hudH), fmaxF(2.0 * s, 1.0), Self.c32(col1))
        } else {
            fb.fillRect(0, 0, logicalW, asI32(hudH), RGB(0, 0, 0))
            fb.drawLine(0, asI32(hudH), logicalW, asI32(hudH), col1)
        }

        // 1. Energy icons
        let (golden, robots, boulders, trees) = sim.energyIcons()
        var ix: Float = hires ? 10 : 3
        let iy: Float = hires ? 8 : 2
        let stepX: Float = hires ? 24 : 9
        for _ in 0 ..< golden { drawEnergyIcon(p, rect, "golden_robot", ix, iy, pal); ix += stepX }
        for _ in 0 ..< robots { drawEnergyIcon(p, rect, "robot", ix, iy, pal); ix += stepX }
        for _ in 0 ..< boulders { drawEnergyIcon(p, rect, "boulder", ix, iy, pal); ix += stepX }
        for _ in 0 ..< trees { drawEnergyIcon(p, rect, "tree", ix, iy, pal); ix += stepX }

        // 2. Exposure scanner
        let scanW: Float = hires ? 64 : 22
        let scanH: Float = hires ? 28 : 11
        let scanX = cw - scanW - (hires ? 10 : 3)
        let scanY: Float = hires ? 8 : 2
        let border = sim.exposureLevel < 2 ? col1 : (hires ? RGB(255, 65, 55) : col3)

        if hires {
            let s = rect.width / viewportW
            let sr = FRect.fromMinSize(Self.mapPt(rect, scanX, scanY), scanW * s, scanH * s)
            p.rectFilled(sr, 0, Color32(10, 10, 16))
            p.rectStroke(sr, 0, fmaxF(2.0 * s, 1.0), Self.c32(border))
            if sim.exposureLevel > 0 {
                let density: Float = sim.exposureLevel == 1 ? 0.38 : 0.65
                let startY = sim.exposureLevel == 1 ? scanY + scanH * 0.5 : scanY + 2.0
                var py = startY
                while py < scanY + scanH - 2.0 {
                    var px = scanX + 2.0
                    while px < scanX + scanW - 2.0 {
                        if nextRand() < density {
                            let c = nextRand() < 0.6 ? col1 : col3
                            p.rectFilled(FRect.fromMinSize(Self.mapPt(rect, px, py), 2.0 * s, 2.0 * s), 0, Self.c32(c))
                        }
                        px += 2.0
                    }
                    py += 2.0
                }
            }
            let (lbl, lcol): (String, RGB) = sim.exposureLevel == 0 ? ("SAFE", RGB(140, 210, 155))
                : sim.exposureLevel == 1 ? ("EXPOSED", RGB(255, 215, 70)) : ("DRAIN!", RGB(255, 85, 75))
            Self.drawHiresText(p, rect, lbl, scanX - 8.0, 15.0, lcol, 12.0, .rightTop)
        } else {
            fb.fillRect(asI32(scanX), asI32(scanY), asI32(scanW), asI32(scanH), RGB(10, 10, 16))
            fb.drawRectOutline(asI32(scanX), asI32(scanY), asI32(scanW), asI32(scanH), border)
            if sim.exposureLevel > 0 {
                let density: Float = sim.exposureLevel == 1 ? 0.38 : 0.65
                let startY = sim.exposureLevel == 1 ? asI32(scanY + scanH * 0.5) : asI32(scanY) + 1
                let endY = asI32(scanY + scanH) - 1
                let x0 = asI32(scanX) + 1, x1 = asI32(scanX + scanW) - 1
                if startY < endY && x0 < x1 {
                    for py in startY ..< endY {
                        for px in x0 ..< x1 where nextRand() < density {
                            fb.setAt(px, py, nextRand() < 0.6 ? col1 : col3)
                        }
                    }
                }
            }
        }

        // 3. Telemetry
        let alt = asI32(sim.playerStandingAltitude())
        if hires {
            let tag = sim.trainingMode ? "   [TRAINING MODE]" : ""
            let txt = "LANDSCAPE \(sim.landscape.landscapeStr)   ENERGY \(zeroPad(sim.playerEnergy, 2))   ALT \(alt)   AIM \(aimSensitivityPct)%\(tag)"
            Self.drawHiresText(p, rect, txt, cw * 0.5, 13.0, col1, 15.0, .centerTop)
        } else {
            let base = "L:\(sim.landscape.landscapeStr) E:\(zeroPad(sim.playerEnergy, 2)) A:\(alt)"
            fb.drawText(sim.trainingMode ? base + " TRAIN" : base, logicalW / 2, 4, col1, 1, true)
        }

        // 4. Status banner
        var banner = sim.statusMessage
        if sim.trainingMode {
            if banner.isEmpty {
                banner = hires ? "TRAINING MODE — +5 LIVES & 10% DRAIN (HIGH SCORES DO NOT COUNT)" : "TRAINING MODE (10% DRAIN / NO SAVE)"
            } else if !banner.uppercased().contains("TRAINING MODE") {
                banner = "TRAINING MODE: \(banner)"
            }
        }
        if !banner.isEmpty {
            if hires {
                let s = rect.width / viewportW
                let br = FRect.fromMinSize(Self.mapPt(rect, cw * 0.5 - 350.0, ch - 38.0), 700.0 * s, 28.0 * s)
                p.rectFilled(br, 4, .black)
                p.rectStroke(br, 4, 1.0 * s, Self.c32(col1))
                Self.drawHiresText(p, rect, String(banner.prefix(64)), cw * 0.5, ch - 33.0, col1, 14.0, .centerTop)
            } else {
                fb.fillRect(0, logicalH - 12, logicalW, 12, RGB(0, 0, 0))
                fb.drawText(String(banner.prefix(35)), logicalW / 2, logicalH - 10, col1, 1, true)
            }
        }

        if paused { drawPauseOverlay(p, rect, pal) }
    }

    private func drawEnergyIcon(_ p: Painter, _ rect: FRect, _ kind: String, _ x: Float, _ y: Float, _ pal: Palette) {
        let hires = hiresMode
        let (_, col1, col2, col3) = pal
        let s: Float = hires ? 3 : 1
        let sc = rect.width / viewportW
        switch kind {
        case "golden_robot":
            let body = hires ? RGB(250, 208, 68) : col1
            let visor = hires ? RGB(255, 80, 60) : col3
            drawPoly(p, rect, [(x + 3 * s, y), (x + 6 * s, y + 3 * s), (x + 4 * s, y + 10 * s), (x + 2 * s, y + 10 * s), (x, y + 3 * s)], body, body, 0.5)
            if hires {
                p.rectFilled(FRect.fromMinSize(Self.mapPt(rect, x + 2 * s, y + 2 * s), 2 * s * sc, 2 * s * sc), 0, Self.c32(visor))
            } else {
                fb.fillRect(asI32(x) + 2, asI32(y) + 2, 2, 2, visor)
            }
        case "robot":
            let body = hires ? RGB(192, 206, 224) : col3
            let visor = hires ? RGB(40, 225, 255) : col1
            drawPoly(p, rect, [(x + 3 * s, y + 1 * s), (x + 6 * s, y + 4 * s), (x + 4 * s, y + 10 * s), (x + 2 * s, y + 10 * s), (x, y + 4 * s)], body, body, 0.5)
            if hires {
                p.rectFilled(FRect.fromMinSize(Self.mapPt(rect, x + 2 * s, y + 3 * s), 2 * s * sc, 2 * s * sc), 0, Self.c32(visor))
            }
        case "boulder":
            let rock = hires ? RGB(166, 128, 90) : col2
            let top = hires ? RGB(208, 172, 130) : col1
            if hires {
                p.rectFilled(FRect.fromMinSize(Self.mapPt(rect, x, y + 4 * s), 6 * s * sc, 6 * s * sc), 0, Self.c32(rock))
                p.lineSegment(Self.mapPt(rect, x, y + 4 * s), Self.mapPt(rect, x + 6 * s, y + 4 * s), s * sc, Self.c32(top))
            } else {
                fb.fillRect(asI32(x), asI32(y) + 4, 6, 6, rock)
                fb.drawLine(asI32(x), asI32(y) + 4, asI32(x) + 6, asI32(y) + 4, top)
            }
        case "tree":
            let leaf = hires ? RGB(56, 178, 68) : col2
            let trunk = hires ? RGB(124, 78, 40) : col3
            drawPoly(p, rect, [(x + 3 * s, y + 1 * s), (x + 6 * s, y + 7 * s), (x, y + 7 * s)], leaf, leaf, 0.5)
            if hires {
                p.rectFilled(FRect.fromMinSize(Self.mapPt(rect, x + 2 * s, y + 7 * s), 2 * s * sc, 3 * s * sc), 0, Self.c32(trunk))
            } else {
                fb.fillRect(asI32(x) + 2, asI32(y) + 7, 2, 3, trunk)
            }
        default:
            break
        }
    }

    private func drawPauseOverlay(_ p: Painter, _ rect: FRect, _ pal: Palette) {
        let (_, col1, _, col3) = pal
        if hiresMode {
            let s = rect.width / viewportW
            let pr = FRect.fromMinSize(Self.mapPt(rect, (viewportW - 340.0) * 0.5, (viewportH - 90.0) * 0.5), 340.0 * s, 90.0 * s)
            p.rectFilled(pr, 0, .black)
            p.rectStroke(pr, 0, 2.0 * s, Self.c32(col1))
            Self.drawHiresText(p, rect, "GAME PAUSED", viewportW * 0.5, (viewportH - 90.0) * 0.5 + 20.0, col1, 20.0, .centerTop)
            Self.drawHiresText(p, rect, "PRESS P OR SPACE TO RESUME", viewportW * 0.5, (viewportH - 90.0) * 0.5 + 52.0, col3, 14.0, .centerTop)
        } else {
            let x = (logicalW - 136) / 2
            let y = (logicalH - 36) / 2
            fb.fillRect(x, y, 136, 36, RGB(0, 0, 0))
            fb.drawRectOutline(x, y, 136, 36, col1)
            fb.drawText("GAME PAUSED", logicalW / 2, y + 8, col1, 1, true)
            fb.drawText("PRESS P TO RESUME", logicalW / 2, y + 22, col3, 1, true)
        }
    }

    // MARK: - 2. Title, preview, secret code, outcome and the lab

    public func renderTitleScreen(_ p: Painter, _ rect: FRect, selectedLandscape: Int, secretCode: String, turntableYaw: Double,
                                  highLandscape: Int, conqueredCount: Int, controllerName: String) {
        let hires = hiresMode
        let pal = Self.palette(0)
        let (_, col1, col2, col3) = pal
        let cw = hires ? Double(viewportW) : Double(logicalW)
        let ch = hires ? Double(viewportH) : Double(logicalH)
        if hires { p.rectFilled(rect, 0, .black) } else { fb.fill(RGB(0, 0, 0)) }

        let ped = WorldObject(1, .pedestal, 0, 0, 0.0, turntableYaw)
        let sent = WorldObject(2, .sentinel, 0, 0, 0.50, turntableYaw)
        let centerY = ch * 0.40
        let fov = cw * 0.64
        drawWorldObject(p, rect, ped, 0.5, 1.00, -4.15, 0.0, 1.0, -0.05, 0.9987, cw, centerY, fov, pal)
        drawWorldObject(p, rect, sent, 0.5, 1.00, -4.15, 0.0, 1.0, -0.05, 0.9987, cw, centerY, fov, pal)

        let land = zeroPad(selectedLandscape, 4)
        if hires {
            Self.drawHiresText(p, rect, "ACORNSOFT / FIREBIRD (1986)", viewportW * 0.5, 22.0, col2, 16.0, .centerTop)
            Self.drawHiresText(p, rect, "T H E   S E N T I N E L", viewportW * 0.5, 50.0, col1, 36.0, .centerTop)
            Self.drawHiresText(p, rect, "BY GEOFF CRAMMOND — BBC MICRO MODEL B EDITION", viewportW * 0.5, 98.0, col3, 15.0, .centerTop)
            let modeTag = trainingMode ? "   |   TRAINING MODE ON (F11)" : ""
            Self.drawHiresText(p, rect, "CURRENT LANDSCAPE: \(land)   SECRET CODE: \(secretCode)\(modeTag)", viewportW * 0.5, viewportH - 210.0, col1, 18.0, .centerTop)
            Self.drawHiresText(p, rect, "HIGHEST LANDSCAPE: \(zeroPad(highLandscape, 4))   CONQUERED: \(conqueredCount)   AIM SENSITIVITY: \(aimSensitivityPct)% (-/+)",
                               viewportW * 0.5, viewportH - 176.0, col2, 15.0, .centerTop)
            let lines = [
                "SPACE / RETURN : LAUNCH LANDSCAPE      F2 / C : ENTER LANDSCAPE & SECRET CODE",
                "S/D/L/, : PAN & AIM   -/+ : AIM SENS   SHIFT : FINE AIM   A : ABSORB   T/B/R : CREATE",
                "Q : TRANSFER   H : HYPERSPACE   U : U-TURN   F3 : EXP LAB   PAD: \(controllerName)",
            ]
            for (i, line) in lines.enumerated() {
                Self.drawHiresText(p, rect, line, viewportW * 0.5, viewportH - 126.0 + Float(i) * 28.0, RGB(235, 235, 235), 14.0, .centerTop)
            }
        } else {
            fb.drawText("ACORNSOFT / FIREBIRD 1986", logicalW / 2, 6, col2, 1, true)
            fb.drawText("THE SENTINEL", logicalW / 2, 18, col1, 2, true)
            fb.drawText("BY GEOFF CRAMMOND", logicalW / 2, 38, col3, 1, true)
            let top = trainingMode ? "TRAINING MODE  L:\(land)  \(secretCode)" : "LANDSCAPE \(land)  CODE \(secretCode)"
            fb.drawText(top, logicalW / 2, logicalH - 72, col1, 1, true)
            fb.drawText("BEST:\(zeroPad(highLandscape, 4)) AIM:\(aimSensitivityPct)% PAD:\(String(controllerName.prefix(7)))", logicalW / 2, logicalH - 58, col2, 1, true)
            fb.drawText("SPACE:START  F2/C:CODE  -/+:SENS", logicalW / 2, logicalH - 40, col3, 1, true)
            fb.drawText("S/D/L/,:PAN  A:ABSORB  T/B/R:MAKE", logicalW / 2, logicalH - 27, col1, 1, true)
            fb.drawText("Q:TRANSFER  H:HYPERSPACE  U:TURN", logicalW / 2, logicalH - 14, col2, 1, true)
            presentBBC(p, rect)
        }
    }

    public func renderPreviewScreen(_ p: Painter, _ rect: FRect, _ sim: SentinelGameplay) {
        let hires = hiresMode
        let pal = Self.palette(sim.landscape.paletteIndex)
        let (_, col1, col2, col3) = pal
        let cw: Float = hires ? viewportW : Float(logicalW)
        let ch: Float = hires ? viewportH : Float(logicalH)
        if hires { p.rectFilled(rect, 0, .black) } else { fb.fill(RGB(0, 0, 0)) }

        let scaleX = cw * 0.0138, scaleZ = ch * 0.0072, altScale = ch * 0.020
        let originX = cw * 0.5, originY = ch * 0.25
        func iso(_ gx: Int, _ gz: Int, _ alt: Float) -> (Float, Float) {
            (originX + Float(gx - gz) * scaleX, originY + Float(gx + gz) * scaleZ - (alt - 1.0) * altScale)
        }
        for tz in 0 ..< gridTiles {
            for tx in 0 ..< gridTiles {
                let t = sim.landscape.tiles[tz][tx]
                let pts = [iso(tx, tz, Float(t.c00)), iso(tx + 1, tz, Float(t.c10)), iso(tx + 1, tz + 1, Float(t.c11)), iso(tx, tz + 1, Float(t.c01))]
                let fillC: RGB
                if t.isFlat { fillC = ((tx + tz) & 1) == 0 ? col3 : col2 }
                else if t.c10 + t.c11 > t.c00 + t.c01 { fillC = col1 }
                else { fillC = col2 }
                drawPoly(p, rect, pts, fillC, RGB(0, 0, 0), 1.0)
            }
        }

        let (stx, stz) = sim.landscape.sentinelTile
        let sAlt = Float(sim.landscape.tiles[stz][stx].baseAltitude)
        let sp = iso(stx, stz, sAlt + 2.0)
        if hires {
            let s = rect.width / viewportW
            p.circleFilled(Self.mapPt(rect, sp.0, sp.1), 6.0 * s, Self.c32(col1))
        } else {
            fb.drawCircleFilled(asI32(sp.0), asI32(sp.1), 2, col1)
        }

        let enemies = sim.landscape.enemyCount > 1 ? "THE SENTINEL + \(sim.landscape.enemyCount - 1) SENTRIES" : "THE SENTINEL ONLY (NO SENTRIES)"
        if hires {
            Self.drawHiresText(p, rect, "LANDSCAPE \(sim.landscape.landscapeStr)", cw * 0.5, 28.0, col1, 28.0, .centerTop)
            Self.drawHiresText(p, rect, "SECRET CODE: \(sim.landscape.secretCode)   |   \(enemies)", cw * 0.5, 68.0, col2, 16.0, .centerTop)
            Self.drawHiresText(p, rect, "PRESS SPACE OR RETURN TO ENTER LANDSCAPE", cw * 0.5, ch - 46.0, col1, 18.0, .centerTop)
        } else {
            fb.drawText("LANDSCAPE \(sim.landscape.landscapeStr)", logicalW / 2, 8, col1, 2, true)
            fb.drawText("SECRET CODE \(sim.landscape.secretCode)", logicalW / 2, 28, col2, 1, true)
            fb.drawText(String(enemies.prefix(35)), logicalW / 2, 40, col3, 1, true)
            fb.drawText("PRESS SPACE TO ENTER LANDSCAPE", logicalW / 2, logicalH - 16, col1, 1, true)
            presentBBC(p, rect)
        }
    }

    public func renderSecretCodeScreen(_ p: Painter, _ rect: FRect, landscapeInput: String, codeInput: String, editingField: Int,
                                       errorMsg: String, hintCode: String) {
        let hires = hiresMode
        let (_, col1, col2, col3) = Self.palette(2)
        if hires { p.rectFilled(rect, 0, .black) } else { fb.fill(RGB(0, 0, 0)) }

        let landPadded = padRight(landscapeInput, 4, "_")
        let codePadded = padRight(codeInput, 8, "_")
        let zfill = landscapeInput.utf8.count >= 4 ? landscapeInput : padLeft(landscapeInput, 4, "0")
        let cLand = editingField == 0 ? col1 : col2
        let cCode = editingField == 1 ? col1 : col2

        if hires {
            Self.drawHiresText(p, rect, "LANDSCAPE ACCESS & SECRET CODE", viewportW * 0.5, 70.0, col1, 28.0, .centerTop)
            Self.drawHiresText(p, rect, "LANDSCAPE NUMBER (0000-9999):   [ \(landPadded) ]", viewportW * 0.5, 180.0, cLand, 22.0, .centerTop)
            Self.drawHiresText(p, rect, "8-DIGIT BCD SECRET CODE:        [ \(codePadded) ]", viewportW * 0.5, 240.0, cCode, 22.0, .centerTop)
            Self.drawHiresText(p, rect, "VALID CODE FOR LANDSCAPE \(zfill): \(hintCode)  (PRESS TAB TO AUTO-FILL)", viewportW * 0.5, 330.0, col3, 15.0, .centerTop)
            if !errorMsg.isEmpty {
                Self.drawHiresText(p, rect, errorMsg, viewportW * 0.5, 390.0, RGB(255, 80, 80), 18.0, .centerTop)
            }
            Self.drawHiresText(p, rect, "TYPE DIGITS 0-9   |   RETURN : CONFIRM   |   ESC : BACK TO TITLE", viewportW * 0.5, viewportH - 80.0, col2, 15.0, .centerTop)
        } else {
            fb.drawText("SECRET CODE ENTRY", logicalW / 2, 24, col1, 2, true)
            fb.drawText("LANDSCAPE (0000-9999): [\(landPadded)]", logicalW / 2, 72, cLand, 1, true)
            fb.drawText("SECRET CODE (8 DIGITS): [\(codePadded)]", logicalW / 2, 96, cCode, 1, true)
            fb.drawText("CODE FOR \(zfill): \(hintCode)", logicalW / 2, 132, col3, 1, true)
            fb.drawText("PRESS TAB TO AUTO-FILL CODE", logicalW / 2, 146, col2, 1, true)
            if !errorMsg.isEmpty { fb.drawText(String(errorMsg.prefix(35)), logicalW / 2, 174, col3, 1, true) }
            fb.drawText("0-9:TYPE  RET:ACCEPT  ESC:BACK", logicalW / 2, logicalH - 20, col1, 1, true)
            presentBBC(p, rect)
        }
    }

    public func renderVictoryOrGameOver(_ p: Painter, _ rect: FRect, _ sim: SentinelGameplay) {
        let hires = hiresMode
        let (_, col1, col2, col3) = Self.palette(sim.landscape.paletteIndex)
        if hires { p.rectFilled(rect, 0, .black) } else { fb.fill(RGB(0, 0, 0)) }

        if sim.levelWon {
            let next = zeroPad(sim.nextLandscapeNum, 4)
            if hires {
                Self.drawHiresText(p, rect, "LANDSCAPE \(sim.landscape.landscapeStr) CONQUERED!", viewportW * 0.5, 110.0, col1, 32.0, .centerTop)
                Self.drawHiresText(p, rect, "REMAINING ENERGY BONUS: +\(sim.playerEnergy) LANDSCAPES", viewportW * 0.5, 180.0, col2, 20.0, .centerTop)
                Self.drawHiresText(p, rect, "NEXT LANDSCAPE: \(next)", viewportW * 0.5, 260.0, col3, 26.0, .centerTop)
                Self.drawHiresText(p, rect, "SECRET CODE: \(sim.nextSecretCode)", viewportW * 0.5, 320.0, col1, 30.0, .centerTop)
                if sim.usedTrainingOnLevel || sim.trainingMode {
                    Self.drawHiresText(p, rect, "TRAINING MODE — HIGH SCORE NOT RECORDED", viewportW * 0.5, 385.0, col3, 18.0, .centerTop)
                }
                Self.drawHiresText(p, rect, "PRESS SPACE OR RETURN TO ADVANCE TO NEXT LANDSCAPE", viewportW * 0.5, viewportH - 90.0, col2, 16.0, .centerTop)
            } else {
                fb.drawText("LANDSCAPE \(sim.landscape.landscapeStr) WON!", logicalW / 2, 36, col1, 2, true)
                fb.drawText("ENERGY SKIP: +\(sim.playerEnergy) LEVELS", logicalW / 2, 78, col2, 1, true)
                fb.drawText("NEXT: \(next)", logicalW / 2, 108, col3, 2, true)
                fb.drawText("SECRET CODE:", logicalW / 2, 144, col2, 1, true)
                fb.drawText(sim.nextSecretCode, logicalW / 2, 162, col1, 2, true)
                if sim.usedTrainingOnLevel || sim.trainingMode {
                    fb.drawText("TRAINING MODE - NO HIGH SCORE", logicalW / 2, 196, col3, 1, true)
                }
                fb.drawText("PRESS SPACE FOR NEXT LEVEL", logicalW / 2, logicalH - 22, col1, 1, true)
            }
        } else if hires {
            Self.drawHiresText(p, rect, "Y O U   H A V E   B E E N   A B S O R B E D", viewportW * 0.5, 140.0, col3, 28.0, .centerTop)
            Self.drawHiresText(p, rect, sim.gameOverReason, viewportW * 0.5, 220.0, col1, 18.0, .centerTop)
            Self.drawHiresText(p, rect, "LANDSCAPE \(sim.landscape.landscapeStr) SECRET CODE: \(sim.landscape.secretCode)", viewportW * 0.5, 280.0, col2, 18.0, .centerTop)
            Self.drawHiresText(p, rect, "PRESS SPACE TO RETRY LANDSCAPE   |   ESC FOR TITLE", viewportW * 0.5, viewportH - 90.0, col1, 16.0, .centerTop)
        } else {
            fb.drawText("ABSORBED!", logicalW / 2, 46, col3, 2, true)
            fb.drawText(String(sim.gameOverReason.prefix(35)), logicalW / 2, 92, col1, 1, true)
            fb.drawText("CODE FOR \(sim.landscape.landscapeStr): \(sim.landscape.secretCode)", logicalW / 2, 124, col2, 1, true)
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
        let s = rect.width / viewportW

        Self.drawHiresText(p, rect, "6502 ALGORITHM EXPERIMENT LAB — CRAMMOND'S SENTINEL ENGINE", viewportW * 0.5, 20.0, col1, 22.0, .centerTop)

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
                           mapX, mapY + Float(gridTiles) * (cell + 1.0) + 12.0, col2, 14.0, .leftTop)

        let rx: Float = 520
        let bpH = hiresBlueprint(labType).boundingHeight
        let lfsrHex = sim.lfsr.bytes.map { "0x" + padLeft(String($0, radix: 16, uppercase: true), 2, "0") }
        let info = [
            "LANDSCAPE NUMBER (BCD):  \(sim.landscape.landscapeStr) (0x\(zeroPad(sim.landscape.landscapeNum, 4)))",
            "8-DIGIT SECRET CODE:     \(sim.landscape.secretCode)",
            "TILE DATA MULTIPLIER:    \(sim.landscape.tileDataMultiplier) (RANGE 14..36)",
            "ENEMY COUNT:             \(sim.landscape.enemyCount) (PALETTE #\(sim.landscape.paletteIndex))",
            "40-BIT LFSR BYTES:       [\(lfsrHex.joined(separator: ", "))]",
            "INSPECTING OBJECT (1-7): \(labType.rawValue) = \(labType.name) (HEIGHT: \(String(format: "%.2f", bpH))H)",
        ]
        for (i, line) in info.enumerated() {
            Self.drawHiresText(p, rect, line, rx, 90.0 + Float(i) * 28.0, RGB(230, 235, 245), 14.0, .leftTop)
        }

        let preview = FRect.fromMinSize(Self.mapPt(rect, rx, 280.0), 440.0 * s, 380.0 * s)
        p.rectFilled(preview, 6, Color32(4, 6, 12))
        p.rectStroke(preview, 6, 2.0 * s, Self.c32(col1))

        let demo = WorldObject(999, labType, 0, 0, 0.0, labYaw)
        drawWorldObject(p, preview, demo, 0.5, 0.75, -1.95, 0.0, 1.0, -0.08, 0.996, 1024.0, 220.0 * (1024.0 / 440.0), 380.0 * (1024.0 / 440.0), pal)

        Self.drawHiresText(p, rect, "KEYS 1-7 : SELECT 3D OBJECT BLUEPRINT   |   N / P : NEXT / PREV LANDSCAPE   |   ESC / F3 : RETURN",
                           viewportW * 0.5, viewportH - 42.0, col1, 15.0, .centerTop)
    }
}

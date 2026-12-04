// Procedural landscape generation and the secret code engine.
// From RUST/src/landscape.rs (v1.0).

import Foundation

public let gridCorners = 32
public let gridTiles = 31
let boulderAltitudeStep = 1
public let landscape0000SecretCode = "06045387"

public enum ObjectType: Int, CaseIterable {
    case tree = 0, boulder, robot, meanie, sentry, sentinel, pedestal

    public var name: String {
        switch self {
        case .tree: return "TREE"
        case .boulder: return "BOULDER"
        case .robot: return "ROBOT"
        case .meanie: return "MEANIE"
        case .sentry: return "SENTRY"
        case .sentinel: return "SENTINEL"
        case .pedestal: return "PEDESTAL"
        }
    }

    public var energyValue: Int {
        switch self {
        case .tree: return 1
        case .boulder: return 2
        case .robot: return 3
        case .meanie: return 1
        case .sentry: return 4
        case .sentinel: return 4
        case .pedestal: return 0
        }
    }
}

public enum DitherMode { case none, materialize, absorb }

public struct WorldObject {
    public var objId: Int
    public var objType: ObjectType
    public var tx: Int
    public var tz: Int
    public var baseAltitude: Double
    public var yaw: Double
    public var pitch: Double = 0
    public var yawStep: Double = 20
    public var rotateTimer: Double = 12
    public var tacticTimer: Double = 18
    public var drainTimer: Double = 0
    public var ditherProgress: Double = 0
    public var ditherMode: DitherMode = .none
    public var targetLocked = false
    public var seeingPlayerTile = false
    public var seeingPlayerRobot = false
    public var meanieSourceTreeYaw: Double = 0

    public init(_ objId: Int, _ objType: ObjectType, _ tx: Int, _ tz: Int, _ baseAltitude: Double, _ yaw: Double) {
        self.objId = objId; self.objType = objType; self.tx = tx; self.tz = tz
        self.baseAltitude = baseAltitude; self.yaw = yaw
    }

    public var energyValue: Int { objType.energyValue }

    public var topAltitude: Double {
        switch objType {
        case .boulder: return baseAltitude + Double(boulderAltitudeStep)
        case .pedestal: return baseAltitude + 0.5
        default: return baseAltitude + 1.0
        }
    }
}

public struct TileInfo {
    public var tx: Int, tz: Int
    public var c00: Int, c10: Int, c01: Int, c11: Int
    public var baseAltitude: Int
    public var shape: UInt8
    public var packedByte: UInt8

    public var isFlat: Bool { shape == 0 }

    func heightAtLocal(_ u: Double, _ v: Double) -> Double {
        let uc = clampD(u, 0, 1), vc = clampD(v, 0, 1)
        let h0 = Double(c00) * (1.0 - uc) + Double(c10) * uc
        let h1 = Double(c01) * (1.0 - uc) + Double(c11) * uc
        return h0 * (1.0 - vc) + h1 * vc
    }
}

public struct LandscapeData {
    public var landscapeNum: Int
    public var landscapeStr: String
    public var secretCode: String
    public var tileDataMultiplier: Int
    public var enemyCount: Int
    public var paletteIndex: Int
    public var corners: [[Int]]
    public var tiles: [[TileInfo]]
    public var initialObjects: [WorldObject]
    public var playerStartTile: (Int, Int)
    public var playerStartYaw: Double
    public var sentinelTile: (Int, Int)
}

typealias Grid = [[Int]]

func emptyGrid(_ v: Int) -> Grid { Array(repeating: Array(repeating: v, count: gridCorners), count: gridCorners) }

func computeTileShape(_ c00: Int, _ c10: Int, _ c01: Int, _ c11: Int) -> (Int, UInt8, UInt8) {
    let base = min(min(c00, c10), min(c01, c11))
    let b0 = c00 > base ? 1 : 0
    let b1 = c10 > base ? 2 : 0
    let b2 = c01 > base ? 4 : 0
    let b3 = c11 > base ? 8 : 0
    let shape = UInt8(b0 | b1 | b2 | b3)
    let packed = (UInt8(truncatingIfNeeded: base & 0x0F) << 4) | (shape & 0x0F)
    return (base, shape, packed)
}

private func smoothTileDataAveraging(_ raw: Grid) -> Grid {
    var rowSmoothed = emptyGrid(0)
    for z in 0 ..< gridCorners {
        let row = raw[z]
        for x in 0 ..< gridCorners {
            let s = row[(x - 1) & 31] + row[x] + row[(x + 1) & 31] + row[(x + 2) & 31]
            rowSmoothed[z][x] = s >> 2
        }
    }
    var colSmoothed = emptyGrid(0)
    for x in 0 ..< gridCorners {
        for z in 0 ..< gridCorners {
            let s = rowSmoothed[(z - 1) & 31][x] + rowSmoothed[z][x] + rowSmoothed[(z + 1) & 31][x] + rowSmoothed[(z + 2) & 31][x]
            colSmoothed[z][x] = s >> 2
        }
    }
    return colSmoothed
}

private func scaleTileData(_ smoothed: Grid, _ multiplier: Int) -> Grid {
    let total = smoothed.reduce(0) { $0 + $1.reduce(0, +) }
    let center = divEuclid(total, gridCorners * gridCorners)
    var scaled = emptyGrid(1)
    for z in 0 ..< gridCorners {
        for x in 0 ..< gridCorners {
            let delta = smoothed[z][x] - center
            scaled[z][x] = clampI(6 + divEuclid(delta * multiplier, 72), 1, 11)
        }
    }
    return scaled
}

private func smoothTileCornersDespike(_ corners: Grid) -> Grid {
    var out = corners
    for z in 0 ..< gridCorners {
        for x in 0 ..< gridCorners {
            var maxN = Int.min, minN = Int.max
            if x > 0 { let v = out[z][x - 1]; maxN = max(maxN, v); minN = min(minN, v) }
            if x < gridCorners - 1 { let v = out[z][x + 1]; maxN = max(maxN, v); minN = min(minN, v) }
            if z > 0 { let v = out[z - 1][x]; maxN = max(maxN, v); minN = min(minN, v) }
            if z < gridCorners - 1 { let v = out[z + 1][x]; maxN = max(maxN, v); minN = min(minN, v) }
            let c = out[z][x]
            if c > maxN { out[z][x] = maxN } else if c < minN { out[z][x] = minN }
        }
    }
    return out
}

private func enforceUnitSlopeConstraint(_ corners: Grid) -> Grid {
    var out = corners
    for _ in 0 ..< 12 {
        var changed = false
        for z in 0 ..< gridCorners {
            for x in 0 ..< gridCorners {
                var c = out[z][x]
                for (nx, nz) in [(x + 1, z), (x, z + 1), (x + 1, z + 1), (x - 1, z + 1)] {
                    if nx >= 0 && nx < gridCorners && nz >= 0 && nz < gridCorners {
                        let nc = out[nz][nx]
                        if c - nc > 1 {
                            out[nz][nx] = c - 1
                            changed = true
                        } else if nc - c > 1 {
                            out[z][x] = nc - 1
                            c = out[z][x]
                            changed = true
                        }
                    }
                }
            }
        }
        if !changed { break }
    }
    return out
}

private func flatTileCount(_ g: Grid) -> Int {
    var count = 0
    for tz in 0 ..< gridTiles {
        for tx in 0 ..< gridTiles {
            let c00 = g[tz][tx]
            if c00 == g[tz][tx + 1] && c00 == g[tz + 1][tx] && c00 == g[tz + 1][tx + 1] { count += 1 }
        }
    }
    return count
}

private func stampFlatPlateaus(_ corners: Grid, _ lfsr: inout SeedLFSR) -> Grid {
    var out = corners
    var bestPeakAlt = -1, peakTx = 15, peakTz = 15
    for tz in 3 ..< (gridTiles - 3) {
        for tx in 3 ..< (gridTiles - 3) {
            let alt = out[tz][tx]
            if alt > bestPeakAlt { bestPeakAlt = alt; peakTx = tx; peakTz = tz }
        }
    }
    let targetPeakAlt = clampI(bestPeakAlt + 1, 8, 11)
    out[peakTz][peakTx] = targetPeakAlt
    out[peakTz][peakTx + 1] = targetPeakAlt
    out[peakTz + 1][peakTx] = targetPeakAlt
    out[peakTz + 1][peakTx + 1] = targetPeakAlt

    var flatCount = flatTileCount(out)
    var attempts = 0
    while flatCount < 55 && attempts < 80 {
        attempts += 1
        let tx = 1 + (lfsr.nextSeed0to30() % (gridTiles - 2))
        let tz = 1 + (lfsr.nextSeed0to30() % (gridTiles - 2))
        if abs(tx - peakTx) <= 2 && abs(tz - peakTz) <= 2 { continue }
        let alt = out[tz][tx]
        out[tz][tx + 1] = alt
        out[tz + 1][tx] = alt
        out[tz + 1][tx + 1] = alt
        flatCount = flatTileCount(out)
    }

    out = enforceUnitSlopeConstraint(out)
    let pAlt = max(max(out[peakTz][peakTx], out[peakTz][peakTx + 1]), max(out[peakTz + 1][peakTx], out[peakTz + 1][peakTx + 1]))
    out[peakTz][peakTx] = pAlt
    out[peakTz][peakTx + 1] = pAlt
    out[peakTz + 1][peakTx] = pAlt
    out[peakTz + 1][peakTx + 1] = pAlt
    return enforceUnitSlopeConstraint(out)
}

func computeEnemyCount(_ landscapeNum: Int, _ lfsr: inout SeedLFSR) -> Int {
    let rawSeed = Int(lfsr.nextSeedNumber())
    let maxForDecade = min((landscapeNum / 10) + 1, 8)
    if maxForDecade <= 1 { return 1 }
    var count = 1 + (rawSeed % maxForDecade)
    if landscapeNum >= 10 && count == 1 { count = 2 }
    return clampI(count, 1, 8)
}

public func generateLandscape(_ landscapeNumRaw: Int) -> LandscapeData {
    let landscapeNum = remEuclid(landscapeNumRaw, 10000)
    let landscapeStr = formatLandscapeNumber(landscapeNum)

    var lfsr = SeedLFSR(landscapeNum)
    for _ in 0 ..< 81 { lfsr.nextSeedNumber() }
    let tileDataMultiplier = lfsr.nextSeed0to22() + 14

    var raw = emptyGrid(0)
    for z in 0 ..< gridCorners {
        for x in 0 ..< gridCorners { raw[z][x] = Int(lfsr.nextSeedNumber()) }
    }
    let pass1 = smoothTileDataAveraging(raw)
    let pass2 = smoothTileDataAveraging(pass1)
    let scaled = scaleTileData(pass2, tileDataMultiplier)
    let despiked1 = smoothTileCornersDespike(scaled)
    let despiked2 = smoothTileCornersDespike(despiked1)
    let corners = stampFlatPlateaus(despiked2, &lfsr)

    var tiles: [[TileInfo]] = []
    var flatTiles: [TileInfo] = []
    tiles.reserveCapacity(gridTiles)
    for tz in 0 ..< gridTiles {
        var row: [TileInfo] = []
        for tx in 0 ..< gridTiles {
            let c00 = corners[tz][tx], c10 = corners[tz][tx + 1]
            let c01 = corners[tz + 1][tx], c11 = corners[tz + 1][tx + 1]
            let (base, shape, packed) = computeTileShape(c00, c10, c01, c11)
            let t = TileInfo(tx: tx, tz: tz, c00: c00, c10: c10, c01: c01, c11: c11, baseAltitude: base, shape: shape, packedByte: packed)
            if t.isFlat { flatTiles.append(t) }
            row.append(t)
        }
        tiles.append(row)
    }

    // Highest first; among equals, nearest the centre first (Rust: kb.cmp(&ka), stable).
    func key(_ t: TileInfo) -> (Int, Int) { (t.baseAltitude, -abs(t.tx - 15) - abs(t.tz - 15)) }
    let flatSorted = flatTiles.stableSorted { a, b in
        let ka = key(a), kb = key(b)
        return ka.0 != kb.0 ? ka.0 > kb.0 : ka.1 > kb.1
    }

    let enemyCount = computeEnemyCount(landscapeNum, &lfsr)
    let paletteIndex = (enemyCount - 1) & 0x07

    var occupied = Set<Int>()
    func k(_ x: Int, _ z: Int) -> Int { x * 1000 + z }
    var objects: [WorldObject] = []
    var nextObjId = 1

    let sentinelTile = flatSorted[0]
    let stx = sentinelTile.tx, stz = sentinelTile.tz
    let sAlt = Double(sentinelTile.baseAltitude)
    occupied.insert(k(stx, stz))

    let pedestal = WorldObject(nextObjId, .pedestal, stx, stz, sAlt, 0)
    let pedestalTop = pedestal.topAltitude
    nextObjId += 1
    objects.append(pedestal)

    let sentinelYaw = Double(lfsr.nextSeedNumber() & 0xFF)
    let sentinelDir = (lfsr.nextSeedNumber() & 1) == 0 ? 20.0 : -20.0
    var sentinelObj = WorldObject(nextObjId, .sentinel, stx, stz, pedestalTop, sentinelYaw)
    sentinelObj.yawStep = sentinelDir
    sentinelObj.rotateTimer = 12
    sentinelObj.tacticTimer = 16
    nextObjId += 1

    let rest = Array(flatSorted.dropFirst())
    var sentryCandidates = rest.filter { !occupied.contains(k($0.tx, $0.tz)) && $0.baseAltitude >= max(3, sentinelTile.baseAltitude - 4) }
    if sentryCandidates.count < enemyCount - 1 {
        sentryCandidates = rest.filter { !occupied.contains(k($0.tx, $0.tz)) }
    }

    var placedEnemies = [(stx, stz)]
    if enemyCount > 1 {
        for i in 1 ..< enemyCount {
            var chosen: TileInfo?
            for cand in sentryCandidates {
                if occupied.contains(k(cand.tx, cand.tz)) { continue }
                let minDist = placedEnemies.map { abs(cand.tx - $0.0) + abs(cand.tz - $0.1) }.min() ?? 99
                if minDist >= 5 { chosen = cand; break }
            }
            if chosen == nil {
                for cand in sentryCandidates where !occupied.contains(k(cand.tx, cand.tz)) { chosen = cand; break }
            }
            if let ch = chosen {
                occupied.insert(k(ch.tx, ch.tz))
                placedEnemies.append((ch.tx, ch.tz))
                let sYaw = Double(lfsr.nextSeedNumber() & 0xFF)
                let sStep = (lfsr.nextSeedNumber() & 1) == 0 ? 20.0 : -20.0
                var s = WorldObject(nextObjId, .sentry, ch.tx, ch.tz, Double(ch.baseAltitude), sYaw)
                s.yawStep = sStep
                s.rotateTimer = 10.0 + Double(i) * 2.0
                s.tacticTimer = 14.0 + Double(i)
                objects.append(s)
                nextObjId += 1
            }
        }
    }

    var lowCandidates = flatSorted.reversed().filter {
        !occupied.contains(k($0.tx, $0.tz)) && abs($0.tx - stx) + abs($0.tz - stz) >= 8
            && $0.baseAltitude <= max(2, sentinelTile.baseAltitude - 3)
    }
    if lowCandidates.isEmpty {
        lowCandidates = flatSorted.reversed().filter { !occupied.contains(k($0.tx, $0.tz)) }
    }
    let playerTile = lowCandidates.first ?? flatSorted[flatSorted.count - 1]
    let ptx = playerTile.tx, ptz = playerTile.tz
    occupied.insert(k(ptx, ptz))

    let initialPlayerYaw = atan2_256(Double(stx - ptx), Double(stz - ptz))
    let angleToPlayer = atan2_256(Double(ptx - stx), Double(ptz - stz))
    sentinelObj.yaw = remEuclid(angleToPlayer + 128.0, 256.0)
    objects.append(sentinelObj)

    objects.append(WorldObject(nextObjId, .robot, ptx, ptz, Double(playerTile.baseAltitude), initialPlayerYaw))
    nextObjId += 1

    var available = flatTiles.filter { !occupied.contains(k($0.tx, $0.tz)) }
    let targetTreeCount = min(available.count, 14 + Int(lfsr.nextSeedNumber()) % 10)
    for _ in 0 ..< targetTreeCount {
        if available.isEmpty { break }
        let idx = Int(lfsr.nextSeedNumber()) % available.count
        let t = available.remove(at: idx)
        occupied.insert(k(t.tx, t.tz))
        let treeYaw = Double(Int(lfsr.nextSeedNumber() & 0x03) * 64)
        objects.append(WorldObject(nextObjId, .tree, t.tx, t.tz, Double(t.baseAltitude), treeYaw))
        nextObjId += 1
    }

    let secretCode: String
    if landscapeNum == 0 {
        secretCode = landscape0000SecretCode
    } else {
        let b = (0 ..< 4).map { _ in lfsr.nextSeedAsBCD() }
        secretCode = b.map { padLeft(String($0, radix: 16, uppercase: true), 2, "0") }.joined()
    }

    return LandscapeData(landscapeNum: landscapeNum, landscapeStr: landscapeStr, secretCode: secretCode,
                         tileDataMultiplier: tileDataMultiplier, enemyCount: enemyCount, paletteIndex: paletteIndex,
                         corners: corners, tiles: tiles, initialObjects: objects, playerStartTile: (ptx, ptz),
                         playerStartYaw: initialPlayerYaw, sentinelTile: (stx, stz))
}

private var secretCodeCache: [Int: String] = [0: landscape0000SecretCode]
private let secretCodeLock = NSLock()

public func landscapeSecretCode(_ landscapeNum: Int) -> String {
    let n = remEuclid(landscapeNum, 10000)
    secretCodeLock.lock()
    if let c = secretCodeCache[n] { secretCodeLock.unlock(); return c }
    secretCodeLock.unlock()
    let code = generateLandscape(n).secretCode
    secretCodeLock.lock()
    secretCodeCache[n] = code
    secretCodeLock.unlock()
    return code
}

public func verifySecretCode(_ landscapeNum: Int, _ entered: String) -> Bool {
    entered.trimmingCharacters(in: .whitespacesAndNewlines) == landscapeSecretCode(remEuclid(landscapeNum, 10000))
}

// The landscapes and what stands on them, as the game uses them, and the secret codes.

import Foundation

public let gridCorners = 32
public let gridTiles = 31
/// How far things lift whatever stands on them, and the height of every robot's, sentry's and
/// the Sentinel's eyes above its feet, as on the BBC (SpawnObjectOnTile).
let boulderHeight = 0.5
let pedestalHeight = 1.0
let eyeHeightAboveSurface = 0.875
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
    /// The rest is an enemy's own: its three timers (see Enemies.swift), the energy it has taken
    /// and not put back, the robot it is after, its meanie, and the trees it has tried.
    public var rotateTimer = 0
    public var tacticTimer = 0
    public var drainTimer = 0
    public var stored = 0
    var target: Int?
    var meanie: Int?
    var meanieScan = 0
    var failTarget: Int?
    var fails = 0
    var drainScan = false
    public var ditherProgress: Double = 0
    public var ditherMode: DitherMode = .none
    public var targetLocked = false
    public var seeingPlayerTile = false
    public var seeingPlayerRobot = false

    public init(_ objId: Int, _ objType: ObjectType, _ tx: Int, _ tz: Int, _ baseAltitude: Double, _ yaw: Double) {
        self.objId = objId; self.objType = objType; self.tx = tx; self.tz = tz
        self.baseAltitude = baseAltitude; self.yaw = yaw
    }

    public var energyValue: Int { objType.energyValue }
    var isEnemy: Bool { objType == .sentinel || objType == .sentry }

    public var topAltitude: Double {
        switch objType {
        case .boulder: return baseAltitude + boulderHeight
        case .pedestal: return baseAltitude + pedestalHeight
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

/// The BBC's landscape of that number, as the game holds it.
public func generateLandscape(_ raw: Int) -> LandscapeData {
    let number = remEuclid(raw, 10000)
    let l = BBCLandscape(number)
    let tiles = (0 ..< gridTiles).map { z in
        (0 ..< gridTiles).map { x -> TileInfo in
            let c = l.corners
            let (base, shape, packed) = computeTileShape(c[z][x], c[z][x + 1], c[z + 1][x], c[z + 1][x + 1])
            return TileInfo(tx: x, tz: z, c00: c[z][x], c10: c[z][x + 1], c01: c[z + 1][x], c11: c[z + 1][x + 1],
                            baseAltitude: base, shape: shape, packedByte: packed)
        }
    }
    var objects: [WorldObject] = []
    var player = (0, 0), playerYaw = 0.0, sentinel = (0, 0)
    for (i, item) in l.items.enumerated() {
        var o = WorldObject(i + 1, item.type, item.x, item.z, Double(l.corners[item.z][item.x]), Double(item.yaw))
        switch item.type {
        case .sentinel:
            sentinel = (item.x, item.z)
            o.baseAltitude = objects[0].topAltitude
        case .robot: player = (item.x, item.z); playerYaw = o.yaw
        default: break
        }
        if item.yawStep != 0 { o.yawStep = Double(item.yawStep); o.tacticTimer = item.timer }
        objects.append(o)
    }
    return LandscapeData(landscapeNum: number, landscapeStr: formatLandscapeNumber(number), secretCode: l.secretCode,
                         tileDataMultiplier: l.multiplier, enemyCount: l.enemies, paletteIndex: (l.enemies - 1) & 7,
                         corners: l.corners, tiles: tiles, initialObjects: objects, playerStartTile: player,
                         playerStartYaw: playerYaw, sentinelTile: sentinel)
}

private var secretCodeCache: [Int: String] = [:]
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

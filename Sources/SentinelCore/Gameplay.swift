// The game itself: the player, the enemies' gaze, absorbing, creating, transfer, hyperspace.
// From RUST/src/gameplay.rs (v1.0).

import Foundation

let initialPlayerEnergy = 10
let trainingInitialEnergy = 25
let trainingDrainRate = 0.10
let goldenRobotEnergy = 15

public struct GazeHit {
    public var hitValid = false
    public var tx = -1
    public var tz = -1
    public var tileBaseAltitude = 0
    public var tileIsFlat = false
    public var stackTopAltitude = 0.0
    public var surfaceVisible = false
    public var topObject: WorldObject?
    public var hitRobot: WorldObject?
    public var hitPedestal: WorldObject?
    public var distance = 0.0
}

/// How much of the landscape the player sees, and so how the sights and panning feel.
public enum View {
    /// The BBC's screen is 20 of the 256 units of a full turn across, 28 degrees
    /// (thesentinel.bbcelite.com, "The projection system"). This is the slope to its edge.
    static let halfWidth = tan(10.0 / 128.0 * Double.pi)
    /// The sights at 1 (across, up) as a slope from straight ahead. They stop at 0.72 and 0.62,
    /// which covers the middle 80% of the screen, as the BBC's did.
    static let gainX = 0.8 * halfWidth / 0.72, gainY = 0.375 * halfWidth / 0.62
    /// How fast the sights cross the screen.
    static let sightsSpeedX = 0.75, sightsSpeedY = 1.35
    /// Panning, in 256ths of a turn and degrees a second; and when the sights push at their limit.
    static let panYaw = 24.0, panPitch = 20.0, pushYaw = 20.0, pushPitch = 12.0
    /// What a stick pushed all the way adds to those speeds, once over: panning, the sights going across, and the view as
    /// they push it. It goes with the square of the push, so small movements stay as fine as the keys'. All the way
    /// round takes 4 seconds, or 5 with the sights at the edge.
    static let panHaste = 1.7, sightsHaste = 0.6, pushHaste = 1.0
    /// Looking up and down goes as far as it did with the taller view of versions 1 and 2.
    static let lowestPitch = -62.0, highestPitch = 52.0
    /// The BBC measured pitch to three units above the bottom of the screen; this is from there to
    /// the middle, in units of 256 to a full turn, 16 lines of the screen to each.
    static let middlePitch = 9.4
    /// Every robot starts off at -11 on that scale, so looking very slightly down.
    static let startingPitch = (-11.0 + middlePitch) / 256.0 * 360.0
}

@inline(__always) func tileKey(_ x: Int, _ z: Int) -> Int { x &* 100_003 &+ z }

public final class SentinelGameplay {
    public var authenticFPS: Bool
    public var trainingMode: Bool
    public var usedTrainingOnLevel: Bool
    var trainingBoostGranted: Bool
    public var trainingDrainAccum = 0.0
    public var lfsr: SeedLFSR
    public var landscape: LandscapeData
    public var objects: [WorldObject] = []
    public var nextObjId = 1

    public var playerEnergy: Int
    public var playerRobotId = -1
    public var playerTx = 0
    public var playerTz = 0
    public var cameraYaw = 0.0
    public var cameraPitch = View.startingPitch

    public var sightsVisible = false
    public var sightsX = 0.0
    public var sightsY = 0.0

    public var exposureLevel = 0
    public var activeMeanieId: Int? { objects.first { $0.objType == .meanie }?.objId }
    /// As on the BBC, nothing stirs until the player takes, spends, turns about or jumps.
    public internal(set) var enemiesAwake = false
    var enemyClock = 0.0
    /// Left by enemies absorbed before they had put it back.
    var looseEnergy = 0
    public var statusMessage = ""
    public var statusTimer = 0.0

    public var levelWon = false
    public var gameOver = false
    public var gameOverReason = ""
    public var nextLandscapeNum = 0
    public var nextSecretCode = ""

    public var soundEvents: [String] = []
    public var lastGazeHit: GazeHit?

    public init(_ landscapeNum: Int, authenticFPS: Bool, trainingMode: Bool) {
        self.authenticFPS = authenticFPS
        self.trainingMode = trainingMode
        usedTrainingOnLevel = trainingMode
        trainingBoostGranted = trainingMode
        lfsr = SeedLFSR(landscapeNum)
        landscape = generateLandscape(landscapeNum)
        playerEnergy = trainingMode ? trainingInitialEnergy : initialPlayerEnergy
        loadLandscape(landscapeNum)
    }

    public func loadLandscape(_ raw: Int) {
        let n = remEuclid(raw, 10000)
        lfsr = SeedLFSR(n)
        for _ in 0 ..< 120 { lfsr.nextSeedNumber() }

        landscape = generateLandscape(n)
        objects = landscape.initialObjects
        nextObjId = (objects.map(\.objId).max() ?? 0) + 1

        usedTrainingOnLevel = trainingMode
        trainingBoostGranted = trainingMode
        trainingDrainAccum = 0
        playerEnergy = trainingMode ? trainingInitialEnergy : initialPlayerEnergy
        playerTx = landscape.playerStartTile.0
        playerTz = landscape.playerStartTile.1
        cameraYaw = landscape.playerStartYaw
        cameraPitch = View.startingPitch
        sightsVisible = false
        sightsX = 0
        sightsY = 0
        exposureLevel = 0
        enemiesAwake = false
        enemyClock = 0
        looseEnergy = 0
        levelWon = false
        gameOver = false
        gameOverReason = ""
        statusMessage = trainingMode ? "TRAINING MODE — LANDSCAPE \(landscape.landscapeStr)" : "LANDSCAPE \(landscape.landscapeStr)"
        statusTimer = 2.5

        playerRobotId = -1
        for o in objects where o.objType == .robot && o.tx == playerTx && o.tz == playerTz {
            playerRobotId = o.objId
            break
        }
        lastGazeHit = followGazeVector()
    }

    @discardableResult public func setTrainingMode(_ enabled: Bool) -> Bool {
        trainingMode = enabled
        if trainingMode {
            usedTrainingOnLevel = true
            if !trainingBoostGranted {
                playerEnergy += trainingInitialEnergy - initialPlayerEnergy
                trainingBoostGranted = true
            }
            setStatus("TRAINING MODE: +5 LIVES & 10% DRAIN (NO HIGH SCORE)", 3.0)
        } else {
            trainingDrainAccum = 0
            setStatus("TRAINING MODE OFF (STANDARD DRAIN)", 2.4)
        }
        return trainingMode
    }

    public func tile(_ tx: Int, _ tz: Int) -> TileInfo? {
        if tx >= 0 && tx < gridTiles && tz >= 0 && tz < gridTiles { return landscape.tiles[tz][tx] }
        return nil
    }

    public func objectsOnTile(_ tx: Int, _ tz: Int) -> [WorldObject] {
        objects.filter { $0.tx == tx && $0.tz == tz }.stableSorted { $0.baseAltitude < $1.baseAltitude }
    }

    public func topObjectOnTile(_ tx: Int, _ tz: Int) -> WorldObject? { objectsOnTile(tx, tz).last }

    public func stackSurfaceAltitude(_ tx: Int, _ tz: Int) -> Double {
        guard let t = tile(tx, tz) else { return 1.0 }
        var alt = Double(t.baseAltitude)
        for o in objectsOnTile(tx, tz) where o.objType == .boulder || o.objType == .pedestal {
            alt = o.topAltitude
        }
        return alt
    }

    func canTileAcceptNewObject(_ tx: Int, _ tz: Int) -> (Bool, Double) {
        guard let t = tile(tx, tz) else { return (false, 0) }
        if !t.isFlat { return (false, 0) }
        let objs = objectsOnTile(tx, tz)
        guard let top = objs.last else { return (true, Double(t.baseAltitude)) }
        if top.objType == .boulder || top.objType == .pedestal { return (true, top.topAltitude) }
        return (false, top.topAltitude)
    }

    public func playerStandingAltitude() -> Double {
        for o in objects where o.objId == playerRobotId { return o.baseAltitude }
        return tile(playerTx, playerTz).map { Double($0.baseAltitude) } ?? 1.0
    }

    public func playerEyeAltitude() -> Double { playerStandingAltitude() + eyeHeightAboveSurface }

    public func energyIcons() -> (Int, Int, Int, Int) {
        var rem = max(playerEnergy, 0)
        let golden = rem / goldenRobotEnergy
        rem %= goldenRobotEnergy
        let robots = rem / ObjectType.robot.energyValue
        rem %= ObjectType.robot.energyValue
        let boulders = rem / ObjectType.boulder.energyValue
        rem %= ObjectType.boulder.energyValue
        return (golden, robots, boulders, rem)
    }

    public func toggleSights() {
        sightsVisible.toggle()
        sightsX = 0
        sightsY = 0
        soundEvents.append(sightsVisible ? "sights_on" : "sights_off")
        lastGazeHit = followGazeVector()
    }

    public func uTurn() {
        cameraYaw = remEuclid(cameraYaw + 128.0, 256.0)
        syncPlayerRobotYaw()
        enemiesAwake = true
        soundEvents.append("u_turn")
        lastGazeHit = followGazeVector()
    }

    func syncPlayerRobotYaw() {
        if let i = objects.firstIndex(where: { $0.objId == playerRobotId }) { objects[i].yaw = cameraYaw }
    }

    /// `haste` is how far a stick is pushed each way, from 0 to 1; the keys have none.
    public func panOrMoveSights(_ yawInput: Double, _ pitchInput: Double, _ dt: Double, haste: (yaw: Double, pitch: Double) = (0, 0)) {
        if abs(yawInput) < 1e-4 && abs(pitchInput) < 1e-4 { return }
        let hasteX = haste.yaw * haste.yaw, hasteY = haste.pitch * haste.pitch
        if !sightsVisible {
            cameraYaw = remEuclid(cameraYaw + yawInput * View.panYaw * (1 + View.panHaste * hasteX) * dt, 256.0)
            cameraPitch = clampD(cameraPitch + pitchInput * View.panPitch * (1 + View.panHaste * hasteY) * dt, View.lowestPitch, View.highestPitch)
        } else {
            let pushYaw = View.pushYaw * (1 + View.pushHaste * hasteX), pushPitch = View.pushPitch * (1 + View.pushHaste * hasteY)
            sightsX += yawInput * View.sightsSpeedX * (1 + View.sightsHaste * hasteX) * dt
            sightsY += pitchInput * View.sightsSpeedY * dt
            if sightsX > 0.72 {
                let overflow = sightsX - 0.72
                sightsX = 0.72
                cameraYaw = remEuclid(cameraYaw + overflow * pushYaw, 256.0)
            } else if sightsX < -0.72 {
                let overflow = sightsX + 0.72
                sightsX = -0.72
                cameraYaw = remEuclid(cameraYaw + overflow * pushYaw, 256.0)
            }
            if sightsY > 0.62 {
                let overflow = sightsY - 0.62
                sightsY = 0.62
                cameraPitch = fminD(cameraPitch + overflow * pushPitch, View.highestPitch)
            } else if sightsY < -0.62 {
                let overflow = sightsY + 0.62
                sightsY = -0.62
                cameraPitch = fmaxD(cameraPitch + overflow * pushPitch, View.lowestPitch)
            }
        }
        syncPlayerRobotYaw()
        lastGazeHit = followGazeVector()
    }

    public func gazeDirection() -> (Double, Double, Double) {
        let rx: Double, ry: Double
        if sightsVisible {
            rx = sightsX * View.gainX
            ry = sightsY * View.gainY
        } else {
            rx = 0; ry = 0
        }
        let cz = 1.0
        let pitchRad = toRadians(cameraPitch)
        let sinP = sin(pitchRad), cosP = cos(pitchRad)
        let dy = ry * cosP + cz * sinP
        let rz = -ry * sinP + cz * cosP
        let sinY = sinAngle(cameraYaw), cosY = cosAngle(cameraYaw)
        let dx = rx * cosY + rz * sinY
        let dz = -rx * sinY + rz * cosY
        let norm = (dx * dx + dy * dy + dz * dz).squareRoot()
        if norm > 1e-8 { return (dx / norm, dy / norm, dz / norm) }
        return (0, 0, 1)
    }

    /// Whether the player can act on a tile.
    public func canSeeTileSurface(_ ttx: Int, _ ttz: Int) -> Bool {
        if ttx == playerTx && ttz == playerTz { return false }
        return canReach(ttx, ttz, from: (playerTx, playerTz), playerEyeAltitude())
    }

    /// As on the BBC, a tile or the tower has to be seen from above, but any side of a stack's
    /// top boulder will do, from however far below.
    func canReach(_ tx: Int, _ tz: Int, from a: (Int, Int), _ eye: Double) -> Bool {
        if tile(tx, tz) == nil { return false }
        let surface = stackSurfaceAltitude(tx, tz)
        let boulder = objectsOnTile(tx, tz).contains { $0.objType == .boulder }
        if !boulder && surface >= eye { return false }
        return rayClearBetween(Double(a.0) + 0.5, eye, Double(a.1) + 0.5,
                               Double(tx) + 0.5, surface + (boulder ? -boulderHeight / 2 : 0.05), Double(tz) + 0.5,
                               [tileKey(a.0, a.1), tileKey(tx, tz)])
    }

    func rayClearBetween(_ x0: Double, _ y0: Double, _ z0: Double, _ x1: Double, _ y1: Double, _ z1: Double,
                                 _ ignore: Set<Int>?) -> Bool {
        let dx = x1 - x0, dy = y1 - y0, dz = z1 - z0
        let horiz = hypot(dx, dz)
        if horiz < 0.25 { return true }
        let steps = max(asI32(horiz * 6.0), 8)
        if steps <= 1 { return true }
        for i in 1 ..< steps {
            let t = Double(i) / Double(steps)
            let rx = x0 + dx * t, ry = y0 + dy * t, rz = z0 + dz * t
            let tx = asI32(rx.rounded(.down)), tz = asI32(rz.rounded(.down))
            if let ig = ignore, ig.contains(tileKey(tx, tz)) { continue }
            guard let t2 = tile(tx, tz) else { return false }
            let u = rx - Double(tx), v = rz - Double(tz)
            let terrainH = t2.heightAtLocal(u, v)
            let radial = hypot(u - 0.5, v - 0.5)
            let stackH = (t2.isFlat && radial <= 0.41) ? stackSurfaceAltitude(tx, tz) : terrainH
            let obstacleH = fmaxD(terrainH, stackH)
            if ry < obstacleH - 0.04 { return false }
        }
        return true
    }

    public func followGazeVector() -> GazeHit {
        let (dirX, dirY, dirZ) = gazeDirection()
        let x0 = Double(playerTx) + 0.5
        let y0 = playerEyeAltitude()
        let z0 = Double(playerTz) + 0.5
        var hitRobot: WorldObject?
        var hitPedestal: WorldObject?
        let stepSize = 0.03
        let maxSteps = asI32(46.0 / stepSize)

        var step = 8
        while step < maxSteps {
            defer { step += 1 }
            var dist = Double(step) * stepSize
            var rx = x0 + dirX * dist
            var ry = y0 + dirY * dist
            var rz = z0 + dirZ * dist
            var tx = asI32(rx.rounded(.down)), tz = asI32(rz.rounded(.down))
            if tx < 0 || tx >= gridTiles || tz < 0 || tz >= gridTiles { break }
            if tx == playerTx && tz == playerTz { continue }

            var t = landscape.tiles[tz][tx]
            let u = rx - Double(tx), v = rz - Double(tz)
            let terrainH = t.heightAtLocal(u, v)
            var stackTop = stackSurfaceAltitude(tx, tz)
            var objs = objectsOnTile(tx, tz)
            var topObj = objs.last

            let radialDist = hypot(u - 0.5, v - 0.5)
            for o in objs {
                if o.objType == .robot && o.objId != playerRobotId {
                    if radialDist <= 0.36 && o.baseAltitude - 0.05 <= ry && ry <= o.topAltitude + 0.10 && hitRobot == nil {
                        hitRobot = o
                    }
                } else if o.objType == .pedestal && radialDist <= 0.44 && o.baseAltitude - 0.05 <= ry
                    && ry <= o.topAltitude + 0.15 && hitPedestal == nil {
                    hitPedestal = o
                }
            }

            if let top = topObj {
                let objRad = (top.objType == .boulder || top.objType == .pedestal) ? 0.41 : 0.35
                if radialDist <= objRad && top.baseAltitude <= ry && ry <= top.topAltitude
                    && canSeeTileSurface(tx, tz) {
                    return GazeHit(hitValid: true, tx: tx, tz: tz, tileBaseAltitude: t.baseAltitude, tileIsFlat: t.isFlat,
                                   stackTopAltitude: stackTop, surfaceVisible: true, topObject: top,
                                   hitRobot: hitRobot ?? (top.objType == .robot ? top : nil),
                                   hitPedestal: hitPedestal ?? (top.objType == .pedestal ? top : nil),
                                   distance: dist)
                }
            }

            let hitStackColumn = (stackTop > terrainH) && (radialDist <= 0.41) && (ry <= stackTop)
            let hitGround = ry <= terrainH
            if hitStackColumn || hitGround {
                if hitGround && !hitStackColumn && step > 8 {
                    var lo = Double(step - 1) * stepSize
                    var hi = dist
                    for _ in 0 ..< 7 {
                        let mid = 0.5 * (lo + hi)
                        let mx = x0 + dirX * mid, my = y0 + dirY * mid, mz = z0 + dirZ * mid
                        let mtx = asI32(mx.rounded(.down)), mtz = asI32(mz.rounded(.down))
                        if mtx >= 0 && mtx < gridTiles && mtz >= 0 && mtz < gridTiles {
                            let mh = landscape.tiles[mtz][mtx].heightAtLocal(mx - Double(mtx), mz - Double(mtz))
                            if my <= mh { hi = mid } else { lo = mid }
                        } else {
                            hi = mid
                        }
                    }
                    dist = hi
                    rx = x0 + dirX * dist
                    ry = y0 + dirY * dist
                    rz = z0 + dirZ * dist
                    _ = ry
                    tx = clampI(asI32(rx.rounded(.down)), 0, gridTiles - 1)
                    tz = clampI(asI32(rz.rounded(.down)), 0, gridTiles - 1)
                    t = landscape.tiles[tz][tx]
                    stackTop = stackSurfaceAltitude(tx, tz)
                    objs = objectsOnTile(tx, tz)
                    topObj = objs.last
                }
                let surfaceVis = t.isFlat && (y0 > stackTop) && (dirY < 0.0) && canSeeTileSurface(tx, tz)
                return GazeHit(hitValid: true, tx: tx, tz: tz, tileBaseAltitude: t.baseAltitude, tileIsFlat: t.isFlat,
                               stackTopAltitude: stackTop, surfaceVisible: surfaceVis, topObject: topObj,
                               hitRobot: hitRobot ?? (topObj?.objType == .robot ? topObj : nil),
                               hitPedestal: hitPedestal ?? (topObj?.objType == .pedestal ? topObj : nil),
                               distance: dist)
            }
        }

        if let robot = hitRobot {
            let rt = landscape.tiles[robot.tz][robot.tx]
            return GazeHit(hitValid: true, tx: robot.tx, tz: robot.tz, tileBaseAltitude: rt.baseAltitude, tileIsFlat: rt.isFlat,
                           stackTopAltitude: robot.baseAltitude, surfaceVisible: canSeeTileSurface(robot.tx, robot.tz),
                           topObject: robot, hitRobot: robot, hitPedestal: hitPedestal,
                           distance: hypot(Double(robot.tx - playerTx), Double(robot.tz - playerTz)))
        }
        return GazeHit()
    }

    @discardableResult public func aimAtTile(_ ttx: Int, _ ttz: Int, _ aimAtTopObject: Bool) -> GazeHit {
        let dx = (Double(ttx) + 0.5) - (Double(playerTx) + 0.5)
        let dz = (Double(ttz) + 0.5) - (Double(playerTz) + 0.5)
        let horiz = hypot(dx, dz)
        cameraYaw = atan2_256(dx, dz)
        sightsVisible = true
        sightsX = 0
        sightsY = 0
        let targetY: Double
        if aimAtTopObject, let top = topObjectOnTile(ttx, ttz) {
            targetY = (top.baseAltitude + top.topAltitude) * 0.5
        } else {
            let boulder = topObjectOnTile(ttx, ttz)?.objType == .boulder
            targetY = stackSurfaceAltitude(ttx, ttz) - (boulder ? boulderHeight / 2 : 0)
        }
        let dy = targetY - playerEyeAltitude()
        cameraPitch = horiz > 1e-5 ? toDegrees(atan2(dy, horiz)) : -10.0
        syncPlayerRobotYaw()
        let hit = followGazeVector()
        lastGazeHit = hit
        return hit
    }

    @discardableResult public func actionAbsorb() -> Bool {
        if !sightsVisible { setStatusSnd("SIGHTS REQUIRED (PRESS SPACE)", "error"); return false }
        let hit = followGazeVector()
        lastGazeHit = hit
        if !hit.hitValid || hit.tx < 0 { setStatusSnd("NO TARGET IN SIGHTS", "error"); return false }
        let objs = objectsOnTile(hit.tx, hit.tz)
        guard let target = objs.last else { setStatusSnd("NOTHING ON TILE TO ABSORB", "error"); return false }
        if target.objType == .pedestal { setStatusSnd("PEDESTAL CANNOT BE ABSORBED", "error"); return false }
        if !canSeeTileSurface(hit.tx, hit.tz) { setStatusSnd("CANNOT SEE TILE SURFACE", "error"); return false }
        let gain = target.energyValue
        playerEnergy += gain
        if let i = objects.firstIndex(where: { $0.objId == target.objId }) {
            looseEnergy += target.stored
            revertMeanie(of: i)
            objects.remove(at: i)
        }
        enemiesAwake = true
        soundEvents.append("absorb")
        setStatusSnd("ABSORBED \(target.objType.name) (+\(gain) ENERGY)", nil)
        lastGazeHit = followGazeVector()
        return true
    }

    @discardableResult public func actionCreate(_ objType: ObjectType) -> WorldObject? {
        if !sightsVisible { setStatusSnd("SIGHTS REQUIRED (PRESS SPACE)", "error"); return nil }
        let cost = objType.energyValue
        if playerEnergy < cost { setStatusSnd("INSUFFICIENT ENERGY (NEED \(cost))", "error"); return nil }
        let hit = followGazeVector()
        lastGazeHit = hit
        if !hit.hitValid || !hit.tileIsFlat { setStatusSnd("MUST TARGET A FLAT TILE", "error"); return nil }
        let (canPlace, baseAlt) = canTileAcceptNewObject(hit.tx, hit.tz)
        if !canPlace { setStatusSnd("TILE ALREADY OCCUPIED", "error"); return nil }
        if !canSeeTileSurface(hit.tx, hit.tz) {
            setStatusSnd("CANNOT SEE TILE SURFACE", "error")
            return nil
        }
        playerEnergy -= cost
        enemiesAwake = true
        var o = WorldObject(nextObjId, objType, hit.tx, hit.tz, baseAlt, remEuclid(cameraYaw + 128.0, 256.0))
        o.ditherProgress = 1.0
        o.ditherMode = .materialize
        nextObjId += 1
        objects.append(o)
        soundEvents.append("create")
        setStatusSnd("CREATED \(objType.name) (-\(cost) ENERGY)", nil)
        lastGazeHit = followGazeVector()
        return o
    }

    @discardableResult public func actionTransfer() -> Bool {
        if !sightsVisible { setStatusSnd("SIGHTS REQUIRED (PRESS SPACE)", "error"); return false }
        let hit = followGazeVector()
        lastGazeHit = hit
        if !hit.hitValid { setStatusSnd("NO ROBOT IN SIGHTS", "error"); return false }

        var targetRobot = hit.hitRobot
        if targetRobot == nil, let top = hit.topObject, top.objType == .robot { targetRobot = top }
        if targetRobot == nil, let top = hit.topObject, top.objType == .pedestal {
            if canSeeTileSurface(hit.tx, hit.tz) {
                completeLandscape()
                return true
            }
            setStatusSnd("CLIMB HIGHER TO REACH PEDESTAL", "error")
            return false
        }
        guard let target = targetRobot, target.objId != playerRobotId else {
            setStatusSnd("TARGET A ROBOT TO TRANSFER (Q)", "error")
            return false
        }

        playerRobotId = target.objId
        cameraPitch = View.startingPitch
        playerTx = target.tx
        playerTz = target.tz
        // The sights stay as they were, up or down, and go back to the middle
        sightsX = 0
        sightsY = 0
        losePlayer()
        soundEvents.append("transfer")
        if objectsOnTile(playerTx, playerTz).contains(where: { $0.objType == .pedestal }) {
            completeLandscape()
            return true
        }
        setStatusSnd("TRANSFERRED TO (\(playerTx), \(playerTz))", nil)
        lastGazeHit = followGazeVector()
        return true
    }

    @discardableResult public func actionHyperspace() -> Bool {
        let cost = ObjectType.robot.energyValue
        if playerEnergy < cost { setStatusSnd("NEED 3 ENERGY FOR HYPERSPACE", "error"); return false }
        // As on the BBC: no higher than where the player is now, unless there is nowhere else.
        guard let choice = freeTile(below: asI32(playerEyeAltitude()) + 1) else {
            setStatusSnd("NO FLAT TILE FOR HYPERSPACE", "error")
            return false
        }
        enemiesAwake = true
        playerEnergy -= cost
        var r = WorldObject(nextObjId, .robot, choice.tx, choice.tz, Double(choice.baseAltitude), cameraYaw)
        r.ditherProgress = 1.0
        r.ditherMode = .materialize
        nextObjId += 1
        objects.append(r)

        playerRobotId = r.objId
        cameraPitch = View.startingPitch
        playerTx = choice.tx
        playerTz = choice.tz
        sightsX = 0
        sightsY = 0
        losePlayer()
        soundEvents.append("hyperspace")
        setStatusSnd("HYPERSPACE TO ALTITUDE \(choice.baseAltitude)", nil)
        lastGazeHit = followGazeVector()
        return true
    }

    public func completeLandscape() {
        levelWon = true
        let cur = intToBCD16(landscape.landscapeNum)
        let skip = intToBCD16(clampI(playerEnergy, 1, 99))
        nextLandscapeNum = bcd16ToInt(adcBCD16(cur, skip))
        let next = generateLandscape(nextLandscapeNum)
        nextSecretCode = next.secretCode
        soundEvents.append("victory")
        setStatusSnd("LANDSCAPE \(landscape.landscapeStr) CONQUERED! NEXT: \(next.landscapeStr) CODE: \(nextSecretCode)", nil)
    }

    public func update(_ dt: Double) {
        if levelWon || gameOver { return }
        if statusTimer > 0 {
            statusTimer = fmaxD(statusTimer - dt, 0)
            if statusTimer == 0 { statusMessage = "" }
        }
        for i in objects.indices where objects[i].ditherProgress > 0 {
            objects[i].ditherProgress = fmaxD(objects[i].ditherProgress - dt * 2.5, 0)
            if objects[i].ditherProgress == 0 { objects[i].ditherMode = .none }
        }

        updateEnemies(dt)
    }

    public func setStatus(_ msg: String, _ duration: Double) {
        statusMessage = msg
        statusTimer = duration
    }

    func setStatusSnd(_ msg: String, _ sound: String?) {
        statusMessage = msg
        statusTimer = 2.4
        if let s = sound { soundEvents.append(s) }
    }
}

// The game itself: the player, the enemies' gaze, absorbing, creating, transfer, hyperspace.
// From RUST/src/gameplay.rs (v1.0).

import Foundation

let eyeHeightAboveSurface = 1.25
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

@inline(__always) private func tileKey(_ x: Int, _ z: Int) -> Int { x &* 100_003 &+ z }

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
    public var cameraPitch = -4.0

    public var sightsVisible = false
    public var sightsX = 0.0
    public var sightsY = 0.0

    public var exposureLevel = 0
    public var activeMeanieId: Int?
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
        cameraPitch = -4.0
        sightsVisible = false
        sightsX = 0
        sightsY = 0
        exposureLevel = 0
        activeMeanieId = nil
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
        soundEvents.append("u_turn")
        lastGazeHit = followGazeVector()
    }

    func syncPlayerRobotYaw() {
        if let i = objects.firstIndex(where: { $0.objId == playerRobotId }) { objects[i].yaw = cameraYaw }
    }

    public func panOrMoveSights(_ yawInput: Double, _ pitchInput: Double, _ dt: Double) {
        if abs(yawInput) < 1e-4 && abs(pitchInput) < 1e-4 { return }
        if !sightsVisible {
            cameraYaw = remEuclid(cameraYaw + yawInput * 46.0 * dt, 256.0)
            cameraPitch = clampD(cameraPitch + pitchInput * 32.0 * dt, -42.0, 35.0)
        } else {
            let sp = 1.15
            sightsX += yawInput * sp * dt
            sightsY += pitchInput * sp * dt
            if sightsX > 0.72 {
                let overflow = sightsX - 0.72
                sightsX = 0.72
                cameraYaw = remEuclid(cameraYaw + overflow * 36.0, 256.0)
            } else if sightsX < -0.72 {
                let overflow = sightsX + 0.72
                sightsX = -0.72
                cameraYaw = remEuclid(cameraYaw + overflow * 36.0, 256.0)
            }
            if sightsY > 0.62 {
                let overflow = sightsY - 0.62
                sightsY = 0.62
                cameraPitch = fminD(cameraPitch + overflow * 28.0, 35.0)
            } else if sightsY < -0.62 {
                let overflow = sightsY + 0.62
                sightsY = -0.62
                cameraPitch = fmaxD(cameraPitch + overflow * 28.0, -42.0)
            }
        }
        syncPlayerRobotYaw()
        lastGazeHit = followGazeVector()
    }

    public func gazeDirection() -> (Double, Double, Double) {
        let rx: Double, ry: Double
        if sightsVisible {
            rx = sightsX * (0.36 / 0.92)
            ry = sightsY * (0.34 * (248.0 / 256.0) / 0.92)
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

    public func canSeeTileSurface(_ ttx: Int, _ ttz: Int) -> Bool {
        if ttx == playerTx && ttz == playerTz { return false }
        if tile(ttx, ttz) == nil { return false }
        let eyeY = playerEyeAltitude()
        let surfaceY = stackSurfaceAltitude(ttx, ttz)
        if surfaceY >= eyeY { return false }
        let ignore: Set<Int> = [tileKey(playerTx, playerTz), tileKey(ttx, ttz)]
        return rayClearBetween(Double(playerTx) + 0.5, eyeY, Double(playerTz) + 0.5,
                               Double(ttx) + 0.5, surfaceY + 0.05, Double(ttz) + 0.5, ignore)
    }

    private func rayClearBetween(_ x0: Double, _ y0: Double, _ z0: Double, _ x1: Double, _ y1: Double, _ z1: Double,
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
                if radialDist <= objRad && top.baseAltitude <= ry && ry <= top.topAltitude && y0 > top.baseAltitude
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
            targetY = stackSurfaceAltitude(ttx, ttz)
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
        if playerEyeAltitude() <= target.baseAltitude { setStatusSnd("TOO LOW TO SEE TARGET BASE", "error"); return false }
        let ignore: Set<Int> = [tileKey(playerTx, playerTz), tileKey(hit.tx, hit.tz)]
        if !rayClearBetween(Double(playerTx) + 0.5, playerEyeAltitude(), Double(playerTz) + 0.5,
                            Double(hit.tx) + 0.5, target.baseAltitude + 0.05, Double(hit.tz) + 0.5, ignore) {
            setStatusSnd("TARGET BASE OCCLUDED", "error")
            return false
        }
        let gain = target.energyValue
        playerEnergy += gain
        objects.removeAll { $0.objId == target.objId }
        if activeMeanieId == target.objId { activeMeanieId = nil }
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
        if playerEyeAltitude() <= baseAlt || !canSeeTileSurface(hit.tx, hit.tz) {
            setStatusSnd("CANNOT SEE TILE SURFACE", "error")
            return nil
        }
        playerEnergy -= cost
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
        playerTx = target.tx
        playerTz = target.tz
        sightsVisible = false
        sightsX = 0
        sightsY = 0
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
        let currentAlt = playerStandingAltitude()
        var candidates: [TileInfo] = []
        for tz in 0 ..< gridTiles {
            for tx in 0 ..< gridTiles {
                if tx == playerTx && tz == playerTz { continue }
                let t = landscape.tiles[tz][tx]
                if t.isFlat && objectsOnTile(tx, tz).isEmpty && Double(t.baseAltitude) <= currentAlt { candidates.append(t) }
            }
        }
        if candidates.isEmpty {
            for tz in 0 ..< gridTiles {
                for tx in 0 ..< gridTiles {
                    let t = landscape.tiles[tz][tx]
                    if t.isFlat && objectsOnTile(tx, tz).isEmpty { candidates.append(t) }
                }
            }
        }
        if candidates.isEmpty { setStatusSnd("NO FLAT TILE FOR HYPERSPACE", "error"); return false }

        let idx = Int(lfsr.nextSeedNumber()) % candidates.count
        let choice = candidates[idx]
        playerEnergy -= cost
        var r = WorldObject(nextObjId, .robot, choice.tx, choice.tz, Double(choice.baseAltitude), cameraYaw)
        r.ditherProgress = 1.0
        r.ditherMode = .materialize
        nextObjId += 1
        objects.append(r)

        playerRobotId = r.objId
        playerTx = choice.tx
        playerTz = choice.tz
        sightsVisible = false
        sightsX = 0
        sightsY = 0
        exposureLevel = 0
        revertActiveMeanie()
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

    func checkEnemyGazeOnPlayer(_ enemy: WorldObject) -> (Bool, Bool) {
        let dx = (Double(playerTx) + 0.5) - (Double(enemy.tx) + 0.5)
        let dz = (Double(playerTz) + 0.5) - (Double(enemy.tz) + 0.5)
        let diff = abs(angleDiffS8(atan2_256(dx, dz), enemy.yaw))
        if diff > 16.0 { return (false, false) }
        let enemyEyeY = enemy.baseAltitude + eyeHeightAboveSurface
        let playerBaseY = playerStandingAltitude()
        let playerTopY = playerBaseY + 1.0
        let ignore: Set<Int> = [tileKey(enemy.tx, enemy.tz), tileKey(playerTx, playerTz)]
        var seesTile = false
        if enemyEyeY > playerBaseY {
            seesTile = rayClearBetween(Double(enemy.tx) + 0.5, enemyEyeY, Double(enemy.tz) + 0.5,
                                       Double(playerTx) + 0.5, playerBaseY + 0.05, Double(playerTz) + 0.5, ignore)
        }
        if seesTile { return (true, true) }
        let seesRobot = rayClearBetween(Double(enemy.tx) + 0.5, enemyEyeY, Double(enemy.tz) + 0.5,
                                        Double(playerTx) + 0.5, playerTopY - 0.05, Double(playerTz) + 0.5, ignore)
        return (false, seesRobot)
    }

    private func spawnMeanieNearPlayer() {
        if activeMeanieId != nil { return }
        var bestId: Int?
        var bestDist = 999.0
        for o in objects where o.objType == .tree {
            let d = hypot(Double(o.tx - playerTx), Double(o.tz - playerTz))
            if d >= 1.0 && d < bestDist && d <= 12.0 { bestDist = d; bestId = o.objId }
        }
        if let tid = bestId, let i = objects.firstIndex(where: { $0.objId == tid }) {
            objects[i].meanieSourceTreeYaw = objects[i].yaw
            objects[i].objType = .meanie
            objects[i].rotateTimer = 3.0
            activeMeanieId = tid
            soundEvents.append("meanie")
            setStatusSnd("WARNING: MEANIE DETECTED!", nil)
        }
    }

    private func revertActiveMeanie() {
        guard let mid = activeMeanieId else { return }
        for i in objects.indices where objects[i].objId == mid && objects[i].objType == .meanie {
            objects[i].objType = .tree
            objects[i].yaw = objects[i].meanieSourceTreeYaw
        }
        activeMeanieId = nil
    }

    private func spawnTreeFromDrainedEnergy() {
        var empty: [TileInfo] = []
        for tz in 0 ..< gridTiles {
            for tx in 0 ..< gridTiles {
                if tx == playerTx && tz == playerTz { continue }
                let t = landscape.tiles[tz][tx]
                if t.isFlat && objectsOnTile(tx, tz).isEmpty { empty.append(t) }
            }
        }
        if !empty.isEmpty {
            let idx = Int(lfsr.nextSeedNumber()) % empty.count
            let c = empty[idx]
            var tree = WorldObject(nextObjId, .tree, c.tx, c.tz, Double(c.baseAltitude), 0)
            tree.ditherProgress = 1.0
            tree.ditherMode = .materialize
            objects.append(tree)
            nextObjId += 1
        }
    }

    public func update(_ dt: Double) {
        if levelWon || gameOver { return }
        let ticks = dt * 12.5
        if statusTimer > 0 {
            statusTimer = fmaxD(statusTimer - dt, 0)
            if statusTimer == 0 { statusMessage = "" }
        }
        for i in objects.indices where objects[i].ditherProgress > 0 {
            objects[i].ditherProgress = fmaxD(objects[i].ditherProgress - dt * 2.5, 0)
            if objects[i].ditherProgress == 0 { objects[i].ditherMode = .none }
        }

        var maxExposure = 0
        let ids = objects.map(\.objId)
        var triggerMeanie = false
        var triggerHyperspace = false

        for oid in ids {
            guard let idx = objects.firstIndex(where: { $0.objId == oid }) else { continue }
            let otype = objects[idx].objType
            if otype == .sentinel || otype == .sentry {
                let (seesTile, seesRobot) = checkEnemyGazeOnPlayer(objects[idx])
                objects[idx].seeingPlayerTile = seesTile
                objects[idx].seeingPlayerRobot = seesRobot
                if seesTile {
                    maxExposure = max(maxExposure, 2)
                    objects[idx].targetLocked = true
                    objects[idx].drainTimer += ticks
                    if objects[idx].drainTimer >= 18.0 {
                        objects[idx].drainTimer -= 18.0
                        if trainingMode {
                            trainingDrainAccum = ((trainingDrainAccum + trainingDrainRate) * 10000.0).rounded() / 10000.0
                            if trainingDrainAccum >= 1.0 - 1e-6 {
                                trainingDrainAccum = fmaxD((((trainingDrainAccum - 1.0) * 10000.0).rounded()) / 10000.0, 0.0)
                                if playerEnergy > 0 {
                                    playerEnergy -= 1
                                    spawnTreeFromDrainedEnergy()
                                    soundEvents.append("drain")
                                    setStatusSnd("TRAINING MODE: 1 ENERGY DRAINED (10x SLOWER)", "error")
                                } else {
                                    gameOver = true
                                    gameOverReason = "ABSORBED BY \(otype.name) ON LANDSCAPE \(landscape.landscapeStr)"
                                    soundEvents.append("game_over")
                                    return
                                }
                            } else {
                                let pct = asI32((trainingDrainAccum * 100.0).rounded())
                                setStatusSnd("TRAINING MODE: GAZE DRAIN \(pct)% (10% RATE)", nil)
                            }
                        } else if playerEnergy > 0 {
                            playerEnergy -= 1
                            spawnTreeFromDrainedEnergy()
                            soundEvents.append("drain")
                            setStatusSnd("ENERGY DRAINED BY ENEMY GAZE!", "error")
                        } else {
                            gameOver = true
                            gameOverReason = "ABSORBED BY \(otype.name) ON LANDSCAPE \(landscape.landscapeStr)"
                            soundEvents.append("game_over")
                            return
                        }
                    }
                } else {
                    objects[idx].targetLocked = false
                    objects[idx].drainTimer = 0
                    if seesRobot {
                        maxExposure = max(maxExposure, 1)
                        objects[idx].tacticTimer -= ticks
                        if objects[idx].tacticTimer <= 0 {
                            objects[idx].tacticTimer = trainingMode ? 35.0 : 20.0
                            triggerMeanie = true
                        }
                    }
                    objects[idx].rotateTimer -= ticks
                    if objects[idx].rotateTimer <= 0 {
                        objects[idx].rotateTimer = 15.0
                        objects[idx].yaw = remEuclid(objects[idx].yaw + objects[idx].yawStep, 256.0)
                        soundEvents.append("enemy_step")
                    }
                }
            } else if otype == .meanie {
                maxExposure = max(maxExposure, 1)
                objects[idx].rotateTimer -= ticks
                if objects[idx].rotateTimer <= 0 {
                    objects[idx].rotateTimer = trainingMode ? 12.0 : 3.5
                    objects[idx].yaw = remEuclid(objects[idx].yaw + 20.0, 256.0)
                    soundEvents.append("meanie_step")
                    let dx = (Double(playerTx) + 0.5) - (Double(objects[idx].tx) + 0.5)
                    let dz = (Double(playerTz) + 0.5) - (Double(objects[idx].tz) + 0.5)
                    let diff = abs(angleDiffS8(atan2_256(dx, dz), objects[idx].yaw))
                    if diff <= 18.0 && playerEnergy >= 3 { triggerHyperspace = true }
                }
            }
        }

        if triggerMeanie { spawnMeanieNearPlayer() }
        if triggerHyperspace { actionHyperspace(); return }
        if maxExposure == 0 && activeMeanieId != nil { revertActiveMeanie() }
        exposureLevel = maxExposure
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

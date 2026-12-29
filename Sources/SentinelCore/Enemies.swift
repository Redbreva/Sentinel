// The Sentinel, the sentries and their meanies, by the BBC's rules, as documented on
// thesentinel.bbcelite.com ("Enemy tactics", "Enemy timers and state variables"): the same
// steps in the same order, and the same waits. Timers count down once every 0.06 seconds
// and have run out at 1; 0 means not in use.

import Foundation

/// What one object can see of another.
struct Sight {
    /// How far to its right, or left if negative, in 256ths of a turn.
    var turn: Double
    var tile = false, head = false
    /// A tree stands in the way of the head. Robots are not noticed behind trees.
    var treeInFront = false

    var any: Bool { tile || head }
}

extension SentinelGameplay {
    static let enemyTick = 0.06
    private static let nextLook = 4, drainEvery = 30, beforeDraining = 120, turnEvery = 200
    private static let firstMeanieTurn = 50, meanieTurnEvery = 10

    /// Half the width of what an enemy sees: as much as the player does.
    private static let gaze = 10.0
    /// And when it picks a tree to make a meanie of.
    private static let wideGaze = 20.0

    private func index(_ id: Int?) -> Int? { objects.firstIndex { $0.objId == id } }

    /// Oldest first, the order the BBC goes through them.
    private var idsInOrder: [Int] { objects.map(\.objId).sorted() }

    func updateEnemies(_ dt: Double) {
        guard enemiesAwake else { return }
        enemyClock += dt
        while enemyClock >= Self.enemyTick, !gameOver, !levelWon {
            enemyClock -= Self.enemyTick
            for i in objects.indices where objects[i].isEnemy {
                if objects[i].tacticTimer > 1 { objects[i].tacticTimer -= 1 }
                if objects[i].drainTimer > 1 { objects[i].drainTimer -= 1 }
                if objects[i].rotateTimer > 1 { objects[i].rotateTimer -= 1 }
            }
            for id in idsInOrder {
                guard let i = index(id), objects[i].isEnemy, objects[i].tacticTimer < 2, !gameOver else { continue }
                objects[i].tacticTimer = Self.nextLook
                act(i)
            }
            if looseEnergy > 0, plantTree() { looseEnergy -= 1 }
        }
        exposureLevel = objects.reduce(0) { max($0, $1.seeingPlayerTile ? 2 : $1.seeingPlayerRobot || $1.objType == .meanie ? 1 : 0) }
    }

    // MARK: One enemy's turn

    private func act(_ i: Int) {
        if let meanie = index(objects[i].meanie) { return runMeanie(meanie, for: i) }
        objects[i].meanie = nil

        if objects[i].stored > 0, plantTree() { objects[i].stored -= 1; return }

        if objects[i].drainScan {
            if let t = somethingToDrain(for: i) {
                objects[i].meanieScan = 0
                return drainThing(t, by: i)
            }
            objects[i].drainScan = false
        }

        see(i, nil)
        if objects[i].drainTimer != 0 {
            if let t = index(objects[i].target), objects[t].objType == .robot {
                let sight = look(from: i, to: t, Self.gaze)
                if sight.any { return pursue(t, sight, by: i) }
            }
            objects[i].drainTimer = 0
        }

        var headOnly: (Int, Sight)?
        for id in idsInOrder {
            guard let t = index(id), objects[t].objType == .robot else { continue }
            let sight = look(from: i, to: t, Self.gaze)
            if sight.treeInFront { continue }
            if sight.tile { return pursue(t, sight, by: i) }
            if sight.head, id == playerRobotId { headOnly = (t, sight) }
        }
        if let (t, sight) = headOnly, objects[i].failTarget != playerRobotId {
            forgetMeanies(i)
            return pursue(t, sight, by: i)
        }

        objects[i].drainTimer = 0
        if let t = somethingToDrain(for: i) { return drainThing(t, by: i) }

        if objects[i].rotateTimer < 2 {
            objects[i].yaw = remEuclid(objects[i].yaw + objects[i].yawStep, 256)
            objects[i].rotateTimer = Self.turnEvery
            forgetMeanies(i)
            soundEvents.append("enemy_step")
        }
    }

    /// An enemy waits seven seconds after first seeing a robot. Then it drains it if it can see
    /// the tile it stands on, and sends a meanie if it can see only its head.
    private func pursue(_ t: Int, _ sight: Sight, by i: Int) {
        objects[i].target = objects[t].objId
        if objects[t].objId == playerRobotId { see(i, sight) }
        if objects[i].drainTimer == 0 {
            objects[i].drainTimer = Self.beforeDraining
        } else if objects[i].drainTimer > 1 {
            return
        } else if sight.tile {
            objects[i].tacticTimer = Self.drainEvery
            if objects[t].objId == playerRobotId { drainPlayer(by: i) } else { drainThing(t, by: i) }
        } else if makeMeanie(for: i, near: t) {
            objects[i].tacticTimer = Self.firstMeanieTurn
        } else {
            objects[i].fails += 1
            objects[i].failTarget = objects[i].target
            if objects[i].fails < 2 { objects[i].drainScan = true } else { objects[i].drainTimer = 0 }
        }
    }

    private func see(_ i: Int, _ sight: Sight?) {
        objects[i].seeingPlayerTile = sight?.tile ?? false
        objects[i].seeingPlayerRobot = sight?.any ?? false
        objects[i].targetLocked = objects[i].seeingPlayerTile
    }

    /// The player has gone to another robot, which no enemy has seen yet.
    func losePlayer() {
        for i in objects.indices { see(i, nil) }
        exposureLevel = 0
    }

    /// How near the player is to being drained, from 0 for unseen to 1 for being drained: what the controller's rumble
    /// follows. It is above 0 whenever the scanner shows something, and climbs through an enemy's seven seconds' wait. With only
    /// the player's head in sight, or with a meanie about, it goes no higher than a half.
    public var scan: Double {
        objects.reduce(0) { most, o in
            if o.objType == .meanie { return fmaxD(most, 0.5) }
            guard o.seeingPlayerRobot else { return most }
            let waited = o.drainTimer == 0 ? 0 : Double(Self.beforeDraining - o.drainTimer) / Double(Self.beforeDraining - 1)
            return fmaxD(most, o.seeingPlayerTile ? 0.2 + 0.8 * waited : 0.12 + 0.38 * waited)
        }
    }

    // MARK: Draining

    private func drainPlayer(by i: Int) {
        if trainingMode {
            trainingDrainAccum = ((trainingDrainAccum + trainingDrainRate) * 10000.0).rounded() / 10000.0
            if trainingDrainAccum < 1.0 - 1e-6 {
                setStatusSnd("TRAINING MODE: GAZE DRAIN \(asI32((trainingDrainAccum * 100.0).rounded()))% (10% RATE)", nil)
                return
            }
            trainingDrainAccum = 0
        }
        if playerEnergy <= 0 { return lose("ABSORBED BY \(objects[i].objType.name)") }
        playerEnergy -= 1
        objects[i].stored += 1
        soundEvents.append("drain")
        setStatusSnd(trainingMode ? "TRAINING MODE: 1 ENERGY DRAINED (10x SLOWER)" : "ENERGY DRAINED BY ENEMY GAZE!", "error")
    }

    /// A robot becomes a boulder, a boulder a tree, and a tree nothing.
    private func drainThing(_ t: Int, by i: Int) {
        objects[i].tacticTimer = Self.drainEvery
        objects[i].stored += 1
        if objects[t].objType == .robot { objects[i].drainTimer = 0 }
        switch objects[t].objType {
        case .robot: objects[t].objType = .boulder
        case .boulder: objects[t].objType = .tree
        default:
            objects.remove(at: t)
            return
        }
        objects[t].ditherProgress = 1
        objects[t].ditherMode = .materialize
    }

    /// A bare boulder, or a tree or boulder on top of another, whose foot the enemy can see.
    private func somethingToDrain(for i: Int) -> Int? {
        for id in idsInOrder {
            guard let o = index(id) else { continue }
            let stacked = objectsOnTile(objects[o].tx, objects[o].tz).first?.objId != id
            guard objects[o].objType == .boulder || stacked,
                  let top = topObjectOnTile(objects[o].tx, objects[o].tz), top.objType == .tree || top.objType == .boulder,
                  let t = index(top.objId), look(from: i, to: t, Self.gaze).tile else { continue }
            return t
        }
        return nil
    }

    /// Energy taken goes back to the land as trees, lower than every enemy if there is room.
    private func plantTree() -> Bool {
        let lowest = landscape.initialObjects.filter { $0.objType == .sentry || $0.objType == .pedestal }.map(\.baseAltitude).min() ?? 12
        guard let t = freeTile(below: asI32(lowest)) else { return false }
        var tree = WorldObject(nextObjId, .tree, t.tx, t.tz, Double(t.baseAltitude), Double(lfsr.next()))
        tree.ditherProgress = 1
        tree.ditherMode = .materialize
        objects.append(tree)
        nextObjId += 1
        return true
    }

    /// Any flat, empty tile lower than that; after every 255 misses, a level higher will do.
    func freeTile(below limit: Int) -> TileInfo? {
        var limit = limit, tries = 0
        while true {
            tries += 1
            if tries % 256 == 0 {
                limit += 1
                if limit >= 12 { return nil }
            }
            let x = lfsr.upTo30(), z = lfsr.upTo30(), t = landscape.tiles[z][x]
            if t.isFlat, t.baseAltitude < limit, objectsOnTile(x, z).isEmpty { return t }
        }
    }

    // MARK: Meanies

    private func forgetMeanies(_ i: Int) {
        objects[i].meanie = nil
        objects[i].failTarget = nil
        objects[i].fails = 0
        objects[i].meanieScan = 0
    }

    /// The first tree the enemy can see, not tried before, within ten tiles of the robot.
    private func makeMeanie(for i: Int, near t: Int) -> Bool {
        for id in idsInOrder where id >= objects[i].meanieScan {
            objects[i].meanieScan = id + 1
            guard let m = index(id), objects[m].objType == .tree, abs(objects[m].tx - objects[t].tx) < 10,
                  abs(objects[m].tz - objects[t].tz) < 10, look(from: i, to: m, Self.wideGaze).tile else { continue }
            objects[m].objType = .meanie
            objects[m].ditherProgress = 1
            objects[m].ditherMode = .materialize
            objects[i].meanie = id
            soundEvents.append("meanie")
            setStatusSnd("WARNING: MEANIE DETECTED!", nil)
            return true
        }
        return false
    }

    /// It turns towards the robot. Once it faces the player and can see them, off they go.
    private func runMeanie(_ m: Int, for i: Int) {
        guard let t = index(objects[i].target), objects[t].objType == .robot else {
            objects[i].drainTimer = 0
            return revertMeanie(of: i)
        }
        let sight = look(from: m, to: t, Self.gaze)
        if abs(sight.turn) > Self.gaze {
            objects[m].yaw = remEuclid(objects[m].yaw + (sight.turn > 0 ? 8 : -8), 256)
            objects[i].tacticTimer = Self.meanieTurnEvery * (trainingMode ? 3 : 1)
            soundEvents.append("meanie_step")
        } else if objects[t].objId != playerRobotId {
            objects[i].drainTimer = 0
            revertMeanie(of: i)
        } else if !sight.any {
            revertMeanie(of: i)
        } else if playerEnergy < ObjectType.robot.energyValue {
            lose("HYPERSPACED BY A MEANIE")
        } else {
            actionHyperspace()
        }
    }

    func revertMeanie(of i: Int) {
        if let m = index(objects[i].meanie), objects[m].objType == .meanie { objects[m].objType = .tree }
        objects[i].meanie = nil
    }

    private func lose(_ how: String) {
        gameOver = true
        gameOverReason = "\(how) ON LANDSCAPE \(landscape.landscapeStr)"
        soundEvents.append("game_over")
    }

    // MARK: Seeing

    func look(from i: Int, to t: Int, _ gaze: Double) -> Sight {
        let a = objects[i], b = objects[t]
        let ax = Double(a.tx) + 0.5, az = Double(a.tz) + 0.5, bx = Double(b.tx) + 0.5, bz = Double(b.tz) + 0.5
        let eye = a.baseAltitude + eyeHeightAboveSurface
        var sight = Sight(turn: angleDiffS8(atan2_256(bx - ax, bz - az), a.yaw))
        if abs(sight.turn) > gaze { return sight }
        let ignore: Set<Int> = [tileKey(a.tx, a.tz), tileKey(b.tx, b.tz)]
        sight.tile = canReach(b.tx, b.tz, from: (a.tx, a.tz), eye)
        if b.objType == .robot {
            let head = b.baseAltitude + eyeHeightAboveSurface
            sight.head = rayClearBetween(ax, eye, az, bx, head, bz, ignore)
            sight.treeInFront = objects.contains { o in
                guard o.objType == .tree, !ignore.contains(tileKey(o.tx, o.tz)) else { return false }
                let dx = bx - ax, dz = bz - az, ox = Double(o.tx) + 0.5, oz = Double(o.tz) + 0.5
                let along = ((ox - ax) * dx + (oz - az) * dz) / (dx * dx + dz * dz)
                let below = o.topAltitude - (eye + (head - eye) * along)
                return along > 0 && along < 1 && below > 0 && below < 1
                    && hypot(ax + dx * along - ox, az + dz * along - oz) < 0.3 * below
            }
        }
        return sight
    }
}

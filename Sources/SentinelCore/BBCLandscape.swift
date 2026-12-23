// The BBC's own 10,000 landscapes: the original's steps, in its order, on its own stream of
// seed numbers, as documented on thesentinel.bbcelite.com ("Generating the landscape",
// "Adding enemies and trees to the landscape", "The landscape secret code"). The secret code
// is the end of the same stream, so a code that matches the original's proves every step.

import Foundation

struct BBCLandscape {
    struct Item {
        var type: ObjectType, x: Int, z: Int, yaw: Int
        /// Enemies only: the turn they make each time, and the first wait of their tactics timer.
        var yawStep = 0, timer = 0
    }

    private(set) var multiplier = 24
    private(set) var enemies = 1
    /// Altitudes 1 to 11 of the 32x32 tile corners, [z][x].
    private(set) var corners = Array(repeating: Array(repeating: 0, count: 32), count: 32)
    /// In the order the original spawns them: tower, Sentinel, sentries, player, trees.
    private(set) var items: [Item] = []
    private(set) var secretCode = ""

    private var seeds: SeedLFSR
    private var taken = Set<Int>()

    init(_ number: Int) {
        seeds = SeedLFSR(number)
        for _ in 0 ..< 81 { _ = seeds.next() }
        if number != 0 { multiplier = seeds.upTo22() + 14 }
        for z in stride(from: 31, through: 0, by: -1) {
            for x in stride(from: 31, through: 0, by: -1) { corners[z][x] = seeds.next() }
        }
        smooth(Self.average)
        for z in 0 ..< 32 {
            for x in 0 ..< 32 { corners[z][x] = min(max((multiplier * (corners[z][x] - 128)) >> 8 + 6, 0) + 1, 11) }
        }
        smooth(Self.trimSpikes)
        let lowestEnemy = placeEnemies(number)
        placePlayerAndTrees(number, lowestEnemy)
        // The code is the 39th to 42nd numbers after the last tree.
        for _ in 0 ..< 38 { _ = seeds.next() }
        secretCode = (0 ..< 4).map { _ in seeds.digits() }.joined()
    }

    // MARK: The land

    /// Twice over: every row from the back, then every column from the right.
    private mutating func smooth(_ strip: ([Int]) -> [Int]) {
        for _ in 0 ..< 2 {
            for z in stride(from: 31, through: 0, by: -1) { corners[z] = strip(corners[z]) }
            for x in stride(from: 31, through: 0, by: -1) {
                let s = strip(corners.map { $0[x] })
                for z in 0 ..< 32 { corners[z][x] = s[z] }
            }
        }
    }

    /// Each corner the average of itself and the next three, wrapping round.
    private static func average(_ line: [Int]) -> [Int] {
        var s = line + line.prefix(3)
        for i in 0 ..< 32 { s[i] = (s[i] + s[i + 1] + s[i + 2] + s[i + 3]) >> 2 }
        return Array(s.prefix(32))
    }

    /// Each corner standing above or below both its neighbours brought to the nearer of them.
    private static func trimSpikes(_ line: [Int]) -> [Int] {
        var s = line + line.prefix(3)
        for i in stride(from: 31, through: 0, by: -1) {
            let here = s[i + 1], a = s[i], b = s[i + 2]
            if here > a, here > b { s[i + 1] = max(a, b) } else if here < a, here < b { s[i + 1] = min(a, b) }
        }
        return Array(s.prefix(32))
    }

    private func isFlat(_ x: Int, _ z: Int) -> Bool {
        let a = corners[z][x]
        return a == corners[z][x + 1] && a == corners[z + 1][x] && a == corners[z + 1][x + 1]
    }

    // MARK: What stands on it

    /// Every object takes a seed number for the way it faces.
    private mutating func spawn(_ type: ObjectType, _ x: Int, _ z: Int) {
        taken.insert(z * 32 + x)
        items.append(Item(type: type, x: x, z: z, yaw: (seeds.next() & 0xF8 + 96) & 0xFF))
    }

    /// One to eight, more likely more as the landscapes go up, and no more than the first
    /// hundred landscapes allow.
    private mutating func enemyCount(_ number: Int) -> Int {
        if number == 0 { return 1 }
        while true {
            let a = UInt8(seeds.next())
            let zeros = a << 1 == 0 ? 7 : (a << 1).leadingZeroBitCount
            let n = (a & 0x80 != 0 ? ~zeros : zeros) + number / 1000 + 2
            if (0 ..< 8).contains(n) { return min(n + 1, number >= 100 ? 8 : min(8, 1 + number / 10)) }
        }
    }

    /// The enemies go on the highest flat tiles, one to a 4x4 block and none in the blocks next
    /// to it. Returns the altitude of the lowest.
    private mutating func placeEnemies(_ number: Int) -> Int {
        let wanted = enemyCount(number)
        var top = Array(repeating: 0, count: 64), at = Array(repeating: (0, 0), count: 64)
        for b in 0 ..< 64 {
            for z in b / 8 * 4 ..< min(b / 8 * 4 + 4, 31) {
                for x in b % 8 * 4 ..< min(b % 8 * 4 + 4, 31) where isFlat(x, z) && corners[z][x] >= top[b] {
                    top[b] = corners[z][x]
                    at[b] = (x, z)
                }
            }
        }
        var altitude = top.max() ?? 0
        enemies = 0
        while enemies < wanted {
            var blocks: [Int] = []
            while altitude > 0 {
                blocks = (0 ..< 64).reversed().filter { top[$0] == altitude }
                if !blocks.isEmpty { break }
                altitude -= 1
            }
            if blocks.isEmpty { break }
            let mask = 0xFF >> UInt8(blocks.count).leadingZeroBitCount
            var pick: Int
            repeat { pick = seeds.next() & mask } while pick >= blocks.count
            let b = blocks[pick], (x, z) = at[b]
            for d in [-9, -8, -7, -1, 0, 1, 7, 8, 9] where (0 ..< 64).contains(b + d) { top[b + d] = 0 }
            if enemies == 0 { spawn(.pedestal, x, z) }
            spawn(enemies == 0 ? .sentinel : .sentry, x, z)
            let a = seeds.next()
            items[items.count - 1].yawStep = a & 1 == 0 ? 20 : -20
            items[items.count - 1].timer = (a >> 1) & 63 | 5
            enemies += 1
        }
        return altitude
    }

    /// On a flat, empty tile below an altitude that creeps up after every 255 misses.
    private mutating func spawn(_ type: ObjectType, below limit: Int) -> Bool {
        var limit = limit, tries = 0
        while true {
            tries += 1
            if tries % 256 == 0 {
                limit += 1
                if limit >= 12 { return false }
            }
            let x = seeds.upTo30(), z = seeds.upTo30()
            if taken.contains(z * 32 + x) || !isFlat(x, z) || corners[z][x] >= limit { continue }
            spawn(type, x, z)
            return true
        }
    }

    private mutating func placePlayerAndTrees(_ number: Int, _ lowestEnemy: Int) {
        if number == 0 { spawn(.robot, 8, 17) } else { while !spawn(.robot, below: min(6, lowestEnemy)) {} }
        for _ in 0 ..< min(48 - 3 * enemies, seeds.upTo22() + 10) {
            if !spawn(.tree, below: lowestEnemy) { break }
        }
    }
}

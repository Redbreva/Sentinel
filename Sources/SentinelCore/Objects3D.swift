// The Classic figures, after the BBC's. The Hi-Res ones are made in Blender (see Blender/ and
// SceneRenderer.swift).

import Foundation

public struct RGB: Equatable, Hashable {
    public var r: UInt8, g: UInt8, b: UInt8
    public init(_ r: UInt8, _ g: UInt8, _ b: UInt8) { self.r = r; self.g = g; self.b = b }
}

struct PolarVertex {
    var yawOffset: Double, radius: Double, height: Double
    init(_ y: Double, _ r: Double, _ h: Double) { yawOffset = y; radius = r; height = h }
}

struct ObjectPolygon {
    var vertexIndices: [Int]
    var colourRole: UInt8

    static func bbc(_ idx: [Int], _ role: UInt8) -> ObjectPolygon {
        ObjectPolygon(vertexIndices: idx, colourRole: role)
    }
}

public struct ObjectBlueprint {
    let objType: ObjectType
    let name: String
    let vertices: [PolarVertex]
    let polygons: [ObjectPolygon]

    func worldVertices(_ cx: Double, _ baseY: Double, _ cz: Double, _ yaw256: Double) -> [(Double, Double, Double)] {
        vertices.map { pv in
            if pv.radius == 0.0 { return (cx, baseY + pv.height, cz) }
            let ang = remEuclid(yaw256 + pv.yawOffset, 256.0)
            return (cx + pv.radius * sinAngle(ang), baseY + pv.height, cz + pv.radius * cosAngle(ang))
        }
    }
}

// MARK: - Classic models

/// A Classic figure: a few blocks, each a slice of a tapering column, coloured by which way the
/// side faces. Colours are the BBC's 0 to 3: blue, black and the landscape's own two.
private struct Blocks {
    private var vertices: [PolarVertex] = []
    private var polygons: [ObjectPolygon] = []

    /// Half its width and depth, how high, and how far forward of the middle.
    struct Slice {
        var w: Double, d: Double, h: Double, z: Double
        init(_ w: Double, _ d: Double, _ h: Double, _ z: Double = 0) { self.w = w; self.d = d; self.h = h; self.z = z }
    }

    /// `sides` are the colours of the front, one side, the back and the other side; with
    /// `corner` colours too, the corners are cut off, by `cut` of the width.
    mutating func block(_ a: Slice, _ b: Slice, x: Double = 0, sides: [UInt8], top: UInt8? = nil, corner: UInt8? = nil, cut: Double = 0.4) {
        let round: [(Double, Double)]
        if corner == nil {
            round = [(-1, 1), (1, 1), (1, -1), (-1, -1)]
        } else {
            let k = 1 - cut
            round = [(-k, 1), (k, 1), (1, k), (1, -k), (k, -1), (-k, -1), (-1, -k), (-1, k)]
        }
        let first = vertices.count, n = round.count
        for s in [a, b] {
            for (x1, z1) in round {
                let px = x + x1 * s.w, pz = s.z + z1 * s.d
                vertices.append(.init(atan2(px, pz) / Double.pi * 128, hypot(px, pz), s.h))
            }
        }
        for i in 0 ..< n {
            let j = (i + 1) % n
            let colour = corner == nil ? sides[i] : i % 2 == 0 ? sides[i / 2] : corner!
            polygons.append(.bbc([first + i, first + j, first + n + j, first + n + i], colour))
        }
        if let top { polygons.append(.bbc((0 ..< n).map { first + n + $0 }, top)) }
    }

    func blueprint(_ type: ObjectType) -> ObjectBlueprint {
        ObjectBlueprint(objType: type, name: type.name, vertices: vertices, polygons: polygons)
    }
}

private func treeBBC() -> ObjectBlueprint {
    var m = Blocks()
    m.block(.init(0.05, 0.05, 0), .init(0.05, 0.05, 0.2), sides: [1, 2, 1, 2])
    m.block(.init(0.24, 0.24, 0.18), .init(0, 0, 1), sides: [2, 2, 2, 2], corner: 3)
    return m.blueprint(.tree)
}

/// Eight triangles round the sides, by turns light and dark.
private func boulderBBC() -> ObjectBlueprint {
    let foot = (0 ..< 4).map { PolarVertex(Double($0) * 64 + 32, 0.5, 0) }
    let top = (0 ..< 4).map { PolarVertex(Double($0) * 64, 0.42, boulderHeight) }
    var p: [ObjectPolygon] = []
    for i in 0 ..< 4 {
        let j = (i + 1) % 4
        p.append(.bbc([i, j, 4 + j], 1))
        p.append(.bbc([i, 4 + j, 4 + i], 2))
    }
    p.append(.bbc([4, 5, 6, 7], 3))
    return ObjectBlueprint(objType: .boulder, name: ObjectType.boulder.name, vertices: foot + top, polygons: p)
}

private func robotBBC() -> ObjectBlueprint {
    var m = Blocks()
    m.block(.init(0.10, 0.09, 0), .init(0.12, 0.10, 0.42), sides: [1, 2, 1, 2], corner: 2, cut: 0.5)
    m.block(.init(0.11, 0.09, 0.42), .init(0.13, 0.10, 0.74), sides: [0, 0, 0, 0], top: 1)
    for x in [-0.17, 0.17] { m.block(.init(0.035, 0.05, 0.42), .init(0.045, 0.06, 0.76), x: x, sides: [1, 1, 1, 1], top: 1) }
    m.block(.init(0.04, 0.04, 0.74), .init(0.04, 0.04, 0.80), sides: [3, 3, 3, 3])
    m.block(.init(0.08, 0.09, 0.80), .init(0.09, 0.10, 0.88), sides: [1, 3, 2, 3])
    m.block(.init(0.09, 0.10, 0.88), .init(0.04, 0.05, 0.96), sides: [3, 2, 2, 2], top: 3)
    return m.blueprint(.robot)
}

private func sentryBBC() -> ObjectBlueprint {
    var m = Blocks()
    m.block(.init(0.15, 0.13, 0), .init(0.19, 0.14, 0.66), sides: [1, 2, 1, 2], corner: 2, cut: 0.6)
    m.block(.init(0.19, 0.14, 0.66), .init(0.10, 0.09, 0.80), sides: [1, 2, 2, 2], corner: 2, cut: 0.4)
    m.block(.init(0.08, 0.09, 0.78), .init(0.11, 0.15, 0.86, 0.03), sides: [1, 3, 2, 3])
    m.block(.init(0.11, 0.15, 0.86, 0.03), .init(0.07, 0.08, 0.98), sides: [3, 2, 2, 2], top: 2)
    return m.blueprint(.sentry)
}

private func sentinelBBC() -> ObjectBlueprint {
    var m = Blocks()
    m.block(.init(0.20, 0.18, 0), .init(0.20, 0.18, 0.09), sides: [1, 2, 1, 2], top: 1)
    m.block(.init(0.15, 0.13, 0.09), .init(0.19, 0.14, 0.78), sides: [1, 2, 1, 2], corner: 2, cut: 0.6)
    m.block(.init(0.19, 0.14, 0.78), .init(0.10, 0.09, 0.90), sides: [1, 3, 2, 3], corner: 3, cut: 0.4)
    m.block(.init(0.08, 0.09, 0.90), .init(0.10, 0.12, 1.02, 0.03), sides: [3, 3, 1, 3])
    m.block(.init(0.14, 0.19, 1.00, 0.05), .init(0.05, 0.06, 1.17, -0.02), sides: [1, 2, 2, 2], top: 2)
    return m.blueprint(.sentinel)
}

/// A mannequin in a skirt, stooping forward to look for the player.
private func meanieBBC() -> ObjectBlueprint {
    var m = Blocks()
    m.block(.init(0.17, 0.17, 0), .init(0.03, 0.03, 0.38), sides: [2, 1, 1, 2])
    m.block(.init(0.05, 0.05, 0.30), .init(0.06, 0.05, 0.84, -0.03), sides: [3, 1, 2, 1], top: 1)
    m.block(.init(0.15, 0.10, 0.80, 0.08), .init(0.07, 0.07, 0.96, 0.02), sides: [3, 3, 2, 3], top: 3)
    return m.blueprint(.meanie)
}

private func pedestalBBC() -> ObjectBlueprint {
    var m = Blocks()
    m.block(.init(0.5, 0.5, 0), .init(0.4, 0.4, pedestalHeight), sides: [1, 2, 1, 2], top: 0, corner: 3, cut: 0.25)
    return m.blueprint(.pedestal)
}

private let bbcBank: [ObjectBlueprint] = [treeBBC(), boulderBBC(), robotBBC(), meanieBBC(), sentryBBC(), sentinelBBC(), pedestalBBC()]

public func bbcBlueprint(_ t: ObjectType) -> ObjectBlueprint { bbcBank[t.rawValue] }

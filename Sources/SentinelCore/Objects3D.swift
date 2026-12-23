// The figures: the Classic set, after the BBC's, and the Hi-Res set.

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
    var isFrontFace: Bool
    var hiresRGB: RGB?

    static func bbc(_ idx: [Int], _ role: UInt8, _ front: Bool) -> ObjectPolygon {
        ObjectPolygon(vertexIndices: idx, colourRole: role, isFrontFace: front, hiresRGB: nil)
    }
}

public struct ObjectBlueprint {
    let objType: ObjectType
    let name: String
    let vertices: [PolarVertex]
    let polygons: [ObjectPolygon]
    public let boundingHeight: Double

    func worldVertices(_ cx: Double, _ baseY: Double, _ cz: Double, _ yaw256: Double) -> [(Double, Double, Double)] {
        vertices.map { pv in
            if pv.radius == 0.0 { return (cx, baseY + pv.height, cz) }
            let ang = remEuclid(yaw256 + pv.yawOffset, 256.0)
            return (cx + pv.radius * sinAngle(ang), baseY + pv.height, cz + pv.radius * cosAngle(ang))
        }
    }

    public var vertexCount: Int { vertices.count }
    public var polygonCount: Int { polygons.count }
}

private func lerpRGB(_ c0: RGB, _ c1: RGB, _ tRaw: Double) -> RGB {
    let t = clampD(tRaw, 0, 1)
    func ch(_ a: UInt8, _ b: UInt8) -> UInt8 { asU8((Double(a) + (Double(b) - Double(a)) * t).rounded()) }
    return RGB(ch(c0.r, c1.r), ch(c0.g, c1.g), ch(c0.b, c1.b))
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
            polygons.append(.bbc([first + i, first + j, first + n + j, first + n + i], colour, i == 0))
        }
        if let top { polygons.append(.bbc((0 ..< n).map { first + n + $0 }, top, false)) }
    }

    func blueprint(_ type: ObjectType, _ height: Double) -> ObjectBlueprint {
        ObjectBlueprint(objType: type, name: type.name, vertices: vertices, polygons: polygons, boundingHeight: height)
    }
}

private func treeBBC() -> ObjectBlueprint {
    var m = Blocks()
    m.block(.init(0.05, 0.05, 0), .init(0.05, 0.05, 0.2), sides: [1, 2, 1, 2])
    m.block(.init(0.24, 0.24, 0.18), .init(0, 0, 1), sides: [2, 2, 2, 2], corner: 3)
    return m.blueprint(.tree, 1)
}

/// Eight triangles round the sides, by turns light and dark.
private func boulderBBC() -> ObjectBlueprint {
    let foot = (0 ..< 4).map { PolarVertex(Double($0) * 64 + 32, 0.5, 0) }
    let top = (0 ..< 4).map { PolarVertex(Double($0) * 64, 0.42, boulderHeight) }
    var p: [ObjectPolygon] = []
    for i in 0 ..< 4 {
        let j = (i + 1) % 4
        p.append(.bbc([i, j, 4 + j], 1, false))
        p.append(.bbc([i, 4 + j, 4 + i], 2, false))
    }
    p.append(.bbc([4, 5, 6, 7], 3, false))
    return ObjectBlueprint(objType: .boulder, name: ObjectType.boulder.name, vertices: foot + top, polygons: p, boundingHeight: boulderHeight)
}

private func robotBBC() -> ObjectBlueprint {
    var m = Blocks()
    m.block(.init(0.10, 0.09, 0), .init(0.12, 0.10, 0.42), sides: [1, 2, 1, 2], corner: 2, cut: 0.5)
    m.block(.init(0.11, 0.09, 0.42), .init(0.13, 0.10, 0.74), sides: [0, 0, 0, 0], top: 1)
    for x in [-0.17, 0.17] { m.block(.init(0.035, 0.05, 0.42), .init(0.045, 0.06, 0.76), x: x, sides: [1, 1, 1, 1], top: 1) }
    m.block(.init(0.04, 0.04, 0.74), .init(0.04, 0.04, 0.80), sides: [3, 3, 3, 3])
    m.block(.init(0.08, 0.09, 0.80), .init(0.09, 0.10, 0.88), sides: [1, 3, 2, 3])
    m.block(.init(0.09, 0.10, 0.88), .init(0.04, 0.05, 0.96), sides: [3, 2, 2, 2], top: 3)
    return m.blueprint(.robot, 0.96)
}

private func sentryBBC() -> ObjectBlueprint {
    var m = Blocks()
    m.block(.init(0.15, 0.13, 0), .init(0.19, 0.14, 0.66), sides: [1, 2, 1, 2], corner: 2, cut: 0.6)
    m.block(.init(0.19, 0.14, 0.66), .init(0.10, 0.09, 0.80), sides: [1, 2, 2, 2], corner: 2, cut: 0.4)
    m.block(.init(0.08, 0.09, 0.78), .init(0.11, 0.15, 0.86, 0.03), sides: [1, 3, 2, 3])
    m.block(.init(0.11, 0.15, 0.86, 0.03), .init(0.07, 0.08, 0.98), sides: [3, 2, 2, 2], top: 2)
    return m.blueprint(.sentry, 0.98)
}

private func sentinelBBC() -> ObjectBlueprint {
    var m = Blocks()
    m.block(.init(0.20, 0.18, 0), .init(0.20, 0.18, 0.09), sides: [1, 2, 1, 2], top: 1)
    m.block(.init(0.15, 0.13, 0.09), .init(0.19, 0.14, 0.78), sides: [1, 2, 1, 2], corner: 2, cut: 0.6)
    m.block(.init(0.19, 0.14, 0.78), .init(0.10, 0.09, 0.90), sides: [1, 3, 2, 3], corner: 3, cut: 0.4)
    m.block(.init(0.08, 0.09, 0.90), .init(0.10, 0.12, 1.02, 0.03), sides: [3, 3, 1, 3])
    m.block(.init(0.14, 0.19, 1.00, 0.05), .init(0.05, 0.06, 1.17, -0.02), sides: [1, 2, 2, 2], top: 2)
    return m.blueprint(.sentinel, 1.17)
}

/// A mannequin in a skirt, stooping forward to look for the player.
private func meanieBBC() -> ObjectBlueprint {
    var m = Blocks()
    m.block(.init(0.17, 0.17, 0), .init(0.03, 0.03, 0.38), sides: [2, 1, 1, 2])
    m.block(.init(0.05, 0.05, 0.30), .init(0.06, 0.05, 0.84, -0.03), sides: [3, 1, 2, 1], top: 1)
    m.block(.init(0.15, 0.10, 0.80, 0.08), .init(0.07, 0.07, 0.96, 0.02), sides: [3, 3, 2, 3], top: 3)
    return m.blueprint(.meanie, 0.96)
}

private func pedestalBBC() -> ObjectBlueprint {
    var m = Blocks()
    m.block(.init(0.5, 0.5, 0), .init(0.4, 0.4, pedestalHeight), sides: [1, 2, 1, 2], top: 0, corner: 3, cut: 0.25)
    return m.blueprint(.pedestal, pedestalHeight)
}

// MARK: - Hi-Res lathe models

private typealias Ring = (Double, Double, RGB, RGB?)

private func latheBlueprint(_ type: ObjectType, _ name: String, _ boundingHeight: Double, _ nSeg: Int, _ rings: [Ring],
                            _ capTop: Bool, _ apex: (Double, RGB, RGB?)?, _ frontHalf: Int, _ radialMod: Double) -> ObjectBlueprint {
    var verts: [PolarVertex] = []
    var polys: [ObjectPolygon] = []
    let stepYaw = 256.0 / Double(nSeg)

    for (rIdx, ring) in rings.enumerated() {
        for sIdx in 0 ..< nSeg {
            let yaw = remEuclid(Double(sIdx) * stepYaw, 256.0)
            var modF = 1.0
            if radialMod != 0.0 && rIdx > 0 && rIdx + 1 < rings.count {
                modF = 1.0 + radialMod * sin(Double(sIdx) * 2.0 * Double.pi / (Double(nSeg) / 3.0) + Double(rIdx) * 1.1)
            }
            verts.append(.init(yaw, ring.0 * modF, ring.1))
        }
    }

    for rIdx in 0 ..< (rings.count - 1) {
        let (_, _, c0, f0) = rings[rIdx]
        let (_, _, c1, f1) = rings[rIdx + 1]
        let band = lerpRGB(c0, c1, 0.55)
        let front: RGB?
        switch (f0, f1) {
        case let (a?, b?): front = lerpRGB(a, b, 0.55)
        case let (a?, nil): front = a
        case let (nil, b?): front = b
        default: front = nil
        }
        let base0 = rIdx * nSeg, base1 = (rIdx + 1) * nSeg
        for sIdx in 0 ..< nSeg {
            let ns = (sIdx + 1) % nSeg
            let distFront = min(sIdx, nSeg - sIdx)
            let isFront = front != nil && distFront <= frontHalf
            let role: UInt8 = isFront ? 1 : ((rIdx + sIdx) % 2 == 0 ? 3 : 2)
            polys.append(ObjectPolygon(vertexIndices: [base0 + sIdx, base0 + ns, base1 + ns, base1 + sIdx],
                                       colourRole: role, isFrontFace: isFront, hiresRGB: isFront ? front! : band))
        }
    }

    if let (apexH, apexRGB, apexFront) = apex {
        let apexIdx = verts.count
        verts.append(.init(0, 0, apexH))
        let top = (rings.count - 1) * nSeg
        for sIdx in 0 ..< nSeg {
            let ns = (sIdx + 1) % nSeg
            let distFront = min(sIdx, nSeg - sIdx)
            let isFront = apexFront != nil && distFront <= frontHalf
            polys.append(ObjectPolygon(vertexIndices: [top + sIdx, top + ns, apexIdx], colourRole: isFront ? 1 : 3,
                                       isFrontFace: isFront, hiresRGB: isFront ? apexFront! : apexRGB))
        }
    } else if capTop && !rings.isEmpty {
        let (_, topH, topRGB, _) = rings[rings.count - 1]
        let centerIdx = verts.count
        verts.append(.init(0, 0, topH))
        let top = (rings.count - 1) * nSeg
        for sIdx in 0 ..< nSeg {
            let ns = (sIdx + 1) % nSeg
            let shadeT = 0.04 * cos(Double(sIdx) * 2.0 * Double.pi / Double(nSeg))
            func ch(_ c: UInt8) -> UInt8 { asU8(clampD(Double(c) * (1.0 + shadeT), 0, 255)) }
            polys.append(ObjectPolygon(vertexIndices: [top + sIdx, top + ns, centerIdx], colourRole: 3, isFrontFace: false,
                                       hiresRGB: RGB(ch(topRGB.r), ch(topRGB.g), ch(topRGB.b))))
        }
    }
    return ObjectBlueprint(objType: type, name: name, vertices: verts, polygons: polys, boundingHeight: boundingHeight)
}

private func c(_ r: UInt8, _ g: UInt8, _ b: UInt8) -> RGB { RGB(r, g, b) }

private func treeHiRes() -> ObjectBlueprint {
    latheBlueprint(.tree, "TREE", 1.0, 12, [
        (0.11, 0.00, c(92, 56, 28), nil), (0.07, 0.16, c(118, 74, 38), nil), (0.06, 0.28, c(134, 86, 46), nil),
        (0.36, 0.26, c(26, 98, 38), nil), (0.22, 0.50, c(44, 142, 54), nil), (0.30, 0.48, c(36, 128, 48), nil),
        (0.16, 0.74, c(68, 182, 74), nil), (0.22, 0.72, c(58, 166, 66), nil),
    ], true, (1.00, c(112, 224, 96), nil), 1, 0.05)
}

private func boulderHiRes() -> ObjectBlueprint {
    latheBlueprint(.boulder, "BOULDER", 0.5, 16, [
        (0.41, 0.00, c(98, 72, 48), nil), (0.46, 0.14, c(132, 98, 68), nil), (0.45, 0.31, c(162, 124, 88), nil),
        (0.41, 0.44, c(186, 148, 108), nil), (0.37, 0.50, c(206, 170, 128), nil),
    ], true, nil, 1, 0.035)
}

private func robotHiRes() -> ObjectBlueprint {
    latheBlueprint(.robot, "ROBOT", 1.05, 12, [
        (0.23, 0.00, c(96, 106, 122), nil), (0.18, 0.20, c(124, 136, 154), nil),
        (0.14, 0.42, c(148, 160, 178), c(70, 150, 195)), (0.31, 0.72, c(186, 198, 216), c(40, 210, 250)),
        (0.28, 0.84, c(204, 216, 232), c(25, 240, 255)), (0.20, 0.94, c(218, 228, 242), c(90, 225, 255)),
    ], true, (1.05, c(236, 242, 252), c(160, 240, 255)), 1, 0.0)
}

private func meanieHiRes() -> ObjectBlueprint {
    latheBlueprint(.meanie, "MEANIE", 0.92, 12, [
        (0.20, 0.02, c(74, 16, 20), nil), (0.32, 0.20, c(138, 24, 28), c(215, 75, 22)),
        (0.40, 0.36, c(186, 38, 32), c(245, 145, 30)), (0.45, 0.52, c(224, 56, 34), c(255, 215, 45)),
        (0.26, 0.74, c(182, 38, 30), c(255, 145, 30)),
    ], true, (0.92, c(245, 90, 35), c(255, 220, 60)), 1, 0.12)
}

private func sentryHiRes() -> ObjectBlueprint {
    latheBlueprint(.sentry, "SENTRY", 1.24, 14, [
        (0.27, 0.00, c(88, 54, 32), nil), (0.21, 0.26, c(124, 76, 42), nil),
        (0.17, 0.54, c(158, 98, 52), c(195, 75, 38)), (0.35, 0.84, c(198, 132, 68), c(245, 70, 40)),
        (0.32, 0.96, c(218, 154, 82), c(255, 50, 35)), (0.21, 1.10, c(232, 174, 96), c(255, 130, 50)),
    ], true, (1.24, c(248, 204, 118), c(255, 175, 75)), 1, 0.0)
}

private func sentinelHiRes() -> ObjectBlueprint {
    latheBlueprint(.sentinel, "THE SENTINEL", 1.42, 16, [
        (0.29, 0.00, c(74, 58, 112), nil), (0.23, 0.28, c(112, 84, 92), nil),
        (0.17, 0.56, c(156, 118, 52), c(210, 75, 45)), (0.30, 0.78, c(192, 148, 58), c(240, 85, 45)),
        (0.41, 0.96, c(222, 178, 66), c(255, 55, 40)), (0.36, 1.08, c(238, 196, 78), c(255, 230, 65)),
        (0.22, 1.22, c(246, 212, 92), c(255, 160, 55)),
    ], true, (1.42, c(255, 234, 128), c(255, 200, 80)), 1, 0.0)
}

private func pedestalHiRes() -> ObjectBlueprint {
    latheBlueprint(.pedestal, "PEDESTAL", 1.0, 16, [
        (0.48, 0.00, c(68, 74, 90), nil), (0.46, 0.36, c(104, 112, 132), nil),
        (0.42, 0.72, c(148, 158, 178), nil), (0.38, 1.00, c(218, 204, 162), nil),
    ], true, nil, 1, 0.0)
}

private let bbcBank: [ObjectBlueprint] = [treeBBC(), boulderBBC(), robotBBC(), meanieBBC(), sentryBBC(), sentinelBBC(), pedestalBBC()]
private let hiresBank: [ObjectBlueprint] = [treeHiRes(), boulderHiRes(), robotHiRes(), meanieHiRes(), sentryHiRes(), sentinelHiRes(), pedestalHiRes()]

public func bbcBlueprint(_ t: ObjectType) -> ObjectBlueprint { bbcBank[t.rawValue] }
public func hiresBlueprint(_ t: ObjectType) -> ObjectBlueprint { hiresBank[t.rawValue] }

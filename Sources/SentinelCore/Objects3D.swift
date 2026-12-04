// Polar-coordinate object models: the BBC Mode 5 low-polygon set and the Hi-Res lathe set.
// From RUST/src/objects3d.rs (v1.0).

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

// MARK: - BBC Mode 5 models

private func treeBBC() -> ObjectBlueprint {
    let v: [PolarVertex] = [
        .init(32, 0.09, 0.00), .init(96, 0.09, 0.00), .init(160, 0.09, 0.00), .init(224, 0.09, 0.00),
        .init(32, 0.07, 0.32), .init(96, 0.07, 0.32), .init(160, 0.07, 0.32), .init(224, 0.07, 0.32),
        .init(32, 0.34, 0.28), .init(96, 0.34, 0.28), .init(160, 0.34, 0.28), .init(224, 0.34, 0.28),
        .init(32, 0.24, 0.62), .init(96, 0.24, 0.62), .init(160, 0.24, 0.62), .init(224, 0.24, 0.62),
        .init(0, 0.00, 0.98),
    ]
    let p: [ObjectPolygon] = [
        .bbc([0, 1, 5, 4], 2, false), .bbc([1, 2, 6, 5], 1, false), .bbc([2, 3, 7, 6], 2, false), .bbc([3, 0, 4, 7], 1, false),
        .bbc([8, 9, 13, 12], 3, false), .bbc([9, 10, 14, 13], 2, false), .bbc([10, 11, 15, 14], 3, false), .bbc([11, 8, 12, 15], 2, false),
        .bbc([12, 13, 16], 2, false), .bbc([13, 14, 16], 3, false), .bbc([14, 15, 16], 2, false), .bbc([15, 12, 16], 3, false),
    ]
    return ObjectBlueprint(objType: .tree, name: "TREE", vertices: v, polygons: p, boundingHeight: 1.0)
}

private func boulderBBC() -> ObjectBlueprint {
    var v: [PolarVertex] = []
    for (r, h) in [(0.42, 0.00), (0.45, 0.55), (0.38, 1.00)] {
        for i in 0 ..< 8 { v.append(.init(16.0 + Double(i) * 32.0, r, h)) }
    }
    var p: [ObjectPolygon] = []
    for i in 0 ..< 8 {
        let ni = (i + 1) & 7
        let lo: UInt8 = i % 2 == 0 ? 2 : 1
        let hi: UInt8 = i % 2 == 0 ? 3 : 2
        p.append(.bbc([i, ni, 8 + ni, 8 + i], lo, false))
        p.append(.bbc([8 + i, 8 + ni, 16 + ni, 16 + i], hi, false))
    }
    p.append(.bbc([16, 17, 18, 19, 20, 21, 22, 23], 3, false))
    return ObjectBlueprint(objType: .boulder, name: "BOULDER", vertices: v, polygons: p, boundingHeight: 1.0)
}

/// The robot, sentry and Sentinel share one shape with different sizes and colours.
private func figureBBC(_ type: ObjectType, _ name: String, _ v: [PolarVertex], _ roles: [UInt8], _ fronts: [Bool], _ h: Double) -> ObjectBlueprint {
    let idx: [[Int]] = [
        [0, 1, 5, 4], [1, 2, 6, 5], [2, 3, 7, 6], [3, 0, 4, 7],
        [4, 5, 9, 8], [5, 6, 10, 9], [6, 7, 11, 10], [7, 4, 8, 11],
        [8, 9, 13, 12], [9, 10, 14, 13], [10, 11, 15, 14],
        [11, 8, 16], [8, 12, 16], [15, 11, 16], [12, 15, 16],
        [12, 13, 17], [13, 14, 17], [14, 15, 17], [15, 12, 17],
    ]
    let p = (0 ..< idx.count).map { ObjectPolygon.bbc(idx[$0], roles[$0], fronts[$0]) }
    return ObjectBlueprint(objType: type, name: name, vertices: v, polygons: p, boundingHeight: h)
}

private func ring4(_ r: Double, _ h: Double) -> [PolarVertex] { [.init(32, r, h), .init(96, r, h), .init(160, r, h), .init(224, r, h)] }

private func robotBBC() -> ObjectBlueprint {
    let v = ring4(0.22, 0.00) + ring4(0.15, 0.36) + ring4(0.30, 0.72) + ring4(0.18, 0.90) + [.init(0, 0.30, 0.82), .init(0, 0.00, 1.05)]
    return figureBBC(.robot, "ROBOT", v,
                     [2, 1, 2, 3, 3, 2, 3, 2, 2, 3, 2, 1, 3, 3, 1, 3, 2, 3, 1],
                     [false, false, false, true, false, false, false, true, false, false, false, true, true, true, true, false, false, false, true],
                     1.05)
}

private func sentryBBC() -> ObjectBlueprint {
    let v = ring4(0.26, 0.00) + ring4(0.18, 0.52) + ring4(0.34, 0.85) + ring4(0.20, 1.06) + [.init(0, 0.38, 0.96), .init(0, 0.00, 1.24)]
    return figureBBC(.sentry, "SENTRY", v,
                     [2, 1, 2, 3, 3, 2, 3, 1, 2, 3, 2, 1, 3, 3, 1, 3, 2, 3, 1],
                     [false, false, false, true, false, false, false, true, false, false, false, true, true, true, true, false, false, false, true],
                     1.24)
}

private func sentinelBBC() -> ObjectBlueprint {
    let v = ring4(0.28, 0.00) + ring4(0.17, 0.56) + ring4(0.40, 0.96) + ring4(0.22, 1.18) + [.init(0, 0.42, 1.08), .init(0, 0.00, 1.42)]
    return figureBBC(.sentinel, "THE SENTINEL", v,
                     [3, 2, 3, 1, 2, 3, 2, 3, 3, 2, 3, 1, 3, 3, 1, 2, 3, 2, 1],
                     [false, false, false, true, false, false, false, true, false, false, false, true, true, true, true, false, false, false, true],
                     1.42)
}

private func meanieBBC() -> ObjectBlueprint {
    let v: [PolarVertex] = [
        .init(0, 0.24, 0.05), .init(64, 0.24, 0.05), .init(128, 0.24, 0.05), .init(192, 0.24, 0.05),
        .init(0, 0.44, 0.48), .init(64, 0.40, 0.48), .init(128, 0.28, 0.48), .init(192, 0.40, 0.48),
        .init(0, 0.00, 0.92),
    ]
    let p: [ObjectPolygon] = [
        .bbc([0, 1, 5, 4], 3, true), .bbc([1, 2, 6, 5], 2, false), .bbc([2, 3, 7, 6], 2, false), .bbc([3, 0, 4, 7], 1, true),
        .bbc([4, 5, 8], 1, true), .bbc([5, 6, 8], 3, false), .bbc([6, 7, 8], 2, false), .bbc([7, 4, 8], 3, true),
    ]
    return ObjectBlueprint(objType: .meanie, name: "MEANIE", vertices: v, polygons: p, boundingHeight: 0.92)
}

private func pedestalBBC() -> ObjectBlueprint {
    var v: [PolarVertex] = []
    for (r, h) in [(0.48, 0.00), (0.38, 0.50)] {
        for i in 0 ..< 8 { v.append(.init(16.0 + Double(i) * 32.0, r, h)) }
    }
    var p: [ObjectPolygon] = []
    for i in 0 ..< 8 {
        let ni = (i + 1) & 7
        p.append(.bbc([i, ni, 8 + ni, 8 + i], i % 2 == 0 ? 3 : 1, false))
    }
    p.append(.bbc([8, 9, 10, 11, 12, 13, 14, 15], 2, false))
    return ObjectBlueprint(objType: .pedestal, name: "PEDESTAL", vertices: v, polygons: p, boundingHeight: 0.50)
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
    latheBlueprint(.boulder, "BOULDER", 1.0, 16, [
        (0.41, 0.00, c(98, 72, 48), nil), (0.46, 0.28, c(132, 98, 68), nil), (0.45, 0.62, c(162, 124, 88), nil),
        (0.41, 0.88, c(186, 148, 108), nil), (0.37, 1.00, c(206, 170, 128), nil),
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
    latheBlueprint(.pedestal, "PEDESTAL", 0.50, 16, [
        (0.48, 0.00, c(68, 74, 90), nil), (0.46, 0.18, c(104, 112, 132), nil),
        (0.42, 0.36, c(148, 158, 178), nil), (0.38, 0.50, c(218, 204, 162), nil),
    ], true, nil, 1, 0.0)
}

private let bbcBank: [ObjectBlueprint] = [treeBBC(), boulderBBC(), robotBBC(), meanieBBC(), sentryBBC(), sentinelBBC(), pedestalBBC()]
private let hiresBank: [ObjectBlueprint] = [treeHiRes(), boulderHiRes(), robotHiRes(), meanieHiRes(), sentryHiRes(), sentinelHiRes(), pedestalHiRes()]

public func bbcBlueprint(_ t: ObjectType) -> ObjectBlueprint { bbcBank[t.rawValue] }
public func hiresBlueprint(_ t: ObjectType) -> ObjectBlueprint { hiresBank[t.rawValue] }

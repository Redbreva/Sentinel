// What the Hi-Res display shows in three dimensions: where it is seen from, the land, and the
// figures standing on it. The core works it out; the app draws it (SceneRenderer.swift).

import Foundation

/// The light and colours of a landscape, one for each number of enemies as on the BBC, whose two
/// land colours the tiles follow. Linear colours, as in Blender/sentinel_scene.py.
public struct Mood {
    public let name: String
    /// The sky overhead and at the horizon, and the sun.
    public let top: SIMD3<Float>, low: SIMD3<Float>, sun: SIMD3<Float>
    /// The two sorts of level tile, and the slopes.
    public let light: SIMD3<Float>, dark: SIMD3<Float>, slope: SIMD3<Float>
    /// How many stars show, 0 to 1.
    public let stars: Float
    /// Lettering: the main colour, then two more.
    let inks: (RGB, RGB, RGB)
}

public let moods: [Mood] = [
    Mood(name: "Dawn green", top: [0.020, 0.075, 0.30], low: [0.50, 0.46, 0.52], sun: [1.0, 0.80, 0.56],
         light: [0.78, 0.76, 0.66], dark: [0.035, 0.36, 0.085], slope: [0.030, 0.150, 0.075], stars: 0,
         inks: (RGB(250, 248, 236), RGB(150, 235, 160), RGB(255, 214, 140))),
    Mood(name: "Red desert", top: [0.050, 0.035, 0.20], low: [0.80, 0.34, 0.20], sun: [1.0, 0.72, 0.46],
         light: [0.88, 0.55, 0.10], dark: [0.52, 0.050, 0.028], slope: [0.26, 0.050, 0.045], stars: 0,
         inks: (RGB(255, 226, 110), RGB(255, 178, 140), RGB(255, 120, 95))),
    Mood(name: "Blue morning", top: [0.025, 0.16, 0.48], low: [0.55, 0.68, 0.74], sun: [1.0, 0.90, 0.70],
         light: [0.90, 0.66, 0.12], dark: [0.020, 0.36, 0.48], slope: [0.025, 0.14, 0.24], stars: 0,
         inks: (RGB(130, 238, 255), RGB(255, 232, 140), RGB(255, 206, 90))),
    Mood(name: "Ember night", top: [0.010, 0.018, 0.08], low: [0.09, 0.27, 0.40], sun: [0.78, 0.90, 1.0],
         light: [0.06, 0.52, 0.60], dark: [0.50, 0.035, 0.045], slope: [0.120, 0.075, 0.180], stars: 1,
         inks: (RGB(120, 236, 245), RGB(200, 190, 240), RGB(255, 125, 115))),
    Mood(name: "Winter dusk", top: [0.030, 0.055, 0.19], low: [0.66, 0.46, 0.54], sun: [1.0, 0.80, 0.72],
         light: [0.80, 0.83, 0.88], dark: [0.52, 0.030, 0.055], slope: [0.15, 0.18, 0.25], stars: 0.35,
         inks: (RGB(245, 248, 255), RGB(196, 208, 240), RGB(255, 130, 140))),
    Mood(name: "Violet evening", top: [0.095, 0.035, 0.28], low: [0.78, 0.44, 0.56], sun: [1.0, 0.76, 0.58],
         light: [0.95, 0.60, 0.08], dark: [0.018, 0.42, 0.50], slope: [0.085, 0.060, 0.24], stars: 0.25,
         inks: (RGB(255, 226, 120), RGB(150, 238, 240), RGB(240, 170, 230))),
    Mood(name: "Storm", top: [0.045, 0.070, 0.095], low: [0.40, 0.45, 0.46], sun: [1.0, 0.95, 0.84],
         light: [0.07, 0.56, 0.62], dark: [0.55, 0.050, 0.040], slope: [0.115, 0.110, 0.105], stars: 0,
         inks: (RGB(140, 236, 240), RGB(214, 220, 220), RGB(255, 125, 110))),
    Mood(name: "Inferno", top: [0.030, 0.006, 0.030], low: [0.76, 0.15, 0.035], sun: [1.0, 0.62, 0.36],
         light: [0.92, 0.60, 0.06], dark: [0.46, 0.020, 0.020], slope: [0.150, 0.075, 0.080], stars: 0.5,
         inks: (RGB(255, 220, 90), RGB(255, 170, 120), RGB(255, 105, 85))),
]

public struct Scene3D {
    public struct Figure: Equatable {
        public var type: ObjectType
        /// The middle of its feet, and its heading in 256ths of a turn.
        public var x: Float, y: Float, z: Float, yaw: Float
        public var scale: Float = 1
        /// 1 has yet to appear, 0 is all there.
        public var fade: Float = 0
        /// Its gaze is on the player.
        public var locked = false
        /// Not seen itself, only its shadow: the player's own robot.
        public var shadowOnly = false

        init(_ o: WorldObject, scale: Double = 1) {
            type = o.objType
            x = Float(o.tx) + 0.5; y = Float(o.baseAltitude); z = Float(o.tz) + 0.5
            yaw = Float(o.yaw)
            self.scale = Float(scale)
            fade = Float(o.ditherProgress)
            locked = o.targetLocked
        }
    }

    /// The tile under the sights, and whether the player can see its surface.
    public struct Aim: Equatable { public var tx: Int, tz: Int, clear: Bool }

    /// The eyes, the way they look, and how that falls on the 1024x768 screen (see Camera).
    public var eye: SIMD3<Float>
    public var sinYaw: Float, cosYaw: Float, sinPitch: Float, cosPitch: Float
    public var cx: Float, cy: Float, focal: Float
    /// The part of the screen it fills: left, top, right, bottom.
    public var frame: SIMD4<Float>

    public var mood: Int
    /// None in the lab, where a figure stands on its own in the dark.
    public var land: LandscapeData?
    public var figures: [Figure]
    public var aim: Aim?
    /// How fast distance fades into the horizon, and how far the horizon drops, seen from above.
    public var haze: Float = 0.0065
    public var dip: Float = 0
    /// How far away the figures matter most: shadows are finest up to here.
    public var focus: Float = 9
    /// Slightly blurred, behind the title page.
    public var soft = false

    init(_ cam: SentinelRenderer.Camera, land: LandscapeData?, mood: Int, figures: [Figure]) {
        eye = [Float(cam.x), Float(cam.y), Float(cam.z)]
        sinYaw = Float(cam.sinYaw); cosYaw = Float(cam.cosYaw); sinPitch = Float(cam.sinPitch); cosPitch = Float(cam.cosPitch)
        cx = Float(cam.cx); cy = Float(cam.cy); focal = Float(cam.focal)
        frame = [Float(cam.clip.0), Float(cam.clip.1), Float(cam.clip.2), Float(cam.clip.3)]
        self.land = land
        self.mood = mood % moods.count
        self.figures = figures
    }

    /// The app icon: the Sentinel on its tower on landscape 0000, looking down at the player.
    /// A square, 1024 by 1024.
    public static func icon() -> Scene3D {
        let land = generateLandscape(0)
        let (tx, tz) = land.sentinelTile
        let foot = Double(land.corners[tz][tx]), yaw = 26.0, distance = 6.2
        let cam = SentinelRenderer.Camera(x: Double(tx) + 0.5 - distance * sinAngle(yaw), y: foot + 1.55, z: Double(tz) + 0.5 - distance * cosAngle(yaw),
                                          sinYaw: sinAngle(yaw), cosYaw: cosAngle(yaw), sinPitch: 0, cosPitch: 1,
                                          cx: 512, cy: 470, focal: 3350, clip: (0, 0, 1024, 1024))
        let others = land.initialObjects.filter { ![.sentinel, .robot].contains($0.objType) }
        let sentinel = WorldObject(0, .sentinel, tx, tz, foot + pedestalHeight, yaw + 128 + 14)
        var scene = Scene3D(cam, land: land, mood: 0, figures: (others + [sentinel]).map { Figure($0) })
        scene.dip = 0.14
        return scene
    }

    /// The same for the same picture.
    public var key: String { described }

    /// One line for the trace: everything that decides the picture.
    var described: String {
        func f(_ v: Float) -> String { bitsF(v) }
        let who = figures.map { "\($0.type.rawValue):\(f($0.x)),\(f($0.y)),\(f($0.z)),\(f($0.yaw)),\(f($0.scale)),\(f($0.fade)),\($0.locked ? 1 : 0)\($0.shadowOnly ? 1 : 0)" }
        return "SC \(f(eye.x)),\(f(eye.y)),\(f(eye.z)) \(f(sinYaw)),\(f(cosYaw)),\(f(sinPitch)),\(f(cosPitch)) \(f(cx)),\(f(cy)),\(f(focal)) "
            + "\(f(frame.x)),\(f(frame.y)),\(f(frame.z)),\(f(frame.w)) \(mood) \(land.map { $0.landscapeStr } ?? "-") "
            + "\(aim.map { "\($0.tx),\($0.tz),\($0.clear ? 1 : 0)" } ?? "-") \(f(haze)),\(f(dip)) [\(who.joined(separator: " "))]"
    }
}

/// How tall each Hi-Res figure stands.
func hiresHeight(_ t: ObjectType) -> Double {
    switch t {
    case .boulder: return boulderHeight
    case .pedestal: return pedestalHeight
    case .robot, .meanie: return 0.96
    case .tree, .sentry: return 1.0
    case .sentinel: return 1.16
    }
}

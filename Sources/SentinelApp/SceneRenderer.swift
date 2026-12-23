import CoreGraphics
import Foundation
import Metal
import SentinelCore
import simd

/// Draws the Hi-Res display's Scene3D with Metal and hands it back as a picture: the figures
/// made in Blender (Resources/Figures.mesh, written by Blender/export_models.py) on the land,
/// lit by a low sun with soft shadows, under a sky of the landscape's own.
final class SceneRenderer {
    /// None on a Mac without Metal, where the display falls back to plain sky.
    static let shared = SceneRenderer()

    private let device: MTLDevice
    private let queue: MTLCommandQueue
    private let skyPipeline: MTLRenderPipelineState
    private let landPipeline: MTLRenderPipelineState, figurePipeline: MTLRenderPipelineState
    private let landShadow: MTLRenderPipelineState, figureShadow: MTLRenderPipelineState
    private let depthOn: MTLDepthStencilState, depthOff: MTLDepthStencilState

    private struct Mesh { let firstVertex: Int, firstIndex: Int, indexCount: Int }
    private let meshes: [Mesh]
    private let vertices: MTLBuffer, indices: MTLBuffer, materials: MTLBuffer

    private static let samples = 4
    private static let nearSize = 3072, farSize = 4096
    private let nearMap: MTLTexture, farMap: MTLTexture

    private var land: (number: String, mood: Int, buffer: MTLBuffer, count: Int)?
    private var target: (colour: MTLTexture, depth: MTLTexture, picture: MTLTexture)?
    private var spare: [MTLBuffer] = []
    private let spareLock = NSLock()
    private var last: (key: String, width: Int, height: Int, image: CGImage)?

    /// What the shaders are told once a picture. The layout matches Frame in the shaders.
    private struct Frame {
        var view = simd_float4x4()
        var nearLight = simd_float4x4(), farLight = simd_float4x4()
        var eye = SIMD4<Float>(), sun = SIMD4<Float>(), sunColour = SIMD4<Float>()
        var top = SIMD4<Float>(), low = SIMD4<Float>()
        var right = SIMD4<Float>(), up = SIMD4<Float>(), ahead = SIMD4<Float>()
        var aim = SIMD4<Float>(), settings = SIMD4<Float>()
    }

    private struct Placing {
        var place = SIMD4<Float>(), turn = SIMD4<Float>()
    }

    // MARK: Setting up

    private init?() {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue(),
              let data = SceneRenderer.figures(), data.count > 12 else { return nil }
        self.device = device
        self.queue = queue

        // The mesh file.
        var at = 4
        func word() -> Int { defer { at += 4 }; return Int(data.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: at, as: UInt32.self) }) }
        guard data.prefix(4) == Data("SNT1".utf8) else { return nil }
        let materialCount = word()
        var table: [SIMD4<Float>] = []
        for _ in 0 ..< materialCount {
            let v = (0 ..< 6).map { _ in Float(bitPattern: UInt32(word())) }
            table += [SIMD4(v[0], v[1], v[2], v[3]), SIMD4(v[4], v[5], 0, 0)]
        }
        var meshes: [Mesh] = [], nv = 0, ni = 0
        for _ in 0 ..< word() {
            let v = word(), i = word()
            meshes.append(Mesh(firstVertex: nv, firstIndex: ni, indexCount: i))
            nv += v; ni += i
        }
        guard meshes.count == ObjectType.allCases.count, data.count == at + nv * 20 + ni * 4 else { return nil }
        self.meshes = meshes
        let start = at
        guard let vb = data.withUnsafeBytes({ device.makeBuffer(bytes: $0.baseAddress! + start, length: nv * 20) }),
              let ib = data.withUnsafeBytes({ device.makeBuffer(bytes: $0.baseAddress! + start + nv * 20, length: ni * 4) }),
              let mb = device.makeBuffer(bytes: table, length: table.count * 16) else { return nil }
        vertices = vb; indices = ib; materials = mb

        do {
            let library = try device.makeLibrary(source: sceneShaders, options: nil)
            func pipeline(_ vertex: String, _ fragment: String?, colour: Bool) throws -> MTLRenderPipelineState {
                let d = MTLRenderPipelineDescriptor()
                d.vertexFunction = library.makeFunction(name: vertex)
                d.fragmentFunction = fragment.flatMap { library.makeFunction(name: $0) }
                d.depthAttachmentPixelFormat = .depth32Float
                if colour {
                    d.colorAttachments[0].pixelFormat = .rgba8Unorm_srgb
                    d.rasterSampleCount = SceneRenderer.samples
                }
                return try device.makeRenderPipelineState(descriptor: d)
            }
            skyPipeline = try pipeline("skyVertex", "skyFragment", colour: true)
            landPipeline = try pipeline("landVertex", "landFragment", colour: true)
            figurePipeline = try pipeline("figureVertex", "figureFragment", colour: true)
            landShadow = try pipeline("landShadow", nil, colour: false)
            figureShadow = try pipeline("figureShadow", "fadingShadow", colour: false)
        } catch {
            NSLog("Sentinel: the 3D display could not start: %@", String(describing: error))
            return nil
        }
        let on = MTLDepthStencilDescriptor()
        on.depthCompareFunction = .less
        on.isDepthWriteEnabled = true
        let off = MTLDepthStencilDescriptor()
        off.depthCompareFunction = .always
        func map(_ size: Int) -> MTLTexture? {
            let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .depth32Float, width: size, height: size, mipmapped: false)
            d.usage = [.renderTarget, .shaderRead]
            d.storageMode = .private
            return device.makeTexture(descriptor: d)
        }
        guard let don = device.makeDepthStencilState(descriptor: on), let doff = device.makeDepthStencilState(descriptor: off),
              let near = map(SceneRenderer.nearSize), let far = map(SceneRenderer.farSize) else { return nil }
        depthOn = don; depthOff = doff; nearMap = near; farMap = far
    }

    /// The figures, from the app's resources or, run on its own, from beside the program.
    private static func figures() -> Data? {
        let name = "Sentinel_SentinelApp.bundle"
        let program = URL(fileURLWithPath: CommandLine.arguments[0]).resolvingSymlinksInPath().deletingLastPathComponent()
        let places = [Bundle.main.resourceURL, Bundle.main.executableURL?.deletingLastPathComponent(), program]
        for place in places {
            if let p = place, let file = Bundle(url: p.appendingPathComponent(name))?.resourceURL?.appendingPathComponent("Resources/Figures.mesh"),
               let d = try? Data(contentsOf: file) { return d }
        }
        NSLog("Sentinel: the figures (%@) are missing", name)
        return nil
    }

    // MARK: The land

    private struct LandVertex {
        var position: SIMD3<Float>, normal: SIMD3<Float>, colour: SIMD3<Float>
        /// Light from the sky, 0 to 1; how the tile is drawn: 1 with joints, 0 the sides.
        var open: Float, kind: Float
    }

    /// How much of the sky each corner of the land can see.
    private static func openness(_ h: [[Int]]) -> [[Float]] {
        let n = gridCorners
        return (0 ..< n).map { z in
            (0 ..< n).map { x in
                var sum: Float = 0
                for k in 0 ..< 16 {
                    let a = Float(k) / 16 * 2 * .pi
                    var steepest: Float = 0
                    for step in 1 ... 8 {
                        let d = Float(step) * 0.75
                        let px = Int((Float(x) + sin(a) * d).rounded()), pz = Int((Float(z) + cos(a) * d).rounded())
                        guard (0 ..< n).contains(px), (0 ..< n).contains(pz) else { break }
                        steepest = max(steepest, Float(h[pz][px] - h[z][x]) / d)
                    }
                    sum += 1 - steepest / (1 + steepest * steepest).squareRoot()
                }
                return sum / 16
            }
        }
    }

    private func landBuffer(_ l: LandscapeData, _ index: Int) -> (MTLBuffer, Int)? {
        if let have = land, have.number == l.landscapeStr, have.mood == index { return (have.buffer, have.count) }
        let mood = moods[index], h = l.corners
        let open = SceneRenderer.openness(h)
        var out: [LandVertex] = []

        func corner(_ x: Int, _ z: Int) -> SIMD3<Float> { [Float(x), Float(h[z][x]), Float(z)] }
        func triangle(_ c: [(Int, Int)], _ colour: SIMD3<Float>) {
            let p = c.map { corner($0.0, $0.1) }
            var n = simd_normalize(simd_cross(p[1] - p[0], p[2] - p[0]))
            if n.y < 0 { n = -n }
            for (i, q) in p.enumerated() {
                out.append(LandVertex(position: q, normal: n, colour: colour, open: open[c[i].1][c[i].0], kind: 1))
            }
        }
        for z in 0 ..< gridTiles {
            for x in 0 ..< gridTiles {
                let c = [(x, z), (x + 1, z), (x + 1, z + 1), (x, z + 1)]
                let y = c.map { h[$0.1][$0.0] }
                let odd = (x + z) & 1 == 1
                let colour = l.tiles[z][x].isFlat ? (odd ? mood.light : mood.dark) : mood.slope * (odd ? 1.15 : 0.70)
                // Folded along whichever diagonal keeps the higher ground.
                let split = y[0] + y[2] >= y[1] + y[3] ? [[0, 1, 2], [0, 2, 3]] : [[0, 1, 3], [1, 2, 3]]
                for t in split { triangle(t.map { c[$0] }, colour) }
            }
        }
        // The sides, down to nothing.
        let side = mood.slope * 0.55, m = gridTiles
        for i in 0 ..< m {
            for (a, b, n) in [((i, 0), (i + 1, 0), SIMD3<Float>(0, 0, -1)), ((m, i), (m, i + 1), SIMD3<Float>(1, 0, 0)),
                              ((i + 1, m), (i, m), SIMD3<Float>(0, 0, 1)), ((0, i + 1), (0, i), SIMD3<Float>(-1, 0, 0))] {
                let pa = corner(a.0, a.1), pb = corner(b.0, b.1)
                let fa = SIMD3<Float>(pa.x, 0, pa.z), fb = SIMD3<Float>(pb.x, 0, pb.z)
                for q in [fa, fb, pb, fa, pb, pa] { out.append(LandVertex(position: q, normal: n, colour: side, open: 0.8, kind: 0)) }
            }
        }
        guard let b = device.makeBuffer(bytes: out, length: out.count * MemoryLayout<LandVertex>.stride) else { return nil }
        land = (l.landscapeStr, index, b, out.count)
        return (b, out.count)
    }

    // MARK: Drawing

    private func targets(_ w: Int, _ h: Int) -> (colour: MTLTexture, depth: MTLTexture, picture: MTLTexture)? {
        if let t = target, t.picture.width == w, t.picture.height == h { return t }
        func texture(_ format: MTLPixelFormat, _ samples: Int, _ mode: MTLStorageMode) -> MTLTexture? {
            let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format, width: w, height: h, mipmapped: false)
            if samples > 1 { d.textureType = .type2DMultisample; d.sampleCount = samples }
            d.usage = .renderTarget
            d.storageMode = mode
            return device.makeTexture(descriptor: d)
        }
        guard let c = texture(.rgba8Unorm_srgb, SceneRenderer.samples, .memoryless), let z = texture(.depth32Float, SceneRenderer.samples, .memoryless),
              let p = texture(.rgba8Unorm_srgb, 1, .private) else { return nil }
        target = (c, z, p)
        return target
    }

    /// The light's view of a ball of the scene, its edges held to whole points of the map so
    /// that shadows do not shimmer.
    private static func light(_ centre: SIMD3<Float>, _ radius: Float, _ sun: SIMD3<Float>, _ size: Int) -> simd_float4x4 {
        let f = -sun, r = simd_normalize(simd_cross([0, 1, 0], f)), u = simd_cross(f, r)
        let step = 2 * radius / Float(size)
        let cx = (simd_dot(centre, r) / step).rounded() * step, cy = (simd_dot(centre, u) / step).rounded() * step
        let cz = simd_dot(centre, f), depth: Float = 60
        return simd_float4x4(rows: [SIMD4(r / radius, -cx / radius), SIMD4(u / radius, -cy / radius),
                                    SIMD4(f / (2 * depth), 0.5 - cz / (2 * depth)), SIMD4(0, 0, 0, 1)])
    }

    /// The scene's own part of the screen, this many points across and down.
    func image(_ s: Scene3D, width w: Int, height h: Int) -> CGImage? {
        let key = s.key
        if let l = last, l.key == key, l.width == w, l.height == h { return l.image }
        guard w > 0, h > 0, let t = targets(w, h), let commands = queue.makeCommandBuffer() else { return nil }
        let mood = moods[s.mood]

        var frame = Frame()
        let ahead = SIMD3<Float>(s.cosPitch * s.sinYaw, s.sinPitch, s.cosPitch * s.cosYaw)
        let right = SIMD3<Float>(s.cosYaw, 0, -s.sinYaw)
        let up = SIMD3<Float>(-s.sinPitch * s.sinYaw, s.cosPitch, -s.sinPitch * s.cosYaw)
        let fw = s.frame.z - s.frame.x, fh = s.frame.w - s.frame.y
        let near: Float = 0.04, far: Float = 220
        // Across, up and depth on the screen, from right, up and ahead of the eyes.
        let sx = 2 * s.focal / fw, sy = 2 * s.focal / fh
        let ox = 2 * (s.cx - s.frame.x) / fw - 1, oy = 1 - 2 * (s.cy - s.frame.y) / fh
        let a = far / (far - near)
        func row(_ v: SIMD3<Float>, _ d: Float = 0) -> SIMD4<Float> { SIMD4(v, d - simd_dot(v, s.eye)) }
        frame.view = simd_float4x4(rows: [row(right * sx + ahead * ox), row(up * sy + ahead * oy), row(ahead * a, -a * near), row(ahead)])
        frame.eye = SIMD4(s.eye, 1)
        let sun = simd_normalize(SIMD3<Float>(-0.80, 0.50, -0.42))
        frame.sun = SIMD4(sun, 0)
        frame.sunColour = SIMD4(mood.sun, 5)
        frame.top = SIMD4(mood.top, mood.stars)
        frame.low = SIMD4(mood.low, s.dip)
        frame.right = SIMD4(right / sx, 0)
        frame.up = SIMD4(up / sy, 0)
        frame.ahead = SIMD4(ahead - right * (ox / sx) - up * (oy / sy), 0)
        frame.aim = s.aim.map { SIMD4(Float($0.tx), Float($0.tz), $0.clear ? 1 : 2, 0) } ?? .zero
        frame.aim.w = Float((s.land?.landscapeNum ?? 0) % 997) * 7.31
        // Haze, whether there is land, how far the finest shadows reach, and how much brighter
        // than its sky a dark landscape's shadows are, so that the player can see into them.
        let skylight = simd_dot(mood.low + mood.top, SIMD3<Float>(0.21, 0.72, 0.07)) / 2
        frame.settings = SIMD4(s.haze, s.land == nil ? 0 : 1, s.focus, max(1.2, 1 + (0.28 - skylight) * 24))

        // The finest shadows cover the part of the view up to the focus.
        let spread = max(fw, fh) / 2 / s.focal + abs(s.cy - (s.frame.y + s.frame.w) / 2) / s.focal
        let nearRadius = max(1.5, simd_length(SIMD2(s.focus / 2, s.focus * spread * 1.15)))
        frame.nearLight = SceneRenderer.light(s.eye + ahead * (s.focus / 2), nearRadius, sun, SceneRenderer.nearSize)
        frame.farLight = SceneRenderer.light([15.5, 5, 15.5], 24, sun, SceneRenderer.farSize)

        let ground = s.land.flatMap { landBuffer($0, s.mood) }
        let shadowed = s.land != nil
        if shadowed || s.focus > 0 {
            for (texture, matrix, wanted) in [(nearMap, frame.nearLight, s.focus > 0), (farMap, frame.farLight, shadowed)] where wanted {
                let pass = MTLRenderPassDescriptor()
                pass.depthAttachment.texture = texture
                pass.depthAttachment.loadAction = .clear
                pass.depthAttachment.storeAction = .store
                pass.depthAttachment.clearDepth = 1
                guard let e = commands.makeRenderCommandEncoder(descriptor: pass) else { return nil }
                var m = matrix
                e.setDepthStencilState(depthOn)
                e.setDepthClipMode(.clamp)
                e.setDepthBias(1, slopeScale: 2, clamp: 0.01)
                e.setVertexBytes(&m, length: MemoryLayout<simd_float4x4>.stride, index: 1)
                if let (b, n) = ground {
                    e.setRenderPipelineState(landShadow)
                    e.setVertexBuffer(b, offset: 0, index: 0)
                    e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: n)
                }
                e.setRenderPipelineState(figureShadow)
                e.setVertexBuffer(vertices, offset: 0, index: 0)
                for f in s.figures { draw(f, e) }
                e.endEncoding()
            }
        }

        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = t.colour
        pass.colorAttachments[0].resolveTexture = t.picture
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .multisampleResolve
        pass.depthAttachment.texture = t.depth
        pass.depthAttachment.loadAction = .clear
        pass.depthAttachment.storeAction = .dontCare
        pass.depthAttachment.clearDepth = 1
        guard let e = commands.makeRenderCommandEncoder(descriptor: pass) else { return nil }
        e.setVertexBytes(&frame, length: MemoryLayout<Frame>.stride, index: 1)
        e.setFragmentBytes(&frame, length: MemoryLayout<Frame>.stride, index: 1)
        e.setFragmentTexture(nearMap, index: 0)
        e.setFragmentTexture(farMap, index: 1)
        e.setFragmentBuffer(materials, offset: 0, index: 2)
        e.setDepthStencilState(depthOff)
        e.setRenderPipelineState(skyPipeline)
        e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        e.setDepthStencilState(depthOn)
        if let (b, n) = ground {
            e.setRenderPipelineState(landPipeline)
            e.setVertexBuffer(b, offset: 0, index: 0)
            e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: n)
        }
        e.setRenderPipelineState(figurePipeline)
        e.setVertexBuffer(vertices, offset: 0, index: 0)
        for f in s.figures where !f.shadowOnly {
            // Leave out whatever is behind or well to the side.
            let c = SIMD3<Float>(f.x, f.y + 0.55 * f.scale, f.z) - s.eye, r = 0.85 * f.scale
            let z = simd_dot(c, ahead), x = simd_dot(c, right)
            if z < -r || abs(x + z * ox / sx) > (z + r) / sx + r * 1.6 { continue }
            draw(f, e)
        }
        e.endEncoding()

        let stride = w * 4
        guard let buffer = pictureBuffer(stride * h), let copy = commands.makeBlitCommandEncoder() else { return nil }
        copy.copy(from: t.picture, sourceSlice: 0, sourceLevel: 0, sourceOrigin: MTLOrigin(), sourceSize: MTLSize(width: w, height: h, depth: 1),
                  to: buffer, destinationOffset: 0, destinationBytesPerRow: stride, destinationBytesPerImage: stride * h)
        copy.endEncoding()
        commands.commit()
        commands.waitUntilCompleted()
        guard commands.status == .completed, let image = picture(buffer, w, h) else { return nil }
        last = (key, w, h, image)
        return image
    }

    private func draw(_ f: Scene3D.Figure, _ e: MTLRenderCommandEncoder) {
        let a = f.yaw / 128 * Float.pi
        var p = Placing(place: SIMD4(f.x, f.y, f.z, f.scale), turn: SIMD4(sin(a), cos(a), f.fade, f.locked ? 1 : 0))
        e.setVertexBytes(&p, length: MemoryLayout<Placing>.stride, index: 3)
        e.setFragmentBytes(&p, length: MemoryLayout<Placing>.stride, index: 3)
        let m = meshes[f.type.rawValue]
        e.drawIndexedPrimitives(type: .triangle, indexCount: m.indexCount, indexType: .uint32, indexBuffer: indices,
                                indexBufferOffset: m.firstIndex * 4, instanceCount: 1, baseVertex: m.firstVertex, baseInstance: 0)
    }

    // MARK: Pictures

    private func pictureBuffer(_ length: Int) -> MTLBuffer? {
        spareLock.lock()
        defer { spareLock.unlock() }
        spare.removeAll { $0.length != length }
        return spare.popLast() ?? device.makeBuffer(length: length, options: .storageModeShared)
    }

    /// The buffer as a picture, without copying it. It is used again once the picture is let go.
    private func picture(_ buffer: MTLBuffer, _ w: Int, _ h: Int) -> CGImage? {
        final class Hold {
            let owner: SceneRenderer, buffer: MTLBuffer
            init(_ o: SceneRenderer, _ b: MTLBuffer) { owner = o; buffer = b }
        }
        let hold = Unmanaged.passRetained(Hold(self, buffer))
        guard let provider = CGDataProvider(dataInfo: hold.toOpaque(), data: buffer.contents(), size: w * h * 4, releaseData: { info, _, _ in
            let h = Unmanaged<Hold>.fromOpaque(info!).takeRetainedValue()
            h.owner.spareLock.lock()
            if h.owner.spare.count < 3 { h.owner.spare.append(h.buffer) }
            h.owner.spareLock.unlock()
        }) else { hold.release(); return nil }
        return CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue), provider: provider, decode: nil,
                       shouldInterpolate: true, intent: .defaultIntent)
    }
}

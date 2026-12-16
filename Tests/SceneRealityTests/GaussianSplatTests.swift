import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif
#if canImport(Metal)
import Metal
#endif
import SceneCore
@testable import SceneReality
import SceneSDL
import SDL3Swift
import Testing

@MainActor private func hasVideo() throws -> Bool {
    do {
        try SDL.initialize(subSystems: [.video])
        return true
    } catch {
        if ProcessInfo.processInfo.environment["SCENE_REQUIRE_RENDER_TESTS"] == "1" { throw error }
        return false
    }
}

private struct Splat {
    var position = SIMD3<Float>.zero
    var scale = SIMD3<Float>(repeating: 0.2)
    var rotation = SIMD4<Float>(0, 0, 0, 1)
    var opacity: Float = 1
    /// White, by the first coefficient.
    var harmonics = [SIMD3<Float>(repeating: 0.5 / 0.28209479)]
}

/// Clouds of splats: how they're read, and that they look as RealityKit draws the same ones.
@MainActor
@Suite struct GaussianSplatTests {

    private static func buffer(_ floats: [Float]) throws -> LowLevelBuffer {
        let buffer = try LowLevelBuffer(descriptor: .init(capacity: floats.count * 4))
        buffer.withUnsafeMutableBytes { bytes in floats.withUnsafeBytes { bytes.copyMemory(from: $0) } }
        return buffer
    }

    fileprivate static func resource(_ splats: [Splat], _ degree: GaussianSplatResource.SphericalHarmonicDegree = .zero) throws -> GaussianSplatResource {
        func descriptor(_ floats: [Float], _ format: MTLAttributeFormat, _ stride: Int) throws -> GaussianSplatResource.BufferDescriptor {
            .init(buffer: try buffer(floats), format: format, stride: stride, offset: 0)
        }
        func list(_ v: SIMD3<Float>) -> [Float] { [v.x, v.y, v.z] }
        let made = GaussianSplatResource(try .init(count: splats.count, position: descriptor(splats.flatMap { list($0.position) }, .float3, 12),
                                                   scale: descriptor(splats.flatMap { list($0.scale) }, .float3, 12),
                                                   rotation: descriptor(splats.flatMap { [$0.rotation.x, $0.rotation.y, $0.rotation.z, $0.rotation.w] }, .float4, 16),
                                                   opacity: descriptor(splats.map(\.opacity), .float, 4),
                                                   sphericalHarmonics: (descriptor(splats.flatMap { $0.harmonics.flatMap(list) }, .float3, 12 * degree.count), degree)))
        made.projectionMode = .perspective
        return made
    }

    @Test("Positions are float3s there's room for, as RealityKit asks")
    func problems() throws {
        let buffer = try LowLevelBuffer(descriptor: .init(capacity: 160))
        func make(_ format: MTLAttributeFormat, _ stride: Int, _ offset: Int = 0, count: Int = 10) throws {
            func other(_ format: MTLAttributeFormat) -> GaussianSplatResource.BufferDescriptor { .init(buffer: buffer, format: format, stride: 16, offset: 0) }
            _ = try GaussianSplatResource.BufferResource(count: count, position: .init(buffer: buffer, format: format, stride: stride, offset: offset), scale: other(.float3),
                                                         rotation: other(.float4), opacity: other(.float), sphericalHarmonics: (other(.float3), .zero))
        }
        try make(.float3, 12)
        try make(.float3, 12, count: 0)
        #expect(throws: (any Error).self) { try make(.float4, 16) }
        #expect(throws: (any Error).self) { try make(.float3, 4) }
        #expect(throws: (any Error).self) { try make(.float3, 12, 64) }
        #expect(throws: (any Error).self) { try make(.float3, 12, count: 100) }
        let resource = try Self.resource([Splat()])
        resource.projectionMode = .tangential
        #expect(resource.scaleActivation == .identity && resource.opacityActivation == .identity && resource.sortingMode == .depth)
    }

    @Test("Colours vary with where they're seen from, as RealityKit's do")
    func harmonics() {
        // Seen from in front by an entity turned 0.9 about (0.3, 1, 0.2): what RealityKit drew for each coefficient alone.
        let turn = Quaternion(angle: 0.9, around: SIMD3<Float>(0.3, 1, 0.2).normalized)
        let direction = turn.inverse.act(SIMD3(0, 0, -1))
        for (index, level) in [36, 38, 61, 114, 80, 81, 97, 68, 79, 28, 24, 45].enumerated() {
            var coefficients = Array(repeating: SIMD3<Float>.zero, count: 16)
            coefficients[index + 4] = SIMD3(repeating: 0.4)
            var color = SIMD3<Float>(repeating: 0.5)
            GaussianSplatResource.addHarmonics(coefficients[...], direction, to: &color)
            #expect(abs(pow((color.x + 0.055) / 1.055, 2.4) * 255 - Float(level)) < 1.5, "coefficient \(index + 4)")
        }
    }

    @Test("Splats are sorted from the farthest, whichever way they're given and turned")
    func sorting() throws {
        let cloud = try Self.resource([Splat(position: SIMD3(0, 0, 0.3)), Splat(position: SIMD3(0, 0, -0.3)), Splat(position: SIMD3(0, 0, 5))])
        func depths(_ place: Matrix4x4) -> [Float] {
            let positions = cloud.mesh(modelView: place, isOrthographic: false)?.mesh.positions ?? []
            return stride(from: 0, to: positions.count, by: 4).map { positions[$0].z }
        }
        let away = Matrix4x4(translation: SIMD3(0, 0, -2))
        #expect(depths(away) == [-2.3, -1.7], "what's behind the camera isn't drawn")
        #expect(depths(away * Matrix4x4(rotation: Quaternion(angle: .pi, around: SIMD3(0, 1, 0)))).count == 3)
        #expect(depths(away * Matrix4x4(rotation: Quaternion(angle: .pi, around: SIMD3(0, 1, 0)))).sorted() == depths(away * Matrix4x4(rotation: Quaternion(angle: .pi, around: SIMD3(0, 1, 0)))))

        let key = cloud.mesh(modelView: away, isOrthographic: false)?.key
        #expect(cloud.mesh(modelView: away, isOrthographic: false)?.key == key, "nothing's changed")
        cloud.bufferResource?.position.buffer.withUnsafeMutableBytes { $0.storeBytes(of: -0.5, toByteOffset: 8, as: Float.self) }
        #expect(cloud.mesh(modelView: away, isOrthographic: false)?.key != key && depths(away) == [-2.5, -2.3])
    }

    @Test("Bounds reach as far each way from the middle as the splats do across")
    func bounds() throws {
        let entity = Entity()
        entity.components.set(GaussianSplatComponent(try Self.resource([Splat(position: SIMD3(-1, -1, -1)), Splat(position: SIMD3(1, 1, 1))])))
        #expect(entity.visualBounds(relativeTo: nil) == BoundingBox(min: SIMD3(repeating: -2), max: SIMD3(repeating: 2)))
    }

    @Suite(.serialized, .enabled("Needs a display") { try await hasVideo() })
    @MainActor
    struct Drawing {

        /// Levels out from the middle, each two pixels from the last, to the right and up.
        private func levels(_ cloud: GaussianSplatResource, mapped: Bool = false, _ change: (Entity) -> Void = { _ in }) throws -> (right: [Int], up: [Int], middle: SIMD3<Int>) {
            let view = ARView(frame: CGRect(x: 0, y: 0, width: 65, height: 65), backend: try SDLOffscreenRenderBackend(profile: .core))
            view.mapsTones = mapped
            view.environment.background = .color(.black)
            let camera = PerspectiveCamera(), entity = Entity(), anchor = AnchorEntity(world: .zero)
            camera.position.z = 2
            entity.components.set(GaussianSplatComponent(cloud))
            change(entity)
            anchor.addChild(camera)
            anchor.addChild(entity)
            view.scene.addAnchor(anchor)
            let image = try #require(view.renderFrame(atTime: 0))
            func level(_ x: Int, _ y: Int, _ i: Int = 1) -> Int { Int(image.pixels[y * image.bytesPerRow + x * 4 + i]) }
            return ((0..<9).map { level(32 + $0 * 2, 32) }, (0..<9).map { level(32, 32 - $0 * 2) }, SIMD3(level(32, 32, 0), level(32, 32), level(32, 32, 2)))
        }

        /// What RealityKit drew, in linear light, as this view's levels.
        private func matches(_ levels: [Int], _ linear: [Int]) -> Bool {
            zip(levels, linear).allSatisfy { level, value in
                let l = Float(value) / 255
                return abs(Float(level) - 255 * (l <= 0.0031308 ? l * 12.92 : 1.055 * pow(l, 1 / 2.4) - 0.055)) < 9
            }
        }

        @Test("A splat fades as RealityKit's does, as wide as it's scaled and turned")
        func shape() throws {
            let round = [255, 221, 144, 72, 28, 9, 3, 1, 0], wide = [255, 246, 221, 185, 144, 105, 72, 46, 28], narrow = [255, 144, 28, 3, 0, 0, 0, 0, 0]
            let white = try levels(GaussianSplatTests.resource([Splat()]))
            #expect(matches(white.right, round) && matches(white.up, round), "\(white)")
            let mapped = try levels(GaussianSplatTests.resource([Splat()]), mapped: true).right
            #expect(matches(mapped, [170, 153, 107, 53, 19, 4, 1, 0, 0]), "\(mapped)")
            let half = try levels(GaussianSplatTests.resource([Splat(opacity: 0.5)]))
            #expect(matches(half.right, [55, 48, 32, 17, 7, 3, 1, 0, 0]), "\(half)")
            let tall = try levels(GaussianSplatTests.resource([Splat(scale: SIMD3(0.4, 0.1, 0.1), rotation: SIMD4(0, 0, 0.7071, 0.7071))]))
            #expect(matches(tall.right, narrow) && matches(tall.up, wide), "\(tall)")
            let scaled = try levels(GaussianSplatTests.resource([Splat(scale: SIMD3(repeating: 0.1))])) { $0.scale = SIMD3(repeating: 2) }
            #expect(matches(scaled.right, round), "\(scaled)")
            let cloud = try GaussianSplatTests.resource([Splat(scale: SIMD3(repeating: -1.6), opacity: 0)])
            cloud.scaleActivation = .exponential
            cloud.opacityActivation = .sigmoid
            #expect(try matches(levels(cloud).right, [55, 48, 32, 17, 7, 3, 1, 0, 0]))
        }

        @Test("The nearer covers the farther, and things in front of a splat hide it")
        func covering() throws {
            let near = Splat(position: SIMD3(0, 0, 0.3), harmonics: [SIMD3(-2, 2, -2)]), far = Splat(position: SIMD3(0, 0, -0.3), harmonics: [SIMD3(2, -2, -2)])
            for splats in [[near, far], [far, near]] {
                let middle = try levels(GaussianSplatTests.resource(splats)).middle
                #expect(middle.x < 12 && middle.y > 240 && middle.z < 12, "\(middle)")
            }
            func wall(_ z: Float) throws -> SIMD3<Int> {
                try levels(GaussianSplatTests.resource([Splat()])) {
                    let wall = ModelEntity(mesh: .generatePlane(width: 3, height: 3), materials: [UnlitMaterial(color: .red)])
                    wall.position.z = z
                    $0.addChild(wall)
                }.middle
            }
            let before = try wall(0.5), behind = try wall(-0.5)
            #expect(before.x > 200 && before.y < 40 && behind.y > 240)
        }
    }
}

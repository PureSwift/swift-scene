import Foundation
import Testing
import SceneGraph
import SceneFormats
import SceneCore
import SceneSDL
import SDL3Swift

/// Whether a window can be opened here: not on a headless build machine. SDL's video starts on the main thread.
@MainActor
private func canOpenWindow() throws -> Bool {
    do {
        try SDL.initialize(subSystems: [.video])
        return true
    } catch {
        // Required CI tests must report initialization failures instead of being skipped.
        if ProcessInfo.processInfo.environment["SCENE_REQUIRE_RENDER_TESTS"] == "1" { throw error }
        return false
    }
}

// One window at a time: SDL's video functions want a single thread.
@Suite(.serialized, .enabled("Needs a display") { try await canOpenWindow() })
@MainActor
struct OpenGLRendererTests {

    private func makeBackend() throws -> SDLRenderBackend {
        try SDLRenderBackend(title: "test", width: 64, height: 64, sampleCount: 0, isResizable: false, isHidden: true)
    }

    /// A unit quad facing +z at the origin.
    private let quad = MeshBuffer(
        vertexCount: 4,
        streams: [
            VertexStream(semantic: .position, vectors: [SIMD3<Float>(-1, -1, 0), SIMD3(1, -1, 0), SIMD3(1, 1, 0), SIMD3(-1, 1, 0)]),
            VertexStream(semantic: .textureCoordinate(0), vectors: [SIMD2<Float>(0, 1), SIMD2(1, 1), SIMD2(1, 0), SIMD2(0, 0)]),
        ],
        indices: IndexBuffer([0, 1, 2, 0, 2, 3]),
        submeshes: [Submesh(range: 0..<6, materialIndex: 0)]
    )

    private func pixel(_ image: ImageBuffer, x: Int, y: Int) -> SIMD4<UInt8> {
        let p = y * image.bytesPerRow + x * 4
        return SIMD4(image.pixels[p], image.pixels[p + 1], image.pixels[p + 2], image.pixels[p + 3])
    }

    @Test(arguments: ["comparison", "textured", "normal-mapped", "multi-material"])
    func archivedSceneMatchesAppleReference(_ name: String) throws {
        let sceneURL = try #require(Bundle.module.url(forResource: name, withExtension: "scn", subdirectory: "Fixtures"))
        let referenceURL = try #require(Bundle.module.url(forResource: name == "comparison" ? "apple-scenekit" : name + "-apple", withExtension: "png", subdirectory: "Fixtures"))
        let scene = try SceneAssetFile(url: sceneURL).load()
        let reference = try TextureImageLoader.decodeImage([UInt8](Data(contentsOf: referenceURL)))
        let backend = try SDLRenderBackend(title: "SCN comparison", width: 1280, height: 720,
                                           sampleCount: 4, isResizable: false, isHidden: true)
        let renderer = SceneRenderer(backend: backend, scene: scene)
        let camera = Node()
        camera.camera = Camera()
        camera.camera?.fieldOfView = 60
        camera.camera?.projectionDirection = .vertical
        camera.camera?.zNear = 0.01
        camera.camera?.zFar = 1000
        camera.transform = try #require(Matrix4x4.lookAt(
            eye: SIMD3(5.3448873, 4.2767897, 8.891592), target: SIMD3(0.5, 0.75, 0.5), up: SIMD3(0, 1, 0)
        ).inverted)
        renderer.pointOfView = camera
        var commands = try backend.beginFrame(target: RenderTargetDescriptor(
            width: 1280, height: 720, clearColor: SIMD4(0.05, 0.06, 0.08, 1)))
        renderer.encode(scene, target: commands.target, into: &commands)
        let actual = try backend.snapshot(commands)
        try #require(actual.width == reference.width && actual.height == reference.height)
        func metrics(_ actual: ImageBuffer) -> (coverage: Int, overlap: Double, error: Double) {
            var intersection = 0, union = 0, error = 0
            for y in 0..<actual.height {
                for x in 0..<actual.width {
                    let a = pixel(reference, x: x, y: y), b = pixel(actual, x: x, y: y)
                    let backgroundA = pixel(reference, x: 0, y: 0), backgroundB = pixel(actual, x: 0, y: 0)
                    let foregroundA = (0..<3).contains { abs(Int(a[$0]) - Int(backgroundA[$0])) > 12 }
                    let foregroundB = (0..<3).contains { abs(Int(b[$0]) - Int(backgroundB[$0])) > 12 }
                    if foregroundA || foregroundB { union += 1 }
                    if foregroundA && foregroundB {
                        intersection += 1
                        for channel in 0..<3 { error += abs(Int(a[channel]) - Int(b[channel])) }
                    }
                }
            }
            return (intersection, Double(intersection) / Double(max(union, 1)), Double(error) / Double(max(intersection * 3, 1)))
        }
        let measured = metrics(actual)
        // Reject empty geometry; permit small driver and raster-edge differences.
        #expect(measured.coverage > 10_000)
        #expect(measured.overlap > 0.98)
        #expect(measured.error < 6)
        if name != "comparison" {
            let geometry = try #require(scene.rootNode.childNode(named: "box")?.geometry)
            switch name {
            case "textured": geometry.materials[0].descriptor.diffuse = .color(SIMD4(repeating: 1))
            case "normal-mapped": geometry.materials[0].descriptor.normal = .color(SIMD4(0.5, 0.5, 1, 1))
            default: geometry.materials = [geometry.materials[0]]
            }
            var omitted = try backend.beginFrame(target: commands.target)
            renderer.encode(scene, target: omitted.target, into: &omitted)
            // Each fixture must detect omission of the feature it covers.
            let omissionError = metrics(try backend.snapshot(omitted)).error
            #expect(omissionError > 6)
        }
    }

    @Test func clearsToColor() throws {
        let backend = try makeBackend()
        let target = RenderTargetDescriptor(width: 64, height: 64, clearColor: SIMD4(1, 0, 0, 1))
        let image = try backend.snapshot(RecordedCommandBuffer(target: target))
        #expect(pixel(image, x: 32, y: 32) == SIMD4(255, 0, 0, 255))
    }

    @Test func drawsUnlitQuadOverClear() throws {
        let backend = try makeBackend()
        var commands = RecordedCommandBuffer(target: RenderTargetDescriptor(width: 64, height: 64, clearColor: SIMD4(0, 0, 0, 1)))
        commands.setCamera(CameraUniforms(
            viewMatrix: .lookAt(eye: SIMD3(0, 0, 4), target: .zero, up: SIMD3(0, 1, 0)),
            projectionMatrix: .perspective(verticalFieldOfView: .pi / 3, aspectRatio: 1, near: 0.1, far: 10)
        ))
        commands.drawImmediate(quad, materials: [.unlit(color: SIMD4(0, 1, 0, 1))], transform: .identity)
        let image = try backend.snapshot(commands)
        // The middle is the quad's, the corner the clear colour's.
        #expect(pixel(image, x: 32, y: 32) == SIMD4(0, 255, 0, 255))
        #expect(pixel(image, x: 0, y: 0) == SIMD4(0, 0, 0, 255))
    }

    /// Linear colours are written as sRGB; display colours, QuickDraw 3D's, as they are.
    @Test(arguments: [(RenderTargetDescriptor.ColorSpace.linear, 186 as UInt8, 136 as UInt8),
                      (.display, 128, 64)])
    func colorSpaceDecidesTheGamma(_ colorSpace: RenderTargetDescriptor.ColorSpace, _ half: UInt8, _ quarter: UInt8) throws {
        let backend = try makeBackend()
        var commands = RecordedCommandBuffer(target: RenderTargetDescriptor(
            width: 64, height: 64, clearColor: SIMD4(0.25, 0.25, 0.25, 1), colorSpace: colorSpace))
        commands.setCamera(CameraUniforms(
            viewMatrix: .lookAt(eye: SIMD3(0, 0, 4), target: .zero, up: SIMD3(0, 1, 0)),
            projectionMatrix: .perspective(verticalFieldOfView: .pi / 3, aspectRatio: 1, near: 0.1, far: 10)
        ))
        commands.drawImmediate(quad, materials: [.unlit(color: SIMD4(0.5, 0.5, 0.5, 1))], transform: .identity)
        let image = try backend.snapshot(commands)
        let middle = pixel(image, x: 32, y: 32), corner = pixel(image, x: 0, y: 0)
        #expect(abs(Int(middle.x) - Int(half)) <= 1, "\(middle)")
        #expect(abs(Int(corner.x) - Int(quarter)) <= 1, "\(corner)")
    }

    @Test func samplesTextureRightWayUp() throws {
        let backend = try makeBackend()
        // Two rows: red on top, blue below.
        let texture = ImageBuffer(width: 1, height: 2, format: .rgba8, pixels: [255, 0, 0, 255, 0, 0, 255, 255])
        var material = MaterialDescriptor.unlit(color: SIMD4(1, 1, 1, 1))
        material.diffuse = MaterialProperty(.texture(.image(texture)), sampler: TextureSampler(minificationFilter: .nearest, magnificationFilter: .nearest))
        var commands = RecordedCommandBuffer(target: RenderTargetDescriptor(width: 64, height: 64))
        commands.setCamera(CameraUniforms(viewMatrix: .identity, projectionMatrix: .identity))
        commands.drawImmediate(quad, materials: [material], transform: .identity)
        let image = try backend.snapshot(commands)
        #expect(pixel(image, x: 32, y: 8) == SIMD4(255, 0, 0, 255))
        #expect(pixel(image, x: 32, y: 56) == SIMD4(0, 0, 255, 255))
    }
    @Test func alphaModesAndTextureFactors() throws {
        let backend = try makeBackend()
        let texture = ImageBuffer(width: 1, height: 1, format: .rgba8, pixels: [255, 255, 255, 64])
        var material = MaterialDescriptor.unlit(color: SIMD4(repeating: 1))
        material.diffuse = .texture(.image(texture))
        material.diffuseFactor = SIMD4(0, 1, 0, 1)
        func render(_ material: MaterialDescriptor) throws -> SIMD4<UInt8> {
            var commands = RecordedCommandBuffer(target: RenderTargetDescriptor(width: 64, height: 64, clearColor: SIMD4(1, 0, 0, 1)))
            commands.setCamera(CameraUniforms(viewMatrix: .identity, projectionMatrix: .identity))
            commands.drawImmediate(quad, materials: [material], transform: .identity)
            return pixel(try backend.snapshot(commands), x: 32, y: 32)
        }
        material.alphaMode = .opaque
        #expect(try render(material) == SIMD4(0, 255, 0, 255))
        material.alphaMode = .mask(cutoff: 0.5)
        #expect(try render(material) == SIMD4(255, 0, 0, 255))
        material.alphaMode = .blend
        let blend = try render(material)
        #expect(blend.x > 180 && blend.y > 55 && blend.y < 75)
    }

    /// Translucent, additive and multiplied quads over an opaque clear leave the frame opaque, and blend colour
    /// as before.
    @Test func blendingKeepsAnOpaqueFrameOpaque() throws {
        let backend = try makeBackend()
        func render(_ mode: BlendMode, color: SIMD4<Float>) throws -> SIMD4<UInt8> {
            var material = MaterialDescriptor.unlit(color: color)
            material.alphaMode = .blend
            material.blendMode = mode
            var commands = RecordedCommandBuffer(target: RenderTargetDescriptor(
                width: 64, height: 64, clearColor: SIMD4(0.5, 0.5, 0.5, 1), colorSpace: .display))
            commands.setCamera(CameraUniforms(viewMatrix: .identity, projectionMatrix: .identity))
            commands.drawImmediate(quad, materials: [material], transform: .identity)
            return pixel(try backend.snapshot(commands), x: 32, y: 32)
        }
        let over = try render(.alpha, color: SIMD4(1, 0, 0, 0.25))
        #expect(over.w == 255, "\(over)")
        #expect(abs(Int(over.x) - 160) <= 2 && abs(Int(over.y) - 96) <= 2, "\(over)")
        let added = try render(.add, color: SIMD4(0, 0, 0.5, 0.5))
        #expect(added.w == 255, "\(added)")
        #expect(abs(Int(added.z) - 191) <= 2 && abs(Int(added.x) - 128) <= 2, "\(added)")
        let multiplied = try render(.multiply, color: SIMD4(0.5, 1, 1, 0.5))
        #expect(multiplied.w == 255, "\(multiplied)")
    }

    @Test func secondaryUVsAndSamplerIsolation() throws {
        let backend = try makeBackend()
        let image = ImageBuffer(width: 2, height: 1, format: .rgba8, pixels: [255, 0, 0, 255, 0, 255, 0, 255])
        var mesh = quad
        mesh.streams.append(VertexStream(semantic: .textureCoordinate(1), vectors: Array(repeating: SIMD2<Float>(1.25, 0.5), count: 4)))
        var material = MaterialDescriptor.unlit(color: SIMD4(repeating: 1))
        material.diffuse = MaterialProperty(.texture(.image(image)), sampler: TextureSampler(wrapS: .repeat, minificationFilter: .nearest, magnificationFilter: .nearest), mappingChannel: 1)
        // Binding this same image on a second unit must not change the diffuse sampler.
        material.emission = MaterialProperty(.texture(.image(image)), sampler: TextureSampler(wrapS: .clamp), mappingChannel: 1)
        material.emissionFactor = .zero
        var commands = RecordedCommandBuffer(target: RenderTargetDescriptor(width: 64, height: 64))
        commands.setCamera(CameraUniforms(viewMatrix: .identity, projectionMatrix: .identity))
        commands.drawImmediate(mesh, materials: [material], transform: .identity)
        #expect(pixel(try backend.snapshot(commands), x: 32, y: 32) == SIMD4(255, 0, 0, 255))
    }

    @Test(arguments: [0, 1], ["diffuse", "emission", "normal", "occlusion", "metallicRoughness"])
    func independentTextureTransforms(channel: Int, slot: String) throws {
        let backend = try makeBackend()
        var mesh = quad
        mesh.streams.append(VertexStream(semantic: .normal, vectors: Array(repeating: SIMD3<Float>(0, 0, 1), count: 4)))
        mesh.streams.append(VertexStream(semantic: .textureCoordinate(1), vectors: [SIMD2<Float>(1, 1), SIMD2(0, 1), SIMD2(0, 0), SIMD2(1, 0)]))
        let colors: [UInt8] = slot == "normal"
            ? [128, 128, 255, 255, 255, 128, 128, 255]
            : [32, 32, 32, 255, 224, 224, 224, 255]
        let sampler = TextureSampler(wrapS: .repeat, minificationFilter: .nearest, magnificationFilter: .nearest)
        func render(transformed: Bool, swapped: Bool) throws -> SIMD4<UInt8> {
            let pixels = swapped ? Array(colors[4..<8]) + Array(colors[0..<4]) : colors
            let image = ImageBuffer(width: 2, height: 1, format: .rgba8, pixels: pixels)
            let property = MaterialProperty(.texture(.image(image)), sampler: sampler, mappingChannel: channel,
                contentsTransform: transformed ? Matrix4x4(translation: SIMD3(0.5, 0, 0)) : .identity)
            var material = MaterialDescriptor.lambert(diffuse: SIMD4(repeating: 0.5))
            switch slot {
            case "diffuse": material.diffuse = property
            case "emission": material.emission = property
            case "normal": material.normal = property
            case "occlusion": material.ambientOcclusion = property
            default:
                material.lightingModel = .physicallyBased
                material.metalness = property
                material.roughness = property
            }
            var commands = RecordedCommandBuffer(target: RenderTargetDescriptor(width: 64, height: 64))
            commands.setCamera(CameraUniforms(viewMatrix: .identity, projectionMatrix: .identity))
            commands.setLights([
                LightInstance(light: LightDescriptor(kind: .ambient, intensity: 200), worldTransform: .identity),
                LightInstance(light: LightDescriptor(kind: .directional, intensity: 300), worldTransform: .identity)
            ])
            commands.drawImmediate(mesh, materials: [material], transform: .identity)
            return pixel(try backend.snapshot(commands), x: 16, y: 32)
        }
        let actual = try render(transformed: true, swapped: false)
        // Translating half a repeating two-texel image must match swapping its texels.
        #expect(actual == (try render(transformed: false, swapped: true)))
        #expect(actual != (try render(transformed: false, swapped: false)))
    }

    @Test func diffuseTransformDoesNotMoveEmission() throws {
        let backend = try makeBackend()
        let image = ImageBuffer(width: 2, height: 1, format: .rgba8, pixels: [255, 0, 0, 255, 0, 255, 0, 255])
        let sampler = TextureSampler(wrapS: .repeat, minificationFilter: .nearest, magnificationFilter: .nearest)
        var material = MaterialDescriptor.unlit(color: SIMD4(repeating: 1))
        material.diffuse = MaterialProperty(.texture(.image(image)), sampler: sampler,
            contentsTransform: Matrix4x4(translation: SIMD3(0.5, 0, 0)))
        material.emission = MaterialProperty(.texture(.image(image)), sampler: sampler)
        var commands = RecordedCommandBuffer(target: RenderTargetDescriptor(width: 64, height: 64))
        commands.setCamera(CameraUniforms(viewMatrix: .identity, projectionMatrix: .identity))
        commands.drawImmediate(quad, materials: [material], transform: .identity)
        // Shifted green diffuse plus unshifted red emission must be yellow.
        #expect(pixel(try backend.snapshot(commands), x: 16, y: 32) == SIMD4(255, 255, 0, 255))
    }

    @Test func aDoubleSidedSurfaceIsLitOnTheSideTheEyeSees() throws {
        let backend = try makeBackend()
        var mesh = quad
        mesh.streams.append(VertexStream(semantic: .normal, vectors: Array(repeating: SIMD3<Float>(0, 0, 1), count: 4)))
        var material = MaterialDescriptor.lambert(diffuse: SIMD4(repeating: 1))
        material.isDoubleSided = true
        // The eye looks down -z; a directional light shines down -z from the eye's side, or up +z from behind.
        func render(turned: Bool, lightBehind: Bool) throws -> UInt8 {
            var commands = RecordedCommandBuffer(target: RenderTargetDescriptor(width: 64, height: 64))
            commands.setCamera(CameraUniforms(viewMatrix: .identity, projectionMatrix: .identity))
            let light = LightDescriptor(kind: .directional, intensity: 1000)
            let lightTransform = Matrix4x4(rotation: Quaternion(angle: lightBehind ? .pi : 0, around: SIMD3(0, 1, 0)))
            commands.setLights([LightInstance(light: light, worldTransform: lightTransform)])
            // Turned, the quad shows the eye its back: its winding and its normals face away.
            let transform = Matrix4x4(rotation: Quaternion(angle: turned ? .pi : 0, around: SIMD3(0, 1, 0)))
            commands.drawImmediate(mesh, materials: [material], transform: transform)
            return pixel(try backend.snapshot(commands), x: 32, y: 32).x
        }
        let front = try render(turned: false, lightBehind: false)
        #expect(front > 200)
        #expect(try render(turned: true, lightBehind: false) == front)
        #expect(try render(turned: false, lightBehind: true) < 10)
        #expect(try render(turned: true, lightBehind: true) < 10)
    }

    @Test func punctualLightsUseInverseSquareFalloffAndRange() throws {
        let backend = try makeBackend()
        var mesh = quad
        mesh.streams.append(VertexStream(semantic: .normal, vectors: Array(repeating: SIMD3<Float>(0, 0, 1), count: 4)))
        func render(distance: Float, range: Float = 0, model: LightDescriptor.FalloffModel = .inverseSquare,
                    spotAngle: Float? = nil) throws -> Float {
            var commands = RecordedCommandBuffer(target: RenderTargetDescriptor(width: 64, height: 64))
            commands.setCamera(CameraUniforms(viewMatrix: .identity, projectionMatrix: .identity))
            let light = LightDescriptor(kind: spotAngle == nil ? .omni : .spot, intensity: 250,
                attenuationEndDistance: range, spotInnerAngle: 0, spotOuterAngle: 60, falloffModel: model)
            let transform = Matrix4x4(translation: SIMD3(0, 0, distance))
                * Matrix4x4(rotation: Quaternion(angle: spotAngle ?? 0, around: SIMD3(0, 1, 0)))
            commands.setLights([LightInstance(light: light, worldTransform: transform)])
            commands.drawImmediate(mesh, materials: [.lambert(diffuse: SIMD4(repeating: 1))], transform: .identity)
            let sample = Float(pixel(try backend.snapshot(commands), x: 32, y: 32).x) / 255
            // The renderer applies a 2.2 output gamma; compare irradiance in linear space.
            return pow(sample, 2.2)
        }
        let near = try render(distance: 1)
        let far = try render(distance: 2)
        #expect(near > 0.2 && near < 0.3)
        #expect(near / far > 3.7 && near / far < 4.3)
        #expect(try render(distance: 2, range: 1.5) < 0.001)
        #expect(abs(try render(distance: 1, model: .legacy) - render(distance: 2, model: .legacy)) < 0.01)
        #expect(try render(distance: 1, spotAngle: 0) > 0.2)
        #expect(try render(distance: 1, spotAngle: .pi / 2) < 0.001)
    }

    @Test func reciprocalFalloffAttenuatesAndFallsOffAsQuesa() throws {
        let backend = try makeBackend()
        var mesh = quad
        mesh.streams.append(VertexStream(semantic: .normal, vectors: Array(repeating: SIMD3<Float>(0, 0, 1), count: 4)))
        /// The quad's centre lit from `distance` straight above, the spot turned `degrees` from it: 20° to its hot
        /// angle and 30° to its cut-off.
        func render(_ model: LightDescriptor.FalloffModel, distance: Float = 1, degrees: Float? = nil) throws -> Float {
            var commands = RecordedCommandBuffer(target: RenderTargetDescriptor(width: 64, height: 64))
            commands.setCamera(CameraUniforms(viewMatrix: .identity, projectionMatrix: .identity))
            let light = LightDescriptor(kind: degrees == nil ? .omni : .spot, intensity: 250,
                spotInnerAngle: 40, spotOuterAngle: 60, falloffModel: model)
            let transform = Matrix4x4(translation: SIMD3(0, 0, distance))
                * Matrix4x4(rotation: Quaternion(angle: (degrees ?? 0) * .pi / 180, around: SIMD3(0, 1, 0)))
            commands.setLights([LightInstance(light: light, worldTransform: transform)])
            commands.drawImmediate(mesh, materials: [.lambert(diffuse: SIMD4(repeating: 1))], transform: .identity)
            return pow(Float(pixel(try backend.snapshot(commands), x: 32, y: 32).x) / 255, 2.2)
        }
        func ratio(_ a: Float, _ b: Float) -> Float { a / max(b, 1e-6) }
        // 1 ÷ (c + l·d + q·d²).
        let constant = LightDescriptor.FalloffModel.reciprocal(constant: 1, linear: 0, quadratic: 0, spot: .none)
        let linear = LightDescriptor.FalloffModel.reciprocal(constant: 0, linear: 1, quadratic: 0, spot: .none)
        let quadratic = LightDescriptor.FalloffModel.reciprocal(constant: 0, linear: 0, quadratic: 1, spot: .none)
        #expect(abs(ratio(try render(constant, distance: 1), try render(constant, distance: 2)) - 1) < 0.05)
        #expect(abs(ratio(try render(linear, distance: 1), try render(linear, distance: 2)) - 2) < 0.15)
        #expect(abs(ratio(try render(quadratic, distance: 1), try render(quadratic, distance: 2)) - 4) < 0.3)
        // Full strength within the hot angle, none past the cut-off, and between them by the curve. The pixel's centre
        // is half a pixel off the middle, which turns it a little farther from the spot's axis.
        let toPixel = SIMD3<Float>(1.0 / 64, 1.0 / 64, -1).normalized
        let axis = SIMD3<Float>(-sin(25 * Float.pi / 180), 0, -cos(25 * Float.pi / 180))
        let x = (acos(toPixel.dot(axis)) * 180 / .pi - 20) / 10
        let expected: [(LightDescriptor.SpotFalloff, Float)] = [
            (.none, 1), (.linear, 1 - x), (.exponential, (pow(10, 1 - x) - 1) / 9), (.cosine, cos(x * .pi / 2)),
            (.smoothCubic, 1 - x * x * (3 - 2 * x)),
        ]
        for (curve, value) in expected {
            let model = LightDescriptor.FalloffModel.reciprocal(constant: 1, linear: 0, quadratic: 0, spot: curve)
            let full = try render(model, degrees: 0)
            #expect(abs(ratio(try render(model, degrees: 10), full) - 1) < 0.05, "\(curve)")
            let between = ratio(try render(model, degrees: 25), full)
            #expect(abs(between - value) < 0.03, "\(curve) \(between) \(value)")
            #expect(try render(model, degrees: 35) < 0.001, "\(curve)")
        }
    }

}

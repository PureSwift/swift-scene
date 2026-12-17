import Foundation
#if canImport(Metal)
import CoreMedia
import Metal
#endif
import SceneCore
import SceneGL
@_spi(SceneRealityEngine) @testable import SceneReality
@testable import SceneRealityPhysics
import SceneSDL
import SDL3Swift
import Testing

/// Whether there's a display to draw with.
@MainActor private func hasVideo() throws -> Bool {
    do {
        try SDL.initialize(subSystems: [.video])
        return true
    } catch {
        if ProcessInfo.processInfo.environment["SCENE_REQUIRE_RENDER_TESTS"] == "1" { throw error }
        return false
    }
}

/// What a view does besides drawing: points to places and back, the pointer, clocks and changes shown gradually.
@MainActor
@Suite struct ViewFeatureTests {

    let view = ARView(frame: CGRect(x: 0, y: 0, width: 200, height: 100), backend: HeadlessRenderBackend())
    let anchor = AnchorEntity(world: .zero)

    init() {
        let camera = PerspectiveCamera()
        camera.position = SIMD3(0, 0, 5)
        anchor.addChild(camera)
        view.scene.addAnchor(anchor)
    }

    /// A point as Apple's framework has it on a Mac, where y runs up, as one of this platform's.
    private func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: ARView.pointsGoUp ? y : 100 - y) }

    @Test func projectsAsRealityKit() throws {
        // Figures from Apple's framework, on a Mac.
        for (place, x, y) in [(SIMD3<Float>(0, 0, 0), 100.0, 50.0), (SIMD3(0, 1, 0), 100, 67.3205), (SIMD3(1, 0, 0), 117.3205, 50),
                              (SIMD3(0, 1, 9), 100, 28.3494)] {
            let seen = try #require(view.project(place)), expected = point(x, y)
            #expect(abs(seen.x - expected.x) < 0.01 && abs(seen.y - expected.y) < 0.01, "\(place): \(seen)")
        }
        let near = try #require(view.unproject(point(150, 50), viewport: CGRect(x: 0, y: 0, width: 200, height: 100)))
        #expect((near - SIMD3(0.0057735, 0, -0.01)).length < 1e-5)
        let facing = Matrix4x4(rotation: Quaternion(angle: .pi / 2, around: SIMD3(1, 0, 0)))
        #expect(view.unproject(point(100, 50), ontoPlane: .identity) == nil)
        #expect((try #require(view.unproject(point(150, 50), ontoPlane: facing)) - SIMD3(2.8866851, 0, 0)).length < 1e-3)
        #expect(view.unproject(point(150, 50), ontoPlane: facing, relativeToCamera: true) == nil)
        let ahead = Matrix4x4(translation: SIMD3(0, 0, -2)) * facing
        #expect((try #require(view.unproject(point(100, 90), ontoPlane: ahead, relativeToCamera: true)) - SIMD3(0, 0.9237, 3)).length < 1e-3)
        #expect((try #require(view.unproject(point(100, 90), ontoPlane: ahead)) - SIMD3(0, 3.23309, -2)).length < 1e-3)
    }

    @Test func pixelCastsMeetTheDrawnSurface() async throws {
        let box = ModelEntity(mesh: .generateBox(size: 1))
        box.position = SIMD3(0.25, 0, 0)
        box.scale = SIMD3(2, 1, 1)
        anchor.addChild(box)
        let hit = try #require(try await view.scene.pixelCast(origin: SIMD3(1, 0.2, 5), direction: SIMD3(0, 0, -3)))
        #expect(hit.entity === box && (hit.position - SIMD3(1, 0.2, 0.5)).length < 1e-5 && (hit.normal - SIMD3(0, 0, 1)).length < 1e-5)
        let corners = try #require(hit.barycentric)
        #expect(abs(corners.x + corners.y + corners.z - 1) < 1e-5)
        #expect(try await view.scene.pixelCast(origin: SIMD3(1, 0.2, 5), direction: SIMD3(0, 0, -1), length: 4) == nil)
        #expect(try await view.scene.pixelCast(from: SIMD3(1, 0.2, 5), to: SIMD3(1, 0.2, 0))?.entity === box)
        box.isEnabled = false
        #expect(try await view.scene.pixelCast(from: SIMD3(1, 0.2, 5), to: SIMD3(1, 0.2, 0)) == nil)
    }

    @Test func hoveringLightsWhatsUnderThePointer() throws {
        let box = ModelEntity(mesh: .generateBox(size: 1), materials: [UnlitMaterial(color: .black)])
        box.generateCollisionShapes(recursive: false)
        box.components.set(HoverEffectComponent(.highlight(.init(color: .red, strength: 2))))
        anchor.addChild(box)
        func light() -> Float? {
            let encoder = view.encoder
            return encoder.draws(camera: encoder.cameraUniforms(aspectRatio: 2), height: 100).lazy.compactMap { draw -> Float? in
                if case .float(let strength)? = draw.call.material.shaderUniforms["hover_strength"] { return strength }
                return nil
            }.first
        }
        view.scene.update(deltaTime: 0.01)
        view.pointerMoved(to: point(100, 50))
        view.scene.update(deltaTime: 0.1)
        #expect(light() == nil, "it needs an input target")
        box.components.set(InputTargetComponent())
        view.scene.update(deltaTime: 0.1)
        #expect(abs(try #require(light()) - 0.25) < 1e-5, "half way in, after half its fifth of a second")
        view.scene.update(deltaTime: 1)
        #expect(light() == 0.5)
        view.pointerMoved(to: point(2, 2))
        view.scene.update(deltaTime: 0.05)
        #expect(abs(try #require(light()) - 0.25) < 1e-5, "it goes twice as fast")
        view.scene.update(deltaTime: 0.1)
        #expect(light() == nil)
    }

    @Test func hoverGroupsShowTogether() {
        let group = HoverEffectComponent.GroupID(), boxes = [Float(0), 2, 4].map { x in
            let box = ModelEntity(mesh: .generateBox(size: 1))
            box.position.x = x
            box.generateCollisionShapes(recursive: false)
            box.components.set([InputTargetComponent(), HoverEffectComponent(x < 3 ? .spotlight(.default, groupID: group) : .spotlight(.default))])
            anchor.addChild(box)
            return box
        }
        view.scene.update(deltaTime: 0.01)
        view.pointerMoved(to: point(100, 50))
        view.scene.update(deltaTime: 1)
        #expect(boxes.map { view.scene.hoverLight(of: $0) != nil } == [true, true, false])
    }

    @Test func changesShowGradually() {
        let entity = Entity()
        entity.components.set(OpacityComponent(opacity: 1))
        anchor.addChild(entity)
        let first = ImplicitChanges {
            entity.position = SIMD3(4, 0, 0)
            entity.position = SIMD3(8, 0, 0)
            entity.components.set(OpacityComponent(opacity: 0))
        }
        #expect(entity.position == .zero && entity.components[OpacityComponent.self]?.opacity == 1)
        first.show(0.25)
        #expect(entity.position.x == 2 && entity.components[OpacityComponent.self]?.opacity == 0.75)
        // Springs go past.
        first.show(1.25)
        #expect(entity.position.x == 10 && entity.components[OpacityComponent.self]?.opacity == 0)
        first.show(0.25)
        // Another takes the place over from where it's come to, and leaves the rest.
        let second = ImplicitChanges { entity.position = .zero }
        first.show(0.5)
        #expect(entity.position.x == 2 && entity.components[OpacityComponent.self]?.opacity == 0.5)
        second.show(0.5)
        #expect(entity.position.x == 1)
        first.finish()
        second.finish()
        #expect(entity.position == .zero && entity.components[OpacityComponent.self]?.opacity == 0)
    }

    @Test func reverberationAndGravityFollowTheView() {
        view.environment.reverb = .preset(.cathedral)
        #expect(view.scene.viewReverb?.decay?.seconds == 5)
        view.environment.reverb = .automatic
        #expect(view.scene.viewReverb == nil)
        // Gravity along another entity's axes.
        let origin = Entity()
        origin.orientation = Quaternion(angle: .pi / 2, around: SIMD3(0, 0, 1))
        anchor.addChild(origin)
        view.physicsOrigin = origin
        let ball = ModelEntity(mesh: .generateSphere(radius: 0.1), materials: [], collisionShape: .generateSphere(radius: 0.1), mass: 1)
        anchor.addChild(ball)
        for _ in 0..<30 { view.scene.update(deltaTime: 1 / 60) }
        #expect(ball.position.x > 0.5 && abs(ball.position.y) < 0.01)
    }

    #if canImport(CoreMedia)
    @Test func animationsPlayByTheirClocks() throws {
        var timebase: CMTimebase?
        CMTimebaseCreateWithSourceClock(allocator: nil, sourceClock: CMClockGetHostTimeClock(), timebaseOut: &timebase)
        let clock = try #require(timebase)
        let entity = Entity(), other = Entity()
        anchor.addChild(entity)
        anchor.addChild(other)
        let move = try AnimationResource.generate(with: FromToByAnimation<Transform>(
            from: .identity, to: Transform(translation: SIMD3(10, 0, 0)), duration: 10, timing: .linear, bindTarget: .transform))
        let controller = entity.playAnimation(move, clock: clock), plain = other.playAnimation(move)
        #expect(controller.clock === clock && plain.clock === view.scene.timebase)
        view.scene.update(deltaTime: 0)
        view.scene.update(deltaTime: 2)
        #expect(abs(other.position.x - 2) < 1e-4 && entity.position.x == 0)
        CMTimebaseSetTime(clock, time: CMTime(value: 5, timescale: 1))
        view.scene.update(deltaTime: 1)
        #expect(abs(other.position.x - 3) < 1e-4 && abs(entity.position.x - 5) < 1e-4)
        #expect(abs(CMTimebaseGetTime(view.scene.timebase).seconds - 3) < 1e-6)
        let below = Entity()
        other.addChild(below)
        other.defaultAnimationClock = clock
        #expect(below.defaultAnimationClock === clock)
    }
    #endif

    #if canImport(Metal)
    private func texture(_ format: MTLPixelFormat, _ size: Int = 64) throws -> any MTLTexture {
        let metal = try #require(MetalFrames.shared)
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format, width: size, height: size, mipmapped: false)
        descriptor.usage = [.renderTarget, .shaderRead]
        descriptor.storageMode = .shared
        let texture = try #require(metal.device.makeTexture(descriptor: descriptor)), commands = try #require(metal.queue.makeCommandBuffer())
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = texture
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 1, green: 0, blue: 1, alpha: 1)
        try #require(commands.makeRenderCommandEncoder(descriptor: pass)).endEncoding()
        commands.commit()
        return texture
    }

    private func pixel(_ texture: any MTLTexture, _ x: Int, _ y: Int) -> [Int] {
        var bytes = [UInt8](repeating: 0, count: 4)
        texture.getBytes(&bytes, bytesPerRow: texture.width * 4, from: MTLRegionMake2D(x, y, 1, 1), mipmapLevel: 0)
        return bytes.map(Int.init)
    }

    private func isClose(_ pixel: [Int], _ wanted: [Int]) -> Bool { zip(pixel, wanted).allSatisfy { abs($0 - $1) <= 2 } }

    @Test(.enabled { try await hasVideo() && MTLCreateSystemDefaultDevice() != nil })
    func rendersIntoMetalTextures() async throws {
        let renderer = try RealityRenderer()
        let camera = PerspectiveCamera()
        camera.position = SIMD3(0, 0, 2)
        renderer.entities.append(camera)
        renderer.entities.append(ModelEntity(mesh: .generatePlane(width: 1, height: 1), materials: [UnlitMaterial(color: .red)]))
        #expect(renderer.entities.count == 2)
        func render(_ texture: any MTLTexture, _ viewport: RealityRenderer.CameraOutput.RelativeViewport? = nil) async throws {
            var descriptor = RealityRenderer.CameraOutput.Descriptor.singleProjection(colorTexture: texture)
            if let viewport { descriptor.viewports = [viewport] }
            let output = try RealityRenderer.CameraOutput(descriptor)
            await withCheckedContinuation { continuation in
                do { try renderer.updateAndRender(deltaTime: 0.1, cameraOutput: output, onComplete: { _ in continuation.resume() }) } catch {
                    Issue.record("\(error)")
                    continuation.resume()
                }
            }
        }
        let plain = try texture(.rgba8Unorm)
        try renderer.updateAndRender(deltaTime: 0, cameraOutput: .init(.singleProjection(colorTexture: plain)), onComplete: { _ in Issue.record("there's no camera") })
        renderer.activeCamera = camera
        try await render(plain)
        // sRGB's red in Display P3 with its tone mapped there, as RealityKit was measured to draw it.
        let mapped = Int((ToneMappingComponent().curve.pieces.apply(1) * 255).rounded())
        #expect(mapped == 170 && isClose(pixel(plain, 32, 32), [146, 4, 2, 255]), "\(pixel(plain, 32, 32))")
        renderer.cameraSettings.isToneMappingEnabled = false
        try await render(plain)
        #expect(isClose(pixel(plain, 32, 32), [210, 8, 4, 255]) && pixel(plain, 2, 2) == [255, 0, 255, 255], "what was there shows")
        renderer.cameraSettings.colorBackground = .color(CGColor(srgbRed: 0, green: 0.5, blue: 0, alpha: 1))
        try await render(plain)
        #expect(isClose(pixel(plain, 2, 2), [10, 53, 4, 255]), "linear: \(pixel(plain, 2, 2))")
        let encoded = try texture(.rgba8Unorm_srgb)
        try await render(encoded, .init(originX: 0.5, originY: 0, width: 0.5, height: 0.5))
        #expect(isClose(pixel(encoded, 62, 2), [56, 126, 32, 255]) && isClose(pixel(encoded, 48, 16), [234, 51, 35, 255]), "\(pixel(encoded, 62, 2))")
        // A texture with room for it keeps light brighter than shows.
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba32Float, width: 64, height: 64, mipmapped: false)
        (descriptor.usage, descriptor.storageMode) = ([.renderTarget], .shared)
        let wide = try #require(MTLCreateSystemDefaultDevice()?.makeTexture(descriptor: descriptor))
        renderer.entities.append(glowing(4))
        func middle() async throws -> SIMD4<Float> {
            try await render(wide)
            var color = SIMD4<Float>()
            withUnsafeMutableBytes(of: &color) { wide.getBytes($0.baseAddress!, bytesPerRow: 64 * 16, from: MTLRegionMake2D(32, 32, 1, 1), mipmapLevel: 0) }
            return color
        }
        #expect(abs(try await middle().x - 4) < 0.02)
        renderer.cameraSettings.isToneMappingEnabled = true
        #expect(abs(try await middle().x - 1.162) < 0.01)
        #expect(pixel(encoded, 10, 10) == [255, 0, 255, 255])
        #expect(throws: (any Error).self) { try RealityRenderer.CameraOutput(.init(colorTextures: [], viewports: [])) }
    }

    @Test(.enabled { try await hasVideo() && MTLCreateSystemDefaultDevice() != nil })
    func metalPostProcessing() throws {
        let view = ARView(frame: CGRect(x: 0, y: 0, width: 32, height: 32), backend: try SDLOffscreenRenderBackend(profile: .core))
        view.mapsTones = false
        view.environment.background = .color(.blue)
        let anchor = AnchorEntity(world: .zero)
        anchor.addChild(ModelEntity(mesh: .generatePlane(width: 1, height: 1), materials: [UnlitMaterial(color: .red)]))
        view.scene.addAnchor(anchor)
        var prepared = 0, depths: [Float] = [], expected: Float = 0
        view.renderCallbacks.prepareWithDevice = { _ in prepared += 1 }
        view.renderCallbacks.postProcess = { context in
            let device = context.device
            let depth = device.makeBuffer(length: 32 * 32 * 4, options: .storageModeShared)!
            let blit = context.commandBuffer.makeBlitCommandEncoder()!
            let whole = MTLSize(width: 32, height: 32, depth: 1), corner = MTLOrigin(x: 0, y: 0, z: 0)
            blit.copy(from: context.sourceDepthTexture, sourceSlice: 0, sourceLevel: 0, sourceOrigin: corner, sourceSize: whole, to: depth,
                      destinationOffset: 0, destinationBytesPerRow: 128, destinationBytesPerImage: 4096)
            // The frame moved down by half.
            blit.copy(from: context.sourceColorTexture, sourceSlice: 0, sourceLevel: 0, sourceOrigin: corner,
                      sourceSize: MTLSize(width: 32, height: 16, depth: 1), to: context.targetColorTexture, destinationSlice: 0,
                      destinationLevel: 0, destinationOrigin: MTLOrigin(x: 0, y: 16, z: 0))
            blit.endEncoding()
            let clip = context.projection * SIMD4<Float>(0, 0, -2, 1)
            expected = clip.z / clip.w
            context.commandBuffer.addCompletedHandler { _ in
                let values = depth.contents().assumingMemoryBound(to: Float.self)
                depths = [values[16 * 32 + 16], values[0]]
            }
        }
        let frame = try #require(view.renderFrame(atTime: 0))
        func color(_ x: Int, _ y: Int) -> [UInt8] { Array(frame.pixels[(y * 32 + x) * 4 ..< (y * 32 + x) * 4 + 3]) }
        #expect(color(16, 30) == [255, 0, 0] && color(16, 17) == [0, 0, 255])
        #expect(prepared == 1 && depths.count == 2)
        #expect(depths.last == 0 && abs((depths.first ?? -1) - expected) < 1e-4, "\(depths) \(expected)")
        _ = view.renderFrame(atTime: 1)
        #expect(prepared == 1)
    }

    @Test(.enabled { try await hasVideo() && MTLCreateSystemDefaultDevice() != nil })
    func surfacesAreExtractedToTheAtlas() async throws {
        var place = LightmapResource.AtlasReference()
        place.uvScale = SIMD2(0.5, 0.5)
        let bake = try LightmapResource.MeshPartLightmapDescriptor(bakeDescriptor: .ambientOcclusion(.init(sourceAtlasReference: place)))
        let atlas = try TextureResource(image: ImageBuffer(width: 1, height: 1, format: .rgba8, pixels: [255, 255, 255, 255]), options: .init(semantic: .raw))
        let lightmap = try LightmapResource(atlasTextures: [atlas], perEntityData: [.init(perPartData: [bake])])
        let plane = ModelEntity(mesh: .generatePlane(width: 2, height: 2), materials: [SimpleMaterial(color: .green, isMetallic: false)])
        #expect(throws: (any Error).self) { try LightmapComponent.SurfaceExtractor(lightmapRootEntity: plane) }
        plane.components.set(LightmapComponent(resource: lightmap))
        let lamp = PointLight()
        lamp.light.intensity = 5_000
        // By one edge, so that side's the brighter.
        lamp.position = SIMD3(1, 0, 0.5)
        anchor.addChild(plane)
        anchor.addChild(lamp)
        let extractor = try LightmapComponent.SurfaceExtractor(lightmapRootEntity: plane)
        func extract(_ mode: LightmapComponent.SurfaceExtractor.ExtractionMode, slice: Int = 0) async throws -> any MTLTexture {
            let target = try texture(.rgba8Unorm_srgb), output = try RealityRenderer.CameraOutput(.singleProjection(colorTexture: target))
            await withCheckedContinuation { continuation in
                do {
                    try extractor.extractSurfacesForAtlasSlice(mode: mode, atlasTextureIndex: 0, textureSliceIndex: slice, cameraOutput: output,
                                                               cameraTransform: Transform(translation: SIMD3(0, 0, 2)), onComplete: { continuation.resume() })
                } catch {
                    Issue.record("\(error)")
                    continuation.resume()
                }
            }
            return target
        }
        let color = try await extract(.baseColor)
        // The atlas's coordinates run up, so its first quarter's at the bottom left.
        #expect(isClose(pixel(color, 16, 48), [117, 251, 76, 255]), "\(pixel(color, 16, 48))")
        #expect(pixel(color, 16, 16) == [255, 0, 255, 255] && pixel(color, 48, 48) == [255, 0, 255, 255])
        let lit = try await extract(.finalShadedColor)
        let far = pixel(lit, 2, 48)[1], near = pixel(lit, 30, 48)[1]
        #expect(near > far + 30, "\(near) \(far)")
        #expect(pixel(try await extract(.baseColor, slice: 1), 16, 48) == [255, 0, 255, 255])
    }
    #endif
}

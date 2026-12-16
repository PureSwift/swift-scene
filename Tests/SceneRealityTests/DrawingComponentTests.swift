import Foundation
import Testing
@testable import SceneReality
import SceneCore
import SceneSDL

@Suite("Components that change drawing")
@MainActor
struct DrawingComponentTests {

    /// A view of a camera at a place, with entities below an anchor.
    func view(from eye: SIMD3<Float>, at target: SIMD3<Float> = .zero, size: Double = 100,
              _ entities: Entity...) -> (ARView, HeadlessRenderBackend) {
        let backend = HeadlessRenderBackend()
        let view = ARView(frame: CGRect(x: 0, y: 0, width: size, height: size), backend: backend)
        let anchor = AnchorEntity(), camera = PerspectiveCamera()
        camera.look(at: target, from: eye, relativeTo: nil)
        anchor.addChild(camera)
        for entity in entities { anchor.addChild(entity) }
        view.scene.addAnchor(anchor)
        return (view, backend)
    }

    func ball(_ name: String = "", opacity: Float? = nil) -> ModelEntity {
        var material = UnlitMaterial(color: .red)
        if let opacity { material.blending = .transparent(opacity: .init(scale: opacity)) }
        let entity = ModelEntity(mesh: .generateSphere(radius: 0.5), materials: [material])
        entity.name = name
        return entity
    }

    func draws(_ view: ARView, _ backend: HeadlessRenderBackend) throws -> [DrawCall] {
        view.renderFrame(atTime: 0)
        return try #require(backend.lastFrame).drawCalls
    }

    @Test("A billboard faces the camera with the world's up, as RealityKit turns it")
    func billboard() throws {
        let entity = ball(), child = ball()
        child.position.y = 2
        entity.position = SIMD3(0.5, 1, 0)
        entity.orientation = Quaternion(angle: 0.7, around: SIMD3(1, 2, 0.5).normalized)
        entity.scale = SIMD3(repeating: 2)
        entity.components.set(BillboardComponent())
        entity.addChild(child)
        let (view, backend) = view(from: SIMD3(2, 3, 5), entity)
        let calls = try draws(view, backend)
        let world = calls[0].worldTransform
        let toward = (SIMD3<Float>(2, 3, 5) - SIMD3(0.5, 1, 0)).normalized
        #expect(close(world.transformDirection(SIMD3(0, 0, 1)), toward * 2, 1e-3))
        #expect(abs(world.transformDirection(SIMD3(1, 0, 0)).y) < 1e-3, "its right stays level")
        #expect(close(world.translation, SIMD3(0.5, 1, 0), 1e-3))
        let above = world.transformPoint(SIMD3(0, 2, 0))
        #expect(close(calls[1].worldTransform.translation, above, 1e-3), "what's below it turns with it")
        #expect(abs(entity.orientation.real - cos(0.35)) < 1e-4, "its own transform stays")
    }

    @Test("Half a billboard's turn is halfway")
    func halfBillboard() throws {
        let entity = ball()
        var billboard = BillboardComponent()
        billboard.blendFactor = 0.5
        entity.components.set(billboard)
        let (view, backend) = view(from: SIMD3(5, 0, 0), entity)
        let z = try draws(view, backend)[0].worldTransform.transformDirection(SIMD3(0, 0, 1))
        #expect(close(z, SIMD3(0.5.squareRoot(), 0, 0.5.squareRoot()).asFloat, 1e-3))
    }

    @Test("Levels of detail switch at distances from the camera, and none is drawn past the last",
          arguments: [(1.5, "near"), (2.5, "middle"), (3.5, "far"), (5, nil)] as [(Float, String?)])
    func distanceLevels(distance: Float, shown: String?) throws {
        let entity = Entity(), levels = ["near", "middle", "far"].map { ball($0) }
        levels.enumerated().forEach { $1.scale = SIMD3(repeating: Float($0 + 1)) }
        LevelOfDetailComponent.addByCameraDistance(to: entity, levels: zip(levels, [2, 3, 4]).map { ([$0], $1) })
        let (view, backend) = view(from: SIMD3(0, 0, distance), entity)
        let scales = try draws(view, backend).map { $0.worldTransform.columns.0.x }
        #expect(scales == levels.filter { $0.name == shown }.map(\.scale.x))
    }

    // Where RealityKit switches a sphere of radius 0.5 m, seen with a 60° field of view in a square view.
    @Test("Levels of detail switch at RealityKit's shares of the view",
          arguments: [(0.1, 4.291), (0.02, 9.4388)] as [(Float, Float)])
    func areaLevels(share: Float, distance: Float) throws {
        for (offset, count) in [(Float(-0.02), 1), (0.02, 0)] {
            let entity = Entity()
            let sphere = ModelEntity(mesh: .generateSphere(radius: 0.5), materials: [UnlitMaterial(color: .red)])
            LevelOfDetailComponent.addByScreenArea(to: entity, levels: [([sphere], share)])
            let (view, backend) = view(from: SIMD3(0, 0, distance + offset), entity)
            #expect(try draws(view, backend).count == count)
        }
    }

    @Test("A fixed level is drawn wherever the camera is; mismatched thresholds draw them all")
    func fixedLevels() throws {
        let levels = [ball(), ball(), ball()]
        levels.enumerated().forEach { $1.scale = SIMD3(repeating: Float($0 + 1)) }
        let entity = Entity()
        levels.forEach { entity.addChild($0) }
        var component = LevelOfDetailComponent(levels: levels.map { [$0] }, switchingAt: .cameraDistance([2, 3, 4]))
        let (view, backend) = view(from: SIMD3(0, 0, 50), entity)
        for (selection, scale) in [(1, 2), (2, 3), (9, 1)] as [(Int, Float)] {
            component.levelSelection = .fixed(selection)
            entity.components.set(component)
            #expect(try draws(view, backend).map { $0.worldTransform.columns.0.x } == [scale])
        }
        component.levelSelection = .automatic
        component.strategy = .cameraDistance([2, 3])
        entity.components.set(component)
        #expect(try draws(view, backend).count == 3)
    }

    @Test("Lights light the layers they share with an entity, which those below it inherit")
    func layers() throws {
        let red = RenderLayer("red"), blue = RenderLayer("blue")
        let light = PointLight(), holder = Entity(), inherits = ball(), own = ball(), plain = ball()
        light.light.layers = [red]
        light.position.y = 3
        holder.components.set(RenderLayerComponent(layer: red))
        own.components.set(RenderLayerComponent(blue))
        for (index, entity) in [inherits, own, plain].enumerated() { entity.scale = SIMD3(repeating: Float(index + 1)) }
        holder.addChild(inherits)
        holder.addChild(own)
        let (view, backend) = view(from: SIMD3(0, 0, 9), light, holder, plain)
        view.renderFrame(atTime: 0)
        var lit: [Float: Bool] = [:], lights: [LightInstance] = []
        for command in try #require(backend.lastFrame).commands {
            if case .setLights(let set) = command { lights = set }
            if case .draw(let call) = command { lit[call.worldTransform.columns.0.x] = lights.contains { $0.light.kind == .omni } }
        }
        #expect(lit == [1: true, 2: false, 3: false])
    }

    @Test("A sort group's models are drawn in their order, its depth before or after")
    func sortGroups() throws {
        for (pass, expected) in [(nil, 2), (.prePass, 4), (.postPass, 4)] as [(ModelSortGroup.DepthPass?, Int)] {
            let group = ModelSortGroup(depthPass: pass), near = ball(opacity: 0.5), far = ball(opacity: 0.5)
            near.position.z = 1
            near.components.set(ModelSortGroupComponent(group: group, order: 0))
            far.components.set(ModelSortGroupComponent(group: group, order: 1))
            let (view, backend) = view(from: SIMD3(0, 0, 5), near, far)
            let calls = try draws(view, backend)
            #expect(calls.count == expected)
            let colors = calls.filter(\.material.writesToColorBuffer)
            #expect(colors.map(\.worldTransform.translation.z) == [1, 0])
            #expect(colors.allSatisfy { $0.material.writesToDepthBuffer == (pass != .postPass) })
            if pass == .prePass { #expect(calls.prefix(2).allSatisfy { !$0.material.writesToColorBuffer }) }
            if pass == .postPass { #expect(calls.suffix(2).allSatisfy { !$0.material.writesToColorBuffer }) }
        }
        #expect(ModelSortGroup() != ModelSortGroup())
    }

    @Test("An orthographic camera sees the same size at any distance, and an own projection is used as it is")
    func cameras() throws {
        let entity = ball(), camera = Entity()
        var lens = OrthographicCameraComponent()
        lens.scale = 3
        camera.components.set(lens)
        camera.position.z = 5
        let backend = HeadlessRenderBackend()
        let view = ARView(frame: CGRect(x: 0, y: 0, width: 200, height: 100), backend: backend)
        let anchor = AnchorEntity()
        anchor.addChild(camera)
        anchor.addChild(entity)
        view.scene.addAnchor(anchor)
        func uniforms() throws -> CameraUniforms {
            view.renderFrame(atTime: 0)
            guard case .setCamera(let uniforms)? = backend.lastFrame?.commands.first else { throw RealityKitError.unsupported("") }
            return uniforms
        }
        var seen = try uniforms()
        #expect(seen.eye.w == 0)
        for z in [0, -4] as [Float] {
            let clip = seen.viewProjectionMatrix * SIMD4(6, 3, z, 1)
            #expect(close(clip.x, 1) && close(clip.y, 1) && clip.w == 1)
        }
        lens.scaleDirection = .horizontal
        camera.components.set(lens)
        seen = try uniforms()
        let clip = seen.viewProjectionMatrix * SIMD4(3, 1.5, 0, 1)
        #expect(close(clip.x, 1) && close(clip.y, 1))
        let own = CameraDescriptor(fieldOfView: 30).projectionMatrix(aspectRatio: 3)
        camera.components.set(ProjectiveTransformCameraComponent(projectionMatrix: own))
        #expect(try uniforms().projectionMatrix == own)
    }

    @Test("A debug view draws one part of a material, unlit")
    func debugOptions() throws {
        let entity = ModelEntity(mesh: .generateBox(size: 1),
                                 materials: [SimpleMaterial(color: .red, roughness: 0.25, isMetallic: true)])
        let (view, backend) = view(from: SIMD3(0, 0, 5), entity)
        entity.components.set(ModelDebugOptionsComponent(visualizationMode: .roughness))
        let material = try draws(view, backend)[0].material
        #expect(material.lightingModel == .unlit && material.diffuse.color == SIMD4(0.25, 0.25, 0.25, 1))
        entity.components.set(ModelDebugOptionsComponent(visualizationMode: .none))
        #expect(try draws(view, backend)[0].material.lightingModel == .physicallyBased)
    }

    @Test("An entity can take less of the environment's light, and a world of its own isn't drawn")
    func environment() throws {
        let image = ImageBuffer(width: 2, height: 1, format: .rgba8, pixels: [UInt8](repeating: 255, count: 8))
        let probe = Entity(), dim = ball(), none = ball(), world = Entity()
        let resource = try EnvironmentResource(equirectangular: image)
        probe.components.set(VirtualEnvironmentProbeComponent(source: .single(.init(environment: resource, intensityExponent: 1))))
        dim.components.set(EnvironmentLightingConfigurationComponent(environmentLightingWeight: 0.5))
        none.components.set(EnvironmentLightingConfigurationComponent(environmentLightingWeight: 0))
        none.scale = SIMD3(repeating: 2)
        world.components.set(WorldComponent())
        world.addChild(ball())
        let (view, backend) = view(from: SIMD3(0, 0, 9), probe, dim, none, world)
        view.renderFrame(atTime: 0)
        var lighting: EnvironmentLighting?, found: [Float: Float] = [:]
        for command in try #require(backend.lastFrame).commands {
            if case .setEnvironment(let set) = command { lighting = set }
            if case .draw(let call) = command { found[call.worldTransform.columns.0.x] = lighting?.intensity ?? 0 }
        }
        #expect(found == [1: 1, 2: 0])
    }

    @Test("A view tells entities how finely they're seen")
    func adaptiveResolution() throws {
        let entity = ball()
        entity.components.set(AdaptiveResolutionComponent())
        let (view, backend) = view(from: SIMD3(0, 0, 5), entity)
        _ = try draws(view, backend)
        // 100 pixels over the 2 × 5 m × tan 30° seen at that distance.
        #expect(close(entity.components[AdaptiveResolutionComponent.self]?.pixelsPerMeter ?? 0, 17.3205, 1e-3))
    }

    @Test("Materials set depth, edges, blending and where textures come from")
    func materialDrawing() throws {
        var program = PhysicallyBasedMaterial.Program.Descriptor()
        program.blendMode = .add
        let image = ImageBuffer(width: 1, height: 1, format: .rgba8, pixels: [255, 255, 255, 255])
        var texture = MaterialParameters.Texture(try .generate(from: image, options: .init(semantic: .color)))
        texture.uvIndex = 1
        var material = PhysicallyBasedMaterial(program: .init(program))
        material.baseColor.texture = texture
        material.textureCoordinateTransform = .init(offset: SIMD2(0.5, 0), scale: SIMD2(2, 3))
        material.readsDepth = false
        material.writesDepth = false
        material.triangleFillMode = .lines
        material.faceCulling = .front
        let made = material.descriptor
        #expect(!made.readsFromDepthBuffer && !made.writesToDepthBuffer && made.isWireframe)
        #expect(made.blendMode == .add && made.cullMode == .front)
        #expect(made.diffuse.mappingChannel == 1 && made.diffuse.sampler.wrapS == .repeat && made.diffuse.sampler.mipFilter == .linear)
        // Laid out by the mesh's second coordinates, so placed by the transform for those.
        #expect(made.diffuse.contentsTransform * SIMD4(1, 1, 0, 1) == SIMD4(1, 1, 0, 1))
        material.secondaryTextureCoordinateTransform = material.textureCoordinateTransform
        #expect(material.descriptor.diffuse.contentsTransform * SIMD4(1, 1, 0, 1) == SIMD4(2.5, 3, 0, 1))
    }

    @Test("Looking along +z faces the target the other way round")
    func forward() {
        let entity = Entity()
        entity.look(at: SIMD3(3, 0, 0), from: .zero, relativeTo: nil, forward: .positiveZ)
        #expect(close(entity.convert(direction: SIMD3(0, 0, 1), to: nil), SIMD3(1, 0, 0)))
        #expect(close(entity.convert(direction: SIMD3(0, 1, 0), to: nil), SIMD3(0, 1, 0)))
    }
}

private extension SIMD3<Double> {
    var asFloat: SIMD3<Float> { SIMD3<Float>(self) }
}

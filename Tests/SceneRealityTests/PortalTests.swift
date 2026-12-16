import Foundation
import Testing
@testable import SceneReality
import SceneCore
import SceneSDL
import SDL3Swift

@Suite("Portals")
@MainActor
struct PortalTests {

    // As RealityKit's portals answer.
    @Test("Clipping planes face the other way from clipping modes' planes, and made portals are as RealityKit's")
    func properties() throws {
        let world = Entity()
        var portal = PortalComponent(target: world)
        #expect(portal.clippingMode == .disabled && portal.crossingMode == .disabled && portal.clippingPlane == nil)
        portal.clippingPlane = .init(position: [0, 0, 1], normal: [0, 0, 2])
        #expect(portal.clippingMode == .plane(.init(position: [0, 0, 1], normal: [0, 0, -2])))
        #expect(portal.clippingPlane == .init(position: [0, 0, 1], normal: [0, 0, 2]))
        portal.clippingMode = .volume(.init(extents: [1, 2, 3]))
        #expect(portal.clippingPlane == nil)
        #expect(PortalComponent(target: world, plane: .positiveZ, options: [.allowCrossing]).crossingMode == .plane(.positiveZ))

        let made = PortalComponent.makePortal(surfaceStyle: .init(width: 2, height: 1), boundaryStyle: .enclosingBox(depth: 2),
                                              boundaryMode: .clippingOnly)
        let component = try #require(made.portalEntity.components[PortalComponent.self])
        #expect(component.clippingMode == .volume(.init(extents: [2, 1, 2])) && component.crossingMode == .disabled)
        #expect(component.targetEntity === made.worldEntity && made.worldEntity.hasComponent(WorldComponent.self))
        let model = try #require(made.portalEntity.components[ModelComponent.self])
        #expect(model.mesh.bounds == BoundingBox(min: [-1, -0.5, 0], max: [1, 0.5, 0]) && model.materials.first is PortalMaterial)
    }

    @Test("Clip volumes follow what they're placed by")
    func volumes() {
        let place = Transform(scale: [2, 1, 1], rotation: .init(angle: .pi / 2, around: [0, 1, 0]), translation: [0, 0, 5]).matrix
        // A box a metre wide each way: turned, two metres along z.
        let box = ClipVolume(planes: ClipVolume.planes(around: BoundingBox(min: [-0.5, -0.5, -0.5], max: [0.5, 0.5, 0.5]), placed: place))
        #expect(box.contains([0, 0, 5.9]) && !box.contains([0, 0, 6.1]) && !box.contains([0.6, 0, 5]))
        let outside = ClipVolume(cutOut: box.planes)
        #expect(!outside.contains([0, 0, 5.9]) && outside.contains([0, 0, 6.1]))
    }

    @Test("Each world's lights are its own, and a world showing itself ends")
    func worlds() throws {
        let backend = HeadlessRenderBackend()
        let view = ARView(frame: CGRect(x: 0, y: 0, width: 64, height: 64), backend: backend)
        let anchor = AnchorEntity(), outer = PointLight(), inner = SpotLight()
        let made = PortalComponent.makePortal(surfaceStyle: .init(width: 1, height: 1))
        anchor.addChild(made.portalEntity)
        anchor.addChild(made.worldEntity)
        anchor.addChild(outer)
        made.worldEntity.addChild(inner)
        // A portal in the world, back to the same world.
        made.worldEntity.addChild(made.portalEntity.clone(recursive: true))
        view.scene.addAnchor(anchor)
        _ = view.renderFrame(atTime: 0)
        let commands = try #require(backend.lastFrame).commands
        let begin = try #require(commands.firstIndex { if case .beginPortal = $0 { true } else { false } })
        let end = try #require(commands.firstIndex(of: .endPortal))
        #expect(commands.filter { $0 == .endPortal }.count == 1)
        func kinds(_ part: ArraySlice<RenderCommand>) -> Set<LightDescriptor.Kind> {
            var kinds = Set<LightDescriptor.Kind>()
            for case .setLights(let lights) in part { kinds.formUnion(lights.map(\.light.kind)) }
            return kinds
        }
        #expect(kinds(commands[..<begin]).contains(.omni) && !kinds(commands[..<begin]).contains(.spot))
        #expect(kinds(commands[begin..<end]) == [.spot])
    }
}

@Suite("Drawing portals with OpenGL", .serialized, .enabled("Needs a display") { try await canOpenWindow() })
@MainActor
struct PortalRenderTests {

    /// The colour at a place from the view's middle, in metres at z 0: the camera sees 4 m from 4 m back.
    private func color(_ image: ImageBuffer, _ x: Float, _ y: Float) -> [Int] {
        let column = Int((x / 4 + 0.5) * Float(image.width)), row = Int((0.5 - y / 4) * Float(image.height))
        let start = row * image.bytesPerRow + column * 4
        return image.pixels[start..<start + 3].map { $0 > 127 ? 1 : 0 }
    }

    private func box(_ color: SimpleMaterial.Color, size: SIMD3<Float>, at position: SIMD3<Float>) -> ModelEntity {
        let box = ModelEntity(mesh: .generateBox(size: size), materials: [UnlitMaterial(color: color)])
        box.position = position
        return box
    }

    /// A blue wall behind a portal two metres wide, whose world has a green wall, and a red bar that goes through the
    /// portal's right half and on beyond its edge.
    private func stage(_ mode: PortalComponent.BoundaryMode) throws -> (ARView, Entity, ModelEntity) {
        let view = ARView(frame: CGRect(x: 0, y: 0, width: 80, height: 80), backend: try SDLOffscreenRenderBackend(profile: .core))
        view.environment.background = .color(.black)
        let anchor = AnchorEntity(), camera = Entity()
        var lens = OrthographicCameraComponent()
        lens.scale = 2
        camera.components.set(lens)
        camera.position = [0, 0, 4]
        anchor.addChild(camera)
        anchor.addChild(box(.blue, size: [10, 10, 0.1], at: [0, 0, -1]))
        let made = PortalComponent.makePortal(surfaceStyle: .init(width: 2, height: 2), boundaryMode: mode)
        made.worldEntity.addChild(box(.green, size: [10, 10, 0.1], at: [0, 0, -3]))
        let bar = box(.red, size: [1.5, 0.5, 0.5], at: [1, 0, 0])
        made.worldEntity.addChild(bar)
        anchor.addChild(made.portalEntity)
        anchor.addChild(made.worldEntity)
        view.scene.addAnchor(anchor)
        return (view, anchor, bar)
    }

    @Test("A world shows where its portal does, and nowhere else, whatever's nearer behind the portal")
    func seeing() throws {
        let (view, anchor, _) = try stage(.none)
        var image = try #require(view.renderFrame(atTime: 0))
        #expect(color(image, 1.5, 1.5) == [0, 0, 1] && color(image, 1.5, 0) == [0, 0, 1])
        #expect(color(image, -0.5, 0) == [0, 1, 0] && color(image, 0.6, 0) == [1, 0, 0])
        // What's in front of the portal hides it, opaque or not; what's behind it doesn't show through.
        anchor.addChild(box(.white, size: [0.4, 0.4, 0.1], at: [-0.5, 0.5, 0.5]))
        var glass = UnlitMaterial(color: .white)
        glass.blending = .transparent(opacity: 0.9)
        for z in [0.5, -0.5] as [Float] {
            let pane = ModelEntity(mesh: .generatePlane(width: 0.4, height: 0.4), materials: [glass])
            pane.position = [z, -0.6, z]
            anchor.addChild(pane)
        }
        image = try #require(view.renderFrame(atTime: 0))
        #expect(color(image, -0.5, 0.5) == [1, 1, 1] && color(image, 0.5, -0.6) == [1, 1, 1] && color(image, -0.5, -0.6) == [0, 1, 0])
    }

    @Test("Only what crosses a portal comes out of it")
    func crossing() throws {
        let (view, _, bar) = try stage(.clippingAndCrossing)
        #expect(color(try #require(view.renderFrame(atTime: 0)), 1.5, 0) == [0, 0, 1])
        bar.components.set(PortalCrossingComponent())
        let image = try #require(view.renderFrame(atTime: 0))
        #expect(color(image, 1.5, 0) == [1, 0, 0] && color(image, 0.6, 0) == [1, 0, 0])
        #expect(color(image, 1.5, 1) == [0, 0, 1] && color(image, -0.5, 0) == [0, 1, 0])
        bar.position.z = -0.5
        #expect(color(try #require(view.renderFrame(atTime: 0)), 1.5, 0) == [0, 0, 1], "behind the portal it hasn't crossed")
    }

    @Test("A world's clipped at its portal, and entities to their boxes")
    func clipping() throws {
        let (view, anchor, bar) = try stage(.none)
        bar.position.z = 1
        #expect(color(try #require(view.renderFrame(atTime: 0)), 0.6, 0) == [1, 0, 0])
        for entity in anchor.children {
            guard var portal = entity.components[PortalComponent.self] else { continue }
            portal.clippingMode = .plane(.positiveZ)
            entity.components.set(portal)
        }
        #expect(color(try #require(view.renderFrame(atTime: 0)), 0.6, 0) == [0, 1, 0])

        let white = box(.white, size: [1, 1, 1], at: [-1.2, -1, 2]), child = box(.red, size: [0.5, 0.5, 1.2], at: [0.4, 0, 0])
        white.addChild(child)
        anchor.addChild(white)
        var clipping = ClippingComponent(bounds: BoundingBox(min: [-0.5, -0.5, -0.5], max: [0, 0.5, 0.5]))
        white.components.set(clipping)
        var image = try #require(view.renderFrame(atTime: 0))
        #expect(color(image, -1.4, -1) == [1, 1, 1] && color(image, -0.8, -0.6) == [0, 1, 0] && color(image, -0.8, -1) == [1, 0, 0])
        clipping.shouldClipChildren = true
        clipping.shouldClipSelf = false
        white.components.set(clipping)
        image = try #require(view.renderFrame(atTime: 0))
        #expect(color(image, -0.8, -0.6) == [1, 1, 1] && color(image, -0.8, -1) == [1, 1, 1])
    }
}

@MainActor
private func canOpenWindow() throws -> Bool {
    do {
        try SDL.initialize(subSystems: [.video])
        return true
    } catch {
        if ProcessInfo.processInfo.environment["SCENE_REQUIRE_RENDER_TESTS"] == "1" { throw error }
        return false
    }
}

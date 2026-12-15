import Foundation
import SceneCore
#if canImport(CoreGraphics)
import CoreGraphics
#endif
#if canImport(ImageIO)
import ImageIO
#endif
#if canImport(Spatial)
import Spatial
#endif
@_spi(SceneRealityEngine) @testable import SceneReality
import SceneRealityPhysics
import Testing

/// What RealityKit has for a headset alone: kept here, and drawn flat where it can be.
@MainActor
@Suite struct HeadsetTests {

    @Test func nothingsAnchoredToAHandOrAHead() {
        let view = ARView(frame: CGRect(x: 0, y: 0, width: 16, height: 16), backend: HeadlessRenderBackend())
        var failed: [AnchorStateEvents.DidFailToAnchor.Reason] = []
        let hearing = view.scene.subscribe(to: AnchorStateEvents.DidFailToAnchor.self) { failed.append($0.reason) }
        let stylus = AnchoringComponent.AccessoryAnchoringSource(type: .stylus)
        for target in [.head, .hand(.left, location: .joint(for: .littleFingerKnuckle)), .accessory(from: stylus, location: .origin)] as [AnchoringComponent.Target] {
            let anchor = AnchorEntity(target)
            view.scene.addAnchor(anchor)
            #expect(!anchor.isAnchored && !anchor.isActive)
        }
        #expect(failed == [.anchorNotSupported, .anchorNotSupported, .anchorNotSupported])
        hearing.cancel()
        #expect(stylus.accessoryLocations.isEmpty && stylus.locationName(named: "tip") == nil)
        #expect(AnchoringComponent.Target.HandLocation.wrist == .joint(for: .wrist) && AnchoringComponent.Target.HandLocation.palm != .aboveHand)
    }

    @Test func configuresWhatCanBePickedUp() throws {
        let entity = Entity(), box = ModelEntity(mesh: .generateBox(size: 0.5), materials: [])
        box.position = SIMD3(1, 0, 0)
        entity.addChild(box)
        ManipulationComponent.configureEntity(entity, allowedInputTypes: .indirect)
        let component = try #require(entity.components[ManipulationComponent.self])
        #expect(component.releaseBehavior == .reset && component.dynamics == .init() && component.audioConfiguration == .default)
        #expect(entity.components[InputTargetComponent.self]?.allowedInputTypes == .indirect && entity.components.has(HoverEffectComponent.self))
        let bounds = try #require(entity.components[CollisionComponent.self]?.shapes.first).bounds
        #expect(bounds.center == SIMD3(1, 0, 0) && bounds.extents == SIMD3(repeating: 0.5))
        let ball = ShapeResource.generateSphere(radius: 1)
        ManipulationComponent.configureEntity(entity, collisionShapes: [ball])
        #expect(entity.components[CollisionComponent.self]?.shapes == [ball])
        #expect(ManipulationComponent.InputDevice.Kind.Set.all.contains(.init(.pointer)) && ManipulationComponent.InputDevice.Kind.Set(.directPinch).rawValue == 2)
    }

    #if canImport(ImageIO)
    /// A file of an image of two by one, red then green.
    private func image() throws -> URL {
        let pixels: [UInt8] = [255, 0, 0, 255, 0, 255, 0, 255]
        let buffer = ImageBuffer(width: 2, height: 1, format: .rgba8, pixels: pixels)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).png")
        let file = try #require(CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil))
        CGImageDestinationAddImage(file, try #require(buffer.cgImage), nil)
        try #require(CGImageDestinationFinalize(file))
        return url
    }

    @Test func imagesAreShownFlat() async throws {
        let url = try image()
        defer { try? FileManager.default.removeItem(at: url) }
        var component = try await ImagePresentationComponent(contentsOf: url)
        component.screenHeight = 0.5
        component.desiredViewingMode = .spatial3D
        #expect(component.viewingMode == .mono && component.availableViewingModes == [.mono] && component.aspectRatio(for: .spatial3D) == nil)
        #expect(component.aspectRatio(for: .mono) == 2 && component.screenImageDimension == SIMD2(2, 1) && component.presentationScreenSize == SIMD2(1, 0.5))
        let entity = Entity()
        entity.components.set(component)
        let model = component.model(of: entity)
        #expect(model.mesh.bounds.extents == SIMD3(1, 0.5, 0) && component.model(of: entity).mesh === model.mesh)
        component.screenHeight = 1
        #expect(component.model(of: entity).mesh.bounds.extents == SIMD3(2, 1, 0))
        let spatial = try await ImagePresentationComponent.Spatial3DImage(contentsOf: url)
        do {
            try await spatial.generate()
            Issue.record("There's nothing to generate it with")
        } catch {
            #expect(error is RealityKitError)
        }
        #expect(ImagePresentationComponent(spatial3DImage: spatial).aspectRatio(for: .mono) == 2)
        await #expect(throws: (any Error).self) { try await ImagePresentationComponent(contentsOf: url.appendingPathExtension("not")) }

        // And it's drawn.
        let anchor = AnchorEntity(world: .zero), view = ARView(frame: CGRect(x: 0, y: 0, width: 10, height: 10), backend: HeadlessRenderBackend())
        anchor.addChild(entity)
        view.scene.addAnchor(anchor)
        let encoder = RealityFrameEncoder(scene: view.scene, environment: view.environment, time: 0), camera = encoder.cameraUniforms(aspectRatio: 1)
        let calls = encoder.drawCalls(from: camera.position, view: camera.viewMatrix)
        #expect(calls.count == 1 && calls.first?.material.lightingModel == .unlit)
    }
    #endif

    #if canImport(AVFoundation)
    @Test func videosAreFlat() {
        #expect(VideoPlayerEvents.ContentTypeDidChange.ContentType.parametricImmersive.rawValue == 6)
        #expect(VideoPlayerComponent.ImmersiveViewingMode.portal != .full)
    }
    #endif

    @Test func spacesOutsideTheScene() {
        let view = ARView(frame: CGRect(x: 0, y: 0, width: 10, height: 10), backend: HeadlessRenderBackend())
        let entity = AnchorEntity(world: SIMD3<Float>(1, 2, 3))
        #expect(entity.transformMatrix(relativeTo: .scene) == nil)
        view.scene.addAnchor(entity)
        #expect(entity.transformMatrix(relativeTo: .scene) == Matrix4x4(translation: SIMD3(1, 2, 3)) && entity.transformMatrix(relativeTo: .immersiveSpace) == nil)
    }

    #if canImport(Spatial)
    @Test func spatialsCoordinateSpaces() throws {
        guard #available(macOS 26.0, iOS 26.0, tvOS 26.0, watchOS 26.0, visionOS 26.0, *) else { return }
        let view = ARView(frame: CGRect(x: 0, y: 0, width: 10, height: 10), backend: HeadlessRenderBackend())
        let anchor = AnchorEntity(world: SIMD3<Float>(1, 0, 0)), child = Entity(), other = AnchorEntity(world: SIMD3<Float>(0, 5, 0))
        child.position = SIMD3(0, 1, 0)
        child.scale = SIMD3(repeating: 2)
        anchor.addChild(child)
        #expect(throws: (any Error).self) { try child.ancestorFromSpaceTransformFloat() }
        view.scene.addAnchor(anchor)
        view.scene.addAnchor(other)
        #expect(child.ancestorSpace === view.scene && view.scene.ancestorSpace == nil)
        let place = try child.convert(value: Point3DFloat(x: 1, y: 0, z: 0), to: other)
        #expect(place.isApproximatelyEqual(to: Point3DFloat(x: 3, y: -4, z: 0)), "\(place)")
        let back = try other.transform(from: child) as ProjectiveTransform3D
        #expect(Point3D(x: 1, y: 0, z: 0).applying(back).isApproximatelyEqual(to: Point3D(x: 3, y: -4, z: 0)))
        #expect(throws: (any Error).self) { try Entity().transform(from: child) as ProjectiveTransform3D }
        #expect(try view.scene.transform(from: view.scene) == .identity)
    }
    #endif
}

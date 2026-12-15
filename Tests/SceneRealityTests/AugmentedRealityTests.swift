import Foundation
import SceneCore
@testable import SceneReality
import Testing

/// AR's types, which say there's no hardware for it, and anchors, which act as on a Mac, where there's none either.
@MainActor
@Suite struct AugmentedRealityTests {

    let view = ARView(frame: CGRect(x: 0, y: 0, width: 16, height: 16))

    @Test func anchorsToWhatIsntThereArentActive() {
        var told: [String] = []
        let scene = view.scene
        let hearing: [any Cancellable] = [
            scene.subscribe(to: AnchorStateEvents.DidAnchor.self) { told.append("did \($0.entity.name) \($0.reason)") },
            scene.subscribe(to: AnchorStateEvents.DidFailToAnchor.self) { told.append("failed \($0.entity.name) \($0.reason)") },
            scene.subscribe(to: AnchorStateEvents.WillUnanchor.self) { told.append("will \($0.entity.name)") },
            scene.subscribe(to: SceneEvents.AnchoredStateChanged.self) { told.append("state \($0.anchor.name) \($0.isAnchored)") },
        ]
        func add(_ name: String, _ target: AnchoringComponent.Target) -> (AnchorEntity, Entity) {
            let anchor = AnchorEntity(target), child = Entity()
            anchor.name = name
            anchor.addChild(child)
            scene.addAnchor(anchor)
            return (anchor, child)
        }
        for (name, target) in [("plane", .plane(.horizontal, classification: .any, minimumBounds: .zero)), ("image", .image(group: "a", name: "b")),
                               ("object", .object(group: "a", name: "b")), ("body", .body), ("face", .face),
                               ("anchor", .anchor(identifier: UUID()))] as [(String, AnchoringComponent.Target)] {
            let (anchor, child) = add(name, target)
            #expect(!anchor.isAnchored && !anchor.isActive && !child.isActive && child.scene != nil, "\(name)")
            #expect(anchor.anchorIdentifier == nil)
            scene.removeAnchor(anchor)
        }
        #expect(told == ["plane", "image", "object", "body", "face", "anchor"].map { "failed \($0) anchorNotSupported" })
        told = []
        let (world, child) = add("world", .world(transform: .identity))
        #expect(world.isAnchored && child.isActive)
        world.reanchor(.plane(.any, classification: .any, minimumBounds: .zero))
        #expect(!world.isAnchored && !child.isActive)
        world.reanchor(.world(transform: Matrix4x4(translation: SIMD3(1, 2, 3))), preservingWorldTransform: false)
        #expect(child.isActive && world.position == SIMD3(1, 2, 3))
        #expect(told == ["state world true", "did world newAnchor", "will world", "state world false", "state world true", "did world reanchor"])
        for subscription in hearing { subscription.cancel() }
    }

    @Test func cameraAnchorsFollowTheCamera() {
        let camera = PerspectiveCamera(), holder = AnchorEntity(world: SIMD3<Float>(4, 0, 0)), anchor = AnchorEntity(.camera)
        holder.addChild(camera)
        view.scene.addAnchor(anchor)
        #expect(anchor.isActive)
        view.scene.update(deltaTime: 0.1)
        #expect(anchor.position == SIMD3(0, 0, 2))
        view.scene.addAnchor(holder)
        view.scene.update(deltaTime: 0.1)
        #expect(anchor.position == SIMD3(4, 0, 0))
        // And its space is the camera's.
        let entity = Entity()
        entity.position = SIMD3(4, 0, -3)
        view.scene.anchors[1].addChild(entity)
        entity.setPosition(SIMD3(4, 0, -3), relativeTo: nil)
        #expect((CameraRealityCoordinateSpace().convert(.zero, from: entity) - SIMD3(0, 0, -3)).length < 1e-5)
    }

    @Test func trackingSaysWhatIsMissing() async {
        let session = SpatialTrackingSession()
        let missing = await session.run(.init(tracking: [.plane, .camera], sceneUnderstanding: [.occlusion]))
        #expect(missing?.anchor == [.plane, .camera] && missing?.sceneUnderstanding == [.occlusion] && missing?.missingCameraAuthorization == nil)
        #expect(await session.run(.init(tracking: [])) == nil)
        await session.stop()
        let supported = SpatialTrackingSession.Configuration(tracking: [.hand]).supportedConfiguration()
        #expect(supported.anchors.isEmpty)
    }

    @Test func captureIsNotSupported() async {
        #expect(!PhotogrammetrySession.isSupported && !ObjectCaptureSession.isSupported)
        #expect(throws: RealityKitError.unsupported("The hardware isn't available")) {
            try PhotogrammetrySession(input: URL(fileURLWithPath: "/nowhere"))
        }
        #expect(throws: (any Error).self) { try PhotogrammetrySession(input: [PhotogrammetrySample]()) }
        let request = PhotogrammetrySession.Request(modelFile: URL(fileURLWithPath: "/a.usdz"))
        #expect(request == .modelFile(url: URL(fileURLWithPath: "/a.usdz"), detail: .reduced, geometry: nil))

        let session = ObjectCaptureSession(), updates = session.stateUpdates
        session.start(imagesDirectory: URL(fileURLWithPath: "/nowhere"))
        var states: [String] = []
        for await state in updates {
            switch state {
            case .initializing: states.append("initializing")
            case .failed(ObjectCaptureSession.Error.sensorFailed): states.append("no sensor")
            default: states.append("other")
            }
        }
        #expect(states == ["initializing", "no sensor"] && session.cameraTracking == .notAvailable && !session.startDetecting())
    }

    @Test func tokensOfOneVersionMatch() throws {
        let token = try JSONDecoder().decode(NetworkCompatibilityToken.self, from: JSONEncoder().encode(NetworkCompatibilityToken.local))
        #expect(token.compatibilityWith(.local) == .compatible)
        #expect(NetworkCompatibilityToken(version: 9).compatibilityWith(.local) == .sessionProtocolVersionMismatch)
    }
}

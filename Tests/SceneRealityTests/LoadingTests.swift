import Foundation
import SceneGraph
import SceneUSD
import Testing
@testable import SceneReality
import SceneCore

@Suite("Loading files into entities")
@MainActor
struct LoadingTests {

    private func fixture(_ name: String) throws -> URL {
        try #require(Bundle.module.url(forResource: name, withExtension: nil, subdirectory: "Fixtures"))
    }

    /// A rig's entity, in the view's scene.
    private func rig(_ flat: Bool = false) throws -> (view: ARView, file: Entity, body: ModelEntity) {
        let view = ARView(frame: CGRect(x: 0, y: 0, width: 10, height: 10), backend: HeadlessRenderBackend()), anchor = AnchorEntity(world: .zero)
        let file = try flat ? Entity.loadModel(contentsOf: fixture("skinning.usda")) : Entity.load(contentsOf: fixture("skinning.usda"))
        anchor.addChild(file)
        view.scene.addAnchor(anchor)
        view.update(atTime: 0)
        return (view, file, try #require(flat ? file as? ModelEntity : file.findEntity(named: "Character") as? ModelEntity))
    }

    @Test("A USD rig is one model with a skeleton, at rest, as RealityKit has it")
    func rigs() throws {
        let (view, file, body) = try rig()
        // What RealityKit reads from the same file.
        let path = "/World/Offset/Character/Skeleton"
        #expect(body.jointNames == ["hip", "hip/knee", "hip/knee/ankle", "hip/tail"])
        #expect(body.jointTransforms.map(\.translation) == [.zero, SIMD3(0, 1, 0), SIMD3(0, 1, 0), SIMD3(1, 0, 0)])
        #expect(body.children.map(\.name) == ["Skeleton", "Leg", "Foot", "Tail", "Arm", "Face"])
        #expect(body.children.allSatisfy { !$0.components.has(ModelComponent.self) })
        let contents = try #require(body.model?.mesh.contents)
        #expect(contents.models.map(\.id) == ["Leg", "Foot", "Tail", "Arm", "Face"] && contents.skeletons.map(\.id) == [path])
        #expect(contents.models.allSatisfy { $0.parts.map(\.id) == [$0.id] && $0.parts.first?.skeletonID == path })
        #expect(contents.instances.map(\.id) == ["Leg-0", "Foot-0", "Tail-0", "Arm-0", "Face-0"])
        #expect(contents.instances.allSatisfy { $0.transform == Matrix4x4(translation: SIMD3(0, 0.5, 0)) })
        #expect(contents.skeletons.first?.joints.map(\.parentIndex) == [nil, 0, 1, 0])
        #expect(contents.skeletons.first?.joints.map { $0.inverseBindPoseMatrix.columns.3.xyz } == [.zero, SIMD3(0, -1, 0), SIMD3(0, -2, 0), SIMD3(-1, 0, 0)])
        let arm = contents.models["Arm"]?.parts.first?.jointInfluences?.influences.elements
        #expect(arm?.map(\.jointIndex) == [2, 0, 0, 2, 2, 2], "its own joints, by the skeleton's")
        #expect(body.blendWeights == [[0, 0]] && Set(body.blendWeightNames.joined()) == ["Smile", "Blink"])

        // And as it plays, half way and at its end.
        file.playAnimation(file.availableAnimations[0])
        func near(_ places: [SIMD3<Float>]) -> Bool { zip(body.jointTransforms.map(\.translation), places).allSatisfy { ($0 - $1).length < 1e-5 } }
        func weight(_ name: String) -> Float? { zip(body.blendWeightNames.joined(), body.blendWeights.joined()).first { $0.0 == name }?.1 }
        view.scene.update(deltaTime: 0)
        view.update(atTime: 0.5)
        #expect(near([SIMD3(0.25, 0, 0), SIMD3(0, 1, 0), SIMD3(0, 1.25, 0), SIMD3(1, 0, 0)]))
        let turn = body.jointTransforms[0].rotation.vector
        #expect(abs(turn.z - 0.38268343) < 1e-4 && abs(turn.w - 0.9238795) < 1e-4)
        #expect(body.jointTransforms[2].scale == SIMD3(repeating: 2))
        #expect(weight("Smile") == 0.25 && weight("Blink") == 1)
        view.update(atTime: 1)
        #expect(near([SIMD3(0.5, 0, 0), SIMD3(0, 1, 0), SIMD3(0, 1.5, 0), SIMD3(1, 0, 0)]))
        #expect(weight("Smile") == 1.5 && weight("Blink") == 0.5)
    }

    @Test("A rig is drawn where SceneUSD poses the same file", arguments: [0.25, 0.5, 0.9])
    func rigsArePosed(time: Double) throws {
        let (view, file, body) = try rig()
        file.playAnimation(file.availableAnimations[0])
        view.scene.update(deltaTime: 0)
        view.update(atTime: time)
        let drawn = body.drawnMesh(body.model!.mesh).mesh.positions, ranges = body.model!.mesh.partRanges
        let scene = try USDSceneDecoder().decodeScene([UInt8](Data(contentsOf: fixture("skinning.usda"))))
        let runtime = try #require(scene.systems.first as? USDSceneRuntime)
        try runtime.apply(at: time * 24)
        var compared = 0
        func compare(_ node: Node) throws {
            // The face's shapes have ones between them, and a vertex of the leg's has weights that don't add up.
            if let range = ranges.first(where: { $0.model == node.name }), let mesh = node.geometry?.mesh, node.name != "Face" {
                let expected = Set(mesh.positions.map { (node.worldTransform.transformPoint($0) * 1000).rounded(.toNearestOrEven) })
                let places = range.vertices.map { body.convert(position: drawn[$0], to: nil) }
                let found = places.filter { place in expected.contains { ($0 / 1000 - place).length < 0.002 } }.count
                #expect(found == places.count - (node.name == "Leg" ? 1 : 0), "\(node.name ?? "")")
                compared += 1
            }
            try node.children.forEach(compare)
        }
        try compare(scene.rootNode)
        #expect(compared == 4)
    }

    @Test("A rig's joints can be moved by hand, by each copy, and in one piece")
    func rigsByHand() throws {
        let (_, _, body) = try rig()
        func foot(_ entity: ModelEntity) -> SIMD3<Float> {
            let mesh = entity.model!.mesh, range = mesh.partRanges.first { $0.model == "Foot" }!
            return entity.drawnMesh(mesh).mesh.positions[range.vertices.lowerBound]
        }
        let before = foot(body), copy = body.clone(recursive: true)
        copy.jointTransforms[1].translation.y += 3
        #expect((foot(copy) - before - SIMD3(0, 3, 0)).length < 1e-5 && foot(body) == before)

        let (view, file, whole) = try rig(true)
        #expect(whole.jointNames == body.jointNames && foot(whole) == before + SIMD3(0, 0, -3))
        #expect(whole.model?.materials.count == 1)
        whole.playAnimation(try #require(file.availableAnimations.first))
        view.scene.update(deltaTime: 0)
        view.update(atTime: 0.5)
        #expect((whole.jointTransforms[0].translation - SIMD3(0.25, 0, 0)).length < 1e-5)
    }

    @Test("A pin on a joint follows it, as RealityKit's does")
    func pinsOnJoints() throws {
        let (view, _, body) = try rig()
        let pin = body.pins.set(named: "ankle", skeletalJointName: "hip/knee/ankle", position: SIMD3(0.1, 0, 0))
        let missing = body.pins.set(named: "none", skeletalJointName: "nope")
        #expect(missing.position == nil && missing.orientation == nil && missing.position(relativeTo: nil) == nil && Entity().align(missing, to: missing) == nil)
        #expect(pin.position.map { ($0 - SIMD3(0.1, 2, 0)).length < 1e-5 } == true)
        let held = Entity()
        held.attach(to: pin)
        view.scene.addAnchor({ let anchor = AnchorEntity(world: .zero); anchor.addChild(held); return anchor }())
        body.jointTransforms[1] = Transform(scale: SIMD3(1, 2, 1), rotation: Quaternion(angle: .pi / 2, around: SIMD3(0, 0, 1)), translation: SIMD3(0, 1, 0))
        view.scene.update(deltaTime: 0.1)
        let place = try #require(pin.position), turn = try #require(pin.orientation)
        #expect((place - SIMD3(-2, 1.1, 0)).length < 1e-5 && abs(abs(turn.vector.z) - 0.70711) < 1e-4, "\(place) \(turn)")
        // What's attached goes with it, unscaled by the joint.
        #expect((held.position(relativeTo: nil) - body.convert(position: place, to: nil)).length < 1e-5)
        #expect((held.scale(relativeTo: nil) - body.scale(relativeTo: nil)).length < 1e-5)
    }

    @Test("A USD stage becomes entities named after its prims, with models where there are meshes")
    func hierarchy() async throws {
        let entity = try await Entity(contentsOf: fixture("hierarchy.usda"))
        #expect(entity.name == "hierarchy")
        let world = try #require(entity.findEntity(named: "World"))
        #expect(close(world.position, SIMD3(1, 2, 3)))
        let quad = try #require(entity.findEntity(named: "Quad") as? ModelEntity)
        #expect(quad.parent?.name == "Holder")
        let model = try #require(quad.model)
        #expect(close(model.mesh.bounds.extents, SIMD3(2, 2, 0)))
        #expect(close(quad.visualBounds(relativeTo: nil).center, SIMD3(1, 2, 3)))
    }

    @Test("A preview surface becomes a physically based material")
    func previewSurface() throws {
        let entity = try Entity.load(contentsOf: fixture("preview-surface.usda"), withName: "surface")
        #expect(entity.name == "surface")
        let triangle = try #require(entity.findEntity(named: "Triangle") as? ModelEntity)
        let material = try #require(triangle.model?.materials.first as? PhysicallyBasedMaterial)
        #expect(close(material.metallic.scale, 0.5))
        #expect(close(material.roughness.scale, 0.25))
        // USD's colours are linear; the tint, as RealityKit's colours are, is sRGB.
        let color = material.baseColor.tint.srgbRGBA
        #expect(close(SIMD3(color.x, color.y, color.z), SIMD3(0.5371, 0.7354, 0.8808), 1e-3))
        // Drawn, it's the colour the file gave.
        let drawn = material.descriptor.diffuse.color ?? .zero
        #expect(close(SIMD3(drawn.x, drawn.y, drawn.z), SIMD3(0.25, 0.5, 0.75), 1e-3))
    }

    @Test("loadModel joins a file's meshes into one model entity")
    func loadModel() throws {
        let model = try Entity.loadModel(contentsOf: fixture("hierarchy.usda"))
        let component = try #require(model.model)
        // The quad, moved by the stage's translation.
        #expect(close(component.mesh.bounds.center, SIMD3(1, 2, 3)))
        #expect(model.children.isEmpty)
    }

    @Test("A missing file throws")
    func missing() {
        #expect(throws: (any Error).self) {
            try Entity.load(contentsOf: URL(fileURLWithPath: "/nonexistent/missing.usda"))
        }
        #expect(throws: RealityKitError.resourceNotFound("nothing")) {
            try Entity.load(named: "nothing", in: .module)
        }
    }
}

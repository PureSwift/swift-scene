import Foundation
import SceneCore
import SceneFormats
import SceneGraph
import Testing
@testable import SceneReality

@Suite("glTF rigs")
@MainActor
struct GLTFRigTests {

    /// A mesh of two primitives, bound in a space ten times too big, and moved by a hip and a knee, which the file lists
    /// first. The first primitive has a morph target that lifts it and turns its normals, and is there by a quarter. The
    /// skeleton hangs from an armature apart from the mesh. "Bend" turns the knee and moves the hip and the armature,
    /// "Hop" moves the hip and morphs.
    private func file(modes: [Int] = [5, 5]) throws -> URL {
        var bytes: [UInt8] = [], views: [[String: Any]] = [], accessors: [[String: Any]] = []
        func add(_ values: [Float], _ type: String, _ width: Int) -> Int {
            let own = values.flatMap { value in withUnsafeBytes(of: value.bitPattern.littleEndian) { Array($0) } }
            views.append(["buffer": 0, "byteOffset": bytes.count, "byteLength": own.count])
            bytes += own
            accessors.append(["bufferView": views.count - 1, "componentType": 5126, "count": values.count / width, "type": type])
            return accessors.count - 1
        }
        let points: [Float] = [0, 0, 0, 10, 0, 0, 0, 10, 0, 10, 20, 0]
        let positions = add(points, "VEC3", 3)
        let normals = add([0, 0, 1, 0, 0, 1, 0, 0, 1, 0, 0, 1], "VEC3", 3)
        let lifts = add([0, 0, 0, 0, 0, 10, 0, 0, 10, 0, 0, 0], "VEC3", 3)
        let turns = add([0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0, 0], "VEC3", 3)
        let colors = add([1, 0, 0, 1, 0, 1, 0, 1, 0, 0, 1, 1, 1, 1, 0, 0.5], "VEC4", 4)
        let weights = add([1, 0, 0, 0, 0.5, 0.5, 0, 0, 0.25, 0.75, 0, 0, 1, 0, 0, 0], "VEC4", 4)
        let joints = accessors.count
        // Of the skin's: the knee is its first.
        let own: [UInt8] = [1, 0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0]
        views.append(["buffer": 0, "byteOffset": bytes.count, "byteLength": own.count])
        bytes += own
        accessors.append(["bufferView": views.count - 1, "componentType": 5121, "count": 4, "type": "VEC4"])
        let binds = add([0.1, 0, 0, 0, 0, 0.1, 0, 0, 0, 0, 0.1, 0, 0, -1, 0, 1,
                         0.1, 0, 0, 0, 0, 0.1, 0, 0, 0, 0, 0.1, 0, 0, 0, 0, 1], "MAT4", 16)
        let times = add([0, 1], "SCALAR", 1)
        let bend = add([0, 0, 0, 1, 0, 0, 0.70710677, 0.70710677], "VEC4", 4)
        let hip = add([0, 0, 0, 1, 0, 0], "VEC3", 3), hop = add([0, 0, 0, 0, 2, 0], "VEC3", 3)
        let slide = add([0, 0, 1, 0, 0, 3], "VEC3", 3), morph = add([0, 1], "SCALAR", 1)
        func animation(_ name: String, _ tracks: [(node: Int, path: String, output: Int)]) -> [String: Any] {
            ["name": name, "samplers": tracks.map { ["input": times, "output": $0.output] },
             "channels": tracks.enumerated().map { ["sampler": $0, "target": ["node": $1.node, "path": $1.path]] as [String: Any] }]
        }
        let source: [String: Any] = [
            "asset": ["version": "2.0"],
            "buffers": [["byteLength": bytes.count, "uri": "data:application/octet-stream;base64," + Data(bytes).base64EncodedString()]],
            "bufferViews": views, "accessors": accessors,
            "materials": [["name": "a"], ["name": "b", "extensions": ["KHR_materials_unlit": [String: Any]()]]],
            "meshes": [[
                "name": "Skin", "weights": [0.25], "extras": ["targetNames": ["Lift"]],
                "primitives": [
                    ["attributes": ["POSITION": positions, "NORMAL": normals, "COLOR_0": colors, "JOINTS_0": joints, "WEIGHTS_0": weights],
                     "targets": [["POSITION": lifts, "NORMAL": turns]], "material": 0, "mode": modes[0]],
                    ["attributes": ["POSITION": positions, "NORMAL": normals, "JOINTS_0": joints, "WEIGHTS_0": weights],
                     "targets": [["POSITION": lifts, "NORMAL": turns]], "material": 1, "mode": modes[1]],
                ] as [[String: Any]],
            ] as [String: Any]],
            "nodes": [["name": "Body", "mesh": 0, "skin": 0, "translation": [5, 0, 0], "scale": [1, 2, 1]] as [String: Any],
                      ["name": "Armature", "children": [2], "translation": [0, 0, 1]],
                      ["name": "Hip", "children": [3]], ["name": "Knee", "translation": [0, 1, 0]]],
            "skins": [["name": "Rig", "joints": [3, 2], "inverseBindMatrices": binds] as [String: Any]],
            "scenes": [["nodes": [0, 1]]], "scene": 0,
            "animations": [animation("Bend", [(3, "rotation", bend), (2, "translation", hip), (1, "translation", slide)]),
                           animation("Hop", [(2, "translation", hop), (0, "weights", morph)])],
        ]
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("rig-\(UUID().uuidString).gltf")
        try JSONSerialization.data(withJSONObject: source).write(to: url)
        return url
    }

    private func load(flat: Bool = false, modes: [Int] = [5, 5]) throws -> (view: ARView, file: Entity, body: ModelEntity, scene: SceneGraph.Scene) {
        let url = try file(modes: modes)
        defer { try? FileManager.default.removeItem(at: url) }
        let view = ARView(frame: CGRect(x: 0, y: 0, width: 10, height: 10), backend: HeadlessRenderBackend()), anchor = AnchorEntity(world: .zero)
        let file = try flat ? Entity.loadModel(contentsOf: url) : Entity.load(contentsOf: url)
        anchor.addChild(file)
        view.scene.addAnchor(anchor)
        view.update(atTime: 0)
        return (view, file, try #require(flat ? file as? ModelEntity : file.findEntity(named: "Body") as? ModelEntity),
                try GLTFDecoder().decodeScene([UInt8](Data(contentsOf: url))))
    }

    private func near(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ tolerance: Float = 1e-4) -> Bool { (a - b).length < tolerance }

    /// Its vertices and normals as they're drawn, in the scene.
    private func drawn(_ body: ModelEntity) -> [(SIMD3<Float>, SIMD3<Float>)] {
        let mesh = body.drawnMesh(body.model!.mesh).mesh, normals = mesh.stream(.normal)!, turn = body.transformMatrix(relativeTo: nil).normalMatrix
        return mesh.positions.enumerated().map { index, point in
            let n = Array(normals[index])
            return (body.convert(position: point, to: nil), turn.transformDirection(SIMD3(n[0], n[1], n[2])).normalized)
        }
    }

    /// Those SceneFormats poses at a time in an animation.
    private func expected(_ scene: SceneGraph.Scene, _ animation: Int, at time: Float) throws -> [(SIMD3<Float>, SIMD3<Float>)] {
        let runtime = try #require(scene.systems.first as? GLTFSceneRuntime)
        runtime.loops = false
        runtime.animationIndex = animation
        runtime.time = time
        runtime.update(scene, by: .zero)
        let body = scene.rootNode.children[0]
        return body.children.flatMap { child -> [(SIMD3<Float>, SIMD3<Float>)] in
            let mesh = child.geometry!.mesh, normals = mesh.stream(.normal)!, turn = child.worldTransform.normalMatrix
            return mesh.positions.enumerated().map { index, point in
                let n = Array(normals[index])
                return (child.worldTransform.transformPoint(point), turn.transformDirection(SIMD3(n[0], n[1], n[2])).normalized)
            }
        }
    }

    /// SceneFormats turns a normal by each joint and mixes those, where glTF mixes the joints and turns it by that, as a
    /// rig does: the second and third of each four vertices, which two joints share, lean by some degrees less.
    private func matches(_ a: [(SIMD3<Float>, SIMD3<Float>)], _ b: [(SIMD3<Float>, SIMD3<Float>)]) -> Bool {
        a.count == b.count && zip(a, b).enumerated().allSatisfy { index, pair in
            near(pair.0.0, pair.1.0, 1e-3) && near(pair.0.1, pair.1.1, [1, 2].contains(index % 4) ? 0.15 : 2e-3)
        }
    }

    @Test("A skinned mesh is one model, with a skeleton and blend shapes by the file's names")
    func rig() throws {
        let (_, file, body, scene) = try load()
        #expect(body.jointNames == ["Hip", "Knee"], "a joint comes after the one it hangs from")
        #expect(near(body.jointTransforms[0].translation, .zero) && near(body.jointTransforms[1].translation, SIMD3(0, 1, 0)))
        #expect(body.blendWeightNames == [["Lift"], ["Lift"]] && body.blendWeights == [[0.25], [0.25]])
        #expect(body.model?.materials.count == 2 && body.model?.materials.last is UnlitMaterial)
        #expect(file.findEntity(named: "Skin")?.components.has(ModelComponent.self) == false)
        #expect(matches(drawn(body), try expected(scene, 0, at: 0)))
        let mesh = body.drawnMesh(body.model!.mesh).mesh
        #expect(mesh.stream(.color).map { Array($0.data.prefix(8)) } == [1, 0, 0, 1, 0, 1, 0, 1])
        #expect(mesh.bounds.extents.y < 2.5, "as big as it looks, not as it's bound")
    }

    @Test("It's drawn where SceneFormats poses the same file", arguments: [0, 1], [Float(0.25), 0.5, 0.9])
    func poses(animation: Int, time: Float) throws {
        let (view, file, body, scene) = try load()
        file.playAnimation(file.availableAnimations[animation])
        view.scene.update(deltaTime: 0)
        view.update(atTime: Double(time))
        #expect(matches(drawn(body), try expected(scene, animation, at: time)))
    }

    @Test("A normal two joints share is turned by the inverse transpose of their mix, as glTF has it")
    func sharedNormals() throws {
        let (view, file, body, _) = try load()
        file.playAnimation(file.availableAnimations[0])
        view.scene.update(deltaTime: 0)
        view.update(atTime: 0.5)
        // Half a turn of 45° and half of none is one of 22.5°, shrunk by its cosine, which the normal leans more by. It
        // leant a quarter along x before.
        let half = Float.pi / 8, lean = 0.25 / cos(half)
        #expect(near(drawn(body)[1].1, SIMD3(lean * cos(half), lean * sin(half), 1).normalized, 1e-3))
    }

    @Test("Two of its animations mix by their weights")
    func blends() throws {
        let (view, file, body, _) = try load()
        let bend = file.playAnimation(file.availableAnimations[0])
        let hop = file.playAnimation(file.availableAnimations[1], handoffType: .compose)
        hop.blendFactor = 0.25
        view.scene.update(deltaTime: 0)
        view.update(atTime: 0.5)
        // Between (0.5, 0, 0), with the 1 that its armature has moved from the mesh, and (0, 1, 0).
        #expect(near(body.jointTransforms[0].translation, SIMD3(0.375, 0.25, 0.75)), "\(body.jointTransforms[0])")
        let turn = 2 * asin(body.jointTransforms[1].rotation.vector.z)
        #expect(abs(turn - .pi / 4 * 0.75) < 1e-3, "\(turn)")
        // From the file's own 0.25 to 0.5.
        #expect(body.blendWeights.allSatisfy { abs($0[0] - 0.3125) < 1e-5 }, "\(body.blendWeights)")
        #expect(bend.isPlaying && hop.isPlaying)
    }

    @Test("Its lines and points move by their joints and blend shapes, and mix, as triangles do", arguments: [false, true])
    func strokes(flat: Bool) throws {
        // Points and a strip of lines, then a strip of triangles and lines apart.
        for (modes, primitives, counts) in [([0, 3], [.points, .lines], [4, 6]), ([5, 1], [.triangles, .lines], [6, 4])]
            as [([Int], [PrimitiveType], [Int])] {
            let (view, file, body, scene) = try load(flat: flat, modes: modes)
            let mesh = body.drawnMesh(body.model!.mesh).mesh
            #expect(mesh.submeshes.map(\.primitive) == primitives && mesh.submeshes.map(\.range.count) == counts)
            #expect(body.jointNames == ["Hip", "Knee"] && body.blendWeights == [[0.25], [0.25]])
            #expect(matches(drawn(body), try expected(scene, 0, at: 0)))
            let bend = file.playAnimation(file.availableAnimations[0])
            view.scene.update(deltaTime: 0)
            view.update(atTime: 0.5)
            #expect(matches(drawn(body), try expected(scene, 0, at: 0.5)))
            let hop = file.playAnimation(file.availableAnimations[1], handoffType: .compose)
            hop.blendFactor = 0.25
            view.scene.update(deltaTime: 0)
            view.update(atTime: 0.9)
            // Three quarters of the first at 0.9 and a quarter of the second at 0.4.
            #expect(near(body.jointTransforms[0].translation, SIMD3(0.675, 0.2, 1.35)), "\(body.jointTransforms[0])")
            #expect(body.blendWeights.allSatisfy { abs($0[0] - 0.2875) < 1e-5 }, "\(body.blendWeights)")
            #expect(bend.isPlaying && hop.isPlaying)
        }
    }

    @Test("Its joints and blend shapes can be moved by hand, by each copy, and in one piece")
    func byHand() throws {
        let (_, _, body, _) = try load()
        let before = drawn(body), copy = body.clone(recursive: true)
        copy.jointTransforms[0].translation.y += 1
        #expect(near(drawn(copy)[0].0 - before[0].0, SIMD3(0, 1, 0)) && matches(drawn(body), before))
        copy.blendWeights = [[0], [1]]
        #expect(copy.blendWeights == [[0], [1]] && body.blendWeights == [[0.25], [0.25]])

        let (view, _, whole, scene) = try load(flat: true)
        #expect(whole.jointNames == ["Hip", "Knee"] && whole.blendWeights == [[0.25], [0.25]])
        #expect(matches(drawn(whole), before))
        whole.playAnimation(whole.availableAnimations[1])
        view.scene.update(deltaTime: 0)
        view.update(atTime: 0.5)
        #expect(matches(drawn(whole), try expected(scene, 1, at: 0.5)))
    }
}

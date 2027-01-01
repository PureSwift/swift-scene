import Foundation
import Testing
@testable import SceneSCN
import SceneCore
import SceneFormats
import SceneGraph
import SceneUSD
#if canImport(simd)
import simd
#endif

private func close(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ tolerance: Float = 1e-3) -> Bool {
    (a - b).length <= tolerance
}

/// A square from the origin to (side, side), facing +z.
private func square(_ side: Float = 2, name: String? = nil, normal: SCNVector3? = SCNVector3(0, 0, 1), corner: Float = 0) -> SCNGeometry {
    var sources = [SCNGeometrySource(vertices: [SCNVector3(0, 0, 0), SCNVector3(side, 0, 0), SCNVector3(0, side, 0), SCNVector3(side, side, corner)])]
    if let normal { sources.append(SCNGeometrySource(normals: Array(repeating: normal, count: 4))) }
    let geometry = SCNGeometry(sources: sources, elements: [SCNGeometryElement(indices: [0, 1, 2, 2, 1, 3], primitiveType: .triangles)])
    geometry.name = name
    return geometry
}

/// Where a node's geometry is drawn in the scene, as x and y ranges.
private func drawn(_ node: SCNNode) -> [Float] {
    node.poseGeometries()
    let world = node.sceneGraphNode.worldTransform
    let points = (node.sceneGraphNode.geometry?.mesh.positions ?? []).map { world.transformPoint($0) }
    let box = BoundingBox(points: points)
    return [box.min.x, box.max.x, box.min.y, box.max.y].map { ($0 * 1000).rounded() / 1000 + 0 }
}

private func normals(_ node: SCNNode) -> [SIMD3<Float>] {
    node.poseGeometries()
    guard let stream = node.sceneGraphNode.geometry?.mesh.stream(.normal) else { return [] }
    return stride(from: 0, to: stream.data.count, by: 3).map { SIMD3(stream.data[$0], stream.data[$0 + 1], stream.data[$0 + 2]) }
}

private extension Array {
    func chunked(_ size: Int) -> [ArraySlice<Element>] {
        stride(from: 0, to: count, by: size).map { self[$0..<Swift.min($0 + size, count)] }
    }
}

private func move(_ x: Float, _ y: Float = 0) -> NSValue {
    NSValue(scnMatrix4: SCNMatrix4MakeTranslation(x, y, 0))
}

/// Expected positions are where Apple's SceneKit draws the same scenes, read from its pixels.
@Suite struct SCNSkinnerTests {

    /// A square skinned by a bone and its child, each vertex by both as weighted.
    private struct Rig {
        let scene = SCNScene(), node: SCNNode, bones = [SCNNode(), SCNNode()], skinner: SCNSkinner

        init(weights: [Float] = [1, 0], binds: [NSValue]? = [move(0), move(0)]) {
            let geometry = square()
            node = SCNNode(geometry: geometry)
            bones[0].name = "hip"
            bones[1].name = "knee"
            bones[0].addChildNode(bones[1])
            scene.rootNode.addChildNode(node)
            scene.rootNode.addChildNode(bones[0])
            skinner = SCNSkinner(
                baseGeometry: geometry, bones: bones, boneInverseBindTransforms: binds,
                boneWeights: SCNGeometrySource(semantic: .boneWeights, values: (0..<4).flatMap { _ in weights }, componentsPerVector: 2),
                boneIndices: SCNGeometrySource(semantic: .boneIndices, values: (0..<4).flatMap { _ in [0, 1] as [Float] }, componentsPerVector: 2))
            node.skinner = skinner
        }
    }

    @Test func bonesMoveTheMeshAndItsNodeDoesNot() {
        let rig = Rig()
        #expect(rig.skinner.skeleton === rig.bones[0] && rig.skinner.baseGeometry === rig.node.geometry)
        #expect(drawn(rig.node) == [0, 2, 0, 2])
        rig.bones[0].position = SCNVector3(3, 0, 0)
        #expect(drawn(rig.node) == [3, 5, 0, 2])
        rig.node.position = SCNVector3(0, 4, 0)
        rig.node.scale = SCNVector3(2, 2, 2)
        #expect(drawn(rig.node) == [3, 5, 0, 2])
        // The node's bounds are the rest pose's, and its presentation's those drawn.
        #expect(close(SIMD3<Float>(rig.node.boundingBox.max), SIMD3(2, 2, 0)))
        #expect(close(SIMD3<Float>(rig.node.presentation.boundingBox.min), SIMD3(1.5, -2, 0)))
        rig.skinner.baseGeometryBindTransform = SCNMatrix4MakeTranslation(0, -5, 0)
        #expect(drawn(rig.node) == [3, 5, -5, -3])
    }

    @Test func weightsAreUsedAsTheyAre() {
        for (weights, expected) in [([1, 1], [4, 8, 0, 4]), ([0.2, 0.2], [0.8, 1.6, 0, 0.8]), ([0, 0], [0, 0, 0, 0])] as [([Float], [Float])] {
            let rig = Rig(weights: weights)
            rig.bones[0].position = SCNVector3(2, 0, 0)
            #expect(drawn(rig.node) == expected)
        }
        // The rest of the weight is the node's place.
        let moved = Rig(weights: [0.2, 0.2])
        moved.bones[0].position = SCNVector3(2, 0, 0)
        moved.node.position = SCNVector3(5, 0, 0)
        #expect(drawn(moved.node) == [3.8, 4.6, 0, 0.8])
        let halves = Rig(weights: [0.5, 0.5])
        halves.bones[1].position = SCNVector3(4, 0, 0)
        #expect(drawn(halves.node) == [2, 4, 0, 2])
    }

    @Test func bindTransformsPlaceTheBones() {
        let rig = Rig(binds: [move(-1), move(0)])
        #expect(drawn(rig.node) == [-1, 1, 0, 2])
        rig.bones[0].position = SCNVector3(1, 0, 0)
        rig.bones[0].scale = SCNVector3(2, 2, 2)
        #expect(drawn(rig.node) == [-1, 3, 0, 4])
        // Without them nothing is skinned, and the node moves its mesh.
        let bare = Rig(binds: nil)
        bare.node.position = SCNVector3(0, 3, 0)
        bare.bones[0].position = SCNVector3(2, 0, 0)
        #expect(drawn(bare.node) == [0, 2, 3, 5] && bare.skinner.boneInverseBindTransforms == nil)
    }

    @Test func normalsTurnWithTheBones() {
        let rig = Rig()
        rig.bones[0].eulerAngles = SCNVector3(0, Float.pi / 2, 0)
        rig.node.eulerAngles = SCNVector3(0.3, 0.2, 0.1)
        rig.node.scale = SCNVector3(1, 2, 3)
        let world = rig.node.sceneGraphNode.worldTransform.normalMatrix
        #expect(normals(rig.node).allSatisfy { close(world.transformDirection($0).normalized, SIMD3(1, 0, 0)) })
    }

    @Test func geometryChangesReachTheSkinner() {
        let rig = Rig()
        rig.bones[0].position = SCNVector3(2, 0, 0)
        let small = square(1)
        rig.node.geometry = small
        #expect(drawn(rig.node) == [2, 3, 0, 1] && rig.skinner.baseGeometry === small)
        // The skinner's own doesn't change what the node draws.
        rig.skinner.baseGeometry = square()
        #expect(drawn(rig.node) == [2, 3, 0, 1] && rig.node.geometry === small)
        small.materials = [SCNMaterial()]
        rig.node.poseGeometries()
        #expect(rig.node.sceneGraphNode.geometry?.materials.first === small.materials[0].sceneGraphMaterial)
        rig.node.skinner = nil
        #expect(drawn(rig.node) == [0, 1, 0, 1] && rig.node.sceneGraphNode.geometry === small.sceneGraphGeometry)
    }

    @Test func clonesHaveSkinnersOfTheirOwnOnTheSameBones() throws {
        let rig = Rig()
        rig.bones[0].position = SCNVector3(3, 0, 0)
        let clone = rig.node.clone()
        let skinner = try #require(clone.skinner)
        #expect(skinner !== rig.skinner && skinner.bones[0] === rig.bones[0])
        #expect(clone.sceneGraphNode.geometry !== rig.node.sceneGraphNode.geometry)
        #expect(drawn(clone) == [3, 5, 0, 2])
    }

    @Test func anotherSkeletonIsFollowedByItsNodesNames() {
        let rig = Rig(), other = rig.bones[0].clone()
        other.position = SCNVector3(-4, 0, 0)
        rig.scene.rootNode.addChildNode(other)
        rig.skinner.skeleton = other
        #expect(drawn(rig.node) == [-4, -2, 0, 2])
        #expect(rig.skinner.bones[0] === other && rig.skinner.bones[1] === other.childNodes[0])
    }

    @Test func theSkeletonIsTheBonesNearestSharedNode() {
        let top = SCNNode(), a = SCNNode(), b = SCNNode()
        top.addChildNode(a)
        top.addChildNode(b)
        func skeleton(_ bones: [SCNNode]) -> SCNNode? {
            SCNSkinner(baseGeometry: nil, bones: bones, boneInverseBindTransforms: nil,
                       boneWeights: SCNGeometrySource(semantic: .boneWeights, values: [1], componentsPerVector: 1),
                       boneIndices: SCNGeometrySource(semantic: .boneIndices, values: [0], componentsPerVector: 1)).skeleton
        }
        #expect(skeleton([b, a]) === top && skeleton([a, top]) === top && skeleton([SCNNode(), SCNNode()]) == nil)
    }

    @Test func raysHitTheMeshWhereItIsDrawn() throws {
        let rig = Rig()
        rig.bones[0].position = SCNVector3(3, 0, 0)
        let hits = rig.scene.rootNode.hitTestWithSegment(from: SCNVector3(3.5, 0.5, 10), to: SCNVector3(3.5, 0.5, -10))
        let hit = try #require(hits.first)
        #expect(hit.node === rig.node && hit.boneNode === rig.bones[0])
        #expect(close(hit.simdWorldCoordinates, SIMD3(3.5, 0.5, 0)))
        #expect(rig.scene.rootNode.hitTestWithSegment(from: SCNVector3(0.5, 0.5, 10), to: SCNVector3(0.5, 0.5, -10)).isEmpty)
    }

    @Test func bonesMovedByATransactionCarryTheMesh() {
        let rig = Rig()
        SCNTransaction.begin()
        SCNTransaction.animationDuration = 1
        rig.bones[0].position = SCNVector3(4, 0, 0)
        SCNTransaction.commit()
        rig.scene.sceneGraphScene.update(by: .milliseconds(500))
        #expect(rig.node.sceneGraphNode.geometry?.boundingBox.min.x == 2)
    }

    @Test func aStillMeshIsNotMadeAgain() throws {
        let rig = Rig()
        let key = try #require(rig.node.sceneGraphNode.geometry?.key)
        rig.scene.sceneGraphScene.update(by: .milliseconds(16))
        #expect(rig.node.sceneGraphNode.geometry?.key == key)
        rig.bones[0].position = SCNVector3(1, 0, 0)
        rig.scene.sceneGraphScene.update(by: .milliseconds(16))
        #expect(rig.node.sceneGraphNode.geometry?.key != key)
    }
}

/// Expected positions and normals are from Apple's SceneKit's pixels, as the skinner's are.
@Suite struct SCNMorpherTests {

    private func morphed(_ targets: [SCNGeometry], _ weights: [NSNumber], _ mode: SCNMorpherCalculationMode = .normalized) -> SCNNode {
        let node = SCNNode(geometry: square()), morpher = SCNMorpher()
        morpher.targets = targets
        morpher.weights = weights
        morpher.calculationMode = mode
        node.morpher = morpher
        return node
    }

    @Test func weightsFollowTheTargets() {
        let morpher = SCNMorpher()
        #expect(morpher.calculationMode == .normalized && !morpher.unifiesNormals && morpher.weights.isEmpty)
        morpher.targets = [square(name: "a"), square(name: "b")]
        #expect(morpher.weights == [0, 0])
        morpher.setWeight(0.5, forTargetAt: 1)
        morpher.setWeight(0.25, forTargetNamed: "a")
        morpher.setWeight(1, forTargetNamed: "none")
        morpher.setWeight(1, forTargetAt: 5)
        #expect(morpher.weights == [0.25, 0.5] && morpher.weight(forTargetNamed: "b") == 0.5)
        #expect(morpher.weight(forTargetNamed: "none") == 0 && morpher.weight(forTargetAt: 5) == 0)
        morpher.weights = [1]
        #expect(morpher.weights == [1, 0])
        morpher.weights = [1, 2, 3]
        morpher.targets = [square()]
        #expect(morpher.weights == [1, 2, 3])
    }

    @Test(arguments: [
        ([1, 0], 4, 6), ([0.5, 0], 3, 4), ([1, 1], 5, 9), ([0.5, 0.25], 3.25, 4.75), ([-0.5, 0], 1, 0),
    ] as [([Float], Float, Float)])
    func modesBlendAsTheirFormulasSay(weights: [Float], normalized: Float, additive: Float) {
        let targets = [square(4), square(3)], numbers = weights.map { NSNumber(value: $0) }
        #expect(drawn(morphed(targets, numbers)) == [0, normalized, 0, normalized])
        #expect(drawn(morphed(targets, numbers, .additive)) == [0, additive, 0, additive])
    }

    @Test func normalsBlendWhereTargetsHaveThem() {
        let slanted = SCNVector3(Float(3).squareRoot() / 2, 0, 0.5)
        func z(_ weight: NSNumber, _ mode: SCNMorpherCalculationMode, _ normal: SCNVector3?) -> Float {
            normals(morphed([square(normal: normal)], [weight], mode))[0].z
        }
        #expect(abs(z(1, .normalized, slanted) - 0.5) < 1e-3)
        #expect(abs(z(0.5, .normalized, slanted) - 0.866) < 1e-3)
        #expect(abs(z(1, .additive, slanted) - 0.866) < 1e-3)
        #expect(z(1, .normalized, nil) == 1 && z(1, .additive, nil) == 1)
    }

    @Test func unifiedNormalsAreTheBlendedFaces() {
        let node = morphed([square(corner: 2)], [1])
        #expect(normals(node).allSatisfy { $0 == SIMD3(0, 0, 1) })
        node.morpher?.unifiesNormals = true
        let made = normals(node)
        #expect(close(made[0], SIMD3(0, 0, 1)))
        #expect(close(made[3], SIMD3(-1, -1, 1).normalized))
        // Shared by a level triangle and a slanted one, by their areas.
        #expect(close(made[1], SIMD3(-4, -4, 8).normalized))
    }

    @Test func aTargetWithOtherVerticesDoesNothing() {
        let triangle = SCNGeometry(sources: [SCNGeometrySource(vertices: [SCNVector3(0, 0, 0), SCNVector3(4, 0, 0), SCNVector3(0, 4, 0)])], elements: nil)
        #expect(drawn(morphed([triangle], [1])) == [0, 2, 0, 2])
    }

    @Test func transactionsMoveWeightsSetOneByOne() throws {
        let scene = SCNScene(), node = morphed([square(4)], [1]), twin = SCNNode(geometry: square())
        let morpher = try #require(node.morpher)
        // Two nodes with one morpher don't move it on twice.
        twin.morpher = morpher
        scene.rootNode.addChildNode(node)
        scene.rootNode.addChildNode(twin)
        var completed = false
        SCNTransaction.begin()
        SCNTransaction.animationDuration = 1
        SCNTransaction.completionBlock = { completed = true }
        morpher.setWeight(0, forTargetAt: 0)
        SCNTransaction.commit()
        scene.sceneGraphScene.update(by: .milliseconds(500))
        #expect(morpher.weight(forTargetAt: 0) == 0 && node.presentation.morpher?.weight(forTargetAt: 0) == 0.5)
        #expect(drawn(node) == [0, 3, 0, 3] && drawn(twin) == [0, 3, 0, 3] && !completed)
        scene.sceneGraphScene.update(by: .milliseconds(600))
        #expect(drawn(node) == [0, 2, 0, 2] && completed)

        SCNTransaction.begin()
        SCNTransaction.animationDuration = 1
        morpher.weights = [1]
        SCNTransaction.commit()
        #expect(drawn(node) == [0, 4, 0, 4])
    }

    @Test func clonesHaveWeightsOfTheirOwn() throws {
        let node = morphed([square(4)], [1], .additive)
        node.morpher?.unifiesNormals = true
        let copy = try #require(node.clone().morpher)
        node.morpher?.setWeight(0.3, forTargetAt: 0)
        #expect(copy.weights == [1] && copy.calculationMode == .additive && copy.unifiesNormals)
        #expect(copy.targets[0] === node.morpher?.targets[0])
    }

    @Test func morphsBeforeSkinning() {
        let node = morphed([square(4)], [1]), bone = SCNNode()
        node.skinner = SCNSkinner(
            baseGeometry: node.geometry, bones: [bone], boneInverseBindTransforms: [move(0)],
            boneWeights: SCNGeometrySource(semantic: .boneWeights, values: [1, 1, 1, 1], componentsPerVector: 1),
            boneIndices: SCNGeometrySource(semantic: .boneIndices, values: [0, 0, 0, 0], componentsPerVector: 1))
        bone.position = SCNVector3(2, 0, 0)
        #expect(drawn(node) == [2, 6, 0, 4])
        let flat = node.flattenedClone()
        #expect(flat.skinner?.bones.first === bone && flat.morpher != nil && drawn(flat) == [2, 6, 0, 4])
    }
}

/// Skinned and morphed meshes read from files.
@Suite struct SCNFileRigTests {

    private func write(_ text: String, _ name: String) throws -> URL {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("SCNFileRigTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent(name)
        try text.write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    private var stage: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("SceneUSDTests/Fixtures/skinning.usda")
    }

    @Test func aStagesSkeletonIsNodesAsAppleReadsIt() throws {
        let root = try SCNScene(url: stage).rootNode
        let skeleton = try #require(root.childNode(withName: "Skeleton", recursively: true))
        #expect(skeleton.childNodes.map(\.name) == ["hip"])
        let hip = skeleton.childNodes[0]
        #expect(hip.childNodes.map(\.name) == ["knee", "tail"] && hip.childNodes[0].childNodes.map(\.name) == ["ankle"])
        let leg = try #require(root.childNode(withName: "Leg", recursively: true))
        #expect(leg.skinner?.bones.map(\.name) == ["hip", "knee", "ankle", "tail"])
        #expect(leg.skinner?.boneWeights.componentsPerVector == 2 && leg.skinner?.baseGeometry === leg.geometry)
        #expect(leg.geometry?.sources(for: .boneWeights).isEmpty == true)
        let face = try #require(root.childNode(withName: "Face", recursively: true))
        #expect(face.morpher?.targets.prefix(2).map(\.name) == ["Smile", "Blink"] && face.morpher?.weights == [0, 0, 0])
    }

    /// Where Apple's SceneKit draws the meshes with the joints set so, to its pixels' size.
    @Test func aStagesMeshesFollowItsJointsAsInApples() throws {
        let root = try SCNScene(url: stage).rootNode
        root.enumerateHierarchy { node, _ in node.removeAllAnimations() }
        func pose(_ name: String, _ position: SIMD3<Float>, _ angle: Float, _ axis: SIMD3<Float>) {
            let joint = root.childNode(withName: name, recursively: true)
            joint?.simdPosition = position
            joint?.sceneGraphNode.orientation = Quaternion(angle: angle, around: axis)
            joint?.simdScale = SIMD3(1, 1, 1)
        }
        pose("hip", SIMD3(1, 2, 3), 0.4, SIMD3(0, 0, 1))
        pose("knee", SIMD3(0, 1, 0), -0.7, SIMD3(1, 0, 0))
        pose("ankle", SIMD3(0, 1, 0.5), 0.9, SIMD3(0, 1, 0))
        pose("tail", SIMD3(1, 0, 0), 0.5, SIMD3(1, 1, 1))
        for (name, expected) in [
            ("Leg", [-0.08, 4.46, 2.30, 5.98]), ("Arm", [0.76, 1.60, 3.90, 5.08]), ("Tail", [1.40, 2.60, 2.90, 3.68]),
            ("Foot", [0.20, 0.56, 4.32, 4.76]), ("Face", [-1.48, 0.74, 4.88, 6.56]),
        ] as [(String, [Float])] {
            let node = try #require(root.childNode(withName: name, recursively: true))
            let found = drawn(node)
            #expect(zip(found, expected).allSatisfy { abs($0 - $1) <= 0.05 }, "\(name) \(found) \(expected)")
        }
    }

    /// The skinners draw what `USDSceneRuntime`, which is held to OpenUSD's results, makes of the same stage.
    @Test func aStagePlaysAsItsRuntimeDeformsIt() throws {
        let scene = try SCNScene(url: stage)
        let reference = try USDSceneDecoder(resourceLoader: nil).decodeScene([UInt8](Data(contentsOf: stage)))
        let runtime = try #require(reference.systems.compactMap { $0 as? USDSceneRuntime }.first)
        runtime.loops = false
        func points(_ node: Node?) -> [SIMD3<Float>] {
            guard let node else { return [] }
            return (node.geometry?.mesh.positions ?? []).map { node.worldTransform.transformPoint($0) }
        }
        let length = (runtime.endTimeCode - runtime.startTimeCode) / runtime.timeCodesPerSecond
        var compared = 0
        for step in 0..<4 {
            if step > 0 { scene.sceneGraphScene.update(by: .seconds(length / 5)) }
            runtime.time = length / 5 * Double(step)
            try runtime.apply(at: runtime.timeCode)
            for name in ["Arm", "Face", "Foot", "Leg", "Tail"] {
                let node = scene.rootNode.childNode(withName: name, recursively: true)
                let ours = points(node?.sceneGraphNode)
                let theirs = points(reference.rootNode.childNode(named: name))
                #expect(ours.count == theirs.count && !ours.isEmpty)
                // OpenUSD blends in the skeleton's space and SceneKit in the mesh's, which differ for weights that
                // don't add up to 1.
                let weights = node?.skinner?.boneWeights
                let size = weights?.componentsPerVector ?? 1
                let whole = (weights?.values ?? []).chunked(size).map { abs($0.reduce(0, +) - 1) < 1e-3 }
                #expect(whole.count == ours.count && whole.filter { !$0 }.count <= 1)
                #expect(zip(zip(ours, theirs), whole).allSatisfy { close($0.0, $0.1) || !$1 }, "\(name) at step \(step)")
                compared += ours.count
            }
        }
        #expect(compared > 0)
    }

    @Test func aGLTFFilesSkinAndShapesPlay() throws {
        func base64(_ floats: [Float]) -> Data { floats.withUnsafeBytes { Data($0) } }
        var bytes = Data()
        var views: [String] = []
        func view(_ data: Data) -> Int {
            views.append(#"{"buffer":0,"byteOffset":\#(bytes.count),"byteLength":\#(data.count)}"#)
            bytes.append(data)
            return views.count - 1
        }
        let position = view(base64([0, 0, 0, 1, 0, 0, 0, 1, 0]))
        let joints = view(Data([0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]))
        let weights = view(base64([1, 0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0]))
        let shape = view(base64([0, 0, 0, 1, 0, 0, 0, 0, 0]))
        let times = view(base64([0, 1]))
        let moves = view(base64([0, 0, 0, 4, 0, 0]))
        let amounts = view(base64([0, 1]))
        let json = """
        {"asset":{"version":"2.0"},"scene":0,"scenes":[{"nodes":[0,1]}],
        "nodes":[{"name":"Body","mesh":0,"skin":0},{"name":"Bone"}],
        "meshes":[{"primitives":[{"attributes":{"POSITION":0,"JOINTS_0":1,"WEIGHTS_0":2},"targets":[{"POSITION":3}]}],"extras":{"targetNames":["Wide"]}}],
        "skins":[{"joints":[1]}],
        "animations":[{"name":"Walk","samplers":[{"input":4,"output":5},{"input":4,"output":6}],
        "channels":[{"sampler":0,"target":{"node":1,"path":"translation"}},{"sampler":1,"target":{"node":0,"path":"weights"}}]}],
        "accessors":[{"bufferView":\(position),"componentType":5126,"count":3,"type":"VEC3","min":[0,0,0],"max":[1,1,0]},
        {"bufferView":\(joints),"componentType":5121,"count":3,"type":"VEC4"},{"bufferView":\(weights),"componentType":5126,"count":3,"type":"VEC4"},
        {"bufferView":\(shape),"componentType":5126,"count":3,"type":"VEC3","min":[0,0,0],"max":[1,0,0]},
        {"bufferView":\(times),"componentType":5126,"count":2,"type":"SCALAR","min":[0],"max":[1]},
        {"bufferView":\(moves),"componentType":5126,"count":2,"type":"VEC3"},{"bufferView":\(amounts),"componentType":5126,"count":2,"type":"SCALAR"}],
        "bufferViews":[\(views.joined(separator: ","))],
        "buffers":[{"byteLength":\(bytes.count),"uri":"data:application/octet-stream;base64,\(bytes.base64EncodedString())"}]}
        """
        let url = try write(json, "body.gltf")
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let scene = try SCNScene(url: url)
        var body: SCNNode?
        scene.rootNode.enumerateHierarchy { node, _ in if node.skinner != nil { body = node } }
        let node = try #require(body)
        #expect(node.skinner?.bones.map(\.name) == ["Bone"] && node.morpher?.targets.map(\.name) == ["Wide"])
        #expect(drawn(node) == [0, 1, 0, 1])
        #expect(scene.rootNode.childNodes.first?.animationKeys == ["Walk"])
        scene.sceneGraphScene.update(by: .milliseconds(500))
        #expect(drawn(node) == [2, 3.5, 0, 1])
        scene.rootNode.childNodes.first?.removeAllAnimations()
        let bone = try #require(scene.rootNode.childNode(withName: "Bone", recursively: true))
        bone.position = SCNVector3(0, 7, 0)
        #expect(drawn(node) == [0, 1.5, 7, 8])
    }
}

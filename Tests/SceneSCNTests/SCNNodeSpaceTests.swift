import Foundation
import Testing
@testable import SceneSCN
import SceneCore
import SceneGraph
#if canImport(simd)
import simd
#endif

private func close(_ a: SCNVector3, _ b: SCNVector3, _ tolerance: Float = 1e-3) -> Bool {
    let d: SIMD3<Float> = SIMD3(a) - SIMD3(b)
    return d.length <= tolerance
}

private func close(_ a: SCNVector4, _ b: SCNVector4, _ tolerance: Float = 1e-3) -> Bool {
    let d: SIMD4<Float> = SIMD4(a) - SIMD4(b)
    return (d * d).sum().squareRoot() <= tolerance
}

/// Whether a matrix has these elements, a column after another.
private func close(_ a: SCNMatrix4, _ elements: [Float], _ tolerance: Float = 1e-3) -> Bool {
    zip(Matrix4x4(a).columnMajorElements, elements).allSatisfy { abs($0 - $1) <= tolerance }
}

/// Nodes placed, turned and scaled within others. Expected values are those Apple's SceneKit gives for the same calls.
@Suite struct SCNNodeSpaceTests {

    let root = SCNNode(), a = SCNNode(), b = SCNNode(), other = SCNNode()
    let transform = SCNMatrix4Mult(SCNMatrix4MakeRotation(0.6, 1, 2, 3), SCNMatrix4MakeTranslation(1, -2, 0.5))
    let turn = SCNQuaternion(0, sin(Float(0.35)), 0, cos(Float(0.35)))

    init() {
        a.position = SCNVector3(1, 2, 3)
        a.eulerAngles = SCNVector3(0.3, 0.5, -0.2)
        a.scale = SCNVector3(2, 1, 0.5)
        b.position = SCNVector3(-1, 0.5, 2)
        b.eulerAngles = SCNVector3(-0.4, 0.1, 0.7)
        b.scale = SCNVector3(1, 3, 1)
        other.position = SCNVector3(4, 0, -1)
        other.eulerAngles = SCNVector3(0, 1.1, 0)
        other.scale = SCNVector3(1, 2, 4)
        root.addChildNode(a)
        a.addChildNode(b)
        root.addChildNode(other)
    }

    @Test func axesInTheScene() {
        // The uneven scale above skews the node, and Apple's axes then aren't quite as long as 1, where ours are.
        #expect(close(b.worldFront, SCNVector3(-0.1867, 0.0158, -0.9810), 0.04))
        #expect(close(b.worldUp, SCNVector3(-0.4184, 0.8950, 0.0997), 0.04))
        #expect(close(b.worldRight, SCNVector3(0.8799, 0.4299, -0.1586), 0.04))
        #expect(abs(b.simdWorldFront.length - 1) < 1e-5)
        let plain = SCNNode()
        #expect(close(plain.worldFront, SCNVector3(0, 0, -1)) && close(plain.worldUp, SCNVector3(0, 1, 0))
                && close(plain.worldRight, SCNVector3(1, 0, 0)))
    }

    @Test func vectorsConvertWithoutMoving() {
        let v = SCNVector3(1, 2, 3)
        #expect(close(b.convertVector(v, to: other), SCNVector3(-6.3207, 3.2112, -0.3424)))
        #expect(close(b.convertVector(v, to: nil), SCNVector3(-4.0878, 6.4224, 5.0118)))
        #expect(close(b.convertVector(v, from: other), SCNVector3(6.6599, -0.4930, 14.5983)))
        #expect(close(b.convertVector(v, from: nil), SCNVector3(1.0928, 0.2044, 5.0573)))
    }

    @Test func transformsConvert() {
        #expect(close(b.convertTransform(transform, to: other), [
            -0.2043, 0.7631, 0.0082, 0, -3.1851, 1.1443, -0.4563, 0, 0.0846, 0.0531, 0.1874, 0, -0.4610, -1.2919, 0.8644, 1,
        ]))
        #expect(close(b.convertTransform(transform, to: nil), [
            -0.0635, 1.5263, 0.1969, 0, -3.0716, 2.2886, 2.0106, 0, 0.7063, 0.1063, 0.2645, 0, 6.8722, -2.5838, 0.9791, 1,
        ]))
        #expect(close(b.convertTransform(transform, from: other), [
            0.5317, 0.5053, -2.8174, 0, 1.1717, 0.4077, 1.1578, 0, 1.2616, -0.6046, 5.0334, 0, 0.2297, -2.1704, -2.7573, 1,
        ]))
        #expect(close(b.convertTransform(transform, from: nil), [
            0.7166, 0.0855, 0.0194, 0, 0.2797, 0.3070, -0.2583, 0, -0.0611, -0.1650, 1.8515, 0, -1.2680, -1.0809, -4.9429, 1,
        ]))
    }

    @Test func rotatesAroundATarget() {
        let node = SCNNode()
        node.position = SCNVector3(2, 0, 0)
        root.addChildNode(node)
        node.rotate(by: turn, aroundTarget: SCNVector3(0, 0, 0))
        #expect(close(node.position, SCNVector3(1.5297, 0, -1.2884)))
        #expect(close(node.orientation, SCNVector4(0, 0.3429, 0, 0.9394)))

        b.rotate(by: turn, aroundTarget: SCNVector3(0.5, 1, -1))
        #expect(close(b.position, SCNVector3(0.9406, 1.5561, 3.4837)))
        #expect(close(b.orientation, SCNVector4(0.0569, 0.2877, 0.1234, 0.8547), 0.2))
    }

    @Test func rotatesInItsOwnSpace() {
        b.localRotate(by: turn)
        #expect(close(b.orientation, SCNVector4(-0.3092, 0.2934, 0.2544, 0.8681)))
        #expect(close(b.position, SCNVector3(-1, 0.5, 2)))
    }

    @Test func takesATransformInTheScene() {
        b.setWorldTransform(transform)
        #expect(close(b.position, SCNVector3(0.9480, -4.2809, -1.1470)))
        #expect(close(b.worldPosition, SCNVector3(1, -2, 0.5)))
        let node = SCNNode()
        root.addChildNode(node)
        node.setWorldTransform(transform)
        #expect(close(node.worldTransform, Matrix4x4(transform).columnMajorElements))
    }

    @Test func hintsAreKept() {
        #expect(a.movabilityHint == .fixed && a.focusBehavior == .none)
        a.movabilityHint = .movable
        a.focusBehavior = .focusable
        #expect(a.clone().movabilityHint == .movable && a.clone().focusBehavior == .focusable)
    }

    @Test func topLevelNamesAreTheNestedOnes() {
        let light = SCNLight()
        light.shadowMode = SCNShadowMode.deferred
        #expect(light.shadowMode == SCNLight.ShadowMode.deferred)
        let element = SCNGeometryElement(indices: [0, 1], primitiveType: SCNGeometryPrimitiveType.line)
        #expect(element.primitiveType == .line && element.primitiveCount == 1)
    }

    @Test func valuesHoldVectorsAndMatrices() {
        #expect(NSValue(scnMatrix4: transform).scnMatrix4Value == transform)
        #expect(NSValue(scnVector3: SCNVector3(1, 2, 3)).scnVector3Value == SCNVector3(1, 2, 3))
        #expect(NSValue(scnVector4: SCNVector4(1, 2, 3, 4)).scnVector4Value == SCNVector4(1, 2, 3, 4))
        #expect(NSValue(scnVector3: SCNVector3(1, 2, 3)).scnMatrix4Value == SCNMatrix4Identity)
    }
}

@Suite struct SCNPresentationTests {

    @Test func showsWhereATransactionHasGotTo() {
        let scene = SCNScene(), parent = SCNNode(), node = SCNNode()
        scene.rootNode.addChildNode(parent)
        parent.addChildNode(node)
        node.position = SCNVector3(1, 0, 0)
        SCNTransaction.begin()
        SCNTransaction.animationDuration = 1
        parent.position = SCNVector3(4, 0, 0)
        SCNTransaction.commit()
        scene.sceneGraphScene.update(by: .milliseconds(500))
        #expect(close(parent.position, SCNVector3(4, 0, 0)) && close(parent.presentation.position, SCNVector3(2, 0, 0)))
        // The node reads as it will end up in the scene too, and as a matrix.
        #expect(close(node.worldPosition, SCNVector3(5, 0, 0)) && close(node.presentation.worldPosition, SCNVector3(3, 0, 0)))
        #expect(close(SCNVector3(parent.simdTransform.translation), SCNVector3(4, 0, 0)))
        #expect(close(node.convertPosition(SCNVector3Zero, to: nil), SCNVector3(5, 0, 0)))
        scene.sceneGraphScene.update(by: .milliseconds(600))
        #expect(close(parent.presentation.position, SCNVector3(4, 0, 0)))
    }

    @Test func mirrorsTheNodeAndItsTree() {
        let parent = SCNNode(), node = SCNNode(geometry: SCNSphere(radius: 1))
        parent.addChildNode(node)
        node.name = "ball"
        node.opacity = 0.5
        let shown = node.presentation
        #expect(shown !== node && node.presentation === shown && shown.presentation === shown)
        #expect(shown.name == "ball" && shown.opacity == 0.5 && shown.geometry === node.geometry)
        #expect(shown.parent === parent.presentation && parent.presentation.childNodes.first === shown)
        #expect(parent.presentation.childNode(withName: "ball", recursively: true) === shown)
    }

    @Test func changingItDoesNothing() {
        let node = SCNNode(), other = SCNNode(), shown = node.presentation
        shown.position = SCNVector3(9, 9, 9)
        shown.transform = SCNMatrix4MakeTranslation(1, 1, 1)
        shown.name = "no"
        shown.isHidden = true
        shown.geometry = SCNSphere(radius: 1)
        shown.addChildNode(other)
        other.addChildNode(shown)
        shown.removeFromParentNode()
        #expect(node.position == SCNVector3Zero && node.name == nil && !node.isHidden && node.geometry == nil)
        #expect(node.childNodes.isEmpty && other.childNodes.isEmpty && other.parent == nil)
        // A copy of it is a node like any other.
        let copy = shown.clone()
        copy.position = SCNVector3(1, 0, 0)
        #expect(copy.position == SCNVector3(1, 0, 0) && node.position == SCNVector3Zero)
    }

    @Test func doesNotKeepTheNode() {
        weak var gone: SCNNode?
        do {
            let node = SCNNode()
            _ = node.presentation
            gone = node
        }
        #expect(gone == nil)
    }
}

/// Expected elements and bounds are those of Apple's `flattenedClone()`, once it has made the geometry. The vertices are
/// counted from ours, as its boxes share corners and ours don't.
@Suite struct SCNFlatteningTests {

    private func material(_ name: String?) -> SCNMaterial {
        let material = SCNMaterial()
        material.name = name
        return material
    }

    private func box(_ materials: [SCNMaterial], at x: Float = 0) -> SCNNode {
        let box = SCNBox(width: 1, height: 1, length: 1, chamferRadius: 0)
        box.materials = materials
        let node = SCNNode(geometry: box)
        node.position = SCNVector3(x, 0, 0)
        return node
    }

    @Test func mergesByMaterialInTheNodesSpace() throws {
        let node = SCNNode(), red = material("red"), blue = material("blue")
        node.name = "p"
        node.position = SCNVector3(5, 0, 0)
        node.scale = SCNVector3(2, 2, 2)
        let first = box([red], at: 1), second = box([blue], at: -1)
        second.scale = SCNVector3(1, 2, 1)
        node.addChildNode(first)
        node.addChildNode(second)
        let flat = node.flattenedClone()
        #expect(flat.name == "p" && flat.position == node.position && flat.scale == node.scale && flat.childNodes.isEmpty)
        let geometry = try #require(flat.geometry)
        #expect(geometry.materials.map(\.name) == ["blue", "red"])
        #expect(geometry.elements.map(\.primitiveCount) == [12, 12])
        #expect(geometry.sources(for: .vertex).first?.vectorCount == 72)
        #expect(close(geometry.boundingBox.min, SCNVector3(-1.5, -1, -0.5)) && close(geometry.boundingBox.max, SCNVector3(1.5, 1, 0.5)))
        #expect(node.childNodes.count == 2)
    }

    @Test func sharedMaterialsMakeOneElement() {
        let node = SCNNode(), red = material("red")
        for x in 0..<3 { node.addChildNode(box([red], at: Float(x))) }
        let geometry = node.flattenedClone().geometry
        #expect(geometry?.elements.map(\.primitiveCount) == [36] && geometry?.materials.count == 1)
    }

    @Test func eachFacesMaterialHasAnElement() {
        let node = SCNNode()
        node.addChildNode(box((0..<6).map { material("m\($0)") }))
        node.addChildNode(box([material("red"), material("blue")]))
        let geometry = node.flattenedClone().geometry
        #expect(geometry?.materials.map(\.name) == ["blue", "m0", "m1", "m2", "m3", "m4", "m5", "red"])
        #expect(geometry?.elements.map(\.primitiveCount) == [6, 2, 2, 2, 2, 2, 2, 6])
    }

    @Test func keepsTheNodesSettingsAndHiddenGeometry() {
        let node = box([material("red")])
        node.opacity = 0.5
        node.categoryBitMask = 4
        node.renderingOrder = 3
        node.castsShadow = false
        let hidden = box([material("blue")], at: 3), lamp = SCNNode()
        hidden.isHidden = true
        lamp.light = SCNLight()
        node.addChildNode(hidden)
        node.addChildNode(lamp)
        let flat = node.flattenedClone()
        #expect(flat.opacity == 0.5 && flat.categoryBitMask == 4 && flat.renderingOrder == 3 && !flat.castsShadow && flat.light == nil)
        #expect(flat.geometry.map { close($0.boundingBox.max, SCNVector3(3.5, 0.5, 0.5)) } == true)
    }

    @Test func fillsInMissingAttributesAndKeepsWinding() throws {
        let corners = SCNGeometrySource(vertices: [SCNVector3(0, 0, 0), SCNVector3(1, 0, 0), SCNVector3(0, 1, 0)])
        let triangle = SCNGeometry(sources: [corners], elements: [SCNGeometryElement(indices: [0, 1, 2], primitiveType: .triangles)])
        let line = SCNGeometry(sources: [corners], elements: [SCNGeometryElement(indices: [0, 1], primitiveType: .line)])
        let node = SCNNode(), mirrored = SCNNode(geometry: triangle)
        mirrored.scale = SCNVector3(-1, 1, 1)
        node.addChildNode(mirrored)
        node.addChildNode(box([material("red")]))
        node.addChildNode(SCNNode(geometry: line))
        let geometry = try #require(node.flattenedClone().geometry)
        #expect(geometry.sources.map(\.vectorCount) == [42, 42, 42])
        #expect(geometry.elements.map(\.primitiveCount).sorted() == [1, 1, 12])
        let element = try #require(geometry.elements.first { $0.primitiveType == .triangles && $0.primitiveCount == 1 })
        #expect(element.indices == [0, 1, 2])
        #expect(Array(geometry.sources(for: .vertex)[0].values[0..<9]) == [0, 0, 0, -1, 0, 0, 0, 1, 0])
    }

    @Test func aNodeWithoutGeometryGetsAnEmptyOne() {
        let node = SCNNode()
        node.addChildNode(SCNNode())
        #expect(node.flattenedClone().geometry?.elementCount == 0)
    }

    @Test func builtInShapesHaveSourcesAndElements() {
        let box = SCNBox(width: 1, height: 1, length: 1, chamferRadius: 0)
        #expect(box.sources(for: .vertex).first?.vectorCount == 36 && box.sources(for: .normal).count == 1)
        #expect(box.elements.reduce(0) { $0 + $1.primitiveCount } == 12 && box.element(at: 0).primitiveType == .triangles)
    }
}

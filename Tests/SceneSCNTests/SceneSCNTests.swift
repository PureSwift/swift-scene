import Foundation
import Testing
@testable import SceneSCN
import SceneCore
import SceneGraph
#if canImport(simd)
import simd
#endif

private func close(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ tolerance: Float = 1e-4) -> Bool {
    (a - b).length <= tolerance
}

private func close(_ a: SIMD4<Float>, _ b: SIMD4<Float>, _ tolerance: Float = 1e-4) -> Bool {
    ((a - b) * (a - b)).sum().squareRoot() <= tolerance
}

/// An sRGB colour, as a platform's colour type would give it.
private struct TestColor: SCNColorContents {
    var scnColorComponents: SIMD4<Float>
}

@Suite struct SCNNodeTreeTests {

    @Test func childrenMirrorTheSceneGraphTree() {
        let parent = SCNNode(), a = SCNNode(), b = SCNNode(), c = SCNNode()
        parent.addChildNode(a)
        parent.addChildNode(b)
        parent.insertChildNode(c, at: 1)
        #expect(parent.childNodes.map(ObjectIdentifier.init) == [a, c, b].map(ObjectIdentifier.init))
        #expect(parent.sceneGraphNode.children.map(ObjectIdentifier.init)
                == [a, c, b].map { ObjectIdentifier($0.sceneGraphNode) })
        #expect(c.parent === parent)

        // Adding a child elsewhere moves it.
        let other = SCNNode()
        other.addChildNode(c)
        #expect(parent.childNodes.count == 2)
        #expect(c.parent === other)
        #expect(c.sceneGraphNode.parent === other.sceneGraphNode)

        a.removeFromParentNode()
        #expect(parent.childNodes.map(ObjectIdentifier.init) == [ObjectIdentifier(b)])
        #expect(a.parent == nil && a.sceneGraphNode.parent == nil)

        // Re-adding a child moves it last.
        parent.addChildNode(a)
        parent.addChildNode(b)
        #expect(parent.childNodes.map(ObjectIdentifier.init) == [a, b].map(ObjectIdentifier.init))
    }

    @Test func addingAnAncestorDoesNothing() {
        let parent = SCNNode(), child = SCNNode()
        parent.addChildNode(child)
        child.addChildNode(parent)
        #expect(child.childNodes.isEmpty)
        #expect(parent.parent == nil)
    }

    @Test func enumerationVisitsDepthFirstAndStops() {
        let root = SCNNode(), a = SCNNode(), b = SCNNode(), a1 = SCNNode()
        for (node, name) in [(root, "root"), (a, "a"), (b, "b"), (a1, "a1")] { node.name = name }
        root.addChildNode(a)
        root.addChildNode(b)
        a.addChildNode(a1)
        var names: [String] = []
        root.enumerateHierarchy { node, _ in names.append(node.name ?? "") }
        #expect(names == ["root", "a", "a1", "b"])
        names = []
        root.enumerateChildNodes { node, stop in
            names.append(node.name ?? "")
            if node.name == "a1" { stop.pointee = true }
        }
        #expect(names == ["a", "a1"])
        #expect(root.childNode(withName: "a1", recursively: true) === a1)
        #expect(root.childNode(withName: "a1", recursively: false) == nil)
    }

    @Test func cloneSharesGeometryAndMaterials() {
        let box = SCNBox(width: 1, height: 1, length: 1, chamferRadius: 0)
        let material = SCNMaterial()
        box.materials = [material]
        let original = SCNNode(geometry: box)
        let child = SCNNode()
        child.simdPosition = SIMD3(1, 2, 3)
        original.addChildNode(child)

        let copy = original.clone()
        #expect(copy !== original)
        #expect(copy.geometry === box)
        #expect(copy.geometry?.firstMaterial === material)
        #expect(copy.childNodes.count == 1)
        #expect(copy.childNodes[0].simdPosition == SIMD3(1, 2, 3))
        #expect(copy.childNodes[0].sceneGraphNode !== child.sceneGraphNode)
        #expect(copy.sceneGraphNode.geometry === box.sceneGraphGeometry)
    }

    @Test func boundingBoxCoversChildren() {
        let holder = SCNNode()
        let box = SCNNode(geometry: SCNBox(width: 2, height: 1, length: 1, chamferRadius: 0))
        box.simdPosition = SIMD3(1, 0, 0)
        holder.addChildNode(box)
        let (low, high) = holder.boundingBox
        #expect(close(SIMD3(low), SIMD3(0, -0.5, -0.5)))
        #expect(close(SIMD3(high), SIMD3(2, 0.5, 0.5)))
    }
}

@Suite struct SCNNodeTransformTests {

    @Test func eulerAnglesReadBackAsSet() {
        let node = SCNNode()
        node.simdEulerAngles = SIMD3(0, 0, 0.3)
        node.simdEulerAngles.z -= 0.1
        #expect(abs(node.simdEulerAngles.z - 0.2) < 1e-6)
    }

    @Test func lookAtPointsTheLocalFrontAtTheTarget() {
        let parent = SCNNode()
        parent.simdEulerAngles = SIMD3(0, .pi / 3, 0)
        parent.simdPosition = SIMD3(1, 0, 0)
        let node = SCNNode()
        parent.addChildNode(node)
        node.simdPosition = SIMD3(0, 2, 5)
        let target = SIMD3<Float>(-3, -1, 2)
        node.simdLook(at: target, up: SIMD3(0, 1, 0), localFront: SCNNode.simdLocalFront)
        let toward = (target - node.simdWorldPosition).normalized
        #expect(close(node.simdWorldFront, toward))
        // The node's x axis stays level: the world's up was kept.
        #expect(abs(node.simdWorldRight.y) < 1e-4)

        // Another local front: +x points at the target instead.
        node.simdLook(at: target, up: SIMD3(0, 1, 0), localFront: SIMD3(1, 0, 0))
        #expect(close(node.simdWorldRight, toward))
    }

    @Test func localTranslateMovesAlongTheNodesAxes() {
        let node = SCNNode()
        node.simdOrientation = simd_quatf(angle: .pi / 2, axis: SIMD3(0, 1, 0))
        node.simdLocalTranslate(by: SIMD3(1, 0, 0))
        #expect(close(node.simdPosition, SIMD3(0, 0, -1)))
    }

    @Test func matrixFunctionsFollowSceneKitsOrder() {
        // Scale, then translate: the translation isn't scaled.
        let m = Matrix4x4(SCNMatrix4Mult(SCNMatrix4MakeScale(2, 2, 1), SCNMatrix4MakeTranslation(0.5, 0, 0)))
        #expect(close(m.transformPoint(SIMD3(1, 1, 0)), SIMD3(2.5, 2, 0)))
        let translation = SCNMatrix4MakeTranslation(1, 2, 3)
        #expect(translation.m41 == 1 && translation.m42 == 2 && translation.m43 == 3)
        #expect(SCNMatrix4IsIdentity(SCNMatrix4Mult(translation, SCNMatrix4Invert(translation))))
        let node = SCNNode()
        node.transform = translation
        #expect(node.simdPosition == SIMD3(1, 2, 3))
    }
}

@Suite struct SCNShadowTests {

    @Test func shadowSettingsReachTheLightAndCopy() throws {
        let light = SCNLight()
        // Apple's defaults.
        #expect(!light.castsShadow && light.shadowBias == 1 && light.maximumShadowDistance == 100)
        #expect(light.shadowColor as? SIMD4<Float> == SIMD4(0, 0, 0, 1))
        #expect(light.sceneGraphLight.descriptor.shadowMaximumDistance == 100)
        #expect(light.sceneGraphLight.descriptor.shadowOpacity == 1)
        light.shadowColor = SIMD4<Float>(1, 0, 0, 0.25)
        light.shadowBias = 2
        light.maximumShadowDistance = 30
        for light in [light, try #require(light.copy() as? SCNLight)] {
            let descriptor = light.sceneGraphLight.descriptor
            #expect(descriptor.shadowOpacity == 0.25 && descriptor.shadowDepthBias == 2)
            #expect(descriptor.shadowMaximumDistance == 30)
            #expect(light.shadowColor as? SIMD4<Float> == SIMD4(1, 0, 0, 0.25))
        }
        light.maximumShadowDistance = .infinity
        #expect(light.sceneGraphLight.descriptor.shadowMaximumDistance == 0 && light.maximumShadowDistance == .infinity)
    }

    @Test func clonesKeepWhetherTheyCastShadows() {
        let node = SCNNode()
        #expect(node.castsShadow)
        node.castsShadow = false
        #expect(!node.clone().castsShadow)
        #expect(!node.sceneGraphNode.clone().castsShadow)
    }
}

@Suite struct SCNGeometryTests {

    @Test func sourcesAndElementsMakeAMesh() {
        let vertices = [SCNVector3(0, 0, 0), SCNVector3(1, 0, 0), SCNVector3(0, 1, 0), SCNVector3(1, 1, 0)]
        let colors: [SIMD4<Float>] = [SIMD4(1, 0, 0, 1), SIMD4(0, 1, 0, 1), SIMD4(0, 0, 1, 1), SIMD4(1, 1, 1, 0.5)]
        let colorData = colors.withUnsafeBufferPointer { Data(buffer: $0) }
        let colorSource = SCNGeometrySource(data: colorData, semantic: .color, vectorCount: 4, usesFloatComponents: true,
                                            componentsPerVector: 4, bytesPerComponent: 4, dataOffset: 0,
                                            dataStride: MemoryLayout<SIMD4<Float>>.stride)
        let geometry = SCNGeometry(
            sources: [SCNGeometrySource(vertices: vertices),
                      SCNGeometrySource(textureCoordinates: [CGPoint(x: 0, y: 1), CGPoint(x: 1, y: 1), CGPoint(x: 0, y: 0), CGPoint(x: 1, y: 0)]),
                      colorSource],
            elements: [SCNGeometryElement(indices: [Int32(0), 1, 2], primitiveType: .triangles),
                       SCNGeometryElement(indices: [Int16(1), 3, 2], primitiveType: .triangles)])
        let mesh = geometry.sceneGraphGeometry.mesh
        #expect(mesh.vertexCount == 4)
        #expect(mesh.submeshes.map(\.range) == [0..<3, 3..<6])
        #expect(mesh.submeshes.map(\.materialIndex) == [0, 1])
        #expect(mesh.stream(.textureCoordinate(0))?.data == [0, 1, 1, 1, 0, 0, 1, 0])
        #expect(mesh.stream(.color)?.data == colors.flatMap { [$0.x, $0.y, $0.z, $0.w] })
        #expect(geometry.elementCount == 2)
    }

    @Test func boxHasSixFacesAndReshapes() {
        let box = SCNBox(width: 1, height: 2, length: 3, chamferRadius: 0)
        #expect(box.sceneGraphGeometry.mesh.submeshes.count == 6)
        box.width = 4
        #expect(box.sceneGraphGeometry.boundingBox.extents == SIMD3(4, 2, 3))
        #expect(box.firstMaterial != nil)
    }

    @Test func copySharesMaterialsUntilReplaced() throws {
        let box = SCNBox()
        let material = SCNMaterial()
        box.materials = [material]
        let copy = try #require(box.copy() as? SCNGeometry)
        #expect(copy.firstMaterial === material)
        copy.materials = [SCNMaterial()]
        #expect(box.firstMaterial === material)
        #expect(copy.sceneGraphGeometry.materials[0] !== material.sceneGraphMaterial)
    }
}

@Suite struct SCNMaterialTests {

    @Test func contentsBecomeLinearColoursScalarsAndImages() {
        let material = SCNMaterial()
        material.diffuse.contents = TestColor(scnColorComponents: SIMD4(0.5, 1, 0, 1))
        let diffuse = material.sceneGraphMaterial.descriptor.diffuse.contents
        guard case .color(let color) = diffuse else {
            Issue.record("Diffuse is \(diffuse)")
            return
        }
        #expect(close(color, SIMD4(0.21404, 1, 0, 1)))
        material.roughness.contents = 0.3
        #expect(material.sceneGraphMaterial.descriptor.roughness.contents == .scalar(0.3))
        let image = ImageBuffer(width: 1, height: 1, format: .rgba8, pixels: [255, 0, 0, 255])
        material.normal.contents = image
        #expect(material.sceneGraphMaterial.descriptor.normal.contents == .texture(.image(image)))
        #expect(material.normal.contents as? ImageBuffer == image)
    }

    /// As SceneKit does, a material blends when its diffuse image has pixels that aren't fully opaque.
    @Test func aDiffuseImageWithAlphaMakesTheMaterialTranslucent() {
        let material = SCNMaterial()
        #expect(!material.sceneGraphMaterial.descriptor.isTranslucent)
        material.diffuse.contents = ImageBuffer(width: 2, height: 1, format: .rgba8, pixels: [255, 255, 255, 255, 255, 255, 255, 255])
        #expect(!material.sceneGraphMaterial.descriptor.isTranslucent)
        material.diffuse.contents = ImageBuffer(width: 2, height: 1, format: .rgba8, pixels: [255, 255, 255, 255, 255, 255, 255, 40])
        #expect(material.sceneGraphMaterial.descriptor.isTranslucent)
        material.diffuse.contents = ImageBuffer(width: 1, height: 1, format: .rgb8, pixels: [255, 255, 255])
        #expect(!material.sceneGraphMaterial.descriptor.isTranslucent)
        // ARGB keeps its alpha first.
        let property = SCNMaterialProperty(contents: ImageBuffer(width: 1, height: 1, format: .argb8, pixels: [0, 255, 255, 255]))
        #expect(property.materialProperty.hasTranslucentImage)
    }

    @Test func samplingSettingsReachTheDescriptor() {
        let material = SCNMaterial()
        material.diffuse.wrapS = .repeat
        material.diffuse.mipFilter = .linear
        material.diffuse.maxAnisotropy = 4
        material.diffuse.contentsTransform = SCNMatrix4MakeScale(2, 3, 1)
        let property = material.sceneGraphMaterial.descriptor.diffuse
        #expect(property.sampler.wrapS == .repeat)
        #expect(property.sampler.wrapT == .clamp)
        #expect(property.sampler.mipFilter == .linear)
        #expect(property.sampler.maxAnisotropy == 4)
        #expect(property.contentsTransform == Matrix4x4(scale: SIMD3(2, 3, 1)))
    }

    @Test func multiplyTintsTheDiffuse() {
        let material = SCNMaterial()
        material.multiply.contents = TestColor(scnColorComponents: SIMD4(1, 1, 1, 1))
        #expect(material.sceneGraphMaterial.descriptor.diffuseFactor == SIMD4(1, 1, 1, 1))
        material.multiply.contents = SIMD4<Float>(1, 0, 0, 1)
        #expect(material.sceneGraphMaterial.descriptor.diffuseFactor == SIMD4(1, 0, 0, 1))
    }

    @Test func modelsBlendingAndModifiersMap() {
        let material = SCNMaterial()
        material.lightingModel = .constant
        material.blendMode = .add
        material.writesToDepthBuffer = false
        material.isDoubleSided = true
        material.shaderModifiers = [.geometry: "_geometry.position.x += 1.0;"]
        let descriptor = material.sceneGraphMaterial.descriptor
        #expect(descriptor.lightingModel == .unlit)
        #expect(material.lightingModel == .constant)
        #expect(descriptor.blendMode == .add)
        #expect(!descriptor.writesToDepthBuffer)
        #expect(descriptor.isDoubleSided)
        #expect(descriptor.shaderModifiers == [.geometry: "_geometry.position.x += 1.0;"])
        #expect(material.shaderModifiers?[.geometry] == "_geometry.position.x += 1.0;")
    }

    @Test func copyIsIndependent() throws {
        let material = SCNMaterial()
        material.diffuse.contents = TestColor(scnColorComponents: SIMD4(1, 0, 0, 1))
        material.diffuse.wrapS = .repeat
        let copy = try #require(material.copy() as? SCNMaterial)
        #expect(copy.sceneGraphMaterial !== material.sceneGraphMaterial)
        #expect(copy.sceneGraphMaterial.descriptor == material.sceneGraphMaterial.descriptor)
        #expect(copy.diffuse.wrapS == .repeat)
        copy.multiply.contents = SIMD4<Float>(0, 1, 0, 1)
        #expect(material.sceneGraphMaterial.descriptor.diffuseFactor == SIMD4(1, 1, 1, 1))
        #expect(copy.sceneGraphMaterial.descriptor.diffuseFactor == SIMD4(0, 1, 0, 1))
    }
}

@Suite struct SCNSceneTests {

    private func image(_ width: Int, _ height: Int, _ color: [UInt8] = [255, 255, 255, 255]) -> ImageBuffer {
        ImageBuffer(width: width, height: height, format: .rgba8, pixels: Array(repeatElement(color, count: width * height).joined()))
    }

    @Test func lightingEnvironmentTakesWhatSceneKitTakesAsACubeMap() throws {
        let scene = SCNScene()
        let property = scene.lightingEnvironment
        #expect(scene.sceneGraphScene.lightingEnvironment == nil)
        // Latitude and longitude, a row, a column and six faces light; a colour, other images and five faces don't.
        for contents in [image(4, 2), image(12, 2), image(2, 12), Array(repeating: image(2, 2), count: 6)] as [Any] {
            property.contents = contents
            #expect(scene.sceneGraphScene.lightingEnvironment != nil)
        }
        for contents in [SIMD4<Float>(1, 1, 1, 1), image(2, 2), image(4, 3), Array(repeating: image(2, 2), count: 5),
                         "no such file"] as [Any] {
            property.contents = contents
            #expect(scene.sceneGraphScene.lightingEnvironment == nil)
        }
        // It's no node, for SceneKit code or beneath it.
        #expect(scene.sceneGraphScene.rootNode.children.isEmpty)
    }

    @Test func lightingEnvironmentKeepsItsMapWhileItsSettingsChange() throws {
        let scene = SCNScene()
        let property = scene.lightingEnvironment
        property.contents = image(4, 2)
        let first = try #require(scene.sceneGraphScene.lightingEnvironment)
        property.intensity = 1.5
        property.contentsTransform = SCNMatrix4MakeRotation(1, 0, 1, 0)
        let second = try #require(scene.sceneGraphScene.lightingEnvironment)
        #expect(second.map == first.map && second.intensity == 1.5 && second.rotation == first.rotation)
        // The same image behind the scene is the same map, which the transform does turn.
        scene.background.contents = image(4, 2)
        scene.background.contentsTransform = SCNMatrix4MakeRotation(1, 0, 1, 0)
        let skybox = try #require(scene.sceneGraphScene.skybox)
        #expect(skybox.map == first.map && skybox.rotation != first.rotation)
        scene.background.contents = nil
        #expect(scene.sceneGraphScene.skybox == nil)
        #expect(scene.sceneGraphScene.lightingEnvironment?.map == first.map)
    }

    @Test func anImageThatIsNoCubeMapIsAFlatBackground() {
        let scene = SCNScene()
        scene.background.contents = image(4, 3)
        #expect(scene.sceneGraphScene.skybox == nil)
        #expect(scene.sceneGraphScene.background.contents == .texture(.image(image(4, 3))))
        scene.background.contents = "no such file"
        #expect(scene.sceneGraphScene.background.contents == .none)
        // A scene made elsewhere has its background read too.
        let made = Scene()
        made.background = .texture(.image(image(4, 2)))
        #expect(SCNScene(wrapping: made).sceneGraphScene.skybox != nil)
    }

    @Test func backgroundReachesTheScene() {
        let scene = SCNScene()
        scene.background.contents = TestColor(scnColorComponents: SIMD4(1, 1, 1, 1))
        #expect(scene.sceneGraphScene.background.contents == .color(SIMD4(1, 1, 1, 1)))
    }

    @Test func readsAUSDStageWithItsUnits() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("SceneSCNTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("cube.usda")
        try """
        #usda 1.0
        (
            metersPerUnit = 0.01
            upAxis = "Y"
        )

        def Xform "Holder"
        {
            double3 xformOp:translate = (100, 0, 0)
            uniform token[] xformOpOrder = ["xformOp:translate"]

            def Cube "Box"
            {
                double size = 100
            }
        }
        """.write(to: url, atomically: true, encoding: .utf8)
        let scene = try SCNScene(url: url)
        let holder = try #require(scene.rootNode.childNode(withName: "Holder", recursively: false))
        // Centimetres become metres on the top-level node, as SceneKit reads them.
        #expect(close(holder.simdWorldPosition, SIMD3(1, 0, 0)))
        let (low, high) = scene.rootNode.boundingBox
        #expect(close(SIMD3(high) - SIMD3(low), SIMD3(1, 1, 1)))
        let box = try #require(holder.childNode(withName: "Box", recursively: false))
        #expect(box.geometry != nil)
        #expect(box.geometry?.sceneGraphGeometry === box.sceneGraphNode.geometry)
    }

    @Test func playersMoveOnWithTheScene() {
        var poses: [TimeInterval] = []
        let animation = SCNAnimation(duration: 1) { poses.append($0) }
        animation.repeatCount = 2
        let player = SCNAnimationPlayer(animation: animation)
        let scene = SCNScene()
        let node = SCNNode()
        scene.rootNode.addChildNode(node)
        node.addAnimationPlayer(player, forKey: "walk")
        #expect(node.animationKeys == ["walk"])
        #expect(node.animationPlayer(forKey: "walk") === player)

        player.play()
        player.speed = 2
        scene.sceneGraphScene.update(by: .milliseconds(250))
        #expect(poses == [0, 0.5])
        // Past the second pass: it ends, back at the start.
        scene.sceneGraphScene.update(by: .seconds(1))
        #expect(poses.last == 0)
        #expect(!player.isPlaying)

        player.play()
        node.isPaused = true
        scene.sceneGraphScene.update(by: .milliseconds(250))
        #expect(poses.last == 0)
    }
}

import Foundation
import Testing
@testable import SceneSCN
import SceneCore
import SceneGraph
#if canImport(simd)
import simd
#endif

private func close(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ tolerance: Float = 1e-3) -> Bool {
    (a - b).length <= tolerance
}

/// A scene seen by a camera at z = 10 looking down -z, in a 200 × 100 point view.
private struct Stage {
    let scene = SCNScene()
    let camera = SCNNode()
    let view: SCNView

    init() {
        camera.camera = SCNCamera()
        camera.simdPosition = SIMD3(0, 0, 10)
        scene.rootNode.addChildNode(camera)
        view = SCNView(frame: CGRect(x: 0, y: 0, width: 200, height: 100), renderer: SCNRenderer(backend: HeadlessRenderBackend()))
        view.scene = scene
        view.pointOfView = camera
    }

    @discardableResult
    func add(_ geometry: SCNGeometry, at position: SIMD3<Float>, name: String) -> SCNNode {
        let node = SCNNode(geometry: geometry)
        node.name = name
        node.simdPosition = position
        scene.rootNode.addChildNode(node)
        return node
    }

    static let center = CGPoint(x: 100, y: 50)
}

private func box() -> SCNBox {
    SCNBox(width: 1, height: 1, length: 1, chamferRadius: 0)
}

@Suite struct SCNProjectionTests {

    @Test func projectsToTheViewAndBack() {
        let stage = Stage()
        let center = stage.view.projectPoint(SCNVector3(0, 0, 0))
        #expect(abs(center.x - 100) < 1e-3 && abs(center.y - 50) < 1e-3)
        #expect(center.z > 0 && center.z < 1)

        // Up in the scene is up the view: toward its top, where y is smaller.
        let above = stage.view.projectPoint(SCNVector3(0, 1, 0))
        #expect(above.y < 50)
        let right = stage.view.projectPoint(SCNVector3(1, 0, 0))
        #expect(right.x > 100)

        let back = stage.view.unprojectPoint(above)
        #expect(close(SIMD3(back), SIMD3(0, 1, 0)))
    }

    @Test func depthsRunFromTheNearPlaneToTheFar() {
        let stage = Stage()
        let lens = stage.camera.camera!
        let near = stage.view.unprojectPoint(SCNVector3(100, 50, 0))
        let far = stage.view.unprojectPoint(SCNVector3(100, 50, 1))
        #expect(close(SIMD3(near), SIMD3(0, 0, 10 - Float(lens.zNear))))
        #expect(close(SIMD3(far), SIMD3(0, 0, 10 - Float(lens.zFar)), 1e-1))
    }

    @Test func aRendererProjectsOnItsLastFrame() {
        let stage = Stage()
        let renderer = SCNRenderer(backend: HeadlessRenderBackend())
        renderer.scene = stage.scene
        renderer.pointOfView = stage.camera
        renderer.render(atTime: 0, viewport: CGRect(x: 0, y: 0, width: 64, height: 64))
        let center = renderer.projectPoint(SCNVector3(0, 0, 0))
        #expect(abs(center.x - 32) < 1e-3 && abs(center.y - 32) < 1e-3)
    }

    @Test func frustumQueries() {
        let stage = Stage()
        let seen = stage.add(box(), at: .zero, name: "seen")
        let behind = stage.add(box(), at: SIMD3(0, 0, 20), name: "behind")
        #expect(stage.view.isNode(seen, insideFrustumOf: stage.camera))
        #expect(!stage.view.isNode(behind, insideFrustumOf: stage.camera))
        #expect(stage.view.nodesInsideFrustum(of: stage.camera).map(\.name) == ["seen"])
    }
}

@Suite struct SCNHitTestTests {

    @Test func hitsTheNearestFaceUnderAPoint() throws {
        let stage = Stage()
        let node = stage.add(box(), at: .zero, name: "box")
        let results = stage.view.hitTest(Stage.center)
        #expect(results.count == 1)
        let hit = try #require(results.first)
        #expect(hit.node === node)
        #expect(close(hit.simdWorldCoordinates, SIMD3(0, 0, 0.5)))
        #expect(close(hit.simdLocalCoordinates, SIMD3(0, 0, 0.5)))
        #expect(close(hit.simdWorldNormal, SIMD3(0, 0, 1)))
        #expect(hit.simdModelTransform == node.simdWorldTransform)
    }

    @Test func missesEmptySpace() {
        let stage = Stage()
        stage.add(box(), at: .zero, name: "box")
        #expect(stage.view.hitTest(CGPoint(x: 5, y: 5)).isEmpty)
    }

    @Test func searchModesAndBackFaces() {
        let stage = Stage()
        stage.add(box(), at: SIMD3(0, 0, 0), name: "front")
        stage.add(box(), at: SIMD3(0, 0, -3), name: "back")

        let all = stage.view.hitTest(Stage.center, options: [.searchMode: SCNHitTestSearchMode.all])
        #expect(all.map(\.node.name) == ["front", "back"])

        let throughBackFaces = stage.view.hitTest(Stage.center, options: [
            .searchMode: SCNHitTestSearchMode.all.rawValue,
            .backFaceCulling: false,
        ])
        #expect(throughBackFaces.map(\.node.name) == ["front", "front", "back", "back"])
        #expect(zip(throughBackFaces, throughBackFaces.dropFirst()).allSatisfy {
            $0.simdWorldCoordinates.z >= $1.simdWorldCoordinates.z
        })

        let any = stage.view.hitTest(Stage.center, options: [.firstFoundOnly: true])
        #expect(any.count == 1)
    }

    @Test func optionsFilterNodes() {
        let stage = Stage()
        let front = stage.add(box(), at: SIMD3(0, 0, 0), name: "front")
        let back = stage.add(box(), at: SIMD3(0, 0, -3), name: "back")

        front.isHidden = true
        #expect(stage.view.hitTest(Stage.center).first?.node === back)
        #expect(stage.view.hitTest(Stage.center, options: [.ignoreHiddenNodes: false]).first?.node === front)
        front.isHidden = false

        back.categoryBitMask = 2
        #expect(stage.view.hitTest(Stage.center, options: [.categoryBitMask: 2]).first?.node === back)

        #expect(stage.view.hitTest(Stage.center, options: [.rootNode: back]).first?.node === back)
        #expect(stage.view.hitTest(Stage.center, options: [.rootNode: stage.scene.rootNode, .ignoreChildNodes: true]).isEmpty)
    }

    @Test func clippingToTheCamerasRange() {
        let stage = Stage()
        stage.camera.camera?.zFar = 5
        stage.add(box(), at: .zero, name: "beyond")
        #expect(stage.view.hitTest(Stage.center).isEmpty)
        #expect(stage.view.hitTest(Stage.center, options: [.clipToZRange: false]).count == 1)
    }

    @Test func boundingBoxesStandInForGeometry() throws {
        let stage = Stage()
        stage.add(SCNSphere(radius: 1), at: .zero, name: "ball")
        // Off the sphere, but inside its bounding box.
        let corner = stage.view.projectPoint(SCNVector3(0.9, 0.9, 1))
        let point = CGPoint(x: CGFloat(corner.x), y: CGFloat(corner.y))
        #expect(stage.view.hitTest(point).isEmpty)
        let hit = try #require(stage.view.hitTest(point, options: [.boundingBoxOnly: true]).first)
        #expect(close(hit.simdLocalNormal, SIMD3(0, 0, 1)))
        #expect(abs(hit.simdWorldCoordinates.z - 1) < 1e-3)
    }

    @Test func textureCoordinatesAndScaledNormals() throws {
        let stage = Stage()
        let plane = stage.add(SCNPlane(width: 2, height: 2), at: .zero, name: "plane")
        plane.simdScale = SIMD3(4, 1, 1)
        let hit = try #require(stage.view.hitTest(Stage.center).first)
        let uv = hit.textureCoordinates(withMappingChannel: 0)
        #expect(abs(uv.x - 0.5) < 1e-3 && abs(uv.y - 0.5) < 1e-3)
        #expect(hit.textureCoordinates(withMappingChannel: 3) == .zero)
        #expect(close(hit.simdWorldNormal, SIMD3(0, 0, 1)))
    }

    @Test func segmentsHitNodesBelow() throws {
        let scene = SCNScene()
        let parent = SCNNode()
        parent.simdPosition = SIMD3(10, 0, 0)
        scene.rootNode.addChildNode(parent)
        let child = SCNNode(geometry: box())
        child.simdPosition = SIMD3(0, 0, -2)
        parent.addChildNode(child)

        // In the parent's space: down its -z, through the child.
        let hits = parent.hitTestWithSegment(from: SCNVector3(0, 0, 0), to: SCNVector3(0, 0, -5))
        let hit = try #require(hits.first)
        #expect(hit.node === child)
        #expect(close(hit.simdWorldCoordinates, SIMD3(10, 0, -1.5)))

        // A segment that stops short meets nothing.
        #expect(parent.hitTestWithSegment(from: SCNVector3(0, 0, 0), to: SCNVector3(0, 0, -1)).isEmpty)
        let both = parent.hitTestWithSegment(
            from: SCNVector3(0, 0, 0), to: SCNVector3(0, 0, -5),
            options: [SCNHitTestOption.searchMode.rawValue: SCNHitTestSearchMode.all.rawValue,
                      SCNHitTestOption.backFaceCulling.rawValue: false]
        )
        #expect(both.count == 2)
    }
}

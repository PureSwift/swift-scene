import Testing
import SceneCore
import SceneGraph

@Suite struct OrbitCameraTests {

    @Test func orbitPreservesDistanceAndPointsAtTarget() {
        var orbit = OrbitCamera(target: SIMD3(1, 2, 3), distance: 10)
        let node = Node()
        orbit.drag(dx: 40, dy: -20)
        orbit.apply(to: node)
        #expect(abs((node.position - orbit.target).length - 10) < 0.001)
        #expect(((-node.worldTransform.columns.2.xyz).normalized - (orbit.target - node.position).normalized).length < 0.001)
    }

    @Test func flyLooksInPlaceAndMovesAlongView() {
        var orbit = OrbitCamera(target: .zero, distance: 5)
        let node = Node()
        orbit.apply(to: node)
        let eye = node.position
        orbit.look(dx: 35, dy: -12)
        orbit.apply(to: node)
        #expect((node.position - eye).length < 0.0001)
        let direction = -orbit.offset
        orbit.move(forward: 1, right: 0, up: 0, seconds: 0.5)
        orbit.apply(to: node)
        #expect((node.position - eye - direction * 2.5).length < 0.0001)
    }

    @Test func pitchStopsShortOfThePoles() {
        var orbit = OrbitCamera()
        orbit.drag(dx: 0, dy: 10_000)
        #expect(orbit.pitch == 1.5)
        orbit.drag(dx: 0, dy: -20_000)
        #expect(orbit.pitch == -1.5)
    }

    @Test func zoomMovesNearerForPositiveAmounts() {
        var orbit = OrbitCamera(distance: 10)
        orbit.zoom(1)
        #expect(abs(orbit.distance - 9) < 0.0001)
        orbit.zoom(-1)
        #expect(abs(orbit.distance - 10) < 0.0001)
    }

    @Test func framingCentresOnTheGeometry() {
        let root = Node {
            Node(geometry: .box(width: 2, height: 2, length: 2)).positioned(at: SIMD3(4, 0, 0))
        }
        let orbit = OrbitCamera(framing: root)
        #expect((orbit.target - SIMD3(4, 0, 0)).length < 0.001)
        #expect(orbit.distance > 0)
        #expect(orbit.position == orbit.target + orbit.offset * orbit.distance)
    }

    @Test func framingNothingGivesTheDefaultOrbit() {
        #expect(OrbitCamera(framing: Node()) == OrbitCamera())
    }
}

@Suite struct AddChildrenTests {

    @Test func addsBuiltChildrenToAnExistingNode() {
        let scene = Scene()
        let showsMarker = true
        let returned = scene.rootNode.addChildren {
            Node(name: "floor", geometry: .plane(width: 10, height: 10))
            for index in 0..<3 {
                Node(name: "box \(index)", geometry: .box())
            }
            if showsMarker {
                Node(name: "marker")
            }
        }
        #expect(returned === scene.rootNode)
        #expect(scene.rootNode.children.map(\.name) == ["floor", "box 0", "box 1", "box 2", "marker"])
        #expect(scene.rootNode.children.allSatisfy { $0.parent === scene.rootNode })
    }

    @Test func appendsAfterExistingChildren() {
        let node = Node {
            Node(name: "first")
        }
        node.addChildren {
            Node(name: "second")
        }
        #expect(node.children.map(\.name) == ["first", "second"])
    }
}

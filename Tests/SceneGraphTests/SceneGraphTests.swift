import Testing
import SceneCore
@testable import SceneGraph

private func isClose(_ a: SIMD3<Float>, _ b: SIMD3<Float>, tolerance: Float = 1e-4) -> Bool {
    abs(a.x - b.x) <= tolerance && abs(a.y - b.y) <= tolerance && abs(a.z - b.z) <= tolerance
}

@Suite struct NodeTests {

    @Test func worldTransformComposesParents() {
        let parent = Node().positioned(at: SIMD3(10, 0, 0))
        parent.eulerAngles = SIMD3(0, .pi / 2, 0)
        let child = Node().positioned(at: SIMD3(1, 0, 0))
        parent.addChild(child)
        #expect(isClose(child.worldPosition, SIMD3(10, 0, -1)))
        #expect(isClose(child.convertPosition(.zero, to: parent), SIMD3(1, 0, 0)))
        #expect(isClose(parent.convertPosition(SIMD3(10, 0, -1), from: nil), SIMD3(1, 0, 0)))
    }

    @Test func addingMovesIntoParentsStore() {
        let root = Node(), branch = Node(), leaf = Node()
        branch.addChild(leaf)
        let oldStore = branch.store
        root.addChild(branch)
        #expect(branch.store === root.store)
        #expect(leaf.store === root.store)
        #expect(oldStore.entityCount == 0)
        #expect(root.store[Parent.self, leaf.entity]?.entity == branch.entity)
        #expect(root.store[Parent.self, branch.entity]?.entity == root.entity)
    }

    @Test func reparentingAndCycles() {
        let a = Node(name: "a"), b = Node(name: "b"), c = Node(name: "c")
        a.addChild(b)
        b.addChild(c)
        c.addChild(a)
        #expect(a.parent == nil)
        a.addChild(c)
        #expect(c.parent === a)
        #expect(b.children.isEmpty)
        #expect(a.childNode(named: "c") === c)
        c.removeFromParent()
        #expect(a.children.map(\.name) == ["b"])
        #expect(a.store[Parent.self, c.entity] == nil)
    }

    @Test func releasedNodesFreeTheirEntities() {
        let root = Node()
        do {
            let child = Node()
            root.addChild(child)
            #expect(root.store.entityCount == 2)
            child.removeFromParent()
        }
        #expect(root.store.entityCount == 1)
    }

    /// Apple's SceneKit ends with the same angles.
    @Test func turningByEulerAnglesAddsThem() {
        let scene = Scene(), node = Node()
        scene.rootNode.addChild(node)
        node.eulerAngles = SIMD3(0.2, 0.5, -0.3)
        node.runAction(.rotate(byEulerAngles: SIMD3(-0.4, 0.1, 0.7), duration: .milliseconds(100)))
        for _ in 0..<8 { scene.update(by: .milliseconds(16)) }
        #expect((node.orientation.eulerAngles - SIMD3(-0.2, 0.6, 0.4)).length < 1e-4)
    }

    @Test func eulerAnglesReadBackAsSet() {
        let node = Node()
        node.eulerAngles = SIMD3(0, .pi / 2, 0)
        #expect(node.eulerAngles == SIMD3(0, .pi / 2, 0))
        node.orientation = Quaternion(angle: .pi / 2, around: SIMD3(0, 1, 0))
        #expect(abs(node.eulerAngles.y + .pi / 2) < 1e-4)
    }

    @Test func settingTransformDecomposes() {
        let node = Node()
        node.transform = Matrix4x4(translation: SIMD3(1, 2, 3)) * Matrix4x4(scale: SIMD3(2, 2, 2))
        #expect(node.position == SIMD3(1, 2, 3))
        #expect(isClose(node.scale, SIMD3(2, 2, 2)))
    }

    @Test func builderMakesTree() {
        let showsMoon = true
        let scene = Scene {
            Node(name: "earth", geometry: .sphere()) {
                if showsMoon {
                    Node(name: "moon", geometry: .sphere(radius: 0.1)).positioned(at: SIMD3(2, 0, 0))
                }
            }
            for i in 0..<3 {
                Node(name: "star \(i)")
            }
        }
        #expect(scene.rootNode.children.count == 4)
        #expect(scene.rootNode.childNode(named: "moon")?.parent?.name == "earth")
        #expect(scene.rootNode.childNode(named: "moon")?.store === scene.store)
    }

    @Test func cloneSharesGeometry() {
        let original = Node(name: "n", geometry: .box()) {
            Node(name: "child")
        }
        original.position = SIMD3(1, 2, 3)
        let copy = original.clone()
        #expect(copy !== original)
        #expect(copy.geometry === original.geometry)
        #expect(copy.position == SIMD3(1, 2, 3))
        #expect(copy.childNode(named: "child") !== original.childNode(named: "child"))
    }
}

@Suite struct PrimitiveTests {

    @Test(arguments: [
        (Primitive.box(width: 1, height: 2, length: 3), 6),
        (.box(width: 1, height: 2, length: 3, chamferRadius: 0.2), 6),
        (.sphere(radius: 1, segmentCount: 12), 1),
        (.plane(width: 1, height: 1), 1),
        (.plane(width: 2, height: 1, cornerRadius: 0.3), 1),
        (.horizontalPlane(width: 2, length: 1, cornerRadius: 0.3), 1),
        (.floor(), 1),
        (.cylinder(radius: 1, height: 1, radialSegmentCount: 8), 3),
        (.cone(topRadius: 0, bottomRadius: 1, height: 1, radialSegmentCount: 8), 3),
        (.tube(innerRadius: 0.5, outerRadius: 1, height: 1, radialSegmentCount: 8), 4),
        (.torus(ringRadius: 1, pipeRadius: 0.25, ringSegmentCount: 8, pipeSegmentCount: 6), 1),
        (.pyramid(width: 1, height: 1, length: 1), 5),
        (.capsule(capRadius: 0.5, height: 2, radialSegmentCount: 8, capSegmentCount: 4), 1),
    ])
    func submeshesAndStreams(_ primitive: Primitive, submeshCount: Int) {
        let mesh = primitive.makeMesh()
        #expect(mesh.submeshes.count == submeshCount)
        #expect(mesh.vertexCount % 3 == 0)
        #expect(mesh.stream(.normal)?.vertexCount == mesh.vertexCount)
        #expect(mesh.stream(.textureCoordinate(0))?.vertexCount == mesh.vertexCount)
        #expect(mesh.submeshes.last?.range.upperBound == mesh.vertexCount)
    }

    @Test(arguments: [
        Primitive.box(width: 1, height: 2, length: 3),
        .box(width: 1, height: 2, length: 3, chamferRadius: 0.2, chamferSegmentCount: 3),
        .sphere(radius: 1, segmentCount: 16),
        .cylinder(radius: 1, height: 2, radialSegmentCount: 16),
        .pyramid(width: 1, height: 1, length: 1),
        .capsule(capRadius: 0.5, height: 2, radialSegmentCount: 16, capSegmentCount: 6),
    ])
    func trianglesFaceOutward(_ primitive: Primitive) {
        let mesh = primitive.makeMesh()
        let positions = mesh.positions
        let center = mesh.bounds.center
        for submesh in mesh.submeshes {
            for t in mesh.triangles(in: submesh) {
                let a = positions[t.x], b = positions[t.y], c = positions[t.z]
                let normal = (b - a).cross(c - a)
                // Degenerate triangles at a sphere's poles have no facing.
                guard normal.length > 1e-6 else { continue }
                #expect(normal.dot((a + b + c) / 3 - center) > 0)
            }
        }
    }

    @Test("A chamfered box keeps its size, rounds its edges and corners by the radius, and its normals point out")
    func roundedBox() throws {
        let radius: Float = 0.25
        let mesh = MeshBuffer.box(width: 1, height: 2, length: 3, chamferRadius: radius, chamferSegmentCount: 4)
        #expect(isClose(mesh.bounds.min, SIMD3(-0.5, -1, -1.5)) && isClose(mesh.bounds.max, SIMD3(0.5, 1, 1.5)))
        let core = SIMD3<Float>(0.5, 1, 1.5) - radius
        let normals = try #require(mesh.stream(.normal))
        for (index, p) in mesh.positions.enumerated() {
            // Each point is the box's core, pushed out along its normal by the radius.
            let n = SIMD3(normals.data[index * 3], normals.data[index * 3 + 1], normals.data[index * 3 + 2])
            let inner = p.clamped(lowerBound: -core, upperBound: core)
            #expect(abs(n.length - 1) < 1e-4)
            #expect(isClose(inner + n * radius, p))
        }
        // A corner point lies on the sphere about the core's corner.
        let corner = SIMD3<Float>(0.5, 1, 1.5)
        let nearest = try #require(mesh.positions.min { ($0 - corner).length < ($1 - corner).length })
        #expect(abs((nearest - core).length - radius) < 1e-4)
        // More steps, more triangles; no radius, the square box.
        #expect(MeshBuffer.box(width: 1, height: 1, length: 1, chamferRadius: 0.1, chamferSegmentCount: 8).vertexCount
                > MeshBuffer.box(width: 1, height: 1, length: 1, chamferRadius: 0.1, chamferSegmentCount: 2).vertexCount)
        #expect(MeshBuffer.box(width: 1, height: 1, length: 1, chamferRadius: 0).vertexCount == 36)
        // A radius past half the smallest side is held to it.
        #expect(isClose(MeshBuffer.box(width: 1, height: 1, length: 1, chamferRadius: 5).bounds.max, SIMD3(0.5, 0.5, 0.5)))
    }

    @Test("A plane's corner radius rounds its corners and keeps its size; its triangles face +z")
    func roundedPlane() throws {
        let radius: Float = 0.25
        let mesh = MeshBuffer.plane(width: 2, height: 1, cornerRadius: radius, cornerSegmentCount: 4)
        #expect(isClose(mesh.bounds.min, SIMD3(-1, -0.5, 0)) && isClose(mesh.bounds.max, SIMD3(1, 0.5, 0)))
        // Past the flat sides, every point is within the radius of its corner's centre, and one is half way round.
        let core = SIMD2<Float>(1, 0.5) - radius
        for p in mesh.positions {
            let out = SIMD2(abs(p.x), abs(p.y)) - core
            if out.x > 0 && out.y > 0 { #expect((out.x * out.x + out.y * out.y).squareRoot() <= radius + 1e-4) }
        }
        let diagonal = core + radius * SIMD2(repeating: (0.5 as Float).squareRoot())
        #expect(mesh.positions.contains { abs($0.x - diagonal.x) < 1e-4 && abs($0.y - diagonal.y) < 1e-4 })
        let positions = mesh.positions
        for t in mesh.triangles(in: try #require(mesh.submeshes.first)) {
            let normal = (positions[t.y] - positions[t.x]).cross(positions[t.z] - positions[t.x])
            #expect(normal.z > 0)
        }
        // No radius, the two triangles; a radius past half the smaller side is held to it.
        #expect(MeshBuffer.plane(width: 2, height: 1).vertexCount == 6)
        #expect(isClose(MeshBuffer.plane(width: 2, height: 1, cornerRadius: 5).bounds.max, SIMD3(1, 0.5, 0)))
    }

    @Test("A horizontal plane faces up, its texture once across it with the image's top toward -z")
    func horizontalPlane() throws {
        let mesh = Primitive.horizontalPlane(width: 2, length: 1, cornerRadius: 0.2).makeMesh()
        #expect(isClose(mesh.bounds.min, SIMD3(-1, 0, -0.5)) && isClose(mesh.bounds.max, SIMD3(1, 0, 0.5)))
        let positions = mesh.positions
        for t in mesh.triangles(in: try #require(mesh.submeshes.first)) {
            let normal = (positions[t.y] - positions[t.x]).cross(positions[t.z] - positions[t.x])
            #expect(normal.y > 0)
        }
        let uv = try #require(mesh.stream(.textureCoordinate(0))).data
        #expect(uv.min() == 0 && uv.max() == 1)
        let square = Primitive.horizontalPlane(width: 2, length: 1).makeMesh()
        let squareUV = try #require(square.stream(.textureCoordinate(0))).data
        for (index, p) in square.positions.enumerated() {
            #expect(abs(squareUV[index * 2] - (p.x / 2 + 0.5)) < 1e-5)
            #expect(abs(squareUV[index * 2 + 1] - (p.z + 0.5)) < 1e-5)
        }
    }

    @Test func boxBounds() {
        #expect(MeshBuffer.box(width: 1, height: 2, length: 3).bounds == BoundingBox(min: SIMD3(-0.5, -1, -1.5), max: SIMD3(0.5, 1, 1.5)))
        #expect(MeshBuffer.capsule(capRadius: 0.5, height: 3).bounds.extents.y == 3)
    }

    @Test func materialsRepeat() {
        let red = Material(.unlit(color: SIMD4(1, 0, 0, 1))), blue = Material(.unlit(color: SIMD4(0, 0, 1, 1)))
        let box = Geometry.box()
        box.materials = [red, blue]
        #expect(box.material(forSubmesh: 0) === red)
        #expect(box.material(forSubmesh: 3) === blue)
        #expect(box.material(forSubmesh: 4) === red)
    }
}

@Suite struct ActionTests {

    @Test func moveFinishesAtTarget() {
        let scene = Scene()
        let node = Node()
        scene.rootNode.addChild(node)
        var finished = false
        node.runAction(.move(to: SIMD3(10, 0, 0), duration: .seconds(1))) { finished = true }
        scene.update(by: .milliseconds(500))
        #expect(isClose(node.position, SIMD3(5, 0, 0)))
        #expect(!finished)
        scene.update(by: .milliseconds(600))
        #expect(isClose(node.position, SIMD3(10, 0, 0)))
        #expect(finished)
        #expect(!node.hasActions)
    }

    @Test func sequenceCarriesLeftoverTime() {
        let node = Node()
        node.runAction(.sequence([
            .move(by: SIMD3(1, 0, 0), duration: .milliseconds(100)),
            .move(by: SIMD3(0, 1, 0), duration: .milliseconds(100)),
        ]))
        node.advanceActions(by: .milliseconds(150))
        #expect(isClose(node.position, SIMD3(1, 0.5, 0)))
    }

    @Test func groupAndRepeat() {
        let node = Node()
        node.runAction(.repeat(.group([
            .move(by: SIMD3(1, 0, 0), duration: .milliseconds(100)),
            .fadeOpacity(by: -0.25, duration: .milliseconds(50)),
        ]), count: 2))
        node.advanceActions(by: .milliseconds(250))
        #expect(isClose(node.position, SIMD3(2, 0, 0)))
        #expect(abs(node.opacity - 0.5) < 1e-4)
        #expect(!node.hasActions)
    }

    @Test func reversedUndoes() {
        let node = Node()
        let turn = Action.rotate(by: 1, around: SIMD3(0, 1, 0), duration: .milliseconds(100))
        node.runAction(.sequence([turn, turn.reversed()]))
        node.advanceActions(by: .milliseconds(200))
        #expect(abs(node.orientation.angle) < 1e-3 || abs(node.orientation.angle - 2 * .pi) < 1e-3)
    }

    @Test func keyedActionsReplace() {
        let node = Node()
        node.runAction(.wait(duration: .seconds(1)), forKey: "k")
        node.runAction(.wait(duration: .seconds(2)), forKey: "k")
        #expect(node.actionKeys == ["k"])
        #expect(node.action(forKey: "k")?.duration == .seconds(2))
        node.removeAction(forKey: "k")
        #expect(!node.hasActions)
    }

    @Test func pausedNodesWait() {
        let parent = Node(), child = Node()
        parent.addChild(child)
        child.runAction(.move(by: SIMD3(1, 0, 0), duration: .milliseconds(100)))
        parent.isPaused = true
        parent.advanceActions(by: .milliseconds(100))
        #expect(child.position == .zero)
    }

    @Test func transactionCompletesAfterDuration() {
        let scene = Scene()
        var completed = false
        scene.perform(Transaction(animationDuration: .milliseconds(200), completion: { completed = true })) {
            scene.rootNode.position = SIMD3(1, 1, 1)
        }
        #expect(scene.rootNode.position == SIMD3(1, 1, 1))
        scene.update(by: .milliseconds(100))
        #expect(!completed)
        scene.update(by: .milliseconds(100))
        #expect(completed)
    }
}

@Suite struct RendererTests {

    private func makeScene() -> Scene {
        Scene {
            Node(name: "camera").camera(Camera()).positioned(at: SIMD3(0, 0, 10))
            Node(name: "box", geometry: .box())
            Node(name: "hidden", geometry: .sphere()).hidden()
            Node(name: "behind", geometry: .sphere()).positioned(at: SIMD3(0, 0, 50))
            Node(name: "glass", geometry: .plane()).opacity(0.5).positioned(at: SIMD3(0, 0, 2))
        }
    }

    @Test func drawsVisibleSubmeshes() throws {
        let renderer = SceneRenderer(backend: HeadlessRenderBackend(), scene: makeScene())
        try renderer.render(target: RenderTargetDescriptor(width: 640, height: 480))
        let frame = try #require(renderer.backend.lastFrame)
        // The box's six faces, then the translucent plane last; the hidden and culled spheres not at all.
        #expect(frame.drawCalls.count == 7)
        #expect(frame.drawCalls.last?.opacity == 0.5)
        #expect(frame.drawCalls.allSatisfy { $0.meshKey != nil })
    }

    @Test func castersOutOfViewAreKeptForShadowsAlone() throws {
        let scene = makeScene()
        let renderer = SceneRenderer(backend: HeadlessRenderBackend(), scene: scene)
        let target = RenderTargetDescriptor(width: 640, height: 480)
        func shadowCalls() throws -> [DrawCall] {
            try renderer.render(target: target)
            let frame = try #require(renderer.backend.lastFrame)
            #expect(frame.drawCalls.count == 7)
            return frame.commands.compactMap { if case .drawShadow(let call) = $0 { call } else { nil } }
        }
        let light = Light(kind: .directional)
        scene.rootNode.addChild(Node(name: "sun").light(light))
        #expect(try shadowCalls().isEmpty)
        light.castsShadow = true
        // The sphere behind the camera, but not the hidden one.
        #expect(try shadowCalls().map(\.worldTransform.translation.z) == [50])
        try #require(scene.rootNode.childNode(named: "behind")).castsShadow = false
        #expect(try shadowCalls().isEmpty)
        try #require(scene.rootNode.childNode(named: "box")).castsShadow = false
        _ = try shadowCalls()
        #expect(renderer.backend.lastFrame?.drawCalls.filter(\.castsShadow).count == 1)
        // An omni light's shadows aren't drawn.
        try #require(scene.rootNode.childNode(named: "behind")).castsShadow = true
        light.kind = .omni
        #expect(try shadowCalls().isEmpty)
    }

    @Test func noCameraFramesScene() throws {
        let scene = Scene { Node(geometry: .box(width: 4, height: 4, length: 4)) }
        let renderer = SceneRenderer(backend: HeadlessRenderBackend(), scene: scene)
        renderer.autoenablesDefaultLighting = true
        try renderer.render(target: RenderTargetDescriptor(width: 100, height: 100))
        let frame = try #require(renderer.backend.lastFrame)
        #expect(frame.drawCalls.count == 6)
        let lights = frame.commands.compactMap { if case .setLights(let lights) = $0 { lights } else { nil } }
        #expect(lights.first?.count == 2)
    }

    @Test func environmentsLightPhysicallyBasedDrawsAlone() throws {
        let image = ImageBuffer(width: 2, height: 1, format: .rgba8, pixels: [255, 255, 255, 255, 0, 0, 0, 255])
        let environment = EnvironmentLighting(map: EnvironmentMap(image: image))
        func box(_ model: LightingModel) -> Node {
            let geometry = Geometry.box()
            geometry.materials = [Material(MaterialDescriptor(lightingModel: model))]
            return Node(geometry: geometry)
        }
        let scene = Scene { box(.lambert); box(.physicallyBased); box(.blinn) }
        let renderer = SceneRenderer(backend: HeadlessRenderBackend(), scene: scene)
        renderer.autoenablesDefaultLighting = true
        /// The lighting model of each draw with whether the environment is set for it, and the lights it's lit by.
        func draws() throws -> (lit: [LightingModel: Bool], lights: [LightingModel: [LightDescriptor.Kind]], isLeftSet: Bool) {
            try renderer.render(target: RenderTargetDescriptor(width: 100, height: 100))
            var current: EnvironmentLighting?
            var lit: [LightingModel: Bool] = [:], lights: [LightingModel: [LightDescriptor.Kind]] = [:], kinds: [LightDescriptor.Kind] = []
            for command in try #require(renderer.backend.lastFrame).commands {
                switch command {
                case .setEnvironment(let environment): current = environment
                case .setLights(let set): kinds = set.map(\.light.kind)
                case .draw(let call):
                    lit[call.material.lightingModel] = current == environment
                    lights[call.material.lightingModel] = kinds
                default: continue
                }
            }
            return (lit, lights, current != nil)
        }
        #expect(try draws().lit == [.lambert: false, .physicallyBased: false, .blinn: false])
        #expect(try draws().lights[.physicallyBased] == [.omni, .ambient])
        scene.lightingEnvironment = environment
        let frame = try draws()
        #expect(frame.lit == [.lambert: false, .physicallyBased: true, .blinn: false])
        // No default lighting beside it; what it doesn't light shows its whole colour.
        #expect(frame.lights == [.lambert: [.ambient], .physicallyBased: [], .blinn: [.ambient]] && !frame.isLeftSet)
        // With a light of the scene's, that's all the light the others get.
        let sun = Node()
        sun.light = Light(LightDescriptor(kind: .directional))
        scene.rootNode.addChild(sun)
        #expect(try draws().lights == [.lambert: [.directional], .physicallyBased: [.directional], .blinn: [.directional]])
    }

    @Test func backgroundsAreDrawnFirst() throws {
        let image = ImageBuffer(width: 2, height: 1, format: .rgba8, pixels: [255, 255, 255, 255, 0, 0, 0, 255])
        let scene = Scene { Node(geometry: .box()) }
        let renderer = SceneRenderer(backend: HeadlessRenderBackend(), scene: scene)
        func commands() throws -> [RenderCommand] {
            try renderer.render(target: RenderTargetDescriptor(width: 100, height: 100))
            return try #require(renderer.backend.lastFrame).commands
        }
        let plain = try commands()
        scene.background = .texture(.image(image))
        let textured = try commands()
        // The scene's camera, one of its own for the image, and the scene's again.
        let cameras = textured.compactMap { if case .setCamera(let camera) = $0 { camera } else { nil } }
        #expect(cameras.count == 3 && cameras[0] == cameras[2] && cameras[1].viewMatrix == .identity)
        let call = try #require(textured.compactMap { if case .draw(let call) = $0 { call } else { nil } }.first)
        #expect(call.material.diffuse.contents == .texture(.image(image)) && !call.castsShadow)
        #expect(!call.material.writesToDepthBuffer && !call.material.readsFromDepthBuffer)
        #expect(textured.count == plain.count + 3)
        // A skybox takes its place.
        let environment = EnvironmentLighting(map: EnvironmentMap(image: image))
        scene.skybox = environment
        let sky = try commands()
        #expect(sky.count == plain.count + 1)
        guard case .drawBackground(environment) = sky[1] else {
            Issue.record("No skybox after the camera")
            return
        }
    }

    @Test func hitTestFindsNearest() {
        let scene = makeScene()
        let hits = scene.hitTest(Ray(origin: SIMD3(0, 0, 10), direction: SIMD3(0, 0, -1)))
        #expect(hits.first?.node.name == "glass")
        #expect(hits.contains { $0.node.name == "box" && abs($0.distance - 9.5) < 1e-4 })
        #expect(!hits.contains { $0.node.name == "hidden" })
    }
}

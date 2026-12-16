import Foundation
import Testing
import SceneArchive
import SceneCore
import SceneFormats
import SceneGraph

/// A scene archived reads back as the scene it was, and a damaged archive is an error.
@Suite("Scene archives")
struct SceneArchiveTests {

    // MARK: Round trips

    @Test("A scene of every kind of thing the archive holds reads back as it was")
    func everything() throws {
        let scene = Self.everythingScene()
        let bytes = try scene.archive()
        let read = try Scene(archive: bytes)
        #expect(SceneDescription(read) == SceneDescription(scene))
        // The same scene makes the same bytes.
        #expect(try read.archive() == bytes)
    }

    @Test("Geometries and materials several nodes use stay shared")
    func sharing() throws {
        let read = try Scene(archive: Self.everythingScene().archive())
        let nodes = read.rootNode.childNodes { $0.name == "shared" }
        try #require(nodes.count == 2)
        #expect(nodes[0].geometry === nodes[1].geometry)
        let other = try #require(read.rootNode.childNode(named: "same material"))
        #expect(other.geometry !== nodes[0].geometry)
        #expect(other.geometry?.materials[0] === nodes[0].geometry?.materials[0])
    }

    @Test("Constraints keep their targets")
    func constraints() throws {
        let read = try Scene(archive: Self.everythingScene().archive())
        let node = try #require(read.rootNode.childNode(named: "constrained"))
        let lookAt = try #require(node.constraints.first as? LookAtConstraint)
        #expect(lookAt.target === read.rootNode.childNode(named: "target"))
    }

    /// Models the tests of other modules decode, decoded, archived and read back.
    static let fixtures = [
        "SceneSDLTests/Fixtures/comparison.scn",
        "SceneSDLTests/Fixtures/multi-material.scn",
        "SceneSDLTests/Fixtures/normal-mapped.scn",
        "SceneSDLTests/Fixtures/textured.scn",
        "SceneFormatsTests/Fixtures/shapes.scn",
        "SceneFormatsTests/Fixtures/reference.scn",
        "SceneFormatsTests/Fixtures/References/root.scn",
        "SceneUSDTests/Fixtures/arcade-cruiser.glb",
        "SceneRealityTests/Fixtures/animated.gltf",
        "SceneModelTests/Fixtures/assets/textured.obj",
        "SceneModelTests/Fixtures/assets/shapes.obj",
    ]

    @Test("A decoded model reads back as it was decoded", arguments: fixtures)
    func decodedModel(_ path: String) throws {
        let tests = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        var file = SceneAssetFile(url: tests.appendingPathComponent(path))
        file.skipsMissingTextures = true
        let scene = try file.load()
        let bytes = try scene.archive()
        let read = try Scene(archive: bytes)
        #expect(SceneDescription(read) == SceneDescription(scene))
        #expect(try read.archive() == bytes)
        // Something was there to compare.
        #expect(SceneDescription(scene).nodes.count > 1)
    }

    // MARK: Damage

    @Test("An archive cut short anywhere is an error")
    func truncated() throws {
        let bytes = try Self.everythingScene().archive()
        for length in 0..<bytes.count {
            #expect(throws: SceneArchiveError.self) { try Scene(archive: Array(bytes.prefix(length))) }
        }
    }

    @Test("Any one byte changed reads or is an error, never a crash")
    func corrupted() throws {
        let bytes = try Self.everythingScene().archive()
        var errors = 0
        for index in bytes.indices {
            for flip: UInt8 in [0x01, 0xFF] {
                var damaged = bytes
                damaged[index] ^= flip
                do {
                    _ = try Scene(archive: damaged)
                } catch {
                    errors += 1
                }
            }
        }
        // Most changes are found: a count, an index, a kind, a flag.
        #expect(errors > bytes.count / 10)
    }

    @Test("Bytes that aren't an archive, or one of another version, are refused")
    func headers() throws {
        let bytes = try Scene().archive()
        #expect(throws: SceneArchiveError.notAnArchive) { try Scene(archive: [UInt8]("glTF".utf8) + bytes.dropFirst(4)) }
        #expect(throws: SceneArchiveError.notAnArchive) { try Scene(archive: []) }
        var newer = bytes
        newer[4] = UInt8(SceneArchiveFormat.version + 1)
        #expect(throws: SceneArchiveError.version(SceneArchiveFormat.version + 1)) { try Scene(archive: newer) }
        #expect(throws: SceneArchiveError.self) { try Scene(archive: bytes + [0]) }
    }

    @Test("Counts larger than the archive are found before anything that size is made")
    func hugeCounts() throws {
        // A scene whose node count says four billion.
        var bytes = try Scene().archive()
        // Header 8, string count 4, material count 4, geometry count 4, then the node count.
        bytes.replaceSubrange(20..<24, with: [0xFF, 0xFF, 0xFF, 0xFF])
        #expect(throws: SceneArchiveError.self) { try Scene(archive: bytes) }
    }

    // MARK: What isn't held

    @Test("What can't be archived is refused, not dropped")
    func unsupported() {
        let closure = Scene()
        let node = Node(name: "turned")
        node.constraints = [TransformConstraint(inWorldSpace: false, .position { _, position in position })]
        closure.rootNode.addChild(node)
        #expect(throws: SceneArchiveError.self) { try closure.archive() }

        let particles = Scene()
        let emitter = Node(name: "emitter")
        emitter.particleSystems = [ParticleSystem()]
        particles.rootNode.addChild(emitter)
        #expect(throws: SceneArchiveError.self) { try particles.archive() }

        let outside = Scene()
        let follower = Node(name: "follower")
        follower.constraints = [LookAtConstraint(target: Node(name: "elsewhere"))]
        outside.rootNode.addChild(follower)
        #expect(throws: SceneArchiveError.self) { try outside.archive() }
    }

    // MARK: The scene

    static func everythingScene() -> Scene {
        let scene = Scene()
        scene.background = MaterialProperty(.texture(.path("sky.png")), intensity: 0.5)
        scene.isPaused = true

        let image = ImageBuffer(width: 2, height: 1, format: .rgba8, bytesPerRow: 12, pixels: Array(0..<12))
        var physical = MaterialDescriptor(name: "physical", lightingModel: .physicallyBased)
        physical.diffuse = MaterialProperty(.texture(.image(image)), intensity: 0.75,
                                            sampler: TextureSampler(wrapS: .repeat, wrapT: .mirror, minificationFilter: .nearest,
                                                                    magnificationFilter: .linear, mipFilter: .linear, maxAnisotropy: 4),
                                            mappingChannel: 1, contentsTransform: Matrix4x4(scale: SIMD3(2, 3, 1)))
        physical.diffuse.hasTranslucentImage = true
        physical.normal = .texture(.named("normal"))
        physical.metalness = .scalar(0.25)
        physical.emission = .color(SIMD4(0.1, 0.2, 0.3, 1))
        physical.alphaMode = .mask(cutoff: 0.4)
        physical.blendMode = .add
        physical.cullMode = .front
        physical.isDoubleSided = true
        physical.writesToColorBuffer = false
        physical.clearcoat = 0.5
        physical.clearcoatRoughness = 0.2
        physical.diffuseFactor = SIMD4(0.9, 0.8, 0.7, 0.6)
        physical.emissionFactor = SIMD3(2, 2, 2)
        physical.shaderModifiers = [.surface: "_surface.diffuse = vec4(1.0);", .geometry: "_geometry.position.x += amount;"]
        physical.shaderUniforms = [
            "amount": .float(1), "count": .int(-3), "offset": .vector2(SIMD2(1, 2)), "tint": .vector3(SIMD3(1, 2, 3)),
            "color": .vector4(SIMD4(1, 2, 3, 4)), "warp": .matrix4(Matrix4x4(translation: SIMD3(1, 2, 3))),
        ]
        let shared = Material(physical)
        let plain = Material(MaterialDescriptor(name: "plain", lightingModel: .lambert))

        var mesh = MeshBuffer(
            vertexCount: 3,
            streams: [
                VertexStream(semantic: .position, vectors: [SIMD3<Float>(0, 0, 0), SIMD3(1, 0, 0), SIMD3(0, 1, 0)]),
                VertexStream(semantic: .normal, vectors: Array(repeating: SIMD3<Float>(0, 0, 1), count: 3)),
                VertexStream(semantic: .tangent, vectors: Array(repeating: SIMD4<Float>(1, 0, 0, 1), count: 3)),
                VertexStream(semantic: .bitangent, vectors: Array(repeating: SIMD3<Float>(0, 1, 0), count: 3)),
                VertexStream(semantic: .color, vectors: Array(repeating: SIMD4<Float>(1, 0, 0, 1), count: 3)),
                VertexStream(semantic: .textureCoordinate(0), vectors: [SIMD2<Float>(0, 0), SIMD2(1, 0), SIMD2(0, 1)]),
                VertexStream(semantic: .textureCoordinate(1), vectors: [SIMD2<Float>(0, 0), SIMD2(1, 0), SIMD2(0, 1)]),
                VertexStream(semantic: .jointIndices, vectors: Array(repeating: SIMD4<Float>(0, 1, 2, 3), count: 3)),
                VertexStream(semantic: .jointWeights, vectors: Array(repeating: SIMD4<Float>(1, 0, 0, 0), count: 3)),
                VertexStream(semantic: .custom("heat"), componentCount: 1, data: [0.5, 0.25, 0.125]),
            ],
            indices: .uint16([0, 1, 2, 2, 1, 0]),
            submeshes: [Submesh(range: 0..<3, materialIndex: 0, name: "front"), Submesh(primitive: .lines, range: 3..<6, materialIndex: 1)]
        )
        let triangle = Geometry(mesh: mesh, materials: [shared, plain])
        triangle.name = "triangle"
        mesh.indices = .uint32([0, 1, 2])
        mesh.submeshes = [Submesh(primitive: .points, range: 0..<3, materialIndex: 0)]
        let wide = Geometry(mesh: mesh, materials: [shared])

        let primitives: [Primitive] = [
            .box(width: 1, height: 2, length: 3, chamferRadius: 0.1, chamferSegmentCount: 4), .sphere(radius: 1, segmentCount: 12),
            .plane(width: 1, height: 2, cornerRadius: 0.1, cornerSegmentCount: 3),
            .horizontalPlane(width: 1, length: 2, cornerRadius: 0, cornerSegmentCount: 1), .floor(width: 5, length: 6),
            .cylinder(radius: 1, height: 2, radialSegmentCount: 7), .cone(topRadius: 0, bottomRadius: 1, height: 2, radialSegmentCount: 8),
            .tube(innerRadius: 0.5, outerRadius: 1, height: 2, radialSegmentCount: 9),
            .torus(ringRadius: 2, pipeRadius: 0.5, ringSegmentCount: 10, pipeSegmentCount: 11), .pyramid(width: 1, height: 2, length: 3),
            .capsule(capRadius: 0.5, height: 2, radialSegmentCount: 12, capSegmentCount: 5),
        ]

        let target = Node(name: "target")
        target.position = SIMD3(1, 2, 3)
        scene.rootNode.addChild(target)

        let first = Node(name: "shared", geometry: triangle)
        first.orientation = Quaternion(angle: 0.5, around: SIMD3(0, 1, 0))
        first.scale = SIMD3(1, 2, 3)
        first.pivot = Matrix4x4(translation: SIMD3(0.5, 0, 0))
        first.isHidden = true
        first.opacity = 0.5
        first.categoryBitMask = 6
        first.renderingOrder = -2
        first.isPaused = true
        target.addChild(first)
        scene.rootNode.addChild(Node(name: "shared", geometry: triangle))
        scene.rootNode.addChild(Node(name: "same material", geometry: wide))
        for primitive in primitives {
            scene.rootNode.addChild(Node(geometry: Geometry(primitive)))
        }

        let camera = Node(name: "camera")
        let lens = Camera(CameraDescriptor(fieldOfView: 40, projectionDirection: .horizontal, usesOrthographicProjection: true,
                                           orthographicScale: 3, zNear: 0.1, zFar: .infinity, aspectRatio: 1.5))
        lens.name = "lens"
        camera.camera = lens
        scene.rootNode.addChild(camera)
        scene.rootNode.addChild(Node(name: "plain camera").camera(Camera()))

        let lights: [LightDescriptor] = [
            LightDescriptor(kind: .ambient, color: SIMD3(0.1, 0.2, 0.3), intensity: 200),
            LightDescriptor(kind: .directional, castsShadow: true, falloffModel: .inverseSquare),
            LightDescriptor(kind: .omni, temperature: 3000, attenuationStartDistance: 1, attenuationEndDistance: 5, attenuationFalloffExponent: 1),
            LightDescriptor(kind: .spot, spotInnerAngle: 10, spotOuterAngle: 30,
                            falloffModel: .reciprocal(constant: 1, linear: 0.5, quadratic: 0.25, spot: .cosine)),
        ]
        for (index, descriptor) in lights.enumerated() {
            let light = Light(descriptor)
            light.name = index.isMultiple(of: 2) ? "light \(index)" : nil
            let node = Node(name: "lamp")
            node.light = light
            scene.rootNode.addChild(node)
        }

        let constrained = Node(name: "constrained")
        let lookAt = LookAtConstraint(target: target)
        lookAt.targetOffset = SIMD3(0, 1, 0)
        lookAt.localFront = SIMD3(0, 0, 1)
        lookAt.worldUp = SIMD3(0, 0, 1)
        lookAt.influence = 0.5
        let distance = DistanceConstraint(target: nil)
        distance.minimumDistance = 1
        distance.maximumDistance = 4
        let billboard = BillboardConstraint()
        billboard.freeAxes = .y
        let acceleration = AccelerationConstraint()
        acceleration.maximumLinearAcceleration = 3
        acceleration.maximumLinearVelocity = 4
        acceleration.decelerationDistance = 0.5
        acceleration.damping = 0.25
        constrained.constraints = [lookAt, distance, billboard, acceleration]
        scene.rootNode.addChild(constrained)
        return scene
    }
}

// MARK: Comparing scenes

/// What a scene holds, as values to compare: nodes depth-first, geometries and materials by the order they're first
/// met, so sharing is compared too.
struct SceneDescription: Equatable {

    struct NodeDescription: Equatable {
        var parent: Int?
        var name: String?
        var localTransform: LocalTransform
        var visibility: Visibility
        var renderingOrder: Int
        var isPaused: Bool
        var geometry: Int?
        var camera: CameraDescription?
        var light: LightDescription?
        var constraints: [String]
    }

    struct GeometryDescription: Equatable {
        var name: String?
        var source: Geometry.Source
        var materials: [Int]
    }

    struct CameraDescription: Equatable {
        var name: String?
        var descriptor: CameraDescriptor
    }

    struct LightDescription: Equatable {
        var name: String?
        var descriptor: LightDescriptor
    }

    var nodes: [NodeDescription] = []
    var geometries: [GeometryDescription] = []
    var materials: [MaterialDescriptor] = []
    var background: MaterialProperty
    var isPaused: Bool

    init(_ scene: Scene) {
        background = scene.background
        isPaused = scene.isPaused
        var nodeIndices: [ObjectIdentifier: Int] = [:]
        var geometryIndices: [ObjectIdentifier: Int] = [:]
        var materialIndices: [ObjectIdentifier: Int] = [:]
        var order: [Node] = []
        func visit(_ node: Node) {
            nodeIndices[ObjectIdentifier(node)] = order.count
            order.append(node)
            node.children.forEach(visit)
        }
        visit(scene.rootNode)
        for node in order {
            var geometryIndex: Int?
            if let geometry = node.geometry {
                if let known = geometryIndices[ObjectIdentifier(geometry)] {
                    geometryIndex = known
                } else {
                    var list: [Int] = []
                    for material in geometry.materials {
                        if let known = materialIndices[ObjectIdentifier(material)] {
                            list.append(known)
                        } else {
                            materialIndices[ObjectIdentifier(material)] = materials.count
                            list.append(materials.count)
                            materials.append(material.descriptor)
                        }
                    }
                    geometryIndex = geometries.count
                    geometryIndices[ObjectIdentifier(geometry)] = geometries.count
                    geometries.append(GeometryDescription(name: geometry.name, source: geometry.source, materials: list))
                }
            }
            func target(_ node: Node?) -> String { node.flatMap { nodeIndices[ObjectIdentifier($0)] }.map(String.init) ?? "none" }
            let constraints = node.constraints.map { constraint -> String in
                switch constraint {
                case let c as LookAtConstraint: "lookAt \(c.influence) \(target(c.target)) \(c.targetOffset) \(c.localFront) \(c.worldUp)"
                case let c as DistanceConstraint: "distance \(c.influence) \(target(c.target)) \(c.minimumDistance) \(c.maximumDistance)"
                case let c as BillboardConstraint: "billboard \(c.influence) \(c.freeAxes.rawValue)"
                case let c as AccelerationConstraint:
                    "acceleration \(c.influence) \(c.maximumLinearAcceleration) \(c.maximumLinearVelocity) \(c.decelerationDistance) \(c.damping)"
                default: "other"
                }
            }
            nodes.append(NodeDescription(
                parent: node.parent.flatMap { nodeIndices[ObjectIdentifier($0)] },
                name: node.name, localTransform: node.localTransform, visibility: node.visibility,
                renderingOrder: node.renderingOrder, isPaused: node.isPaused, geometry: geometryIndex,
                camera: node.camera.map { CameraDescription(name: $0.name, descriptor: $0.descriptor) },
                light: node.light.map { LightDescription(name: $0.name, descriptor: $0.descriptor) },
                constraints: constraints
            ))
        }
    }
}

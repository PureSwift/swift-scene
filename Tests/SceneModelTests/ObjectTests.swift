import SceneCore
import SceneModel
import Testing

/// A cube of the given half extent, as Model I/O's box generator places it, with an optional transform.
private func cube(_ half: Float = 1, translation: SIMD3<Float>? = nil, scale: SIMD3<Float>? = nil,
                  name: String = "") -> ModelMesh {
    let positions: [Float] = [-half, -half, -half, half, half, half]
    let buffer = positions.withUnsafeBytes { ModelDataAllocator().makeBuffer(bytes: $0, type: .vertex) }
    var descriptor = VertexDescriptor()
    descriptor.attributes[0] = VertexAttribute(name: VertexAttributeName.position, format: .float3, offset: 0, bufferIndex: 0)
    descriptor.layouts[0] = VertexBufferLayout(stride: 12)
    let mesh = ModelMesh(vertexBuffer: buffer, vertexCount: 2, descriptor: descriptor,
                         submeshes: [ModelSubmesh(indices: [0, 1, 0], geometryType: .triangles)], name: name)
    place(mesh, translation: translation, scale: scale)
    return mesh
}

private func group(_ children: [ModelObject], translation: SIMD3<Float>? = nil, scale: SIMD3<Float>? = nil,
                   name: String = "") -> ModelObject {
    let group = ModelObject(name: name)
    place(group, translation: translation, scale: scale)
    for child in children { group.addChild(child) }
    return group
}

private func place(_ object: ModelObject, translation: SIMD3<Float>?, scale: SIMD3<Float>?) {
    guard translation != nil || scale != nil else { return }
    let transform = ModelTransform()
    if let translation { transform.translation = translation }
    if let scale { transform.scale = scale }
    object.transform = transform
}

/// The object graph, assets, cameras and lights against Model I/O's recorded behavior.
@Suite struct ObjectTests {

    static func box(_ b: BoundingBox) -> [Float] { [b.min.x, b.min.y, b.min.z, b.max.x, b.max.y, b.max.z] }

    @Test func pathsAndLookupMatchModelIO() throws {
        let reference = try DataModelReference.named("objects")
        let a = ModelObject(name: "a"), b = ModelObject(name: "b"), c = ModelObject(name: "c")
        a.addChild(b)
        b.addChild(c)
        #expect([a.path, b.path, c.path] == (try reference.text("paths")))
        #expect(a.object(atPath: "b/c")?.name == (try reference.string("objectAtPath.b/c")))
        #expect((a.object(atPath: "/a/b")?.name ?? "nil") == (try reference.string("objectAtPath./a/b")))
        #expect(a.object(atPath: "b")?.name == (try reference.string("objectAtPath.b")))
        #expect((a.object(atPath: "/b")?.name ?? "nil") == (try reference.string("objectAtPath./b")))
        #expect((c.parent === b) == (try reference.flag("parent.isB")))
        #expect(Double(ModelObject().components.count) == (try reference.value("default.components")))
        #expect(ModelObject().isHidden == (try reference.flag("default.hidden")))
        // The children's container isn't a component.
        #expect(Double(a.components.count) == (try reference.value("a.components")))
        #expect(Double(a.children.count) == (try reference.value("a.children.count")))
        a.transform = ModelTransform()
        #expect(a.components.count == 1 && a.transform != nil)
        a.transform = nil
        #expect(a.components.isEmpty)
    }

    @Test func enumerationAndContainersMatchModelIO() throws {
        let reference = try DataModelReference.named("objects")
        let root = ModelObject(name: "root")
        let m1 = ModelMesh(), o1 = ModelObject(name: "o1"), m2 = ModelMesh()
        m1.name = "m1"
        m2.name = "m2"
        root.addChild(m1)
        root.addChild(o1)
        o1.addChild(m2)
        #expect(root.childObjects(of: ModelMesh.self).map(\.name) == (try reference.text("enumerate.meshes")))
        #expect(root.childObjects(of: ModelObject.self).map(\.name) == (try reference.text("enumerate.objects")))
        var visited: [String] = []
        root.enumerateChildObjects(of: ModelObject.self) { object, stop in
            visited.append(object.name)
            stop = visited.count == 2
        }
        #expect(visited == ["m1", "o1"])

        let container = ModelObjectContainer()
        container.add(m1)
        container.add(m1)
        #expect(Double(container.count) == (try reference.value("container.duplicateAdd.count")))
        container.remove(m1)
        #expect(Double(container.count) == (try reference.value("container.remove.count")))
    }

    /// The probes behind Model I/O's rule: a child's bounds go through the parent's transform, then the child's again.
    static let objectCases: [String: [Float]] = [
        "mesh T1": [0, -1, -1, 2, 1, 1],
        "mesh T1 S2": [-1, -1, -1, 3, 1, 1],
        "group T10 > mesh": [9, -1, -1, 11, 1, 1],
        "group S3 > mesh": [-3, -1, -1, 3, 1, 1],
        "group T10 > mesh T1": [11, -1, -1, 13, 1, 1],
        "group S3 > mesh T1": [1, -1, -1, 7, 1, 1],
        "group T10 > mesh S2": [16, -1, -1, 24, 1, 1],
        "group > mesh T1": [1, -1, -1, 3, 1, 1],
        "group T10 > group T100 > mesh": [209, -1, -1, 211, 1, 1],
        "group T10 > mesh, mesh T5": [9, -1, -1, 21, 1, 1],
        "empty object": [0, 0, 0, -1, -1, -1],
    ]

    static func objectCase(_ name: String) -> ModelObject {
        switch name {
        case "mesh T1": cube(translation: SIMD3(1, 0, 0))
        case "mesh T1 S2": cube(translation: SIMD3(1, 0, 0), scale: SIMD3(2, 1, 1))
        case "group T10 > mesh": group([cube()], translation: SIMD3(10, 0, 0))
        case "group S3 > mesh": group([cube()], scale: SIMD3(3, 1, 1))
        case "group T10 > mesh T1": group([cube(translation: SIMD3(1, 0, 0))], translation: SIMD3(10, 0, 0))
        case "group S3 > mesh T1": group([cube(translation: SIMD3(1, 0, 0))], scale: SIMD3(3, 1, 1))
        case "group T10 > mesh S2": group([cube(scale: SIMD3(2, 1, 1))], translation: SIMD3(10, 0, 0))
        case "group > mesh T1": group([cube(translation: SIMD3(1, 0, 0))])
        case "group T10 > group T100 > mesh":
            group([group([cube()], translation: SIMD3(100, 0, 0))], translation: SIMD3(10, 0, 0))
        case "group T10 > mesh, mesh T5": group([cube(), cube(translation: SIMD3(5, 0, 0))], translation: SIMD3(10, 0, 0))
        default: ModelObject()
        }
    }

    @Test(arguments: objectCases.keys.sorted())
    func objectBoundsFollowModelIO(name: String) {
        #expect(Self.box(Self.objectCase(name).boundingBox(at: 0)) == Self.objectCases[name], "\(name)")
    }

    @Test func objectBoundsMatchTheRecordedCase() throws {
        let reference = try DataModelReference.named("objects")
        let mesh = cube(scale: SIMD3(2, 1, 1))
        let group = group([mesh], translation: SIMD3(10, 0, 0), name: "group")
        #expect(Self.box(mesh.boundingBox(at: 0)) == (try reference.floats("bounds.mesh")))
        #expect(Self.box(group.boundingBox(at: 0)) == (try reference.floats("bounds.group")))
        #expect(Self.box(ModelObject().boundingBox(at: 0)) == (try reference.floats("bounds.empty")))
    }

    /// Model I/O's asset bounds: a mesh's bounds go through the transforms on its path in reverse.
    static let assetCases: [String: [Float]] = [
        "mesh T1": [0, -1, -1, 2, 1, 1],
        "group T10 > mesh": [9, -1, -1, 11, 1, 1],
        "group T10 > mesh T1": [10, -1, -1, 12, 1, 1],
        "group S3 > mesh T1": [-2, -1, -1, 4, 1, 1],
        "two meshes": [-6, -1, -1, 2, 1, 1],
        "empty object": [0, 0, 0, -1, -1, -1],
        "nothing": [0, 0, 0, -1, -1, -1],
        "group > group T10 > mesh": [9, -1, -1, 11, 1, 1],
    ]

    static func assetCase(_ name: String) -> [ModelObject] {
        switch name {
        case "mesh T1": [cube(translation: SIMD3(1, 0, 0))]
        case "group T10 > mesh": [group([cube()], translation: SIMD3(10, 0, 0))]
        case "group T10 > mesh T1": [group([cube(translation: SIMD3(1, 0, 0))], translation: SIMD3(10, 0, 0))]
        case "group S3 > mesh T1": [group([cube(translation: SIMD3(1, 0, 0))], scale: SIMD3(3, 1, 1))]
        case "two meshes": [cube(translation: SIMD3(1, 0, 0)), cube(translation: SIMD3(-5, 0, 0))]
        case "empty object": [ModelObject()]
        case "group > group T10 > mesh": [group([group([cube()], translation: SIMD3(10, 0, 0))])]
        default: []
        }
    }

    @Test(arguments: assetCases.keys.sorted())
    func assetBoundsFollowModelIO(name: String) {
        let asset = ModelAsset()
        for object in Self.assetCase(name) { asset.add(object) }
        #expect(Self.box(asset.boundingBox) == Self.assetCases[name], "\(name)")
    }

    @Test func assetsMatchModelIO() throws {
        let reference = try DataModelReference.named("objects")
        let asset = ModelAsset()
        #expect([asset.startTime, asset.endTime, asset.frameInterval, Double(asset.count)] == (try reference.values("asset.default")))
        #expect([asset.upAxis.x, asset.upAxis.y, asset.upAxis.z] == (try reference.floats("asset.default.upAxis")))
        let root = ModelObject(name: "root")
        let m1 = ModelMesh(), o1 = ModelObject(name: "o1"), m2 = ModelMesh()
        m1.name = "m1"
        m2.name = "m2"
        root.addChild(m1)
        root.addChild(o1)
        o1.addChild(m2)
        let box = cube(scale: SIMD3(2, 1, 1), name: "box")
        let group = group([box], translation: SIMD3(10, 0, 0), name: "group")
        asset.add(root)
        asset.add(group)
        #expect(asset.childObjects(of: ModelMesh.self).map(\.name) == (try reference.text("asset.childObjects.meshes")))
        #expect(asset.childObjects(of: ModelObject.self).map(\.name) == (try reference.text("asset.childObjects.objects")))
        // The empty meshes count as their empty boxes' corners.
        #expect(Self.box(asset.boundingBox) == (try reference.floats("asset.boundingBox")))
        #expect(asset.object(atPath: "/group")?.name == (try reference.string("asset.objectAtPath./group")))
        #expect(asset.object(atPath: "/root/o1/m2")?.name == (try reference.string("asset.objectAtPath./root/o1/m2")))
        for path in ["root/o1/m2", "group", "//group", "/group/", "/root//o1", "o1", ""] {
            #expect((asset.object(atPath: path)?.name ?? "nil") == (try reference.string("asset.objectAtPath.\(path)")), "\(path)")
        }
    }

    // MARK: Cameras

    static func check(_ camera: ModelCamera, _ label: String, in reference: DataModelReference,
                      sourceLocation: SourceLocation = #_sourceLocation) throws {
        let values: [Float] = [
            Float(camera.projection.rawValue), camera.nearVisibilityDistance, camera.farVisibilityDistance,
            camera.worldToMetersConversionScale, camera.barrelDistortion, camera.fisheyeDistortion,
            camera.opticalVignetting, camera.chromaticAberration, camera.focalLength, camera.focusDistance,
            camera.fieldOfView, camera.fStop, Float(camera.apertureBladeCount), camera.maximumCircleOfConfusion,
            Float(camera.shutterOpenInterval), camera.sensorVerticalAperture, camera.sensorAspect,
        ]
        #expect(close(values, try reference.floats(label + ".values")), "\(label): \(values)", sourceLocation: sourceLocation)
        #expect([camera.sensorEnlargement.x, camera.sensorEnlargement.y] == (try reference.floats(label + ".sensorEnlargement")),
                sourceLocation: sourceLocation)
        #expect([camera.sensorShift.x, camera.sensorShift.y] == (try reference.floats(label + ".sensorShift")),
                sourceLocation: sourceLocation)
        #expect([camera.exposureCompression.x, camera.exposureCompression.y]
            == (try reference.floats(label + ".exposureCompression")), sourceLocation: sourceLocation)
        #expect(close(camera.projectionMatrix.columnMajorElements, try reference.floats(label + ".projectionMatrix")),
                "\(label)", sourceLocation: sourceLocation)
    }

    @Test func camerasMatchModelIO() throws {
        let reference = try DataModelReference.named("camera-light")
        try Self.check(ModelCamera(), "camera.default", in: reference)
        let focal = ModelCamera()
        focal.focalLength = 35
        try Self.check(focal, "camera.focalLength35", in: reference)
        let fov = ModelCamera()
        fov.fieldOfView = 60
        try Self.check(fov, "camera.fieldOfView60", in: reference)
        let aperture = ModelCamera()
        aperture.sensorVerticalAperture = 12
        try Self.check(aperture, "camera.aperture12", in: reference)
        let aspect = ModelCamera()
        aspect.sensorAspect = 2
        aspect.nearVisibilityDistance = 0.5
        aspect.farVisibilityDistance = 50
        try Self.check(aspect, "camera.aspect2", in: reference)
        let orthographic = ModelCamera()
        orthographic.projection = .orthographic
        try Self.check(orthographic, "camera.orthographic", in: reference)

        let looking = ModelCamera()
        looking.look(at: SIMD3(0, 0, 0), from: SIMD3(0, 5, 10))
        #expect(close(try #require(looking.transform).matrix.columnMajorElements, try reference.floats("camera.lookAt.transform")))
        let pointed = ModelCamera()
        pointed.look(at: SIMD3(1, 2, 3))
        #expect(close(try #require(pointed.transform).matrix.columnMajorElements,
                      try reference.floats("camera.lookAtTarget.transform"), tolerance: 1e-5))
        for pixel in [SIMD2<Int32>(0, 0), SIMD2(320, 240), SIMD2(640, 480)] {
            let ray = ModelCamera().ray(to: pixel, viewport: SIMD2(640, 480))
            #expect(close([ray.x, ray.y, ray.z], try reference.floats("camera.ray.\(pixel.x).\(pixel.y)")), "\(pixel)")
        }
    }

    @Test func stereoscopicCamerasMatchModelIO() throws {
        let reference = try DataModelReference.named("camera-light")
        let stereo = ModelStereoscopicCamera()
        #expect([stereo.interPupillaryDistance, stereo.leftVergence, stereo.rightVergence, stereo.overlap]
            == (try reference.floats("stereo.default")))
        for (label, matrix) in [("leftViewMatrix", stereo.leftViewMatrix), ("rightViewMatrix", stereo.rightViewMatrix),
                                ("leftProjectionMatrix", stereo.leftProjectionMatrix),
                                ("rightProjectionMatrix", stereo.rightProjectionMatrix)] {
            #expect(close(matrix.columnMajorElements, try reference.floats("stereo." + label)), "\(label)")
        }
        stereo.leftVergence = 0.1
        stereo.rightVergence = 0.2
        stereo.overlap = 0.3
        stereo.interPupillaryDistance = 70
        for (label, matrix) in [("leftViewMatrix", stereo.leftViewMatrix), ("rightViewMatrix", stereo.rightViewMatrix),
                                ("leftProjectionMatrix", stereo.leftProjectionMatrix),
                                ("rightProjectionMatrix", stereo.rightProjectionMatrix)] {
            #expect(close(matrix.columnMajorElements, try reference.floats("stereo.changed." + label)), "\(label)")
        }
    }

    @Test func framingABoxFitsItInView() {
        let camera = ModelCamera()
        let box = BoundingBox(min: SIMD3(-1, -1, -1), max: SIMD3(1, 1, 1))
        camera.frameBoundingBox(box, setNearAndFar: true)
        let position = try? #require(camera.transform).matrix[3].xyz
        #expect(position.map { $0.x == 0 && $0.y == 0 && $0.z > 1 } == true)
        #expect(camera.nearVisibilityDistance > 0 && camera.farVisibilityDistance > camera.nearVisibilityDistance)
    }

    // MARK: Lights

    @Test func lightsMatchModelIO() throws {
        let reference = try DataModelReference.named("camera-light")
        let light = ModelLight()
        #expect(Double(light.lightType.rawValue) == (try reference.value("light.default.lightType")))
        #expect(light.colorSpace == (try reference.string("light.default.colorSpace")))
        let irradiance = light.irradiance(at: .zero)
        #expect(close([irradiance.x, irradiance.y, irradiance.z, irradiance.w], try reference.floats("light.default.irradiance")))

        let physical = PhysicallyPlausibleLight()
        #expect([Float(physical.lightType.rawValue), physical.lumens, physical.innerConeAngle, physical.outerConeAngle,
                 physical.attenuationStartDistance, physical.attenuationEndDistance] == (try reference.floats("physical.default")))
        let color = physical.color
        #expect(close([color.x, color.y, color.z, color.w], try reference.floats("physical.default.color"), tolerance: 0.015))

        let area = AreaLight()
        #expect([Float(area.lightType.rawValue), area.areaRadius, area.superEllipticPower.x, area.superEllipticPower.y,
                 area.aspect] == (try reference.floats("area.default")))
    }

    /// Model I/O's black-body colors are matched within 0.015 from 2,000 K up; its method isn't documented.
    @Test(arguments: [2000, 3000, 4000, 5000, 6500, 10000, 40000])
    func colorTemperaturesApproximateModelIO(kelvin: Int) throws {
        let reference = try DataModelReference.named("camera-light")
        let light = PhysicallyPlausibleLight()
        light.setColor(temperature: Float(kelvin))
        let color = light.color
        #expect(close([color.x, color.y, color.z, color.w], try reference.floats("physical.temperature.\(kelvin)"),
                      tolerance: 0.015), "\(color)")
    }
}

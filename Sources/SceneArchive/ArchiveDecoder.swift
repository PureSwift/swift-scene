import BinaryParsing
import SceneCore
import SceneGraph

/// Reads an archive into a scene, checking as it goes: every count against the bytes left, every index against its
/// list, every range against its mesh, so that a damaged archive throws rather than traps in what it would build.
enum ArchiveDecoder {

    /// The most segments a primitive may ask for: more is damage, not a model.
    static let maximumSegments = 4096

    static func decode(_ bytes: [UInt8], into scene: Scene) throws(SceneArchiveError) {
        try bytes.withParserSpan { (input: inout ParserSpan) throws(SceneArchiveError) in
            var reader = ArchiveReader()
            try reader.read(&input, into: scene)
        }
    }
}

/// What has been read so far that later sections refer to.
struct ArchiveReader {

    private var strings: [String] = []
    private var materials: [Material] = []
    private var geometries: [Geometry] = []
    private var nodes: [Node] = []

    mutating func read(_ input: inout ParserSpan, into scene: Scene) throws(SceneArchiveError) {
        guard input.count >= 8 else { throw .notAnArchive }
        var magic: [UInt8] = []
        for _ in 0..<4 { magic.append(try u8(&input)) }
        guard magic == SceneArchiveFormat.magic else { throw .notAnArchive }
        let version = try u32(&input)
        guard version == SceneArchiveFormat.version else { throw .version(version) }

        let stringCount = try count(&input, each: 4)
        strings.reserveCapacity(stringCount)
        for _ in 0..<stringCount {
            let length = try count(&input, each: 1)
            do {
                strings.append(try String(parsingUTF8: &input, count: length))
            } catch {
                throw .truncated(offset: input.startPosition)
            }
        }

        let materialCount = try count(&input, each: 1)
        for _ in 0..<materialCount {
            materials.append(Material(try materialDescriptor(&input)))
        }

        let geometryCount = try count(&input, each: 1)
        for _ in 0..<geometryCount {
            let name = try optionalString(&input)
            let source: Geometry.Source
            switch try u8(&input) {
            case 0: source = .primitive(try primitive(&input))
            case 1: source = .mesh(try mesh(&input))
            default: throw invalid("geometry source", &input)
            }
            let listCount = try count(&input, each: 4)
            var list: [Material] = []
            for _ in 0..<listCount {
                list.append(materials[try index(&input, below: materials.count, "material")])
            }
            let geometry = Geometry(source, materials: list)
            geometry.name = name
            geometries.append(geometry)
        }

        let nodeCount = try count(&input, each: 1)
        guard nodeCount > 0 else { throw invalid("a scene without its root", &input) }
        for position in 0..<nodeCount {
            let parentIndex = Int(try i32(&input))
            let node: Node
            if position == 0 {
                guard parentIndex == -1 else { throw invalid("the root with a parent", &input) }
                node = scene.rootNode
            } else {
                // Depth-first: a parent comes before its children.
                guard parentIndex >= 0, parentIndex < position else { throw invalid("node parent", &input) }
                node = Node()
                nodes[parentIndex].addChild(node)
            }
            node.name = try optionalString(&input)
            let scale = try vector3(&input)
            let rotation = Quaternion(vector: try vector4(&input))
            let translation = try vector3(&input)
            let pivot = try flag(&input) ? try matrix(&input) : nil
            node.localTransform = LocalTransform(transform: Transform(scale: scale, rotation: rotation, translation: translation), pivot: pivot)
            let isHidden = try bool(&input)
            let opacity = try f32(&input)
            let categoryBitMask = try int(&input)
            node.visibility = Visibility(isHidden: isHidden, opacity: opacity, categoryBitMask: categoryBitMask)
            node.renderingOrder = try int(&input)
            node.isPaused = try bool(&input)
            let geometryIndex = Int(try i32(&input))
            if geometryIndex != -1 {
                guard geometryIndex >= 0, geometryIndex < geometries.count else { throw invalid("geometry index", &input) }
                node.geometry = geometries[geometryIndex]
            }
            if try flag(&input) {
                let name = try optionalString(&input)
                let camera = Camera(try cameraDescriptor(&input))
                camera.name = name
                node.camera = camera
            }
            if try flag(&input) {
                let name = try optionalString(&input)
                let light = Light(try lightDescriptor(&input))
                light.name = name
                node.light = light
            }
            nodes.append(node)
        }

        for node in nodes {
            let constraintCount = try count(&input, each: 1)
            var constraints: [Constraint] = []
            for _ in 0..<constraintCount {
                let kind = try u8(&input)
                let influence = try f32(&input)
                let constraint: Constraint
                switch kind {
                case 0:
                    let lookAt = LookAtConstraint(target: try target(&input))
                    lookAt.targetOffset = try vector3(&input)
                    lookAt.localFront = try vector3(&input)
                    lookAt.worldUp = try vector3(&input)
                    constraint = lookAt
                case 1:
                    let distance = DistanceConstraint(target: try target(&input))
                    distance.minimumDistance = try f32(&input)
                    distance.maximumDistance = try f32(&input)
                    constraint = distance
                case 2:
                    let billboard = BillboardConstraint()
                    billboard.freeAxes = BillboardConstraint.Axes(rawValue: try int(&input))
                    constraint = billboard
                case 3:
                    let acceleration = AccelerationConstraint()
                    acceleration.maximumLinearAcceleration = try f32(&input)
                    acceleration.maximumLinearVelocity = try f32(&input)
                    acceleration.decelerationDistance = try f32(&input)
                    acceleration.damping = try f32(&input)
                    constraint = acceleration
                default:
                    throw invalid("constraint kind", &input)
                }
                constraint.influence = influence
                constraints.append(constraint)
            }
            node.constraints = constraints
        }

        scene.background = try materialProperty(&input)
        scene.isPaused = try bool(&input)
        guard input.isEmpty else { throw invalid("bytes past the scene", &input) }
    }

    private func target(_ input: inout ParserSpan) throws(SceneArchiveError) -> Node? {
        let index = Int(try i32(&input))
        if index == -1 { return nil }
        guard index >= 0, index < nodes.count else { throw invalid("constraint target", &input) }
        return nodes[index]
    }

    // MARK: Meshes

    private func mesh(_ input: inout ParserSpan) throws(SceneArchiveError) -> MeshBuffer {
        let vertexCount = try count(&input, each: 0)
        let streamCount = try count(&input, each: 2)
        var streams: [VertexStream] = []
        for _ in 0..<streamCount {
            let semantic: VertexSemantic
            switch try u8(&input) {
            case 0: semantic = .position
            case 1: semantic = .normal
            case 2: semantic = .tangent
            case 3: semantic = .bitangent
            case 4: semantic = .color
            case 5:
                let channel = try int(&input)
                guard channel >= 0 else { throw invalid("texture coordinate channel", &input) }
                semantic = .textureCoordinate(channel)
            case 6: semantic = .jointIndices
            case 7: semantic = .jointWeights
            case 8:
                guard let name = try optionalString(&input) else { throw invalid("custom stream without a name", &input) }
                semantic = .custom(name)
            default: throw invalid("vertex semantic", &input)
            }
            let componentCount = try count(&input, each: 0)
            guard (1...16).contains(componentCount) else { throw invalid("stream components", &input) }
            let (total, overflow) = vertexCount.multipliedReportingOverflow(by: componentCount)
            guard !overflow else { throw invalid("stream size", &input) }
            streams.append(VertexStream(semantic: semantic, componentCount: componentCount, data: try floats(&input, count: total)))
        }
        // Vertices are what the streams hold: without streams, there are none to draw.
        guard !streams.isEmpty || vertexCount == 0 else { throw invalid("vertices without streams", &input) }
        var indices: IndexBuffer?
        let indexCount: Int
        switch try u8(&input) {
        case 0:
            indexCount = vertexCount
        case 1:
            indexCount = try count(&input, each: 2)
            var values: [UInt16] = []
            values.reserveCapacity(indexCount)
            for _ in 0..<indexCount {
                let value = try u16(&input)
                guard Int(value) < vertexCount else { throw invalid("index past the vertices", &input) }
                values.append(value)
            }
            indices = .uint16(values)
        case 2:
            indexCount = try count(&input, each: 4)
            var values: [UInt32] = []
            values.reserveCapacity(indexCount)
            for _ in 0..<indexCount {
                let value = try u32(&input)
                guard UInt64(value) < UInt64(vertexCount) else { throw invalid("index past the vertices", &input) }
                values.append(value)
            }
            indices = .uint32(values)
        default:
            throw invalid("index kind", &input)
        }
        let submeshCount = try count(&input, each: 1)
        var submeshes: [Submesh] = []
        for _ in 0..<submeshCount {
            let primitive = try primitiveType(&input)
            let lower = try count(&input, each: 0)
            let upper = try count(&input, each: 0)
            // Within the indices, or the vertices of a mesh without them.
            guard lower <= upper, upper <= indexCount else { throw invalid("submesh range", &input) }
            let materialIndex = try int(&input)
            guard materialIndex >= 0 else { throw invalid("submesh material", &input) }
            var submesh = Submesh(primitive: primitive, range: lower..<upper, materialIndex: materialIndex)
            submesh.name = try optionalString(&input)
            submeshes.append(submesh)
        }
        let bounds = BoundingBox(min: try vector3(&input), max: try vector3(&input))
        return MeshBuffer(vertexCount: vertexCount, streams: streams, indices: indices, submeshes: submeshes, bounds: bounds)
    }

    private func primitiveType(_ input: inout ParserSpan) throws(SceneArchiveError) -> PrimitiveType {
        switch try u8(&input) {
        case 0: .triangles
        case 1: .triangleStrip
        case 2: .lines
        case 3: .lineStrip
        case 4: .points
        default: throw invalid("primitive type", &input)
        }
    }

    private func primitive(_ input: inout ParserSpan) throws(SceneArchiveError) -> Primitive {
        func segments() throws(SceneArchiveError) -> Int {
            let value = try int(&input)
            guard (0...ArchiveDecoder.maximumSegments).contains(value) else { throw invalid("segment count", &input) }
            return value
        }
        switch try u8(&input) {
        case 0:
            return .box(width: try f32(&input), height: try f32(&input), length: try f32(&input),
                        chamferRadius: try f32(&input), chamferSegmentCount: try segments())
        case 1:
            return .sphere(radius: try f32(&input), segmentCount: try segments())
        case 2:
            return .plane(width: try f32(&input), height: try f32(&input), cornerRadius: try f32(&input), cornerSegmentCount: try segments())
        case 3:
            return .horizontalPlane(width: try f32(&input), length: try f32(&input), cornerRadius: try f32(&input),
                                    cornerSegmentCount: try segments())
        case 4:
            return .floor(width: try f32(&input), length: try f32(&input))
        case 5:
            return .cylinder(radius: try f32(&input), height: try f32(&input), radialSegmentCount: try segments())
        case 6:
            return .cone(topRadius: try f32(&input), bottomRadius: try f32(&input), height: try f32(&input), radialSegmentCount: try segments())
        case 7:
            return .tube(innerRadius: try f32(&input), outerRadius: try f32(&input), height: try f32(&input), radialSegmentCount: try segments())
        case 8:
            return .torus(ringRadius: try f32(&input), pipeRadius: try f32(&input), ringSegmentCount: try segments(),
                          pipeSegmentCount: try segments())
        case 9:
            return .pyramid(width: try f32(&input), height: try f32(&input), length: try f32(&input))
        case 10:
            return .capsule(capRadius: try f32(&input), height: try f32(&input), radialSegmentCount: try segments(),
                            capSegmentCount: try segments())
        default:
            throw invalid("primitive", &input)
        }
    }

    // MARK: Materials

    private func materialDescriptor(_ input: inout ParserSpan) throws(SceneArchiveError) -> MaterialDescriptor {
        var material = MaterialDescriptor()
        material.name = try optionalString(&input)
        material.lightingModel = switch try u8(&input) {
        case 0: .physicallyBased
        case 1: .blinn
        case 2: .phong
        case 3: .lambert
        case 4: .unlit
        default: throw invalid("lighting model", &input)
        }
        material.alphaMode = switch try u8(&input) {
        case 0: .legacy
        case 1: .opaque
        case 2: .mask(cutoff: try f32(&input))
        case 3: .blend
        default: throw invalid("alpha mode", &input)
        }
        material.diffuse = try materialProperty(&input)
        material.ambient = try materialProperty(&input)
        material.specular = try materialProperty(&input)
        material.emission = try materialProperty(&input)
        material.normal = try materialProperty(&input)
        material.metalness = try materialProperty(&input)
        material.roughness = try materialProperty(&input)
        material.ambientOcclusion = try materialProperty(&input)
        material.transparent = try materialProperty(&input)
        material.custom = try materialProperty(&input)
        material.diffuseFactor = try vector4(&input)
        material.emissionFactor = try vector3(&input)
        material.metalnessFactor = try f32(&input)
        material.roughnessFactor = try f32(&input)
        material.shininess = try f32(&input)
        material.transparency = try f32(&input)
        material.isDoubleSided = try bool(&input)
        material.cullMode = switch try u8(&input) {
        case 0: .back
        case 1: .front
        default: throw invalid("cull mode", &input)
        }
        material.blendMode = switch try u8(&input) {
        case 0: .alpha
        case 1: .add
        case 2: .multiply
        case 3: .replace
        default: throw invalid("blend mode", &input)
        }
        material.writesToDepthBuffer = try bool(&input)
        material.readsFromDepthBuffer = try bool(&input)
        material.writesToColorBuffer = try bool(&input)
        material.clearcoat = try f32(&input)
        material.clearcoatRoughness = try f32(&input)

        let modifierCount = try count(&input, each: 5)
        for _ in 0..<modifierCount {
            let entryPoint: ShaderModifierEntryPoint = switch try u8(&input) {
            case 0: .geometry
            case 1: .surface
            case 2: .lightingModel
            case 3: .fragment
            default: throw invalid("shader modifier entry point", &input)
            }
            material.shaderModifiers[entryPoint] = try optionalString(&input) ?? ""
        }
        let uniformCount = try count(&input, each: 5)
        for _ in 0..<uniformCount {
            guard let name = try optionalString(&input) else { throw invalid("uniform without a name", &input) }
            let value: ShaderUniformValue = switch try u8(&input) {
            case 0: .int(Int32(bitPattern: try u32(&input)))
            case 1: .float(try f32(&input))
            case 2: .vector2(SIMD2(try f32(&input), try f32(&input)))
            case 3: .vector3(try vector3(&input))
            case 4: .vector4(try vector4(&input))
            case 5: .matrix4(try matrix(&input))
            default: throw invalid("uniform value", &input)
            }
            material.shaderUniforms[name] = value
        }
        return material
    }

    private func materialProperty(_ input: inout ParserSpan) throws(SceneArchiveError) -> MaterialProperty {
        let contents: MaterialContents
        switch try u8(&input) {
        case 0: contents = .none
        case 1: contents = .color(try vector4(&input))
        case 2: contents = .scalar(try f32(&input))
        case 3:
            guard let name = try optionalString(&input) else { throw invalid("texture without a name", &input) }
            contents = .texture(.named(name))
        case 4:
            guard let path = try optionalString(&input) else { throw invalid("texture without a path", &input) }
            contents = .texture(.path(path))
        case 5: contents = .texture(.image(try image(&input)))
        default: throw invalid("material contents", &input)
        }
        let intensity = try f32(&input)
        let sampler = TextureSampler(
            wrapS: try wrapMode(&input), wrapT: try wrapMode(&input),
            minificationFilter: try filterMode(&input), magnificationFilter: try filterMode(&input),
            mipFilter: try filterMode(&input), maxAnisotropy: try f32(&input)
        )
        let channel = try int(&input)
        guard channel >= 0 else { throw invalid("mapping channel", &input) }
        var property = MaterialProperty(contents, intensity: intensity, sampler: sampler, mappingChannel: channel,
                                        contentsTransform: try matrix(&input))
        property.hasTranslucentImage = try bool(&input)
        return property
    }

    private func image(_ input: inout ParserSpan) throws(SceneArchiveError) -> ImageBuffer {
        let width = try count(&input, each: 0)
        let height = try count(&input, each: 0)
        let format: ImageBuffer.PixelFormat = switch try u8(&input) {
        case 0: .rgba8
        case 1: .bgra8
        case 2: .argb8
        case 3: .rgb8
        case 4: .rgb555
        case 5: .r8
        case 6: .rgba32Float
        default: throw invalid("pixel format", &input)
        }
        let bytesPerRow = try count(&input, each: 0)
        let (row, rowOverflow) = width.multipliedReportingOverflow(by: format.bytesPerPixel)
        guard !rowOverflow, bytesPerRow >= row else { throw invalid("image row", &input) }
        let (size, overflow) = bytesPerRow.multipliedReportingOverflow(by: height)
        guard !overflow, size <= input.count else { throw .truncated(offset: input.startPosition) }
        let pixels: [UInt8]
        do {
            pixels = try [UInt8](parsing: &input, byteCount: size)
        } catch {
            throw .truncated(offset: input.startPosition)
        }
        return ImageBuffer(width: width, height: height, format: format, bytesPerRow: bytesPerRow, pixels: pixels)
    }

    private func wrapMode(_ input: inout ParserSpan) throws(SceneArchiveError) -> TextureWrapMode {
        switch try u8(&input) {
        case 0: .clamp
        case 1: .repeat
        case 2: .clampToBorder
        case 3: .mirror
        default: throw invalid("wrap mode", &input)
        }
    }

    private func filterMode(_ input: inout ParserSpan) throws(SceneArchiveError) -> TextureFilterMode {
        switch try u8(&input) {
        case 0: .none
        case 1: .nearest
        case 2: .linear
        default: throw invalid("filter mode", &input)
        }
    }

    // MARK: Cameras and lights

    private func cameraDescriptor(_ input: inout ParserSpan) throws(SceneArchiveError) -> CameraDescriptor {
        let fieldOfView = try f32(&input)
        let direction: CameraDescriptor.ProjectionDirection = switch try u8(&input) {
        case 0: .vertical
        case 1: .horizontal
        default: throw invalid("projection direction", &input)
        }
        return CameraDescriptor(
            fieldOfView: fieldOfView, projectionDirection: direction, usesOrthographicProjection: try bool(&input),
            orthographicScale: try f32(&input), zNear: try f32(&input), zFar: try f32(&input),
            aspectRatio: try flag(&input) ? try f32(&input) : nil
        )
    }

    private func lightDescriptor(_ input: inout ParserSpan) throws(SceneArchiveError) -> LightDescriptor {
        let kind: LightDescriptor.Kind = switch try u8(&input) {
        case 0: .ambient
        case 1: .directional
        case 2: .omni
        case 3: .spot
        default: throw invalid("light kind", &input)
        }
        let falloff: LightDescriptor.FalloffModel
        switch try u8(&input) {
        case 0: falloff = .legacy
        case 1: falloff = .inverseSquare
        case 2:
            let constant = try f32(&input), linear = try f32(&input), quadratic = try f32(&input)
            let spot: LightDescriptor.SpotFalloff = switch try u8(&input) {
            case 0: .none
            case 1: .linear
            case 2: .exponential
            case 3: .cosine
            case 4: .smoothCubic
            default: throw invalid("spot falloff", &input)
            }
            falloff = .reciprocal(constant: constant, linear: linear, quadratic: quadratic, spot: spot)
        case 3: falloff = .windowed
        default: throw invalid("falloff model", &input)
        }
        return LightDescriptor(
            kind: kind, color: try vector3(&input), intensity: try f32(&input), temperature: try f32(&input),
            castsShadow: try bool(&input), attenuationStartDistance: try f32(&input),
            attenuationEndDistance: try f32(&input), attenuationFalloffExponent: try f32(&input),
            spotInnerAngle: try f32(&input), spotOuterAngle: try f32(&input), falloffModel: falloff
        )
    }

    // MARK: Values

    private func optionalString(_ input: inout ParserSpan) throws(SceneArchiveError) -> String? {
        let index = Int(try u32(&input))
        if index == 0 { return nil }
        guard index <= strings.count else { throw invalid("string index", &input) }
        return strings[index - 1]
    }

    private func index(_ input: inout ParserSpan, below limit: Int, _ what: String) throws(SceneArchiveError) -> Int {
        let value = Int(try u32(&input))
        guard value < limit else { throw invalid(what + " index", &input) }
        return value
    }
}

// MARK: Primitive reads

private func invalid(_ what: String, _ input: inout ParserSpan) -> SceneArchiveError {
    .invalid(what, offset: input.startPosition)
}

private func u8(_ input: inout ParserSpan) throws(SceneArchiveError) -> UInt8 {
    do { return try UInt8(parsing: &input) } catch { throw .truncated(offset: input.startPosition) }
}

private func u16(_ input: inout ParserSpan) throws(SceneArchiveError) -> UInt16 {
    do { return try UInt16(parsingLittleEndian: &input) } catch { throw .truncated(offset: input.startPosition) }
}

private func u32(_ input: inout ParserSpan) throws(SceneArchiveError) -> UInt32 {
    do { return try UInt32(parsingLittleEndian: &input) } catch { throw .truncated(offset: input.startPosition) }
}

private func i32(_ input: inout ParserSpan) throws(SceneArchiveError) -> Int32 {
    Int32(bitPattern: try u32(&input))
}

/// A 64-bit integer that must fit an `Int`, which on 32-bit wasm is 32 bits.
private func int(_ input: inout ParserSpan) throws(SceneArchiveError) -> Int {
    let value: Int64
    do { value = try Int64(parsingLittleEndian: &input) } catch { throw .truncated(offset: input.startPosition) }
    guard let int = Int(exactly: value) else { throw invalid("integer too large", &input) }
    return int
}

private func bool(_ input: inout ParserSpan) throws(SceneArchiveError) -> Bool {
    switch try u8(&input) {
    case 0: return false
    case 1: return true
    default: throw invalid("flag", &input)
    }
}

/// Whether an optional value follows.
private func flag(_ input: inout ParserSpan) throws(SceneArchiveError) -> Bool { try bool(&input) }

/// A count of things each at least `each` bytes long, which the bytes left must have room for: a damaged count is
/// found before anything that size is made.
private func count(_ input: inout ParserSpan, each: Int) throws(SceneArchiveError) -> Int {
    let value = Int(try u32(&input))
    guard each == 0 || value <= input.count / each else { throw .truncated(offset: input.startPosition) }
    return value
}

private func f32(_ input: inout ParserSpan) throws(SceneArchiveError) -> Float {
    Float(bitPattern: try u32(&input))
}

private func vector3(_ input: inout ParserSpan) throws(SceneArchiveError) -> SIMD3<Float> {
    SIMD3(try f32(&input), try f32(&input), try f32(&input))
}

private func vector4(_ input: inout ParserSpan) throws(SceneArchiveError) -> SIMD4<Float> {
    SIMD4(try f32(&input), try f32(&input), try f32(&input), try f32(&input))
}

private func matrix(_ input: inout ParserSpan) throws(SceneArchiveError) -> Matrix4x4 {
    var elements: [Float] = []
    elements.reserveCapacity(16)
    for _ in 0..<16 { elements.append(try f32(&input)) }
    return Matrix4x4(columnMajor: elements)
}

/// `count` floats, in one copy where the machine is little-endian.
private func floats(_ input: inout ParserSpan, count: Int) throws(SceneArchiveError) -> [Float] {
    let (size, overflow) = count.multipliedReportingOverflow(by: 4)
    guard !overflow, size <= input.count else { throw .truncated(offset: input.startPosition) }
    let bytes: [UInt8]
    do { bytes = try [UInt8](parsing: &input, byteCount: size) } catch { throw .truncated(offset: input.startPosition) }
    var values = [Float](repeating: 0, count: count)
    #if _endian(little)
    values.withUnsafeMutableBytes { destination in
        bytes.withUnsafeBytes { destination.copyMemory(from: $0) }
    }
    #else
    for index in 0..<count {
        let p = index * 4
        values[index] = Float(bitPattern: UInt32(bytes[p]) | UInt32(bytes[p + 1]) << 8 | UInt32(bytes[p + 2]) << 16 | UInt32(bytes[p + 3]) << 24)
    }
    #endif
    return values
}

import SceneCore
import SceneGraph

/// Writes a scene's sections, interning strings as it goes; `finish()` puts the header and the string table first.
struct ArchiveEncoder {

    private var body = ArchiveWriter()
    private var strings: [String] = []
    private var stringIndices: [String: UInt32] = [:]

    mutating func finish() -> [UInt8] {
        var head = ArchiveWriter()
        head.bytes.append(contentsOf: SceneArchiveFormat.magic)
        head.u32(SceneArchiveFormat.version)
        head.count(strings.count)
        for string in strings {
            let utf8 = Array(string.utf8)
            head.count(utf8.count)
            head.bytes.append(contentsOf: utf8)
        }
        return head.bytes + body.bytes
    }

    // MARK: Scene

    mutating func encode(_ scene: Scene) throws(SceneArchiveError) {
        // The tree depth-first, and what its nodes share.
        var nodes: [Node] = []
        var nodeIndices: [ObjectIdentifier: Int] = [:]
        var geometries: [Geometry] = []
        var geometryIndices: [ObjectIdentifier: Int] = [:]
        var materials: [Material] = []
        var materialIndices: [ObjectIdentifier: Int] = [:]
        func visit(_ node: Node) {
            nodeIndices[ObjectIdentifier(node)] = nodes.count
            nodes.append(node)
            if let geometry = node.geometry, geometryIndices[ObjectIdentifier(geometry)] == nil {
                geometryIndices[ObjectIdentifier(geometry)] = geometries.count
                geometries.append(geometry)
                for material in geometry.materials where materialIndices[ObjectIdentifier(material)] == nil {
                    materialIndices[ObjectIdentifier(material)] = materials.count
                    materials.append(material)
                }
            }
            for child in node.children { visit(child) }
        }
        visit(scene.rootNode)

        body.count(materials.count)
        for material in materials { write(material.descriptor) }

        body.count(geometries.count)
        for geometry in geometries {
            optionalString(geometry.name)
            switch geometry.source {
            case .primitive(let primitive):
                body.u8(0)
                write(primitive)
            case .mesh(let mesh):
                body.u8(1)
                write(mesh)
            }
            let list = geometry.materials
            body.count(list.count)
            for material in list { body.count(materialIndices[ObjectIdentifier(material)]!) }
        }

        body.count(nodes.count)
        for node in nodes {
            guard node.particleSystems.isEmpty else { throw .unsupported("particle systems") }
            body.i32(node.parent.flatMap { nodeIndices[ObjectIdentifier($0)] }.map(Int32.init) ?? -1)
            optionalString(node.name)
            let local = node.localTransform
            body.vector(local.transform.scale)
            body.vector(local.transform.rotation.vector)
            body.vector(local.transform.translation)
            if let pivot = local.pivot {
                body.u8(1)
                body.matrix(pivot)
            } else {
                body.u8(0)
            }
            let visibility = node.visibility
            body.bool(visibility.isHidden)
            body.f32(visibility.opacity)
            body.i64(visibility.categoryBitMask)
            body.i64(node.renderingOrder)
            body.bool(node.isPaused)
            body.i32(node.geometry.map { Int32(geometryIndices[ObjectIdentifier($0)]!) } ?? -1)
            if let camera = node.camera {
                body.u8(1)
                optionalString(camera.name)
                write(camera.descriptor)
            } else {
                body.u8(0)
            }
            if let light = node.light {
                body.u8(1)
                optionalString(light.name)
                write(light.descriptor)
            } else {
                body.u8(0)
            }
        }

        // Constraints, after every node has its index for targets.
        for node in nodes {
            body.count(node.constraints.count)
            for constraint in node.constraints {
                func target(_ node: Node?) throws(SceneArchiveError) -> Int32 {
                    guard let node else { return -1 }
                    guard let index = nodeIndices[ObjectIdentifier(node)] else {
                        throw .unsupported("a constraint whose target isn't in the scene")
                    }
                    return Int32(index)
                }
                if let lookAt = constraint as? LookAtConstraint {
                    body.u8(0)
                    body.f32(lookAt.influence)
                    body.i32(try target(lookAt.target))
                    body.vector(lookAt.targetOffset)
                    body.vector(lookAt.localFront)
                    body.vector(lookAt.worldUp)
                } else if let distance = constraint as? DistanceConstraint {
                    body.u8(1)
                    body.f32(distance.influence)
                    body.i32(try target(distance.target))
                    body.f32(distance.minimumDistance)
                    body.f32(distance.maximumDistance)
                } else if let billboard = constraint as? BillboardConstraint {
                    body.u8(2)
                    body.f32(billboard.influence)
                    body.i64(billboard.freeAxes.rawValue)
                } else if let acceleration = constraint as? AccelerationConstraint {
                    body.u8(3)
                    body.f32(acceleration.influence)
                    body.f32(acceleration.maximumLinearAcceleration)
                    body.f32(acceleration.maximumLinearVelocity)
                    body.f32(acceleration.decelerationDistance)
                    body.f32(acceleration.damping)
                } else {
                    throw .unsupported("a constraint made by a closure, or of another kind")
                }
            }
        }

        write(scene.background)
        body.bool(scene.isPaused)
    }

    // MARK: Strings

    /// A string by its index in the table, counted from 1; 0 is nil.
    private mutating func optionalString(_ string: String?) {
        guard let string else {
            body.u32(0)
            return
        }
        if let index = stringIndices[string] {
            body.u32(index)
            return
        }
        strings.append(string)
        let index = UInt32(strings.count)
        stringIndices[string] = index
        body.u32(index)
    }

    // MARK: Meshes

    private mutating func write(_ mesh: MeshBuffer) {
        body.count(mesh.vertexCount)
        body.count(mesh.streams.count)
        for stream in mesh.streams {
            switch stream.semantic {
            case .position: body.u8(0)
            case .normal: body.u8(1)
            case .tangent: body.u8(2)
            case .bitangent: body.u8(3)
            case .color: body.u8(4)
            case .textureCoordinate(let channel):
                body.u8(5)
                body.i64(channel)
            case .jointIndices: body.u8(6)
            case .jointWeights: body.u8(7)
            case .custom(let name):
                body.u8(8)
                optionalString(name)
            }
            body.count(stream.componentCount)
            // vertexCount × componentCount floats: the stream's length follows from the mesh's.
            body.floats(stream.data)
        }
        switch mesh.indices {
        case nil:
            body.u8(0)
        case .uint16(let indices)?:
            body.u8(1)
            body.count(indices.count)
            for index in indices { body.u16(index) }
        case .uint32(let indices)?:
            body.u8(2)
            body.count(indices.count)
            for index in indices { body.u32(index) }
        }
        body.count(mesh.submeshes.count)
        for submesh in mesh.submeshes {
            body.u8(Self.code(submesh.primitive))
            body.count(submesh.range.lowerBound)
            body.count(submesh.range.upperBound)
            body.i64(submesh.materialIndex)
            optionalString(submesh.name)
        }
        body.vector(mesh.bounds.min)
        body.vector(mesh.bounds.max)
    }

    static func code(_ primitive: PrimitiveType) -> UInt8 {
        switch primitive {
        case .triangles: 0
        case .triangleStrip: 1
        case .lines: 2
        case .lineStrip: 3
        case .points: 4
        }
    }

    private mutating func write(_ primitive: Primitive) {
        switch primitive {
        case let .box(width, height, length, radius, segments):
            body.u8(0); body.f32(width); body.f32(height); body.f32(length); body.f32(radius); body.i64(segments)
        case let .sphere(radius, segments):
            body.u8(1); body.f32(radius); body.i64(segments)
        case let .plane(width, height, radius, segments):
            body.u8(2); body.f32(width); body.f32(height); body.f32(radius); body.i64(segments)
        case let .horizontalPlane(width, length, radius, segments):
            body.u8(3); body.f32(width); body.f32(length); body.f32(radius); body.i64(segments)
        case let .floor(width, length):
            body.u8(4); body.f32(width); body.f32(length)
        case let .cylinder(radius, height, segments):
            body.u8(5); body.f32(radius); body.f32(height); body.i64(segments)
        case let .cone(top, bottom, height, segments):
            body.u8(6); body.f32(top); body.f32(bottom); body.f32(height); body.i64(segments)
        case let .tube(inner, outer, height, segments):
            body.u8(7); body.f32(inner); body.f32(outer); body.f32(height); body.i64(segments)
        case let .torus(ring, pipe, segments, pipeSegments):
            body.u8(8); body.f32(ring); body.f32(pipe); body.i64(segments); body.i64(pipeSegments)
        case let .pyramid(width, height, length):
            body.u8(9); body.f32(width); body.f32(height); body.f32(length)
        case let .capsule(radius, height, segments, capSegments):
            body.u8(10); body.f32(radius); body.f32(height); body.i64(segments); body.i64(capSegments)
        }
    }

    // MARK: Materials

    private mutating func write(_ material: MaterialDescriptor) {
        optionalString(material.name)
        switch material.lightingModel {
        case .physicallyBased: body.u8(0)
        case .blinn: body.u8(1)
        case .phong: body.u8(2)
        case .lambert: body.u8(3)
        case .unlit: body.u8(4)
        }
        switch material.alphaMode {
        case .legacy: body.u8(0)
        case .opaque: body.u8(1)
        case .mask(let cutoff):
            body.u8(2)
            body.f32(cutoff)
        case .blend: body.u8(3)
        }
        for property in [material.diffuse, material.ambient, material.specular, material.emission, material.normal,
                         material.metalness, material.roughness, material.ambientOcclusion, material.transparent,
                         material.custom] {
            write(property)
        }
        body.vector(material.diffuseFactor)
        body.vector(material.emissionFactor)
        body.f32(material.metalnessFactor)
        body.f32(material.roughnessFactor)
        body.f32(material.shininess)
        body.f32(material.transparency)
        body.bool(material.isDoubleSided)
        body.u8(material.cullMode == .back ? 0 : 1)
        switch material.blendMode {
        case .alpha: body.u8(0)
        case .add: body.u8(1)
        case .multiply: body.u8(2)
        case .replace: body.u8(3)
        }
        body.bool(material.writesToDepthBuffer)
        body.bool(material.readsFromDepthBuffer)
        body.bool(material.writesToColorBuffer)
        body.f32(material.clearcoat)
        body.f32(material.clearcoatRoughness)

        // Dictionaries in a fixed order, so the same scene always makes the same bytes.
        let modifiers = material.shaderModifiers.sorted { $0.key.rawValue < $1.key.rawValue }
        body.count(modifiers.count)
        for (entryPoint, source) in modifiers {
            switch entryPoint {
            case .geometry: body.u8(0)
            case .surface: body.u8(1)
            case .lightingModel: body.u8(2)
            case .fragment: body.u8(3)
            }
            optionalString(source)
        }
        let uniforms = material.shaderUniforms.sorted { $0.key < $1.key }
        body.count(uniforms.count)
        for (name, value) in uniforms {
            optionalString(name)
            switch value {
            case .int(let int):
                body.u8(0)
                body.u32(UInt32(bitPattern: int))
            case .float(let float):
                body.u8(1)
                body.f32(float)
            case .vector2(let vector):
                body.u8(2)
                body.vector(vector)
            case .vector3(let vector):
                body.u8(3)
                body.vector(vector)
            case .vector4(let vector):
                body.u8(4)
                body.vector(vector)
            case .matrix4(let matrix):
                body.u8(5)
                body.matrix(matrix)
            }
        }
    }

    private mutating func write(_ property: MaterialProperty) {
        switch property.contents {
        case .none:
            body.u8(0)
        case .color(let color):
            body.u8(1)
            body.vector(color)
        case .scalar(let value):
            body.u8(2)
            body.f32(value)
        case .texture(.named(let name)):
            body.u8(3)
            optionalString(name)
        case .texture(.path(let path)):
            body.u8(4)
            optionalString(path)
        case .texture(.image(let image)):
            body.u8(5)
            write(image)
        }
        body.f32(property.intensity)
        let sampler = property.sampler
        body.u8(Self.code(sampler.wrapS))
        body.u8(Self.code(sampler.wrapT))
        body.u8(Self.code(sampler.minificationFilter))
        body.u8(Self.code(sampler.magnificationFilter))
        body.u8(Self.code(sampler.mipFilter))
        body.f32(sampler.maxAnisotropy)
        body.i64(property.mappingChannel)
        body.matrix(property.contentsTransform)
        body.bool(property.hasTranslucentImage)
    }

    private mutating func write(_ image: ImageBuffer) {
        body.count(image.width)
        body.count(image.height)
        switch image.format {
        case .rgba8: body.u8(0)
        case .bgra8: body.u8(1)
        case .argb8: body.u8(2)
        case .rgb8: body.u8(3)
        case .rgb555: body.u8(4)
        case .r8: body.u8(5)
        case .rgba32Float: body.u8(6)
        }
        body.count(image.bytesPerRow)
        // Exactly its rows: an image may carry bytes past its last.
        let size = image.bytesPerRow * image.height
        body.bytes.append(contentsOf: image.pixels[0 ..< size])
    }

    static func code(_ mode: TextureWrapMode) -> UInt8 {
        switch mode {
        case .clamp: 0
        case .repeat: 1
        case .clampToBorder: 2
        case .mirror: 3
        }
    }

    static func code(_ mode: TextureFilterMode) -> UInt8 {
        switch mode {
        case .none: 0
        case .nearest: 1
        case .linear: 2
        }
    }

    // MARK: Cameras and lights

    private mutating func write(_ camera: CameraDescriptor) {
        body.f32(camera.fieldOfView)
        body.u8(camera.projectionDirection == .vertical ? 0 : 1)
        body.bool(camera.usesOrthographicProjection)
        body.f32(camera.orthographicScale)
        body.f32(camera.zNear)
        body.f32(camera.zFar)
        if let aspectRatio = camera.aspectRatio {
            body.u8(1)
            body.f32(aspectRatio)
        } else {
            body.u8(0)
        }
    }

    private mutating func write(_ light: LightDescriptor) {
        switch light.kind {
        case .ambient: body.u8(0)
        case .directional: body.u8(1)
        case .omni: body.u8(2)
        case .spot: body.u8(3)
        }
        switch light.falloffModel {
        case .legacy: body.u8(0)
        case .inverseSquare: body.u8(1)
        case .windowed: body.u8(3)
        case let .reciprocal(constant, linear, quadratic, spot):
            body.u8(2)
            body.f32(constant)
            body.f32(linear)
            body.f32(quadratic)
            switch spot {
            case .none: body.u8(0)
            case .linear: body.u8(1)
            case .exponential: body.u8(2)
            case .cosine: body.u8(3)
            case .smoothCubic: body.u8(4)
            }
        }
        body.vector(light.color)
        body.f32(light.intensity)
        body.f32(light.temperature)
        body.bool(light.castsShadow)
        body.f32(light.attenuationStartDistance)
        body.f32(light.attenuationEndDistance)
        body.f32(light.attenuationFalloffExponent)
        body.f32(light.spotInnerAngle)
        body.f32(light.spotOuterAngle)
    }
}

/// Little-endian bytes.
struct ArchiveWriter {

    var bytes: [UInt8] = []

    mutating func u8(_ value: UInt8) { bytes.append(value) }

    mutating func bool(_ value: Bool) { bytes.append(value ? 1 : 0) }

    mutating func u16(_ value: UInt16) {
        bytes.append(UInt8(truncatingIfNeeded: value))
        bytes.append(UInt8(truncatingIfNeeded: value >> 8))
    }

    mutating func u32(_ value: UInt32) {
        for shift in stride(from: 0, to: 32, by: 8) { bytes.append(UInt8(truncatingIfNeeded: value >> UInt32(shift))) }
    }

    mutating func i32(_ value: Int32) { u32(UInt32(bitPattern: value)) }

    mutating func i64(_ value: Int) {
        let value = UInt64(bitPattern: Int64(value))
        for shift in stride(from: 0, to: 64, by: 8) { bytes.append(UInt8(truncatingIfNeeded: value >> UInt64(shift))) }
    }

    /// A count or size: 32 bits, which every list in a scene fits.
    mutating func count(_ value: Int) { u32(UInt32(value)) }

    mutating func f32(_ value: Float) { u32(value.bitPattern) }

    mutating func vector(_ value: SIMD2<Float>) { f32(value.x); f32(value.y) }

    mutating func vector(_ value: SIMD3<Float>) { f32(value.x); f32(value.y); f32(value.z) }

    mutating func vector(_ value: SIMD4<Float>) { f32(value.x); f32(value.y); f32(value.z); f32(value.w) }

    mutating func matrix(_ value: Matrix4x4) {
        for element in value.columnMajorElements { f32(element) }
    }

    /// Floats as their bytes, in one copy where the machine is little-endian, as every host is.
    mutating func floats(_ values: [Float]) {
        #if _endian(little)
        values.withUnsafeBytes { bytes.append(contentsOf: $0) }
        #else
        for value in values { f32(value) }
        #endif
    }
}

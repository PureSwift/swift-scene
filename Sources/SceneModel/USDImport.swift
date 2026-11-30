#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif
import SceneCore
import SceneFormats
import SceneUSD

/// Model I/O's USD loading, over SceneUSD's composed stage and its schema readers.
///
/// - Every prim but shading prims becomes an object, its children sorted by name. Meshes become `ModelMesh` and
///   cameras `ModelCamera`; everything else, lights included, a plain `ModelObject`.
/// - Xforms, skeleton roots, skeletons, meshes and cameras get a `ModelTransformStack` of their operations, timed in
///   seconds (time code over time codes per second); a static operation is one key at time 0. Operations are named
///   without the `xformOp:` prefix, and rotations stay in degrees. Other prims have no transform.
/// - A `Skeleton` becomes a `ModelSkeleton` with its joints and its bind and rest transforms, in double precision,
///   and an animation bind component naming the animation it plays, with an identity bind transform.
/// - A `SkelAnimation` isn't part of the hierarchy: it becomes a `ModelPackedJointAnimation` in the asset's
///   animations, named by its prim's path. A channel's samples are its keys; a channel without samples is keyed at
///   time 0. Rotations come as x, y, z, w.
/// - A mesh bound to a skeleton gets an animation bind component naming the skeleton, with its
///   `geomBindTransform` or identity, and its joint influences as `jointIndices` (`uShort` times the element size)
///   and `jointWeights` (`float` times the element size), each in its own buffer after the others. Constant
///   influences are repeated for every vertex.
/// - Units and the up axis are left as authored; the asset reports the up axis.
/// - A mesh keeps each point at its own index the first time a corner uses it, and adds a vertex for each corner
///   whose interpolated values come from elsewhere. Quads are cut `0 1 2`, `0 2 3` and larger polygons ear-clipped.
///   With `preserveTopology` it's one variable-topology submesh with vertices in corner order. Attributes go in a
///   buffer each: position, normal, texture coordinate, and the display color as a float4.
/// - A bound Preview Surface becomes a physically plausible material with Preview Surface's defaults, its
///   metallic, roughness and clearcoat inputs in place, and its other authored inputs added under their own names.
///   An unbound mesh gets a basic material named `material`.
struct USDImport {
    let stage: USDStage
    let allocator: any ModelMeshBufferAllocator
    let preserveTopology: Bool
    /// Finds the image files texture shaders name.
    let resolver: (any ModelAssetResolver)?
    /// The USDZ package the stage came from, and the path Model I/O names its textures by: `<path>[<member>]`.
    struct Package {
        var path: String
        var archive: USDZArchive
    }
    let package: Package?
    private var materials: [String: ModelMaterial] = [:]
    private let timeCodesPerSecond: Double
    /// Skeletons by prim path, and the objects that name a skeleton or an animation, wired up once all are made.
    private var skeletons: [String: ModelSkeleton] = [:]
    private var skeletonBindings: [(component: ModelAnimationBindComponent, skeleton: String)] = []
    private var animationBindings: [(component: ModelAnimationBindComponent, animation: String)] = []
    private var animationPrims: [USDPrim] = []

    init(stage: USDStage, allocator: any ModelMeshBufferAllocator, preserveTopology: Bool, resolver: (any ModelAssetResolver)? = nil,
         package: Package? = nil) {
        self.stage = stage
        self.package = package
        self.allocator = allocator
        self.preserveTopology = preserveTopology
        self.resolver = resolver
        timeCodesPerSecond = Self.number(stage.metadata["timeCodesPerSecond"]) ?? 24
    }

    static func number(_ value: USDValue?) -> Double? {
        guard case .number(let spelling) = value else { return nil }
        return Double(spelling)
    }

    /// Fills `asset` with the stage's objects and timing.
    mutating func load(into asset: ModelAsset) throws(ModelIOError) {
        asset.startTime = (Self.number(stage.metadata["startTimeCode"]) ?? 0) / timeCodesPerSecond
        asset.endTime = (Self.number(stage.metadata["endTimeCode"]) ?? 0) / timeCodesPerSecond
        asset.frameInterval = 1 / timeCodesPerSecond
        if case .string("Z") = stage.metadata["upAxis"] { asset.upAxis = SIMD3(0, 0, 1) }
        for prim in stage.rootPrims.sorted(by: { $0.name < $1.name }) {
            if let object = try object(prim) { asset.add(object) }
        }
        var animations: [String: ModelPackedJointAnimation] = [:]
        for prim in animationPrims {
            do {
                let animation = try jointAnimation(prim)
                animations[prim.path] = animation
                asset.animations.add(animation)
            } catch {
                throw .malformed("\(prim.path): \(error)")
            }
        }
        for (component, path) in skeletonBindings { component.skeleton = skeletons[path] }
        for (component, path) in animationBindings { component.jointAnimation = animations[path] }
    }

    private mutating func object(_ prim: USDPrim) throws(ModelIOError) -> ModelObject? {
        if case .boolean(false) = prim.metadata["active"] { return nil }
        let type = prim.typeName ?? ""
        if ["Material", "Shader", "NodeGraph", "GeomSubset"].contains(type) { return nil }
        if type == "SkelAnimation" {
            animationPrims.append(prim)
            return nil
        }
        let object: ModelObject
        do {
            switch type {
            case "Mesh": object = try mesh(prim)
            case "Camera": object = try camera(prim)
            case "Skeleton": object = try skeleton(prim)
            default: object = ModelObject(name: prim.name)
            }
            if ["Xform", "SkelRoot", "Skeleton", "Mesh", "Camera"].contains(type) { object.transform = try transformStack(prim) }
            // Model I/O lists the bind component after the transform.
            if let bind = object.animationBind {
                object.animationBind = nil
                object.animationBind = bind
            }
            if case .string("invisible") = prim[property: "visibility"]?.value { object.isHidden = true }
        } catch {
            throw .malformed("\(prim.path): \(error)")
        }
        for child in prim.children.sorted(by: { $0.name < $1.name }) {
            if let made = try self.object(child) { object.addChild(made) }
        }
        return object
    }

    // MARK: Transforms

    private func transformStack(_ prim: USDPrim) throws(SceneFormatError) -> ModelTransformStack {
        let stack = ModelTransformStack()
        let (operations, resets) = try USDTransformOperation.operations(prim)
        stack.resetsTransform = resets
        for operation in operations {
            var keys: [(Double, [Float])] = operation.samples.map { ($0.time / timeCodesPerSecond, $0.value) }
            if keys.isEmpty, let value = operation.value { keys = [(0, value)] }
            let kind: ModelTransformOp.Kind
            let values: ModelTransformOp.Values
            func vectors() -> AnimatedValue<SIMD3<Float>> {
                var animated = AnimatedValue<SIMD3<Float>>()
                for (time, v) in keys { animated.set(SIMD3(v[0], v[1], v[2]), at: time) }
                return animated
            }
            func scalars() -> AnimatedValue<Float> {
                var animated = AnimatedValue<Float>()
                for (time, v) in keys { animated.set(v[0], at: time) }
                return animated
            }
            switch operation.kind {
            case .translate: (kind, values) = (.translate, .vector(vectors()))
            case .scale: (kind, values) = (.scale, .vector(vectors()))
            case .rotateX: (kind, values) = (.rotateX, .scalar(scalars()))
            case .rotateY: (kind, values) = (.rotateY, .scalar(scalars()))
            case .rotateZ: (kind, values) = (.rotateZ, .scalar(scalars()))
            case .rotate(let axes):
                guard let order = TransformRotationOrder(axes: axes) else { throw .unsupported("USD rotation order \(axes)") }
                (kind, values) = (.rotate(order: order), .vector(vectors()))
            case .orient:
                var animated = AnimatedValue<Quaternion>()
                for (time, v) in keys { animated.set(Quaternion(real: v[0], imag: SIMD3(v[1], v[2], v[3])), at: time) }
                (kind, values) = (.orient, .quaternion(animated))
            case .transform:
                var animated = AnimatedValue<Matrix4x4>()
                for (time, v) in keys { animated.set(Matrix4x4(columnMajor: v), at: time) }
                (kind, values) = (.matrix, .matrix(animated))
            }
            let name = operation.name.hasPrefix("xformOp:") ? String(operation.name.dropFirst(8)) : operation.name
            stack.add(ModelTransformOp(name: name, kind: kind, isInverse: operation.isInverted, values: values))
        }
        return stack
    }

    // MARK: Skeletons

    /// The skeleton the nearest ancestor binds (`skel:skeleton` is inherited down the namespace).
    private func inheritedSkeleton(_ prim: USDPrim) -> String? {
        var path = prim.path
        while let slash = path.lastIndex(of: "/"), slash != path.startIndex {
            path = String(path[..<slash])
            guard let ancestor = stage.prim(at: path) else { return nil }
            if let target = try? USDSkinBinding.skeleton(of: ancestor) { return target }
        }
        return nil
    }

    private mutating func skeleton(_ prim: USDPrim) throws(SceneFormatError) -> ModelSkeleton {
        let read = try USDSkeleton(prim)
        let skeleton = ModelSkeleton(name: prim.name, jointPaths: read.joints)
        if !read.bindTransforms.isEmpty { skeleton.jointBindTransforms.double4x4Array = read.bindTransforms }
        if !read.restTransforms.isEmpty { skeleton.jointRestTransforms.double4x4Array = read.restTransforms }
        // Model I/O binds a skeleton to its animation only when it has one.
        if let source = read.animationSource {
            let bind = ModelAnimationBindComponent()
            bind.geometryBindTransform = .identity
            animationBindings.append((bind, source))
            skeleton.animationBind = bind
        }
        skeletons[prim.path] = skeleton
        return skeleton
    }

    private func jointAnimation(_ prim: USDPrim) throws(SceneFormatError) -> ModelPackedJointAnimation {
        let read = try USDSkelAnimation(prim)
        let animation = ModelPackedJointAnimation(name: prim.path, jointPaths: read.joints)
        for key in read.translations.keys {
            animation.translations.set(key.value.map { SIMD3($0[0], $0[1], $0[2]) }, at: key.time / timeCodesPerSecond)
        }
        for key in read.rotations.keys {
            animation.rotations.set(key.value.map { Quaternion(vector: SIMD4($0[0], $0[1], $0[2], $0[3])) },
                                    at: key.time / timeCodesPerSecond)
        }
        for key in read.scales.keys {
            animation.scales.set(key.value.map { SIMD3($0[0], $0[1], $0[2]) }, at: key.time / timeCodesPerSecond)
        }
        return animation
    }

    // MARK: Cameras

    private func camera(_ prim: USDPrim) throws(SceneFormatError) -> ModelCamera {
        let camera = ModelCamera(name: prim.name)
        func scalar(_ name: String) throws(SceneFormatError) -> Float? {
            try USDRead.attribute(prim, name, types: ["float", "double", "half"]).map { (value) throws(SceneFormatError) in try USDRead.scalar(value) }
        }
        let focal = try scalar("focalLength") ?? 50
        let horizontal = try scalar("horizontalAperture") ?? 20.955
        let vertical = try scalar("verticalAperture") ?? 15.2908
        camera.sensorVerticalAperture = vertical
        camera.focalLength = focal
        camera.sensorAspect = vertical > 0 ? horizontal / vertical : 1
        camera.focusDistance = try scalar("focusDistance") ?? 0
        camera.fStop = try scalar("fStop") ?? 0
        camera.worldToMetersConversionScale = 0.01
        if let range = try USDRead.attribute(prim, "clippingRange", types: ["float2"]) {
            let values = try USDRead.tuple(range, count: 2)
            camera.nearVisibilityDistance = values[0]
            camera.farVisibilityDistance = values[1]
        } else {
            camera.nearVisibilityDistance = 1
            camera.farVisibilityDistance = 1_000_000
        }
        if case .string("orthographic") = prim[property: "projection"]?.value { camera.projection = .orthographic }
        return camera
    }

    // MARK: Meshes

    private mutating func mesh(_ prim: USDPrim) throws(SceneFormatError) -> ModelMesh {
        let topology = try USDMeshTopology(prim)
        let normals = try USDPrimvar(prim, name: "normals", types: ["normal3f[]"], width: 3, fallback: "vertex", topology: topology)
        let coordinates = try USDPrimvar(prim, name: "primvars:st", types: ["texCoord2f[]", "float2[]"], width: 2,
                                         fallback: "vertex", topology: topology)
        let colors = try USDPrimvar(prim, name: "primvars:displayColor", types: ["color3f[]"], width: 3, fallback: "constant",
                                    topology: topology)
        let primvars = [normals, coordinates, colors]
        let binding = prim.properties.contains { $0.name.hasPrefix("skel:") || $0.name.hasPrefix("primvars:skel:") }
            ? try USDSkinBinding(prim, topology: topology) : nil

        /// What a corner takes: its point and where each primvar's value comes from.
        struct Corner: Hashable { var point: Int; var sources: [Int] }
        func corner(_ offset: Int, face: Int) -> Corner {
            let point = topology.faceVertexIndices[offset]
            return Corner(point: point, sources: primvars.map { $0?.valueIndex(point: point, face: face, corner: offset) ?? 0 })
        }

        var vertices: [Corner] = []
        var faces: [[UInt32]] = []
        if preserveTopology {
            var index: [Corner: UInt32] = [:]
            var offset = 0
            for (face, count) in topology.faceVertexCounts.enumerated() {
                defer { offset += count }
                guard !topology.holes.contains(face) else { continue }
                faces.append((0..<count).map { k in
                    let key = corner(offset + k, face: face)
                    if let known = index[key] { return known }
                    index[key] = UInt32(vertices.count)
                    vertices.append(key)
                    return UInt32(vertices.count - 1)
                })
            }
        } else {
            // Each point keeps its index for the first corner that uses it; other corners get vertices after them.
            var owner = [Corner?](repeating: nil, count: topology.points.count)
            vertices = topology.points.indices.map { point in Corner(point: point, sources: primvars.map { _ in point }) }
            var extra: [Corner: UInt32] = [:]
            func vertex(_ key: Corner) -> UInt32 {
                if owner[key.point] == nil {
                    owner[key.point] = key
                    vertices[key.point] = key
                    return UInt32(key.point)
                }
                if owner[key.point] == key { return UInt32(key.point) }
                if let known = extra[key] { return known }
                extra[key] = UInt32(vertices.count)
                vertices.append(key)
                return UInt32(vertices.count - 1)
            }
            var offset = 0
            for (face, count) in topology.faceVertexCounts.enumerated() {
                defer { offset += count }
                guard !topology.holes.contains(face) else { continue }
                for triangle in Self.triangles(count: count, points: (0..<count).map { topology.points[topology.faceVertexIndices[offset + $0]] }) {
                    faces.append(triangle.map { vertex(corner(offset + $0, face: face)) })
                }
            }
        }

        var attributes: [(VertexAttribute, (Corner) -> SIMD4<Float>)] = [
            (VertexAttribute(name: VertexAttributeName.position, format: .float3, offset: 0, bufferIndex: 0),
             { SIMD4(topology.points[$0.point], 1) }),
        ]
        func value(_ primvar: USDPrimvar, _ key: Corner, _ slot: Int) -> [Float] {
            primvar.values.indices.contains(key.sources[slot]) ? primvar.values[key.sources[slot]] : primvar.values.first ?? []
        }
        if let normals {
            attributes.append((VertexAttribute(name: VertexAttributeName.normal, format: .float3, offset: 0, bufferIndex: 0),
                               { let v = value(normals, $0, 0); return SIMD4(v[0], v[1], v[2], 0) }))
        }
        if let coordinates {
            attributes.append((VertexAttribute(name: VertexAttributeName.textureCoordinate, format: .float2, offset: 0, bufferIndex: 0),
                               { let v = value(coordinates, $0, 1); return SIMD4(v[0], v[1], 0, 1) }))
        }
        if let colors {
            attributes.append((VertexAttribute(name: VertexAttributeName.color, format: .float4, offset: 0, bufferIndex: 0),
                               { let v = value(colors, $0, 2); return SIMD4(v[0], v[1], v[2], 1) }))
        }
        // Joint influences are as wide as the primvar's element size, as Model I/O makes them.
        var wide: [(VertexAttribute, (Corner) -> [Float])] = []
        for (name, primvar, type) in [(VertexAttributeName.jointIndices, binding?.jointIndices, VertexFormat.ElementType.uShort),
                                      (VertexAttributeName.jointWeights, binding?.jointWeights, VertexFormat.ElementType.float)] {
            guard let primvar else { continue }
            guard primvar.elementSize <= 16 else { throw .unsupported("USD joint influences of more than 16 joints") }
            let format = VertexFormat(rawValue: type.rawValue << 16 | UInt(primvar.elementSize))
            wide.append((VertexAttribute(name: name, format: format, offset: 0, bufferIndex: 0), { key in
                primvar.sample(point: key.point, face: 0, corner: 0)
            }))
        }

        let material = try material(for: prim)
        let submesh: ModelSubmesh
        if preserveTopology {
            submesh = ModelSubmesh(name: "submesh", indices: faces.flatMap { $0 }, indexType: .uInt32, geometryType: .variableTopology,
                                   material: material, allocator: allocator)
            let faceTopology = ModelSubmeshTopology()
            faceTopology.faceCount = faces.count
            faceTopology.faceTopology = allocator.makeBuffer(bytes: faces.map { UInt8(clamping: $0.count) }, type: .index)
            submesh.topology = faceTopology
        } else {
            submesh = ModelSubmesh(name: "submesh", indices: faces.flatMap { $0 }, indexType: .uInt32, geometryType: .triangles,
                                   material: material, allocator: allocator)
        }

        // A buffer per attribute.
        var descriptor = VertexDescriptor()
        var buffers: [any ModelMeshBuffer] = []
        let all = attributes.map { attribute in
            (attribute.0, { (key: Corner) -> [Float] in let v = attribute.1(key); return [v.x, v.y, v.z, v.w] })
        } + wide
        for (index, attribute) in all.enumerated() {
            var placed = attribute.0
            placed.bufferIndex = index
            descriptor.attributes[index] = placed
            let stride = placed.format.byteCount
            descriptor.layouts[index] = VertexBufferLayout(stride: stride)
            var bytes = [UInt8](repeating: 0, count: vertices.count * stride)
            bytes.withUnsafeMutableBytes { buffer in
                for (vertex, key) in vertices.enumerated() {
                    placed.format.write(components: attribute.1(key), to: buffer.baseAddress! + vertex * stride)
                }
            }
            buffers.append(allocator.makeBuffer(bytes: bytes, type: .vertex))
        }
        let mesh = ModelMesh(vertexBuffers: buffers, vertexCount: vertices.count, descriptor: descriptor, submeshes: [submesh],
                             name: prim.name)
        if let binding, let skeleton = binding.skeleton ?? inheritedSkeleton(prim) {
            let bind = ModelAnimationBindComponent()
            bind.geometryBindTransform = binding.geometryBindTransform.map { Matrix4x4(columnMajor: $0.map(Float.init)) } ?? .identity
            skeletonBindings.append((bind, skeleton))
            mesh.animationBind = bind
        }
        return mesh
    }

    /// A face's triangles as corner numbers: as is, a quad `0 1 2` and `0 2 3`, and larger polygons by ear clipping
    /// from the first corner, each ear written previous, current, next, as Model I/O does.
    static func triangles(count: Int, points: [SIMD3<Float>]) -> [[Int]] {
        switch count {
        case 3: return [[0, 1, 2]]
        case 4: return [[0, 1, 2], [0, 2, 3]]
        default: break
        }
        let normal = Triangulation.newellNormal(points)
        var remaining = Array(0..<count)
        var result: [[Int]] = []
        func isEar(_ i: Int) -> Bool {
            let n = remaining.count
            let (a, b, c) = (remaining[(i + n - 1) % n], remaining[i], remaining[(i + 1) % n])
            let (pa, pb, pc) = (points[a], points[b], points[c])
            guard (pb - pa).cross(pc - pb).dot(normal) > 0 else { return false }
            for other in remaining where other != a && other != b && other != c {
                let p = points[other]
                let inside = (pb - pa).cross(p - pa).dot(normal) >= 0 && (pc - pb).cross(p - pb).dot(normal) >= 0
                    && (pa - pc).cross(p - pc).dot(normal) >= 0
                if inside { return false }
            }
            return true
        }
        while remaining.count >= 3 {
            let n = remaining.count
            let ear = (0..<n).first(where: isEar) ?? 0
            result.append([remaining[(ear + n - 1) % n], remaining[ear], remaining[(ear + 1) % n]])
            remaining.remove(at: ear)
        }
        return result
    }

    // MARK: Materials

    private mutating func material(for prim: USDPrim) throws(SceneFormatError) -> ModelMaterial {
        guard let path = Self.binding(prim, stage), let materialPrim = stage.prim(at: path) else {
            return ModelMaterial(name: "material", scatteringFunction: ScatteringFunction())
        }
        if let made = materials[path] { return made }
        let function = PhysicallyPlausibleScatteringFunction()
        let material = ModelMaterial(name: materialPrim.name, scatteringFunction: function)
        var inputs: [USDProperty] = []
        var textures: [String: ModelMaterialProperty] = [:]
        if let shader = connected(materialPrim[property: "outputs:surface.connect"]?.value) {
            inputs = shader.properties.filter { $0.name.hasPrefix("inputs:") && !$0.name.hasSuffix(".connect") && $0.value != nil }
            for property in shader.properties where property.name.hasPrefix("inputs:") && property.name.hasSuffix(".connect") {
                let name = String(property.name.dropFirst("inputs:".count).dropLast(".connect".count))
                guard let texture = connected(property.value), texture[property: "info:id"]?.value == .string("UsdUVTexture") else {
                    continue
                }
                textures[name] = self.texture(texture)
            }
        }
        func number(_ name: String) throws(SceneFormatError) -> Float? {
            guard let input = inputs.first(where: { $0.name == "inputs:" + name }), let value = input.value else { return nil }
            return try USDRead.scalar(value)
        }
        // Preview Surface's defaults, with the inputs that have a place among the physically plausible properties.
        function.baseColor.float3Value = SIMD3(repeating: 0.18)
        function.emission.float3Value = .zero
        function.metallic.floatValue = try number("metallic") ?? 0
        function.roughness.floatValue = try number("roughness") ?? 0.5
        function.clearcoat.floatValue = try number("clearcoat") ?? 0
        function.clearcoatGloss.floatValue = 1 - (try number("clearcoatRoughness") ?? 0.01)
        let semantics: [String: MaterialSemantic] = [
            "diffuseColor": .baseColor, "emissiveColor": .emission, "ior": .materialIndexOfRefraction, "opacity": .opacity,
            "specularColor": .specular, "normal": .tangentSpaceNormal, "occlusion": .ambientOcclusion,
            "displacement": .displacement,
        ]
        let placed: [String: ModelMaterialProperty] = ["metallic": function.metallic, "roughness": function.roughness,
                                                       "clearcoat": function.clearcoat]
        // A texture's path goes in place of a placed input's value, or is added under the input's name.
        for (name, texture) in textures {
            guard let property = placed[name] else { continue }
            property.textureSamplerValue = texture.textureSamplerValue
            property.stringValue = texture.stringValue
        }
        let added = inputs.map { String($0.name.dropFirst("inputs:".count)) } + textures.keys.filter { placed[$0] == nil }
        for name in Set(added).sorted() {
            if let texture = textures[name] {
                guard placed[name] == nil else { continue }
                texture.name = name
                texture.semantic = semantics[name] ?? .userDefined
                material.setProperty(texture)
                continue
            }
            guard placed[name] == nil, name != "clearcoatRoughness",
                  let value = inputs.first(where: { $0.name == "inputs:" + name })?.value else { continue }
            let semantic = semantics[name] ?? .userDefined
            if case .tuple(let parts) = value, parts.count >= 3 {
                let v = try USDRead.tuple(value, count: parts.count)
                material.setProperty(ModelMaterialProperty(name: name, semantic: semantic, float3: SIMD3(v[0], v[1], v[2])))
            } else if case .number = value {
                material.setProperty(ModelMaterialProperty(name: name, semantic: semantic, float: try USDRead.scalar(value)))
            } else if case .asset(let asset) = value {
                material.setProperty(ModelMaterialProperty(name: name, semantic: semantic, string: asset))
            }
        }
        materials[path] = material
        return material
    }

    /// The prim a connection's first target names.
    private func connected(_ value: USDValue?) -> USDPrim? {
        let target: String
        switch value {
        case .path(let path)?: target = path
        case .array(let targets)?: guard case .path(let path) = targets.first else { return nil }; target = path
        default: return nil
        }
        return stage.prim(at: String(target.split(separator: ".")[0]))
    }

    /// A `UsdUVTexture`'s file as Model I/O names it: its absolute path, or empty text if it can't be found, with a
    /// sampler whose filter is there only when the shader sets `wrapS` or `wrapT`.
    private func texture(_ shader: USDPrim) -> ModelMaterialProperty {
        var path = ""
        if case .asset(let file)? = shader[property: "inputs:file"]?.value, !file.isEmpty, let package {
            // Inside a package, a texture is the package's member: Model I/O names it `<package>[<member>]`.
            let member = file.hasPrefix("./") ? String(file.dropFirst(2)) : file
            if package.archive[member] != nil { path = "\(package.path)[\(member)]" }
        } else if case .asset(let file)? = shader[property: "inputs:file"]?.value, !file.isEmpty {
            let url = file.hasPrefix("/") ? (FileManager.default.fileExists(atPath: file) ? URL(fileURLWithPath: file) : nil)
                : resolver?.resolve(name: file)
            path = url?.path ?? ""
        }
        let sampler = ModelTextureSampler()
        func wrap(_ name: String) -> ModelTextureWrapMode? {
            guard case .string(let mode)? = shader[property: "inputs:" + name]?.value else { return nil }
            switch mode {
            case "repeat": return .repeat
            case "mirror": return .mirror
            default: return .clamp
            }
        }
        let s = wrap("wrapS"), t = wrap("wrapT")
        if !path.isEmpty, s != nil || t != nil {
            var filter = ModelTextureFilter()
            filter.sWrapMode = s ?? .clamp
            filter.tWrapMode = t ?? .clamp
            sampler.hardwareFilter = filter
        }
        let property = ModelMaterialProperty(name: "", semantic: .userDefined, string: path)
        property.textureSamplerValue = sampler
        property.stringValue = path
        return property
    }

    /// The material a prim binds, or the nearest ancestor's.
    static func binding(_ prim: USDPrim, _ stage: USDStage) -> String? {
        var path = prim.path
        while !path.isEmpty {
            if let target = stage.prim(at: path)?[property: "material:binding"]?.value {
                switch target {
                case .path(let path): return path
                case .array(let targets): if case .path(let path) = targets.first { return path }
                default: break
                }
            }
            guard let slash = path.lastIndex(of: "/"), slash != path.startIndex else { break }
            path = String(path[..<slash])
        }
        return nil
    }
}

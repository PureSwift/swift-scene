import SceneCore
import SceneFormats
import SceneGraph

/// Imports USD (USDA and Crate, composed, or a USDZ package) into a Y-up, metre-based scene: geometry, implicit
/// surfaces and point instances, Preview Surface materials and textures, cameras, lights, and the animation and
/// UsdSkel skinning a `USDSceneRuntime` plays. What SceneGraph can't represent exactly is left out unless `strict`.
public struct USDSceneDecoder: SceneAssetDecoder {
    public static let fileExtensions = ["usda", "usd", "usdz"]

    /// Explicitly discard material bindings and shading prims, using a default surface material.
    public var geometryOnly: Bool
    /// Optional resolver for relative image assets in standalone layers. Never used for USDZ.
    public var resourceLoader: SceneResourceLoader?

    /// Whether what SceneGraph can't represent exactly is an error. Otherwise it is approximated or left out:
    /// - materials: clearcoat, IOR, the specular workflow, displacement, texture graphs other than UV0 lookups, and
    ///   materials without a universal Preview Surface output (which become the default material);
    /// - cameras: depth of field, lens shift, motion blur, clipping planes and stereo;
    /// - lights: IES profiles, light filters and linking, textures, shaping focus and diffuse or specular multipliers.
    public var strict: Bool
    /// The purposes whose prims are imported: `default` and `proxy` unless set, as usdview shows them. A prim's
    /// purpose is its own, or else the nearest ancestor's that authors one.
    public var purposes: Set<String>

    public init(geometryOnly: Bool = false, resourceLoader: SceneResourceLoader? = nil, purposes: Set<String> = ["default", "proxy"],
                strict: Bool = false) {
        self.geometryOnly = geometryOnly
        self.strict = strict
        self.resourceLoader = resourceLoader
        self.purposes = purposes
    }

    public func decode(_ data: [UInt8]) async throws(SceneFormatError) -> Scene {
        try decodeScene(data)
    }

    public func decodeScene(_ data: [UInt8]) throws(SceneFormatError) -> Scene {
        if data.prefix(4).elementsEqual([0x50, 0x4b, 3, 4]) {
            let archive = try USDZArchive(data)
            return try decodeScene(USDStage(archive: archive), archive: archive)
        }
        return try decodeScene(USDStage(bytes: data, resourceLoader: resourceLoader))
    }

    public func decodeScene(_ stage: USDStage) throws(SceneFormatError) -> Scene {
        try decodeScene(stage, archive: nil)
    }

    private func decodeScene(_ stage: USDStage, archive: USDZArchive?) throws(SceneFormatError) -> Scene {
        let scene = Scene()
        let units = try USDRead.scalar(stage.metadata["metersPerUnit"] ?? .number("0.01"))
        guard units > 0 else { throw USDRead.invalid("metersPerUnit must be positive") }
        var axis = try USDRead.string(stage.metadata["upAxis"] ?? .string("Y"))
        // UsdGeom allows only Y and Z; OpenUSD reads anything else as its fallback, Y.
        if axis != "Y", axis != "Z" {
            if strict { throw USDRead.invalid("Invalid USD upAxis") }
            axis = "Y"
        }
        let rotation = axis == "Z" ? Quaternion(angle: -.pi / 2, around: SIMD3(1, 0, 0)) : .identity
        scene.rootNode.orientation = rotation
        scene.rootNode.scale = SIMD3(repeating: units)
        let animation = Animation(stage: stage)
        let materials = USDMaterialReader(stage: stage, archive: archive, resourceLoader: resourceLoader, strict: strict)
        for prim in stage.rootPrims {
            if let node = try node(prim, parentWorld: .identity, materials: materials, animation: animation) { scene.rootNode.addChild(node) }
        }
        try animation.finish(stage: stage)
        if !animation.runtime.isEmpty {
            animation.runtime.root = scene.rootNode
            scene.systems.append(animation.runtime)
            try animation.runtime.apply(at: animation.runtime.startTimeCode)
        }
        return scene
    }

    /// What the stage animates, gathered while its nodes are made.
    final class Animation {
        let runtime: USDSceneRuntime
        let stage: USDStage
        var skeletons: [String: Node] = [:]
        var skins: [(node: Node, prim: USDPrim, skeleton: String, built: USDMesh.Built)] = []

        init(stage: USDStage) {
            self.stage = stage
            let rate = USDSceneDecoder.number(stage.metadata["timeCodesPerSecond"]) ?? USDSceneDecoder.number(stage.metadata["framesPerSecond"]) ?? 24
            let start = USDSceneDecoder.number(stage.metadata["startTimeCode"]) ?? 0
            runtime = USDSceneRuntime(startTimeCode: start, endTimeCode: USDSceneDecoder.number(stage.metadata["endTimeCode"]) ?? start,
                                      timeCodesPerSecond: rate > 0 ? rate : 24)
        }

        var startTimeCode: Double { runtime.startTimeCode }

        /// Binds each skinned mesh to its skeleton, once every node is made.
        func finish(stage: USDStage) throws(SceneFormatError) {
            var indices: [String: Int] = [:]
            for skin in skins {
                guard let node = skeletons[skin.skeleton], let prim = stage.prim(at: skin.skeleton) else {
                    throw USDRead.invalid("USD skeleton \(skin.skeleton) for \(skin.prim.path) isn't a Skeleton")
                }
                let index: Int
                if let known = indices[skin.skeleton] {
                    index = known
                } else {
                    index = runtime.skeletons.count
                    indices[skin.skeleton] = index
                    var made = try Self.skeleton(prim, node: node, stage: stage)
                    made.path = prim.path
                    runtime.skeletons.append(made)
                }
                var base = skin.built.mesh
                // `skel:joints`, on the prim or an ancestor, names the joints its indices count, in its own order.
                var holder: USDPrim? = skin.prim
                while let current = holder, current[property: "skel:joints"] == nil {
                    guard let slash = current.path.lastIndex(of: "/"), slash != current.path.startIndex else { holder = nil; break }
                    holder = stage.prim(at: String(current.path[..<slash]))
                }
                if let holder, let stream = base.streams.firstIndex(where: { $0.semantic == .jointIndices }) {
                    let joints = runtime.skeletons[index].joints
                    let map = try USDSkelRead.tokens(holder, "skel:joints").map { joints.firstIndex(of: $0) }
                    for (offset, value) in base.streams[stream].data.enumerated() {
                        let local = Int(value)
                        guard map.indices.contains(local), let joint = map[local] else {
                            throw USDRead.invalid("USD joint index \(local) of \(skin.prim.path) names no joint of its skeleton")
                        }
                        base.streams[stream].data[offset] = Float(joint)
                    }
                }
                var made = USDSceneRuntime.Skin(node: skin.node, base: base, skeleton: index,
                                                 geometryBind: try Self.geometryBind(skin.prim), faceNormals: skin.built.faceNormals)
                // `skel:blendShapes` names the shapes `skel:blendShapeTargets` lists, in order.
                if let names = skin.prim[property: "skel:blendShapes"], names.value != nil {
                    let shapes = try USDSkelRead.tokens(skin.prim, "skel:blendShapes")
                    var targets: [String] = []
                    switch skin.prim[property: "skel:blendShapeTargets"]?.value {
                    case .path(let path)?: targets = [path]
                    case .array(let items)?: targets = items.compactMap { if case .path(let path) = $0 { return path }; return nil }
                    default: break
                    }
                    guard targets.count == shapes.count else {
                        throw USDRead.invalid("USD blend shape names and targets differ in count at \(skin.prim.path)")
                    }
                    let channels = runtime.skeletons[index].animation?.blendShapes ?? []
                    for (name, target) in zip(shapes, targets) {
                        guard let shapePrim = stage.prim(at: target), shapePrim.typeName == "BlendShape" else {
                            throw USDRead.invalid("USD blend shape target \(target) isn't a BlendShape")
                        }
                        made.blendShapes.append((try USDBlendShape(shapePrim), channels.firstIndex(of: name)))
                        made.shapeNames.append(name)
                    }
                    made.pointIndices = skin.built.pointIndices
                }
                made.root = Self.root(of: skin.prim, node: skin.node, stage: stage)
                runtime.skins.append(made)
            }
        }

        /// The node of the nearest `SkelRoot` above a prim: each prim above it has a node, as it does.
        static func root(of prim: USDPrim, node: Node, stage: USDStage) -> Node? {
            var path = prim.path, node: Node? = node
            while let slash = path.lastIndex(of: "/"), slash != path.startIndex {
                path = String(path[..<slash])
                node = node?.parent
                if stage.prim(at: path)?.typeName == "SkelRoot" { return node }
            }
            return nil
        }

        static func matrix(_ elements: [Double]) -> Matrix4x4 { Matrix4x4(columnMajor: elements.map(Float.init)) }

        static func geometryBind(_ prim: USDPrim) throws(SceneFormatError) -> Matrix4x4 {
            guard let value = try USDRead.attribute(prim, "primvars:skel:geomBindTransform", types: ["matrix4d"]) else { return .identity }
            return matrix(try USDSkelRead.matrix(value))
        }

        static func skeleton(_ prim: USDPrim, node: Node, stage: USDStage) throws(SceneFormatError) -> USDSceneRuntime.Skeleton {
            let read = try USDSkeleton(prim)
            let joints = read.joints
            guard Set(joints).count == joints.count else { throw USDRead.invalid("USD skeleton \(prim.path) repeats a joint") }
            let parents: [Int?] = try joints.enumerated().map { (index, joint) throws(SceneFormatError) -> Int? in
                guard let slash = joint.lastIndex(of: "/") else { return nil }
                guard let parent = joints.firstIndex(of: String(joint[..<slash])), parent < index else {
                    throw USDRead.invalid("USD joint \(joint) comes before its parent")
                }
                return parent
            }
            guard read.bindTransforms.count == joints.count else { throw USDRead.invalid("USD skeleton \(prim.path) lacks bind transforms") }
            var inverseBinds: [Matrix4x4] = []
            for bind in read.bindTransforms {
                guard let inverse = matrix(bind).inverted else { throw USDRead.invalid("Singular USD bind transform") }
                inverseBinds.append(inverse)
            }
            let rest = read.restTransforms.isEmpty ? Array(repeating: Matrix4x4.identity, count: joints.count) : read.restTransforms.map(matrix)
            var animation: USDSkelAnimation?
            var animated: [Int?] = []
            if let source = read.animationSource {
                guard let animationPrim = stage.prim(at: source), animationPrim.typeName == "SkelAnimation" else {
                    throw USDRead.invalid("USD animation source \(source) isn't a SkelAnimation")
                }
                let read = try USDSkelAnimation(animationPrim)
                animation = read
                animated = read.joints.map { joints.firstIndex(of: $0) }
            }
            return .init(node: node, joints: joints, parents: parents, inverseBinds: inverseBinds, rest: rest,
                         animation: animation, animated: animated)
        }
    }

    /// A mesh's points' time samples; empty when they have none.
    static func pointSamples(_ prim: USDPrim) throws(SceneFormatError) -> [(time: Double, points: [SIMD3<Float>])] {
        guard let property = prim[property: "points"], !property.timeSamples.isEmpty else { return [] }
        var result: [(time: Double, points: [SIMD3<Float>])] = []
        for sample in property.timeSamples {
            var points: [SIMD3<Float>] = []
            for value in try USDRead.array(sample.value) {
                let p = try USDRead.tuple(value, count: 3)
                points.append(SIMD3(p[0], p[1], p[2]))
            }
            result.append((sample.time, points))
        }
        return result
    }

    private static func isInvisible(_ visibility: USDValue) throws(SceneFormatError) -> Bool {
        let token = try USDRead.string(visibility)
        guard ["inherited", "invisible"].contains(token) else { throw USDRead.invalid("Invalid visibility") }
        return token == "invisible"
    }

    static func number(_ value: USDValue?) -> Double? {
        guard case .number(let spelling)? = value else { return nil }
        return Double(spelling)
    }

    /// The skeleton a prim binds, itself or through its nearest ancestor.
    static func boundSkeleton(_ prim: USDPrim, stage: USDStage) throws(SceneFormatError) -> String? {
        if let own = try USDSkinBinding.skeleton(of: prim) { return own }
        var path = prim.path
        while let slash = path.lastIndex(of: "/"), slash != path.startIndex {
            path = String(path[..<slash])
            if let ancestor = stage.prim(at: path), let target = try USDSkinBinding.skeleton(of: ancestor) { return target }
        }
        return nil
    }

    private func node(_ prim: USDPrim, parentWorld: Matrix4x4, materials: USDMaterialReader,
                      animation: Animation, primvarSources: [USDPrim] = [], inheritedPurpose: String = "default") throws(SceneFormatError) -> Node? {
        if let active = prim.metadata["active"], try !USDRead.boolean(active) { return nil }
        var purpose = inheritedPurpose
        // A purpose outside the schema's is drawn by no renderer.
        if let authored = try USDRead.attribute(prim, "purpose", types: ["token"]) { purpose = try USDRead.string(authored) }
        // A skeleton draws nothing itself but poses its skins, whatever its purpose (often `guide`).
        guard purposes.contains(purpose) || prim.typeName == "Skeleton" else { return nil }
        // Instances arrive composed, each with its own copy of the prototype's prims.
        if let instanceable = prim.metadata["instanceable"] { _ = try USDRead.boolean(instanceable) }
        // Shading, animation sources, face subsets (read with their mesh) and render settings draw nothing themselves.
        if ["Material", "Shader", "NodeGraph", "SkelAnimation", "BlendShape", "GeomSubset",
            "RenderSettings", "RenderProduct", "RenderVar", "RenderPass", "SpatialAudio"].contains(prim.typeName ?? "") {
            return nil
        }
        let shape = USDShapes.types.contains(prim.typeName ?? "")
        let known = prim.typeName == nil || ["Xform", "Scope", "Mesh", "Camera", "SkelRoot", "Skeleton", "PointInstancer"].contains(prim.typeName ?? "")
            || USDDistantLight.types.contains(prim.typeName ?? "") || shape
        // Unless strict, a prim of a type this reader doesn't know is a group: its children are read, and it draws
        // nothing and transforms nothing, as renderers treat types they don't know.
        guard known || !strict else { throw .unsupported("USD prim type \(prim.typeName ?? "") at \(prim.path)") }
        for property in prim.properties where known {
            if property.name.hasSuffix(".connect") { throw .unsupported("USD connections outside shading prims") }
            if property.name.hasPrefix("skel:"), !["skel:skeleton", "skel:animationSource", "skel:joints", "skel:blendShapes", "skel:blendShapeTargets"].contains(property.name) {
                throw .unsupported("USD skeletal property \(property.name)")
            }
            let skinning = ["primvars:skel:jointIndices", "primvars:skel:jointWeights", "primvars:skel:geomBindTransform"]
            if property.name.hasPrefix("primvars:skel:"), !skinning.contains(property.name) || prim.typeName != "Mesh" {
                throw .unsupported("USD primvar \(property.name)")
            }
            // Other primvars nothing here reads are left out; display colors are inherited.
            if property.name.hasPrefix("xformOp"), !["Xform", "Mesh", "Camera", "SkelRoot", "Skeleton", "PointInstancer"].contains(prim.typeName ?? ""), !shape,
               !USDDistantLight.types.contains(prim.typeName ?? "") {
                throw .unsupported("USD transform on a non-Xformable prim")
            }
        }
        // A mesh without points or faces draws nothing.
        let geometryPrim: USDPrim?
        if prim.typeName == "Mesh" {
            let hasPoints = prim[property: "points"]?.value != nil || !(prim[property: "points"]?.timeSamples.isEmpty ?? true)
            geometryPrim = hasPoints && prim[property: "faceVertexCounts"]?.value != nil ? prim : nil
        } else { geometryPrim = try USDShapes.mesh(prim) }
        let boundMaterial = geometryOnly || geometryPrim == nil ? nil : try materials.binding(on: prim)
        let result = Node(name: try USDRead.string(prim.metadata["displayName"] ?? .string(prim.name)))
        let transform = known ? try USDTransform.matrix(prim, at: animation.startTimeCode) : (matrix: Matrix4x4.identity, reset: false)
        let local: Matrix4x4
        if transform.reset {
            guard let inverse = parentWorld.inverted else { throw .unsupported("USD reset under singular parent") }
            local = inverse * transform.matrix
        } else { local = transform.matrix }
        try USDTransform.assign(local, to: result)
        if let visibility = try USDRead.attribute(prim, "visibility", types: ["token"]) {
            result.isHidden = try Self.isInvisible(visibility)
        }
        if let samples = prim[property: "visibility"]?.timeSamples, !samples.isEmpty {
            var track = USDSceneRuntime.VisibilityTrack(node: result, samples: [])
            for sample in samples where sample.value != .blocked { track.samples.append((sample.time, try Self.isInvisible(sample.value))) }
            if !track.samples.isEmpty { animation.runtime.visibilities.append(track) }
        }
        if USDDistantLight.types.contains(prim.typeName ?? ""), !geometryOnly { result.light = try USDDistantLight.decode(prim, strict: strict) }
        if prim.typeName == "Camera", !geometryOnly { result.camera = try USDCamera.decode(prim, strict: strict) }
        if let geometryPrim {
            let doubleSided = try USDRead.attribute(geometryPrim, "doubleSided", types: ["bool"]).map(USDRead.boolean)
            // Face subsets in the `materialBind` family take their own materials; other faces take the mesh's.
            var descriptors = [boundMaterial]
            var faceMaterials: [Int]?
            if !geometryOnly, prim.typeName == "Mesh" {
                let faceCount = try USDMeshTopology(prim).faceVertexCounts.count
                for subset in prim.children where subset.typeName == "GeomSubset" {
                    if let active = subset.metadata["active"], try !USDRead.boolean(active) { continue }
                    guard try USDRead.attribute(subset, "familyName", types: ["token"]).map(USDRead.string) == "materialBind" else { continue }
                    guard try USDRead.attribute(subset, "elementType", types: ["token"]).map(USDRead.string) ?? "face" == "face" else {
                        throw .unsupported("USD GeomSubset element type at \(subset.path)")
                    }
                    let faces = try USDRead.attribute(subset, "indices", types: ["int[]"]).map(USDRead.integers) ?? []
                    guard faces.allSatisfy({ (0..<faceCount).contains($0) }) else { throw USDRead.invalid("Invalid USD GeomSubset indices at \(subset.path)") }
                    var assignment = faceMaterials ?? Array(repeating: 0, count: faceCount)
                    let index = descriptors.count
                    descriptors.append(try materials.binding(on: subset))
                    for face in faces { assignment[face] = index }
                    faceMaterials = assignment
                }
                // Subsets that cover every face leave the mesh's own material unused.
                if let assignment = faceMaterials, !assignment.contains(0) {
                    descriptors.removeFirst()
                    faceMaterials = assignment.map { $0 - 1 }
                }
            }
            let points = prim.typeName == "Mesh" ? try Self.pointSamples(prim) : []
            let built = try USDMesh.build(geometryPrim, points: points.first.map { _ in USDSceneRuntime.sample(points, at: animation.startTimeCode) },
                                          inherited: primvarSources, faceMaterials: faceMaterials)
            let materialList = descriptors.map { descriptor -> Material in
                let material = Material(descriptor ?? .default)
                if let doubleSided { material.isDoubleSided = doubleSided }
                return material
            }
            result.geometry = Geometry(mesh: built.mesh, materials: materialList)
            if points.count > 1 { animation.runtime.points.append(.init(node: result, prim: prim, samples: points)) }
            if built.mesh.stream(.jointIndices) != nil {
                guard let skeleton = try Self.boundSkeleton(prim, stage: animation.stage) else {
                    throw USDRead.invalid("USD joint influences without a skeleton at \(prim.path)")
                }
                animation.skins.append((result, prim, skeleton, built))
            }
            for material in materialList where strict {
                for property in [material.diffuse, material.emission, material.metalness, material.roughness, material.normal, material.descriptor.ambientOcclusion] {
                    if case .texture = property.contents, result.geometry?.mesh.stream(.textureCoordinate(0)) == nil {
                        throw USDRead.invalid("USD textured mesh requires primvars:st")
                    }
                }
            }
            result.geometry?.name = result.name
        }
        if known, try USDTransformOperation.operations(prim).operations.contains(where: \.isAnimated) {
            let (operations, resets) = try USDTransformOperation.operations(prim)
            animation.runtime.transforms.append(.init(node: result, operations: operations, resets: resets))
        }
        if prim.typeName == "Skeleton" { animation.skeletons[prim.path] = result }
        let world = parentWorld * local
        guard world.columnMajorElements.allSatisfy({ $0.isFinite }) else { throw USDRead.invalid("USD transform overflow") }
        // Ancestors that author display primvars, nearest first, for descendants that don't.
        let childSources = prim.properties.contains { $0.name == "primvars:displayColor" || $0.name == "primvars:displayOpacity" }
            ? [prim] + primvarSources : primvarSources
        if prim.typeName == "PointInstancer" {
            // Each instance holds a copy of its prototype; the instancer's own children are drawn only as prototypes.
            var prototypes: [Node?] = []
            for path in USDPointInstancer.prototypes(prim) {
                guard let prototype = animation.stage.prim(at: path) else { throw USDRead.invalid("Missing USD prototype \(path)") }
                prototypes.append(try node(prototype, parentWorld: .identity, materials: materials, animation: animation,
                                           primvarSources: childSources, inheritedPurpose: purpose))
            }
            for instance in try USDPointInstancer.instances(prim, at: animation.startTimeCode) {
                guard let prototype = prototypes[instance.prototype] else { continue }
                let holder = Node(name: "instance_\(instance.index)")
                try USDTransform.assign(instance.matrix, to: holder)
                holder.addChild(prototype.clone())
                result.addChild(holder)
            }
            return result
        }
        for child in prim.children {
            if let node = try node(child, parentWorld: world, materials: materials, animation: animation,
                                   primvarSources: childSources, inheritedPurpose: purpose) { result.addChild(node) }
        }
        return result
    }
}

/// Reads USD values as numbers, strings and arrays, failing on anything else; the schema readers and both USD
/// mappers use it.
public enum USDRead {
    /// The value type without its role: `color3f[]` is `float3[]`, `texCoord2d` is `double2`.
    static func roleless(_ type: String) -> String {
        for role in ["point", "normal", "vector", "color", "texCoord"] where type.hasPrefix(role) {
            let rest = type.dropFirst(role.count)
            guard let size = rest.first, size.isNumber, rest.count >= 2 else { continue }
            let precision: String
            switch rest.dropFirst().first {
            case "f": precision = "float"
            case "d": precision = "double"
            case "h": precision = "half"
            default: continue
            }
            return precision + String(size) + rest.dropFirst(2)
        }
        return type
    }

    public static func invalid(_ message: String) -> SceneFormatError { .malformed(message, offset: nil) }
    public static func scalar(_ value: USDValue) throws(SceneFormatError) -> Float {
        guard case .number(let spelling) = value, let number = Float(spelling), number.isFinite else {
            throw invalid("Expected finite USD number representable as Float")
        }
        return number
    }
    public static func string(_ value: USDValue) throws(SceneFormatError) -> String {
        guard case .string(let string) = value else { throw invalid("Expected USD token or string") }
        return string
    }
    /// `true` or `false`, or 1 or 0 as OpenUSD writes a `bool`.
    public static func boolean(_ value: USDValue) throws(SceneFormatError) -> Bool {
        switch value {
        case .boolean(let boolean): return boolean
        case .number("1"): return true
        case .number("0"): return false
        default: throw invalid("Expected USD boolean")
        }
    }
    public static func array(_ value: USDValue) throws(SceneFormatError) -> [USDValue] {
        guard case .array(let values) = value else { throw invalid("Expected USD array") }
        return values
    }
    public static func tuple(_ value: USDValue, count: Int) throws(SceneFormatError) -> [Float] {
        guard case .tuple(let values) = value, values.count == count else { throw invalid("Invalid USD tuple size") }
        var result: [Float] = []
        for value in values { result.append(try scalar(value)) }
        return result
    }
    public static func integers(_ value: USDValue) throws(SceneFormatError) -> [Int] {
        var result: [Int] = []
        for value in try array(value) {
            guard case .number(let spelling) = value, let integer = Int(spelling) else {
                throw invalid("Expected representable USD integer")
            }
            result.append(integer)
        }
        return result
    }
    public static func attribute(_ prim: USDPrim, _ name: String, types: [String]) throws(SceneFormatError) -> USDValue? {
        guard let property = prim[property: name] else { return nil }
        // Roles (point, normal, vector, color, texture coordinate) are hints; the values are the same, as OpenUSD
        // reads them.
        guard property.kind == .attribute, let type = property.typeName,
              types.contains(type) || types.contains(where: { roleless($0) == roleless(type) }) else {
            throw invalid("Invalid USD type for \(prim.path).\(name)")
        }
        // A blocked value reads as unauthored, leaving the schema's fallback.
        guard property.value != .blocked else {
            guard property.timeSamples.isEmpty else { throw .unsupported("Blocked USD attribute \(name) with time samples") }
            return nil
        }
        return property.value
    }

    /// An attribute read once rather than over time, such as a primvar: its default value, or, when it has only
    /// time samples, the earliest, which is what a renderer shows from the start. Exporters such as Blender's write
    /// a skinned mesh's UV indices that way.
    public static func heldAttribute(_ prim: USDPrim, _ name: String, types: [String]) throws(SceneFormatError) -> USDValue? {
        if let value = try attribute(prim, name, types: types) { return value }
        guard let sample = prim[property: name]?.timeSamples.first, sample.value != .blocked else { return nil }
        return sample.value
    }
}

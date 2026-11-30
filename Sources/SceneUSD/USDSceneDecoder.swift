import SceneCore
import SceneFormats
import SceneGraph

/// Imports standalone static USDA (including USDA inside USDZ) into a Y-up, metre-based scene.
/// Supports static geometry and Preview Surface materials, including packaged diffuse and emissive textures.
public struct USDSceneDecoder: SceneAssetDecoder {
    public static let fileExtensions = ["usda", "usd", "usdz"]

    /// Explicitly discard material bindings and shading prims, using a default surface material.
    public var geometryOnly: Bool
    /// Optional resolver for relative image assets in standalone layers. Never used for USDZ.
    public var resourceLoader: SceneResourceLoader?

    public init(geometryOnly: Bool = false, resourceLoader: SceneResourceLoader? = nil) {
        self.geometryOnly = geometryOnly
        self.resourceLoader = resourceLoader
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
        let axis = try USDRead.string(stage.metadata["upAxis"] ?? .string("Y"))
        guard axis == "Y" || axis == "Z" else { throw USDRead.invalid("Invalid USD upAxis") }
        let rotation = axis == "Z" ? Quaternion(angle: -.pi / 2, axis: SIMD3(1, 0, 0)) : .identity
        scene.rootNode.orientation = rotation
        scene.rootNode.scale = SIMD3(repeating: units)
        let animation = Animation(stage: stage)
        for prim in stage.rootPrims {
            if let node = try node(prim, parentWorld: .identity, materials: USDMaterialReader(stage: stage, archive: archive, resourceLoader: resourceLoader), inheritedMaterial: nil, animation: animation) { scene.rootNode.addChild(node) }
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
                    runtime.skeletons.append(try Self.skeleton(prim, node: node, stage: stage))
                }
                runtime.skins.append(.init(node: skin.node, base: skin.built.mesh, skeleton: index,
                                           geometryBind: try Self.geometryBind(skin.prim), faceNormals: skin.built.faceNormals))
            }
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
                guard let inverse = matrix(bind).inverse else { throw USDRead.invalid("Singular USD bind transform") }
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

    private func node(_ prim: USDPrim, parentWorld: Matrix4x4, materials: USDMaterialReader, inheritedMaterial: MaterialDescriptor?,
                      animation: Animation, primvarSources: [USDPrim] = []) throws(SceneFormatError) -> Node? {
        if let active = prim.metadata["active"], try !USDRead.boolean(active) { return nil }
        // Instances arrive composed, each with its own copy of the prototype's prims.
        if let instanceable = prim.metadata["instanceable"] { _ = try USDRead.boolean(instanceable) }
        if ["Material", "Shader", "NodeGraph", "SkelAnimation"].contains(prim.typeName ?? "") {
            return nil
        }
        guard prim.typeName == nil || ["Xform", "Scope", "Mesh", "Camera", "SkelRoot", "Skeleton"].contains(prim.typeName ?? "")
                || USDDistantLight.types.contains(prim.typeName ?? "") else {
            throw .unsupported("USD prim type \(prim.typeName ?? "") at \(prim.path)")
        }
        for property in prim.properties {
            if property.name.hasSuffix(".connect") { throw .unsupported("USD connections outside shading prims") }
            if property.name.hasPrefix("skel:"), !["skel:skeleton", "skel:animationSource"].contains(property.name) {
                throw .unsupported("USD skeletal property \(property.name)")
            }
            let skinning = ["primvars:skel:jointIndices", "primvars:skel:jointWeights", "primvars:skel:geomBindTransform"]
            if property.name.hasPrefix("primvars:skel:"), !skinning.contains(property.name) || prim.typeName != "Mesh" {
                throw .unsupported("USD primvar \(property.name)")
            }
            // Other primvars nothing here reads are left out; display colors are inherited.
            if property.name.hasPrefix("xformOp"), !["Xform", "Mesh", "Camera", "SkelRoot", "Skeleton"].contains(prim.typeName ?? ""),
               !USDDistantLight.types.contains(prim.typeName ?? "") {
                throw .unsupported("USD transform on a non-Xformable prim")
            }
        }
        let boundMaterial = geometryOnly ? nil : try materials.binding(on: prim, inherited: inheritedMaterial)
        let result = Node(name: try USDRead.string(prim.metadata["displayName"] ?? .string(prim.name)))
        let transform = try USDTransform.matrix(prim, at: animation.startTimeCode)
        let local: Matrix4x4
        if transform.reset {
            guard let inverse = parentWorld.inverse else { throw .unsupported("USD reset under singular parent") }
            local = inverse * transform.matrix
        } else { local = transform.matrix }
        try USDTransform.assign(local, to: result)
        if let visibility = try USDRead.attribute(prim, "visibility", types: ["token"]) {
            let token = try USDRead.string(visibility)
            guard ["inherited", "invisible"].contains(token) else { throw USDRead.invalid("Invalid visibility") }
            result.isHidden = token == "invisible"
        }
        if let purpose = try USDRead.attribute(prim, "purpose", types: ["token"]), try USDRead.string(purpose) != "default" {
            throw .unsupported("USD non-default purpose")
        }
        if USDDistantLight.types.contains(prim.typeName ?? ""), !geometryOnly { result.light = try USDDistantLight.decode(prim) }
        if prim.typeName == "Camera", !geometryOnly { result.camera = try USDCamera.decode(prim) }
        if prim.typeName == "Mesh" {
            let material = Material(boundMaterial ?? .default)
            if let value = try USDRead.attribute(prim, "doubleSided", types: ["bool"]) { material.isDoubleSided = try USDRead.boolean(value) }
            let points = try Self.pointSamples(prim)
            let built = try USDMesh.build(prim, points: points.first.map { _ in USDSceneRuntime.sample(points, at: animation.startTimeCode) },
                                          inherited: primvarSources)
            result.geometry = Geometry(mesh: built.mesh, materials: [material])
            if points.count > 1 { animation.runtime.points.append(.init(node: result, prim: prim, samples: points)) }
            if built.mesh.stream(.jointIndices) != nil {
                guard let skeleton = try Self.boundSkeleton(prim, stage: animation.stage) else {
                    throw USDRead.invalid("USD joint influences without a skeleton at \(prim.path)")
                }
                animation.skins.append((result, prim, skeleton, built))
            }
            for property in [material.diffuse, material.emission, material.metalness, material.roughness, material.normal, material.descriptor.ambientOcclusion] {
                if case .texture = property.contents, result.geometry?.mesh.stream(.textureCoordinate(0)) == nil {
                    throw USDRead.invalid("USD textured mesh requires primvars:st")
                }
            }
            result.geometry?.name = result.name
        }
        if try USDTransformOperation.operations(prim).operations.contains(where: \.isAnimated) {
            let (operations, resets) = try USDTransformOperation.operations(prim)
            animation.runtime.transforms.append(.init(node: result, operations: operations, resets: resets))
        }
        if prim.typeName == "Skeleton" { animation.skeletons[prim.path] = result }
        let world = parentWorld * local
        guard world.columnMajorElements.allSatisfy({ $0.isFinite }) else { throw USDRead.invalid("USD transform overflow") }
        // Ancestors that author display primvars, nearest first, for descendants that don't.
        let childSources = prim.properties.contains { $0.name == "primvars:displayColor" || $0.name == "primvars:displayOpacity" }
            ? [prim] + primvarSources : primvarSources
        for child in prim.children {
            if let node = try node(child, parentWorld: world, materials: materials, inheritedMaterial: boundMaterial, animation: animation,
                                   primvarSources: childSources) { result.addChild(node) }
        }
        return result
    }
}

/// Reads USD values as numbers, strings and arrays, failing on anything else; the schema readers and both USD
/// mappers use it.
public enum USDRead {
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
        guard property.kind == .attribute, let type = property.typeName, types.contains(type) else {
            throw invalid("Invalid USD type for \(prim.path).\(name)")
        }
        guard property.value != .blocked else { throw .unsupported("Blocked USD attribute \(name)") }
        return property.value
    }
}

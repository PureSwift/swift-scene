import SceneCore
import SceneFormats
import SceneGraph

/// A composed stage's meshes at a time, in the layout RealityKit's `USDPlayer` gives them: a vertex for each point, and
/// more where its faces' corners differ, indexed as triangles, and one of each mesh that's instanced. SceneRealityUSD
/// plays stages with it.
@_spi(SceneRealityEngine)
public struct USDStageMeshes {

    public struct Mesh {
        /// The prim's, or a name below the instance or instancer that has it.
        public var path: String
        /// Where each instance is, in metres with y up.
        public var transforms: [Matrix4x4]
        public var geometry: Geometry
        public var skin: Skin?
    }

    /// What changes when the mesh itself does.
    public struct Geometry: Equatable {
        public var positions: [SIMD3<Float>] = []
        public var normals: [SIMD3<Float>] = []
        /// Tangents, bitangents and texture coordinates from the bottom, for a mesh that has coordinates or a material.
        public var tangents: [SIMD3<Float>]?
        public var bitangents: [SIMD3<Float>] = []
        public var coordinates: [SIMD2<Float>] = []
        /// A colour for each vertex, or one for them all.
        public var colors: [SIMD4<Float>]?
        public var indices: [UInt32] = []
        /// Triangles of one material each: the indices, and the material's path if it has one.
        public var parts: [Part] = []
        /// The materials bound to it or its subsets, used by a part or not.
        public var materials: [String] = []
        /// The point each vertex is of.
        var points: [Int] = []

        public struct Part: Equatable {
            public var indices: Range<Int>
            public var material: String?
        }
    }

    public struct Skin: Equatable {
        /// How many joints move each vertex.
        public var width = 0
        /// Where each joint takes the mesh from where it's bound, in the mesh's space.
        public var joints: [Matrix4x4] = []
        public var jointIndices: [UInt32] = []
        public var jointWeights: [Float] = []
        public var geometryBind = Matrix4x4.identity
        /// How far each blend shape moves each vertex, those between shapes as their own.
        public var shapes: [[SIMD3<Float>]] = []
        public var shapeWeights: [Float] = []
    }

    public let stage: USDStage
    /// What an instance is of, by its path; nil for a prim that isn't one.
    private let prototype: (String) -> String?
    private let bindings: USDMaterialReader
    /// The geometry of meshes that don't change.
    private var still: [String: Geometry] = [:]

    public init(stage: USDStage, prototype: @escaping (String) -> String?) {
        self.stage = stage
        self.prototype = prototype
        bindings = USDMaterialReader(stage: stage, archive: nil)
    }

    private static func isActive(_ prim: USDPrim) -> Bool { prim.metadata["active"] != .boolean(false) }

    // MARK: The stage at a time

    /// A mesh found in the stage, before its geometry's made.
    private struct Found {
        var path: String
        var prim: USDPrim
        var transforms: [Matrix4x4]
        var colorSources: [USDPrim]
    }

    private struct Context {
        var purpose = "default"
        var isHidden = false
        var colorSources: [USDPrim] = []
    }

    private struct Walk {
        var time: Double
        var root: Matrix4x4
        var found: [Found] = []
        /// Each instance's meshes' places among those found, by what it's an instance of.
        var instances: [String: [Int]] = [:]
        var skeletons: [String: Matrix4x4] = [:]
        var errors: [String] = []
    }

    /// The stage's meshes at a time code, with what's wrong with those that can't be read.
    public mutating func meshes(at time: Double) -> (meshes: [Mesh], errors: [String]) {
        let root = root
        var walk = Walk(time: time, root: root), meshes: [Mesh] = []
        for prim in stage.rootPrims { visit(prim, root, Context(), &walk) }
        for found in walk.found {
            do {
                let geometry = try geometry(found, at: time)
                guard !geometry.indices.isEmpty else { continue }
                let skin = found.transforms.count == 1 ? try skin(found, geometry, walk) : nil
                meshes.append(Mesh(path: found.path, transforms: found.transforms, geometry: geometry, skin: skin))
            } catch { walk.errors.append("Mesh \(found.path): \(error)") }
        }
        return (meshes, walk.errors)
    }

    /// The stage's own space in metres with y up.
    private var root: Matrix4x4 {
        let units = USDSceneDecoder.number(stage.metadata["metersPerUnit"]).map(Float.init) ?? 0.01
        let scale = Matrix4x4(scale: SIMD3(repeating: units))
        return stage.metadata["upAxis"] == .string("Z") ? Matrix4x4(rotation: Quaternion(angle: -.pi / 2, around: SIMD3(1, 0, 0))) * scale : scale
    }

    /// Where a prim is at a time code, in metres with y up; nil when there's none at the path.
    public func placement(of path: String, at time: Double) throws -> Matrix4x4? {
        guard path != "/" else { return root }
        guard let prim = stage.prim(at: path) else { return nil }
        let parent = path.lastIndex(of: "/").map { String(path[..<$0]) } ?? ""
        let (operations, resets) = try USDTransformOperation.operations(prim)
        guard var place = resets ? root : try placement(of: parent.isEmpty ? "/" : parent, at: time) else { return nil }
        for operation in operations { place *= try operation.matrix(operation.components(at: time)) }
        return place
    }

    /// Finds the meshes at or below a prim, as they're placed below `parent`.
    private func visit(_ prim: USDPrim, _ parent: Matrix4x4, _ context: Context, _ walk: inout Walk) {
        let type = prim.typeName ?? ""
        guard Self.isActive(prim), !["Material", "Shader", "NodeGraph", "GeomSubset", "SkelAnimation", "BlendShape"].contains(type) else { return }
        var context = context, world = parent
        do {
            if let purpose = try USDRead.heldAttribute(prim, "purpose", types: ["token"]) { context.purpose = try USDRead.string(purpose) }
            if let property = prim[property: "visibility"], USDComposer.value(of: property, at: walk.time) == .string("invisible") {
                context.isHidden = true
            }
            let (operations, resets) = try USDTransformOperation.operations(prim)
            if resets { world = walk.root }
            for operation in operations { world *= try operation.matrix(operation.components(at: walk.time)) }
        } catch { walk.errors.append("\(prim.path): \(error)") }
        if prim.properties.contains(where: { $0.name == "primvars:displayColor" || $0.name == "primvars:displayOpacity" }) {
            context.colorSources.insert(prim, at: 0)
        }
        if type == "Skeleton" { walk.skeletons[prim.path] = world }
        if type == "Mesh" || USDShapes.types.contains(type), ["default", "render"].contains(context.purpose) {
            if context.isHidden {
                walk.errors.append("Mesh \(prim.path): it's invisible")
            } else {
                walk.found.append(Found(path: prim.path, prim: prim, transforms: [world], colorSources: Array(context.colorSources.dropFirst(
                    context.colorSources.first == prim ? 1 : 0))))
            }
        }
        if type == "PointInstancer" { return visitInstancer(prim, world, context, &walk) }
        // Another of what's been found already is there again; the first gives its meshes their names.
        guard let source = prototype(prim.path) else {
            for child in prim.children { visit(child, world, context, &walk) }
            return
        }
        var inner = Walk(time: walk.time, root: walk.root)
        for child in prim.children { visit(child, world, context, &inner) }
        walk.skeletons.merge(inner.skeletons) { first, _ in first }
        if let known = walk.instances[source], known.count == inner.found.count {
            for (index, found) in zip(known, inner.found) { walk.found[index].transforms += found.transforms }
            return
        }
        walk.errors += inner.errors
        add(inner.found, below: prim.path, "proto_", as: source, &walk)
    }

    private func visitInstancer(_ prim: USDPrim, _ world: Matrix4x4, _ context: Context, _ walk: inout Walk) {
        do {
            let instances = try USDPointInstancer.instances(prim, at: walk.time)
            for (index, path) in USDPointInstancer.prototypes(prim).enumerated() {
                let places = instances.filter { $0.prototype == index }.map { world * $0.matrix }
                guard let prototype = stage.prim(at: path), !places.isEmpty else { continue }
                var inner = Walk(time: walk.time, root: .identity)
                visit(prototype, .identity, context, &inner)
                for found in inner.found.indices {
                    let own = inner.found[found].transforms
                    inner.found[found].transforms = places.flatMap { place in own.map { place * $0 } }
                }
                walk.errors += inner.errors
                add(inner.found, below: prim.path, "proto\(index)_", as: "\(prim.path)#\(index)", &walk)
            }
        } catch { walk.errors.append("\(prim.path): \(error)") }
    }

    private func add(_ found: [Found], below path: String, _ prefix: String, as source: String, _ walk: inout Walk) {
        var places: [Int] = []
        for (number, var mesh) in found.enumerated() {
            mesh.path = "\(path)/\(prefix)\(mesh.prim.name)_id\(number)"
            places.append(walk.found.count)
            walk.found.append(mesh)
        }
        walk.instances[source] = places
    }

    // MARK: Geometry

    /// A prim with each attribute's value at a time in place of its samples.
    private static func held(_ prim: USDPrim, at time: Double) -> USDPrim {
        USDPrim(name: prim.name, path: prim.path, typeName: prim.typeName, metadata: prim.metadata, properties: prim.properties.map {
            guard !$0.timeSamples.isEmpty else { return $0 }
            return USDProperty(name: $0.name, kind: $0.kind, typeName: $0.typeName, isCustom: $0.isCustom, variability: $0.variability,
                               value: USDComposer.value(of: $0, at: time), metadata: $0.metadata)
        }, children: prim.children)
    }

    private mutating func geometry(_ found: Found, at time: Double) throws(SceneFormatError) -> Geometry {
        if let known = still[found.prim.path] { return known }
        let isStill = ([found.prim] + found.colorSources).allSatisfy { $0.properties.allSatisfy { $0.timeSamples.count < 2 || $0.name.hasPrefix("xformOp") || $0.name == "visibility" } }
        let sources = found.colorSources.map { Self.held($0, at: time) }
        let made = try geometry(Self.held(found.prim, at: time), sources)
        if isStill { still[found.prim.path] = made }
        return made
    }

    /// The material bound at a path, when there is one there.
    private func material(at path: String) throws(SceneFormatError) -> String? {
        guard let bound = try bindings.boundMaterialPath(path), let prim = stage.prim(at: bound), prim.typeName == "Material", Self.isActive(prim) else {
            return nil
        }
        return bound
    }

    private func geometry(_ prim: USDPrim, _ colorSources: [USDPrim]) throws(SceneFormatError) -> Geometry {
        guard let shape = prim.typeName == "Mesh" ? prim : try USDShapes.mesh(prim) else { throw USDRead.invalid("It has no mesh") }
        let topology = try USDMeshTopology(shape)
        // Subdivided surfaces are their cages, with their faces' normals, as RealityKit has them.
        let normals = topology.subdivisionScheme == "none"
            ? try USDPrimvar(shape, name: "normals", types: ["normal3f[]"], width: 3, fallback: "vertex", topology: topology) : nil
        let coordinates = try USDPrimvar(shape, name: "primvars:st", types: ["texCoord2f[]", "float2[]"], width: 2, fallback: "constant", topology: topology)
        func display(_ name: String, _ type: String, _ width: Int) throws(SceneFormatError) -> USDPrimvar? {
            if let own = try USDPrimvar(prim, name: name, types: [type], width: width, fallback: "constant", topology: topology) { return own }
            for source in colorSources {
                guard let found = try USDPrimvar(source, name: name, types: [type], width: width, fallback: "constant", topology: topology) else { continue }
                return found.interpolation == "constant" ? found : nil
            }
            return nil
        }
        let color = try display("primvars:displayColor", "color3f[]", 3), opacity = try display("primvars:displayOpacity", "float[]", 1)
        let isColored = color != nil || opacity != nil
        let isOneColor = isColored && [color, opacity].allSatisfy { $0 == nil || $0!.interpolation == "constant" }

        // Which part each face is in: a subset's with a material of its own, or else the mesh's.
        let own = try material(at: prim.path)
        var partMaterials: [String?] = [], parts = [Int?](repeating: nil, count: topology.faceVertexCounts.count)
        for subset in prim.children where subset.typeName == "GeomSubset" && Self.isActive(subset) {
            guard try USDRead.attribute(subset, "familyName", types: ["token"]).map(USDRead.string) == "materialBind",
                  subset.properties.contains(where: { $0.name.hasPrefix("material:binding") }), let bound = try material(at: subset.path) else { continue }
            for face in try USDRead.heldAttribute(subset, "indices", types: ["int[]"]).map(USDRead.integers) ?? [] where parts.indices.contains(face) {
                parts[face] = partMaterials.count
            }
            partMaterials.append(bound)
        }
        partMaterials.append(own)
        let bound = partMaterials.compactMap { $0 }

        struct Corner: Hashable {
            var normal: SIMD3<Float>, coordinate: SIMD2<Float>, color: SIMD4<Float>
        }
        var result = Geometry(), corners = [Corner?](repeating: nil, count: topology.points.count)
        var others: [Int: [Corner: Int]] = [:], extra: [(point: Int, corner: Corner)] = []
        var partIndices = [[UInt32]](repeating: [], count: partMaterials.count)
        var start = 0
        for (face, count) in topology.faceVertexCounts.enumerated() {
            defer { start += count }
            guard !topology.holes.contains(face) else { continue }
            let points = topology.faceVertexIndices[start..<start + count].map { $0 }, polygon = points.map { topology.points[$0] }
            let faceNormal = Triangulation.newellNormal(polygon) * (topology.isLeftHanded ? -1 : 1)
            var vertices: [UInt32] = []
            for (offset, point) in points.enumerated() {
                func sample(_ primvar: USDPrimvar) -> [Float] { primvar.sample(point: point, face: face, corner: start + offset) }
                let normal = normals.map(sample).map { SIMD3($0[0], $0[1], $0[2]) } ?? faceNormal
                let coordinate = coordinates.map(sample).map { SIMD2($0[0], $0[1]) } ?? .zero
                var tint = SIMD4<Float>.zero
                if isColored {
                    let rgb = color.map(sample) ?? [0.5, 0.5, 0.5]
                    tint = SIMD4(rgb[0], rgb[1], rgb[2], opacity.map(sample)?[0] ?? 1)
                }
                let corner = Corner(normal: normal, coordinate: coordinate, color: tint)
                // A point's vertex is its first corner's; corners unlike it come after all the points.
                if corners[point] == nil { corners[point] = corner }
                if corners[point] == corner {
                    vertices.append(UInt32(point))
                } else if let known = others[point]?[corner] {
                    vertices.append(UInt32(known))
                } else {
                    let index = topology.points.count + extra.count
                    others[point, default: [:]][corner] = index
                    extra.append((point, corner))
                    vertices.append(UInt32(index))
                }
            }
            var triangles = count < 5 ? [] : Triangulation.triangulate([polygon])
            if triangles.count != count - 2 { triangles = (1..<count - 1).map { SIMD3(0, $0, $0 + 1) } }
            for triangle in triangles {
                let order = topology.isLeftHanded ? [triangle.z, triangle.y, triangle.x] : [triangle.x, triangle.y, triangle.z]
                partIndices[parts[face] ?? partMaterials.count - 1] += order.map { vertices[$0] }
            }
        }
        let all = corners.enumerated().map { (point: $0, corner: $1 ?? Corner(normal: .zero, coordinate: .zero, color: .zero)) } + extra
        result.points = all.map(\.point)
        result.materials = bound
        result.positions = all.map { topology.points[$0.point] }
        result.normals = all.map(\.corner.normal)
        if isColored { result.colors = isOneColor ? [extra.first?.corner.color ?? corners.lazy.compactMap { $0 }.first?.color ?? .one] : all.map(\.corner.color) }
        for (indices, material) in zip(partIndices, partMaterials) where !indices.isEmpty {
            result.parts.append(.init(indices: result.indices.count..<result.indices.count + indices.count, material: material))
            result.indices += indices
        }
        if coordinates != nil || result.parts.contains(where: { $0.material != nil }) {
            result.coordinates = all.map(\.corner.coordinate)
            Self.addTangents(&result)
        }
        return result
    }

    /// Tangents along which the first texture coordinate grows, and bitangents the second, both square to the normals.
    private static func addTangents(_ geometry: inout Geometry) {
        var tangents = [SIMD3<Float>](repeating: .zero, count: geometry.positions.count), bitangents = tangents
        for triangle in stride(from: 0, to: geometry.indices.count, by: 3) {
            let corners = (0..<3).map { Int(geometry.indices[triangle + $0]) }
            let (a, b, c) = (corners[0], corners[1], corners[2])
            let p = geometry.positions[b] - geometry.positions[a], q = geometry.positions[c] - geometry.positions[a]
            let s = geometry.coordinates[b] - geometry.coordinates[a], t = geometry.coordinates[c] - geometry.coordinates[a]
            let area = s.x * t.y - t.x * s.y
            guard abs(area) > .leastNormalMagnitude else { continue }
            for corner in corners {
                tangents[corner] += (p * t.y - q * s.y) / area
                bitangents[corner] += (q * s.x - p * t.x) / area
            }
        }
        for index in tangents.indices {
            let normal = geometry.normals[index]
            var tangent = tangents[index] - normal * (tangents[index] * normal).sum()
            if !(tangent.length > 1e-12) {
                // Without coordinates to go by, along x as far as the normal lets it.
                let axis = abs(normal.x) < 0.99 ? SIMD3<Float>(1, 0, 0) : SIMD3(0, 0, -normal.x)
                tangent = axis - normal * (axis * normal).sum()
            }
            tangent = tangent.normalized
            let side = normal.cross(tangent)
            tangents[index] = tangent
            let bitangent = bitangents[index] - normal * (bitangents[index] * normal).sum()
            bitangents[index] = bitangent.length > 1e-12 ? bitangent.normalized : side
        }
        geometry.tangents = tangents
        geometry.bitangents = bitangents
    }

    // MARK: Skins

    private func skin(_ found: Found, _ geometry: Geometry, _ walk: Walk) throws(SceneFormatError) -> Skin? {
        guard found.prim.typeName == "Mesh" else { return nil }
        let prim = Self.held(found.prim, at: walk.time), topology = try USDMeshTopology(prim)
        let binding = try USDSkinBinding(prim, topology: topology)
        guard let path = try USDSceneDecoder.boundSkeleton(prim, stage: stage), let holder = stage.prim(at: path), holder.typeName == "Skeleton",
              let place = walk.skeletons[path], let inverse = found.transforms[0].inverted else { return nil }
        let skeleton = try USDSceneDecoder.Animation.skeleton(holder, node: Node(), stage: stage)
        var skin = Skin()
        if let indices = binding.jointIndices, let weights = binding.jointWeights {
            var map: [Int?]?, current: USDPrim? = prim
            while let named = current {
                if named[property: "skel:joints"] != nil {
                    map = try USDSkelRead.tokens(named, "skel:joints").map { skeleton.joints.firstIndex(of: $0) }
                    break
                }
                guard let slash = named.path.lastIndex(of: "/"), slash != named.path.startIndex else { break }
                current = stage.prim(at: String(named.path[..<slash]))
            }
            skin.width = indices.elementSize
            skin.geometryBind = try USDSceneDecoder.Animation.geometryBind(prim)
            let runtime = USDSceneRuntime(startTimeCode: 0, endTimeCode: 0, timeCodesPerSecond: 24), toMesh = inverse * place
            skin.joints = runtime.skinningTransforms(skeleton, at: walk.time).map { toMesh * $0 }
            for point in geometry.points {
                for joint in indices.sample(point: point, face: 0, corner: 0) {
                    let index = Int(joint), known = map.map { $0.indices.contains(index) ? $0[index] : nil } ?? index
                    guard let known, skin.joints.indices.contains(known) else { throw USDRead.invalid("Joint \(index) isn't its skeleton's") }
                    skin.jointIndices.append(UInt32(known))
                }
                skin.jointWeights += weights.sample(point: point, face: 0, corner: 0)
            }
        }
        if prim[property: "skel:blendShapes"]?.value != nil {
            let names = try USDSkelRead.tokens(prim, "skel:blendShapes")
            var targets: [String] = []
            switch prim[property: "skel:blendShapeTargets"]?.value {
            case .path(let path)?: targets = [path]
            case .array(let items)?: targets = items.compactMap { if case .path(let path) = $0 { return path }; return nil }
            default: break
            }
            let weights = skeleton.animation.flatMap { USDSceneRuntime.sample($0.blendShapeWeights, at: walk.time, slerp: false) }
            for (name, target) in zip(names, targets) {
                guard let shapePrim = stage.prim(at: target), shapePrim.typeName == "BlendShape" else { continue }
                let shape = try USDBlendShape(shapePrim)
                let channel = skeleton.animation?.blendShapes.firstIndex(of: name)
                let weight = channel.flatMap { channel in weights.map { $0.indices.contains(channel) ? $0[channel][0] : 0 } } ?? 0
                let keys = shape.inbetweens + [(weight: 1, offsets: shape.offsets)]
                skin.shapeWeights += Self.weights(of: keys.map(\.weight), at: weight)
                for key in keys {
                    var offsets = [SIMD3<Float>](repeating: .zero, count: topology.points.count)
                    for (slot, offset) in key.offsets.enumerated() {
                        let point = shape.pointIndices?[slot] ?? slot
                        if offsets.indices.contains(point) { offsets[point] = offset }
                    }
                    skin.shapes.append(geometry.points.map { offsets[$0] })
                }
            }
        }
        return skin.width == 0 && skin.shapes.isEmpty ? nil : skin
    }

    /// How much there is of each shape on the way from none to the last, at a weight: of the two it's between.
    static func weights(of keys: [Float], at weight: Float) -> [Float] {
        var result = [Float](repeating: 0, count: keys.count)
        let all = [0] + keys
        var lower = 0
        while lower < all.count - 2, weight > all[lower + 1] { lower += 1 }
        let width = all[lower + 1] - all[lower], part = width != 0 ? (weight - all[lower]) / width : 0
        if lower > 0 { result[lower - 1] = 1 - part }
        result[lower] = part
        return result
    }
}

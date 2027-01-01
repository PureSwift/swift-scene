import SceneCore
import SceneFormats

/// UsdSkel's schemas read as values, for both USD mappers: a `Skeleton`'s joints and transforms, a `SkelAnimation`'s
/// joint values over time, and a skinned prim's binding.
///
/// Matrices are 16 doubles, USD's rows read in order: with USD's row vectors that's our column-major convention.
public struct USDSkeleton: Sendable {
    /// The joints' paths, each a joint's ancestors and itself joined by slashes.
    public let joints: [String]
    /// Each joint's world transform when the skin was bound; empty when not authored.
    public let bindTransforms: [[Double]]
    /// Each joint's local transform when no animation applies; empty when not authored.
    public let restTransforms: [[Double]]
    /// The `SkelAnimation` the skeleton plays (`skel:animationSource`).
    public let animationSource: String?

    public init(_ prim: USDPrim) throws(SceneFormatError) {
        joints = try USDSkelRead.tokens(prim, "joints")
        bindTransforms = try USDSkelRead.matrices(prim, "bindTransforms", count: joints.count)
        restTransforms = try USDSkelRead.matrices(prim, "restTransforms", count: joints.count)
        animationSource = try USDSkelRead.target(prim, "skel:animationSource")
    }
}

/// A `SkelAnimation`: per-joint translations, rotations and scales, each a default and time samples.
public struct USDSkelAnimation: Sendable {
    /// One channel: each element's components (3 for vectors, 4 for quaternions as x, y, z, w).
    public struct Channel: Sendable {
        public let value: [[Float]]?
        public let samples: [(time: Double, value: [[Float]])]

        /// The keys a sampled channel plays: its samples, or else its default at time 0.
        public var keys: [(time: Double, value: [[Float]])] {
            if !samples.isEmpty { return samples }
            return value.map { [(0, $0)] } ?? []
        }
    }

    public let joints: [String]
    public let translations: Channel
    public let rotations: Channel
    public let scales: Channel
    /// The blend shapes the animation weights, by name.
    public let blendShapes: [String]
    /// Each blend shape's weight, one component each.
    public let blendShapeWeights: Channel

    public init(_ prim: USDPrim) throws(SceneFormatError) {
        joints = prim[property: "joints"] == nil ? [] : try USDSkelRead.tokens(prim, "joints")
        let count = joints.count
        translations = try Self.channel(prim, "translations", types: ["float3[]"], width: 3, count: count)
        rotations = try Self.channel(prim, "rotations", types: ["quatf[]"], width: 4, count: count)
        scales = try Self.channel(prim, "scales", types: ["half3[]"], width: 3, count: count)
        blendShapes = prim[property: "blendShapes"] == nil ? [] : try USDSkelRead.tokens(prim, "blendShapes")
        blendShapeWeights = try Self.channel(prim, "blendShapeWeights", types: ["float[]"], width: 1, count: blendShapes.count)
    }

    static func channel(_ prim: USDPrim, _ name: String, types: [String], width: Int, count: Int) throws(SceneFormatError) -> Channel {
        guard let property = prim[property: name] else { return Channel(value: nil, samples: []) }
        guard property.kind == .attribute, let type = property.typeName, types.contains(type) else {
            throw USDRead.invalid("Invalid USD type for \(prim.path).\(name)")
        }
        func elements(_ value: USDValue) throws(SceneFormatError) -> [[Float]] {
            var result: [[Float]] = []
            for element in try USDRead.array(value) {
                var components = width == 1 ? [try USDRead.scalar(element)] : try USDRead.tuple(element, count: width)
                // USD writes a quaternion's real part first.
                if width == 4 { components = [components[1], components[2], components[3], components[0]] }
                result.append(components)
            }
            guard result.count == count else { throw USDRead.invalid("USD \(prim.path).\(name) doesn't have one value per joint") }
            return result
        }
        var value: [[Float]]?
        if let authored = property.value, authored != .blocked { value = try elements(authored) }
        var samples: [(time: Double, value: [[Float]])] = []
        for sample in property.timeSamples { samples.append((sample.time, try elements(sample.value))) }
        return Channel(value: value, samples: samples)
    }
}

/// How a skinned prim binds to a skeleton (`SkelBindingAPI`).
public struct USDSkinBinding: Sendable {
    /// The skeleton (`skel:skeleton`).
    public let skeleton: String?
    /// The prim's transform when it was bound (`primvars:skel:geomBindTransform`).
    public let geometryBindTransform: [Double]?
    /// Each point's joints, `elementSize` at a time.
    public let jointIndices: USDPrimvar?
    /// Each point's weights for those joints.
    public let jointWeights: USDPrimvar?

    /// The skeleton a prim binds itself, not inheriting one.
    public static func skeleton(of prim: USDPrim) throws(SceneFormatError) -> String? {
        try USDSkelRead.target(prim, "skel:skeleton")
    }

    public init(_ prim: USDPrim, topology: USDMeshTopology) throws(SceneFormatError) {
        skeleton = try USDSkelRead.target(prim, "skel:skeleton")
        if let value = try USDRead.attribute(prim, "primvars:skel:geomBindTransform", types: ["matrix4d"]) {
            geometryBindTransform = try USDSkelRead.matrix(value)
        } else {
            geometryBindTransform = nil
        }
        jointIndices = try USDPrimvar(prim, name: "primvars:skel:jointIndices", types: ["int[]"], width: 1, fallback: "vertex",
                                      topology: topology, grouped: true)
        jointWeights = try USDPrimvar(prim, name: "primvars:skel:jointWeights", types: ["float[]"], width: 1, fallback: "vertex",
                                      topology: topology, grouped: true)
        for primvar in [jointIndices, jointWeights] {
            if let primvar, !["vertex", "constant"].contains(primvar.interpolation) {
                throw USDRead.invalid("USD joint influences must be vertex or constant")
            }
        }
        if let jointIndices, let jointWeights,
           jointIndices.elementSize != jointWeights.elementSize || jointIndices.interpolation != jointWeights.interpolation {
            throw USDRead.invalid("USD joint indices and weights don't match")
        }
    }
}

enum USDSkelRead {
    static func tokens(_ prim: USDPrim, _ name: String) throws(SceneFormatError) -> [String] {
        guard let value = try USDRead.attribute(prim, name, types: ["token[]"]) else { return [] }
        var result: [String] = []
        for token in try USDRead.array(value) { result.append(try USDRead.string(token)) }
        return result
    }

    static func matrices(_ prim: USDPrim, _ name: String, count: Int) throws(SceneFormatError) -> [[Double]] {
        guard let value = try USDRead.attribute(prim, name, types: ["matrix4d[]"]) else { return [] }
        var result: [[Double]] = []
        for element in try USDRead.array(value) { result.append(try matrix(element)) }
        guard result.count == count else { throw USDRead.invalid("USD \(prim.path).\(name) doesn't have one matrix per joint") }
        return result
    }

    static func matrix(_ value: USDValue) throws(SceneFormatError) -> [Double] {
        guard case .tuple(let rows) = value, rows.count == 4 else { throw USDRead.invalid("Invalid USD matrix") }
        var elements: [Double] = []
        for row in rows {
            guard case .tuple(let entries) = row, entries.count == 4 else { throw USDRead.invalid("Invalid USD matrix") }
            for entry in entries {
                guard case .number(let spelling) = entry, let number = Double(spelling), number.isFinite else {
                    throw USDRead.invalid("Invalid USD matrix")
                }
                elements.append(number)
            }
        }
        return elements
    }

    /// A relationship's first target.
    static func target(_ prim: USDPrim, _ name: String) throws(SceneFormatError) -> String? {
        guard let property = prim[property: name] else { return nil }
        guard property.kind == .relationship else { throw USDRead.invalid("USD \(prim.path).\(name) isn't a relationship") }
        switch property.value {
        case .path(let path)?: return path
        case .array(let targets)?:
            guard case .path(let path)? = targets.first else { return nil }
            return path
        default: return nil
        }
    }
}

/// A `BlendShape`: offsets of some or all of a mesh's points, and in-between shapes at other weights.
public struct USDBlendShape: Sendable {
    /// The points the offsets move; nil for all of them, in order.
    public let pointIndices: [Int]?
    public let offsets: [SIMD3<Float>]
    /// In-between shapes, by weight, each with offsets for the same points.
    public let inbetweens: [(weight: Float, offsets: [SIMD3<Float>])]

    public init(_ prim: USDPrim) throws(SceneFormatError) {
        func vectors(_ value: USDValue) throws(SceneFormatError) -> [SIMD3<Float>] {
            var result: [SIMD3<Float>] = []
            for element in try USDRead.array(value) {
                let v = try USDRead.tuple(element, count: 3)
                result.append(SIMD3(v[0], v[1], v[2]))
            }
            return result
        }
        offsets = try USDRead.attribute(prim, "offsets", types: ["vector3f[]"]).map(vectors) ?? []
        pointIndices = try USDRead.attribute(prim, "pointIndices", types: ["int[]"]).map(USDRead.integers)
        if let pointIndices, pointIndices.count != offsets.count {
            throw USDRead.invalid("USD blend shape \(prim.path) has \(offsets.count) offsets for \(pointIndices.count) points")
        }
        var inbetweens: [(weight: Float, offsets: [SIMD3<Float>])] = []
        for property in prim.properties where property.name.hasPrefix("inbetweens:") && !property.name.hasSuffix(":normalOffsets") {
            guard let value = try USDRead.attribute(prim, property.name, types: ["point3f[]"]) else { continue }
            let weight = try USDRead.scalar(property.metadata["weight"] ?? .number("0"))
            let shape = try vectors(value)
            guard shape.count == offsets.count else { throw USDRead.invalid("USD in-between \(property.name) of \(prim.path) has the wrong count") }
            inbetweens.append((weight, shape))
        }
        self.inbetweens = inbetweens.sorted { $0.weight < $1.weight }
    }

    /// The offset of the shape's `slot`-th point at `weight`: the shapes from weight 0 (none) through the
    /// in-betweens to 1 (`offsets`), interpolated linearly, and extrapolated past either end, as UsdSkel blends.
    public func offset(_ slot: Int, weight: Float) -> SIMD3<Float> {
        guard !inbetweens.isEmpty else { return offsets[slot] * weight }
        let shares = shares(at: weight)
        var offset = offsets[slot] * shares.full
        for (shape, share) in zip(inbetweens, shares.inbetweens) where share != 0 { offset += shape.offsets[slot] * share }
        return offset
    }

    /// How much of the shape itself and of each in-between there is at `weight`.
    func shares(at weight: Float) -> (full: Float, inbetweens: [Float]) {
        let keys = [0] + inbetweens.map(\.weight) + [1]
        var lower = 0
        while lower < keys.count - 2, weight > keys[lower + 1] { lower += 1 }
        var shares = [Float](repeating: 0, count: keys.count)
        let t = keys[lower + 1] == keys[lower] ? 0 : (weight - keys[lower]) / (keys[lower + 1] - keys[lower])
        shares[lower] = 1 - t
        shares[lower + 1] = t
        return (shares[keys.count - 1], Array(shares[1..<keys.count - 1]))
    }
}

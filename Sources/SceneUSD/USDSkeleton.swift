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

    public init(_ prim: USDPrim) throws(SceneFormatError) {
        joints = try USDSkelRead.tokens(prim, "joints")
        let count = joints.count
        translations = try Self.channel(prim, "translations", types: ["float3[]"], width: 3, count: count)
        rotations = try Self.channel(prim, "rotations", types: ["quatf[]"], width: 4, count: count)
        scales = try Self.channel(prim, "scales", types: ["half3[]"], width: 3, count: count)
    }

    static func channel(_ prim: USDPrim, _ name: String, types: [String], width: Int, count: Int) throws(SceneFormatError) -> Channel {
        guard let property = prim[property: name] else { return Channel(value: nil, samples: []) }
        guard property.kind == .attribute, let type = property.typeName, types.contains(type) else {
            throw USDRead.invalid("Invalid USD type for \(prim.path).\(name)")
        }
        func elements(_ value: USDValue) throws(SceneFormatError) -> [[Float]] {
            var result: [[Float]] = []
            for element in try USDRead.array(value) {
                var components = try USDRead.tuple(element, count: width)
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

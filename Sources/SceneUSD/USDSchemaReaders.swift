import SceneCore
import SceneFormats

// Schema readers both USD mappers use: SceneUSD's to scenes and SceneModel's to Model I/O assets. Each reads a prim's
// authored values and checks them; what to build from them is the mapper's.

/// A mesh's topology (`UsdGeomMesh`): its points, faces and holes.
public struct USDMeshTopology: Sendable {
    public let points: [SIMD3<Float>]
    public let faceVertexCounts: [Int]
    public let faceVertexIndices: [Int]
    public let holes: Set<Int>
    public let isLeftHanded: Bool
    /// `none`, or a subdivision scheme; USD's default is `catmullClark`.
    public let subdivisionScheme: String

    public init(_ prim: USDPrim) throws(SceneFormatError) {
        subdivisionScheme = try USDRead.string(USDRead.attribute(prim, "subdivisionScheme", types: ["token"]) ?? .string("catmullClark"))
        guard let pointValue = try USDRead.attribute(prim, "points", types: ["point3f[]"]),
              let countValue = try USDRead.attribute(prim, "faceVertexCounts", types: ["int[]"]),
              let indexValue = try USDRead.attribute(prim, "faceVertexIndices", types: ["int[]"]) else {
            throw USDRead.invalid("Missing USD mesh topology")
        }
        var points: [SIMD3<Float>] = []
        for point in try USDRead.array(pointValue) {
            let v = try USDRead.tuple(point, count: 3)
            points.append(SIMD3(v[0], v[1], v[2]))
        }
        let counts = try USDRead.integers(countValue)
        let indices = try USDRead.integers(indexValue)
        var total = 0
        for count in counts {
            guard count >= 3, count <= indices.count - total else { throw USDRead.invalid("Invalid USD face vertex count") }
            total += count
        }
        guard total == indices.count, indices.allSatisfy({ points.indices.contains($0) }) else {
            throw USDRead.invalid("Invalid USD face vertex indices")
        }
        let holes = try USDRead.integers(USDRead.attribute(prim, "holeIndices", types: ["int[]"]) ?? .array([]))
        guard holes.allSatisfy({ counts.indices.contains($0) }), Set(holes).count == holes.count else {
            throw USDRead.invalid("Invalid USD hole indices")
        }
        let orientation = try USDRead.string(USDRead.attribute(prim, "orientation", types: ["token"]) ?? .string("rightHanded"))
        guard ["rightHanded", "leftHanded"].contains(orientation) else { throw USDRead.invalid("Invalid USD orientation") }
        self.points = points
        faceVertexCounts = counts
        faceVertexIndices = indices
        self.holes = Set(holes)
        isLeftHanded = orientation == "leftHanded"
    }

    public var cornerCount: Int { faceVertexIndices.count }
}

/// A primvar or interpolated attribute's values, as authored, with its indices and interpolation.
public struct USDPrimvar: Sendable {
    public let values: [[Float]]
    public let indices: [Int]?
    /// `constant`, `uniform`, `vertex`, `varying` or `faceVarying`.
    public let interpolation: String
    /// How many scalars make one element: 1 unless the primvar groups them, as UsdSkel's joint influences do.
    public let elementSize: Int

    /// The attribute named `name`, or nil when the prim doesn't author it. `fallback` is the interpolation when none
    /// is authored.
    ///
    /// With `grouped`, the attribute is an array of scalars whose `elementSize` metadata says how many make one
    /// element, and each of `values` holds that many; `width` must be 1. Without it, an element size other than 1
    /// is unsupported.
    public init?(_ prim: USDPrim, name: String, types: [String], width: Int, fallback: String,
                 topology: USDMeshTopology, grouped: Bool = false) throws(SceneFormatError) {
        // Indices without values (or with blocked ones) index nothing, as in OpenUSD.
        guard let value = try USDRead.heldAttribute(prim, name, types: types) else { return nil }
        let metadata = prim[property: name]?.metadata ?? [:]
        let interpolation = try USDRead.string(metadata["interpolation"] ?? .string(fallback))
        let expected: Int
        switch interpolation {
        case "constant": expected = 1
        case "uniform": expected = topology.faceVertexCounts.count
        case "vertex", "varying": expected = topology.points.count
        case "faceVarying": expected = topology.cornerCount
        default: throw .unsupported("USD interpolation \(interpolation)")
        }
        var elementSize = 1
        if let size = metadata["elementSize"] {
            guard case .number(let spelling) = size, let parsed = Int(spelling), parsed >= 1 else {
                throw USDRead.invalid("Invalid USD primvar elementSize")
            }
            elementSize = parsed
        }
        if elementSize != 1, !grouped { throw .unsupported("USD primvar elementSize") }
        if metadata["unauthoredValuesIndex"] != nil { throw .unsupported("USD unauthored primvar values") }
        var values: [[Float]] = []
        if grouped {
            precondition(width == 1, "Grouped primvars hold scalars")
            var scalars: [Float] = []
            for value in try USDRead.array(value) { scalars.append(try USDRead.scalar(value)) }
            guard scalars.count % elementSize == 0 else { throw USDRead.invalid("USD primvar elementSize mismatch") }
            values = stride(from: 0, to: scalars.count, by: elementSize).map { Array(scalars[$0..<$0 + elementSize]) }
        } else {
            for value in try USDRead.array(value) {
                values.append(width == 1 ? [try USDRead.scalar(value)] : try USDRead.tuple(value, count: width))
            }
        }
        if let value = try USDRead.heldAttribute(prim, name + ":indices", types: ["int[]"]) {
            let parsed = try USDRead.integers(value)
            guard parsed.count == expected else { return nil }
            guard parsed.allSatisfy({ values.indices.contains($0) }) else { throw USDRead.invalid("Invalid USD primvar indices") }
            indices = parsed
        } else {
            // A primvar with the wrong number of values for its interpolation is invalid, and renderers leave it out.
            guard values.count == expected else { return nil }
            indices = nil
        }
        self.values = values
        self.interpolation = interpolation
        self.elementSize = elementSize
    }

    /// Where a corner's value is in `values`.
    public func valueIndex(point: Int, face: Int, corner: Int) -> Int {
        let slot: Int
        switch interpolation {
        case "constant": slot = 0
        case "uniform": slot = face
        case "faceVarying": slot = corner
        default: slot = point
        }
        return indices?[slot] ?? slot
    }

    /// Which authored element a corner takes, before indexing: the slot `valueIndex` looks up.
    public func slot(point: Int, face: Int, corner: Int) -> Int {
        switch interpolation {
        case "constant": 0
        case "uniform": face
        case "faceVarying": corner
        default: point
        }
    }

    public func sample(point: Int, face: Int, corner: Int) -> [Float] {
        values[valueIndex(point: point, face: face, corner: corner)]
    }
}

/// One operation of a prim's `xformOpOrder`, its default value and its time samples.
public struct USDTransformOperation: Sendable {
    public enum Kind: Hashable, Sendable {
        case translate, scale, transform, orient
        case rotateX, rotateY, rotateZ
        /// Three rotations in degrees, applied in the order the axes are named.
        case rotate(order: String)
    }

    /// The attribute's name, `xformOp:<kind>` with any suffix.
    public let name: String
    public let kind: Kind
    public let isInverted: Bool
    /// The default value's components: a matrix row by row, a quaternion real part first.
    public let value: [Float]?
    /// Time codes and component values.
    public let samples: [(time: Double, value: [Float])]

    /// The prim's operations in order, and whether the stack resets the parent's transform.
    public static func operations(_ prim: USDPrim) throws(SceneFormatError) -> (operations: [USDTransformOperation], resets: Bool) {
        guard let order = try USDRead.attribute(prim, "xformOpOrder", types: ["token[]"]) else { return ([], false) }
        var operations: [USDTransformOperation] = []
        var resets = false
        for entry in try USDRead.array(order) {
            var name = try USDRead.string(entry)
            if name == "!resetXformStack!" { operations = []; resets = true; continue }
            let inverted = name.hasPrefix("!invert!")
            if inverted { name = String(name.dropFirst(8)) }
            let parts = name.split(separator: ":")
            guard parts.count >= 2, parts[0] == "xformOp" else { throw USDRead.invalid("Invalid xformOpOrder entry") }
            let token = String(parts[1])
            let kind: Kind
            let types: [String]
            let width: Int
            switch token {
            case "transform": (kind, types, width) = (.transform, ["matrix4d"], 16)
            case "orient": (kind, types, width) = (.orient, ["quatf", "quatd", "quath"], 4)
            case "translate": (kind, types, width) = (.translate, ["float3", "double3", "half3"], 3)
            case "scale": (kind, types, width) = (.scale, ["float3", "double3", "half3"], 3)
            case "rotateX": (kind, types, width) = (.rotateX, ["float", "double", "half"], 1)
            case "rotateY": (kind, types, width) = (.rotateY, ["float", "double", "half"], 1)
            case "rotateZ": (kind, types, width) = (.rotateZ, ["float", "double", "half"], 1)
            case "rotateXYZ", "rotateXZY", "rotateYXZ", "rotateYZX", "rotateZXY", "rotateZYX":
                (kind, types, width) = (.rotate(order: String(token.suffix(3))), ["float3", "double3", "half3"], 3)
            default: throw .unsupported("USD transform operation \(token)")
            }
            guard let property = prim[property: name] else { throw USDRead.invalid("Missing USD transform op \(name)") }
            guard property.kind == .attribute, let type = property.typeName, types.contains(type) else {
                throw USDRead.invalid("Invalid USD type for \(prim.path).\(name)")
            }
            guard property.value != .blocked else { throw .unsupported("Blocked USD attribute \(name)") }
            func components(_ value: USDValue) throws(SceneFormatError) -> [Float] {
                switch width {
                case 1: return [try USDRead.scalar(value)]
                case 16:
                    guard case .tuple(let rows) = value, rows.count == 4 else { throw USDRead.invalid("Invalid USD matrix") }
                    var elements: [Float] = []
                    for row in rows { elements += try USDRead.tuple(row, count: 4) }
                    return elements
                default: return try USDRead.tuple(value, count: width)
                }
            }
            let value = try property.value.map { (value) throws(SceneFormatError) in try components(value) }
            var samples: [(time: Double, value: [Float])] = []
            for sample in property.timeSamples { samples.append((sample.time, try components(sample.value))) }
            guard value != nil || !samples.isEmpty else { throw USDRead.invalid("Missing USD transform op \(name)") }
            operations.append(USDTransformOperation(name: name, kind: kind, isInverted: inverted, value: value, samples: samples))
        }
        return (operations, resets)
    }

    /// The operation's matrix for `components`, in the column-vector convention, inverted when it's an inverse op.
    public func matrix(_ components: [Float]) throws(SceneFormatError) -> Matrix4x4 {
        var operation: Matrix4x4
        switch kind {
        case .translate: operation = Matrix4x4(translation: SIMD3(components[0], components[1], components[2]))
        case .scale: operation = Matrix4x4(scale: SIMD3(components[0], components[1], components[2]))
        case .transform:
            // USD uses row vectors and row-major matrices; read as column-major, that's our convention.
            operation = Matrix4x4(columnMajor: components)
            guard operation[row: 3, column: 0] == 0, operation[row: 3, column: 1] == 0, operation[row: 3, column: 2] == 0, operation[row: 3, column: 3] == 1 else {
                throw .unsupported("Non-affine USD transforms")
            }
        case .orient:
            let q = Quaternion(real: components[0], imag: SIMD3(components[1], components[2], components[3]))
            guard q.length > 0, q.length.isFinite else { throw USDRead.invalid("Invalid USD quaternion") }
            operation = Matrix4x4(rotation: q)
        case .rotateX: operation = Self.rotation(axis: "X", angle: components[0])
        case .rotateY: operation = Self.rotation(axis: "Y", angle: components[0])
        case .rotateZ: operation = Self.rotation(axis: "Z", angle: components[0])
        case .rotate(let order):
            operation = .identity
            for axis in order {
                let index = axis == "X" ? 0 : axis == "Y" ? 1 : 2
                operation = Self.rotation(axis: axis, angle: components[index]) * operation
            }
        }
        if isInverted {
            guard let inverse = operation.inverted else { throw USDRead.invalid("Singular inverse USD transform op") }
            operation = inverse
        }
        return operation
    }

    /// The default value, or else the first sample's.
    public var staticValue: [Float] { value ?? samples.first?.value ?? [] }

    static func rotation(axis: Character, angle: Float) -> Matrix4x4 {
        let vector: SIMD3<Float> = axis == "X" ? SIMD3(1, 0, 0) : axis == "Y" ? SIMD3(0, 1, 0) : SIMD3(0, 0, 1)
        return Matrix4x4(rotation: Quaternion(angle: angle * (.pi / 180), around: vector))
    }
}

import SceneCore
import SceneFormats

/// A `PointInstancer`'s instances, as `UsdGeomPointInstancer::ComputeInstanceTransformsAtTime` computes them:
/// each visible instance's prototype (an index into `prototypes`) and its transform, scale then orientation then
/// position. The prototype's own transform comes after (inside) it. Velocities and accelerations aren't applied;
/// values are taken at the time code, interpolating between samples.
enum USDPointInstancer {
    struct Instance {
        /// The instance's index in `protoIndices`.
        var index: Int
        var prototype: Int
        var matrix: Matrix4x4
    }

    /// The prototypes' prim paths, in order.
    static func prototypes(_ prim: USDPrim) -> [String] {
        switch prim[property: "prototypes"]?.value {
        case .path(let path)?: return [path]
        case .array(let items)?: return items.compactMap { if case .path(let path) = $0 { return path }; return nil }
        default: return []
        }
    }

    static func instances(_ prim: USDPrim, at time: Double) throws(SceneFormatError) -> [Instance] {
        func values(_ name: String, _ types: [String]) throws(SceneFormatError) -> [USDValue]? {
            guard let property = prim[property: name], property.value != .blocked || !property.timeSamples.isEmpty else { return nil }
            guard property.kind == .attribute, let type = property.typeName,
                  types.contains(type) || types.contains(where: { USDRead.roleless($0) == USDRead.roleless(type) }) else {
                throw USDRead.invalid("Invalid USD type for \(prim.path).\(name)")
            }
            guard let value = USDComposer.value(of: property, at: time), value != .blocked else { return nil }
            return try USDRead.array(value)
        }
        let indices = try (values("protoIndices", ["int[]"]) ?? []).map { (value) throws(SceneFormatError) in
            Int(try USDRead.scalar(value))
        }
        let count = indices.count
        let positions = try values("positions", ["point3f[]"])
        let scales = try values("scales", ["float3[]"])
        var orientations = try values("orientationsf", ["quatf[]"])
        if orientations == nil { orientations = try values("orientations", ["quath[]"]) }
        for list in [positions, scales, orientations] where list != nil && list!.count != count {
            throw USDRead.invalid("USD point instancer arrays differ in length at \(prim.path)")
        }
        let prototypeCount = prototypes(prim).count
        guard indices.allSatisfy({ (0..<prototypeCount).contains($0) }) else {
            throw USDRead.invalid("USD point instancer prototype index out of range at \(prim.path)")
        }
        // Invisible instances are named by `ids` when authored, else by index.
        var hidden = Set<Int>()
        if let invisible = try values("invisibleIds", ["int64[]", "int[]"]) {
            let ids = try values("ids", ["int64[]", "int[]"])?.map { (value) throws(SceneFormatError) in Int(try USDRead.scalar(value)) }
            for value in invisible {
                let id = Int(try USDRead.scalar(value))
                if let ids { for (index, candidate) in ids.enumerated() where candidate == id { hidden.insert(index) } }
                else { hidden.insert(id) }
            }
        }
        var result: [Instance] = []
        for (index, prototype) in indices.enumerated() where !hidden.contains(index) {
            var matrix = Matrix4x4.identity
            if let positions {
                let p = try USDRead.tuple(positions[index], count: 3)
                matrix = Matrix4x4(translation: SIMD3(p[0], p[1], p[2]))
            }
            if let orientations {
                // Quaternions are written real part first. OpenUSD makes the matrix from them as they are, without
                // normalizing, so half-precision ones scale a little as they rotate.
                let q = try USDRead.tuple(orientations[index], count: 4)
                let (w, x, y, z) = (q[0], q[1], q[2], q[3])
                matrix *= Matrix4x4(
                    SIMD4(1 - 2 * (y * y + z * z), 2 * (x * y + z * w), 2 * (x * z - y * w), 0),
                    SIMD4(2 * (x * y - z * w), 1 - 2 * (x * x + z * z), 2 * (y * z + x * w), 0),
                    SIMD4(2 * (x * z + y * w), 2 * (y * z - x * w), 1 - 2 * (x * x + y * y), 0),
                    SIMD4(0, 0, 0, 1))
            }
            if let scales {
                let s = try USDRead.tuple(scales[index], count: 3)
                matrix *= Matrix4x4(scale: SIMD3(s[0], s[1], s[2]))
            }
            result.append(Instance(index: index, prototype: prototype, matrix: matrix))
        }
        return result
    }
}

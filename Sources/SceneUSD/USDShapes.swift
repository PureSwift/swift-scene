import SceneCore
import SceneFormats

/// UsdGeom's implicit surfaces as meshes: `Cube`, `Sphere`, `Cylinder`, `Cylinder_1`, `Cone`, `Capsule` (and
/// `Capsule_1` with equal radii) and `Plane`, with the schemas' fallback sizes and axis. Each becomes a `Mesh` prim
/// at the same path, keeping the prim's other properties (display colors, bindings), with flat normals on flat
/// faces and smooth ones around curved sides, so the mesh path reads it like any other. Curved surfaces have 32
/// segments around and points on each axis, so their bounds are the analytic ones.
enum USDShapes {
    static let types: Set<String> = ["Cube", "Sphere", "Cylinder", "Cylinder_1", "Cone", "Capsule", "Capsule_1", "Plane"]

    private static let slices = 32
    private static let stacks = 16

    /// The shape's attributes this reads, which the mesh leaves out.
    private static let shapeAttributes: Set<String> = ["size", "radius", "height", "width", "length", "axis",
                                                       "radiusTop", "radiusBottom", "extent"]

    private struct Builder {
        var points: [SIMD3<Float>] = []
        var counts: [Int] = []
        var indices: [Int] = []
        var normals: [SIMD3<Float>] = []

        mutating func point(_ p: SIMD3<Float>) -> Int {
            points.append(p)
            return points.count - 1
        }

        /// A face, wound counterclockwise seen from where `outward` points, with each corner's normal.
        mutating func face(_ corners: [Int], normals cornerNormals: [SIMD3<Float>], outward: SIMD3<Float>) {
            var corners = corners, cornerNormals = cornerNormals
            let polygon = corners.map { points[$0] }
            if dot(USDMesh.areaNormal(polygon), outward) < 0 {
                corners.reverse()
                cornerNormals.reverse()
            }
            counts.append(corners.count)
            indices += corners
            normals += cornerNormals
        }

        mutating func flat(_ corners: [Int], normal: SIMD3<Float>) {
            face(corners, normals: Array(repeating: normal, count: corners.count), outward: normal)
        }
    }

    private static func dot(_ a: SIMD3<Float>, _ b: SIMD3<Float>) -> Float { (a * b).sum() }

    /// The implicit surface as a mesh prim, or nil when `prim` isn't one.
    static func mesh(_ prim: USDPrim) throws(SceneFormatError) -> USDPrim? {
        guard let type = prim.typeName, types.contains(type) else { return nil }
        func number(_ name: String, _ fallback: Float) throws(SceneFormatError) -> Float {
            guard let value = try USDRead.attribute(prim, name, types: ["double", "float"]) else { return fallback }
            let result = try USDRead.scalar(value)
            guard result >= 0 else { throw USDRead.invalid("Negative USD \(type) \(name) at \(prim.path)") }
            return result
        }
        let axis = try USDRead.attribute(prim, "axis", types: ["token"]).map(USDRead.string) ?? "Z"
        guard ["X", "Y", "Z"].contains(axis) else { throw USDRead.invalid("Invalid USD axis \(axis) at \(prim.path)") }
        var shape = Builder()
        switch type {
        case "Cube":
            let half = try number("size", 2) / 2
            for corner in 0..<8 {
                _ = shape.point(SIMD3(corner & 1 == 0 ? -half : half, corner & 2 == 0 ? -half : half, corner & 4 == 0 ? -half : half))
            }
            for (normal, corners) in [(SIMD3<Float>(-1, 0, 0), [0, 2, 6, 4]), (SIMD3(1, 0, 0), [1, 3, 7, 5]),
                                      (SIMD3(0, -1, 0), [0, 1, 5, 4]), (SIMD3(0, 1, 0), [2, 3, 7, 6]),
                                      (SIMD3(0, 0, -1), [0, 1, 3, 2]), (SIMD3(0, 0, 1), [4, 5, 7, 6])] {
                shape.flat(corners, normal: normal)
            }
        case "Sphere":
            let radius = try number("radius", 1)
            sphereCap(&shape, radius: radius, center: 0, from: 0, to: .pi)
        case "Capsule", "Capsule_1":
            let height = try number("height", 1)
            let top = type == "Capsule" ? try number("radius", 0.5) : try number("radiusTop", 0.5)
            let bottom = type == "Capsule" ? top : try number("radiusBottom", 0.5)
            guard top == bottom else { throw .unsupported("USD Capsule_1 with unequal radii") }
            // Two hemispheres joined by a cylinder: rings from the top pole to the bottom one.
            var rings: [(z: Float, radius: Float)] = []
            let half = stacks / 2
            for i in 0...half { let angle = Float(i) / Float(half) * .pi / 2; rings.append((height / 2 + top * Elementary.cos(angle), top * Elementary.sin(angle))) }
            for i in 0...half { let angle = .pi / 2 + Float(i) / Float(half) * .pi / 2; rings.append((-height / 2 + top * Elementary.cos(angle), top * Elementary.sin(angle))) }
            lathe(&shape, rings: rings) { z, ring in
                // Normals point away from the hemisphere's center, or straight out along the cylinder.
                let center: Float = z > height / 2 ? height / 2 : (z < -height / 2 ? -height / 2 : z)
                return SIMD3(ring.x, ring.y, z - center)
            }
        case "Cylinder", "Cylinder_1", "Cone":
            let height = try number("height", 2)
            let top: Float, bottom: Float
            switch type {
            case "Cylinder": top = try number("radius", 1); bottom = top
            case "Cone": top = 0; bottom = try number("radius", 1)
            default: top = try number("radiusTop", 1); bottom = try number("radiusBottom", 1)
            }
            // The side's normals lean by the slope between the two radii.
            let slope = height > 0 ? (bottom - top) / height : 0
            let side = lathe(&shape, rings: [(height / 2, top), (-height / 2, bottom)]) { _, ring in
                let length = (ring * ring).sum().squareRoot()
                return length > 0 ? SIMD3(ring.x / length, ring.y / length, slope) : SIMD3(0, 0, 1)
            }
            for (ring, z, radius) in [(side.first!, height / 2, top), (side.last!, -height / 2, bottom)] where radius > 0 {
                shape.flat(ring, normal: SIMD3(0, 0, z > 0 ? 1 : -1))
            }
        default: // Plane
            let width = try number("width", 2) / 2, length = try number("length", 2) / 2
            // The plane is perpendicular to its axis, its width along X (Z when the axis is X), as OpenUSD lays it.
            let corners: [SIMD3<Float>]
            switch axis {
            case "X": corners = [SIMD3(0, -length, -width), SIMD3(0, -length, width), SIMD3(0, length, width), SIMD3(0, length, -width)]
            case "Y": corners = [SIMD3(-width, 0, -length), SIMD3(width, 0, -length), SIMD3(width, 0, length), SIMD3(-width, 0, length)]
            default: corners = [SIMD3(-width, -length, 0), SIMD3(width, -length, 0), SIMD3(width, length, 0), SIMD3(-width, length, 0)]
            }
            let normal = SIMD3<Float>(axis == "X" ? 1 : 0, axis == "Y" ? 1 : 0, axis == "Z" ? 1 : 0)
            shape.flat(corners.map { shape.point($0) }, normal: normal)
        }
        if type != "Plane", type != "Cube", type != "Sphere", axis != "Z" {
            // A cyclic permutation of the coordinates turns Z into the axis.
            func turn(_ v: SIMD3<Float>) -> SIMD3<Float> { axis == "X" ? SIMD3(v.z, v.x, v.y) : SIMD3(v.y, v.z, v.x) }
            shape.points = shape.points.map(turn)
            shape.normals = shape.normals.map(turn)
        }
        func vectors(_ values: [SIMD3<Float>]) -> USDValue {
            .array(values.map { .tuple([.number(String($0.x)), .number(String($0.y)), .number(String($0.z))]) })
        }
        var properties = prim.properties.filter { !shapeAttributes.contains($0.name) && $0.name != "normals" }
        properties += [
            USDProperty(name: "points", kind: .attribute, typeName: "point3f[]", value: vectors(shape.points)),
            USDProperty(name: "faceVertexCounts", kind: .attribute, typeName: "int[]", value: .array(shape.counts.map { .number(String($0)) })),
            USDProperty(name: "faceVertexIndices", kind: .attribute, typeName: "int[]", value: .array(shape.indices.map { .number(String($0)) })),
            USDProperty(name: "normals", kind: .attribute, typeName: "normal3f[]", value: vectors(shape.normals.map {
                let length = ($0 * $0).sum().squareRoot()
                return length > 0 ? $0 / length : $0
            }), metadata: ["interpolation": .string("faceVarying")]),
            USDProperty(name: "subdivisionScheme", kind: .attribute, typeName: "token", variability: .uniform, value: .string("none")),
        ]
        if type == "Plane", prim[property: "doubleSided"] == nil {
            properties.append(USDProperty(name: "doubleSided", kind: .attribute, typeName: "bool", variability: .uniform, value: .boolean(true)))
        }
        return USDPrim(name: prim.name, path: prim.path, typeName: "Mesh", metadata: prim.metadata, properties: properties,
                       children: prim.children, specifier: prim.specifier)
    }

    /// A sphere's rings from polar angle `from` to `to`, around a center at `center` on Z.
    private static func sphereCap(_ shape: inout Builder, radius: Float, center: Float, from: Float, to: Float) {
        var rings: [(z: Float, radius: Float)] = []
        for i in 0...stacks {
            let angle = from + (to - from) * Float(i) / Float(stacks)
            rings.append((center + radius * Elementary.cos(angle), radius * Elementary.sin(angle)))
        }
        lathe(&shape, rings: rings) { z, ring in SIMD3(ring.x, ring.y, z - center) }
    }

    /// A surface of revolution around Z through `rings` (top first), each ring's normals from `normal`. Rings of
    /// zero radius are single points. Returns each ring's point indices.
    @discardableResult
    private static func lathe(_ shape: inout Builder, rings: [(z: Float, radius: Float)],
                              normal: (Float, SIMD2<Float>) -> SIMD3<Float>) -> [[Int]] {
        var indices: [[Int]] = []
        var directions: [SIMD2<Float>] = []
        for j in 0..<slices {
            let angle = Float(j) / Float(slices) * 2 * .pi
            // Exact on the axes, so the bounds are.
            let snapped = j % (slices / 4) == 0
            directions.append(snapped ? [SIMD2<Float>(1, 0), SIMD2(0, 1), SIMD2(-1, 0), SIMD2(0, -1)][j / (slices / 4)] : SIMD2(Elementary.cos(angle), Elementary.sin(angle)))
        }
        // Sines and cosines of multiples of a right angle are exact, as the bounds need.
        func snap(_ value: Float, _ scale: Float) -> Float { abs(value) < scale * 1e-6 ? 0 : value }
        let scale = rings.map { max(abs($0.z), $0.radius) }.max() ?? 1
        let rings = rings.map { (z: snap($0.z, scale), radius: snap($0.radius, scale)) }
        for ring in rings {
            if ring.radius == 0 { indices.append([shape.point(SIMD3(0, 0, ring.z))]); continue }
            indices.append(directions.map { shape.point(SIMD3($0.x * ring.radius, $0.y * ring.radius, ring.z)) })
        }
        for (k, pair) in zip(rings.indices, zip(rings, rings.dropFirst())) {
            let (upper, lower) = pair
            let a = indices[k], b = indices[k + 1]
            for j in 0..<slices {
                let next = (j + 1) % slices
                let d0 = directions[j], d1 = directions[next]
                func n(_ ring: (z: Float, radius: Float), _ d: SIMD2<Float>) -> SIMD3<Float> { normal(ring.z, d * max(ring.radius, 1e-6)) }
                let outward = SIMD3((d0.x + d1.x) / 2, (d0.y + d1.y) / 2, 0)
                var corners: [Int] = [], normals: [SIMD3<Float>] = []
                if a.count == 1 { corners.append(a[0]); normals.append(n(upper, (d0 + d1) / 2)) }
                else { corners += [a[j], a[next]]; normals += [n(upper, d0), n(upper, d1)] }
                if b.count == 1 { corners.append(b[0]); normals.append(n(lower, (d0 + d1) / 2)) }
                else { corners += [b[next], b[j]]; normals += [n(lower, d1), n(lower, d0)] }
                // Outward is away from the axis, or along it at a pole.
                let hint = normals.reduce(SIMD3<Float>.zero, +)
                shape.face(corners, normals: normals, outward: (hint * hint).sum() > 0 ? hint : outward)
            }
        }
        return indices
    }
}

import SceneCore

public extension MeshResource {

    /// A box whose corners seen from the front are rounded by one radius, and whose front and back edges by another, no
    /// more than the first. Both round as RealityKit's do: a continuous curve that starts about one and a half times the
    /// radius from the corner.
    static func generateBox(size: SIMD3<Float>, majorCornerRadius: Float = 0.2, minorCornerRadius: Float = 0.05) -> MeshResource {
        let half = size / 2
        let major = min(max(majorCornerRadius, 0), min(half.x, half.y) / ContinuousCorner.reach)
        let minor = min(max(minorCornerRadius, 0), major, half.z / ContinuousCorner.reach)

        // The outline seen from the front, anticlockwise, and which way each of its points faces.
        var outline: [(point: SIMD2<Float>, normal: SIMD2<Float>)] = []
        let corner = ContinuousCorner.points(radius: major)
        for (sx, sy, isTurned) in [(1, -1, true), (1, 1, false), (-1, 1, true), (-1, -1, false)] as [(Float, Float, Bool)] {
            // A corner's curve runs from its horizontal side to its vertical one.
            for (inset, normal) in isTurned ? corner : corner.reversed() {
                outline.append((SIMD2(sx * (half.x - inset.x), sy * (half.y - inset.y)), SIMD2(sx * normal.x, sy * normal.y)))
            }
        }
        // From the front to the back: how far in from the outline, how far along z, and which way it faces.
        let edge = ContinuousCorner.points(radius: minor)
        let profile = edge.map { (inset: $0.inset.x, z: half.z - $0.inset.y, normal: $0.normal) }
            + edge.reversed().map { (inset: $0.inset.x, z: $0.inset.y - half.z, normal: SIMD2($0.normal.x, -$0.normal.y)) }

        var positions: [SIMD3<Float>] = [], normals: [SIMD3<Float>] = [], coordinates: [SIMD2<Float>] = []
        var indices: [UInt32] = []
        func coordinate(_ p: SIMD2<Float>) -> SIMD2<Float> { SIMD2(p.x / max(size.x, 1e-9) + 0.5, p.y / max(size.y, 1e-9) + 0.5) }

        // The front and back: fans about their middles.
        for side in [1, -1] as [Float] {
            let middle = UInt32(positions.count), count = UInt32(outline.count), inset = edge[0].inset.x
            positions.append(SIMD3(0, 0, side * half.z))
            normals.append(SIMD3(0, 0, side))
            coordinates.append(SIMD2(0.5, 0.5))
            for (point, normal) in outline {
                let p = point - normal * inset
                positions.append(SIMD3(p.x, p.y, side * half.z))
                normals.append(SIMD3(0, 0, side))
                coordinates.append(coordinate(p))
            }
            for i in 0..<count {
                let a = middle + 1 + i, b = middle + 1 + (i + 1) % count
                indices += side > 0 ? [middle, a, b] : [middle, b, a]
            }
        }
        // The edges and sides, the outline's last point again at the end for the texture to meet itself.
        let ring = UInt32(outline.count + 1), base = UInt32(positions.count)
        for (inset, z, along) in profile {
            for i in 0...outline.count {
                let (point, normal) = outline[i % outline.count]
                let p = point - normal * inset
                positions.append(SIMD3(p.x, p.y, z))
                normals.append(SIMD3(normal.x * along.x, normal.y * along.x, along.y).normalizedOrZero)
                coordinates.append(SIMD2(Float(i) / Float(outline.count), z / max(size.z, 1e-9) + 0.5))
            }
        }
        for row in 0..<UInt32(profile.count - 1) {
            for i in 0..<ring - 1 {
                let a = base + row * ring + i, b = a + 1, c = a + ring, d = c + 1
                indices += [a, c, d, a, d, b]
            }
        }
        var part = Part(id: "MeshPart", materialIndex: 0)
        part.positions = MeshBuffer(positions)
        part.normals = MeshBuffer(normals)
        part.textureCoordinates = MeshBuffer(coordinates)
        part.triangleIndices = MeshBuffer(indices)
        var contents = Contents()
        contents.models = [Model(id: "MeshModel", parts: [part])]
        contents.instances = [Instance(id: "MeshModel-0", model: "MeshModel")]
        return try! MeshResource(from: contents)
    }
}

/// A corner that rounds with no sudden change of curvature, as Apple's platforms draw rounded rectangles.
enum ContinuousCorner {

    /// How far from the corner the curve starts, in radii.
    static let reach: Float = 1.528665

    /// Points along it from the side along x to the side along y, as how far in from the corner's two sides each is, and
    /// which way it faces. Without a radius, the corner's one point facing each of its two ways.
    static func points(radius: Float, steps: Int = 6) -> [(inset: SIMD2<Float>, normal: SIMD2<Float>)] {
        guard radius > 0 else { return [(.zero, SIMD2(0, 1)), (.zero, SIMD2(1, 0))] }
        let curves: [[SIMD2<Float>]] = [
            [SIMD2(reach, 0), SIMD2(1.088493, 0), SIMD2(0.868407, 0), SIMD2(0.631494, 0.074911)],
            [SIMD2(0.631494, 0.074911), SIMD2(0.372824, 0.169060), SIMD2(0.169060, 0.372824), SIMD2(0.074911, 0.631494)],
            [SIMD2(0.074911, 0.631494), SIMD2(0, 0.868407), SIMD2(0, 1.088493), SIMD2(0, reach)],
        ]
        var points: [(inset: SIMD2<Float>, normal: SIMD2<Float>)] = []
        for (number, c) in curves.enumerated() {
            for step in (number == 0 ? 0 : 1)...steps {
                let t = Float(step) / Float(steps), s = 1 - t
                let place = c[0] * (s * s * s) + c[1] * (3 * s * s * t) + c[2] * (3 * s * t * t) + c[3] * (t * t * t)
                let way = (c[1] - c[0]) * (s * s) + (c[2] - c[1]) * (2 * s * t) + (c[3] - c[2]) * (t * t)
                let length = (way * way).sum().squareRoot()
                points.append((place * radius, SIMD2(way.y, -way.x) / length))
            }
        }
        return points
    }
}

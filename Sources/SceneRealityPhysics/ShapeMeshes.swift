import SceneCore
@_spi(SceneRealityEngine) import SceneReality

public extension MeshResource {

    /// A mesh of a shape, to draw it.
    convenience init(shape resource: ShapeResource) async {
        self.init(mesh: Self.mesh(of: resource))
    }

    /// A mesh of a shape, made before it returns.
    convenience init(shape resource: ShapeResource) {
        self.init(mesh: Self.mesh(of: resource))
    }

    private static func mesh(of resource: ShapeResource) -> SceneCore.MeshBuffer {
        var contents = Contents(), models: [Model] = []
        for (index, part) in resource.parts.enumerated() {
            let id = "Shape \(index)"
            for var model in part.mesh.contents.models {
                model.id = id
                models.append(model)
            }
            contents.instances.insert(Instance(id: id, model: id, at: Transform(rotation: part.rotation, translation: part.translation).matrix))
        }
        contents.models = MeshModelCollection(models)
        return (try? MeshResource(from: contents).mesh) ?? .init(positions: [], indices: [])
    }
}

private extension SceneCore.MeshBuffer {

    /// Triangles, each flat.
    init(positions: [SIMD3<Float>], indices: [Int]) {
        var corners: [SIMD3<Float>] = [], normals: [SIMD3<Float>] = []
        for start in stride(from: 0, to: indices.count - indices.count % 3, by: 3) {
            let (a, b, c) = (positions[indices[start]], positions[indices[start + 1]], positions[indices[start + 2]])
            let normal = (b - a).cross(c - a)
            corners += [a, b, c]
            normals += Array(repeating: normal.length > 0 ? normal.normalized : SIMD3(0, 1, 0), count: 3)
        }
        self.init(vertexCount: corners.count, streams: [VertexStream(semantic: .position, vectors: corners), VertexStream(semantic: .normal, vectors: normals)],
                  indices: IndexBuffer(Array(corners.indices)), submeshes: corners.isEmpty ? [] : [Submesh(range: 0..<corners.count, materialIndex: 0)])
    }
}

private extension ShapeResource.Part {

    var mesh: MeshResource {
        switch geometry {
        case .box(let halfExtents): return .generateBox(size: halfExtents * 2)
        case .sphere(let radius): return .generateSphere(radius: radius)
        case .capsule(let height, let radius):
            return .generateCapsule(height: height, radius: radius)
        case .staticMesh(let positions, let indices):
            return MeshResource(mesh: .init(positions: positions, indices: indices.map(Int.init)))
        case .convex(let points):
            return MeshResource(mesh: .init(positions: points, indices: Self.hull(of: points)))
        }
    }

    /// The triangles of points' convex hull, found by turning about each edge to the next face.
    static func hull(of points: [SIMD3<Float>]) -> [Int] {
        let box = BoundingBox(points: points), tolerance = max(box.extents.max(), 1e-9) * 1e-5
        var seen: Set<SIMD2<Int>> = [], waiting: [SIMD2<Int>] = [], triangles: [Int] = []

        /// The face through an edge with nothing beyond it, from a point to start with.
        func face(_ a: Int, _ b: Int) -> Int? {
            var best: Int?
            for c in points.indices where c != a && c != b {
                guard (points[b] - points[a]).cross(points[c] - points[a]).length > tolerance * tolerance else { continue }
                guard let known = best else { best = c; continue }
                let normal = (points[b] - points[a]).cross(points[known] - points[a]).normalized
                if normal.dot(points[c] - points[a]) > tolerance { best = c }
            }
            return best
        }
        /// Adds the whole of a face, which may have more than three corners.
        func add(_ a: Int, _ b: Int, _ c: Int) {
            let normal = (points[b] - points[a]).cross(points[c] - points[a]).normalized
            let flat = points.indices.filter { abs(normal.dot(points[$0] - points[a])) <= tolerance }
            let right = (points[b] - points[a]).normalized, up = normal.cross(right)
            let placed = flat.map { (index: $0, at: SIMD2(right.dot(points[$0] - points[a]), up.dot(points[$0] - points[a]))) }
                .sorted { ($0.at.x, $0.at.y) < ($1.at.x, $1.at.y) }
            func chain(_ some: [(index: Int, at: SIMD2<Float>)]) -> [(index: Int, at: SIMD2<Float>)] {
                var kept: [(index: Int, at: SIMD2<Float>)] = []
                for p in some {
                    while kept.count > 1 {
                        let u = kept[kept.count - 1].at - kept[kept.count - 2].at, v = p.at - kept[kept.count - 2].at
                        if u.x * v.y - u.y * v.x > tolerance * tolerance { break }
                        kept.removeLast()
                    }
                    kept.append(p)
                }
                return Array(kept.dropLast())
            }
            let corners = (chain(placed) + chain(placed.reversed())).map(\.index)
            guard corners.count > 2 else { return }
            for i in corners.indices {
                let edge = SIMD2(corners[i], corners[(i + 1) % corners.count])
                guard seen.insert(edge).inserted else { return }
                waiting.append(SIMD2(edge.y, edge.x))
            }
            for i in 1..<corners.count - 1 { triangles += [corners[0], corners[i], corners[i + 1]] }
        }

        // An edge on the hull: from the lowest point along x, turning about z.
        guard points.count > 3, let a = points.indices.min(by: { (points[$0].x, points[$0].y, points[$0].z) < (points[$1].x, points[$1].y, points[$1].z) }),
              let b = points.indices.filter({ hypotenuse(points[$0] - points[a]) > tolerance }).min(by: {
                  slope(points[$0] - points[a]) < slope(points[$1] - points[a])
              }), let c = face(a, b) else { return [] }
        add(a, b, c)
        while let edge = waiting.popLast() {
            guard !seen.contains(edge), let c = face(edge.x, edge.y) else { continue }
            add(edge.x, edge.y, c)
        }
        return triangles
    }

    /// How far a point is from another but for z, unless that's all there is.
    static func hypotenuse(_ v: SIMD3<Float>) -> Float { (v.x * v.x + v.y * v.y).squareRoot() }
    static func slope(_ v: SIMD3<Float>) -> Float { v.y / max(hypotenuse(v), 1e-12) }
}

/// An invisible shape that tells when others enter and leave it, as RealityKit's `TriggerVolume`.
@MainActor
open class TriggerVolume: Entity, HasCollision {

    public required init() {
        super.init()
    }

    public convenience init(shape: ShapeResource, filter: CollisionFilter = .sensor) {
        self.init(shapes: [shape], filter: filter)
    }

    public init(shapes: [ShapeResource], filter: CollisionFilter = .sensor) {
        super.init()
        components.set(CollisionComponent(shapes: shapes, mode: .trigger, filter: filter))
    }
}

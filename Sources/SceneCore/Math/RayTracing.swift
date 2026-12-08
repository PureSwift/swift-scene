/// Where a ray meets a triangle: its distance along the ray, the triangle, and the barycentric coordinates of the
/// point (the weights of the triangle's second and third corners).
public struct RayHit: Hashable, Sendable {
    public var distance: Float
    public var triangle: Int
    public var barycentric: SIMD2<Float>

    @inlinable
    public init(distance: Float, triangle: Int, barycentric: SIMD2<Float>) {
        self.distance = distance
        self.triangle = triangle
        self.barycentric = barycentric
    }
}

/// A triangle's corners.
public struct Triangle: Hashable, Sendable {
    public var a: SIMD3<Float>
    public var b: SIMD3<Float>
    public var c: SIMD3<Float>

    @inlinable
    public init(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ c: SIMD3<Float>) {
        self.a = a
        self.b = b
        self.c = c
    }

    /// The unnormalized face normal, by the right-hand rule (counterclockwise corners face the viewer).
    @inlinable
    public var crossProduct: SIMD3<Float> {
        let u = b - a, v = c - a
        return SIMD3(u.y * v.z - u.z * v.y, u.z * v.x - u.x * v.z, u.x * v.y - u.y * v.x)
    }

    public var area: Float {
        let n = crossProduct
        return (n * n).sum().squareRoot() / 2
    }

    public var centroid: SIMD3<Float> { (a + b + c) / 3 }

    public var boundingBox: BoundingBox {
        BoundingBox(min: pointwiseMin(a, pointwiseMin(b, c)), max: pointwiseMax(a, pointwiseMax(b, c)))
    }

    /// The point at barycentric coordinates `(u, v)`.
    public func point(at barycentric: SIMD2<Float>) -> SIMD3<Float> {
        a * (1 - barycentric.x - barycentric.y) + b * barycentric.x + c * barycentric.y
    }

    /// Where `ray` meets the triangle between `minimum` and `maximum` along it (Möller–Trumbore): from either side,
    /// or with `frontOnly`, only where the ray meets its front, the side its corners run counterclockwise on.
    @inlinable
    public func intersect(_ ray: Ray, minimum: Float = 0, maximum: Float = .infinity,
                          frontOnly: Bool = false) -> (distance: Float, barycentric: SIMD2<Float>)? {
        let edge1 = b - a, edge2 = c - a
        let d = ray.direction
        let p = SIMD3(d.y * edge2.z - d.z * edge2.y, d.z * edge2.x - d.x * edge2.z, d.x * edge2.y - d.y * edge2.x)
        let determinant = (edge1 * p).sum()
        // The determinant is minus the ray's direction dotted with the face normal: positive from the front.
        if frontOnly ? determinant < 1e-12 : abs(determinant) < 1e-12 { return nil }
        let inverse = 1 / determinant
        let s = ray.origin - a
        let u = (s * p).sum() * inverse
        if u < 0 || u > 1 { return nil }
        let q = SIMD3(s.y * edge1.z - s.z * edge1.y, s.z * edge1.x - s.x * edge1.z, s.x * edge1.y - s.y * edge1.x)
        let v = (d * q).sum() * inverse
        if v < 0 || u + v > 1 { return nil }
        let t = (edge2 * q).sum() * inverse
        guard t >= minimum, t <= maximum else { return nil }
        return (t, SIMD2(u, v))
    }
}

extension BoundingBox {
    /// The distance along `ray` at which it enters the box, if it does between `minimum` and `maximum` (the slab
    /// method). `inverseDirection` is the reciprocal of the ray's direction, which callers compute once per ray.
    @inlinable
    public func entryDistance(_ ray: Ray, inverseDirection: SIMD3<Float>, minimum: Float, maximum: Float) -> Float? {
        let t0 = (min - ray.origin) * inverseDirection
        let t1 = (max - ray.origin) * inverseDirection
        let near = pointwiseMin(t0, t1), far = pointwiseMax(t0, t1)
        let entry = Swift.max(minimum, Swift.max(near.x, Swift.max(near.y, near.z)))
        let exit = Swift.min(maximum, Swift.min(far.x, Swift.min(far.y, far.z)))
        return entry <= exit ? entry : nil
    }
}

/// A bounding volume hierarchy over triangles, for finding where rays meet them.
///
/// Built once, by splitting each node's triangles at the median of their centroids along the node's longest axis,
/// down to leaves of a few triangles. Queries don't allocate, and a built hierarchy is safe to share across threads.
public struct TriangleBVH: Sendable {
    public let triangles: [Triangle]

    struct Node: Sendable {
        var bounds: BoundingBox
        /// For a leaf, the first entry in `order`; for an interior node, the index of its second child (its first
        /// child follows it).
        var start: Int32
        /// The leaf's triangle count, or 0 for an interior node.
        var count: Int32
    }

    private var nodes: [Node] = []
    /// Triangle indices, grouped by leaf.
    private var order: [Int32]

    public static let leafSize = 4

    public init(triangles: [Triangle]) {
        self.triangles = triangles
        order = (0..<triangles.count).map(Int32.init)
        guard !triangles.isEmpty else { return }
        let boxes = triangles.map { $0.boundingBox }
        let centroids = triangles.map { $0.centroid }
        nodes.reserveCapacity(2 * triangles.count / Self.leafSize + 1)
        build(range: 0..<triangles.count, boxes: boxes, centroids: centroids)
    }

    public var isEmpty: Bool { triangles.isEmpty }

    public var boundingBox: BoundingBox { nodes.first?.bounds ?? .empty }

    @discardableResult
    private mutating func build(range: Range<Int>, boxes: [BoundingBox], centroids: [SIMD3<Float>]) -> Int {
        var bounds = BoundingBox.empty
        var centroidBounds = BoundingBox.empty
        for i in range {
            bounds = bounds.union(boxes[Int(order[i])])
            centroidBounds.formUnion(centroids[Int(order[i])])
        }
        let index = nodes.count
        nodes.append(Node(bounds: bounds, start: Int32(range.lowerBound), count: Int32(range.count)))
        let extents = centroidBounds.extents
        guard range.count > Self.leafSize, extents.max() > 0 else { return index }
        let axis = extents.x >= extents.y && extents.x >= extents.z ? 0 : extents.y >= extents.z ? 1 : 2
        let middle = range.lowerBound + range.count / 2
        // Order by centroid along the axis, ties by index, so the hierarchy is the same on every run.
        order[range].sort { lhs, rhs in
            let l = centroids[Int(lhs)][axis], r = centroids[Int(rhs)][axis]
            return l != r ? l < r : lhs < rhs
        }
        build(range: range.lowerBound..<middle, boxes: boxes, centroids: centroids)
        let second = build(range: middle..<range.upperBound, boxes: boxes, centroids: centroids)
        nodes[index].start = Int32(second)
        nodes[index].count = 0
        return index
    }

    /// The nearest triangle `ray` meets between `minimum` and `maximum` along it, if any; with `frontOnly`, the
    /// nearest whose front it meets.
    public func closestHit(_ ray: Ray, minimum: Float = 0, maximum: Float = .infinity, frontOnly: Bool = false) -> RayHit? {
        var best: RayHit?
        traverse(ray, minimum: minimum, maximum: maximum) { triangle, limit in
            guard let hit = triangles[triangle].intersect(ray, minimum: minimum, maximum: limit, frontOnly: frontOnly) else { return limit }
            best = RayHit(distance: hit.distance, triangle: triangle, barycentric: hit.barycentric)
            return hit.distance
        }
        return best
    }

    /// Whether `ray` meets any triangle between `minimum` and `maximum` along it; with `frontOnly`, any triangle's
    /// front.
    public func anyHit(_ ray: Ray, minimum: Float = 0, maximum: Float = .infinity, frontOnly: Bool = false) -> Bool {
        var found = false
        traverse(ray, minimum: minimum, maximum: maximum) { triangle, limit in
            guard triangles[triangle].intersect(ray, minimum: minimum, maximum: limit, frontOnly: frontOnly) != nil else { return limit }
            found = true
            return -.infinity
        }
        return found
    }

    /// Visits the triangles of each leaf the ray reaches, nearest node first. `visit` returns the new farthest
    /// distance worth searching; returning less than `minimum` stops the search.
    private func traverse(_ ray: Ray, minimum: Float, maximum: Float, _ visit: (Int, Float) -> Float) {
        guard !nodes.isEmpty else { return }
        let inverse = SIMD3<Float>(1, 1, 1) / ray.direction
        var limit = maximum
        var stack: (Int32, Int32, Int32, Int32, Int32, Int32, Int32, Int32, Int32, Int32, Int32, Int32, Int32, Int32, Int32, Int32,
                    Int32, Int32, Int32, Int32, Int32, Int32, Int32, Int32, Int32, Int32, Int32, Int32, Int32, Int32, Int32, Int32,
                    Int32, Int32, Int32, Int32, Int32, Int32, Int32, Int32, Int32, Int32, Int32, Int32, Int32, Int32, Int32, Int32,
                    Int32, Int32, Int32, Int32, Int32, Int32, Int32, Int32, Int32, Int32, Int32, Int32, Int32, Int32, Int32, Int32)
            = (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
               0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0)
        var depth = 1
        withUnsafeMutableBytes(of: &stack) { raw in
            let stack = raw.bindMemory(to: Int32.self)
            stack[0] = 0
            while depth > 0 {
                depth -= 1
                let node = nodes[Int(stack[depth])]
                guard node.bounds.entryDistance(ray, inverseDirection: inverse, minimum: minimum, maximum: limit) != nil else { continue }
                if node.count > 0 {
                    for i in Int(node.start)..<Int(node.start + node.count) {
                        limit = visit(Int(order[i]), limit)
                        if limit < minimum { return }
                    }
                    continue
                }
                let first = Int(stack[depth]) + 1, second = Int(node.start)
                let firstEntry = nodes[first].bounds.entryDistance(ray, inverseDirection: inverse, minimum: minimum, maximum: limit)
                let secondEntry = nodes[second].bounds.entryDistance(ray, inverseDirection: inverse, minimum: minimum, maximum: limit)
                // Push the farther child first, so the nearer is searched first.
                switch (firstEntry, secondEntry) {
                case let (a?, b?):
                    precondition(depth + 2 <= stack.count, "BVH deeper than its traversal stack")
                    if a <= b { stack[depth] = Int32(second); stack[depth + 1] = Int32(first) }
                    else { stack[depth] = Int32(first); stack[depth + 1] = Int32(second) }
                    depth += 2
                case (_?, nil): stack[depth] = Int32(first); depth += 1
                case (nil, _?): stack[depth] = Int32(second); depth += 1
                case (nil, nil): break
                }
            }
        }
    }
}

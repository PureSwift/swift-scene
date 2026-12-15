// An altered version, in Swift, of parts of Recast Navigation's Detour: its notice is in NavigationVoxels.swift.

/// A way to go between places on a navigation mesh that nothing's there to walk on: a jump, a ladder, a door.
package struct NavigationLink: Sendable {
    package var start: SIMD3<Float>
    package var end: SIMD3<Float>
    /// How near an end it can be taken from.
    package var radius: Float
    package var isBidirectional: Bool

    package init(start: SIMD3<Float>, end: SIMD3<Float>, radius: Float, isBidirectional: Bool) {
        self.start = start
        self.end = end
        self.radius = radius
        self.isBidirectional = isBidirectional
    }
}

/// What a path may cross, and at what cost.
package struct NavigationFilter: Sendable {
    /// A path keeps to polygons with one of these flags; to any for 0.
    package var included: UInt64 = 0
    package var excluded: UInt64 = 0
    /// How many times its length crossing an area costs: 1 for those that aren't here.
    package var costs: [UInt8: Float] = [:]

    package init() {}

    func allows(_ flags: UInt64) -> Bool { (included == 0 || flags & included != 0) && flags & excluded == 0 }
}

/// A navigation mesh's polygons and links, joined for paths to be found over.
package struct NavigationGraph: Sendable {

    /// A place along a path.
    package struct Step: Equatable, Sendable {
        package var position: SIMD3<Float>
        /// The link it's the start of, if it is.
        package var link: Int?
    }

    private struct Exit {
        var to: Int
        /// The ends of the edge it's through, as they're seen going: the same for a link's end.
        var left: SIMD3<Float>
        var right: SIMD3<Float>
    }

    private let mesh: NavigationMeshData
    private let cellHeight: Float
    private let climb: Float
    /// What's joined to each polygon, and then each link.
    private var exits: [[Exit]]
    private var bounds: [(SIMD3<Float>, SIMD3<Float>)] = []

    /// How far from a mesh places on it are looked for.
    private static let reach = SIMD3<Float>(10, 6, 10)

    private var polygonCount: Int { mesh.polygons.count }

    package init(_ mesh: NavigationMeshData, links: [NavigationLink], cellHeight: Float, climb: Float) {
        self.mesh = mesh
        self.cellHeight = cellHeight
        self.climb = climb
        exits = [[Exit]](repeating: [], count: mesh.polygons.count + links.count)
        struct Edge: Hashable {
            var a: Int
            var b: Int
        }
        var sides: [Edge: Int] = [:]
        for (index, polygon) in mesh.polygons.enumerated() {
            for at in polygon.indices { sides[Edge(a: polygon[at], b: polygon[(at + 1) % polygon.count])] = index }
            var low = SIMD3<Float>(repeating: .infinity), high = -low
            for corner in polygon {
                low = simdMin(low, mesh.vertices[corner])
                high = simdMax(high, mesh.vertices[corner])
            }
            bounds.append((low, high))
        }
        for (index, polygon) in mesh.polygons.enumerated() {
            for at in polygon.indices.reversed() {
                let a = polygon[at], b = polygon[(at + 1) % polygon.count]
                guard let other = sides[Edge(a: b, b: a)], other != index else { continue }
                exits[index].append(Exit(to: other, left: mesh.vertices[a], right: mesh.vertices[b]))
            }
        }
        for (index, link) in links.enumerated() {
            let reach = SIMD3(link.radius, climb, link.radius)
            func land(_ place: SIMD3<Float>) -> (polygon: Int, position: SIMD3<Float>)? {
                guard let found = nearest(place, reach: reach, where: { _ in true }) else { return nil }
                let dx = found.position.x - place.x, dz = found.position.z - place.z
                return dx * dx + dz * dz <= link.radius * link.radius ? found : nil
            }
            let node = mesh.polygons.count + index
            guard let start = land(link.start), let end = land(link.end) else { continue }
            let from = lowered(start.position), to = lowered(end.position)
            exits[start.polygon].append(Exit(to: node, left: from, right: from))
            exits[node].append(Exit(to: end.polygon, left: to, right: to))
            if link.isBidirectional {
                exits[end.polygon].append(Exit(to: node, left: to, right: to))
                exits[node].append(Exit(to: start.polygon, left: from, right: from))
            }
        }
    }

    /// Finer triangles are a cell above the polygons.
    private func lowered(_ place: SIMD3<Float>) -> SIMD3<Float> { SIMD3(place.x, place.y - cellHeight, place.z) }

    // MARK: Places

    private func height(_ place: SIMD3<Float>, in polygon: Int) -> Float? {
        guard polygon < mesh.detailTriangles.count, isInside(place, polygon) else { return nil }
        let triangles = mesh.detailTriangles[polygon], start = mesh.detailStarts[polygon]
        for at in stride(from: 0, to: triangles.count - 2, by: 3) {
            if let height = navigationHeight(place, mesh.detailVertices[start + triangles[at]], mesh.detailVertices[start + triangles[at + 1]],
                                             mesh.detailVertices[start + triangles[at + 2]]) { return height }
        }
        return nil
    }

    private func isInside(_ place: SIMD3<Float>, _ polygon: Int) -> Bool {
        var isInside = false
        let corners = mesh.polygons[polygon]
        for at in corners.indices {
            let a = mesh.vertices[corners[at]], b = mesh.vertices[corners[(at + corners.count - 1) % corners.count]]
            if (a.z > place.z) != (b.z > place.z), place.x < (b.x - a.x) * (place.z - a.z) / (b.z - a.z) + a.x { isInside.toggle() }
        }
        return isInside
    }

    /// A place, or the nearest to it on a polygon's edge if it's outside, seen from above.
    private func clamped(_ place: SIMD3<Float>, to polygon: Int) -> SIMD3<Float> {
        guard !isInside(place, polygon) else { return place }
        var best = place, nearest = Float.infinity
        let corners = mesh.polygons[polygon]
        for at in corners.indices {
            let a = mesh.vertices[corners[at]], b = mesh.vertices[corners[(at + 1) % corners.count]]
            let near = Self.nearest(place, a, b)
            if near.distance < nearest {
                nearest = near.distance
                best = a + (b - a) * near.t
            }
        }
        return best
    }

    private static func nearest(_ place: SIMD3<Float>, _ a: SIMD3<Float>, _ b: SIMD3<Float>) -> (t: Float, distance: Float) {
        let x = b.x - a.x, z = b.z - a.z, square = x * x + z * z
        let t = square > 0 ? min(max(((place.x - a.x) * x + (place.z - a.z) * z) / square, 0), 1) : 0
        let dx = a.x + x * t - place.x, dz = a.z + z * t - place.z
        return (t, dx * dx + dz * dz)
    }

    /// The polygon nearest a place, and where on it, within reach.
    private func nearest(_ place: SIMD3<Float>, reach: SIMD3<Float> = Self.reach, where allows: (Int) -> Bool) -> (polygon: Int, position: SIMD3<Float>)? {
        var best: (polygon: Int, position: SIMD3<Float>)?, nearest = Float.infinity
        for polygon in mesh.polygons.indices where allows(polygon) {
            let (low, high) = bounds[polygon]
            guard place.x + reach.x >= low.x, place.x - reach.x <= high.x, place.y + reach.y >= low.y, place.y - reach.y <= high.y,
                  place.z + reach.z >= low.z, place.z - reach.z <= high.z else { continue }
            let position: SIMD3<Float>, distance: Float
            if let height = height(place, in: polygon) {
                position = SIMD3(place.x, height, place.z)
                let off = max(abs(place.y - height) - climb, 0)
                distance = off * off
            } else {
                position = clamped(place, to: polygon)
                distance = (position - place).dot(position - place)
            }
            if distance < nearest {
                nearest = distance
                best = (polygon, position)
            }
        }
        return best
    }

    // MARK: Paths

    /// The shortest way between two places over polygons a filter allows, with a step at each edge crossed. Where the end
    /// can't be reached, it's to as near as can be. Nil where either's too far from any polygon.
    package func path(from start: SIMD3<Float>, to end: SIMD3<Float>, areas: [UInt8], flags: [UInt64], filter: NavigationFilter) -> [Step]? {
        func allows(_ node: Int) -> Bool { filter.allows(node < flags.count ? flags[node] : 0) }
        guard let first = nearest(start, where: allows)?.polygon, let last = nearest(end, where: allows)?.polygon else { return nil }
        let route = route(from: first, to: last, start, end, areas: areas, filter: filter, allows: allows)
        return string(route, from: start, to: end)
    }

    private struct Visit {
        var position: SIMD3<Float>
        var cost: Float
        var total: Float
        var parent: Int?
        var isOpen: Bool
    }

    private func exit(_ from: Int, _ to: Int) -> Exit { exits[from].first { $0.to == to } ?? Exit(to: to, left: .zero, right: .zero) }

    /// The polygons and links a path's through.
    private func route(from first: Int, to last: Int, _ start: SIMD3<Float>, _ end: SIMD3<Float>, areas: [UInt8], filter: NavigationFilter,
                       allows: (Int) -> Bool) -> [Int] {
        guard first != last else { return [first] }
        // A little under the truth, so as not to look everywhere that's as near.
        let scale: Float = 0.999
        func cost(_ a: SIMD3<Float>, _ b: SIMD3<Float>, over node: Int) -> Float {
            (b - a).length * (node < areas.count ? filter.costs[areas[node]] ?? 1 : 1)
        }
        var visits = [Visit?](repeating: nil, count: exits.count), open = [(total: Float, node: Int)]()
        // A heap, least total first.
        func push(_ total: Float, _ node: Int) {
            open.append((total, node))
            var at = open.count - 1
            while at > 0, open[at].total < open[(at - 1) / 2].total {
                open.swapAt(at, (at - 1) / 2)
                at = (at - 1) / 2
            }
        }
        func pop() -> (total: Float, node: Int)? {
            guard let top = open.first else { return nil }
            let moved = open.removeLast()
            guard !open.isEmpty else { return top }
            open[0] = moved
            var at = 0
            while at * 2 + 1 < open.count {
                var child = at * 2 + 1
                if child + 1 < open.count, open[child + 1].total < open[child].total { child += 1 }
                guard open[child].total < open[at].total else { break }
                open.swapAt(at, child)
                at = child
            }
            return top
        }
        let far = (end - start).length * scale
        visits[first] = Visit(position: start, cost: 0, total: far, parent: nil, isOpen: true)
        push(far, first)
        var nearest = (distance: far, node: first)
        while let (total, node) = pop() {
            guard let visit = visits[node], visit.isOpen, visit.total == total else { continue }
            visits[node]?.isOpen = false
            if node == last {
                nearest.node = node
                break
            }
            for exit in exits[node] where exit.to != visit.parent && allows(exit.to) {
                let position = visits[exit.to]?.position ?? (exit.left + exit.right) / 2
                var spent = visit.cost + cost(visit.position, position, over: node), left: Float = 0
                if exit.to == last { spent += cost(position, end, over: exit.to) } else { left = (end - position).length * scale }
                if let known = visits[exit.to], spent + left >= known.total { continue }
                visits[exit.to] = Visit(position: position, cost: spent, total: spent + left, parent: node, isOpen: true)
                push(spent + left, exit.to)
                if left < nearest.distance { nearest = (left, exit.to) }
            }
        }
        var route = [nearest.node]
        while let parent = visits[route[route.count - 1]]?.parent { route.append(parent) }
        return route.reversed()
    }

    private static func turn(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ c: SIMD3<Float>) -> Float { (c.x - a.x) * (b.z - a.z) - (b.x - a.x) * (c.z - a.z) }

    private static func isSame(_ a: SIMD3<Float>, _ b: SIMD3<Float>) -> Bool { (a - b).dot(a - b) < 1 / (16384 * 16384) }

    /// Pulls a route tight, around the corners in its way.
    private func string(_ route: [Int], from start: SIMD3<Float>, to end: SIMD3<Float>) -> [Step] {
        let first = route[0], last = route[route.count - 1]
        let from = first < polygonCount ? clamped(start, to: first) : start, to = last < polygonCount ? clamped(end, to: last) : end
        var points: [(position: SIMD3<Float>, node: Int)] = [(from, first)]
        func add(_ position: SIMD3<Float>, _ node: Int) {
            if Self.isSame(points[points.count - 1].position, position) { points[points.count - 1].node = node } else { points.append((position, node)) }
        }
        func addCrossings(_ from: Int, _ to: Int, _ end: SIMD3<Float>) {
            let start = points[points.count - 1].position
            for at in from ..< max(to, from) {
                let exit = exit(route[at], route[at + 1])
                let along = end - start, edge = exit.right - exit.left, off = start - exit.left
                let cross = along.z * edge.x - along.x * edge.z
                guard abs(cross) >= 1e-6 else { continue }
                add(exit.left + edge * ((along.z * off.x - along.x * off.z) / cross), route[at + 1])
            }
        }
        if route.count > 1 {
            var apex = (place: from, at: 0), left = (place: from, at: 0, node: first), right = left, at = 0
            while at < route.count {
                let isLast = at + 1 == route.count, node = isLast ? last : route[at + 1]
                var nextLeft = to, nextRight = to
                if !isLast {
                    let exit = exit(route[at], node)
                    (nextLeft, nextRight) = (exit.left, exit.right)
                    if at == 0, Self.nearest(apex.place, nextLeft, nextRight).distance < 1e-6 {
                        at += 1
                        continue
                    }
                }
                func round(_ corner: (place: SIMD3<Float>, at: Int, node: Int)) {
                    addCrossings(apex.at, corner.at, corner.place)
                    apex = (corner.place, corner.at)
                    add(corner.place, corner.node)
                    left = (corner.place, corner.at, corner.node)
                    right = left
                    at = corner.at + 1
                }
                if Self.turn(apex.place, right.place, nextRight) <= 0 {
                    if Self.isSame(apex.place, right.place) || Self.turn(apex.place, left.place, nextRight) > 0 {
                        right = (nextRight, at, node)
                    } else {
                        round(left)
                        continue
                    }
                }
                if Self.turn(apex.place, left.place, nextLeft) >= 0 {
                    if Self.isSame(apex.place, left.place) || Self.turn(apex.place, right.place, nextLeft) < 0 {
                        left = (nextLeft, at, node)
                    } else {
                        round(right)
                        continue
                    }
                }
                at += 1
            }
            addCrossings(apex.at, route.count - 1, to)
        }
        add(to, last)
        return points.map { point in
            guard point.node < polygonCount else { return Step(position: point.position, link: point.node - polygonCount) }
            guard let height = height(point.position, in: point.node) else { return Step(position: point.position, link: nil) }
            return Step(position: SIMD3(point.position.x, height - 2 * cellHeight, point.position.z), link: nil)
        }
    }
}

// An altered version, in Swift, of parts of Recast Navigation: its notice is in NavigationVoxels.swift.

/// What can go wrong making a navigation mesh.
package enum NavigationMeshProblem: Error, Equatable {
    case badSettings(String)
    case noTriangles
    case indicesOutOfBounds
    case nothingWalkable
    case regionsTooSmall
    case nothingLeft
}

/// Where a surface can be walked on: convex polygons, with finer triangles for how high they are.
package struct NavigationMeshData: Sendable {
    package var vertices: [SIMD3<Float>] = []
    /// Each polygon's corners, in turn around it.
    package var polygons: [[Int]] = []
    package var detailVertices: [SIMD3<Float>] = []
    /// Each polygon's triangles, whose corners count from its own first vertex.
    package var detailTriangles: [[Int]] = []
    /// Each polygon's first of `detailVertices`.
    package var detailStarts: [Int] = []

    package init() {}

    /// Makes one over triangles wound counter-clockwise from above.
    package init(indices: [UInt32], vertices: [SIMD3<Float>], settings: NavigationMeshSettings) throws(NavigationMeshProblem) {
        guard settings.cellSize > 0, settings.cellHeight > 0 else { throw .badSettings("Cell size must be >= 0") }
        guard (3...6).contains(settings.maximumVertices) else { throw .badSettings("Max vertices per polygon must be between 3 and 6") }
        guard indices.count >= 3 else { throw .noTriangles }
        guard indices.allSatisfy({ $0 < vertices.count }) else { throw .indicesOutOfBounds }
        let steepest = Elementary.cos(settings.walkableSlope)
        let isWalkable = (0 ..< indices.count / 3).map { triangle in
            let a = vertices[Int(indices[triangle * 3])], b = vertices[Int(indices[triangle * 3 + 1])], c = vertices[Int(indices[triangle * 3 + 2])]
            let normal = (b - a).cross(c - a)
            return normal.y > steepest * normal.length
        }
        guard isWalkable.contains(true) else { throw .nothingWalkable }
        var floors = NavigationFloors(indices: indices, vertices: vertices, isWalkable: isWalkable, settings: settings)
        let regions = floors.makeRegions(settings)
        guard regions > 0 else { throw .regionsTooSmall }
        var builder = PolygonBuilder(floors: floors, settings: settings)
        builder.build()
        guard !builder.polygons.isEmpty else { throw .nothingLeft }
        let origin = floors.origin, cell = SIMD3(settings.cellSize, settings.cellHeight, settings.cellSize)
        self.vertices = builder.corners.map { corner -> SIMD3<Float> in
            let steps = SIMD3<Float>(Float(corner.x), Float(corner.y), Float(corner.z))
            return origin + steps * cell
        }
        polygons = builder.polygons
        for (polygon, region) in zip(builder.polygons, builder.regions) {
            let detail = DetailBuilder(floors: floors, region: region, settings: settings).build(polygon.map { builder.corners[$0] })
            detailStarts.append(detailVertices.count)
            let lifted = origin + SIMD3<Float>(0, settings.cellHeight, 0)
            detailVertices += detail.vertices.map { (vertex: SIMD3<Float>) -> SIMD3<Float> in vertex + lifted }
            detailTriangles.append(detail.triangles)
        }
    }
}

/// Traces regions' outlines, and cuts what's in them into convex polygons.
private struct PolygonBuilder {

    /// A place between cells, with what's beyond the outline from it.
    struct Corner {
        var x: Int
        var y: Int
        var z: Int
        var beyond = 0
        /// Whether what's beyond is of another area.
        var changesArea = false
    }

    let floors: NavigationFloors
    let settings: NavigationMeshSettings
    var corners: [Corner] = []
    var polygons: [[Int]] = []
    var regions: [Int] = []

    init(floors: NavigationFloors, settings: NavigationMeshSettings) {
        self.floors = floors
        self.settings = settings
    }

    mutating func build() {
        for outline in outlines() {
            let added = outline.corners.map { addCorner($0) }
            var pieces: [[Int]] = []
            for triangle in Self.triangulate(outline.corners) {
                let piece = triangle.map { added[$0] }
                if piece[0] != piece[1], piece[0] != piece[2], piece[1] != piece[2] { pieces.append(piece) }
            }
            if settings.maximumVertices > 3 {
                while pieces.count > 1 {
                    var best: (length: Int, a: Int, b: Int, edgeA: Int, edgeB: Int)?
                    for a in 0 ..< pieces.count - 1 {
                        for b in a + 1 ..< pieces.count {
                            if let shared = join(pieces[a], pieces[b]), shared.length > best?.length ?? 0 { best = (shared.length, a, b, shared.a, shared.b) }
                        }
                    }
                    guard let best else { break }
                    let a = pieces[best.a], b = pieces[best.b]
                    var joined: [Int] = []
                    for index in 0 ..< a.count - 1 { joined.append(a[(best.edgeA + 1 + index) % a.count]) }
                    for index in 0 ..< b.count - 1 { joined.append(b[(best.edgeB + 1 + index) % b.count]) }
                    pieces[best.a] = joined
                    if best.b != pieces.count - 1 { pieces[best.b] = pieces[pieces.count - 1] }
                    pieces.removeLast()
                }
            }
            polygons += pieces
            regions += pieces.map { _ in outline.region }
        }
    }

    private mutating func addCorner(_ corner: Corner) -> Int {
        if let index = corners.lastIndex(where: { $0.x == corner.x && $0.z == corner.z && abs($0.y - corner.y) <= 2 }) { return index }
        corners.append(corner)
        return corners.count - 1
    }

    /// The edge two polygons share, with the square of its length, if they're convex together.
    private func join(_ a: [Int], _ b: [Int]) -> (length: Int, a: Int, b: Int)? {
        guard a.count + b.count - 2 <= settings.maximumVertices else { return nil }
        var edge: (Int, Int)?
        search: for i in a.indices {
            let from = a[i], to = a[(i + 1) % a.count]
            for j in b.indices {
                let other = b[j], end = b[(j + 1) % b.count]
                if (min(from, to), max(from, to)) == (min(other, end), max(other, end)) {
                    edge = (i, j)
                    break search
                }
            }
        }
        guard let (i, j) = edge else { return nil }
        func turns(_ a: Int, _ b: Int, _ c: Int) -> Bool { Self.side(corners[a], corners[b], corners[c]) < 0 }
        guard turns(a[(i + a.count - 1) % a.count], a[i], b[(j + 2) % b.count]), turns(b[(j + b.count - 1) % b.count], b[j], a[(i + 2) % a.count]) else {
            return nil
        }
        let from = corners[a[i]], to = corners[a[(i + 1) % a.count]]
        return ((from.x - to.x) * (from.x - to.x) + (from.z - to.z) * (from.z - to.z), i, j)
    }

    // MARK: Outlines

    private func outlines() -> [(region: Int, corners: [Corner])] {
        var edges = floors.floors.map { floor -> [Bool] in
            guard floor.region != 0 else { return [false, false, false, false] }
            let sides = (0..<4).map { side in floor.neighbor(side) < 0 || floors.floors[floor.neighbor(side)].region != floor.region }
            return sides.allSatisfy { $0 } ? [false, false, false, false] : sides
        }
        var found: [(region: Int, corners: [Corner])] = []
        for z in 0..<floors.depth {
            for x in 0..<floors.width {
                for at in floors.column(x, z) where edges[at].contains(true) {
                    let traced = trace(x, z, at, &edges), simple = Self.withoutRepeats(simplify(traced))
                    if simple.count >= 3 { found.append((floors.floors[at].region, simple)) }
                }
            }
        }
        // Outlines go one way around and holes the other: each hole's joined to its region's outline by a cut.
        var result: [(region: Int, corners: [Corner])] = [], holes: [Int: [[Corner]]] = [:]
        for outline in found {
            if Self.area(outline.corners) < 0 { holes[outline.region, default: []].append(outline.corners) } else { result.append(outline) }
        }
        for index in result.indices {
            guard let inside = holes[result[index].region] else { continue }
            result[index].corners = Self.join(inside, to: result[index].corners)
        }
        return result
    }

    private func trace(_ startX: Int, _ startZ: Int, _ start: Int, _ edges: inout [[Bool]]) -> [Corner] {
        var x = startX, z = startZ, at = start, side = edges[start].firstIndex(of: true) ?? 0
        let first = side
        var result: [Corner] = []
        for _ in 0..<40_000 {
            if edges[at][side] {
                var corner = Corner(x: x, y: cornerHeight(at, side), z: z)
                switch side {
                case 0: corner.z += 1
                case 1:
                    corner.x += 1
                    corner.z += 1
                case 2: corner.x += 1
                default: break
                }
                let next = floors.floors[at].neighbor(side)
                if next >= 0 {
                    corner.beyond = floors.floors[next].region
                    corner.changesArea = floors.floors[next].area != floors.floors[at].area
                }
                result.append(corner)
                edges[at][side] = false
                side = (side + 1) & 3
            } else {
                let next = floors.floors[at].neighbor(side)
                guard next >= 0 else { break }
                x += NavigationFloors.sideX[side]
                z += NavigationFloors.sideZ[side]
                at = next
                side = (side + 3) & 3
            }
            if at == start, side == first { break }
        }
        return result
    }

    private func cornerHeight(_ at: Int, _ side: Int) -> Int {
        var height = floors.floors[at].y
        for (first, second) in [(side, side + 1), (side + 1, side)] {
            let next = floors.floors[at].neighbor(first)
            guard next >= 0 else { continue }
            height = max(height, floors.floors[next].y)
            let corner = floors.floors[next].neighbor(second)
            if corner >= 0 { height = max(height, floors.floors[corner].y) }
        }
        return height
    }

    /// The fewest corners that keep within the error of an outline, with none of its walls too long.
    private func simplify(_ points: [Corner]) -> [Corner] {
        let count = points.count
        guard count > 0 else { return [] }
        let error = settings.maximumSimplificationError / settings.cellSize, longest = Int(settings.maximumEdgeLength / settings.cellSize)
        var kept: [Int] = []
        if points.contains(where: { $0.beyond != 0 }) {
            kept = points.indices.filter { points[$0].beyond != points[($0 + 1) % count].beyond || points[$0].changesArea != points[($0 + 1) % count].changesArea }
        }
        if kept.isEmpty {
            var low = 0, high = 0
            for index in points.indices {
                let point = points[index]
                if point.x < points[low].x || (point.x == points[low].x && point.z < points[low].z) { low = index }
                if point.x > points[high].x || (point.x == points[high].x && point.z > points[high].z) { high = index }
            }
            kept = [low, high]
        }
        func isBefore(_ a: Corner, _ b: Corner) -> Bool { b.x > a.x || (b.x == a.x && b.z > a.z) }
        var index = 0
        while index < kept.count {
            let from = kept[index], to = kept[(index + 1) % kept.count]
            // The same way along however it's gone around, so that what's on either side agrees.
            let forward = isBefore(points[from], points[to]), step = forward ? 1 : count - 1
            let end = forward ? to : from, a = points[forward ? from : to], b = points[end]
            var at = ((forward ? from : to) + step) % count, worst: (distance: Float, at: Int)?
            if points[at].beyond == 0 || points[at].changesArea {
                while at != end {
                    let distance = Self.distance(points[at], a, b)
                    if distance > worst?.distance ?? 0 { worst = (distance, at) }
                    at = (at + step) % count
                }
            }
            if let worst, worst.distance > error * error { kept.insert(worst.at, at: index + 1) } else { index += 1 }
        }
        if longest > 0 {
            index = 0
            while index < kept.count {
                let from = kept[index], to = kept[(index + 1) % kept.count], a = points[from], b = points[to]
                let dx = b.x - a.x, dz = b.z - a.z, length = to < from ? to + count - from : to - from
                if points[(from + 1) % count].beyond == 0, dx * dx + dz * dz > longest * longest, length > 1 {
                    kept.insert((from + (isBefore(a, b) ? length : length + 1) / 2) % count, at: index + 1)
                } else {
                    index += 1
                }
            }
        }
        return kept.map { points[$0] }
    }

    private static func withoutRepeats(_ points: [Corner]) -> [Corner] {
        var result = points, index = 0
        while index < result.count {
            let next = (index + 1) % result.count
            if result[index].x == result[next].x, result[index].z == result[next].z { result.remove(at: index) } else { index += 1 }
        }
        return result
    }

    private static func distance(_ point: Corner, _ a: Corner, _ b: Corner) -> Float {
        let alongX = Float(b.x - a.x), alongZ = Float(b.z - a.z), square = alongX * alongX + alongZ * alongZ
        var t = alongX * Float(point.x - a.x) + alongZ * Float(point.z - a.z)
        if square > 0 { t /= square }
        t = min(max(t, 0), 1)
        let dx = Float(a.x) + t * alongX - Float(point.x), dz = Float(a.z) + t * alongZ - Float(point.z)
        return dx * dx + dz * dz
    }

    /// Twice the area, less than 0 for a hole.
    private static func area(_ points: [Corner]) -> Int {
        var area = 0, last = points[points.count - 1]
        for point in points {
            area += point.x * last.z - last.x * point.z
            last = point
        }
        return area
    }

    // MARK: Cutting up

    private static func side(_ a: Corner, _ b: Corner, _ c: Corner) -> Int { (b.x - a.x) * (c.z - a.z) - (c.x - a.x) * (b.z - a.z) }

    private static func isSame(_ a: Corner, _ b: Corner) -> Bool { a.x == b.x && a.z == b.z }

    private static func isBetween(_ a: Corner, _ b: Corner, _ c: Corner) -> Bool {
        guard side(a, b, c) == 0 else { return false }
        if a.x != b.x { return (a.x <= c.x && c.x <= b.x) || (a.x >= c.x && c.x >= b.x) }
        return (a.z <= c.z && c.z <= b.z) || (a.z >= c.z && c.z >= b.z)
    }

    private static func crosses(_ a: Corner, _ b: Corner, _ c: Corner, _ d: Corner) -> Bool {
        let abc = side(a, b, c), abd = side(a, b, d), cda = side(c, d, a), cdb = side(c, d, b)
        if abc != 0, abd != 0, cda != 0, cdb != 0, (abc < 0) != (abd < 0), (cda < 0) != (cdb < 0) { return true }
        return isBetween(a, b, c) || isBetween(a, b, d) || isBetween(c, d, a) || isBetween(c, d, b)
    }

    private static func strictlyCrosses(_ a: Corner, _ b: Corner, _ c: Corner, _ d: Corner) -> Bool {
        let abc = side(a, b, c), abd = side(a, b, d), cda = side(c, d, a), cdb = side(c, d, b)
        guard abc != 0, abd != 0, cda != 0, cdb != 0 else { return false }
        return (abc < 0) != (abd < 0) && (cda < 0) != (cdb < 0)
    }

    /// Whether a point's within the angle of a corner, with those before and after it.
    private static func isInCone(_ before: Corner, _ at: Corner, _ after: Corner, _ point: Corner, isLoose: Bool = false) -> Bool {
        if side(before, at, after) <= 0 {
            return isLoose ? side(at, point, before) <= 0 && side(point, at, after) <= 0 : side(at, point, before) < 0 && side(point, at, after) < 0
        }
        return !(side(at, point, after) <= 0 && side(point, at, before) <= 0)
    }

    /// Cuts an outline into triangles, the shortest cut first.
    private static func triangulate(_ points: [Corner]) -> [[Int]] {
        var left = Array(points.indices), result: [[Int]] = []
        func point(_ index: Int) -> Corner { points[left[index % left.count]] }
        func canCut(_ i: Int, _ j: Int, isLoose: Bool = false) -> Bool {
            let n = left.count, a = point(i), b = point(j)
            guard isInCone(point(i + n - 1), a, point(i + 1), b, isLoose: isLoose) else { return false }
            for k in 0..<n where k != i && (k + 1) % n != i && k != j && (k + 1) % n != j {
                let c = point(k), d = point(k + 1)
                if isSame(a, c) || isSame(b, c) || isSame(a, d) || isSame(b, d) { continue }
                if isLoose ? strictlyCrosses(a, b, c, d) : crosses(a, b, c, d) { return false }
            }
            return true
        }
        func length(_ i: Int) -> Int {
            let a = point(i), b = point(i + 2)
            return (b.x - a.x) * (b.x - a.x) + (b.z - a.z) * (b.z - a.z)
        }
        var isEar = left.indices.map { canCut($0, ($0 + 2) % points.count) }
        while left.count > 3 {
            let n = left.count
            var best: (length: Int, at: Int)?
            for i in 0..<n where isEar[i] && length(i) < best?.length ?? Int.max { best = (length(i), i) }
            if best == nil {
                // Outlines may touch themselves where they were simplified.
                for i in 0..<n where canCut(i, (i + 2) % n, isLoose: true) && length(i) < best?.length ?? Int.max { best = (length(i), i) }
            }
            guard let at = best?.at else { return result }
            result.append([left[at], left[(at + 1) % n], left[(at + 2) % n]])
            let cut = (at + 1) % n
            left.remove(at: cut)
            isEar.remove(at: cut)
            let now = left.count, i = cut == 0 ? now - 1 : cut - 1
            for changed in [(i + now - 1) % now, i] { isEar[changed] = canCut(changed, (changed + 2) % now) }
        }
        if left.count == 3 { result.append(left) }
        return result
    }

    private static func join(_ holes: [[Corner]], to outline: [Corner]) -> [Corner] {
        var outline = outline
        func start(_ hole: [Corner]) -> Int {
            var best = 0
            for index in hole.indices where hole[index].x < hole[best].x || (hole[index].x == hole[best].x && hole[index].z < hole[best].z) { best = index }
            return best
        }
        var waiting = holes.map { (points: $0, start: start($0)) }
        waiting.sort { a, b in
            let p = a.points[a.start], q = b.points[b.start]
            return p.x == q.x ? p.z < q.z : p.x < q.x
        }
        func isBlocked(_ a: Corner, _ b: Corner, _ points: [Corner], except: Int?) -> Bool {
            points.indices.contains { k in
                let next = (k + 1) % points.count
                if let except, k == except || next == except { return false }
                let c = points[k], d = points[next]
                if isSame(a, c) || isSame(b, c) || isSame(a, d) || isSame(b, d) { return false }
                return crosses(a, b, c, d)
            }
        }
        while !waiting.isEmpty {
            let hole = waiting[0].points
            var at = waiting[0].start
            for _ in hole.indices {
                let corner = hole[at], n = outline.count
                let cuts = outline.indices.filter { isInCone(outline[($0 + n - 1) % n], outline[$0], outline[($0 + 1) % n], corner) }.map { index in
                    let dx = outline[index].x - corner.x, dz = outline[index].z - corner.z
                    return (index: index, length: dx * dx + dz * dz)
                }.sorted { $0.length < $1.length }
                if let cut = cuts.first(where: { cut in
                    !isBlocked(outline[cut.index], corner, outline, except: cut.index)
                        && !waiting.contains { isBlocked(outline[cut.index], corner, $0.points, except: nil) }
                }) {
                    let before = outline
                    outline = (0...n).map { before[(cut.index + $0) % n] }
                    outline += (0...hole.count).map { hole[(at + $0) % hole.count] }
                    break
                }
                at = (at + 1) % hole.count
            }
            waiting.removeFirst()
        }
        return outline
    }
}

/// Finds a polygon's finer triangles, whose heights are near enough the floor's.
private struct DetailBuilder {
    let floors: NavigationFloors
    let region: Int
    let settings: NavigationMeshSettings

    /// The height of the region's floor about a place, in cells, nearest one given.
    private func height(_ place: SIMD3<Float>) -> Float? {
        let size = settings.cellSize
        let x = min(max(Int(place.x / size + 0.01), 0), floors.width - 1), z = min(max(Int(place.z / size + 0.01), 0), floors.depth - 1)
        let farthest = max(1, Int((settings.detailSampleDistance / size).rounded(.up)))
        for ring in 0...farthest {
            var best: (distance: Float, height: Float)?
            for dz in -ring...ring {
                for dx in -ring...ring where max(abs(dx), abs(dz)) == ring {
                    guard x + dx >= 0, z + dz >= 0, x + dx < floors.width, z + dz < floors.depth else { continue }
                    for at in floors.column(x + dx, z + dz) where floors.floors[at].region == region {
                        let height = Float(floors.floors[at].y), distance = abs(height * settings.cellHeight - place.y)
                        if distance < best?.distance ?? .infinity { best = (distance, height) }
                    }
                }
            }
            if let best { return best.height * settings.cellHeight }
        }
        return nil
    }

    func build(_ corners: [PolygonBuilder.Corner]) -> (vertices: [SIMD3<Float>], triangles: [Int]) {
        var vertices = corners.map { SIMD3(Float($0.x) * settings.cellSize, Float($0.y) * settings.cellHeight, Float($0.z) * settings.cellSize) }
        let count = vertices.count, spacing = settings.detailSampleDistance, error = settings.detailMaximumError * settings.detailMaximumError
        var hull: [Int] = []
        let polygon = vertices
        var thickness = Float.infinity
        for i in 0..<count {
            let a = polygon[i], b = polygon[(i + 1) % count]
            var farthest: Float = 0
            for k in 0..<count where k != i && k != (i + 1) % count { farthest = max(farthest, Self.flatDistance(polygon[k], a, b)) }
            thickness = min(thickness, farthest)
        }
        for i in 0..<count {
            let j = (i + count - 1) % count
            hull.append(j)
            guard spacing > 0 else { continue }
            var from = polygon[j], to = polygon[i]
            // The same way along for both polygons the edge is of.
            let isSwapped = abs(from.x - to.x) < 1e-6 ? from.z > to.z : from.x > to.x
            if isSwapped { swap(&from, &to) }
            let way = to - from, steps = min(1 + Int(((way.x * way.x + way.z * way.z).squareRoot() / spacing).rounded(.down)), 126)
            let samples = (0...steps).map { step in
                var place = from + way * (Float(step) / Float(steps))
                if let height = height(place) { place.y = height }
                return place
            }
            var kept = [0, steps], index = 0
            while index < kept.count - 1 {
                var worst: (distance: Float, at: Int)?
                for at in kept[index] + 1 ..< max(kept[index + 1], kept[index] + 1) {
                    let distance = Self.distance(samples[at], samples[kept[index]], samples[kept[index + 1]])
                    if distance > worst?.distance ?? 0 { worst = (distance, at) }
                }
                if let worst, worst.distance > error { kept.insert(worst.at, at: index + 1) } else { index += 1 }
            }
            for at in isSwapped ? Array(kept.dropFirst().dropLast().reversed()) : Array(kept.dropFirst().dropLast()) {
                hull.append(vertices.count)
                vertices.append(samples[at])
            }
        }
        var triangles = Self.triangulate(hull, vertices, corners: count)
        guard spacing > 0, thickness.squareRoot() >= spacing * 2 else { return (vertices, triangles) }

        // Samples within it, the worst of them taken until none's too far out.
        var low = polygon[0], high = polygon[0]
        for point in polygon {
            low = simdMin(low, point)
            high = simdMax(high, point)
        }
        var samples: [SIMD3<Float>] = []
        for z in Int((low.z / spacing).rounded(.down)) ..< Int((high.z / spacing).rounded(.up)) {
            for x in Int((low.x / spacing).rounded(.down)) ..< Int((high.x / spacing).rounded(.up)) {
                var place = SIMD3(Float(x) * spacing, (low.y + high.y) / 2, Float(z) * spacing)
                guard Self.isInside(place, polygon, by: spacing / 2), let height = height(place) else { continue }
                place.y = height
                samples.append(place)
            }
        }
        func jitter(_ index: Int, _ seed: UInt32) -> Float { Float((UInt32(truncatingIfNeeded: index) &* seed) & 0xffff) / 65535 * 2 - 1 }
        samples = samples.enumerated().map { index, place in
            place + SIMD3(jitter(index, 0x8da6b343), 0, jitter(index, 0xd8163841)) * (settings.cellSize * 0.1)
        }
        while !samples.isEmpty, vertices.count < 255 {
            var worst: (distance: Float, at: Int)?
            for at in samples.indices {
                guard let triangle = Self.triangle(under: samples[at], triangles, vertices) else { continue }
                let distance = abs(triangle.height - samples[at].y)
                if distance > worst?.distance ?? 0 { worst = (distance, at) }
            }
            guard let worst, worst.distance * worst.distance > error || worst.distance > settings.detailMaximumError else { break }
            let place = samples.remove(at: worst.at)
            Self.insert(place, &triangles, &vertices)
        }
        return (vertices, triangles)
    }

    // MARK: Shapes

    private static func flatDistance(_ p: SIMD3<Float>, _ a: SIMD3<Float>, _ b: SIMD3<Float>) -> Float {
        distance(SIMD3(p.x, 0, p.z), SIMD3(a.x, 0, a.z), SIMD3(b.x, 0, b.z))
    }

    /// The square of how far a point is from a line between two.
    private static func distance(_ p: SIMD3<Float>, _ a: SIMD3<Float>, _ b: SIMD3<Float>) -> Float {
        let way = b - a, square = way.dot(way)
        let t = square > 0 ? min(max((p - a).dot(way) / square, 0), 1) : 0
        let off = a + way * t - p
        return off.dot(off)
    }

    private static func isInside(_ p: SIMD3<Float>, _ polygon: [SIMD3<Float>], by margin: Float) -> Bool {
        polygon.indices.allSatisfy { i in
            let a = polygon[i], b = polygon[(i + 1) % polygon.count]
            return side(a, b, p) >= 0 && flatDistance(p, a, b) >= margin * margin
        }
    }

    /// More than 0 to the inner side of an edge.
    private static func side(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ p: SIMD3<Float>) -> Float { (b.z - a.z) * (p.x - a.x) - (b.x - a.x) * (p.z - a.z) }

    /// Cuts up an outline from its sharpest corner, taking the shorter cut from either side.
    private static func triangulate(_ hull: [Int], _ vertices: [SIMD3<Float>], corners: Int) -> [Int] {
        let n = hull.count
        func length(_ a: Int, _ b: Int) -> Float {
            let way = vertices[hull[a]] - vertices[hull[b]]
            return (way.x * way.x + way.z * way.z).squareRoot()
        }
        var start = 0, left = 1, right = n - 1, shortest = Float.infinity
        for i in 0..<n where hull[i] < corners {
            let before = (i + n - 1) % n, after = (i + 1) % n, around = length(before, i) + length(i, after) + length(after, before)
            if around < shortest {
                start = i
                left = after
                right = before
                shortest = around
            }
        }
        var result = [hull[start], hull[left], hull[right]]
        while (left + 1) % n != right {
            let nextLeft = (left + 1) % n, nextRight = (right + n - 1) % n
            if length(left, nextLeft) + length(nextLeft, right) < length(right, nextRight) + length(left, nextRight) {
                result += [hull[left], hull[nextLeft], hull[right]]
                left = nextLeft
            } else {
                result += [hull[left], hull[nextRight], hull[right]]
                right = nextRight
            }
        }
        return result
    }

    /// The triangle above or below a place, and how high it is there.
    static func triangle(under place: SIMD3<Float>, _ triangles: [Int], _ vertices: [SIMD3<Float>]) -> (at: Int, height: Float)? {
        for at in stride(from: 0, to: triangles.count - 2, by: 3) {
            let a = vertices[triangles[at]], b = vertices[triangles[at + 1]], c = vertices[triangles[at + 2]]
            if let height = navigationHeight(place, a, b, c) { return (at, height) }
        }
        return nil
    }

    /// Adds a point within the triangles, and turns the edges around it that make thin ones.
    private static func insert(_ place: SIMD3<Float>, _ triangles: inout [Int], _ vertices: inout [SIMD3<Float>]) {
        guard let (at, _) = triangle(under: place, triangles, vertices) else { return }
        let new = vertices.count, corners = Array(triangles[at ..< at + 3])
        vertices.append(place)
        triangles.removeSubrange(at ..< at + 3)
        var edges: [(Int, Int)] = []
        for i in 0..<3 {
            let a = corners[i], b = corners[(i + 1) % 3]
            // On an edge there's no triangle to make with it.
            guard abs(side(vertices[a], vertices[b], place)) > 1e-7 else { continue }
            triangles += [a, b, new]
            edges.append((a, b))
        }
        while let (a, b) = edges.popLast() {
            guard let own = find(a, b, triangles), let other = find(b, a, triangles) else { continue }
            let far = triangles[other.at + (other.edge + 2) % 3]
            guard isInCircle(vertices[far], vertices[a], vertices[b], place), side(vertices[a], vertices[far], place) > 1e-7,
                  side(vertices[far], vertices[b], place) > 1e-7 else { continue }
            triangles.replaceSubrange(own.at ..< own.at + 3, with: [a, far, new])
            triangles.replaceSubrange(other.at ..< other.at + 3, with: [far, b, new])
            edges += [(a, far), (far, b)]
        }
    }

    private static func find(_ a: Int, _ b: Int, _ triangles: [Int]) -> (at: Int, edge: Int)? {
        for at in stride(from: 0, to: triangles.count, by: 3) {
            for edge in 0..<3 where triangles[at + edge] == a && triangles[at + (edge + 1) % 3] == b { return (at, edge) }
        }
        return nil
    }

    private static func isInCircle(_ p: SIMD3<Float>, _ a: SIMD3<Float>, _ b: SIMD3<Float>, _ c: SIMD3<Float>) -> Bool {
        let rows = [a, b, c].map { SIMD3<Double>(Double($0.x - p.x), Double($0.z - p.z), 0) }.map { SIMD3($0.x, $0.y, $0.x * $0.x + $0.y * $0.y) }
        let first = rows[0].x * (rows[1].y * rows[2].z - rows[1].z * rows[2].y), second = rows[0].y * (rows[1].x * rows[2].z - rows[1].z * rows[2].x)
        let third = rows[0].z * (rows[1].x * rows[2].y - rows[1].y * rows[2].x)
        let area = (rows[1].x - rows[0].x) * (rows[2].y - rows[0].y) - (rows[2].x - rows[0].x) * (rows[1].y - rows[0].y)
        return (first - second + third) * (area < 0 ? -1 : 1) > 1e-9
    }
}

/// How high a triangle is at a place over or under it; nil beside it.
func navigationHeight(_ place: SIMD3<Float>, _ a: SIMD3<Float>, _ b: SIMD3<Float>, _ c: SIMD3<Float>) -> Float? {
    let v0 = c - a, v1 = b - a, v2 = place - a
    var denominator = v0.x * v1.z - v0.z * v1.x
    guard abs(denominator) > 1e-6 else { return nil }
    var u = v1.z * v2.x - v1.x * v2.z, v = v0.x * v2.z - v0.z * v2.x
    if denominator < 0 {
        denominator = -denominator
        u = -u
        v = -v
    }
    guard u >= 0, v >= 0, u + v <= denominator else { return nil }
    return a.y + (v0.y * u + v1.y * v) / denominator
}

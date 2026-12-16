// QuickDraw 3D's constructive solid geometry, after Apple's "Constructive Solid Geometry" in "Renderer Objects". Quesa
// keeps its settings and draws none.

import SceneCore

/// `TQ3CSGObjectID`: which of up to five solids a geometry is part of, as the interactive renderer's `csgEquation`
/// names them. Geometries with the same ID are one solid.
public struct Q3SolidGeometryID: RawRepresentable, Hashable, Sendable {

    public var rawValue: Int32

    public init(rawValue: Int32) { self.rawValue = rawValue }

    /// Part of none: drawn as it is.
    public static let none = Q3SolidGeometryID(rawValue: -1)
    public static let a = Q3SolidGeometryID(rawValue: 0)
    public static let b = Q3SolidGeometryID(rawValue: 1)
    public static let c = Q3SolidGeometryID(rawValue: 2)
    public static let d = Q3SolidGeometryID(rawValue: 3)
    public static let e = Q3SolidGeometryID(rawValue: 4)

    /// Its bit in a set of solids, if it's one of the five.
    var bit: UInt8? { (0..<5).contains(rawValue) ? 1 << UInt8(rawValue) : nil }
}

/// `TQ3CSGEquation`: what's solid, for the interactive renderer's `csgEquation`. Each of its 32 bits is for the points
/// inside some of the solids A to E and outside the others, at the index A + 2B + 4C + 8D + 16E, and is set where those
/// points are inside what's drawn.
public enum Q3CSGEquation {

    /// A where it's inside B.
    public static let aAndB: UInt32 = 0x8888_8888
    /// A with B cut out of it.
    public static let aAndNotB: UInt32 = 0x2222_2222
    /// A with B cut out of it, and D with C cut out of it.
    public static let aAndNotBOrNotCAndD: UInt32 = 0x2F22_2F22
    /// B with A cut out of it.
    public static let notAAndB: UInt32 = 0x4444_4444
    /// B with A cut out of it, and C with B cut out of it.
    public static let notAAndBOrCAndNotB: UInt32 = 0x7474_7474

    /// The equation for what's solid, asked of each combination of the solids a point may be inside.
    public static func equation(_ isSolid: (_ inside: Set<Q3SolidGeometryID>) -> Bool) -> UInt32 {
        let ids: [Q3SolidGeometryID] = [.a, .b, .c, .d, .e]
        return (0..<32).reduce(0) { equation, index in
            let inside = Set(ids.filter { index >> Int($0.rawValue) & 1 == 1 })
            return isSolid(inside) ? equation | 1 << UInt32(index) : equation
        }
    }
}

/// Cuts the surfaces of solids to the surface of what an equation makes of them.
///
/// Every triangle is split where it crosses the other solids, by a binary space partition of each, so a piece is
/// inside or outside each of them throughout. The equation then says whether what's behind the piece and what's in
/// front of it are solid: it's drawn when one is and the other isn't, turned round when the solid side is its front,
/// as inside a hole. Where surfaces of two solids coincide, the first's is drawn. Triangles that meet at an edge have
/// the same corners along it, cut or not, so no cracks show between them.
struct Q3SolidCutter {

    /// A draw's triangles, where they are in the world.
    struct Surface {
        /// The solid's bit.
        var bit: UInt8
        /// The geometry it was submitted as part of: several draws may make up one, as one with several materials.
        var geometry: Int
        var mesh: MeshBuffer
        var submeshIndex: Int
        var localToWorld: Q3Matrix4x4
    }

    enum Result {
        /// All of it is drawn, as it was.
        case whole
        /// What's drawn of it, in the surface's own space.
        case part(MeshBuffer)
        case nothing
    }

    private typealias Point = SIMD3<Double>

    private struct Plane {
        var normal: Point
        var distance: Double
        func height(_ p: Point) -> Double { dot(normal, p) - distance }
        var reversed: Plane { Plane(normal: -normal, distance: -distance) }
    }

    /// A triangle of a surface, and the solid it's part of.
    private struct Triangle {
        var surface: Int
        /// Its vertices in the surface's mesh, and in the world.
        var vertices: SIMD3<Int>
        var points: [Point]
        /// Facing out of its solid, whichever way it's wound.
        var plane: Plane
        var solid = 0
    }

    /// A point of a triangle, in the world and as shares of the triangle's own corners.
    private typealias Corner = (point: Point, shares: Point)

    /// A convex piece of a triangle.
    private struct Piece {
        var corners: [Corner]
        /// The solids behind it and in front of it.
        var behind: UInt8 = 0
        var front: UInt8 = 0
    }

    private let equation: UInt32
    private let surfaces: [Surface]
    private var triangles: [Triangle] = []
    private var solids: [Solid] = []
    /// How near to a plane is on it, from the solids' size and how far out single precision puts them.
    private var tolerance = 0.0

    /// What's drawn of each surface.
    static func cut(_ surfaces: [Surface], by equation: UInt32) -> [Result] {
        var cutter = Q3SolidCutter(surfaces, equation)
        cutter.makeSolids()
        return cutter.results()
    }

    private init(_ surfaces: [Surface], _ equation: UInt32) {
        self.surfaces = surfaces
        self.equation = equation
        var low = Point(repeating: .infinity), high = Point(repeating: -.infinity)
        var corners: [(surface: Int, vertices: SIMD3<Int>, points: [Point])] = []
        for (index, surface) in surfaces.enumerated() {
            let positions = surface.mesh.positions.map { Point(surface.localToWorld.transform($0)) }
            for t in surface.mesh.triangles(in: surface.mesh.submeshes[surface.submeshIndex]) {
                let points = [positions[t.x], positions[t.y], positions[t.z]]
                guard points.allSatisfy({ $0.x.isFinite && $0.y.isFinite && $0.z.isFinite }) else { continue }
                for p in points { low = min(low, p); high = max(high, p) }
                corners.append((index, t, points))
            }
        }
        guard !corners.isEmpty else { return }
        tolerance = max(2e-6 * (high - low).max() + 5e-7 * max(abs(low), abs(high)).max(), 1e-30)
        for (surface, vertices, points) in corners {
            let normal = cross(points[1] - points[0], points[2] - points[0])
            let length = dot(normal, normal).squareRoot()
            let longest = [points[1] - points[0], points[2] - points[1], points[0] - points[2]].map { dot($0, $0) }.max()!.squareRoot()
            // One with no height covers nothing, and has no plane to speak of.
            guard length > tolerance * longest else { continue }
            let unit = normal / length
            triangles.append(Triangle(surface: surface, vertices: vertices, points: points,
                                      plane: Plane(normal: unit, distance: dot(unit, points[0]))))
        }
    }

    // MARK: Solids

    /// A solid's bounds and its binary space partition: the planes of its faces, with the space in front of each and
    /// behind it divided further, down to space that's all outside or all inside.
    private struct Solid {
        static let outside: Int32 = -1, inside: Int32 = -2
        var bit: UInt8
        var low = Point(repeating: .infinity), high = Point(repeating: -.infinity)
        var planes: [Plane] = []
        var children: [(front: Int32, behind: Int32)] = []
    }

    /// A geometry that closes by itself is a solid; what's left of an ID's, such as a cylinder and the disks that
    /// close it, is one together. Solids that share an ID are inside it wherever any of them is.
    private mutating func makeSolids() {
        var geometries: [Int: [Int]] = [:]
        for (index, triangle) in triangles.enumerated() {
            geometries[surfaces[triangle.surface].geometry, default: []].append(index)
        }
        var open: [UInt8: [Int]] = [:]
        for (_, members) in geometries.sorted(by: { $0.key < $1.key }) {
            let bit = surfaces[triangles[members[0]].surface].bit
            let edges = edges(of: members)
            if edges.values.allSatisfy({ $0.count % 2 == 0 }) {
                addSolid(members, edges, bit)
            } else {
                open[bit, default: []] += members
            }
        }
        for (bit, members) in open.sorted(by: { $0.key < $1.key }) { addSolid(members, edges(of: members), bit) }
    }

    /// The triangles on each edge, by its ends, and whether they run from the lower to the higher.
    private typealias Edges = [SIMD2<Int>: [(member: Int, isForward: Bool)]]

    private func edges(of members: [Int]) -> Edges {
        // Corners closer than the tolerance are one.
        var cells: [SIMD3<Int64>: Int] = [:]
        var count = 0
        let size = 8 * tolerance
        func cell(_ p: Point) -> SIMD3<Int64> {
            let c = (p / size).rounded(.down)
            return SIMD3(Int64(c.x), Int64(c.y), Int64(c.z))
        }
        func corner(_ p: Point) -> Int {
            let low = cell(p - 2 * tolerance), high = cell(p + 2 * tolerance)
            for x in low.x...high.x {
                for y in low.y...high.y {
                    for z in low.z...high.z { if let known = cells[SIMD3(x, y, z)] { return known } }
                }
            }
            cells[cell(p)] = count
            count += 1
            return count - 1
        }
        var edges: Edges = [:]
        for (member, index) in members.enumerated() {
            let ends = triangles[index].points.map(corner)
            for side in 0..<3 {
                let from = ends[side], to = ends[(side + 1) % 3]
                guard from != to else { continue }
                edges[SIMD2(min(from, to), max(from, to)), default: []].append((member, from < to))
            }
        }
        return edges
    }

    private mutating func addSolid(_ members: [Int], _ edges: Edges, _ bit: UInt8) {
        // Faces next to each other that are wound opposite ways are turned to agree.
        var neighbors = [[(member: Int, agrees: Bool)]](repeating: [], count: members.count)
        for sides in edges.values where sides.count == 2 {
            let agrees = sides[0].isForward != sides[1].isForward
            neighbors[sides[0].member].append((sides[1].member, agrees))
            neighbors[sides[1].member].append((sides[0].member, agrees))
        }
        var solid = Solid(bit: bit)
        for index in members {
            for p in triangles[index].points { solid.low = min(solid.low, p); solid.high = max(solid.high, p) }
        }
        let center = (solid.low + solid.high) / 2
        // Six times the volume of the pyramid from the middle to the triangle, as it's wound.
        func volume(_ member: Int) -> Double {
            let p = triangles[members[member]].points
            return dot(p[0] - center, cross(p[1] - center, p[2] - center))
        }
        var isReversed = [Bool?](repeating: nil, count: members.count)
        for start in members.indices where isReversed[start] == nil {
            isReversed[start] = false
            var group = [start], next = 0
            while next < group.count {
                let member = group[next]
                next += 1
                for neighbor in neighbors[member] where isReversed[neighbor.member] == nil {
                    isReversed[neighbor.member] = isReversed[member]! != !neighbor.agrees
                    group.append(neighbor.member)
                }
            }
            // Once any are turned, which way is out is for the volume they enclose to say. A part that agreed already
            // is left: facing in, it may be a hollow.
            if group.contains(where: { isReversed[$0]! }),
               group.reduce(0, { $0 + (isReversed[$1]! ? -volume($1) : volume($1)) }) < 0 {
                for member in group { isReversed[member]!.toggle() }
            }
        }
        // A solid wound inside out, as by a transform that mirrors it.
        let isInsideOut = members.indices.reduce(0) { $0 + (isReversed[$1]! ? -volume($1) : volume($1)) } < 0
        for (member, index) in members.enumerated() {
            triangles[index].solid = solids.count
            if isReversed[member]! != isInsideOut {
                triangles[index].plane = triangles[index].plane.reversed
            }
        }
        partition(members.map { ($0, Piece(corners: triangles[$0].points.map { ($0, .zero) })) }, &solid)
        solids.append(solid)
    }

    /// Divides space by the faces' planes, and where there are many, first in halves with as many in each: a curved
    /// solid's planes have all its faces behind them, and would leave every one to be gone through in turn. A half
    /// always has faces in it, so it's a face's plane that says what's outside.
    private func partition(_ faces: [(triangle: Int, piece: Piece)], _ solid: inout Solid) {
        guard !faces.isEmpty else { return }
        var waiting = [(faces: faces, parent: -1, isFront: false)]
        while let (faces, parent, isFront) = waiting.popLast() {
            let plane = halfway(faces) ?? triangles[faces[divider(faces)].triangle].plane
            let node = solid.planes.count
            solid.planes.append(plane)
            solid.children.append((Solid.outside, Solid.inside))
            if parent >= 0 {
                if isFront { solid.children[parent].front = Int32(node) } else { solid.children[parent].behind = Int32(node) }
            }
            var front: [(Int, Piece)] = [], behind: [(Int, Piece)] = []
            for face in faces {
                let (before, after, isOn) = split(face.piece, by: plane)
                if isOn { continue }
                if let before { front.append((face.triangle, before)) }
                if let after { behind.append((face.triangle, after)) }
            }
            if !front.isEmpty { waiting.append((front, node, true)) }
            if !behind.isEmpty { waiting.append((behind, node, false)) }
        }
    }

    /// A plane across the faces' longest way with about as many of them on each side; nil for a few, or when too many
    /// cross it to be worth it.
    private func halfway(_ faces: [(triangle: Int, piece: Piece)]) -> Plane? {
        guard faces.count > 12 else { return nil }
        let middles = faces.map { $0.piece.corners.reduce(Point.zero) { $0 + $1.point } / Double($0.piece.corners.count) }
        let extent = middles.reduce(middles[0], max) - middles.reduce(middles[0], min)
        let axis = extent.x >= extent.y && extent.x >= extent.z ? 0 : extent.y >= extent.z ? 1 : 2
        var normal = Point.zero
        normal[axis] = 1
        let plane = Plane(normal: normal, distance: middles.map { $0[axis] }.sorted()[middles.count / 2])
        var front = 0, behind = 0
        for face in faces {
            if face.piece.corners.contains(where: { plane.height($0.point) > tolerance }) { front += 1 }
            if face.piece.corners.contains(where: { plane.height($0.point) < -tolerance }) { behind += 1 }
        }
        return front > 0 && behind > 0 && max(front, behind) * 4 < faces.count * 3 ? plane : nil
    }

    /// The face whose plane divides the others best, of a few: cutting few of them, and leaving as many each side.
    private func divider(_ faces: [(triangle: Int, piece: Piece)]) -> Int {
        var best = 0, bestCost = Int.max
        for candidate in stride(from: 0, to: faces.count, by: max(faces.count / 5, 1)) {
            let plane = triangles[faces[candidate].triangle].plane
            var front = 0, behind = 0, cut = 0
            for face in faces {
                var isFront = false, isBehind = false
                for corner in face.piece.corners {
                    let height = plane.height(corner.point)
                    if height > tolerance { isFront = true } else if height < -tolerance { isBehind = true }
                }
                if isFront && isBehind { cut += 1 } else if isFront { front += 1 } else if isBehind { behind += 1 }
            }
            // Nothing in front, as of every face of a convex solid: no other would do better.
            if front == 0 && cut == 0 { return candidate }
            let cost = 4 * cut + abs(front - behind)
            if cost < bestCost { (best, bestCost) = (candidate, cost) }
        }
        return best
    }

    /// The parts of a piece in front of a plane and behind it, or neither when it's on the plane.
    private func split(_ piece: Piece, by plane: Plane) -> (front: Piece?, behind: Piece?, isOn: Bool) {
        let heights = piece.corners.map { plane.height($0.point) }
        let isFront = heights.contains { $0 > tolerance }, isBehind = heights.contains { $0 < -tolerance }
        guard isFront && isBehind else { return (isFront ? piece : nil, isBehind ? piece : nil, !isFront && !isBehind) }
        var front = piece, behind = piece
        front.corners = []
        behind.corners = []
        for (i, corner) in piece.corners.enumerated() {
            let j = (i + 1) % piece.corners.count
            if heights[i] >= -tolerance { front.corners.append(corner) }
            if heights[i] <= tolerance { behind.corners.append(corner) }
            guard heights[i] > tolerance && heights[j] < -tolerance || heights[i] < -tolerance && heights[j] > tolerance else { continue }
            // From the front to the back, whichever way round the edge is, for the faces either side to meet there.
            let (a, b) = heights[i] > 0 ? (i, j) : (j, i)
            let t = heights[a] / (heights[a] - heights[b])
            let from = piece.corners[a], to = piece.corners[b]
            let new = (point: from.point + (to.point - from.point) * t, shares: from.shares + (to.shares - from.shares) * t)
            front.corners.append(new)
            behind.corners.append(new)
        }
        return (front.corners.count >= 3 ? front : nil, behind.corners.count >= 3 ? behind : nil, false)
    }

    // MARK: Cutting

    /// The parts of a piece each side of a solid's surface, and whether the space behind each, as `normal` faces, and
    /// in front of it are inside the solid: both or neither, but for a part on the solid's surface.
    private func locate(_ piece: Piece, _ normal: Point, in solid: Solid, from root: Int32 = 0)
        -> [(piece: Piece, isBehind: Bool, isFront: Bool)] {
        var found: [(Piece, Bool, Bool)] = []
        var waiting = [(piece, root)]
        while let (piece, node) = waiting.popLast() {
            guard node >= 0 else {
                found.append((piece, node == Solid.inside, node == Solid.inside))
                continue
            }
            let plane = solid.planes[Int(node)], children = solid.children[Int(node)]
            let (front, behind, isOn) = split(piece, by: plane)
            if isOn {
                // What's on each side of the plane is for that side's space to say.
                let faces = dot(plane.normal, normal) > 0
                for (part, _, isOutward) in locate(piece, plane.normal, in: solid, from: children.front) {
                    for (part, isInward, _) in locate(part, plane.normal, in: solid, from: children.behind) {
                        found.append(faces ? (part, isInward, isOutward) : (part, isOutward, isInward))
                    }
                }
                continue
            }
            if let front { waiting.append((front, children.front)) }
            if let behind { waiting.append((behind, children.behind)) }
        }
        return found
    }

    /// What becomes of a triangle's piece.
    private enum Fate { case kept, turned, dropped }

    private func fate(_ piece: Piece) -> Fate {
        switch (equation >> UInt32(piece.behind) & 1 == 1, equation >> UInt32(piece.front) & 1 == 1) {
        case (true, false): .kept
        case (false, true): .turned
        case (true, true), (false, false): .dropped
        }
    }

    /// A triangle's pieces with what becomes of each; one piece, when the same becomes of them all.
    private func cut(_ triangle: Triangle) -> [(piece: Piece, fate: Fate)] {
        let low = min(min(triangle.points[0], triangle.points[1]), triangle.points[2]) - tolerance
        let high = max(max(triangle.points[0], triangle.points[1]), triangle.points[2]) + tolerance
        let whole = Piece(corners: [(triangle.points[0], Point(1, 0, 0)), (triangle.points[1], Point(0, 1, 0)), (triangle.points[2], Point(0, 0, 1))],
                          behind: solids[triangle.solid].bit)
        var pieces = [whole]
        var covered: [Bool] = [false]
        for (index, solid) in solids.enumerated() where index != triangle.solid {
            guard low.x <= solid.high.x, low.y <= solid.high.y, low.z <= solid.high.z,
                  high.x >= solid.low.x, high.y >= solid.low.y, high.z >= solid.low.z else { continue }
            var next: [Piece] = [], nextCovered: [Bool] = []
            for (piece, isCovered) in zip(pieces, covered) {
                var parts = locate(piece, triangle.plane.normal, in: solid)
                // One that's all in the same place needn't have been cut.
                if let first = parts.first, parts.allSatisfy({ $0.isBehind == first.isBehind && $0.isFront == first.isFront }) {
                    parts = [(piece, first.isBehind, first.isFront)]
                }
                for (part, isBehind, isFront) in parts {
                    var part = part
                    if isBehind { part.behind |= solid.bit }
                    if isFront { part.front |= solid.bit }
                    next.append(part)
                    nextCovered.append(isCovered || isBehind != isFront && index < triangle.solid)
                }
            }
            (pieces, covered) = (next, nextCovered)
        }
        let fates = zip(pieces, covered).map { $1 ? .dropped : fate($0) }
        if let first = fates.first, fates.allSatisfy({ $0 == first }) { return [(whole, first)] }
        return Array(zip(pieces, fates)).map { ($0, $1) }
    }

    /// A side of a geometry's triangles, from whichever of its ends comes first.
    private struct Side: Hashable {
        var geometry: Int
        var start: Point
        var end: Point
        var length: Double { dot(end - start, end - start).squareRoot() }
    }

    /// The side from a triangle's corner to the next, and whether it starts from that corner.
    private func side(_ corner: Int, of triangle: Triangle) -> (side: Side, isForward: Bool) {
        let a = triangle.points[corner], b = triangle.points[(corner + 1) % 3]
        let isForward = (a.x, a.y, a.z) < (b.x, b.y, b.z)
        return (Side(geometry: surfaces[triangle.surface].geometry, start: isForward ? a : b, end: isForward ? b : a), isForward)
    }

    /// Where triangles' cuts come to their sides, as the side's start's share, for the triangles on both sides of each.
    private func sideCuts(_ cuts: [[(piece: Piece, fate: Fate)]]) -> [Side: [Double]] {
        var found: [Side: [Double]] = [:]
        for (triangle, pieces) in zip(triangles, cuts) where pieces.count > 1 {
            for (piece, fate) in pieces where fate != .dropped {
                for corner in piece.corners {
                    for i in 0..<3 where corner.shares[(i + 2) % 3] == 0 {
                        let (side, isForward) = side(i, of: triangle)
                        let share = corner.shares[isForward ? i : (i + 1) % 3], near = 2 * tolerance / side.length
                        guard share > near, share < 1 - near else { continue }
                        if !found[side, default: []].contains(where: { Swift.abs($0 - share) <= near }) {
                            found[side, default: []].append(share)
                        }
                    }
                }
            }
        }
        return found
    }

    /// The outlines of a triangle's pieces that are drawn, with a corner wherever another piece or the triangle next to
    /// it has one, the same to the last bit.
    private func outlines(_ triangle: Triangle, _ pieces: [(piece: Piece, fate: Fate)], _ sideCuts: [Side: [Double]])
        -> [(corners: [Corner], isTurned: Bool)] {
        var known: [Corner] = [(triangle.points[0], Point(1, 0, 0)), (triangle.points[1], Point(0, 1, 0)), (triangle.points[2], Point(0, 0, 1))]
        for i in 0..<3 {
            let (side, isForward) = side(i, of: triangle)
            for share in sideCuts[side] ?? [] {
                var shares = Point.zero
                shares[isForward ? i : (i + 1) % 3] = share
                shares[isForward ? (i + 1) % 3 : i] = 1 - share
                known.append((side.start * share + side.end * (1 - share), shares))
            }
        }
        if pieces.count == 1 && known.count == 3 {
            return pieces[0].fate == .dropped ? [] : [(known, pieces[0].fate == .turned)]
        }
        let near = 3 * tolerance
        let drawn = pieces.filter { $0.fate != .dropped }.map { piece, fate in
            var outline: [Int] = []
            for corner in piece.corners {
                let index = known.firstIndex { dot($0.point - corner.point, $0.point - corner.point) <= near * near } ?? known.count
                if index == known.count { known.append(corner) }
                if outline.last != index { outline.append(index) }
            }
            if outline.count > 1, outline.first == outline.last { outline.removeLast() }
            return (outline: outline, isTurned: fate == .turned)
        }
        return drawn.compactMap { outline, isTurned in
            guard outline.count >= 3 else { return nil }
            var corners: [Corner] = []
            for (i, from) in outline.enumerated() {
                let to = outline[(i + 1) % outline.count]
                let start = known[from].point, along = known[to].point - start
                let length = dot(along, along).squareRoot()
                corners.append(known[from])
                corners += known.indices.compactMap { index -> (distance: Double, corner: Corner)? in
                    guard index != from, index != to else { return nil }
                    let offset = known[index].point - start
                    let distance = dot(offset, along) / length, aside = offset - along * (distance / length)
                    guard distance > 0, distance < length, dot(aside, aside) <= near * near else { return nil }
                    return (distance, known[index])
                }.sorted { $0.distance < $1.distance }.map(\.corner)
            }
            return (corners, isTurned)
        }
    }

    private func results() -> [Result] {
        let cuts = triangles.map(cut), sideCuts = sideCuts(cuts)
        var isWhole = [Bool](repeating: true, count: surfaces.count)
        // Each surface's new corners, three to a triangle.
        var corners = [[(vertices: SIMD3<Int>, shares: Point, isTurned: Bool)]](repeating: [], count: surfaces.count)
        for (triangle, pieces) in zip(triangles, cuts) {
            if pieces.count != 1 || pieces[0].fate != .kept { isWhole[triangle.surface] = false }
            for (outline, isTurned) in outlines(triangle, pieces, sideCuts) {
                // One left whole, next to another draw's that's cut.
                if outline.count > 3 { isWhole[triangle.surface] = false }
                for i in 1 ..< outline.count - 1 {
                    for corner in isTurned ? [0, i + 1, i] : [0, i, i + 1] {
                        corners[triangle.surface].append((triangle.vertices, outline[corner].shares, isTurned))
                    }
                }
            }
        }
        return surfaces.indices.map { index in
            if isWhole[index] { return .whole }
            return corners[index].isEmpty ? .nothing : .part(Self.mesh(surfaces[index].mesh, corners[index]))
        }
    }

    /// A mesh of triangles with corners at shares of a mesh's own, with the normals of those turned round reversed.
    private static func mesh(_ mesh: MeshBuffer, _ corners: [(vertices: SIMD3<Int>, shares: Point, isTurned: Bool)]) -> MeshBuffer {
        let streams = mesh.streams.map { stream in
            let count = stream.componentCount
            var data: [Float] = []
            data.reserveCapacity(corners.count * count)
            for corner in corners {
                let a = corner.vertices.x * count, b = corner.vertices.y * count, c = corner.vertices.z * count
                let sign: Float = corner.isTurned && stream.semantic == .normal ? -1 : 1
                let shares = SIMD3<Float>(corner.shares)
                for i in 0..<count {
                    data.append(sign * (stream.data[a + i] * shares.x + stream.data[b + i] * shares.y + stream.data[c + i] * shares.z))
                }
            }
            return VertexStream(semantic: stream.semantic, componentCount: count, data: data)
        }
        return MeshBuffer(vertexCount: corners.count, streams: streams,
                          submeshes: [Submesh(primitive: .triangles, range: 0..<corners.count, materialIndex: 0)])
    }
}

private func dot(_ a: SIMD3<Double>, _ b: SIMD3<Double>) -> Double { (a * b).sum() }
private func cross(_ a: SIMD3<Double>, _ b: SIMD3<Double>) -> SIMD3<Double> {
    SIMD3(a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x)
}
private func min(_ a: SIMD3<Double>, _ b: SIMD3<Double>) -> SIMD3<Double> { a.replacing(with: b, where: b .< a) }
private func max(_ a: SIMD3<Double>, _ b: SIMD3<Double>) -> SIMD3<Double> { a.replacing(with: b, where: b .> a) }
private func abs(_ a: SIMD3<Double>) -> SIMD3<Double> { a.replacing(with: -a, where: a .< 0) }

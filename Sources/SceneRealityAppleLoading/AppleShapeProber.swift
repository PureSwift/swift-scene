#if os(macOS) || os(iOS) || os(visionOS)
import Foundation
import RealityKit
import SceneCore
import SceneRealityPhysics

/// Finds out what RealityKit doesn't say of shapes and animations, by casting rays at them and playing them in a
/// renderer that never draws.
@available(macOS 15, iOS 18, macCatalyst 18, visionOS 2, *)
@MainActor
final class AppleShapeProber {

    private let renderer = try? RealityRenderer()
    private let target = RealityKit.Entity()

    init() { renderer?.entities.append(target) }

    // MARK: Timing

    /// How far an animation has gone from its first value to its last at each of 32 even steps; nil if it moves
    /// nothing that can be seen.
    func progress<Value>(of source: RealityKit.FromToByAnimation<Value>) -> [Float]? {
        guard let renderer, source.duration > 0, source.duration.isFinite,
              let resource = try? RealityKit.AnimationResource.generate(with: source) else { return nil }
        // The entities it names, for it to find, and the last is what moves.
        let root = RealityKit.Entity()
        var moved = root
        if case .path(let path) = source.bindTarget {
            for case .entity(let name) in path.parts {
                let child = RealityKit.Entity()
                child.name = name
                moved.addChild(child)
                moved = child
            }
        }
        moved.components.set(RealityKit.OpacityComponent(opacity: 0.5))
        renderer.entities.append(root)
        defer { root.removeFromParent() }
        let isOpacity = Value.self is Float.Type
        root.playAnimation(resource)
        var poses: [(RealityKit.Transform, Float)] = []
        for _ in 0...32 {
            guard (try? renderer.update(source.duration / 32)) != nil else { return nil }
            poses.append((moved.transform, moved.components[RealityKit.OpacityComponent.self]?.opacity ?? 0))
        }
        guard let first = poses.first, let last = poses.last else { return nil }
        if isOpacity { return abs(last.1 - first.1) < 1e-4 ? nil : poses.map { ($0.1 - first.1) / (last.1 - first.1) } }
        let shift = last.0.translation - first.0.translation, growth = last.0.scale - first.0.scale
        let length = simd_length_squared(shift) + simd_length_squared(growth)
        if length > 1e-8 {
            return poses.map { (simd_dot($0.0.translation - first.0.translation, shift) + simd_dot($0.0.scale - first.0.scale, growth)) / length }
        }
        func angle(_ rotation: simd_quatf) -> Float {
            let turn = rotation * first.0.rotation.inverse
            return 2 * atan2(simd_length(turn.imag), abs(turn.real))
        }
        let whole = angle(last.0.rotation)
        return whole < 1e-3 ? nil : poses.map { angle($0.0.rotation) / whole }
    }

    // MARK: Shapes

    private struct Hit {
        var position: SIMD3<Float>
        var normal: SIMD3<Float>
        var face: Int?
        var uv: SIMD2<Float>
    }

    private func cast(from origin: SIMD3<Float>, toward direction: SIMD3<Float>, _ length: Float) -> Hit? {
        target.scene?.raycast(origin: origin, direction: direction, length: length, query: .nearest).first.map {
            Hit(position: $0.position, normal: $0.normal, face: $0.triangleHit?.faceIndex, uv: $0.triangleHit?.uv ?? .zero)
        }
    }

    /// A shape like one of RealityKit's, which gives only its bounds: found by casting rays at it. Whether it's all
    /// there comes with it; if not, it's the box around it.
    func shape(_ source: RealityKit.ShapeResource) -> (SceneRealityPhysics.ShapeResource, isWhole: Bool) {
        let bounds = source.bounds
        let box = SceneRealityPhysics.ShapeResource.generateBox(size: bounds.extents).offsetBy(translation: bounds.center)
        let reach = simd_length(bounds.extents)
        guard let renderer, reach > 0, reach.isFinite else { return (box, false) }
        target.components.set(RealityKit.CollisionComponent(shapes: [source]))
        defer { target.components.remove(RealityKit.CollisionComponent.self) }
        guard (try? renderer.update(1.0 / 60)) != nil else { return (box, false) }

        // A grid of rays from each side.
        var hits: [Hit] = []
        let count = 12
        for axis in 0..<3 {
            let u = (axis + 1) % 3, v = (axis + 2) % 3
            for side: Float in [-1, 1] {
                for i in 0..<count {
                    for j in 0..<count {
                        var origin = bounds.center, direction = SIMD3<Float>()
                        origin[axis] += side * (bounds.extents[axis] / 2 + reach * 0.1)
                        // A little off the middle and edges, where a ray could slip between faces.
                        origin[u] += bounds.extents[u] * ((Float(i) + 0.483) / Float(count) - 0.5)
                        origin[v] += bounds.extents[v] * ((Float(j) + 0.513) / Float(count) - 0.5)
                        direction[axis] = -side
                        if let hit = cast(from: origin, toward: direction, bounds.extents[axis] + reach * 0.2) { hits.append(hit) }
                    }
                }
            }
        }
        guard !hits.isEmpty else { return (box, false) }
        if hits.contains(where: { $0.face != nil }) { return mesh(hits, reach).map { ($0, true) } ?? (box, false) }
        if let round = capsule(hits, reach) { return (round, true) }
        return hull(hits, bounds, reach).map { ($0, true) } ?? (box, false)
    }

    /// A sphere or capsule through hits: what's left of each, once a radius along its normal is taken off, is on one
    /// line.
    private func capsule(_ hits: [Hit], _ reach: Float) -> SceneRealityPhysics.ShapeResource? {
        /// The line through what's left with a radius, and how far off it they are.
        func line(_ radius: Float) -> (middle: SIMD3<Float>, axis: SIMD3<Float>, half: Float, error: Float) {
            let points = hits.map { $0.position - $0.normal * radius }
            // The two farthest apart, near enough, give the line: a segment's ends hold many of them.
            func farthest(from point: SIMD3<Float>) -> SIMD3<Float> { points.max { simd_distance_squared($0, point) < simd_distance_squared($1, point) }! }
            let a = farthest(from: points[0]), b = farthest(from: a), length = simd_distance(a, b)
            let axis = length > reach * 1e-3 ? (b - a) / length : SIMD3(0, 1, 0)
            let middle = (a + b) / 2
            let error = points.map { point in
                let away = point - middle
                return length > reach * 1e-3 ? simd_length(away - simd_dot(away, axis) * axis) : simd_length(away)
            }.max()!
            return (middle, axis, length > reach * 1e-3 ? length / 2 : 0, error)
        }
        // Two hits whose normals are far apart give where to look: none of a capsule is wider than its bounds.
        var low: Float = 0, high = reach / 2
        for _ in 0..<60 {
            let a = low + (high - low) / 3, b = high - (high - low) / 3
            if line(a).error < line(b).error { high = b } else { low = a }
        }
        let radius = (low + high) / 2, found = line(radius)
        guard radius > reach * 1e-3, found.error < reach * 1e-3 else { return nil }
        if found.half == 0 { return .generateSphere(radius: radius).offsetBy(translation: found.middle) }
        // Standing up where it can be, as it was most likely made.
        let axis = found.axis.y < 0 ? -found.axis : found.axis
        return .generateCapsule(height: 2 * (found.half + radius), radius: radius)
            .offsetBy(rotation: simd_quatf(from: [0, 1, 0], to: axis), translation: found.middle)
    }

    // MARK: Hulls

    /// A convex shape, cut from a box around it by the planes that rays toward its corners hit, until they're where the
    /// rays do.
    private func hull(_ hits: [Hit], _ bounds: RealityKit.BoundingBox, _ reach: Float) -> SceneRealityPhysics.ShapeResource? {
        // Between where a ray goes in and where one coming the other way does is inside.
        var inside: SIMD3<Float>?, depth: Float = 0
        for hit in hits.enumerated() where hit.offset % 7 == 0 {
            guard let back = cast(from: hit.element.position - hit.element.normal * reach * 1.5, toward: hit.element.normal, reach * 1.6) else { continue }
            let through = simd_distance(back.position, hit.element.position)
            if through > depth { (inside, depth) = ((back.position + hit.element.position) / 2, through) }
        }
        guard let inside, depth > reach * 1e-5 else { return nil }
        let near = reach * 1e-4
        var solid = CutSolid(center: bounds.center, extents: bounds.extents + reach * 0.02)
        for hit in hits { solid.cut(normal: hit.normal, through: hit.position, near) }
        var casts = 0
        while let corner = solid.corners(near).first(where: { !solid.confirmed.contains(CutSolid.key($0, near)) }) {
            casts += 1
            guard casts < 4000, solid.faces.count < 600 else { return nil }
            let direction = simd_normalize(inside - corner)
            guard let hit = cast(from: corner - direction * reach * 0.2, toward: direction, simd_distance(inside, corner) + reach * 0.2),
                  simd_distance(hit.position, corner) > near * 3, solid.cut(normal: hit.normal, through: hit.position, near) else {
                solid.confirmed.insert(CutSolid.key(corner, near))
                continue
            }
        }
        let corners = solid.corners(near)
        guard corners.count >= 4 else { return nil }
        return turnedBox(solid, corners, near) ?? .generateConvex(from: corners)
    }

    /// The box a solid is, if it has a box's six faces.
    private func turnedBox(_ solid: CutSolid, _ corners: [SIMD3<Float>], _ near: Float) -> SceneRealityPhysics.ShapeResource? {
        guard corners.count == 8, solid.faces.count == 6 else { return nil }
        var axes: [SIMD3<Float>] = []
        for face in solid.faces where !axes.contains(where: { abs(simd_dot($0, face.normal)) > 0.999 }) { axes.append(face.normal) }
        guard axes.count == 3, abs(simd_dot(axes[0], axes[1])) < 1e-3, abs(simd_dot(axes[1], axes[2])) < 1e-3,
              abs(simd_dot(axes[0], axes[2])) < 1e-3 else { return nil }
        // Each axis along the side it's nearest, so that a box that isn't turned has no turn.
        var sorted = [SIMD3<Float>](repeating: .zero, count: 3)
        for side in 0..<3 {
            let nearest = axes.indices.max { abs(axes[$0][side]) < abs(axes[$1][side]) }!
            sorted[side] = axes[nearest][side] < 0 ? -axes[nearest] : axes[nearest]
            axes.remove(at: nearest)
        }
        if simd_dot(simd_cross(sorted[0], sorted[1]), sorted[2]) < 0 { sorted[2] = -sorted[2] }
        let spans = sorted.map { axis in corners.map { simd_dot($0, axis) } }.map { ($0.min()!, $0.max()!) }
        let size = SIMD3(spans[0].1 - spans[0].0, spans[1].1 - spans[1].0, spans[2].1 - spans[2].0)
        let center = zip(sorted, spans).reduce(SIMD3<Float>()) { $0 + $1.0 * ($1.1.0 + $1.1.1) / 2 }
        return .generateBox(size: size)
            .offsetBy(rotation: simd_quatf(simd_float3x3(sorted[0], sorted[1], sorted[2])).normalized, translation: center)
    }

    // MARK: Meshes

    /// A mesh's triangles: each from three hits on it, which say how far along its sides they are, then those beside
    /// it from rays around its sides.
    private func mesh(_ hits: [Hit], _ reach: Float) -> SceneRealityPhysics.ShapeResource? {
        var triangles: [Int: [SIMD3<Float>]] = [:]
        var waiting = hits.filter { $0.face != nil }

        /// The triangle that three hits give, if they're apart.
        func solve(_ hits: [Hit]) -> [SIMD3<Float>]? {
            let a = hits[1].uv - hits[0].uv, b = hits[2].uv - hits[0].uv
            let area = a.x * b.y - a.y * b.x
            guard abs(area) > 1e-7 else { return nil }
            let p = hits[1].position - hits[0].position, q = hits[2].position - hits[0].position
            let alongU = (p * b.y - q * a.y) / area, alongV = (q * a.x - p * b.x) / area
            let corner = hits[0].position - alongU * hits[0].uv.x - alongV * hits[0].uv.y
            return [corner, corner + alongU, corner + alongV]
        }
        func triangle(at hit: Hit) -> [SIMD3<Float>]? {
            let side = simd_normalize(simd_cross(hit.normal, abs(hit.normal.x) < 0.7 ? [1, 0, 0] : [0, 1, 0])), other = simd_cross(hit.normal, side)
            /// A hit on the same triangle, from close above a point on it.
            func beside(_ point: SIMD3<Float>) -> Hit? {
                let above = reach * 1e-3
                let found = cast(from: point + hit.normal * above, toward: -hit.normal, above * 2)
                return found?.face == hit.face ? found : nil
            }
            var size = reach * 0.1
            while size > reach * 1e-5 {
                let around = (0..<8).compactMap { step -> Hit? in
                    let angle = Float(step) * .pi / 4 + 0.2
                    return beside(hit.position + (side * cos(angle) + other * sin(angle)) * size)
                }
                if around.count >= 2, let rough = around.indices.dropFirst().lazy.compactMap({ solve([hit, around[0], around[$0]]) }).first {
                    // Again from near its corners, where what the hits are off by counts for least.
                    let places: [SIMD3<Float>] = [[0.9, 0.05, 0.05], [0.05, 0.9, 0.05], [0.05, 0.05, 0.9]]
                    let spread = places.compactMap { beside(rough[0] * $0.x + rough[1] * $0.y + rough[2] * $0.z) }
                    return spread.count == 3 ? solve(spread) ?? rough : rough
                }
                size /= 2
            }
            return nil
        }
        while let hit = waiting.popLast() {
            guard let face = hit.face, triangles[face] == nil, let corners = triangle(at: hit) else { continue }
            guard triangles.count < 100_000 else { return nil }
            triangles[face] = corners
            let middle = (corners[0] + corners[1] + corners[2]) / 3
            for index in 0..<3 {
                let start = corners[index], end = corners[(index + 1) % 3], along = end - start
                guard simd_length(along) > 0 else { continue }
                // A ring of short rays around the side: whatever else ends on it crosses one.
                let center = (start + end) / 2, axis = simd_normalize(along)
                var out = middle - center
                out -= simd_dot(out, axis) * axis
                let radius = min(simd_length(out), reach * 0.01) * 0.3
                guard radius > 0 else { continue }
                let first = simd_normalize(out), second = simd_cross(axis, first)
                func ring(_ step: Int) -> SIMD3<Float> {
                    let angle = (Float(step) + 0.5) * .pi / 6
                    return center + (first * cos(angle) + second * sin(angle)) * radius
                }
                for step in 0..<12 {
                    let from = ring(step), chord = ring(step + 1) - from, length = simd_length(chord)
                    if let other = cast(from: from, toward: chord / length, length), other.face != nil, triangles[other.face!] == nil { waiting.append(other) }
                }
            }
        }
        // Faces are numbered from 0, so a gap is one that wasn't found.
        guard let last = triangles.keys.max(), triangles.count == last + 1 else { return nil }
        var positions: [SIMD3<Float>] = [], places: [SIMD3<Int32>: UInt32] = [:], indices: [UInt32] = []
        for face in 0...last {
            for corner in triangles[face]! {
                let cell = SIMD3<Int32>((corner / (reach * 1e-3)).rounded(.toNearestOrEven))
                var found: UInt32?
                search: for x in -1...1 {
                    for y in -1...1 {
                        for z in -1...1 {
                            guard let place = places[cell &+ SIMD3(Int32(x), Int32(y), Int32(z))],
                                  simd_distance(positions[Int(place)], corner) < reach * 2e-4 else { continue }
                            found = place
                            break search
                        }
                    }
                }
                if found == nil {
                    found = UInt32(positions.count)
                    places[cell] = found
                    positions.append(corner)
                }
                indices.append(found!)
            }
        }
        return .staticMesh(positions: positions, indices: indices)
    }
}

/// A solid with flat faces, cut from a box by planes.
struct CutSolid {

    struct Face {
        var normal: SIMD3<Float>
        var points: [SIMD3<Float>]
    }

    private(set) var faces: [Face] = []
    /// Corners known to be the shape's, by where they are.
    var confirmed: Set<SIMD3<Int32>> = []

    init(center: SIMD3<Float>, extents: SIMD3<Float>) {
        for axis in 0..<3 {
            for side: Float in [-1, 1] {
                var normal = SIMD3<Float>()
                normal[axis] = side
                let u = (axis + 1) % 3, v = (axis + 2) % 3
                faces.append(Face(normal: normal, points: [(-1, -1), (1, -1), (1, 1), (-1, 1)].map { (a: Float, b: Float) in
                    var point = SIMD3<Float>()
                    point[axis] = side
                    point[u] = a
                    point[v] = b
                    return center + point * extents / 2
                }))
            }
        }
    }

    static func key(_ point: SIMD3<Float>, _ near: Float) -> SIMD3<Int32> { SIMD3<Int32>((point / near).rounded(.toNearestOrEven)) }

    /// Its corners, each once.
    func corners(_ near: Float) -> [SIMD3<Float>] {
        var found: [SIMD3<Float>] = []
        for point in faces.flatMap(\.points) where !found.contains(where: { simd_distance($0, point) < near }) { found.append(point) }
        return found
    }

    /// Takes off what's in front of a plane; false if nothing is.
    @discardableResult
    mutating func cut(normal: SIMD3<Float>, through point: SIMD3<Float>, _ near: Float) -> Bool {
        func height(_ corner: SIMD3<Float>) -> Float { simd_dot(corner - point, normal) }
        guard faces.contains(where: { $0.points.contains { height($0) > near } }) else { return false }
        var section: [SIMD3<Float>] = []
        faces = faces.compactMap { face in
            var kept: [SIMD3<Float>] = []
            for (index, start) in face.points.enumerated() {
                let end = face.points[(index + 1) % face.points.count], a = height(start), b = height(end)
                if a <= near {
                    kept.append(start)
                    if a > -near { section.append(start) }
                }
                if (a < -near && b > near) || (a > near && b < -near) {
                    let crossing = start + (end - start) * (a / (a - b))
                    kept.append(crossing)
                    section.append(crossing)
                }
            }
            return kept.count >= 3 ? Face(normal: face.normal, points: kept) : nil
        }
        // The cut's own face, its corners in order around it.
        var ring: [SIMD3<Float>] = []
        for corner in section where !ring.contains(where: { simd_distance($0, corner) < near * 0.5 }) { ring.append(corner) }
        guard ring.count >= 3 else { return true }
        let middle = ring.reduce(SIMD3<Float>(), +) / Float(ring.count)
        let first = simd_normalize(ring[0] - middle), second = simd_cross(normal, first)
        ring.sort { atan2(simd_dot($0 - middle, second), simd_dot($0 - middle, first)) < atan2(simd_dot($1 - middle, second), simd_dot($1 - middle, first)) }
        faces.append(Face(normal: normal, points: ring))
        return true
    }
}
#endif

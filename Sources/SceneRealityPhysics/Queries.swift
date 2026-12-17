import Physics3D
import Foundation
import SceneCore
@_spi(SceneRealityEngine) import SceneReality

/// What a cast met, as Box3D gave it.
private final class CastCollector {
    struct Hit {
        var shape: b3ShapeId
        var point: SIMD3<Float>
        var normal: SIMD3<Float>
        var fraction: Float
        var triangle: Int32
    }

    let query: CollisionCastQueryType
    /// The sensor twins of shapes, which casts pass over.
    let twins: [ShapeKey: PhysicsSimulation.ShapeOwner]
    var hits: [Hit] = []

    init(query: CollisionCastQueryType, twins: [ShapeKey: PhysicsSimulation.ShapeOwner]) {
        self.query = query
        self.twins = twins
    }
}

/// Box3D's answer to each shape a cast meets: go on to the end for every shape, clip to it for the nearest, or stop.
private func collectHit(_ shape: b3ShapeId, _ point: b3Vec3, _ normal: b3Vec3, _ fraction: Float, _ material: UInt64,
                        _ triangle: Int32, _ child: Int32, _ context: UnsafeMutableRawPointer?) -> Float {
    let collector = Unmanaged<CastCollector>.fromOpaque(context!).takeUnretainedValue()
    guard collector.twins[ShapeKey(shape)] == nil else { return -1 }
    collector.hits.append(.init(shape: shape, point: SIMD3(point), normal: SIMD3(normal), fraction: fraction,
                                triangle: triangle))
    switch collector.query {
    case .all: return 1
    case .nearest: return fraction
    case .any: return 0
    }
}

extension PhysicsSimulation {

    /// A query filter that meets the shapes in a group of the mask.
    static func queryFilter(mask: CollisionGroup) -> b3QueryFilter {
        var filter = b3DefaultQueryFilter()
        filter.categoryBits = .max
        filter.maskBits = UInt64(mask.rawValue)
        return filter
    }

    /// Casts a ray or a shape from a world position along a translation, and gives the hits nearest first, in the
    /// world's space.
    func cast(from start: SIMD3<Float>, translation way: SIMD3<Float>, proxy worldProxy: [SIMD3<Float>]? = nil,
              radius worldRadius: Float = 0, query: CollisionCastQueryType, mask: CollisionGroup) -> [CollisionCastHit] {
        synchronize()
        guard !records.isEmpty else { return [] }
        // Into the simulation's space.
        let origin = root?.convert(position: start, from: nil) ?? start
        let translation = root?.convert(direction: way, from: nil) ?? way
        let proxy = worldProxy.map { points in points.map { root?.convert(direction: $0, from: nil) ?? $0 } }
        let radius = root.map { worldRadius / max($0.scale(relativeTo: nil).sum() / 3, .leastNormalMagnitude) } ?? worldRadius
        let swept = placeLooseShapes()
        defer { for record in swept { b3Body_SetTransform(record.body, b3Vec3(record.position), b3Quat(record.orientation)) } }
        let collector = CastCollector(query: query, twins: twins)
        let context = Unmanaged.passUnretained(collector).toOpaque()
        let filter = Self.queryFilter(mask: mask)
        if let proxy {
            let points = proxy.map(b3Vec3.init)
            points.withUnsafeBufferPointer { buffer in
                let shape = b3ShapeProxy(points: buffer.baseAddress, count: Int32(buffer.count), radius: radius)
                _ = b3World_CastShape(world, b3Vec3(origin), shape, b3Vec3(translation), filter, { collectHit($0, $1, $2, $3, $4, $5, $6, $7) }, context)
            }
        } else {
            _ = b3World_CastRay(world, b3Vec3(origin), b3Vec3(translation), filter, { collectHit($0, $1, $2, $3, $4, $5, $6, $7) }, context)
        }
        withExtendedLifetime(collector) {}
        let length = (way * way).sum().squareRoot()
        var hits: [CollisionCastHit] = collector.hits.compactMap { hit in
            guard let owner = owner(of: hit.shape) else { return nil }
            return CollisionCastHit(entity: owner.entity, position: worldPosition(hit.point), normal: worldDirection(hit.normal),
                                    distance: hit.fraction * length,
                                    triangleHit: hit.triangle >= 0 ? .init(faceIndex: Int(hit.triangle), uv: .zero) : nil,
                                    shapeIndex: owner.index)
        }
        hits.sort { $0.distance < $1.distance }
        switch query {
        case .all: return hits
        case .nearest, .any: return Array(hits.prefix(1))
        }
    }
}

extension ShapeResource.Part {

    /// The part as Box3D casts it: points around a radius, in the shape's space.
    var castProxy: (points: [SIMD3<Float>], radius: Float) {
        switch geometry {
        case .sphere(let r):
            return ([translation], r)
        case .capsule(let height, let r):
            let half = max(height / 2 - r, 0)
            return ([SIMD3(0, -half, 0), SIMD3(0, half, 0)].map { rotation.act($0) + translation }, r)
        default:
            return (Array(hullPoints.prefix(Int(B3_MAX_SHAPE_CAST_POINTS))), 0)
        }
    }
}

extension Scene {

    /// The collision shapes a ray meets, as RealityKit's `raycast(origin:direction:length:query:mask:relativeTo:)`.
    public func raycast(origin: SIMD3<Float>, direction: SIMD3<Float>, length: Float = 100,
                        query: CollisionCastQueryType = .all, mask: CollisionGroup = .all,
                        relativeTo referenceEntity: Entity? = nil) -> [CollisionCastHit] {
        let length2 = (direction * direction).sum()
        guard length2 > 0, length > 0 else { return [] }
        let unit = direction / length2.squareRoot()
        return raycast(from: origin, to: origin + unit * length, query: query, mask: mask, relativeTo: referenceEntity)
    }

    /// The collision shapes the segment between two points meets.
    public func raycast(from startPosition: SIMD3<Float>, to endPosition: SIMD3<Float>,
                        query: CollisionCastQueryType = .all, mask: CollisionGroup = .all,
                        relativeTo referenceEntity: Entity? = nil) -> [CollisionCastHit] {
        let start = referenceEntity?.convert(position: startPosition, to: nil) ?? startPosition
        let end = referenceEntity?.convert(position: endPosition, to: nil) ?? endPosition
        let hits = simulation(PhysicsSimulations.self).cast(from: start, translation: end - start, query: query,
                                                            mask: mask)
        return hits.map { Self.relative($0, from: start, to: referenceEntity) }
    }

    /// The collision shapes a convex shape meets as it's moved between two placements. Box3D casts without turning,
    /// so the shape keeps its starting orientation.
    public func convexCast(convexShape: ShapeResource, fromPosition: SIMD3<Float>, fromOrientation: Quaternion,
                           toPosition: SIMD3<Float>, toOrientation: Quaternion,
                           query: CollisionCastQueryType = .all, mask: CollisionGroup = .all,
                           relativeTo referenceEntity: Entity? = nil) -> [CollisionCastHit] {
        let start = referenceEntity?.convert(position: fromPosition, to: nil) ?? fromPosition
        let end = referenceEntity?.convert(position: toPosition, to: nil) ?? toPosition
        let reference = referenceEntity?.orientation(relativeTo: nil) ?? .identity
        let from = (reference * fromOrientation).normalized
        let to = (reference * toOrientation).normalized
        let physics = simulation(PhysicsSimulations.self)
        let proxies = convexShape.parts.map(\.castProxy)

        // Box3D sweeps a shape without turning it, so a turning sweep goes in steps of at most 5°, each sweeping
        // the hull of the shape at both its ends, which holds the shape as it turns between them.
        let steps = Self.castSteps(from: from, to: to)
        let length = ((end - start) * (end - start)).sum().squareRoot()
        var hits: [CollisionCastHit] = []
        for step in 0..<steps {
            let t0 = Float(step) / Float(steps), t1 = Float(step + 1) / Float(steps)
            let turns = steps == 1 ? [from] : [Quaternion.slerp(from: from, to: to, t: t0),
                                               Quaternion.slerp(from: from, to: to, t: t1)]
            let origin = start + (end - start) * t0
            for proxy in proxies {
                var points = turns.flatMap { turn in proxy.points.map { turn.act($0) } }
                if points.count > Int(B3_MAX_SHAPE_CAST_POINTS) {
                    let middle = Quaternion.slerp(from: from, to: to, t: (t0 + t1) / 2)
                    points = proxy.points.map { middle.act($0) }
                }
                for var hit in physics.cast(from: origin, translation: (end - start) / Float(steps), proxy: points,
                                            radius: proxy.radius, query: query, mask: mask) {
                    hit.distance += length * t0
                    // A shape met in one step is met again in the next: it's kept where it was first met.
                    if !hits.contains(where: { $0.entity === hit.entity && $0.shapeIndex == hit.shapeIndex }) {
                        hits.append(hit)
                    }
                }
            }
            if query != .all, !hits.isEmpty { break }
        }
        hits.sort { $0.distance < $1.distance }
        if query != .all { hits = Array(hits.prefix(1)) }
        return hits.map { Self.relative($0, from: start, to: referenceEntity) }
    }

    /// How many steps a sweep turning from one orientation to another takes, at most 5° each.
    static func castSteps(from: Quaternion, to: Quaternion) -> Int {
        let cosine = min(Swift.abs(from.vector.dot(to.vector)), 1)
        let angle = 2 * Float(acos(Double(cosine)))
        return min(max(Int((angle / (5 * .pi / 180)).rounded(.up)), 1), 64)
    }

    /// A hit in a reference entity's space.
    private static func relative(_ hit: CollisionCastHit, from start: SIMD3<Float>,
                                 to referenceEntity: Entity?) -> CollisionCastHit {
        guard let referenceEntity else { return hit }
        var moved = hit
        moved.position = referenceEntity.convert(position: hit.position, from: nil)
        let normal = referenceEntity.convert(direction: hit.normal, from: nil)
        let length = (normal * normal).sum().squareRoot()
        moved.normal = length > 0 ? normal / length : normal
        let delta = moved.position - referenceEntity.convert(position: start, from: nil)
        moved.distance = (delta * delta).sum().squareRoot()
        return moved
    }
}

extension ARView {

    /// The collision shapes under a point in the view, nearest first, as RealityKit's `hitTest(_:query:mask:)`.
    public func hitTest(_ point: CGPoint, query: CollisionCastQueryType = .all,
                        mask: CollisionGroup = .all) -> [CollisionCastHit] {
        guard let ray = ray(through: point) else { return [] }
        return scene.raycast(origin: ray.origin, direction: ray.direction, length: 1_000, query: query, mask: mask)
    }

    /// The nearest entity with a collision shape under a point in the view.
    public func entity(at point: CGPoint) -> Entity? {
        hitTest(point, query: .nearest).first?.entity
    }

    /// The entities with collision shapes under a point in the view, nearest first.
    public func entities(at point: CGPoint) -> [Entity] {
        var seen = Set<ObjectIdentifier>()
        return hitTest(point).map(\.entity).filter { seen.insert(ObjectIdentifier($0)).inserted }
    }
}

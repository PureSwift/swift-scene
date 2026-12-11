import Physics3D
import Foundation
import SceneCore
@_spi(SceneRealityEngine) import SceneReality

/// What a character's capsule meets as it moves, gathered from Box3D.
private final class MoverContext {
    struct Hit {
        var shape: b3ShapeId
        /// In world space.
        var point: SIMD3<Float>
        var normal: SIMD3<Float>
    }

    /// The character's own shapes, which it doesn't collide with.
    let excluded: Set<ShapeKey>
    /// Where the capsule is as its planes are gathered: Box3D gives their points from it.
    var origin: SIMD3<Float> = .zero
    var planes: [b3CollisionPlane] = []
    var hits: [Hit] = []

    init(excluded: Set<ShapeKey>) {
        self.excluded = excluded
    }

    func accepts(_ shape: b3ShapeId) -> Bool {
        !excluded.contains(ShapeKey(shape)) && !b3Shape_IsSensor(shape)
    }
}

private func gatherPlanes(_ shape: b3ShapeId, _ results: UnsafePointer<b3PlaneResult>?, _ count: Int32,
                          _ context: UnsafeMutableRawPointer?) -> Bool {
    let mover = Unmanaged<MoverContext>.fromOpaque(context!).takeUnretainedValue()
    guard mover.accepts(shape), let results else { return true }
    for result in UnsafeBufferPointer(start: results, count: Int(count)) {
        mover.planes.append(b3CollisionPlane(plane: result.plane, pushLimit: .greatestFiniteMagnitude, push: 0,
                                             clipVelocity: true))
        mover.hits.append(.init(shape: shape, point: mover.origin + SIMD3(result.point),
                                normal: SIMD3(result.plane.normal)))
    }
    return true
}

private func acceptShape(_ shape: b3ShapeId, _ context: UnsafeMutableRawPointer?) -> Bool {
    Unmanaged<MoverContext>.fromOpaque(context!).takeUnretainedValue().accepts(shape)
}

extension Entity {

    /// Moves its character controller's capsule, sliding along what it meets, as RealityKit's `moveCharacter`.
    /// It doesn't fall by itself: gravity is part of the move. Gives the sides of the capsule that touched.
    ///
    /// Where something blocks the move across, it climbs onto it if it's no higher than the step limit and its top is
    /// no steeper than the slope limit: lifted by the limit, moved across, and set down again.
    @discardableResult
    public func moveCharacter(by moveDelta: SIMD3<Float>, deltaTime: Float, relativeTo referenceEntity: Entity?,
                              collisionHandler: ((CharacterControllerComponent.Collision) -> Void)? = nil)
        -> CharacterControllerComponent.CollisionFlags {
        guard let controller = characterController, let scene else { return .none }
        let physics = scene.simulation(PhysicsSimulation.self)
        physics.synchronize()

        let delta = referenceEntity?.convert(direction: moveDelta, to: nil) ?? moveDelta
        let upLength = (controller.upVector * controller.upVector).sum().squareRoot()
        let up = upLength > 0 ? controller.upVector / upLength : SIMD3(0, 1, 0)
        let radius = max(controller.radius, 0.001)
        let half = max(controller.height / 2 - radius, 0)
        let capsule = b3Capsule(center1: b3Vec3(-up * half), center2: b3Vec3(up * half), radius: radius)

        var filter = b3DefaultQueryFilter()
        filter.categoryBits = UInt64(controller.collisionFilter.group.rawValue)
        filter.maskBits = UInt64(controller.collisionFilter.mask.rawValue)
        let own = physics.records[ObjectIdentifier(self)].map { Set($0.shapes.map(ShapeKey.init)) } ?? []
        let mover = MoverContext(excluded: own)
        let context = Unmanaged.passUnretained(mover).toOpaque()

        let start = position(relativeTo: nil)
        let tolerance = max(controller.skinWidth * 0.1, 0.0001)
        let limit = cos(controller.slopeLimit)

        /// Gathers what the capsule touches at a point into the context's planes and hits.
        func collide(at position: SIMD3<Float>) {
            mover.origin = position
            mover.planes.removeAll()
            mover.hits.removeAll()
            b3World_CollideMover(physics.world, b3Vec3(position), capsule, filter, { gatherPlanes($0, $1, $2, $3) }, context)
        }

        /// Slides the capsule from a point by a move, along what it meets; where it ends, and what it touched.
        func slide(from origin: SIMD3<Float>, by move: SIMD3<Float>) -> (SIMD3<Float>, [MoverContext.Hit]) {
            var position = origin
            let target = origin + move
            var touched: [MoverContext.Hit] = []
            for _ in 0..<5 {
                collide(at: position)
                touched += mover.hits
                // With no planes the move is unchanged, as Box3D's solver gives.
                let solved = mover.planes.withUnsafeMutableBufferPointer { buffer in
                    buffer.baseAddress.map { b3SolvePlanes(b3Vec3(target - position), $0, Int32(buffer.count)) }
                        ?? b3PlaneSolverResult(delta: b3Vec3(target - position), iterationCount: 0)
                }
                let translation = SIMD3(solved.delta)
                let fraction = b3World_CastMover(physics.world, b3Vec3(position), capsule, b3Vec3(translation),
                                                 filter, { acceptShape($0, $1) }, context)
                let step = translation * fraction
                position += step
                if (step * step).sum() < tolerance * tolerance { break }
            }
            return (position, touched)
        }

        /// How far the capsule goes along a straight move before it meets something, as a fraction of it.
        func cast(from origin: SIMD3<Float>, by move: SIMD3<Float>) -> Float {
            b3World_CastMover(physics.world, b3Vec3(origin), capsule, b3Vec3(move), filter, { acceptShape($0, $1) }, context)
        }

        var (position, touched) = slide(from: start, by: delta)

        // Blocked across: try stepping up onto what's in the way.
        let rise = (delta * up).sum()
        let across = delta - up * rise
        let acrossLength = (across * across).sum().squareRoot()
        if controller.stepLimit > 0, acrossLength > tolerance {
            let heading = across / acrossLength
            let progress = ((position - start) * heading).sum()
            if progress < acrossLength - tolerance {
                let lift = controller.stepLimit * cast(from: start, by: up * controller.stepLimit)
                let (over, overTouched) = slide(from: start + up * lift, by: across)
                // Down by the lift, and by any fall the move asked for.
                let drop = lift + max(-rise, 0)
                let landing = cast(from: over, by: -up * drop)
                let landed = over - up * (drop * landing)
                collide(at: landed)
                // On the step's top, or on its edge, judged by the surface just beyond it: an edge's own normal
                // slants however flat the top is.
                // What it stands on is no higher than the limit above its feet where it started.
                let probe = max(controller.skinWidth, 0.01)
                let feet = start - up * (half + radius)
                let standsOn = mover.hits.contains { hit in
                    guard ((hit.point - feet) * up).sum() <= controller.stepLimit + tolerance else { return false }
                    if (hit.normal * up).sum() >= limit { return true }
                    let ray = b3World_CastRayClosest(physics.world, b3Vec3(hit.point + heading * probe + up * probe),
                                                     b3Vec3(-up * (probe * 3)), filter)
                    return ray.hit && mover.accepts(ray.shapeId) && (SIMD3(ray.normal) * up).sum() >= limit
                }
                // It may have slid up the edge as it went across: what it climbed in all is held to the limit.
                let climbed = ((landed - start) * up).sum()
                if landing < 1, standsOn, climbed <= controller.stepLimit + tolerance,
                   ((landed - start) * heading).sum() > progress + tolerance {
                    position = landed
                    touched = overTouched
                }
            }
        }

        // What it rests against where it ends.
        collide(at: position)
        touched += mover.hits
        withExtendedLifetime(mover) {}

        setPosition(position, relativeTo: nil)

        var flags: CharacterControllerComponent.CollisionFlags = []
        let moved = position - start
        let distance = (moved * moved).sum().squareRoot()
        let deltaLength = (delta * delta).sum().squareRoot()
        let direction = deltaLength > 0 ? delta / deltaLength : .zero
        var reported = Set<ObjectIdentifier>()
        for hit in touched {
            let along = (hit.normal * up).sum()
            if along >= limit { flags.insert(.bottom) } else if along <= -limit { flags.insert(.top) } else {
                flags.insert(.side)
            }
            guard let collisionHandler, let owner = physics.owner(of: hit.shape),
                  reported.insert(ObjectIdentifier(owner.entity)).inserted else { continue }
            collisionHandler(CharacterControllerComponent.Collision(
                characterEntity: self, hitEntity: owner.entity, hitPosition: hit.point, hitNormal: hit.normal,
                moveDirection: direction, moveDistance: distance))
        }

        var state = CharacterControllerStateComponent()
        state.velocity = deltaTime > 0 ? moved / deltaTime : .zero
        state.isOnGround = flags.contains(.bottom)
        components.set(state)
        return flags
    }

    /// Puts its character controller's capsule somewhere without sliding there.
    public func teleportCharacter(to position: SIMD3<Float>, relativeTo referenceEntity: Entity?) {
        setPosition(position, relativeTo: referenceEntity)
    }
}

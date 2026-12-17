import Physics3D
import Foundation
import SceneCore
@_spi(SceneRealityEngine) import SceneReality

/// What a character's capsule meets as it moves, gathered from Box3D.
private final class MoverContext {
    struct Hit {
        var shape: b3ShapeId
        /// In the simulation's space.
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
    /// It goes up, then across, then down. A move across that doesn't also go up is made lifted by the step limit, and
    /// set down again, so it climbs what's no higher; if that would leave it on something higher, or steeper than the
    /// slope limit, it goes across without. Going down, it stops on what it can stand on. Where it can't, it doesn't go
    /// across at all, and slides down by what it was to go down and as much of that as goes along the slope. Not going
    /// down, it slides up slopes however steep.
    /// It keeps its skin's width from what it meets: at least 0.01, and at most a tenth of its radius.
    @discardableResult
    public func moveCharacter(by moveDelta: SIMD3<Float>, deltaTime: Float, relativeTo referenceEntity: Entity?,
                              collisionHandler: ((CharacterControllerComponent.Collision) -> Void)? = nil)
        -> CharacterControllerComponent.CollisionFlags {
        guard let controller = characterController, let scene else { return .none }
        let physics = scene.simulation(PhysicsSimulations.self).simulation(of: self)
        let delta = referenceEntity?.convert(direction: moveDelta, to: physics.root) ?? moveDelta
        guard delta != .zero else {
            // Not moved, it touches nothing, and stands where it stood.
            var state = characterControllerState ?? CharacterControllerStateComponent()
            state.velocity = .zero
            components.set(state)
            return .none
        }
        physics.synchronize()

        // RealityKit scales all of the capsule by its entity's scale along x.
        let scale = max(abs(self.scale(relativeTo: physics.root).x), 1e-4)
        let up = controller.upVector.length > 0 ? controller.upVector / controller.upVector.length : SIMD3(0, 1, 0)
        let radius = max(controller.radius, 0.001) * scale
        let half = max(controller.height * scale / 2 - radius, 0)
        let gap = max(0.01, min(controller.skinWidth, controller.radius * 0.1)) * scale
        let stepLimit = max(controller.stepLimit, 0) * scale
        // Box3D lets a mover sink this far into what it rests on.
        let slop: Float = 0.005
        let capsule = b3Capsule(center1: b3Vec3(-up * half), center2: b3Vec3(up * half), radius: radius + gap + slop)

        var filter = b3DefaultQueryFilter()
        filter.categoryBits = UInt64(controller.collisionFilter.group.rawValue)
        filter.maskBits = UInt64(controller.collisionFilter.mask.rawValue)
        let own = physics.records[ObjectIdentifier(self)].map { Set($0.shapes.map(ShapeKey.init)) } ?? []
        let mover = MoverContext(excluded: own)
        let context = Unmanaged.passUnretained(mover).toOpaque()
        defer { withExtendedLifetime(mover) {} }

        let tolerance = gap * 0.1
        let limit = cos(controller.slopeLimit)

        /// Gathers what the capsule touches at a point into the context's planes and hits.
        func collide(at position: SIMD3<Float>) {
            mover.origin = position
            mover.planes.removeAll()
            mover.hits.removeAll()
            b3World_CollideMover(physics.world, b3Vec3(position), capsule, filter, { gatherPlanes($0, $1, $2, $3) }, context)
        }

        /// How far the capsule goes along a straight move before it meets something, as a fraction of it.
        func cast(from origin: SIMD3<Float>, by move: SIMD3<Float>) -> Float {
            b3World_CastMover(physics.world, b3Vec3(origin), capsule, b3Vec3(move), filter, { acceptShape($0, $1) }, context)
        }

        /// Slides the capsule from a point by a move, along what it meets; where it ends, and what stood in its way.
        /// With `walls`, edges met too low on the capsule's side to stand on are as upright as a wall, so it doesn't roll
        /// over them.
        func slide(from origin: SIMD3<Float>, by move: SIMD3<Float>, walls: Bool = false)
            -> (SIMD3<Float>, [MoverContext.Hit]) {
            var position = origin
            let target = origin + move
            var touched: [MoverContext.Hit] = []
            for _ in 0..<5 {
                collide(at: position)
                touched += against(move)
                if walls {
                    for index in mover.planes.indices {
                        let normal = SIMD3(mover.planes[index].plane.normal)
                        let rising = normal.dot(up)
                        guard rising > 0, rising < limit,
                              mover.hits.contains(where: { ($0.normal - normal).length < 1e-3 && surface(of: $0).dot(normal) < 0.99 })
                        else { continue }
                        let level = normal - up * rising
                        mover.planes[index].plane = b3Plane(normal: b3Vec3(level / level.length),
                                                            offset: mover.planes[index].plane.offset / level.length)
                    }
                }
                // With no planes the move is unchanged, as Box3D's solver gives.
                let solved = mover.planes.withUnsafeMutableBufferPointer { buffer in
                    buffer.baseAddress.map { b3SolvePlanes(b3Vec3(target - position), $0, Int32(buffer.count)) }
                        ?? b3PlaneSolverResult(delta: b3Vec3(target - position), iterationCount: 0)
                }
                let translation = SIMD3(solved.delta)
                let step = translation * cast(from: position, by: translation)
                position += step
                if step.length < tolerance { break }
            }
            return (position, touched)
        }

        /// Those of the context's hits that a move goes against.
        func against(_ move: SIMD3<Float>) -> [MoverContext.Hit] {
            mover.hits.filter { $0.normal.dot(move) < -1e-3 * move.length }
        }

        // Out of anything it begins in.
        let start = slide(from: position(relativeTo: physics.root), by: .zero).0
        let feet = start - up * (half + radius + gap)
        let rise = delta.dot(up)
        let across = delta - up * rise
        let goesAcross = across.length > 1e-6

        /// What a hit is of where the capsule rests on it: an edge's own normal slants however flat its top is, so
        /// it's judged by the surface just beyond it.
        func surface(of hit: MoverContext.Hit) -> SIMD3<Float> {
            let level = hit.normal - up * hit.normal.dot(up)
            guard level.length > 1e-3 else { return hit.normal }
            let probe = max(gap, 0.01)
            let ray = b3Shape_RayCast(hit.shape, b3Vec3(hit.point - level / level.length * probe + up * probe),
                                      b3Vec3(-up * (probe * 3)))
            return ray.hit && ray.fraction > 0 ? SIMD3(ray.normal) : hit.normal
        }

        func canStand(on hit: MoverContext.Hit) -> Bool { surface(of: hit).dot(up) >= limit }

        /// Whether a step may end on a hit: RealityKit lets a character onto any loose body it's lifted enough for.
        func canClimb(_ hit: MoverContext.Hit) -> Bool {
            if b3Body_GetType(b3Shape_GetBody(hit.shape)) == b3_dynamicBody { return true }
            let surface = surface(of: hit)
            let isEdge = surface.dot(hit.normal) < 0.99
            return surface.dot(up) >= limit && (!isEdge || (hit.point - feet).dot(up) <= stepLimit + gap + tolerance)
        }

        /// What was met going one way: which way, and how far it was to go.
        typealias Pass = (move: SIMD3<Float>, hits: [MoverContext.Hit])

        /// What becomes of a move that would end on what's too steep to stand on.
        func slideDown() -> (SIMD3<Float>, [Pass]) {
            let falling = up * rise
            var (position, hits) = slide(from: start, by: falling)
            if let steepest = hits.min(by: { $0.normal.dot(up) > $1.normal.dot(up) }), !hits.contains(where: canStand) {
                let down = falling - steepest.normal * falling.dot(steepest.normal)
                if down.length > 1e-6 {
                    let (end, more) = slide(from: position, by: down * (-rise / down.length))
                    position = end
                    hits += more
                }
            }
            return (position, [(falling, hits)])
        }

        /// The whole move, stepping up or not; nil if it would step onto what it mustn't.
        func move(stepping: Bool) -> (SIMD3<Float>, [Pass])? {
            var position = start
            var passes: [Pass] = []
            var lift: Float = 0
            // Whether it went up a slope too steep to stand on.
            var isHeld = false
            let rising = up * (max(rise, 0) + (stepping ? stepLimit : 0))
            if rising != .zero {
                let hits: [MoverContext.Hit]
                if stepping {
                    let fraction = cast(from: start, by: rising)
                    position += rising * fraction
                    lift = stepLimit * fraction
                    collide(at: position)
                    hits = fraction < 1 ? against(rising) : []
                } else {
                    (position, hits) = slide(from: start, by: rising)
                }
                passes.append((rising, hits))
            }
            if goesAcross {
                let hits: [MoverContext.Hit], level = position.dot(up)
                (position, hits) = slide(from: position, by: across, walls: !stepping)
                passes.append((across, hits))
                isHeld = position.dot(up) - level > tolerance && hits.contains { $0.normal.dot(up) > 0.05 && !canStand(on: $0) }
            }
            let falling = -up * (max(-rise, 0) + lift)
            if falling != .zero {
                let fraction = cast(from: position, by: falling)
                position += falling * fraction
                collide(at: position)
                let hits = fraction < 1 ? against(falling) : []
                // The cast sinks further than a mover rests. It's raised straight up: pushed out of a slope, it would
                // creep down it.
                var sunk: Float = 0
                let standing = mover.hits.contains(where: canStand)
                for (plane, hit) in zip(mover.planes, mover.hits) {
                    let rising = SIMD3(plane.plane.normal).dot(up)
                    guard rising > 0.05, !standing || canStand(on: hit) else { continue }
                    sunk = max(sunk, (plane.plane.offset - slop) / rising)
                }
                position += up * min(sunk, falling.length * fraction + slop)
                if stepping, !hits.isEmpty, (position - start).dot(up) > tolerance, !hits.contains(where: canClimb) {
                    return nil
                }
                if rise < 0, isHeld ? hits.contains(where: { !canStand(on: $0) }) : !hits.isEmpty && !hits.contains(where: canStand) {
                    return slideDown()
                }
                // Set down where nothing made it fall, it hasn't met the ground.
                if rise < 0 { passes.append((falling, hits)) }
            }
            return (position, passes)
        }

        let (position, passes) = (goesAcross && rise <= 0 && stepLimit > 0 ? move(stepping: true) : nil)
            ?? move(stepping: false)!
        setPosition(position, relativeTo: physics.root)

        var flags: CharacterControllerComponent.CollisionFlags = []
        for pass in passes {
            let distance = (physics.root?.convert(direction: pass.move, to: nil) ?? pass.move).length
            var reported = Set<ObjectIdentifier>()
            for hit in pass.hits {
                let way = pass.move.dot(up)
                flags.insert(way > 1e-6 ? .top : way < -1e-6 ? .bottom : .side)
                guard let collisionHandler, let owner = physics.owner(of: hit.shape),
                      reported.insert(ObjectIdentifier(owner.entity)).inserted else { continue }
                collisionHandler(CharacterControllerComponent.Collision(
                    characterEntity: self, hitEntity: owner.entity, hitPosition: physics.worldPosition(hit.point),
                    hitNormal: physics.worldDirection(hit.normal),
                    moveDirection: physics.worldDirection(pass.move / pass.move.length), moveDistance: distance))
            }
        }

        // Its velocity is what came of the move asked for: not what it slid aside, nor what it climbed.
        let moved = position - start
        let heading = goesAcross ? across / across.length : .zero
        let climbed = min(max(moved.dot(up), min(rise, 0)), max(rise, 0))
        var state = CharacterControllerStateComponent()
        state.velocity = deltaTime > 0 ? (heading * max(moved.dot(heading), 0) + up * climbed) / deltaTime : .zero
        state.isOnGround = flags.contains(.bottom)
        components.set(state)
        return flags
    }

    /// Puts its character controller's capsule somewhere without sliding there.
    public func teleportCharacter(to position: SIMD3<Float>, relativeTo referenceEntity: Entity?) {
        setPosition(position, relativeTo: referenceEntity)
    }
}

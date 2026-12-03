#if canImport(CBox3D)
import CBox3D
import Foundation
import SceneCore
@_spi(SceneRealityEngine) import SceneReality

/// What a character's capsule meets as it moves, gathered from Box3D.
private final class MoverContext {
    struct Hit {
        var shape: b3ShapeId
        var point: SIMD3<Float>
        var normal: SIMD3<Float>
    }

    /// The character's own shapes, which it doesn't collide with.
    let excluded: Set<ShapeKey>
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
        mover.hits.append(.init(shape: shape, point: SIMD3(result.point), normal: SIMD3(result.plane.normal)))
    }
    return true
}

private func acceptShape(_ shape: b3ShapeId, _ context: UnsafeMutableRawPointer?) -> Bool {
    Unmanaged<MoverContext>.fromOpaque(context!).takeUnretainedValue().accepts(shape)
}

extension Entity {

    /// Moves its character controller's capsule, sliding along what it meets, as RealityKit's `moveCharacter`.
    /// It doesn't fall by itself: gravity is part of the move. Gives the sides of the capsule that touched.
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
        var capsule = b3Capsule(center1: b3Vec3(-up * half), center2: b3Vec3(up * half), radius: radius)

        var filter = b3DefaultQueryFilter()
        filter.categoryBits = UInt64(controller.collisionFilter.group.rawValue)
        filter.maskBits = UInt64(controller.collisionFilter.mask.rawValue)
        let own = physics.records[ObjectIdentifier(self)].map { Set($0.shapes.map(ShapeKey.init)) } ?? []
        let mover = MoverContext(excluded: own)
        let context = Unmanaged.passUnretained(mover).toOpaque()

        let start = position(relativeTo: nil)
        var position = start
        let target = start + delta
        let tolerance = max(controller.skinWidth * 0.1, 0.0001)
        var touched: [MoverContext.Hit] = []
        for _ in 0..<5 {
            mover.planes.removeAll()
            mover.hits.removeAll()
            b3World_CollideMover(physics.world, b3Vec3(position), &capsule, filter, gatherPlanes, context)
            touched += mover.hits
            let solved = mover.planes.withUnsafeMutableBufferPointer {
                b3SolvePlanes(b3Vec3(target - position), $0.baseAddress, Int32($0.count))
            }
            let translation = SIMD3(solved.delta)
            let fraction = b3World_CastMover(physics.world, b3Vec3(position), &capsule, b3Vec3(translation), filter,
                                             acceptShape, context)
            let step = translation * fraction
            position += step
            if (step * step).sum() < tolerance * tolerance { break }
        }
        // What it rests against where it ends.
        mover.planes.removeAll()
        mover.hits.removeAll()
        b3World_CollideMover(physics.world, b3Vec3(position), &capsule, filter, gatherPlanes, context)
        touched += mover.hits
        withExtendedLifetime(mover) {}

        setPosition(position, relativeTo: nil)

        let limit = cos(controller.slopeLimit)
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
#endif

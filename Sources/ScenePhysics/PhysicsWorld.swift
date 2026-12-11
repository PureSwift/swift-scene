import Physics3D
import SceneCore
#if !hasFeature(Embedded)
import Synchronization

/// Box3D keeps its worlds in a global table that two threads mustn't change at once, and so does Physics3D.
private let worldTable = Mutex(())
#endif

/// Runs work that makes or destroys a world under the lock ScenePhysics takes for its own, for other modules that
/// make worlds in the same process. Embedded Swift has no `Mutex`: there, worlds are to be made and destroyed on one
/// thread.
@_spi(Box3D)
public func withBox3DWorldTable(_ body: () -> Void) {
    #if hasFeature(Embedded)
    body()
    #else
    worldTable.withLock { _ in body() }
    #endif
}

/// A simulated world of rigid bodies, over Physics3D, Box3D ported to Swift.
///
/// The world owns its bodies: one stays in the simulation until it's removed, whether or not anything else holds
/// it, as an entity in a scene does. A world, its bodies and their shapes belong to one isolation domain; separate
/// worlds may be made and stepped on separate threads.
public final class PhysicsWorld {

    let id: b3WorldId

    /// The bodies in the world.
    public private(set) var bodies: [PhysicsBody] = []

    /// The joints between its bodies.
    public private(set) var joints: [PhysicsJoint] = []

    /// Bodies by their Box3D identifiers, to answer events and queries with.
    private var bodiesByKey: [BodyKey: PhysicsBody] = [:]

    /// A world; `workerCount` above 1 steps on that many threads.
    public init(gravity: SIMD3<Float> = SIMD3(0, -9.8, 0), workerCount: Int = 1) {
        var def = b3DefaultWorldDef()
        def.gravity = b3Vec3(gravity)
        def.workerCount = UInt32(max(workerCount, 1))
        var made = b3_nullWorldId
        withBox3DWorldTable { made = b3CreateWorld(def) }
        id = made
    }

    deinit {
        // Its bodies and joints may outlive it, and mustn't point at it.
        for joint in joints { joint.invalidate() }
        for body in bodies { body.invalidate() }
        // The bodies' shapes may reference mesh data their wrappers own, which goes after this.
        withBox3DWorldTable { b3DestroyWorld(id) }
    }

    public var gravity: SIMD3<Float> {
        get { SIMD3(b3World_GetGravity(id)) }
        set { b3World_SetGravity(id, b3Vec3(newValue)) }
    }

    /// Whether resting bodies stop being simulated until something touches them.
    public var isSleepingEnabled: Bool {
        get { b3World_IsSleepingEnabled(id) }
        set { b3World_EnableSleeping(id, newValue) }
    }

    /// Moves the simulation on by the time, in `subSteps` solver steps.
    public func step(by timeStep: Duration, subSteps: Int = 4) {
        let parts = timeStep.components
        let seconds = Double(parts.seconds) + Double(parts.attoseconds) * 1e-18
        step(seconds: Float(seconds), subSteps: subSteps)
    }

    public func step(seconds: Float, subSteps: Int = 4) {
        guard seconds > 0 else { return }
        b3World_Step(id, seconds, Int32(max(subSteps, 1)))
    }

    // MARK: Bodies

    /// Adds a body.
    @discardableResult
    public func addBody(_ descriptor: PhysicsBodyDescriptor = PhysicsBodyDescriptor()) -> PhysicsBody {
        var def = b3DefaultBodyDef()
        def.type = descriptor.type.box3D
        def.position = b3Vec3(descriptor.position)
        def.rotation = b3Quat(descriptor.orientation)
        def.linearVelocity = b3Vec3(descriptor.linearVelocity)
        def.angularVelocity = b3Vec3(descriptor.angularVelocity)
        def.linearDamping = descriptor.linearDamping
        def.angularDamping = descriptor.angularDamping
        def.gravityScale = descriptor.gravityScale
        def.fixedRotation = descriptor.isRotationFixed
        def.isBullet = descriptor.isBullet
        let body = PhysicsBody(world: self, id: b3CreateBody(id, def))
        bodies.append(body)
        bodiesByKey[BodyKey(body.id)] = body
        return body
    }

    /// Takes a body and its shapes out of the world.
    public func remove(_ body: PhysicsBody) {
        guard body.world === self, bodiesByKey.removeValue(forKey: BodyKey(body.id)) != nil else { return }
        bodies.removeAll { $0 === body }
        // Box3D takes a body's joints with it.
        for joint in joints where joint.bodyA === body || joint.bodyB === body {
            joint.invalidate()
        }
        joints.removeAll { !$0.isValid }
        if b3Body_IsValid(body.id) { b3DestroyBody(body.id) }
        body.invalidate()
    }

    func appendJoint(_ joint: PhysicsJoint) {
        joints.append(joint)
    }

    func unregister(_ joint: PhysicsJoint) {
        joints.removeAll { $0 === joint }
    }

    func body(for id: b3BodyId) -> PhysicsBody? {
        bodiesByKey[BodyKey(id)]
    }

    func body(forShape shapeId: b3ShapeId) -> PhysicsBody? {
        guard b3Shape_IsValid(shapeId) else { return nil }
        return body(for: b3Shape_GetBody(shapeId))
    }

    // MARK: Queries

    /// The first shape a ray from `origin` along `translation` meets, if any.
    public func castRay(from origin: SIMD3<Float>, along translation: SIMD3<Float>) -> PhysicsRayHit? {
        let result = b3World_CastRayClosest(id, b3Vec3(origin), b3Vec3(translation), b3DefaultQueryFilter())
        guard result.hit, let body = body(forShape: result.shapeId) else { return nil }
        return PhysicsRayHit(body: body, point: SIMD3(result.point), normal: SIMD3(result.normal), fraction: result.fraction)
    }

    /// The shapes a ray from `origin` along `translation` meets, nearest first, among those whose categories are in
    /// `categories`: every one, or just the nearest.
    public func castRay(
        from origin: SIMD3<Float>, along translation: SIMD3<Float>,
        categories: UInt64, all: Bool
    ) -> [PhysicsRayHit] {
        var filter = b3DefaultQueryFilter()
        filter.categoryBits = .max
        filter.maskBits = categories
        let collector = RayCollector(all: all)
        withExtendedLifetime(collector) {
            _ = b3World_CastRay(id, b3Vec3(origin), b3Vec3(translation), filter, { shapeId, point, normal, fraction, _, _, _, context in
                guard let context else { return 0 }
                let collector = Unmanaged<RayCollector>.fromOpaque(context).takeUnretainedValue()
                collector.hits.append((shapeId, SIMD3(point), SIMD3(normal), fraction))
                // Clipping the ray to the hit leaves only nearer ones to find.
                return collector.all ? 1 : fraction
            }, Unmanaged.passUnretained(collector).toOpaque())
        }
        var hits = collector.hits.compactMap { hit -> PhysicsRayHit? in
            guard let body = body(forShape: hit.shape) else { return nil }
            return PhysicsRayHit(body: body, point: hit.point, normal: hit.normal, fraction: hit.fraction)
        }
        hits.sort { $0.fraction < $1.fraction }
        return all ? hits : Array(hits.prefix(1))
    }

    // MARK: Events

    /// The pairs of bodies whose shapes began touching in the last step, for shapes with contact events enabled.
    public var contactsBegun: [(PhysicsBody, PhysicsBody)] {
        let events = b3World_GetContactEvents(id)
        guard events.beginCount > 0, let begun = events.beginEvents else { return [] }
        return (0 ..< Int(events.beginCount)).compactMap { i in
            guard let a = body(forShape: begun[i].shapeIdA), let b = body(forShape: begun[i].shapeIdB) else { return nil }
            return (a, b)
        }
    }

    /// The contacts that began in the last step, for shapes with contact events enabled, with where and how hard the
    /// bodies met.
    public var contactsBegunWithDetails: [PhysicsContact] {
        let events = b3World_GetContactEvents(id)
        guard events.beginCount > 0, let begun = events.beginEvents else { return [] }
        return (0 ..< Int(events.beginCount)).compactMap { i in
            let event = begun[i]
            guard let a = body(forShape: event.shapeIdA), let b = body(forShape: event.shapeIdB) else { return nil }
            var contact = PhysicsContact(bodyA: a, bodyB: b)
            guard b3Contact_IsValid(event.contactId) else { return contact }
            let data = b3Contact_GetData(event.contactId)
            guard let manifolds = data.manifolds, data.manifoldCount > 0 else { return contact }
            let centerA = a.worldCenterOfMass
            var pointSum = SIMD3<Float>.zero, normalSum = SIMD3<Float>.zero, points = 0
            for m in 0 ..< Int(data.manifoldCount) {
                let manifold = manifolds[m]
                normalSum += SIMD3(manifold.normal)
                withUnsafeBytes(of: manifold.points) { raw in
                    let list = raw.bindMemory(to: b3ManifoldPoint.self)
                    for p in 0 ..< min(Int(manifold.pointCount), list.count) {
                        let point = list[p]
                        pointSum += centerA + SIMD3(point.anchorA)
                        contact.impulse += point.totalNormalImpulse
                        contact.penetration = max(contact.penetration, -point.separation)
                        points += 1
                    }
                }
            }
            if points > 0 { contact.point = pointSum / Float(points) }
            if normalSum.lengthSquared > 0 { contact.normal = normalSum.normalized }
            return contact
        }
    }

    /// The pairs of bodies whose shapes stopped touching in the last step.
    public var contactsEnded: [(PhysicsBody, PhysicsBody)] {
        let events = b3World_GetContactEvents(id)
        guard events.endCount > 0, let ended = events.endEvents else { return [] }
        return (0 ..< Int(events.endCount)).compactMap { i in
            guard let a = body(forShape: ended[i].shapeIdA), let b = body(forShape: ended[i].shapeIdB) else { return nil }
            return (a, b)
        }
    }
}

/// Where a ray met a body.
public struct PhysicsRayHit {
    public let body: PhysicsBody
    public let point: SIMD3<Float>
    public let normal: SIMD3<Float>
    /// How far along the ray, from 0 to 1.
    public let fraction: Float
}

/// Where two bodies began touching.
public struct PhysicsContact {
    public let bodyA: PhysicsBody
    public let bodyB: PhysicsBody
    /// The contact points' middle, in the world.
    public var point: SIMD3<Float> = .zero
    /// From body A toward body B.
    public var normal: SIMD3<Float> = .zero
    /// The impulse that pushed them apart, over the step.
    public var impulse: Float = 0
    /// How far they overlap; 0 when they only touch.
    public var penetration: Float = 0

    init(bodyA: PhysicsBody, bodyB: PhysicsBody) {
        self.bodyA = bodyA
        self.bodyB = bodyB
    }
}

/// What a ray cast found, gathered by Box3D's callback.
private final class RayCollector {
    let all: Bool
    var hits: [(shape: b3ShapeId, point: SIMD3<Float>, normal: SIMD3<Float>, fraction: Float)] = []

    init(all: Bool) {
        self.all = all
    }
}

/// A Box3D body identifier as a dictionary key.
struct BodyKey: Hashable {
    let index: Int32
    let world: UInt16
    let generation: UInt16

    init(_ id: b3BodyId) {
        index = id.index1
        world = id.world0
        generation = id.generation
    }
}

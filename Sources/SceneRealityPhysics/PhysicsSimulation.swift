import Physics3D
import Foundation
#if (canImport(CoreMedia) && canImport(Darwin))
import CoreMedia
#endif
import SceneCore
@_spi(SceneRealityEngine) import SceneReality
@_spi(Box3D) import func ScenePhysics.withBox3DWorldTable

/// One of a scene's simulations, over a Box3D world: a body for each of its active entities with a collision or physics
/// body component, following the entity, or moving it when the body is dynamic. Scenes step it before their systems run.
/// It has everything in its simulation entity's space, where the entities below that one are, whatever it's scaled by.
@MainActor
final class PhysicsSimulation {

    /// Mesh data Box3D references rather than copies, freed after the world.
    final class Meshes: @unchecked Sendable {
        var pointers: [UnsafeMutablePointer<b3MeshData>] = []

        deinit {
            for pointer in pointers { b3DestroyMesh(pointer) }
        }
    }

    /// What a body is built from: when it changes, the body is built again.
    struct Config: Equatable {
        var type: b3BodyType
        var shapes: [ShapeResource]
        var scale: SIMD3<Float>
        var mode: CollisionComponent.Mode
        var filter: CollisionFilter
        var body: PhysicsBodyComponent?
        /// The capsule of a character controller whose entity has no shapes or body of its own: a kinematic body that
        /// follows the character, so bodies meet it and are pushed by it.
        var character: CharacterCapsule?
        /// Whether its shapes each have a sensor twin, to tell of kinematic shapes they touch, which Box3D doesn't:
        /// a static body's when the simulation reports kinematic against static, a kinematic body's when it reports
        /// kinematic against kinematic.
        var twinned = false

        struct CharacterCapsule: Equatable {
            var radius: Float
            var height: Float
            var up: SIMD3<Float>
        }

        @MainActor
        init(_ entity: Entity, in root: Entity?) {
            let collision = entity.components[CollisionComponent.self]
            body = entity.components[PhysicsBodyComponent.self]
            shapes = collision?.shapes ?? []
            mode = collision?.mode ?? .default
            filter = collision?.filter ?? .default
            scale = entity.scale(relativeTo: root)
            if collision == nil, body == nil, let controller = entity.components[CharacterControllerComponent.self] {
                character = CharacterCapsule(radius: controller.radius, height: controller.height, up: controller.upVector)
                filter = controller.collisionFilter
            }
            switch body?.mode {
            case .dynamic?: type = b3_dynamicBody
            case .kinematic?: type = b3_kinematicBody
            case .static?: type = b3_staticBody
            case nil: type = collision?.isStatic == true ? b3_staticBody : b3_kinematicBody
            }
        }

        @MainActor
        init(_ entity: Entity, in root: Entity?, options: PhysicsSimulationComponent.CollisionOptions) {
            self.init(entity, in: root)
            guard mode != .trigger else { return }
            twinned = (type == b3_staticBody && options.contains(.reportKinematicVsStatic))
                || (type == b3_kinematicBody && options.contains(.reportKinematicVsKinematic))
        }

        /// Takes another's scale when they differ by no more than rounding: an entity's scale in the world comes out
        /// slightly different as it turns, and a body built again loses what it knows of its touches.
        mutating func keepScale(of other: Config) {
            let change = scale - other.scale
            if (change * change).sum() <= 1e-8 * (scale * scale).sum() { scale = other.scale }
        }
    }

    /// An entity's body.
    @MainActor
    final class Record {
        weak var entity: Entity?
        /// Higher than those of the bodies that joined the simulation before it.
        let number: Int
        private static var count = 0
        var body: b3BodyId
        var shapes: [b3ShapeId] = []
        /// Its shapes' sensor twins, when it has them.
        var twins: [b3ShapeId] = []
        var config: Config
        /// How its shapes rub, which they name as their material.
        var surface = Surface(.default)
        /// Where the body was last put, or left by a step, as its entity's world transform.
        var position: SIMD3<Float>
        var orientation: Quaternion
        /// The velocities last pushed to the body or written back.
        var motion: PhysicsMotionComponent?
        /// Where its body was, and how fast it went, when its entity was last moved to it.
        var written: Written?
        /// What holds a dynamic body's locked axes, to the world.
        var lock: b3JointId?
        /// The world axis a dynamic body's rotation is locked about, when it's locked about that one alone.
        var heldAxis: SIMD3<Float>?

        init(entity: Entity, body: b3BodyId, config: Config, position: SIMD3<Float>, orientation: Quaternion) {
            self.entity = entity
            Self.count += 1
            number = Self.count
            self.body = body
            self.config = config
            self.position = position
            self.orientation = orientation
        }

        struct Written: Equatable {
            var position: SIMD3<Float>
            var orientation: Quaternion
            var linearVelocity: SIMD3<Float>
            var angularVelocity: SIMD3<Float>

            init(_ body: b3BodyId) {
                position = SIMD3(b3Body_GetPosition(body))
                orientation = Quaternion(b3Body_GetRotation(body))
                linearVelocity = SIMD3(b3Body_GetLinearVelocity(body))
                angularVelocity = SIMD3(b3Body_GetAngularVelocity(body))
            }
        }

        var isDynamic: Bool { config.type == b3_dynamicBody }

        /// Whether it moves by its own velocities and moves its entity: dynamic, or kinematic with velocities.
        var movesEntity: Bool {
            if isDynamic { return true }
            guard config.type == b3_kinematicBody, let motion else { return false }
            return motion.linearVelocity != .zero || motion.angularVelocity != .zero
        }
    }

    /// The entity whose shape a Box3D shape is, and which of its shapes.
    struct ShapeOwner {
        let record: Record
        let index: Int
    }

    /// Two entities, either way round.
    struct EntityPair: Hashable {
        let first: ObjectIdentifier
        let second: ObjectIdentifier

        init(_ a: Entity, _ b: Entity) {
            let x = ObjectIdentifier(a), y = ObjectIdentifier(b)
            first = min(x, y)
            second = max(x, y)
        }
    }

    /// Two Box3D shapes, either way round.
    struct ShapePair: Hashable {
        let first: ShapeKey
        let second: ShapeKey

        init(_ a: b3ShapeId, _ b: b3ShapeId) {
            let x = ShapeKey(a), y = ShapeKey(b)
            first = min(x, y)
            second = max(x, y)
        }
    }

    /// Two entities touching, through one or more pairs of shapes.
    final class Touch {
        weak var entityA: Entity?
        weak var entityB: Entity?
        /// The touching shapes, with their contact, or nil for a trigger's overlap.
        var contacts: [ShapePair: b3ContactId?] = [:]
        /// Whether it began in this update.
        var isNew = true

        init(_ a: Entity, _ b: Entity) {
            entityA = a
            entityB = b
        }
    }

    /// Forces and impulses waiting for the next step.
    struct Pending {
        weak var entity: Entity?
        var forces: [(force: SIMD3<Float>, position: SIMD3<Float>?)] = []
        var torques: [SIMD3<Float>] = []
        var impulses: [(impulse: SIMD3<Float>, position: SIMD3<Float>?)] = []
        var angularImpulses: [SIMD3<Float>] = []
    }

    weak var scene: Scene?
    /// The simulation entity, whose space it's in; nil in the world's.
    private(set) weak var root: Entity?
    private let isNested: Bool
    let world: b3WorldId
    let meshes = Meshes()
    var records: [ObjectIdentifier: Record] = [:]
    var owners: [ShapeKey: ShapeOwner] = [:]
    /// The entities whose shapes sensor twins stand for; queries pass over them.
    var twins: [ShapeKey: ShapeOwner] = [:]
    var touches: [EntityPair: Touch] = [:]
    var pending: [ObjectIdentifier: Pending] = [:]
    /// The joints between bodies, by what their copies share.
    var joints: [ObjectIdentifier: JointRecord] = [:]
    /// How long entities' force effects have run.
    var forceClocks: [ObjectIdentifier: ForceClock] = [:]
    private var gravity = SIMD3<Float>.zero
    /// The entity whose settings the simulation runs by: its own, or in the world, the physics origin or first anchor.
    private weak var settingsEntity: Entity?
    /// Events to post once a step's done, so subscribers find the world settled.
    private var outgoing: [() -> Void] = []

    /// What it steps by, and how many times at most in an update.
    static let stepLength: TimeInterval = 1.0 / 60
    static let maximumSteps = 4
    /// The fastest a body spins, in radians a second, as RealityKit was measured to have it.
    static let maximumSpin: Float = 100

    init(scene: Scene, root: Entity?) {
        self.scene = scene
        self.root = root
        isNested = root != nil
        var def = b3DefaultWorldDef()
        def.gravity = b3Vec3(PhysicsSimulationComponent().gravity)
        // As RealityKit was measured to mix touching materials: frictions multiply, and restitutions average.
        def.frictionCallback = mixFriction
        def.restitutionCallback = averageMaterial
        // Nothing that lands slower than this bounces, as RealityKit was measured to have it.
        def.restitutionThreshold = 2
        // It was also measured to keep a free body's spin as it is, whatever the body's shape, without the tumbling
        // gyroscopic torque makes, which this has Box3D leave out; and to slow nothing down for going too fast.
        def.isotropicInertiaTolerance = 1
        def.maximumLinearSpeed = 100_000
        var made = b3WorldId()
        withBox3DWorldTable { made = b3CreateWorld(def) }
        world = made
    }

    deinit {
        let world = world
        withBox3DWorldTable { b3DestroyWorld(world) }
    }

    /// A body at the origin that never moves, which locked bodies are held to.
    private lazy var ground: b3BodyId = {
        var def = b3DefaultBodyDef()
        def.type = b3_staticBody
        return b3CreateBody(world, def)
    }()

    /// Whether an entity is in this simulation, rather than another of the scene's.
    func contains(_ entity: Entity) -> Bool {
        let nearest = PhysicsSimulationComponent.nearestSimulationEntity(for: entity)
        return isNested ? nearest != nil && nearest === root : nearest == nil
    }

    /// Ends its touches, when its simulation entity's gone or isn't one any more.
    func dissolve() {
        for record in records.values { remove(record) }
        records.removeAll()
        finishTouches()
        postOutgoing()
    }

    /// What's met in its space, in the world's.
    func worldPosition(_ position: SIMD3<Float>) -> SIMD3<Float> {
        root?.convert(position: position, to: nil) ?? position
    }

    func worldDirection(_ direction: SIMD3<Float>) -> SIMD3<Float> {
        guard let root, direction != .zero else { return direction }
        let turned = root.convert(normal: direction, to: nil)
        return turned / turned.length
    }

    // MARK: Following the scene

    /// Brings the world up to the scene: bodies for entities that joined, rebuilt for those whose shapes or bodies
    /// changed, moved for those moved, and gone for those that left.
    func synchronize() {
        guard let scene else { return }
        let origin = isNested ? nil : scene.physicsOrigin
        settingsEntity = isNested ? root : origin.flatMap { $0.components.has(PhysicsSimulationComponent.self) ? $0 : nil }
            ?? scene.roots.first { !$0.components.has(PhysicsSimulationComponent.self) } ?? scene.roots.first
        let settings = settingsEntity?.components[PhysicsSimulationComponent.self] ?? PhysicsSimulationComponent()
        var seen = Set<ObjectIdentifier>()
        let query = EntityQuery(where: .has(CollisionComponent.self) || .has(PhysicsBodyComponent.self)
                                    || .has(CharacterControllerComponent.self))
        for entity in scene.performQuery(query) where entity.isActive && contains(entity) {
            let id = ObjectIdentifier(entity)
            seen.insert(id)
            var config = Config(entity, in: root, options: settings.collisionOptions)
            if let record = records[id], record.entity === entity {
                config.keepScale(of: record.config)
                if record.config != config {
                    rebuild(record, config: config)
                } else {
                    follow(record, entity: entity)
                }
            } else {
                if let stale = records[id] { remove(stale) }
                records[id] = make(entity, config: config)
            }
        }
        for (id, record) in records where !seen.contains(id) {
            remove(record)
            records[id] = nil
        }
        synchronizeJoints()
        let pull = origin?.transformMatrix(relativeTo: nil).transformDirection(settings.gravity) ?? settings.gravity
        if pull != gravity {
            // Resting bodies don't notice by themselves.
            for record in records.values where record.isDynamic { b3Body_SetAwake(record.body, true) }
        }
        gravity = pull
        b3World_SetGravity(world, b3Vec3(gravity))
        let iterations = settings.solverIterations
        subStepCount = Self.subStepCount(positionIterations: iterations.positionIterations)
        let restitution = Self.restitutionIterations(velocityIterations: iterations.velocityIterations)
        if restitution != restitutionIterations {
            restitutionIterations = restitution
            b3World_SetRestitutionIterations(world, Int32(restitution))
        }
    }

    /// The meshes of the shapes last shown.
    private var shownMeshes: [ShapeResource: MeshResource] = [:]

    /// Collision shapes where their entities are: green where they move, yellow for kinematic ones, else grey, and blue for
    /// triggers.
    var debugShapes: [DebugShape] {
        guard let scene else { return [] }
        var meshes: [ShapeResource: MeshResource] = [:]
        defer { shownMeshes = meshes }
        return scene.performQuery(EntityQuery(where: .has(CollisionComponent.self))).filter(\.isActive).flatMap { entity -> [DebugShape] in
            guard let collision = entity.components[CollisionComponent.self] else { return [] }
            let color: SIMD4<Float> = if collision.mode == .trigger { SIMD4(0, 0.4, 1, 1) } else {
                switch entity.components[PhysicsBodyComponent.self]?.mode {
                case .dynamic: SIMD4(0, 1, 0, 1)
                case .kinematic: SIMD4(1, 1, 0, 1)
                default: SIMD4(0.5, 0.5, 0.5, 1)
                }
            }
            return collision.shapes.map { shape in
                let mesh = meshes[shape] ?? shownMeshes[shape] ?? MeshResource(shape: shape)
                meshes[shape] = mesh
                return DebugShape(mesh, color: color, at: entity.transformMatrix(relativeTo: nil))
            }
        }
    }

    /// The sub-steps Box3D takes each step: they stand for RealityKit's position iterations, scaled so its default 6
    /// gives Box3D's own 4, from 1 to 32.
    private(set) var subStepCount = 4

    /// The passes of Box3D's restitution solver: they stand for RealityKit's velocity iterations, scaled so its
    /// default 1 gives Box3D's own 2, from 0 to Box3D's most.
    private(set) var restitutionIterations = 2

    static func subStepCount(positionIterations: Int) -> Int {
        let iterations = min(max(positionIterations, 1), 48)
        return min((iterations * 4 + 5) / 6, 32)
    }

    static func restitutionIterations(velocityIterations: Int) -> Int {
        min(max(velocityIterations, 0), Int(B3_MAX_RESTITUTION_ITERATIONS) / 2) * 2
    }

    private func make(_ entity: Entity, config: Config) -> Record {
        let position = entity.position(relativeTo: root)
        let orientation = entity.orientation(relativeTo: root)
        var def = b3DefaultBodyDef()
        def.type = config.type
        def.position = b3Vec3(position)
        def.rotation = b3Quat(orientation)
        // Box3D would hold spins to 47 radians a second.
        def.allowFastRotation = true
        if let body = config.body {
            def.gravityScale = body.isAffectedByGravity ? 1 : 0
            def.linearDamping = body.linearDamping
            def.angularDamping = body.angularDamping
            def.isBullet = body.isContinuousCollisionDetectionEnabled
            let locked = body.isRotationLocked
            def.fixedRotation = locked.x && locked.y && locked.z
            // A recycled contact keeps its friction, which changes here as it starts and stops sliding.
            def.enableContactRecycling = body.material.staticFriction <= body.material.dynamicFriction
        }
        let record = Record(entity: entity, body: b3CreateBody(world, def), config: config, position: position,
                            orientation: orientation)
        makeShapes(record)
        if record.isDynamic, let body = config.body { setMass(record, body.massProperties) }
        if let motion = entity.components[PhysicsMotionComponent.self] { push(motion, to: record) }
        lock(record)
        return record
    }

    /// Holds a dynamic body's locked axes where it is now, with a motion lock joint to the ground: translation along
    /// any of the world's axes, and rotation about two of them, the joint turned so its free axis, z, is the third.
    /// All three rotations are held by the body's fixed rotation instead, and one alone by `hold` before each step.
    private func lock(_ record: Record) {
        if let joint = record.lock, b3Joint_IsValid(joint) { b3DestroyJoint(joint, false) }
        record.lock = nil
        record.heldAxis = nil
        guard record.isDynamic, let body = record.config.body else { return }
        let translation = [body.isTranslationLocked.x, body.isTranslationLocked.y, body.isTranslationLocked.z]
        let rotation = [body.isRotationLocked.x, body.isRotationLocked.y, body.isRotationLocked.z]
        if rotation.filter({ $0 }).count == 1, let index = rotation.firstIndex(of: true) {
            var axis = SIMD3<Float>.zero
            axis[index] = 1
            record.heldAxis = axis
        }
        let locksRotation = rotation.filter { $0 }.count == 2
        guard translation.contains(true) || locksRotation else { return }
        // The joint's axes as world axes: x, y and z, or turned a third or two thirds of the way about (1, 1, 1),
        // so z is the free rotation's axis.
        let free = locksRotation ? rotation.firstIndex(of: false)! : 2
        let axes = [[0, 1, 2], [1, 2, 0], [2, 0, 1]][(free + 1) % 3]
        let frame = free == 2 ? Quaternion.identity
            : Quaternion(angle: (free == 0 ? 2 : 4) * Float.pi / 3, around: SIMD3(1, 1, 1))
        var def = b3DefaultMotionLockJointDef()
        def.base.bodyIdA = ground
        def.base.bodyIdB = record.body
        def.base.localFrameA = b3Transform(p: b3Vec3(record.position), q: b3Quat(frame))
        def.base.localFrameB = b3Transform(p: b3Vec3(.zero), q: b3Quat(record.orientation.inverse * frame))
        def.lockLinearX = translation[axes[0]]
        def.lockLinearY = translation[axes[1]]
        def.lockLinearZ = translation[axes[2]]
        def.lockAngularXY = locksRotation
        record.lock = b3CreateMotionLockJoint(world, def)
    }

    private func makeShapes(_ record: Record) {
        let config = record.config
        var def = b3DefaultShapeDef()
        def.density = 0
        def.updateBodyMass = false
        def.filter.categoryBits = UInt64(config.filter.group.rawValue)
        def.filter.maskBits = UInt64(config.filter.mask.rawValue)
        def.isSensor = config.mode == .trigger
        def.enableSensorEvents = true
        def.enableContactEvents = true
        let material = config.body?.material ?? .default
        record.surface = Surface(material)
        def.baseMaterial.friction = material.dynamicFriction
        def.baseMaterial.userMaterialId = record.surface.id
        def.baseMaterial.restitution = material.restitution
        // A twin is the shape again as a sensor, which Box3D tells of the shapes it overlaps whatever their bodies.
        var twin = def
        twin.isSensor = true
        twin.enableContactEvents = false
        func add(_ part: ShapeResource.Part, index: Int) {
            guard let id = makeShape(part, on: record.body, def: def) else { return }
            record.shapes.append(id)
            owners[ShapeKey(id)] = ShapeOwner(record: record, index: index)
            guard config.twinned, let twinID = makeShape(part, on: record.body, def: twin) else { return }
            record.twins.append(twinID)
            twins[ShapeKey(twinID)] = ShapeOwner(record: record, index: index)
        }
        for (index, shape) in config.shapes.enumerated() {
            for part in shape.scaled(by: config.scale).parts { add(part, index: index) }
        }
        // A character's capsule stands along its up vector, about its entity, as `moveCharacter` moves it, whatever
        // the entity's scale; a character is taken to turn only about its up vector.
        if let character = config.character {
            let length = (character.up * character.up).sum().squareRoot()
            let up = length > 0 ? character.up / length : SIMD3<Float>(0, 1, 0)
            let radius = max(character.radius, 0.001)
            let part = ShapeResource.Part(geometry: .capsule(height: max(character.height, 2 * radius), radius: radius),
                                          rotation: Quaternion(turning: SIMD3(0, 1, 0), to: up))
            add(part, index: 0)
        }
        // Shapes leave a body's mass to be set; a kinematic body's is settled from them, for Box3D to step it.
        if config.type == b3_kinematicBody {
            b3Body_ApplyMassFromShapes(record.body)
        }
    }

    private func makeShape(_ part: ShapeResource.Part, on body: b3BodyId, def: b3ShapeDef) -> b3ShapeId? {
        let placement = b3Transform(p: b3Vec3(part.translation), q: b3Quat(part.rotation))
        let id: b3ShapeId
        switch part.geometry {
        case .box(let h):
            // Box3D copies a hull into its world, so one on the stack will do.
            var hull = b3MakeTransformedBoxHull(max(h.x, 0.001), max(h.y, 0.001), max(h.z, 0.001), placement)
            id = withUnsafePointer(to: &hull.base) { b3CreateHullShape(body, def, $0) }
        case .sphere(let r):
            id = b3CreateSphereShape(body, def, b3Sphere(center: b3Vec3(part.translation), radius: r))
        case .capsule(let height, let r):
            let half = max(height / 2 - r, 0.0001)
            let capsule = b3Capsule(center1: b3Vec3(part.rotation.act(SIMD3(0, -half, 0)) + part.translation),
                                    center2: b3Vec3(part.rotation.act(SIMD3(0, half, 0)) + part.translation),
                                    radius: r)
            id = b3CreateCapsuleShape(body, def, capsule)
        case .convex(let points):
            let vertices = points.map(b3Vec3.init)
            guard !vertices.isEmpty, let hull = vertices.withUnsafeBufferPointer({
                b3CreateHull($0.baseAddress!, Int32($0.count), Int32(min($0.count, 255)))
            }) else { return nil }
            defer { b3DestroyHull(hull) }
            id = b3CreateTransformedHullShape(body, def, hull, placement, b3Vec3(x: 1, y: 1, z: 1))
        case .staticMesh(let positions, let indices):
            let vertices = positions.map { b3Vec3(part.rotation.act($0) + part.translation) }
            let triangles = indices.map { Int32(bitPattern: $0) }
            var meshDef = b3MeshDef()
            meshDef.vertexCount = Int32(vertices.count)
            meshDef.triangleCount = Int32(triangles.count / 3)
            meshDef.identifyEdges = true
            let made = vertices.withUnsafeBufferPointer { v in
                triangles.withUnsafeBufferPointer { t in
                    meshDef.vertices = v.baseAddress
                    meshDef.indices = t.baseAddress
                    return b3CreateMesh(meshDef, nil, 0)
                }
            }
            guard let made else { return nil }
            meshes.pointers.append(made)
            id = b3CreateMeshShape(body, def, made, b3Vec3(x: 1, y: 1, z: 1))
        }
        return b3Shape_IsValid(id) ? id : nil
    }

    /// Gives a dynamic body its mass, centre and inertia, scaled with its entity. With a held axis, in the body's own
    /// frame, its inertia about that axis is too great for anything to turn it.
    private func setMass(_ record: Record, _ properties: PhysicsMassProperties, heldAxis: SIMD3<Float>? = nil) {
        let mass = properties.mass > 0 ? properties.mass : 1
        let turn = properties.centerOfMass.orientation
        let axes = [SIMD3<Float>(1, 0, 0), SIMD3(0, 1, 0), SIMD3(0, 0, 1)].map { turn.act($0) }
        let held = heldAxis ?? .zero
        let heldInertia = Self.heldInertia * max(properties.inertia.max(), 1e-6)
        // The principal inertia turned into the body's axes: the sum over axes of inertia × axis × axisᵀ.
        func column(_ j: Int) -> SIMD3<Float> {
            (0..<3).reduce(SIMD3<Float>.zero) { sum, k in sum + axes[k] * (properties.inertia[k] * axes[k][j]) }
                + held * (heldInertia * held[j])
        }
        let data = b3MassData(mass: mass, center: b3Vec3(properties.centerOfMass.position * record.config.scale),
                              inertia: b3Matrix3(cx: b3Vec3(column(0)), cy: b3Vec3(column(1)), cz: b3Vec3(column(2))))
        b3Body_SetMassData(record.body, data)
    }

    /// How many times its greatest inertia a body has about an axis its rotation is held about: enough that a step
    /// hardly turns it, and few enough that the inertia, turned into the body's frame, keeps a positive determinant
    /// in floats.
    static let heldInertia: Float = 1e4

    /// Holds a body's rotation about one world axis, before a step: Box3D's motion lock holds two axes or none, so
    /// the body's inertia about the axis, in its frame as it's turned now, is made too great to turn, and its spin
    /// about the axis is taken away. As with the other locks, it holds the body's spin, not where it's turned to.
    private func hold(_ record: Record) {
        guard let axis = record.heldAxis, let body = record.config.body, b3Body_IsValid(record.body) else { return }
        let rotation = Quaternion(b3Body_GetRotation(record.body))
        setMass(record, body.massProperties, heldAxis: rotation.inverse.act(axis))
        let spin = SIMD3(b3Body_GetAngularVelocity(record.body))
        b3Body_SetAngularVelocity(record.body, b3Vec3(spin - axis * (spin * axis).sum()))
    }

    /// Takes the entity's moves, and velocities, that the simulation didn't make.
    private func follow(_ record: Record, entity: Entity) {
        if let motion = entity.components[PhysicsMotionComponent.self], motion != record.motion {
            push(motion, to: record)
        }
        guard record.config.type != b3_kinematicBody || record.movesEntity else { return }
        let position = entity.position(relativeTo: root)
        let orientation = entity.orientation(relativeTo: root)
        guard !Self.same(position, orientation, record.position, record.orientation) else { return }
        b3Body_SetTransform(record.body, b3Vec3(position), b3Quat(orientation))
        if record.config.type != b3_staticBody { b3Body_SetAwake(record.body, true) }
        record.position = position
        record.orientation = orientation
        // Locked where it was put.
        if record.lock != nil { lock(record) }
    }

    /// Puts shapes without a physics body where their entities have moved to since the last step, to be cast at, and gives
    /// those put: the next step moves them there for what's in their way. A kinematic body's met where its last step left
    /// it, as in RealityKit.
    func placeLooseShapes() -> [Record] {
        records.values.filter { record in
            guard record.config.type == b3_kinematicBody, record.config.body == nil, let entity = record.entity else { return false }
            let position = entity.position(relativeTo: root), orientation = entity.orientation(relativeTo: root)
            guard !Self.same(position, orientation, record.position, record.orientation) else { return false }
            b3Body_SetTransform(record.body, b3Vec3(position), b3Quat(orientation))
            return true
        }
    }

    private func push(_ motion: PhysicsMotionComponent, to record: Record) {
        record.motion = motion
        guard record.config.type != b3_staticBody else { return }
        b3Body_SetLinearVelocity(record.body, b3Vec3(motion.linearVelocity))
        b3Body_SetAngularVelocity(record.body, b3Vec3(motion.angularVelocity))
    }

    private func rebuild(_ record: Record, config: Config) {
        guard let entity = record.entity else { return }
        let linear = SIMD3(b3Body_GetLinearVelocity(record.body))
        let angular = SIMD3(b3Body_GetAngularVelocity(record.body))
        remove(record)
        let made = make(entity, config: config)
        if made.config.type != b3_staticBody, entity.components[PhysicsMotionComponent.self] == nil {
            b3Body_SetLinearVelocity(made.body, b3Vec3(linear))
            b3Body_SetAngularVelocity(made.body, b3Vec3(angular))
        }
        records[ObjectIdentifier(entity)] = made
    }

    /// Takes a body out of the world. Its touches end when the update does, unless new shapes keep them.
    private func remove(_ record: Record) {
        for shape in record.shapes + record.twins {
            let key = ShapeKey(shape)
            owners[key] = nil
            twins[key] = nil
            for touch in touches.values {
                for pair in touch.contacts.keys where pair.first == key || pair.second == key {
                    touch.contacts[pair] = nil
                }
            }
        }
        // Its joint goes with it.
        if b3Body_IsValid(record.body) { b3DestroyBody(record.body) }
        record.shapes = []
        record.twins = []
        record.lock = nil
    }

    static func same(_ p: SIMD3<Float>, _ q: Quaternion, _ p2: SIMD3<Float>, _ q2: Quaternion) -> Bool {
        let dp = p - p2
        let dq = abs(abs(simd_dot_(q.vector, q2.vector)) - 1)
        return (dp * dp).sum() < 1e-10 && dq < 1e-6
    }

    // MARK: Stepping

    #if (canImport(CoreMedia) && canImport(Darwin))
    /// The clock it simulates by, if it's been given one, and that clock's time when it last did.
    private var clock: (clock: CMClockOrTimebase, last: TimeInterval)?
    #endif

    /// The time that's passed and hasn't been stepped through; nil until it has bodies and has taken a step.
    private var owed: TimeInterval?

    /// How many steps to take after some time, as RealityKit was measured to: one at first, whatever the time, and then
    /// one for each sixtieth of a second that's passed, or has but for a twentieth of that. No more than four are owed,
    /// so a slow frame slows the simulation down.
    func steps(after deltaTime: TimeInterval) -> Int {
        guard !records.isEmpty else {
            owed = nil
            return 0
        }
        guard var time = owed else {
            owed = 0
            return 1
        }
        time = min(time + max(deltaTime, 0), Self.stepLength * Double(Self.maximumSteps))
        var count = 0
        while time > Self.stepLength * 0.95 {
            count += 1
            time = max(time - Self.stepLength, 0)
        }
        owed = time
        return count
    }

    func update(deltaTime: TimeInterval) {
        synchronize()
        var deltaTime = deltaTime
        #if (canImport(CoreMedia) && canImport(Darwin))
        if let own = settingsEntity?.components[PhysicsSimulationComponent.self]?.ownClock {
            let now = CMSyncGetTime(own).seconds
            deltaTime = clock.map { $0.clock === own ? max(now - $0.last, 0) : 0 } ?? 0
            clock = (own, now)
        } else {
            clock = nil
        }
        #endif
        let count = steps(after: deltaTime)
        guard count > 0 else { return }
        let step = Float(Self.stepLength)

        // Kinematic bodies follow their entities, there by the update's end.
        var targets: [(record: Record, position: SIMD3<Float>, orientation: Quaternion)] = []
        for record in records.values where record.config.type == b3_kinematicBody && !record.movesEntity {
            guard let entity = record.entity else { continue }
            targets.append((record, entity.position(relativeTo: root), entity.orientation(relativeTo: root)))
        }
        let starts = targets.map { ($0.record.position, $0.record.orientation) }

        let forces = readForceStates()
        let announcesStart = scene?.hasSubscribers(to: PhysicsSimulationEvents.WillSimulate.self) ?? false
        let announcesEnd = scene?.hasSubscribers(to: PhysicsSimulationEvents.DidSimulate.self) ?? false

        for index in 0..<count {
            let t = Float(index + 1) / Float(count)
            for (target, start) in zip(targets, starts) where b3Body_IsValid(target.record.body) {
                let position = start.0 + (target.position - start.0) * t
                let orientation = Quaternion.slerp(from: start.1, to: target.orientation, t: t)
                b3Body_SetTargetTransform(target.record.body, b3Transform(p: b3Vec3(position), q: b3Quat(orientation)),
                                          step, true)
            }
            if announcesStart, let settingsEntity {
                scene?.post(PhysicsSimulationEvents.WillSimulate(deltaTime: TimeInterval(step),
                                                                 simulationEntity: settingsEntity))
                // Subscribers may have moved and pushed things.
                synchronize()
            }
            for record in records.values where record.heldAxis != nil { hold(record) }
            if index == 0 { applyPending() }
            applyForceEffects(forces, step: step)
            for joint in joints.values where joint.keepsLimits { joint.keepLimits(step: step, gravity: gravity) }
            for record in records.values where record.isDynamic { limitSpin(record) }
            noteSliding()
            b3World_Step(world, step, Int32(subStepCount))
            collectEvents()
            if announcesEnd, let settingsEntity {
                writeBack()
                scene?.post(PhysicsSimulationEvents.DidSimulate(deltaTime: TimeInterval(step),
                                                                simulationEntity: settingsEntity))
            }
        }
        pending.removeAll()

        for target in targets {
            let body = target.record.body
            // Box3D leaves one where it was when it'd move no faster than what's asleep, as over a long update.
            if b3Body_IsValid(body), !Self.same(SIMD3(b3Body_GetPosition(body)), Quaternion(b3Body_GetRotation(body)), target.position, target.orientation) {
                b3Body_SetTransform(body, b3Vec3(target.position), b3Quat(target.orientation))
            }
            target.record.position = target.position
            target.record.orientation = target.orientation
        }
        writeBack()
        finishTouches()
        postOutgoing()
    }

    private func postOutgoing() {
        let events = outgoing
        outgoing.removeAll()
        for post in events { post() }
    }

    private func limitSpin(_ record: Record) {
        let spin = SIMD3<Float>(b3Body_GetAngularVelocity(record.body)), speed = (spin * spin).sum().squareRoot()
        guard speed > Self.maximumSpin else { return }
        b3Body_SetAngularVelocity(record.body, b3Vec3(spin * (Self.maximumSpin / speed)))
    }

    /// Notes what slides over each surface that holds still harder than it slides, for `mixFriction` to read in the step.
    private func noteSliding() {
        for record in records.values where record.surface.holds && b3Body_IsValid(record.body) {
            record.surface.slidingOver.removeAll()
            let capacity = b3Body_GetContactCapacity(record.body)
            guard capacity > 0 else { continue }
            let contacts = [b3ContactData](unsafeUninitializedCapacity: Int(capacity)) { buffer, count in
                count = Int(b3Body_GetContactData(record.body, buffer.baseAddress!, capacity))
            }
            for contact in contacts where Self.isSliding(contact) {
                let a = owners[ShapeKey(contact.shapeIdA)]?.record, b = owners[ShapeKey(contact.shapeIdB)]?.record
                guard let other = a === record ? b : a else { continue }
                record.surface.slidingOver.insert(other.surface.id)
            }
        }
    }

    /// Whether the bodies of a contact pass each other at any of its points faster than a centimetre a second.
    private static func isSliding(_ contact: b3ContactData) -> Bool {
        let bodyA = b3Shape_GetBody(contact.shapeIdA), bodyB = b3Shape_GetBody(contact.shapeIdB)
        let velocity = SIMD3<Float>(b3Body_GetLinearVelocity(bodyB)) - SIMD3<Float>(b3Body_GetLinearVelocity(bodyA))
        let spinA = SIMD3<Float>(b3Body_GetAngularVelocity(bodyA)), spinB = SIMD3<Float>(b3Body_GetAngularVelocity(bodyB))
        for index in 0..<Int(contact.manifoldCount) {
            guard let manifold = contact.manifolds?[index] else { continue }
            let normal = SIMD3<Float>(manifold.normal)
            for pointIndex in 0..<Int(manifold.pointCount) {
                let point = manifold.points[pointIndex]
                let passing = velocity + spinB.cross(SIMD3(point.anchorB)) - spinA.cross(SIMD3(point.anchorA))
                let along = passing - normal * (passing * normal).sum()
                if (along * along).sum() > 0.0001 { return true }
            }
        }
        return false
    }

    private func applyPending() {
        for item in pending.values {
            guard let entity = item.entity, let record = records[ObjectIdentifier(entity)],
                  record.config.type == b3_dynamicBody else { continue }
            let body = record.body
            for (force, position) in item.forces {
                if let position { b3Body_ApplyForce(body, b3Vec3(force), b3Vec3(position), true) }
                else { b3Body_ApplyForceToCenter(body, b3Vec3(force), true) }
            }
            for torque in item.torques { b3Body_ApplyTorque(body, b3Vec3(torque), true) }
            for (impulse, position) in item.impulses {
                if let position { b3Body_ApplyLinearImpulse(body, b3Vec3(impulse), b3Vec3(position), true) }
                else { b3Body_ApplyLinearImpulseToCenter(body, b3Vec3(impulse), true) }
            }
            for impulse in item.angularImpulses { b3Body_ApplyAngularImpulse(body, b3Vec3(impulse), true) }
        }
    }

    /// Moves the entities of bodies the simulation moves, and gives them their velocities.
    private func writeBack() {
        for record in records.values where record.movesEntity {
            guard let entity = record.entity else { continue }
            // A body may have come to rest since its entity was last moved to it, even from its start in one slow update.
            let now = Record.Written(record.body)
            guard b3Body_IsAwake(record.body) || now != record.written else { continue }
            record.written = now
            entity.setPosition(now.position, relativeTo: root)
            entity.setOrientation(now.orientation.normalized, relativeTo: root)
            // A simulation entity with a body of its own takes the space with it.
            if entity === root { b3Body_SetTransform(record.body, b3Vec3(.zero), b3Quat(.identity)) }
            record.position = entity.position(relativeTo: root)
            record.orientation = entity.orientation(relativeTo: root)
            if entity.components.has(PhysicsMotionComponent.self) {
                let motion = PhysicsMotionComponent(linearVelocity: now.linearVelocity, angularVelocity: now.angularVelocity)
                record.motion = motion
                entity.components.set(motion)
            }
        }
    }

    // MARK: Events

    private func collectEvents() {
        let contacts = b3World_GetContactEvents(world)
        for index in 0..<Int(contacts.beginCount) {
            let event = contacts.beginEvents![index]
            began(event.shapeIdA, event.shapeIdB, contact: event.contactId)
        }
        for index in 0..<Int(contacts.endCount) {
            let event = contacts.endEvents![index]
            ended(event.shapeIdA, event.shapeIdB)
        }
        let sensors = b3World_GetSensorEvents(world)
        for index in 0..<Int(sensors.beginCount) {
            let event = sensors.beginEvents![index]
            // A twin's events are of the kinematic shapes it meets: other bodies' touches Box3D tells of itself.
            if twins[ShapeKey(event.visitorShapeId)] != nil { continue }
            if twins[ShapeKey(event.sensorShapeId)] != nil {
                guard let visitor = owners[ShapeKey(event.visitorShapeId)],
                      visitor.record.config.type == b3_kinematicBody,
                      !b3Shape_IsSensor(event.visitorShapeId) else { continue }
            }
            began(event.sensorShapeId, event.visitorShapeId, contact: nil)
        }
        for index in 0..<Int(sensors.endCount) {
            let event = sensors.endEvents![index]
            ended(event.sensorShapeId, event.visitorShapeId)
        }
    }

    private func began(_ a: b3ShapeId, _ b: b3ShapeId, contact: b3ContactId?) {
        guard let ownerA = toucher(a), let ownerB = toucher(b),
              let entityA = ownerA.record.entity, let entityB = ownerB.record.entity, entityA !== entityB else { return }
        let key = EntityPair(entityA, entityB)
        if let touch = touches[key], touch.entityA != nil, touch.entityB != nil {
            touch.contacts[ShapePair(a, b)] = .some(contact)
            return
        }
        let touch = Touch(entityA, entityB)
        touch.contacts[ShapePair(a, b)] = .some(contact)
        touches[key] = touch
        let (first, second) = pushed(entityA, entityB)
        let report = report(contact, entityA: first, entityB: second)
        tell(first, second, report.contacts) {
            CollisionEvents.Began(entityA: $0, entityB: $1, position: report.position, impulse: report.impulse,
                                  impulseDirection: report.direction, penetrationDistance: report.penetration,
                                  contacts: $2)
        }
    }

    /// Two touching entities, the one that's pushed first: the one that moves, or of two, the one that joined last.
    private func pushed(_ a: Entity, _ b: Entity) -> (Entity, Entity) {
        func rank(_ entity: Entity) -> (Int, Int) {
            let record = records[ObjectIdentifier(entity)]
            return (record?.isDynamic == true ? 1 : 0, record?.number ?? 0)
        }
        return rank(a) > rank(b) ? (a, b) : (b, a)
    }

    /// Tells of a touch once the step's done, from the first entity's side and then the second's.
    private func tell<E: Event>(_ first: Entity, _ second: Entity, _ contacts: [Contact],
                                _ event: (Entity, Entity, [Contact]) -> E) {
        let scene = scene
        let events = [event(first, second, contacts), event(second, first, contacts.map(\.reversed))]
        outgoing.append { for event in events { scene?.post(event) } }
    }

    /// The entity whose shape, or its twin, touches.
    private func toucher(_ shape: b3ShapeId) -> ShapeOwner? {
        owners[ShapeKey(shape)] ?? twins[ShapeKey(shape)]
    }

    private func ended(_ a: b3ShapeId, _ b: b3ShapeId) {
        guard let ownerA = toucher(a), let ownerB = toucher(b),
              let entityA = ownerA.record.entity, let entityB = ownerB.record.entity else { return }
        touches[EntityPair(entityA, entityB)]?.contacts[ShapePair(a, b)] = nil
    }

    /// Ends the touches with no shapes touching, and tells of those that go on.
    private func finishTouches() {
        for (key, touch) in touches {
            guard let entityA = touch.entityA, let entityB = touch.entityB else {
                touches[key] = nil
                continue
            }
            if touch.contacts.isEmpty {
                touches[key] = nil
                let (first, second) = pushed(entityA, entityB)
                tell(first, second, []) { first, second, _ in CollisionEvents.Ended(entityA: first, entityB: second) }
            } else if touch.isNew {
                touch.isNew = false
            } else {
                let contact = touch.contacts.values.lazy.compactMap { $0 }.first
                let (first, second) = pushed(entityA, entityB)
                let report = report(contact, entityA: first, entityB: second)
                tell(first, second, report.contacts) {
                    CollisionEvents.Updated(entityA: $0, entityB: $1, position: report.position, impulse: report.impulse,
                                            impulseDirection: report.direction, penetrationDistance: report.penetration,
                                            contacts: $2)
                }
            }
        }
    }

    /// Where and how hard a contact touches, as it pushes the first entity; without a contact, it's at the second
    /// entity. Each point's own is there when either entity asks for full contact information.
    func report(_ contact: b3ContactId?, entityA: Entity, entityB: Entity)
        -> (position: SIMD3<Float>, impulse: Float, direction: SIMD3<Float>, penetration: Float, contacts: [Contact]) {
        guard let contact, b3Contact_IsValid(contact) else {
            // RealityKit doesn't say where a trigger's met.
            let isTrigger = [entityA, entityB].contains { $0.components[CollisionComponent.self]?.mode == .trigger }
            return (isTrigger ? .zero : entityB.position(relativeTo: nil), 0, .zero, 0, [])
        }
        let data = b3Contact_GetData(contact)
        let wantsAll = [entityA, entityB].contains {
            $0.components[CollisionComponent.self]?.collisionOptions.contains(.fullContactInformation) ?? false
        }
        let center = SIMD3(b3Body_GetWorldCenter(b3Shape_GetBody(data.shapeIdA)))
        // Box3D's normals go from its first shape to its second, and these from the second entity to the first.
        let side: Float = owners[ShapeKey(data.shapeIdA)]?.record.entity === entityA ? -1 : 1
        var sum = SIMD3<Float>.zero
        var points = 0
        var impulse: Float = 0
        var direction = SIMD3<Float>.zero
        var penetration: Float = 0
        var contacts: [Contact] = []
        for index in 0..<Int(data.manifoldCount) {
            let manifold = data.manifolds![index]
            direction = worldDirection(SIMD3(manifold.normal) * side)
            for pointIndex in 0..<Int(manifold.pointCount) {
                let point = manifold.points[pointIndex]
                let place = worldPosition(center + SIMD3(point.anchorA))
                sum += place
                points += 1
                impulse += point.totalNormalImpulse
                penetration = max(penetration, -point.separation)
                guard wantsAll else { continue }
                contacts.append(Contact(point: place, normal: direction, impulse: point.totalNormalImpulse,
                                        impulseDirection: direction, penetrationDistance: -point.separation))
            }
        }
        let position = points > 0 ? sum / Float(points) : entityB.position(relativeTo: nil)
        return (position, impulse, direction, penetration, contacts)
    }

    // MARK: Forces

    private func pending(for entity: Entity, _ change: (inout Pending) -> Void) {
        let id = ObjectIdentifier(entity)
        var item = pending[id] ?? Pending(entity: entity)
        change(&item)
        pending[id] = item
    }

    func addForce(_ force: SIMD3<Float>, at position: SIMD3<Float>?, on entity: Entity) {
        pending(for: entity) { $0.forces.append((force, position)) }
    }

    func addTorque(_ torque: SIMD3<Float>, on entity: Entity) {
        pending(for: entity) { $0.torques.append(torque) }
    }

    func clearForces(on entity: Entity) {
        pending(for: entity) {
            $0.forces.removeAll()
            $0.torques.removeAll()
        }
    }

    func applyImpulse(_ impulse: SIMD3<Float>, at position: SIMD3<Float>?, on entity: Entity) {
        pending(for: entity) { $0.impulses.append((impulse, position)) }
    }

    func applyAngularImpulse(_ impulse: SIMD3<Float>, on entity: Entity) {
        pending(for: entity) { $0.angularImpulses.append(impulse) }
    }

    /// Puts an entity's body where the entity is, stopped.
    func reset(_ entity: Entity) {
        synchronize()
        if let record = records[ObjectIdentifier(entity)], record.entity === entity {
            let position = entity.position(relativeTo: root)
            let orientation = entity.orientation(relativeTo: root)
            b3Body_SetTransform(record.body, b3Vec3(position), b3Quat(orientation))
            if record.config.type != b3_staticBody {
                b3Body_SetLinearVelocity(record.body, b3Vec3(.zero))
                b3Body_SetAngularVelocity(record.body, b3Vec3(.zero))
            }
            record.position = position
            record.orientation = orientation
            if entity.components.has(PhysicsMotionComponent.self) {
                let stopped = PhysicsMotionComponent()
                record.motion = stopped
                entity.components.set(stopped)
            }
            pending[ObjectIdentifier(entity)] = nil
        }
    }

    /// The entity a Box3D shape belongs to, and which of its shapes it is.
    func owner(of shape: b3ShapeId) -> (entity: Entity, index: Int)? {
        guard let owner = owners[ShapeKey(shape)], let entity = owner.record.entity else { return nil }
        return (entity, owner.index)
    }
}

extension Contact {

    /// It from the other entity's side.
    var reversed: Contact {
        Contact(point: point, normal: -normal, impulse: impulse, impulseDirection: -impulseDirection,
                penetrationDistance: penetrationDistance)
    }
}

/// How a body's shapes rub. Their material's identifier is its address, as Box3D's callbacks are given nothing more.
final class Surface: @unchecked Sendable {

    let staticFriction: Float
    let dynamicFriction: Float
    /// The identifiers of the surfaces it slides over, changed only between steps.
    var slidingOver: Set<UInt64> = []

    init(_ material: PhysicsMaterialResource) {
        staticFriction = material.staticFriction
        dynamicFriction = material.dynamicFriction
    }

    /// Whether it holds what's still harder than it slows what slides.
    var holds: Bool { staticFriction > dynamicFriction }

    var id: UInt64 { UInt64(UInt(bitPattern: Unmanaged.passUnretained(self).toOpaque())) }

    /// The surface of a shape that's in the world, whose record keeps it.
    static func named(_ id: UInt64) -> Surface? {
        UnsafeRawPointer(bitPattern: UInt(id)).map { Unmanaged<Surface>.fromOpaque($0).takeUnretainedValue() }
    }
}

/// Two materials' friction: what they slide with, or hold with when they don't slide and that's more.
private func mixFriction(_ a: Float, _ materialA: UInt64, _ b: Float, _ materialB: UInt64) -> Float {
    let sliding = a * b
    guard let first = Surface.named(materialA), let second = Surface.named(materialB), first.holds || second.holds,
          !first.slidingOver.contains(materialB), !second.slidingOver.contains(materialA) else { return sliding }
    return max(sliding, first.staticFriction * second.staticFriction)
}

/// Two materials' restitution, mixed.
private func averageMaterial(_ a: Float, _ materialA: UInt64, _ b: Float, _ materialB: UInt64) -> Float {
    (a + b) / 2
}

private func simd_dot_(_ a: SIMD4<Float>, _ b: SIMD4<Float>) -> Float {
    (a * b).sum()
}

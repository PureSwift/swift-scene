//
//  Types.swift
//  Physics3D
//
//  The world types of Box3D's types.h: tasks, callbacks, definitions,
//  profiles and counters, events, query results and debug draw, laid out as
//  C lays them out. SPDX-FileCopyrightText: 2025 Erin Catto
//  SPDX-License-Identifier: MIT
//
//  The collision, mesh, height field, compound and shape types of types.h
//  are in CollisionTypes.swift, MeshTypes.swift, HeightFieldTypes.swift,
//  CompoundTypes.swift and ShapeTypes.swift; the ids of id.h in Id.swift.
//
//  Callbacks are as Physics2D has them. A callback whose arguments C can
//  represent is a `@convention(c)` function pointer, as in C. One that takes
//  a Box3D struct or enum, such as a `b3ShapeId` or a `b3TaskType`, can't be
//  `@convention(c)`, as Swift doesn't represent its own structs in C; it's
//  `@convention(thin)`, a bare function pointer with no context. Either is
//  one word wide, and nil is a null pointer, so a struct holding an optional
//  one (`b3WorldDef.enqueueTask`, `b3DebugDraw.DrawShapeFcn`) is laid out as
//  C's. Either takes a global function or a closure that captures nothing;
//  pass state through the `void*` context, as in C. In Swift 6 language mode
//  a function name doesn't yet convert to `@convention(thin)`: wrap it in a
//  closure literal, `{ a, b, c in myFilter(a, b, c) }`.
//
//  One difference from C: a `@convention(thin)` function taking a struct
//  wider than 16 bytes crashes the Swift 6.4 compiler (its LoadableByAddress
//  pass) wherever one is made, closure or function. So the debug draw
//  callbacks that take a `b3WorldTransform` or a `b3AABB` (`DrawShapeFcn`,
//  `DrawTransformFcn`, `DrawBoundsFcn`, `DrawBoxFcn`) take it by
//  `UnsafePointer` instead, valid for the call. The structs keep C's layout.
//
//  The recording and replay types of box3d.h aren't ported: recording and
//  replay are left out.
//

// MARK: Tasks

/// The task type for the pull model.
/// @ingroup world
public struct b3TaskType: RawRepresentable, Equatable, Sendable {
    public var rawValue: UInt32

    @inline(__always)
    public init(rawValue: UInt32) {
        self.rawValue = rawValue
    }
}

/// Finding pairs of potentially colliding shapes. The broad-phase.
public let b3_taskPairs = b3TaskType(rawValue: 0)
/// Computing contact manifolds. The narrow-phase.
public let b3_taskCollide = b3TaskType(rawValue: 1)
/// Rebuilding the bounding volume hierarchy. A long running side task.
public let b3_taskTreeRebuild = b3TaskType(rawValue: 2)
/// Splitting an island in order to let an island sleep.
public let b3_taskIslandSplit = b3TaskType(rawValue: 3)
/// Solving constraints.
public let b3_taskSolver = b3TaskType(rawValue: 4)
/// Updating body transforms and shape bounding boxes.
public let b3_taskFinalize = b3TaskType(rawValue: 5)
/// Continuous collision detection.
public let b3_taskContinuous = b3TaskType(rawValue: 6)
/// Sensor overlaps and events.
public let b3_taskSensors = b3TaskType(rawValue: 7)
/// The type count.
public let b3_taskTypeCount = b3TaskType(rawValue: 8)

/// Task interface
/// This is the prototype for a Box3D task. Your task system is expected to run this callback on a
/// worker thread, exactly once per enqueue, passing back the same taskContext pointer supplied to
/// b3EnqueueTaskCallback.
/// @ingroup world
public typealias b3TaskCallback = @convention(c) (_ taskContext: UnsafeMutableRawPointer?) -> Void

/// These functions can be provided to Box3D to invoke a task system.
/// Returns a pointer to the user's task object. May be nullptr. A nullptr indicates to Box3D that
/// the work was executed serially within the callback and there is no need to call
/// b3FinishTaskCallback. Otherwise the returned value must be non-null will be passed to
/// b3FinishTaskCallback as the userTask.
/// @param task the Box3D task to be called by the scheduler
/// @param taskContext the Box3D context object that the scheduler must pass to the task
/// @param userContext the scheduler context object that is opaque to Box3D
/// @param taskType the task type that the scheduler can use for diagnostics
/// @ingroup world
public typealias b3EnqueueTaskCallback = @convention(thin) (
    _ task: b3TaskCallback?, _ taskContext: UnsafeMutableRawPointer?, _ userContext: UnsafeMutableRawPointer?, _ taskType: b3TaskType
) -> UnsafeMutableRawPointer?

/// Finishes a user task object that wraps a Box3D task. This must block until the task has
/// completed. This callback is optional.
/// @ingroup world
public typealias b3FinishTaskCallback = @convention(c) (_ userTask: UnsafeMutableRawPointer?, _ userContext: UnsafeMutableRawPointer?) -> Void

/// A task in the pull model.
/// @ingroup world
public struct b3Task {
    /// The task function.
    public var fcn: b3TaskCallback?
    /// The context that must be passed to the task function.
    public var context: UnsafeMutableRawPointer?
    /// The task type. Informational.
    public var type: b3TaskType
    /// Is this task deferred? This indicates that this task must be joined
    /// at a later stage instead of immediately before the next stage.
    /// @see b3TaskBatch::joinTasks
    public var deferred: Bool

    public init(
        fcn: b3TaskCallback? = nil,
        context: UnsafeMutableRawPointer? = nil,
        type: b3TaskType = b3TaskType(rawValue: 0),
        deferred: Bool = false
    ) {
        self.fcn = fcn
        self.context = context
        self.type = type
        self.deferred = deferred
    }
}

/// A batch of tasks for the pull model.
/// @ingroup world
public struct b3TaskBatch {
    /// The regular tasks that must be executed in this stage.
    public var tasks: UnsafePointer<b3Task>?
    /// The task count.
    public var count: Int32
    /// Earlier tasks that must now be joined before the next stage.
    public var joinTasks: UnsafePointer<b3Task>?
    /// The join task count.
    public var joinCount: Int32

    public init(tasks: UnsafePointer<b3Task>? = nil, count: Int32 = 0, joinTasks: UnsafePointer<b3Task>? = nil, joinCount: Int32 = 0) {
        self.tasks = tasks
        self.count = count
        self.joinTasks = joinTasks
        self.joinCount = joinCount
    }
}

// MARK: Callbacks

/// The user needs to be able to create debug draw shapes for multi-pass rendering to work
/// efficiently. These user shapes are created and destroyed via callback so they can be bound to
/// shape lifetime and scaling updates.
/// @ingroup debug_draw
public typealias b3CreateDebugShapeCallback = @convention(thin) (
    _ debugShape: UnsafePointer<b3DebugShape>?, _ userContext: UnsafeMutableRawPointer?
) -> UnsafeMutableRawPointer?

/// Destroys a user debug draw shape. @see b3CreateDebugShapeCallback
/// @ingroup debug_draw
public typealias b3DestroyDebugShapeCallback = @convention(c) (_ userShape: UnsafeMutableRawPointer?, _ userContext: UnsafeMutableRawPointer?) -> Void

/// Optional friction mixing callback. This intentionally provides no context objects because this
/// is called from a worker thread.
/// @warning This function should not attempt to modify Box3D state or user application state.
/// @ingroup world
public typealias b3FrictionCallback = @convention(c) (
    _ frictionA: Float, _ userMaterialIdA: UInt64, _ frictionB: Float, _ userMaterialIdB: UInt64
) -> Float

/// Optional restitution mixing callback. This intentionally provides no context objects because
/// this is called from a worker thread.
/// @warning This function should not attempt to modify Box3D state or user application state.
/// @ingroup world
public typealias b3RestitutionCallback = @convention(c) (
    _ restitutionA: Float, _ userMaterialIdA: UInt64, _ restitutionB: Float, _ userMaterialIdB: UInt64
) -> Float

/// Prototype for a contact filter callback.
/// This is called when a contact pair is considered for collision. This allows you to
/// perform custom logic to prevent collision between shapes. This is only called if
/// one of the two shapes has custom filtering enabled. @see b3ShapeDef.
/// Notes:
/// - this function must be thread-safe
/// - this is only called if one of the two shapes has enabled custom filtering
/// - this is called only for awake dynamic bodies
/// Return false if you want to disable the collision
/// @warning Do not attempt to modify the world inside this callback
/// @ingroup world
public typealias b3CustomFilterFcn = @convention(thin) (
    _ shapeIdA: b3ShapeId, _ shapeIdB: b3ShapeId, _ context: UnsafeMutableRawPointer?
) -> Bool

/// Prototype for a pre-solve callback.
/// This is called after a contact is updated. This allows you to inspect a
/// collision before it goes to the solver.
/// Notes:
/// - this function must be thread-safe
/// - this is only called if the shape has enabled pre-solve events
/// - this may be called for awake dynamic bodies and sensors
/// - this is not called for sensors
/// Return false if you want to disable the contact this step
/// This has limited information because it is used during CCD which does not have the
/// full contact manifold.
/// @warning Do not attempt to modify the world inside this callback
/// @ingroup world
public typealias b3PreSolveFcn = @convention(thin) (
    _ shapeIdA: b3ShapeId, _ shapeIdB: b3ShapeId, _ point: b3Pos, _ normal: b3Vec3, _ context: UnsafeMutableRawPointer?
) -> Bool

/// Prototype callback for overlap queries.
/// Called for each shape found in the query.
/// @see b3World_OverlapAABB
/// @return false to terminate the query.
/// @ingroup world
public typealias b3OverlapResultFcn = @convention(thin) (_ shapeId: b3ShapeId, _ context: UnsafeMutableRawPointer?) -> Bool

/// Prototype callback for ray casts.
/// Called for each shape found in the query. You control how the ray cast
/// proceeds by returning a float:
/// return -1: ignore this shape and continue
/// return 0: terminate the ray cast
/// return fraction: clip the ray to this point
/// return 1: don't clip the ray and continue
/// @param shapeId the shape hit by the ray
/// @param point the point of initial intersection
/// @param normal the normal vector at the point of intersection
/// @param fraction the fraction along the ray at the point of intersection
/// @param userMaterialId the shape or triangle surface type
/// @param triangleIndex the triangle index for mesh or height field shapes or -1 for other shape
/// types
/// @param childIndex the child shape index for compound shapes
/// @param context the user context
/// @return -1 to filter, 0 to terminate, fraction to clip the ray for closest hit, 1 to continue
/// @see b3World_CastRay
/// @ingroup world
public typealias b3CastResultFcn = @convention(thin) (
    _ shapeId: b3ShapeId, _ point: b3Pos, _ normal: b3Vec3, _ fraction: Float, _ userMaterialId: UInt64,
    _ triangleIndex: Int32, _ childIndex: Int32, _ context: UnsafeMutableRawPointer?
) -> Float

/// Used to collect collision planes for character movers.
/// Return true to continue gathering planes.
public typealias b3PlaneResultFcn = @convention(thin) (
    _ shapeId: b3ShapeId, _ plane: UnsafePointer<b3PlaneResult>?, _ planeCount: Int32, _ context: UnsafeMutableRawPointer?
) -> Bool

/// Used to filter shapes for shape casting character movers.
/// Return true to accept the collision
public typealias b3MoverFilterFcn = @convention(thin) (_ shapeId: b3ShapeId, _ context: UnsafeMutableRawPointer?) -> Bool

// MARK: World

/// Optional world capacities that can be use to avoid run-time allocations. The biggest benefit of these it to avoid
/// the associated memory copy costs for large worlds.
/// @ingroup world
public struct b3Capacity: Sendable {
    /// Number of expected static shapes.
    public var staticShapeCount: Int32
    /// Number of expected dynamic and kinematic shapes.
    public var dynamicShapeCount: Int32
    /// Number of expected static bodies.
    public var staticBodyCount: Int32
    /// Number of expected dynamic and kinematic bodies.
    public var dynamicBodyCount: Int32
    /// Number of expected contacts.
    public var contactCount: Int32

    public init(
        staticShapeCount: Int32 = 0,
        dynamicShapeCount: Int32 = 0,
        staticBodyCount: Int32 = 0,
        dynamicBodyCount: Int32 = 0,
        contactCount: Int32 = 0
    ) {
        self.staticShapeCount = staticShapeCount
        self.dynamicShapeCount = dynamicShapeCount
        self.staticBodyCount = staticBodyCount
        self.dynamicBodyCount = dynamicBodyCount
        self.contactCount = contactCount
    }
}

/// World definition used to create a simulation world. Must be initialized using b3DefaultWorldDef.
/// @ingroup world
public struct b3WorldDef {
    /// Gravity vector. Box3D has no up-vector defined.
    public var gravity: b3Vec3
    /// Restitution speed threshold, usually in m/s. Collisions above this
    /// speed have restitution applied (will bounce).
    public var restitutionThreshold: Float
    /// Number of iterations of the restitution solver. More iterations can lead to less box
    /// spinning.
    /// @see B3_MAX_RESTITUTION_ITERATIONS
    public var restitutionIterations: Int32
    /// Enable full contact propagation in the restitution solver. Expensive.
    public var enableRestitutionPropagation: Bool
    /// Hit event speed threshold, usually in m/s. Collisions above this
    /// speed can generate hit events if the shape also enables hit events.
    public var hitEventThreshold: Float
    /// Contact stiffness. Cycles per second. Increasing this increases the speed of overlap
    /// recovery, but can introduce jitter.
    public var contactHertz: Float
    /// Contact bounciness. Non-dimensional. You can speed up overlap recovery by decreasing this
    /// with the trade-off that overlap resolution becomes more energetic.
    public var contactDampingRatio: Float
    /// This parameter controls how fast overlap is resolved and usually has units of meters per
    /// second. This only puts a cap on the resolution speed. The resolution speed is increased by
    /// increasing the hertz and/or decreasing the damping ratio.
    public var contactSpeed: Float
    /// Maximum linear speed. Usually meters per second.
    public var maximumLinearSpeed: Float
    /// Use this to disable gyroscopic torque on sphere-like objects automatically.
    /// Range is [0, 1]. A sphere is 0 and a 1x1x2 box is 0.5.
    public var isotropicInertiaTolerance: Float
    /// Optional mixing callback for friction. The default uses sqrt(frictionA * frictionB).
    public var frictionCallback: b3FrictionCallback?
    /// Optional mixing callback for restitution. The default uses max(restitutionA, restitutionB).
    public var restitutionCallback: b3RestitutionCallback?
    /// Can bodies go to sleep to improve performance
    public var enableSleep: Bool
    /// Enable continuous collision
    public var enableContinuous: Bool
    /// Number of workers to use with the provided task system. Box3D performs best when using only
    /// performance cores and accessing a single L2 cache. Efficiency cores and hyper-threading
    /// provide little benefit and may even harm performance. This is clamped to the range [1,
    /// B3_MAX_WORKERS]. Using a value above 1 will turn on multithreading. If task callbacks are
    /// provided then Box3D will use the user provided task system. Otherwise Box3D will create
    /// threads and use an internal scheduler.
    public var workerCount: UInt32
    /// function to spawn task
    public var enqueueTask: b3EnqueueTaskCallback?
    /// function to finish a task. Blocks and helps make progress.
    public var finishTask: b3FinishTaskCallback?
    /// User context that is provided to enqueueTask and finishTask
    public var userTaskContext: UnsafeMutableRawPointer?
    /// User data associated with a world
    public var userData: UnsafeMutableRawPointer?
    /// Used to create debug draw shapes. This is called when a shape is
    /// first drawn using b3DebugDraw.
    public var createDebugShape: b3CreateDebugShapeCallback?
    /// Used to destroy debug draw shapes. This is called when a shape is modified or destroyed.
    public var destroyDebugShape: b3DestroyDebugShapeCallback?
    /// This is passed to the debug shape callbacks to provide a user context.
    public var userDebugShapeContext: UnsafeMutableRawPointer?
    /// Optional initial capacities
    public var capacity: b3Capacity
    /// Used internally to detect a valid definition. DO NOT SET.
    public var internalValue: Int32

    public init(
        gravity: b3Vec3 = b3Vec3(),
        restitutionThreshold: Float = 0,
        restitutionIterations: Int32 = 0,
        enableRestitutionPropagation: Bool = false,
        hitEventThreshold: Float = 0,
        contactHertz: Float = 0,
        contactDampingRatio: Float = 0,
        contactSpeed: Float = 0,
        maximumLinearSpeed: Float = 0,
        isotropicInertiaTolerance: Float = 0,
        frictionCallback: b3FrictionCallback? = nil,
        restitutionCallback: b3RestitutionCallback? = nil,
        enableSleep: Bool = false,
        enableContinuous: Bool = false,
        workerCount: UInt32 = 0,
        enqueueTask: b3EnqueueTaskCallback? = nil,
        finishTask: b3FinishTaskCallback? = nil,
        userTaskContext: UnsafeMutableRawPointer? = nil,
        userData: UnsafeMutableRawPointer? = nil,
        createDebugShape: b3CreateDebugShapeCallback? = nil,
        destroyDebugShape: b3DestroyDebugShapeCallback? = nil,
        userDebugShapeContext: UnsafeMutableRawPointer? = nil,
        capacity: b3Capacity = b3Capacity(),
        internalValue: Int32 = 0
    ) {
        self.gravity = gravity
        self.restitutionThreshold = restitutionThreshold
        self.restitutionIterations = restitutionIterations
        self.enableRestitutionPropagation = enableRestitutionPropagation
        self.hitEventThreshold = hitEventThreshold
        self.contactHertz = contactHertz
        self.contactDampingRatio = contactDampingRatio
        self.contactSpeed = contactSpeed
        self.maximumLinearSpeed = maximumLinearSpeed
        self.isotropicInertiaTolerance = isotropicInertiaTolerance
        self.frictionCallback = frictionCallback
        self.restitutionCallback = restitutionCallback
        self.enableSleep = enableSleep
        self.enableContinuous = enableContinuous
        self.workerCount = workerCount
        self.enqueueTask = enqueueTask
        self.finishTask = finishTask
        self.userTaskContext = userTaskContext
        self.userData = userData
        self.createDebugShape = createDebugShape
        self.destroyDebugShape = destroyDebugShape
        self.userDebugShapeContext = userDebugShapeContext
        self.capacity = capacity
        self.internalValue = internalValue
    }
}

// MARK: Bodies

/// The body simulation type.
/// Each body is one of these three types. The type determines how the body behaves in the
/// simulation.
/// @ingroup body
public struct b3BodyType: RawRepresentable, Equatable, Sendable {
    public var rawValue: UInt32

    @inline(__always)
    public init(rawValue: UInt32) {
        self.rawValue = rawValue
    }
}

/// zero mass, zero velocity, may be manually moved
public let b3_staticBody = b3BodyType(rawValue: 0)
/// zero mass, velocity set by user, moved by solver
public let b3_kinematicBody = b3BodyType(rawValue: 1)
/// positive mass, velocity determined by forces, moved by solver
public let b3_dynamicBody = b3BodyType(rawValue: 2)
/// number of body types
public let b3_bodyTypeCount = b3BodyType(rawValue: 3)

/// A body definition holds all the data needed to construct a rigid body.
/// You can safely re-use body definitions. Shapes are added to a body after construction.
/// Body definitions are temporary objects used to bundle creation parameters.
/// Must be initialized using b3DefaultBodyDef().
/// @ingroup body
public struct b3BodyDef {
    /// The body type: static, kinematic, or dynamic.
    public var type: b3BodyType
    /// The initial world position of the body. Bodies should be created with the desired position.
    /// @note Creating bodies at the origin and then moving them nearly doubles the cost of body
    /// creation, especially if the body is moved after shapes have been added.
    public var position: b3Pos
    /// The initial world rotation of the body.
    public var rotation: b3Quat
    /// The initial linear velocity of the body's origin. Usually in meters per second.
    public var linearVelocity: b3Vec3
    /// The initial angular velocity of the body. Radians per second.
    public var angularVelocity: b3Vec3
    /// Linear damping is used to reduce the linear velocity. The damping parameter
    /// can be larger than 1 but the damping effect becomes sensitive to the
    /// time step when the damping parameter is large.
    /// Generally linear damping is undesirable because it makes objects move slowly
    /// as if they are floating.
    public var linearDamping: Float
    /// Angular damping is used to reduce the angular velocity. The damping parameter
    /// can be larger than 1.0f but the damping effect becomes sensitive to the
    /// time step when the damping parameter is large.
    /// Angular damping can be used to slow down rotating bodies.
    public var angularDamping: Float
    /// Scale the gravity applied to this body. Non-dimensional.
    public var gravityScale: Float
    /// Sleep speed threshold, default is 0.05 meters per second
    public var sleepThreshold: Float
    /// Continuous collision safety factor. The solver only uses continuous collision if there is a
    /// risk of tunneling. If the body is moving fast enough to risk tunneling then it is considered
    /// a "fast body". This improves performance and prevents movement hitches. If a body moving N
    /// meter risks tunneling, then the body will be considered fast if it moves more than a
    /// safetyFactor times N meters over one full time step. Non-dimensional. Recommended range
    /// [0.01, 0.5]. Default is 0.5 for high performance with low tunneling risk.
    public var safetyFactor: Float
    /// Optional body name for debugging.
    public var name: UnsafePointer<CChar>?
    /// Use this to store application specific body data.
    public var userData: UnsafeMutableRawPointer?
    /// Fully lock the rotation of this body by setting the inverse inertia tensor to zero. This also
    /// keeps the angular velocity at zero.
    public var fixedRotation: Bool
    /// Set this flag to false if this body should never fall asleep.
    public var enableSleep: Bool
    /// Is this body initially awake or sleeping?
    public var isAwake: Bool
    /// Treat this body as a high speed object that performs continuous collision detection
    /// against dynamic and kinematic bodies, but not other bullet bodies.
    /// @warning Bullets should be used sparingly. They are not a solution for general
    /// dynamic-versus-dynamic continuous collision. They do not guarantee accurate collision if
    /// both bodies are fast moving because the bullet does a continuous check after all non-bullet
    /// bodies have moved. You could get unlucky and have the bullet body end a time step very close
    /// to a non-bullet body and the non-bullet body then moves over the bullet body. In continuous
    /// collision, initial overlap is ignored to avoid freezing bodies in place. I do not recommend
    /// using them for game projectiles if precise collision timing is needed. Instead consider
    /// using a ray or shape cast. You can use a marching ray or shape cast for projectile that
    /// moves over time. If you want a fast moving projectile to collide with a fast moving target,
    /// you need to consider the relative movement in your ray or shape cast. This is out of the
    /// scope of Box3D. So what are good use cases for bullets? Pinball games or games with dynamic
    /// containers that hold other objects. It should be a use case where it doesn't break the game
    /// if there is a collision missed, but having them captured improves the quality of the game.
    public var isBullet: Bool
    /// Used to disable a body. A disabled body does not move or collide.
    public var isEnabled: Bool
    /// This allows this body to bypass rotational speed limits. Should only be used
    /// for circular objects, like wheels.
    public var allowFastRotation: Bool
    /// Enable contact recycling. True by default. Leaving this enabled improves performance
    /// but may lead to ghost collision that should be avoided on characters.
    public var enableContactRecycling: Bool
    /// Used internally to detect a valid definition. DO NOT SET.
    public var internalValue: Int32

    public init(
        type: b3BodyType = b3BodyType(rawValue: 0),
        position: b3Pos = b3Pos(),
        rotation: b3Quat = b3Quat(),
        linearVelocity: b3Vec3 = b3Vec3(),
        angularVelocity: b3Vec3 = b3Vec3(),
        linearDamping: Float = 0,
        angularDamping: Float = 0,
        gravityScale: Float = 0,
        sleepThreshold: Float = 0,
        safetyFactor: Float = 0,
        name: UnsafePointer<CChar>? = nil,
        userData: UnsafeMutableRawPointer? = nil,
        fixedRotation: Bool = false,
        enableSleep: Bool = false,
        isAwake: Bool = false,
        isBullet: Bool = false,
        isEnabled: Bool = false,
        allowFastRotation: Bool = false,
        enableContactRecycling: Bool = false,
        internalValue: Int32 = 0
    ) {
        self.type = type
        self.position = position
        self.rotation = rotation
        self.linearVelocity = linearVelocity
        self.angularVelocity = angularVelocity
        self.linearDamping = linearDamping
        self.angularDamping = angularDamping
        self.gravityScale = gravityScale
        self.sleepThreshold = sleepThreshold
        self.safetyFactor = safetyFactor
        self.name = name
        self.userData = userData
        self.fixedRotation = fixedRotation
        self.enableSleep = enableSleep
        self.isAwake = isAwake
        self.isBullet = isBullet
        self.isEnabled = isEnabled
        self.allowFastRotation = allowFastRotation
        self.enableContactRecycling = enableContactRecycling
        self.internalValue = internalValue
    }
}

// MARK: Shapes, profile and counters

/// Used to create a shape
/// @ingroup shape
public struct b3ShapeDef {
    /// Optional shape name for debugging
    public var name: UnsafePointer<CChar>?
    /// Use this to store application specific shape data.
    public var userData: UnsafeMutableRawPointer?
    /// Surface material used on mesh shapes per triangle. Ignored for convex shapes. Ignored for
    /// compound shapes.
    public var materials: UnsafeMutablePointer<b3SurfaceMaterial>?
    /// Surface material count.
    public var materialCount: Int32
    /// The base surface material. Ignored for compound shapes.
    public var baseMaterial: b3SurfaceMaterial
    /// The density, usually in kg/m^3.
    public var density: Float
    /// Explosion scale for b3World_Explode. non-dimensional
    public var explosionScale: Float
    /// Contact filtering data.
    public var filter: b3Filter
    /// C's 4 bytes of tail padding after `filter`, made a field: Swift lays
    /// the next field at a struct's size, C at its stride.
    var filterPadding: UInt32 = 0
    /// Enable custom filtering. Only one of the two shapes needs to enable custom filtering. See
    /// b3WorldDef.
    public var enableCustomFiltering: Bool
    /// A sensor shape generates overlap events but never generates a collision response.
    /// Sensors do not have continuous collision. Instead, use a ray or shape cast for those
    /// scenarios. Sensors still contribute to the body mass if they have non-zero density.
    /// @note Sensor events are disabled by default.
    /// @see enableSensorEvents
    public var isSensor: Bool
    /// Enable sensor events for this shape. This applies to sensors and non-sensors. False by
    /// default, even for sensors. Only convex shapes may act as sensor visitors.
    public var enableSensorEvents: Bool
    /// Enable contact events for this shape. Only applies to kinematic and dynamic bodies. Ignored
    /// for sensors. False by default.
    public var enableContactEvents: Bool
    /// Enable hit events for this shape. Only applies to kinematic and dynamic bodies. Ignored for
    /// sensors. False by default.
    public var enableHitEvents: Bool
    /// Enable pre-solve contact events for this shape. Only applies to dynamic bodies. These are
    /// expensive
    ///	and must be carefully handled due to multithreading. Ignored for sensors.
    public var enablePreSolveEvents: Bool
    /// When shapes are created they will scan the environment for collision the next time step.
    /// This can significantly slow down static body creation when there are many static shapes.
    /// This is flag is ignored for dynamic and kinematic shapes which always invoke contact
    /// creation.
    public var invokeContactCreation: Bool
    /// Should the body update the mass properties when this shape is created. Default is true.
    /// Warning: if this is false, you MUST call b3Body_ApplyMassFromShapes or b3Body_SetMassData
    /// before simulating the world.
    public var updateBodyMass: Bool
    /// Enable speculative collision. Leave this true unless you care about reducing ghost collision
    /// more than continuous collision under rotation.
    /// Experimental: this can only disable speculative contact between hulls and triangles (meshes
    /// and height fields).
    public var enableSpeculativeContact: Bool
    /// Used internally to detect a valid definition. DO NOT SET.
    public var internalValue: Int32

    public init(
        name: UnsafePointer<CChar>? = nil,
        userData: UnsafeMutableRawPointer? = nil,
        materials: UnsafeMutablePointer<b3SurfaceMaterial>? = nil,
        materialCount: Int32 = 0,
        baseMaterial: b3SurfaceMaterial = b3SurfaceMaterial(),
        density: Float = 0,
        explosionScale: Float = 0,
        filter: b3Filter = b3Filter(),
        enableCustomFiltering: Bool = false,
        isSensor: Bool = false,
        enableSensorEvents: Bool = false,
        enableContactEvents: Bool = false,
        enableHitEvents: Bool = false,
        enablePreSolveEvents: Bool = false,
        invokeContactCreation: Bool = false,
        updateBodyMass: Bool = false,
        enableSpeculativeContact: Bool = false,
        internalValue: Int32 = 0
    ) {
        self.name = name
        self.userData = userData
        self.materials = materials
        self.materialCount = materialCount
        self.baseMaterial = baseMaterial
        self.density = density
        self.explosionScale = explosionScale
        self.filter = filter
        self.enableCustomFiltering = enableCustomFiltering
        self.isSensor = isSensor
        self.enableSensorEvents = enableSensorEvents
        self.enableContactEvents = enableContactEvents
        self.enableHitEvents = enableHitEvents
        self.enablePreSolveEvents = enablePreSolveEvents
        self.invokeContactCreation = invokeContactCreation
        self.updateBodyMass = updateBodyMass
        self.enableSpeculativeContact = enableSpeculativeContact
        self.internalValue = internalValue
    }
}

/// Profiling data. Times are in milliseconds.
/// @ingroup world
public struct b3Profile: Sendable {
    public var step: Float
    public var pairs: Float
    public var collide: Float
    public var solve: Float
    public var solverSetup: Float
    public var constraints: Float
    public var prepareConstraints: Float
    public var integrateVelocities: Float
    public var warmStart: Float
    public var solveImpulses: Float
    public var integratePositions: Float
    public var relaxImpulses: Float
    public var restitution: Float
    public var storeImpulses: Float
    public var splitIslands: Float
    public var transforms: Float
    public var sensorHits: Float
    public var jointEvents: Float
    public var hitEvents: Float
    public var refit: Float
    public var bullets: Float
    public var sleepIslands: Float
    public var sensors: Float

    public init(
        step: Float = 0,
        pairs: Float = 0,
        collide: Float = 0,
        solve: Float = 0,
        solverSetup: Float = 0,
        constraints: Float = 0,
        prepareConstraints: Float = 0,
        integrateVelocities: Float = 0,
        warmStart: Float = 0,
        solveImpulses: Float = 0,
        integratePositions: Float = 0,
        relaxImpulses: Float = 0,
        restitution: Float = 0,
        storeImpulses: Float = 0,
        splitIslands: Float = 0,
        transforms: Float = 0,
        sensorHits: Float = 0,
        jointEvents: Float = 0,
        hitEvents: Float = 0,
        refit: Float = 0,
        bullets: Float = 0,
        sleepIslands: Float = 0,
        sensors: Float = 0
    ) {
        self.step = step
        self.pairs = pairs
        self.collide = collide
        self.solve = solve
        self.solverSetup = solverSetup
        self.constraints = constraints
        self.prepareConstraints = prepareConstraints
        self.integrateVelocities = integrateVelocities
        self.warmStart = warmStart
        self.solveImpulses = solveImpulses
        self.integratePositions = integratePositions
        self.relaxImpulses = relaxImpulses
        self.restitution = restitution
        self.storeImpulses = storeImpulses
        self.splitIslands = splitIslands
        self.transforms = transforms
        self.sensorHits = sensorHits
        self.jointEvents = jointEvents
        self.hitEvents = hitEvents
        self.refit = refit
        self.bullets = bullets
        self.sleepIslands = sleepIslands
        self.sensors = sensors
    }
}

/// Counters that give details of the simulation size.
/// @ingroup world
public struct b3Counters: Sendable {
    public var byteCount: Int64
    public var bodyCount: Int32
    public var shapeCount: Int32
    public var contactCount: Int32
    public var jointCount: Int32
    public var islandCount: Int32
    public var stackUsed: Int32
    public var arenaCapacity: Int32
    public var staticTreeHeight: Int32
    public var treeHeight: Int32
    public var satCallCount: Int32
    public var satCacheHitCount: Int32
    public var taskCount: Int32
    public var enqueueCount: Int32
    public var colorCounts: FixedArray24<Int32>
    public var manifoldCounts: FixedArray8<Int32>
    /// Number of contacts touched by the collide pass
    /// graph contacts + awake-set non-touching
    public var awakeContactCount: Int32
    /// Number of contacts recycled in the most recent step.
    public var recycledContactCount: Int32
    /// Maximum number of time of impact outer iterations
    public var distanceIterations: Int32
    /// Maximum TOI push backs.
    public var pushBackIterations: Int32
    /// Maximum TOI root solver iterations.
    public var rootIterations: Int32

    public init(
        byteCount: Int64 = 0,
        bodyCount: Int32 = 0,
        shapeCount: Int32 = 0,
        contactCount: Int32 = 0,
        jointCount: Int32 = 0,
        islandCount: Int32 = 0,
        stackUsed: Int32 = 0,
        arenaCapacity: Int32 = 0,
        staticTreeHeight: Int32 = 0,
        treeHeight: Int32 = 0,
        satCallCount: Int32 = 0,
        satCacheHitCount: Int32 = 0,
        taskCount: Int32 = 0,
        enqueueCount: Int32 = 0,
        colorCounts: FixedArray24<Int32> = FixedArray24(repeating: 0),
        manifoldCounts: FixedArray8<Int32> = FixedArray8(repeating: 0),
        awakeContactCount: Int32 = 0,
        recycledContactCount: Int32 = 0,
        distanceIterations: Int32 = 0,
        pushBackIterations: Int32 = 0,
        rootIterations: Int32 = 0
    ) {
        self.byteCount = byteCount
        self.bodyCount = bodyCount
        self.shapeCount = shapeCount
        self.contactCount = contactCount
        self.jointCount = jointCount
        self.islandCount = islandCount
        self.stackUsed = stackUsed
        self.arenaCapacity = arenaCapacity
        self.staticTreeHeight = staticTreeHeight
        self.treeHeight = treeHeight
        self.satCallCount = satCallCount
        self.satCacheHitCount = satCacheHitCount
        self.taskCount = taskCount
        self.enqueueCount = enqueueCount
        self.colorCounts = colorCounts
        self.manifoldCounts = manifoldCounts
        self.awakeContactCount = awakeContactCount
        self.recycledContactCount = recycledContactCount
        self.distanceIterations = distanceIterations
        self.pushBackIterations = pushBackIterations
        self.rootIterations = rootIterations
    }
}

// MARK: Joints

/// Joint type enumeration. This is useful because all joint types use b3JointId and sometimes you
/// want to get the type of a joint.
/// @ingroup joint
public struct b3JointType: RawRepresentable, Equatable, Sendable {
    public var rawValue: UInt32

    @inline(__always)
    public init(rawValue: UInt32) {
        self.rawValue = rawValue
    }
}

public let b3_parallelJoint = b3JointType(rawValue: 0)
public let b3_distanceJoint = b3JointType(rawValue: 1)
public let b3_filterJoint = b3JointType(rawValue: 2)
public let b3_motorJoint = b3JointType(rawValue: 3)
public let b3_prismaticJoint = b3JointType(rawValue: 4)
public let b3_revoluteJoint = b3JointType(rawValue: 5)
public let b3_sphericalJoint = b3JointType(rawValue: 6)
public let b3_weldJoint = b3JointType(rawValue: 7)
public let b3_wheelJoint = b3JointType(rawValue: 8)
public let b3_moverJoint = b3JointType(rawValue: 9)
public let b3_pogoJoint = b3JointType(rawValue: 10)
public let b3_motionLockJoint = b3JointType(rawValue: 11)
public let b3_tireJoint = b3JointType(rawValue: 12)

/// Base joint definition used by all joint types. The local frames are measured from the
/// body's origin rather than the center of mass because:
/// 1. You might not know where the center of mass will be.
/// 2. If you add/remove shapes from a body and recompute the mass, the joints will be broken.
/// @ingroup joint
public struct b3JointDef {
    /// User data pointer
    public var userData: UnsafeMutableRawPointer?
    /// The first attached body
    public var bodyIdA: b3BodyId
    /// The second attached body
    public var bodyIdB: b3BodyId
    /// The first local joint frame
    public var localFrameA: b3Transform
    /// The second local joint frame
    public var localFrameB: b3Transform
    /// Force threshold for joint events
    public var forceThreshold: Float
    /// Torque threshold for joint events
    public var torqueThreshold: Float
    /// Constraint hertz (advanced feature)
    public var constraintHertz: Float
    /// Constraint damping ratio (advanced feature)
    public var constraintDampingRatio: Float
    /// Debug draw scale
    public var drawScale: Float
    /// Set this flag to true if the attached bodies should collide
    public var collideConnected: Bool
    /// Used internally to detect a valid definition. DO NOT SET.
    public var internalValue: Int32
    /// C's 4 bytes of tail padding, made a field: Swift lays the next field
    /// of a struct holding this one at its size, C at its stride, so every
    /// joint definition's fields after `base` would be 4 bytes early.
    var tailPadding: UInt32 = 0

    public init(
        userData: UnsafeMutableRawPointer? = nil,
        bodyIdA: b3BodyId = b3BodyId(),
        bodyIdB: b3BodyId = b3BodyId(),
        localFrameA: b3Transform = b3Transform(),
        localFrameB: b3Transform = b3Transform(),
        forceThreshold: Float = 0,
        torqueThreshold: Float = 0,
        constraintHertz: Float = 0,
        constraintDampingRatio: Float = 0,
        drawScale: Float = 0,
        collideConnected: Bool = false,
        internalValue: Int32 = 0
    ) {
        self.userData = userData
        self.bodyIdA = bodyIdA
        self.bodyIdB = bodyIdB
        self.localFrameA = localFrameA
        self.localFrameB = localFrameB
        self.forceThreshold = forceThreshold
        self.torqueThreshold = torqueThreshold
        self.constraintHertz = constraintHertz
        self.constraintDampingRatio = constraintDampingRatio
        self.drawScale = drawScale
        self.collideConnected = collideConnected
        self.internalValue = internalValue
    }
}

/// Distance joint definition.
/// Connects a point on body A with a point on body B by a segment.
/// Useful for ropes and springs.
/// @ingroup distance_joint
public struct b3DistanceJointDef {
    /// Base joint definition
    public var base: b3JointDef
    /// The rest length of this joint. Clamped to a stable minimum value.
    public var length: Float
    /// Enable the distance constraint to behave like a spring. If false
    /// then the distance joint will be rigid, overriding the limit and motor.
    public var enableSpring: Bool
    /// The lower spring force controls how much tension it can sustain
    public var lowerSpringForce: Float
    /// The upper spring force controls how much compression it can sustain
    public var upperSpringForce: Float
    /// The spring linear stiffness Hertz, cycles per second
    public var hertz: Float
    /// The spring linear damping ratio, non-dimensional. Negative, for a spring of no stiffness, it asks for limits
    /// that hold where the anchors are close together, which Box3D's do not
    public var dampingRatio: Float
    /// Enable/disable the joint limit
    public var enableLimit: Bool
    /// Minimum length. Clamped to a stable minimum value.
    public var minLength: Float
    /// Maximum length. Must be greater than or equal to the minimum length.
    public var maxLength: Float
    /// Enable/disable the joint motor
    public var enableMotor: Bool
    /// The maximum motor force, usually in newtons
    public var maxMotorForce: Float
    /// The desired motor speed, usually in meters per second
    public var motorSpeed: Float

    public init(
        base: b3JointDef = b3JointDef(),
        length: Float = 0,
        enableSpring: Bool = false,
        lowerSpringForce: Float = 0,
        upperSpringForce: Float = 0,
        hertz: Float = 0,
        dampingRatio: Float = 0,
        enableLimit: Bool = false,
        minLength: Float = 0,
        maxLength: Float = 0,
        enableMotor: Bool = false,
        maxMotorForce: Float = 0,
        motorSpeed: Float = 0
    ) {
        self.base = base
        self.length = length
        self.enableSpring = enableSpring
        self.lowerSpringForce = lowerSpringForce
        self.upperSpringForce = upperSpringForce
        self.hertz = hertz
        self.dampingRatio = dampingRatio
        self.enableLimit = enableLimit
        self.minLength = minLength
        self.maxLength = maxLength
        self.enableMotor = enableMotor
        self.maxMotorForce = maxMotorForce
        self.motorSpeed = motorSpeed
    }
}

/// A motor joint is used to control the relative position and velocity between two bodies.
/// @ingroup motor_joint
public struct b3MotorJointDef {
    /// Base joint definition
    public var base: b3JointDef
    /// The desired linear velocity
    public var linearVelocity: b3Vec3
    /// The maximum motor force in newtons
    public var maxVelocityForce: Float
    /// The desired angular velocity
    public var angularVelocity: b3Vec3
    /// The maximum motor torque in newton-meters
    public var maxVelocityTorque: Float
    /// Linear spring hertz for position control
    public var linearHertz: Float
    /// Linear spring damping ratio
    public var linearDampingRatio: Float
    /// Maximum spring force in newtons
    public var maxSpringForce: Float
    /// Angular spring hertz for position control
    public var angularHertz: Float
    /// Angular spring damping ratio
    public var angularDampingRatio: Float
    /// Maximum spring torque in newton-meters
    public var maxSpringTorque: Float

    public init(
        base: b3JointDef = b3JointDef(),
        linearVelocity: b3Vec3 = b3Vec3(),
        maxVelocityForce: Float = 0,
        angularVelocity: b3Vec3 = b3Vec3(),
        maxVelocityTorque: Float = 0,
        linearHertz: Float = 0,
        linearDampingRatio: Float = 0,
        maxSpringForce: Float = 0,
        angularHertz: Float = 0,
        angularDampingRatio: Float = 0,
        maxSpringTorque: Float = 0
    ) {
        self.base = base
        self.linearVelocity = linearVelocity
        self.maxVelocityForce = maxVelocityForce
        self.angularVelocity = angularVelocity
        self.maxVelocityTorque = maxVelocityTorque
        self.linearHertz = linearHertz
        self.linearDampingRatio = linearDampingRatio
        self.maxSpringForce = maxSpringForce
        self.angularHertz = angularHertz
        self.angularDampingRatio = angularDampingRatio
        self.maxSpringTorque = maxSpringTorque
    }
}

/// A mover joint is used to move a dynamic character mover through velocity commands. Force is only
/// applied in the xz plane of joint frame B. Does not affect rotation.
/// @ingroup mover_joint
public struct b3MoverJointDef {
    /// Base joint definition
    public var base: b3JointDef
    /// The desired linear velocity
    public var linearVelocity: b3Vec3
    /// The maximum motor force in newtons.
    public var maxForce: Float

    public init(base: b3JointDef = b3JointDef(), linearVelocity: b3Vec3 = b3Vec3(), maxForce: Float = 0) {
        self.base = base
        self.linearVelocity = linearVelocity
        self.maxForce = maxForce
    }
}

/// The pogo joint is used for the dynamic character mover. The pogo axis is along the frame B
/// y-axis.
/// @ingroup pogo_joint
public struct b3PogoJointDef {
    /// Base joint definition
    public var base: b3JointDef
    /// Normal vector at the contact
    public var normal: b3Vec3
    /// The spring stiffness Hertz, cycles per second
    public var hertz: Float
    /// The spring damping ratio, non-dimensional
    public var dampingRatio: Float
    /// Spring length.
    public var restLength: Float
    /// Maximum tension force. Controls how sticky the mover is to ground.
    public var maxTensionForce: Float
    /// Maximum compression force. How hard the pogo pushes the mover up from the ground.
    public var maxCompressionForce: Float
    /// The initial pogo internal impulse. The pogo is typically recreated every frame. This gives a
    /// way to move the internal state forward for smoother spring behavior.
    public var impulse: Float
    /// The initial pogo internal velocity. The pogo is typically recreated every frame. This gives
    /// a way to move the internal state forward for smoother spring behavior.
    public var velocity: Float

    public init(
        base: b3JointDef = b3JointDef(),
        normal: b3Vec3 = b3Vec3(),
        hertz: Float = 0,
        dampingRatio: Float = 0,
        restLength: Float = 0,
        maxTensionForce: Float = 0,
        maxCompressionForce: Float = 0,
        impulse: Float = 0,
        velocity: Float = 0
    ) {
        self.base = base
        self.normal = normal
        self.hertz = hertz
        self.dampingRatio = dampingRatio
        self.restLength = restLength
        self.maxTensionForce = maxTensionForce
        self.maxCompressionForce = maxCompressionForce
        self.impulse = impulse
        self.velocity = velocity
    }
}

/// A filter joint is used to disable collision between two specific bodies.
/// @ingroup filter_joint
public struct b3FilterJointDef {
    /// Base joint definition
    public var base: b3JointDef

    public init(base: b3JointDef = b3JointDef()) {
        self.base = base
    }
}

/// Parallel joint definition. Constrains the angle between axis z in body A and axis z in body B
/// using a spring. Useful to keep a body upright.
/// @ingroup parallel_joint
public struct b3ParallelJointDef {
    /// Base joint definition
    public var base: b3JointDef
    /// The spring stiffness Hertz, cycles per second
    public var hertz: Float
    /// The spring damping ratio, non-dimensional
    public var dampingRatio: Float
    /// The maximum spring torque, typically in newton-meters.
    public var maxTorque: Float

    public init(base: b3JointDef = b3JointDef(), hertz: Float = 0, dampingRatio: Float = 0, maxTorque: Float = 0) {
        self.base = base
        self.hertz = hertz
        self.dampingRatio = dampingRatio
        self.maxTorque = maxTorque
    }
}

/// A motion lock joint is designed to restriction motion to a point, line, plane. It
/// can also be used to simulate 2D planar motion. All restrictions are relative to the joint
/// frame in body A.
/// @ingroup motion_lock_joint
public struct b3MotionLockJointDef {
    /// Base joint definition
    public var base: b3JointDef
    /// Lock movement along the x axis.
    public var lockLinearX: Bool
    /// Lock movement along the y axis.
    public var lockLinearY: Bool
    /// Lock movement along the z axis.
    public var lockLinearZ: Bool
    /// Only allow rotation about the frame A z-axis.
    public var lockAngularXY: Bool

    public init(
        base: b3JointDef = b3JointDef(),
        lockLinearX: Bool = false,
        lockLinearY: Bool = false,
        lockLinearZ: Bool = false,
        lockAngularXY: Bool = false
    ) {
        self.base = base
        self.lockLinearX = lockLinearX
        self.lockLinearY = lockLinearY
        self.lockLinearZ = lockLinearZ
        self.lockAngularXY = lockAngularXY
    }
}

/// Prismatic joint definition. Body B may slide along the x-axis in local frame A.
/// Body B cannot rotate relative to body A. The joint translation is zero when the
/// local frame origins coincide in world space.
/// @ingroup prismatic_joint
public struct b3PrismaticJointDef {
    /// Base joint definition
    public var base: b3JointDef
    /// Enable a linear spring along the prismatic joint axis
    public var enableSpring: Bool
    /// The spring stiffness Hertz, cycles per second
    public var hertz: Float
    /// The spring damping ratio, non-dimensional
    public var dampingRatio: Float
    /// The target translation for the joint in meters. The spring-damper will drive
    /// to this translation.
    public var targetTranslation: Float
    /// Enable/disable the joint limit
    public var enableLimit: Bool
    /// The lower translation limit
    public var lowerTranslation: Float
    /// The upper translation limit
    public var upperTranslation: Float
    /// Enable/disable the joint motor
    public var enableMotor: Bool
    /// The maximum motor force, typically in newtons
    public var maxMotorForce: Float
    /// The desired motor speed, typically in meters per second
    public var motorSpeed: Float

    public init(
        base: b3JointDef = b3JointDef(),
        enableSpring: Bool = false,
        hertz: Float = 0,
        dampingRatio: Float = 0,
        targetTranslation: Float = 0,
        enableLimit: Bool = false,
        lowerTranslation: Float = 0,
        upperTranslation: Float = 0,
        enableMotor: Bool = false,
        maxMotorForce: Float = 0,
        motorSpeed: Float = 0
    ) {
        self.base = base
        self.enableSpring = enableSpring
        self.hertz = hertz
        self.dampingRatio = dampingRatio
        self.targetTranslation = targetTranslation
        self.enableLimit = enableLimit
        self.lowerTranslation = lowerTranslation
        self.upperTranslation = upperTranslation
        self.enableMotor = enableMotor
        self.maxMotorForce = maxMotorForce
        self.motorSpeed = motorSpeed
    }
}

/// Revolute joint definition. A point on body B is fixed to a point on body A.
/// Allows relative rotation about the z-axis.
/// @ingroup revolute_joint
public struct b3RevoluteJointDef {
    /// Base joint definition.
    public var base: b3JointDef
    /// The bodyB angle minus bodyA angle in the reference state (radians).
    /// This defines the zero angle for the joint limit.
    public var targetAngle: Float
    /// Enable a rotational spring on the revolute hinge axis.
    public var enableSpring: Bool
    /// The spring stiffness Hertz, cycles per second.
    public var hertz: Float
    /// The spring damping ratio, non-dimensional.
    public var dampingRatio: Float
    /// A flag to enable joint limits.
    public var enableLimit: Bool
    /// The lower angle for the joint limit in radians. Minimum of -0.99*pi radians.
    public var lowerAngle: Float
    /// The upper angle for the joint limit in radians. Maximum of 0.99*pi radians.
    public var upperAngle: Float
    /// A flag to enable the joint motor.
    public var enableMotor: Bool
    /// The maximum motor torque, typically in newton-meters.
    public var maxMotorTorque: Float
    /// The desired motor speed in radians per second.
    public var motorSpeed: Float

    public init(
        base: b3JointDef = b3JointDef(),
        targetAngle: Float = 0,
        enableSpring: Bool = false,
        hertz: Float = 0,
        dampingRatio: Float = 0,
        enableLimit: Bool = false,
        lowerAngle: Float = 0,
        upperAngle: Float = 0,
        enableMotor: Bool = false,
        maxMotorTorque: Float = 0,
        motorSpeed: Float = 0
    ) {
        self.base = base
        self.targetAngle = targetAngle
        self.enableSpring = enableSpring
        self.hertz = hertz
        self.dampingRatio = dampingRatio
        self.enableLimit = enableLimit
        self.lowerAngle = lowerAngle
        self.upperAngle = upperAngle
        self.enableMotor = enableMotor
        self.maxMotorTorque = maxMotorTorque
        self.motorSpeed = motorSpeed
    }
}

/// Spherical joint definition. A point on body B is fixed to a point on body A.
/// Allows rotation about the shared point.
/// @ingroup spherical_joint
public struct b3SphericalJointDef {
    /// Base joint definition
    public var base: b3JointDef
    /// Enable a rotational spring that attempts to align the two joint frames. Avoid creating a conflict
    /// between the spring and the limits. A conflict can lead to undesirable rotation.
    public var enableSpring: Bool
    /// The spring stiffness Hertz, cycles per second. This may be clamped internally
    /// according to the time step to maintain stability. Non-negative number.
    public var hertz: Float
    /// The spring damping ratio, non-dimensional. Non-negative number.
    public var dampingRatio: Float
    /// Target spring rotation, joint frame B relative to joint frame A.
    public var targetRotation: b3Quat
    /// A flag to enable the cone limit. The cone is centered on the frameA z-axis.
    public var enableConeLimit: Bool
    /// The angle for the cone limit in radians. Valid range is [0, pi]
    public var coneAngle: Float
    /// A flag to enable the twist limit. The twist is centered on the frameB z-axis.
    public var enableTwistLimit: Bool
    /// The angle for the lower twist limit in radians. Minimum of -0.99*pi radians.
    public var lowerTwistAngle: Float
    /// The angle for the upper twist limit in radians. Maximum of 0.99*pi radians.
    public var upperTwistAngle: Float
    /// A flag to enable the joint motor
    public var enableMotor: Bool
    /// The maximum motor torque, typically in newton-meters. Non-negative number.
    public var maxMotorTorque: Float
    /// The desired motor angular velocity in joint frame A in radians per second.
    public var motorVelocity: b3Vec3

    public init(
        base: b3JointDef = b3JointDef(),
        enableSpring: Bool = false,
        hertz: Float = 0,
        dampingRatio: Float = 0,
        targetRotation: b3Quat = b3Quat(),
        enableConeLimit: Bool = false,
        coneAngle: Float = 0,
        enableTwistLimit: Bool = false,
        lowerTwistAngle: Float = 0,
        upperTwistAngle: Float = 0,
        enableMotor: Bool = false,
        maxMotorTorque: Float = 0,
        motorVelocity: b3Vec3 = b3Vec3()
    ) {
        self.base = base
        self.enableSpring = enableSpring
        self.hertz = hertz
        self.dampingRatio = dampingRatio
        self.targetRotation = targetRotation
        self.enableConeLimit = enableConeLimit
        self.coneAngle = coneAngle
        self.enableTwistLimit = enableTwistLimit
        self.lowerTwistAngle = lowerTwistAngle
        self.upperTwistAngle = upperTwistAngle
        self.enableMotor = enableMotor
        self.maxMotorTorque = maxMotorTorque
        self.motorVelocity = motorVelocity
    }
}

/// Tire joint definition. The axle is along the local z-axis in body B.
/// @ingroup tire_joint
public struct b3TireJointDef {
    /// Base joint definition.
    public var base: b3JointDef
    /// The contact normal.
    public var normal: b3Vec3
    /// The wheel radius.
    public var radius: Float
    /// The wheel half width.
    public var halfWidth: Float
    /// The maximum suspension length.
    public var maxSuspensionLength: Float
    /// The rest length can be longer than the suspension length to preload the spring.
    public var restLength: Float
    /// The supension stiffness in Hertz.
    public var suspensionHertz: Float
    /// The suspension damping ratio during extension. 1 for critical damping.
    public var suspensionDampingRatio: Float
    /// The suspension damping ratio under compression.
    public var bumpDampingRatio: Float
    /// Used to clamp the suspension force.
    public var maxSuspensionForce: Float
    /// The bottom-out stiffness.
    public var bumpStopHertz: Float
    /// The bottom-out damping ratio.
    public var bumpStopDampingRatio: Float
    /// The lateral friction coeffiction.
    public var lateralFriction: Float
    /// The longitudinal friction coefficient.
    public var rollingFriction: Float
    /// The tire rolling resistance.
    public var rollingResistance: Float
    /// The current brake force.
    public var brakeForce: Float
    /// Used to offset the friction force vertically to reduce the chance of roll-over.
    public var tireForceHeight: Float
    /// The suspension impulse brought forward from the previous tire joint.
    public var suspensionImpulse: Float
    /// The bottom-out impulse brought forward from the previous tire joint.
    public var stopImpulse: Float
    /// The lateral friction impulse brought forward from the previous tire joint.
    public var lateralImpulse: Float
    /// The longitudinal friction impulse brought forward from the previous tire joint.
    public var rollingImpulse: Float

    public init(
        base: b3JointDef = b3JointDef(),
        normal: b3Vec3 = b3Vec3(),
        radius: Float = 0,
        halfWidth: Float = 0,
        maxSuspensionLength: Float = 0,
        restLength: Float = 0,
        suspensionHertz: Float = 0,
        suspensionDampingRatio: Float = 0,
        bumpDampingRatio: Float = 0,
        maxSuspensionForce: Float = 0,
        bumpStopHertz: Float = 0,
        bumpStopDampingRatio: Float = 0,
        lateralFriction: Float = 0,
        rollingFriction: Float = 0,
        rollingResistance: Float = 0,
        brakeForce: Float = 0,
        tireForceHeight: Float = 0,
        suspensionImpulse: Float = 0,
        stopImpulse: Float = 0,
        lateralImpulse: Float = 0,
        rollingImpulse: Float = 0
    ) {
        self.base = base
        self.normal = normal
        self.radius = radius
        self.halfWidth = halfWidth
        self.maxSuspensionLength = maxSuspensionLength
        self.restLength = restLength
        self.suspensionHertz = suspensionHertz
        self.suspensionDampingRatio = suspensionDampingRatio
        self.bumpDampingRatio = bumpDampingRatio
        self.maxSuspensionForce = maxSuspensionForce
        self.bumpStopHertz = bumpStopHertz
        self.bumpStopDampingRatio = bumpStopDampingRatio
        self.lateralFriction = lateralFriction
        self.rollingFriction = rollingFriction
        self.rollingResistance = rollingResistance
        self.brakeForce = brakeForce
        self.tireForceHeight = tireForceHeight
        self.suspensionImpulse = suspensionImpulse
        self.stopImpulse = stopImpulse
        self.lateralImpulse = lateralImpulse
        self.rollingImpulse = rollingImpulse
    }
}

/// Weld joint definition
/// Connects two bodies together rigidly. This constraint provides springs to mimic
/// soft-body simulation.
/// @note The approximate solver in Box3D cannot hold many bodies together rigidly
/// @ingroup weld_joint
public struct b3WeldJointDef {
    /// Base joint definition
    public var base: b3JointDef
    /// Linear stiffness expressed as Hertz (cycles per second). Use zero for maximum stiffness.
    public var linearHertz: Float
    /// Angular stiffness as Hertz (cycles per second). Use zero for maximum stiffness.
    public var angularHertz: Float
    /// Linear damping ratio, non-dimensional. Use 1 for critical damping.
    public var linearDampingRatio: Float
    /// Linear damping ratio, non-dimensional. Use 1 for critical damping.
    public var angularDampingRatio: Float

    public init(
        base: b3JointDef = b3JointDef(),
        linearHertz: Float = 0,
        angularHertz: Float = 0,
        linearDampingRatio: Float = 0,
        angularDampingRatio: Float = 0
    ) {
        self.base = base
        self.linearHertz = linearHertz
        self.angularHertz = angularHertz
        self.linearDampingRatio = linearDampingRatio
        self.angularDampingRatio = angularDampingRatio
    }
}

/// Wheel joint definition
/// Body A is the chassis and body B is the wheel.
/// The wheel rotates around the local z-axis in frame B.
/// The wheel translates along the local x-axis in frame A.
/// The wheel can optionally steer along the x-axis in frame A.
/// @ingroup wheel_joint
public struct b3WheelJointDef {
    /// Base joint definition
    public var base: b3JointDef
    /// Enable a linear spring along the local axis
    public var enableSuspensionSpring: Bool
    /// Spring stiffness in Hertz
    public var suspensionHertz: Float
    /// Spring damping ratio, non-dimensional
    public var suspensionDampingRatio: Float
    /// Enable/disable the joint linear limit
    public var enableSuspensionLimit: Bool
    /// The lower suspension translation limit
    public var lowerSuspensionLimit: Float
    /// The upper translation limit
    public var upperSuspensionLimit: Float
    /// Enable/disable the joint rotational motor
    public var enableSpinMotor: Bool
    /// The maximum motor torque, typically in newton-meters
    public var maxSpinTorque: Float
    /// The desired motor speed in radians per second
    public var spinSpeed: Float
    /// Enable steering, otherwise the steering is fixed forward
    public var enableSteering: Bool
    /// Steering stiffness in Hertz
    public var steeringHertz: Float
    /// Spring damping ratio, non-dimensional
    public var steeringDampingRatio: Float
    /// The target steering angle in radians
    public var targetSteeringAngle: Float
    /// The maximum steering torque in N*m
    public var maxSteeringTorque: Float
    /// Enable/disable the steering angular limit
    public var enableSteeringLimit: Bool
    /// The lower steering angle in radians
    public var lowerSteeringLimit: Float
    /// The upper steering angle in radians
    public var upperSteeringLimit: Float

    public init(
        base: b3JointDef = b3JointDef(),
        enableSuspensionSpring: Bool = false,
        suspensionHertz: Float = 0,
        suspensionDampingRatio: Float = 0,
        enableSuspensionLimit: Bool = false,
        lowerSuspensionLimit: Float = 0,
        upperSuspensionLimit: Float = 0,
        enableSpinMotor: Bool = false,
        maxSpinTorque: Float = 0,
        spinSpeed: Float = 0,
        enableSteering: Bool = false,
        steeringHertz: Float = 0,
        steeringDampingRatio: Float = 0,
        targetSteeringAngle: Float = 0,
        maxSteeringTorque: Float = 0,
        enableSteeringLimit: Bool = false,
        lowerSteeringLimit: Float = 0,
        upperSteeringLimit: Float = 0
    ) {
        self.base = base
        self.enableSuspensionSpring = enableSuspensionSpring
        self.suspensionHertz = suspensionHertz
        self.suspensionDampingRatio = suspensionDampingRatio
        self.enableSuspensionLimit = enableSuspensionLimit
        self.lowerSuspensionLimit = lowerSuspensionLimit
        self.upperSuspensionLimit = upperSuspensionLimit
        self.enableSpinMotor = enableSpinMotor
        self.maxSpinTorque = maxSpinTorque
        self.spinSpeed = spinSpeed
        self.enableSteering = enableSteering
        self.steeringHertz = steeringHertz
        self.steeringDampingRatio = steeringDampingRatio
        self.targetSteeringAngle = targetSteeringAngle
        self.maxSteeringTorque = maxSteeringTorque
        self.enableSteeringLimit = enableSteeringLimit
        self.lowerSteeringLimit = lowerSteeringLimit
        self.upperSteeringLimit = upperSteeringLimit
    }
}

/// The explosion definition is used to configure options for explosions. Explosions
/// consider shape geometry when computing the impulse.
/// @ingroup world
public struct b3ExplosionDef: Sendable {
    /// Mask bits to filter shapes
    public var maskBits: UInt64
    /// The center of the explosion in world space
    public var position: b3Pos
    /// The radius of the explosion
    public var radius: Float
    /// The falloff distance beyond the radius. Impulse is reduced to zero at this distance.
    public var falloff: Float
    /// Impulse per unit area. This applies an impulse according to the shape area that
    /// is facing the explosion. Explosions only apply to spheres, capsules, and hulls. This
    /// may be negative for implosions.
    public var impulsePerArea: Float

    public init(maskBits: UInt64 = 0, position: b3Pos = b3Pos(), radius: Float = 0, falloff: Float = 0, impulsePerArea: Float = 0) {
        self.maskBits = maskBits
        self.position = position
        self.radius = radius
        self.falloff = falloff
        self.impulsePerArea = impulsePerArea
    }
}

// MARK: Events

/// A begin-touch event is generated when a shape starts to overlap a sensor shape.
public struct b3SensorBeginTouchEvent: Sendable {
    /// The id of the sensor shape
    public var sensorShapeId: b3ShapeId
    /// The id of the shape that began touching the sensor shape
    public var visitorShapeId: b3ShapeId

    public init(sensorShapeId: b3ShapeId = b3ShapeId(), visitorShapeId: b3ShapeId = b3ShapeId()) {
        self.sensorShapeId = sensorShapeId
        self.visitorShapeId = visitorShapeId
    }
}

/// An end touch event is generated when a shape stops overlapping a sensor shape.
///	These include things like setting the transform, destroying a body or shape, or changing
///	a filter. You will also get an end event if the sensor or visitor are destroyed.
///	Therefore you should always confirm the shape id is valid using b3Shape_IsValid.
public struct b3SensorEndTouchEvent: Sendable {
    /// The id of the sensor shape
    ///	@warning this shape may have been destroyed
    ///	@see b3Shape_IsValid
    public var sensorShapeId: b3ShapeId
    /// The id of the shape that stopped touching the sensor shape
    ///	@warning this shape may have been destroyed
    ///	@see b3Shape_IsValid
    public var visitorShapeId: b3ShapeId

    public init(sensorShapeId: b3ShapeId = b3ShapeId(), visitorShapeId: b3ShapeId = b3ShapeId()) {
        self.sensorShapeId = sensorShapeId
        self.visitorShapeId = visitorShapeId
    }
}

/// Sensor events are buffered in the world and are available
///	as begin/end overlap event arrays after the time step is complete.
///	Note: these may become invalid if bodies and/or shapes are destroyed
public struct b3SensorEvents {
    /// Array of sensor begin touch events
    public var beginEvents: UnsafeMutablePointer<b3SensorBeginTouchEvent>?
    /// Array of sensor end touch events
    public var endEvents: UnsafeMutablePointer<b3SensorEndTouchEvent>?
    /// The number of begin touch events
    public var beginCount: Int32
    /// The number of end touch events
    public var endCount: Int32

    public init(
        beginEvents: UnsafeMutablePointer<b3SensorBeginTouchEvent>? = nil,
        endEvents: UnsafeMutablePointer<b3SensorEndTouchEvent>? = nil,
        beginCount: Int32 = 0,
        endCount: Int32 = 0
    ) {
        self.beginEvents = beginEvents
        self.endEvents = endEvents
        self.beginCount = beginCount
        self.endCount = endCount
    }
}

/// A begin-touch event is generated when two shapes begin touching.
public struct b3ContactBeginTouchEvent: Sendable {
    /// Id of the first shape
    public var shapeIdA: b3ShapeId
    /// Id of the second shape
    public var shapeIdB: b3ShapeId
    /// The transient contact id. This contact may be destroyed automatically when the world is
    /// modified or simulated. Use b3Contact_IsValid before using this id.
    public var contactId: b3ContactId

    public init(shapeIdA: b3ShapeId = b3ShapeId(), shapeIdB: b3ShapeId = b3ShapeId(), contactId: b3ContactId = b3ContactId()) {
        self.shapeIdA = shapeIdA
        self.shapeIdB = shapeIdB
        self.contactId = contactId
    }
}

/// An end touch event is generated when two shapes stop touching.
///	You will get an end event if you do anything that destroys contacts previous to the last
///	world step. These include things like setting the transform, destroying a body
///	or shape, or changing a filter or body type.
public struct b3ContactEndTouchEvent: Sendable {
    /// Id of the first shape
    ///	@warning this shape may have been destroyed
    ///	@see b3Shape_IsValid
    public var shapeIdA: b3ShapeId
    /// Id of the first shape
    ///	@warning this shape may have been destroyed
    ///	@see b3Shape_IsValid
    public var shapeIdB: b3ShapeId
    /// Id of the contact.
    ///	@warning this contact may have been destroyed
    ///	@see b3Contact_IsValid
    public var contactId: b3ContactId

    public init(shapeIdA: b3ShapeId = b3ShapeId(), shapeIdB: b3ShapeId = b3ShapeId(), contactId: b3ContactId = b3ContactId()) {
        self.shapeIdA = shapeIdA
        self.shapeIdB = shapeIdB
        self.contactId = contactId
    }
}

/// A hit touch event is generated when two shapes collide with a speed faster than the hit speed
/// threshold. This may be reported for speculative contacts that have a confirmed impulse.
public struct b3ContactHitEvent: Sendable {
    /// Id of the first shape
    public var shapeIdA: b3ShapeId
    /// Id of the second shape
    public var shapeIdB: b3ShapeId
    /// Id of the contact.
    ///	@warning this contact may have been destroyed
    ///	@see b3Contact_IsValid
    public var contactId: b3ContactId
    /// Point where the shapes hit at the beginning of the time step.
    /// This is a mid-point between the two surfaces. It could be at speculative
    /// point where the two shapes were not touching at the beginning of the time step.
    public var point: b3Pos
    /// Normal vector pointing from shape A to shape B
    public var normal: b3Vec3
    /// The speed the shapes are approaching. Always positive. Typically in meters per second.
    public var approachSpeed: Float
    /// User material on shape A
    public var userMaterialIdA: UInt64
    /// User material on shape B
    public var userMaterialIdB: UInt64

    public init(
        shapeIdA: b3ShapeId = b3ShapeId(),
        shapeIdB: b3ShapeId = b3ShapeId(),
        contactId: b3ContactId = b3ContactId(),
        point: b3Pos = b3Pos(),
        normal: b3Vec3 = b3Vec3(),
        approachSpeed: Float = 0,
        userMaterialIdA: UInt64 = 0,
        userMaterialIdB: UInt64 = 0
    ) {
        self.shapeIdA = shapeIdA
        self.shapeIdB = shapeIdB
        self.contactId = contactId
        self.point = point
        self.normal = normal
        self.approachSpeed = approachSpeed
        self.userMaterialIdA = userMaterialIdA
        self.userMaterialIdB = userMaterialIdB
    }
}

/// Contact events are buffered in the world and are available
///	as event arrays after the time step is complete.
///	Note: these may become invalid if bodies and/or shapes are destroyed
public struct b3ContactEvents {
    /// Array of begin touch events
    public var beginEvents: UnsafeMutablePointer<b3ContactBeginTouchEvent>?
    /// Array of end touch events
    public var endEvents: UnsafeMutablePointer<b3ContactEndTouchEvent>?
    /// Array of hit events
    public var hitEvents: UnsafeMutablePointer<b3ContactHitEvent>?
    /// Number of begin touch events
    public var beginCount: Int32
    /// Number of end touch events
    public var endCount: Int32
    /// Number of hit events
    public var hitCount: Int32

    public init(
        beginEvents: UnsafeMutablePointer<b3ContactBeginTouchEvent>? = nil,
        endEvents: UnsafeMutablePointer<b3ContactEndTouchEvent>? = nil,
        hitEvents: UnsafeMutablePointer<b3ContactHitEvent>? = nil,
        beginCount: Int32 = 0,
        endCount: Int32 = 0,
        hitCount: Int32 = 0
    ) {
        self.beginEvents = beginEvents
        self.endEvents = endEvents
        self.hitEvents = hitEvents
        self.beginCount = beginCount
        self.endCount = endCount
        self.hitCount = hitCount
    }
}

/// Body move events triggered when a body moves.
/// Triggered when a body moves due to simulation. Not reported for bodies moved by the user.
/// This also has a flag to indicate that the body went to sleep so the application can also
/// sleep that actor/entity/object associated with the body.
/// On the other hand if the flag does not indicate the body went to sleep then the application
/// can treat the actor/entity/object associated with the body as awake.
/// This is an efficient way for an application to update game object transforms rather than
/// calling functions such as b3Body_GetTransform() because this data is delivered as a contiguous
/// array and it is only populated with bodies that have moved.
/// @note If sleeping is disabled all dynamic and kinematic bodies will trigger move events.
public struct b3BodyMoveEvent {
    /// The body user data.
    public var userData: UnsafeMutableRawPointer?
    /// The body transform.
    public var transform: b3WorldTransform
    /// The body id.
    public var bodyId: b3BodyId
    /// Did the body fall asleep this time step?
    public var fellAsleep: Bool

    public init(
        userData: UnsafeMutableRawPointer? = nil,
        transform: b3WorldTransform = b3WorldTransform(),
        bodyId: b3BodyId = b3BodyId(),
        fellAsleep: Bool = false
    ) {
        self.userData = userData
        self.transform = transform
        self.bodyId = bodyId
        self.fellAsleep = fellAsleep
    }
}

/// Body events are buffered in the world and are available
///	as event arrays after the time step is complete.
///	Note: this data becomes invalid if bodies are destroyed
public struct b3BodyEvents {
    /// Array of move events
    public var moveEvents: UnsafeMutablePointer<b3BodyMoveEvent>?
    /// Number of move events
    public var moveCount: Int32

    public init(moveEvents: UnsafeMutablePointer<b3BodyMoveEvent>? = nil, moveCount: Int32 = 0) {
        self.moveEvents = moveEvents
        self.moveCount = moveCount
    }
}

/// Joint events report joints that are awake and have a force and/or torque exceeding the threshold
/// The observed forces and torques are not returned for efficiency reasons.
public struct b3JointEvent {
    /// The joint id
    public var jointId: b3JointId
    /// The user data from the joint for convenience
    public var userData: UnsafeMutableRawPointer?

    public init(jointId: b3JointId = b3JointId(), userData: UnsafeMutableRawPointer? = nil) {
        self.jointId = jointId
        self.userData = userData
    }
}

/// Joint events are buffered in the world and are available
/// as event arrays after the time step is complete.
/// Note: this data becomes invalid if joints are destroyed
public struct b3JointEvents {
    /// Array of events
    public var jointEvents: UnsafeMutablePointer<b3JointEvent>?
    /// Number of events
    public var count: Int32

    public init(jointEvents: UnsafeMutablePointer<b3JointEvent>? = nil, count: Int32 = 0) {
        self.jointEvents = jointEvents
        self.count = count
    }
}

/// The contact data for two shapes. By convention the manifold normal points
/// from shape A to shape B.
/// @see b3Shape_GetContactData() and b3Body_GetContactData()
public struct b3ContactData {
    /// The contact id. You may hold onto this to track a contact across time steps.
    /// This id may become orphaned. Use b3Contact_IsValid before using it for other functions.
    public var contactId: b3ContactId
    /// The first shape id.
    public var shapeIdA: b3ShapeId
    /// The second shape id.
    public var shapeIdB: b3ShapeId
    /// The contact manifold. This points to internal data and may become invalid. Do not store
    /// this pointer.
    public var manifolds: UnsafePointer<b3Manifold>?
    /// The number of contact manifolds. For mesh and height-field collision there can be multiple
    /// manifolds.
    public var manifoldCount: Int32

    public init(
        contactId: b3ContactId = b3ContactId(),
        shapeIdA: b3ShapeId = b3ShapeId(),
        shapeIdB: b3ShapeId = b3ShapeId(),
        manifolds: UnsafePointer<b3Manifold>? = nil,
        manifoldCount: Int32 = 0
    ) {
        self.contactId = contactId
        self.shapeIdA = shapeIdA
        self.shapeIdB = shapeIdB
        self.manifolds = manifolds
        self.manifoldCount = manifoldCount
    }
}

// MARK: Queries

/// The query filter is used to filter collisions between queries and shapes. For example,
/// you may want a ray-cast representing a projectile to hit players and the static environment
/// but not debris.
public struct b3QueryFilter {
    /// The collision category bits of this query. Normally you would just set one bit.
    public var categoryBits: UInt64
    /// The collision mask bits. This states the shape categories that this
    /// query would accept for collision.
    public var maskBits: UInt64
    /// Optional id combined with @ref name to identify this query in a recording, e.g. an entity
    /// id. Need not be unique on its own. 0 with a null name means untagged. Ignored when not
    /// recording.
    public var id: UInt64
    /// Optional label combined with @ref id to identify this query, e.g. "bullet". Need not be
    /// unique on its own. The recorder hashes (id, name) into one stable key the viewer tracks the
    /// query by, so the same id and name pair identifies the same query across frames. NULL means
    /// none. Ignored when not recording.
    public var name: UnsafePointer<CChar>?

    public init(categoryBits: UInt64 = 0, maskBits: UInt64 = 0, id: UInt64 = 0, name: UnsafePointer<CChar>? = nil) {
        self.categoryBits = categoryBits
        self.maskBits = maskBits
        self.id = id
        self.name = name
    }
}

/// Result from b3World_RayCastClosest.
public struct b3RayResult: Sendable {
    /// The shape hit.
    public var shapeId: b3ShapeId
    /// The world point of the hit.
    public var point: b3Pos
    /// The world normal of the shape surface at the hit point.
    public var normal: b3Vec3
    /// The user material id at the hit point. This can be per triangle
    /// if the shape is a mesh, height-field, or compound with child mesh.
    public var userMaterialId: UInt64
    /// The fraction of the input ray.
    public var fraction: Float
    /// The triangle index if the shape is a mesh, height-field, or compound with
    /// child mesh.
    public var triangleIndex: Int32
    /// The child index if the shape is a compound.
    public var childIndex: Int32
    /// The number of BVH nodes visited. Diagnostic.
    public var nodeVisits: Int32
    /// The number of BVH leaves visited. Diagnostic.
    public var leafVisits: Int32
    /// Did the ray hit? If false, all other data is invalid.
    public var hit: Bool

    public init(
        shapeId: b3ShapeId = b3ShapeId(),
        point: b3Pos = b3Pos(),
        normal: b3Vec3 = b3Vec3(),
        userMaterialId: UInt64 = 0,
        fraction: Float = 0,
        triangleIndex: Int32 = 0,
        childIndex: Int32 = 0,
        nodeVisits: Int32 = 0,
        leafVisits: Int32 = 0,
        hit: Bool = false
    ) {
        self.shapeId = shapeId
        self.point = point
        self.normal = normal
        self.userMaterialId = userMaterialId
        self.fraction = fraction
        self.triangleIndex = triangleIndex
        self.childIndex = childIndex
        self.nodeVisits = nodeVisits
        self.leafVisits = leafVisits
        self.hit = hit
    }
}

/// Body cast result for ray and shape casts.
public struct b3BodyCastResult: Sendable {
    /// The shape hit.
    public var shapeId: b3ShapeId
    /// The world point on the shape surface.
    public var point: b3Pos
    /// The world normal vector on the shape surface.
    public var normal: b3Vec3
    /// The fraction along the ray hit.
    /// hit point = origin + fraction * translation
    public var fraction: Float
    /// The triangle index if the shape is a mesh or height-field.
    public var triangleIndex: Int32
    /// The user material id at the hit point. This can be per triangle
    /// if the shape is a mesh, height-field, or compound with child mesh.
    public var userMaterialId: UInt64
    /// The number of iterations used. Diagnostic.
    public var iterations: Int32
    /// Did the cast hit? If false, all other fields are invalid.
    public var hit: Bool

    public init(
        shapeId: b3ShapeId = b3ShapeId(),
        point: b3Pos = b3Pos(),
        normal: b3Vec3 = b3Vec3(),
        fraction: Float = 0,
        triangleIndex: Int32 = 0,
        userMaterialId: UInt64 = 0,
        iterations: Int32 = 0,
        hit: Bool = false
    ) {
        self.shapeId = shapeId
        self.point = point
        self.normal = normal
        self.fraction = fraction
        self.triangleIndex = triangleIndex
        self.userMaterialId = userMaterialId
        self.iterations = iterations
        self.hit = hit
    }
}

// MARK: Character mover

/// Body plane result for movers.
public struct b3BodyPlaneResult: Sendable {
    /// The shape id on the body.
    public var shapeId: b3ShapeId
    /// The plane result.
    public var result: b3PlaneResult

    public init(shapeId: b3ShapeId = b3ShapeId(), result: b3PlaneResult = b3PlaneResult()) {
        self.shapeId = shapeId
        self.result = result
    }
}

/// Body time of impact result for movers.
public struct b3BodyTOIResult: Sendable {
    /// The hit point in world space.
    public var point: b3Pos
    /// The hit normal. Points from the body to the mover.
    public var normal: b3Vec3
    /// The sweep time of the collision. Returns 1 for a miss.
    public var fraction: Float
    /// The hit shape.
    public var shapeId: b3ShapeId

    public init(point: b3Pos = b3Pos(), normal: b3Vec3 = b3Vec3(), fraction: Float = 0, shapeId: b3ShapeId = b3ShapeId()) {
        self.point = point
        self.normal = normal
        self.fraction = fraction
        self.shapeId = shapeId
    }
}

// MARK: Debug draw

/// These colors are used for debug draw and mostly match the named SVG colors.
/// See https://www.rapidtables.com/web/color/index.html
/// https://johndecember.com/html/spec/colorsvg.html
/// https://upload.wikimedia.org/wikipedia/commons/2/2b/SVG_Recognized_color_keyword_names.svg
public struct b3HexColor: RawRepresentable, Equatable, Sendable {
    public var rawValue: UInt32

    @inline(__always)
    public init(rawValue: UInt32) {
        self.rawValue = rawValue
    }
}

public let b3_colorAliceBlue = b3HexColor(rawValue: 0xF0F8FF)
public let b3_colorAntiqueWhite = b3HexColor(rawValue: 0xFAEBD7)
public let b3_colorAqua = b3HexColor(rawValue: 0x00FFFF)
public let b3_colorAquamarine = b3HexColor(rawValue: 0x7FFFD4)
public let b3_colorAzure = b3HexColor(rawValue: 0xF0FFFF)
public let b3_colorBeige = b3HexColor(rawValue: 0xF5F5DC)
public let b3_colorBisque = b3HexColor(rawValue: 0xFFE4C4)
public let b3_colorBlack = b3HexColor(rawValue: 0x000000)
public let b3_colorBlanchedAlmond = b3HexColor(rawValue: 0xFFEBCD)
public let b3_colorBlue = b3HexColor(rawValue: 0x0000FF)
public let b3_colorBlueViolet = b3HexColor(rawValue: 0x8A2BE2)
public let b3_colorBrown = b3HexColor(rawValue: 0xA52A2A)
public let b3_colorBurlywood = b3HexColor(rawValue: 0xDEB887)
public let b3_colorCadetBlue = b3HexColor(rawValue: 0x5F9EA0)
public let b3_colorChartreuse = b3HexColor(rawValue: 0x7FFF00)
public let b3_colorChocolate = b3HexColor(rawValue: 0xD2691E)
public let b3_colorCoral = b3HexColor(rawValue: 0xFF7F50)
public let b3_colorCornflowerBlue = b3HexColor(rawValue: 0x6495ED)
public let b3_colorCornsilk = b3HexColor(rawValue: 0xFFF8DC)
public let b3_colorCrimson = b3HexColor(rawValue: 0xDC143C)
public let b3_colorCyan = b3HexColor(rawValue: 0x00FFFF)
public let b3_colorDarkBlue = b3HexColor(rawValue: 0x00008B)
public let b3_colorDarkCyan = b3HexColor(rawValue: 0x008B8B)
public let b3_colorDarkGoldenRod = b3HexColor(rawValue: 0xB8860B)
public let b3_colorDarkGray = b3HexColor(rawValue: 0xA9A9A9)
public let b3_colorDarkGreen = b3HexColor(rawValue: 0x006400)
public let b3_colorDarkKhaki = b3HexColor(rawValue: 0xBDB76B)
public let b3_colorDarkMagenta = b3HexColor(rawValue: 0x8B008B)
public let b3_colorDarkOliveGreen = b3HexColor(rawValue: 0x556B2F)
public let b3_colorDarkOrange = b3HexColor(rawValue: 0xFF8C00)
public let b3_colorDarkOrchid = b3HexColor(rawValue: 0x9932CC)
public let b3_colorDarkRed = b3HexColor(rawValue: 0x8B0000)
public let b3_colorDarkSalmon = b3HexColor(rawValue: 0xE9967A)
public let b3_colorDarkSeaGreen = b3HexColor(rawValue: 0x8FBC8F)
public let b3_colorDarkSlateBlue = b3HexColor(rawValue: 0x483D8B)
public let b3_colorDarkSlateGray = b3HexColor(rawValue: 0x2F4F4F)
public let b3_colorDarkTurquoise = b3HexColor(rawValue: 0x00CED1)
public let b3_colorDarkViolet = b3HexColor(rawValue: 0x9400D3)
public let b3_colorDeepPink = b3HexColor(rawValue: 0xFF1493)
public let b3_colorDeepSkyBlue = b3HexColor(rawValue: 0x00BFFF)
public let b3_colorDimGray = b3HexColor(rawValue: 0x696969)
public let b3_colorDodgerBlue = b3HexColor(rawValue: 0x1E90FF)
public let b3_colorFireBrick = b3HexColor(rawValue: 0xB22222)
public let b3_colorFloralWhite = b3HexColor(rawValue: 0xFFFAF0)
public let b3_colorForestGreen = b3HexColor(rawValue: 0x228B22)
public let b3_colorFuchsia = b3HexColor(rawValue: 0xFF00FF)
public let b3_colorGainsboro = b3HexColor(rawValue: 0xDCDCDC)
public let b3_colorGhostWhite = b3HexColor(rawValue: 0xF8F8FF)
public let b3_colorGold = b3HexColor(rawValue: 0xFFD700)
public let b3_colorGoldenRod = b3HexColor(rawValue: 0xDAA520)
public let b3_colorGray = b3HexColor(rawValue: 0x808080)
public let b3_colorGreen = b3HexColor(rawValue: 0x008000)
public let b3_colorGreenYellow = b3HexColor(rawValue: 0xADFF2F)
public let b3_colorHoneyDew = b3HexColor(rawValue: 0xF0FFF0)
public let b3_colorHotPink = b3HexColor(rawValue: 0xFF69B4)
public let b3_colorIndianRed = b3HexColor(rawValue: 0xCD5C5C)
public let b3_colorIndigo = b3HexColor(rawValue: 0x4B0082)
public let b3_colorIvory = b3HexColor(rawValue: 0xFFFFF0)
public let b3_colorKhaki = b3HexColor(rawValue: 0xF0E68C)
public let b3_colorLavender = b3HexColor(rawValue: 0xE6E6FA)
public let b3_colorLavenderBlush = b3HexColor(rawValue: 0xFFF0F5)
public let b3_colorLawnGreen = b3HexColor(rawValue: 0x7CFC00)
public let b3_colorLemonChiffon = b3HexColor(rawValue: 0xFFFACD)
public let b3_colorLightBlue = b3HexColor(rawValue: 0xADD8E6)
public let b3_colorLightCoral = b3HexColor(rawValue: 0xF08080)
public let b3_colorLightCyan = b3HexColor(rawValue: 0xE0FFFF)
public let b3_colorLightGoldenRodYellow = b3HexColor(rawValue: 0xFAFAD2)
public let b3_colorLightGray = b3HexColor(rawValue: 0xD3D3D3)
public let b3_colorLightGreen = b3HexColor(rawValue: 0x90EE90)
public let b3_colorLightPink = b3HexColor(rawValue: 0xFFB6C1)
public let b3_colorLightSalmon = b3HexColor(rawValue: 0xFFA07A)
public let b3_colorLightSeaGreen = b3HexColor(rawValue: 0x20B2AA)
public let b3_colorLightSkyBlue = b3HexColor(rawValue: 0x87CEFA)
public let b3_colorLightSlateGray = b3HexColor(rawValue: 0x778899)
public let b3_colorLightSteelBlue = b3HexColor(rawValue: 0xB0C4DE)
public let b3_colorLightYellow = b3HexColor(rawValue: 0xFFFFE0)
public let b3_colorLime = b3HexColor(rawValue: 0x00FF00)
public let b3_colorLimeGreen = b3HexColor(rawValue: 0x32CD32)
public let b3_colorLinen = b3HexColor(rawValue: 0xFAF0E6)
public let b3_colorMagenta = b3HexColor(rawValue: 0xFF00FF)
public let b3_colorMaroon = b3HexColor(rawValue: 0x800000)
public let b3_colorMediumAquaMarine = b3HexColor(rawValue: 0x66CDAA)
public let b3_colorMediumBlue = b3HexColor(rawValue: 0x0000CD)
public let b3_colorMediumOrchid = b3HexColor(rawValue: 0xBA55D3)
public let b3_colorMediumPurple = b3HexColor(rawValue: 0x9370DB)
public let b3_colorMediumSeaGreen = b3HexColor(rawValue: 0x3CB371)
public let b3_colorMediumSlateBlue = b3HexColor(rawValue: 0x7B68EE)
public let b3_colorMediumSpringGreen = b3HexColor(rawValue: 0x00FA9A)
public let b3_colorMediumTurquoise = b3HexColor(rawValue: 0x48D1CC)
public let b3_colorMediumVioletRed = b3HexColor(rawValue: 0xC71585)
public let b3_colorMidnightBlue = b3HexColor(rawValue: 0x191970)
public let b3_colorMintCream = b3HexColor(rawValue: 0xF5FFFA)
public let b3_colorMistyRose = b3HexColor(rawValue: 0xFFE4E1)
public let b3_colorMoccasin = b3HexColor(rawValue: 0xFFE4B5)
public let b3_colorNavajoWhite = b3HexColor(rawValue: 0xFFDEAD)
public let b3_colorNavy = b3HexColor(rawValue: 0x000080)
public let b3_colorOldLace = b3HexColor(rawValue: 0xFDF5E6)
public let b3_colorOlive = b3HexColor(rawValue: 0x808000)
public let b3_colorOliveDrab = b3HexColor(rawValue: 0x6B8E23)
public let b3_colorOrange = b3HexColor(rawValue: 0xFFA500)
public let b3_colorOrangeRed = b3HexColor(rawValue: 0xFF4500)
public let b3_colorOrchid = b3HexColor(rawValue: 0xDA70D6)
public let b3_colorPaleGoldenRod = b3HexColor(rawValue: 0xEEE8AA)
public let b3_colorPaleGreen = b3HexColor(rawValue: 0x98FB98)
public let b3_colorPaleTurquoise = b3HexColor(rawValue: 0xAFEEEE)
public let b3_colorPaleVioletRed = b3HexColor(rawValue: 0xDB7093)
public let b3_colorPapayaWhip = b3HexColor(rawValue: 0xFFEFD5)
public let b3_colorPeachPuff = b3HexColor(rawValue: 0xFFDAB9)
public let b3_colorPeru = b3HexColor(rawValue: 0xCD853F)
public let b3_colorPink = b3HexColor(rawValue: 0xFFC0CB)
public let b3_colorPlum = b3HexColor(rawValue: 0xDDA0DD)
public let b3_colorPowderBlue = b3HexColor(rawValue: 0xB0E0E6)
public let b3_colorPurple = b3HexColor(rawValue: 0x800080)
public let b3_colorRebeccaPurple = b3HexColor(rawValue: 0x663399)
public let b3_colorRed = b3HexColor(rawValue: 0xFF0000)
public let b3_colorRosyBrown = b3HexColor(rawValue: 0xBC8F8F)
public let b3_colorRoyalBlue = b3HexColor(rawValue: 0x4169E1)
public let b3_colorSaddleBrown = b3HexColor(rawValue: 0x8B4513)
public let b3_colorSalmon = b3HexColor(rawValue: 0xFA8072)
public let b3_colorSandyBrown = b3HexColor(rawValue: 0xF4A460)
public let b3_colorSeaGreen = b3HexColor(rawValue: 0x2E8B57)
public let b3_colorSeaShell = b3HexColor(rawValue: 0xFFF5EE)
public let b3_colorSienna = b3HexColor(rawValue: 0xA0522D)
public let b3_colorSilver = b3HexColor(rawValue: 0xC0C0C0)
public let b3_colorSkyBlue = b3HexColor(rawValue: 0x87CEEB)
public let b3_colorSlateBlue = b3HexColor(rawValue: 0x6A5ACD)
public let b3_colorSlateGray = b3HexColor(rawValue: 0x708090)
public let b3_colorSnow = b3HexColor(rawValue: 0xFFFAFA)
public let b3_colorSpringGreen = b3HexColor(rawValue: 0x00FF7F)
public let b3_colorSteelBlue = b3HexColor(rawValue: 0x4682B4)
public let b3_colorTan = b3HexColor(rawValue: 0xD2B48C)
public let b3_colorTeal = b3HexColor(rawValue: 0x008080)
public let b3_colorThistle = b3HexColor(rawValue: 0xD8BFD8)
public let b3_colorTomato = b3HexColor(rawValue: 0xFF6347)
public let b3_colorTurquoise = b3HexColor(rawValue: 0x40E0D0)
public let b3_colorViolet = b3HexColor(rawValue: 0xEE82EE)
public let b3_colorWheat = b3HexColor(rawValue: 0xF5DEB3)
public let b3_colorWhite = b3HexColor(rawValue: 0xFFFFFF)
public let b3_colorWhiteSmoke = b3HexColor(rawValue: 0xF5F5F5)
public let b3_colorYellow = b3HexColor(rawValue: 0xFFFF00)
public let b3_colorYellowGreen = b3HexColor(rawValue: 0x9ACD32)
public let b3_colorBox2DRed = b3HexColor(rawValue: 0xDC3132)
public let b3_colorBox2DBlue = b3HexColor(rawValue: 0x30AEBF)
public let b3_colorBox2DGreen = b3HexColor(rawValue: 0x8CC924)
public let b3_colorBox2DYellow = b3HexColor(rawValue: 0xFFEE8C)

/// Debug draw material preset. Optionally packed into the unused high byte of a
/// b3HexColor (or b3SurfaceMaterial::customColor) to drive the renderer's PBR
/// roughness and metalness. The low 24 bits stay RGB, so a plain 0xRRGGBB color
/// reads as b3_debugMaterialDefault and keeps the renderer's per-body-type look.
public struct b3DebugMaterial: RawRepresentable, Equatable, Sendable {
    public var rawValue: UInt32

    @inline(__always)
    public init(rawValue: UInt32) {
        self.rawValue = rawValue
    }
}

public let b3_debugMaterialDefault = b3DebugMaterial(rawValue: 0)
public let b3_debugMaterialMatte = b3DebugMaterial(rawValue: 1)
public let b3_debugMaterialSoft = b3DebugMaterial(rawValue: 2)
public let b3_debugMaterialDead = b3DebugMaterial(rawValue: 3)
public let b3_debugMaterialGlossy = b3DebugMaterial(rawValue: 4)
public let b3_debugMaterialMetallic = b3DebugMaterial(rawValue: 5)

/// Pack an RGB color with a material preset for debug draw. The preset rides in
/// the high byte where the color converters ignore it.
@inline(__always)
public func b3MakeDebugColor(_ rgb: b3HexColor, _ material: b3DebugMaterial) -> UInt32 {
    (rgb.rawValue & 0x00FF_FFFF) | (material.rawValue << 24)
}

/// This is sent to the user for debug shape creation. The user should know the type in case they
/// have custom sphere or capsule rendering.
///
/// C's anonymous union of shape pointers is one pointer, read and written
/// through typed properties named as C's members.
public struct b3DebugShape {
    /// Shape id.
    public var shapeId: b3ShapeId
    /// Shape type.
    public var type: b3ShapeType
    /// The tagged union: one pointer, whichever member was stored.
    public var storage: UnsafeRawPointer?

    @inline(__always)
    public init(shapeId: b3ShapeId = b3ShapeId(), type: b3ShapeType = b3ShapeType(rawValue: 0), storage: UnsafeRawPointer? = nil) {
        self.shapeId = shapeId
        self.type = type
        self.storage = storage
    }

    /// Capsule shape.
    public var capsule: UnsafePointer<b3Capsule>? {
        get { storage?.assumingMemoryBound(to: b3Capsule.self) }
        set { storage = UnsafeRawPointer(newValue) }
    }

    /// Compound shape.
    public var compound: UnsafePointer<b3CompoundData>? {
        get { storage?.assumingMemoryBound(to: b3CompoundData.self) }
        set { storage = UnsafeRawPointer(newValue) }
    }

    /// Height-field shape.
    public var heightField: UnsafePointer<b3HeightFieldData>? {
        get { storage?.assumingMemoryBound(to: b3HeightFieldData.self) }
        set { storage = UnsafeRawPointer(newValue) }
    }

    /// Convex hull shape.
    public var hull: UnsafePointer<b3HullData>? {
        get { storage?.assumingMemoryBound(to: b3HullData.self) }
        set { storage = UnsafeRawPointer(newValue) }
    }

    /// Mesh shape with scale.
    public var mesh: UnsafePointer<b3Mesh>? {
        get { storage?.assumingMemoryBound(to: b3Mesh.self) }
        set { storage = UnsafeRawPointer(newValue) }
    }

    /// Sphere shape.
    public var sphere: UnsafePointer<b3Sphere>? {
        get { storage?.assumingMemoryBound(to: b3Sphere.self) }
        set { storage = UnsafeRawPointer(newValue) }
    }
}

/// This struct is passed to b3World_Draw to draw a debug view of the simulation world.
/// Callbacks receive world coordinates. In large world mode the translation is double precision so
/// it stays accurate far from the origin. Shift into your own camera frame inside the callbacks.
public struct b3DebugDraw {
    /// Draws a user shape. The userShape pointer is owned by the application and is known to Box3D
    /// as an opaque pointer returned from b3CreateDebugShapeCallback. When this is called the drawn
    /// shape has passed a culling test against drawingBounds below.
    /// The transform is by pointer: see the note at the top of this file.
    public var DrawShapeFcn: (@convention(thin) (_ userShape: UnsafeMutableRawPointer?, _ transform: UnsafePointer<b3WorldTransform>, _ color: b3HexColor, _ context: UnsafeMutableRawPointer?) -> Void)?
    /// Draw a line segment.
    public var DrawSegmentFcn: (@convention(thin) (_ p1: b3Pos, _ p2: b3Pos, _ color: b3HexColor, _ context: UnsafeMutableRawPointer?) -> Void)?
    /// Draw a transform. Choose your own length scale. The transform is by pointer.
    public var DrawTransformFcn: (@convention(thin) (_ transform: UnsafePointer<b3WorldTransform>, _ context: UnsafeMutableRawPointer?) -> Void)?
    /// Draw a point.
    public var DrawPointFcn: (@convention(thin) (_ p: b3Pos, _ size: Float, _ color: b3HexColor, _ context: UnsafeMutableRawPointer?) -> Void)?
    /// Draw a sphere.
    public var DrawSphereFcn: (@convention(thin) (_ p: b3Pos, _ radius: Float, _ color: b3HexColor, _ alpha: Float, _ context: UnsafeMutableRawPointer?) -> Void)?
    /// Draw a capsule.
    public var DrawCapsuleFcn: (@convention(thin) (_ p1: b3Pos, _ p2: b3Pos, _ radius: Float, _ color: b3HexColor, _ alpha: Float, _ context: UnsafeMutableRawPointer?) -> Void)?
    /// Draw a bounding box. The box is by pointer.
    public var DrawBoundsFcn: (@convention(thin) (_ aabb: UnsafePointer<b3AABB>, _ color: b3HexColor, _ context: UnsafeMutableRawPointer?) -> Void)?
    /// Draw an oriented box. The transform is by pointer.
    public var DrawBoxFcn: (@convention(thin) (_ extents: b3Vec3, _ transform: UnsafePointer<b3WorldTransform>, _ color: b3HexColor, _ context: UnsafeMutableRawPointer?) -> Void)?
    /// Draw a string in world space
    public var DrawStringFcn: (@convention(thin) (_ p: b3Pos, _ s: UnsafePointer<CChar>?, _ color: b3HexColor, _ context: UnsafeMutableRawPointer?) -> Void)?
    /// World bounds to use for debug draw
    public var drawingBounds: b3AABB
    /// Scale to use when drawing forces
    public var forceScale: Float
    /// Global scaling for joint drawing
    public var jointScale: Float
    /// Option to draw shapes
    public var drawShapes: Bool
    /// Option to draw joints
    public var drawJoints: Bool
    /// Option to draw additional information for joints
    public var drawJointExtras: Bool
    /// Option to draw the bounding boxes for shapes
    public var drawBounds: Bool
    /// Option to draw the mass and center of mass of dynamic bodies
    public var drawMass: Bool
    /// Option to draw the sleep information for dynamic and kinematic bodies
    public var drawSleep: Bool
    /// Option to draw body names
    public var drawBodyNames: Bool
    /// Option to draw contact points
    public var drawContacts: Bool
    /// Draw contact anchor A or B
    public var drawAnchorA: Bool
    /// Option to visualize the graph coloring used for contacts and joints
    public var drawGraphColors: Bool
    /// Option to draw contact features
    public var drawContactFeatures: Bool
    /// Option to draw contact normals
    public var drawContactNormals: Bool
    /// Option to draw contact normal forces
    public var drawContactForces: Bool
    /// Option to draw islands as bounding boxes
    public var drawIslands: Bool
    /// User context that is passed as an argument to drawing callback functions
    public var context: UnsafeMutableRawPointer?

    public init(
        DrawShapeFcn: (@convention(thin) (_ userShape: UnsafeMutableRawPointer?, _ transform: UnsafePointer<b3WorldTransform>, _ color: b3HexColor, _ context: UnsafeMutableRawPointer?) -> Void)? = nil,
        DrawSegmentFcn: (@convention(thin) (_ p1: b3Pos, _ p2: b3Pos, _ color: b3HexColor, _ context: UnsafeMutableRawPointer?) -> Void)? = nil,
        DrawTransformFcn: (@convention(thin) (_ transform: UnsafePointer<b3WorldTransform>, _ context: UnsafeMutableRawPointer?) -> Void)? = nil,
        DrawPointFcn: (@convention(thin) (_ p: b3Pos, _ size: Float, _ color: b3HexColor, _ context: UnsafeMutableRawPointer?) -> Void)? = nil,
        DrawSphereFcn: (@convention(thin) (_ p: b3Pos, _ radius: Float, _ color: b3HexColor, _ alpha: Float, _ context: UnsafeMutableRawPointer?) -> Void)? = nil,
        DrawCapsuleFcn: (@convention(thin) (_ p1: b3Pos, _ p2: b3Pos, _ radius: Float, _ color: b3HexColor, _ alpha: Float, _ context: UnsafeMutableRawPointer?) -> Void)? = nil,
        DrawBoundsFcn: (@convention(thin) (_ aabb: UnsafePointer<b3AABB>, _ color: b3HexColor, _ context: UnsafeMutableRawPointer?) -> Void)? = nil,
        DrawBoxFcn: (@convention(thin) (_ extents: b3Vec3, _ transform: UnsafePointer<b3WorldTransform>, _ color: b3HexColor, _ context: UnsafeMutableRawPointer?) -> Void)? = nil,
        DrawStringFcn: (@convention(thin) (_ p: b3Pos, _ s: UnsafePointer<CChar>?, _ color: b3HexColor, _ context: UnsafeMutableRawPointer?) -> Void)? = nil,
        drawingBounds: b3AABB = b3AABB(),
        forceScale: Float = 0,
        jointScale: Float = 0,
        drawShapes: Bool = false,
        drawJoints: Bool = false,
        drawJointExtras: Bool = false,
        drawBounds: Bool = false,
        drawMass: Bool = false,
        drawSleep: Bool = false,
        drawBodyNames: Bool = false,
        drawContacts: Bool = false,
        drawAnchorA: Bool = false,
        drawGraphColors: Bool = false,
        drawContactFeatures: Bool = false,
        drawContactNormals: Bool = false,
        drawContactForces: Bool = false,
        drawIslands: Bool = false,
        context: UnsafeMutableRawPointer? = nil
    ) {
        self.DrawShapeFcn = DrawShapeFcn
        self.DrawSegmentFcn = DrawSegmentFcn
        self.DrawTransformFcn = DrawTransformFcn
        self.DrawPointFcn = DrawPointFcn
        self.DrawSphereFcn = DrawSphereFcn
        self.DrawCapsuleFcn = DrawCapsuleFcn
        self.DrawBoundsFcn = DrawBoundsFcn
        self.DrawBoxFcn = DrawBoxFcn
        self.DrawStringFcn = DrawStringFcn
        self.drawingBounds = drawingBounds
        self.forceScale = forceScale
        self.jointScale = jointScale
        self.drawShapes = drawShapes
        self.drawJoints = drawJoints
        self.drawJointExtras = drawJointExtras
        self.drawBounds = drawBounds
        self.drawMass = drawMass
        self.drawSleep = drawSleep
        self.drawBodyNames = drawBodyNames
        self.drawContacts = drawContacts
        self.drawAnchorA = drawAnchorA
        self.drawGraphColors = drawGraphColors
        self.drawContactFeatures = drawContactFeatures
        self.drawContactNormals = drawContactNormals
        self.drawContactForces = drawContactForces
        self.drawIslands = drawIslands
        self.context = context
    }
}


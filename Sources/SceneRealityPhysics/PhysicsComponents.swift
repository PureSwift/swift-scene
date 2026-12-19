import Foundation
import SceneCore
#if (canImport(CoreMedia) && canImport(Darwin))
public import CoreMedia
#endif
@_spi(SceneRealityEngine) import SceneReality

// MARK: - Groups and filters

/// The groups a collision shape is in, and those it collides with, as RealityKit's `CollisionGroup`.
public struct CollisionGroup: OptionSet, Hashable, Sendable {
    public let rawValue: UInt32
    public init(rawValue: UInt32) { self.rawValue = rawValue }

    public static let `default` = CollisionGroup(rawValue: 1)
    public static let sceneUnderstanding = CollisionGroup(rawValue: 1 << 31)
    public static let all = CollisionGroup(rawValue: .max)
}

/// Which shapes collide, as RealityKit's `CollisionFilter`: two do when each is in a group the other's mask has.
public struct CollisionFilter: Equatable, Sendable {
    public static let `default` = CollisionFilter(group: .default, mask: .all)
    public static let sensor = CollisionFilter(group: .all, mask: .all)

    public var group: CollisionGroup
    public var mask: CollisionGroup

    public init(group: CollisionGroup, mask: CollisionGroup) {
        self.group = group
        self.mask = mask
    }
}

// MARK: - Components

/// An entity's collision shapes, as RealityKit's `CollisionComponent`. They scale with the entity. Without a physics
/// body the entity is moved only by its transform, which the simulation follows; raycasts and hit tests find it, and
/// it touches bodies the simulation moves.
public struct CollisionComponent: Component, Equatable {

    public enum Mode: Hashable, Sendable {
        case `default`
        /// Reports what it touches, without pushing anything.
        case trigger
        case colliding
    }

    public struct CollisionOptions: OptionSet, Hashable, Sendable {
        public let rawValue: UInt
        public init(rawValue: UInt) { self.rawValue = rawValue }

        public static let none: CollisionOptions = []
        /// It never moves.
        public static let `static` = CollisionOptions(rawValue: 1)
        public static let fullContactInformation = CollisionOptions(rawValue: 2)
    }

    public var shapes: [ShapeResource]
    public var mode: Mode
    public var filter: CollisionFilter
    public var collisionOptions: CollisionOptions

    public var isStatic: Bool {
        get { collisionOptions.contains(.static) }
        set { if newValue { collisionOptions.insert(.static) } else { collisionOptions.remove(.static) } }
    }

    public init(shapes: [ShapeResource], mode: Mode = .default, filter: CollisionFilter = .default) {
        self.init(shapes: shapes, mode: mode, collisionOptions: [], filter: filter)
    }

    public init(shapes: [ShapeResource], isStatic: Bool, filter: CollisionFilter = .default) {
        self.init(shapes: shapes, mode: .default, collisionOptions: isStatic ? .static : [], filter: filter)
    }

    public init(shapes: [ShapeResource], mode: Mode = .default, collisionOptions: CollisionOptions,
                filter: CollisionFilter = .default) {
        self.shapes = shapes
        self.mode = mode
        self.filter = filter
        self.collisionOptions = collisionOptions
    }
}

/// How a body moves, as RealityKit's `PhysicsBodyMode`.
public enum PhysicsBodyMode: Hashable, Sendable {
    /// Never moves.
    case `static`
    /// Moves as its entity is moved, pushing what it meets.
    case kinematic
    /// Moves by forces and collisions, and moves its entity.
    case dynamic
}

/// A rigid body for the simulation, as RealityKit's `PhysicsBodyComponent`. It collides through the entity's
/// `CollisionComponent`.
public struct PhysicsBodyComponent: Component, Equatable {
    public var mode: PhysicsBodyMode
    public var massProperties: PhysicsMassProperties
    public var material: PhysicsMaterialResource
    /// Holds a dynamic body where it is along the world's axes; setting its entity's position moves where.
    public var isTranslationLocked: (x: Bool, y: Bool, z: Bool) = (false, false, false)
    /// Stops a dynamic body turning about the world's axes: all three, or two, leaving it to turn about the third. One
    /// alone isn't held: Box3D can't lock a single axis.
    public var isRotationLocked: (x: Bool, y: Bool, z: Bool) = (false, false, false)
    public var isContinuousCollisionDetectionEnabled = false
    public var isAffectedByGravity = true
    public var linearDamping: Float = 0.02
    public var angularDamping: Float = 0.05

    public init() {
        self.init(massProperties: .default, material: nil, mode: .dynamic)
    }

    public init(massProperties: PhysicsMassProperties = .default, material: PhysicsMaterialResource? = nil,
                mode: PhysicsBodyMode = .dynamic) {
        self.mode = mode
        self.massProperties = massProperties
        self.material = material ?? .default
    }

    public init(shapes: [ShapeResource], density: Float, material: PhysicsMaterialResource? = nil,
                mode: PhysicsBodyMode = .dynamic) {
        self.init(massProperties: PhysicsMassProperties(shape: .__makeShapeResource(shapes), density: density),
                  material: material, mode: mode)
    }

    public init(shapes: [ShapeResource], mass: Float, material: PhysicsMaterialResource? = nil,
                mode: PhysicsBodyMode = .dynamic) {
        self.init(massProperties: PhysicsMassProperties(shape: .__makeShapeResource(shapes), mass: mass),
                  material: material, mode: mode)
    }

    public static func == (lhs: PhysicsBodyComponent, rhs: PhysicsBodyComponent) -> Bool {
        lhs.mode == rhs.mode && lhs.massProperties == rhs.massProperties && lhs.material === rhs.material
            && lhs.isTranslationLocked == rhs.isTranslationLocked && lhs.isRotationLocked == rhs.isRotationLocked
            && lhs.isContinuousCollisionDetectionEnabled == rhs.isContinuousCollisionDetectionEnabled
            && lhs.isAffectedByGravity == rhs.isAffectedByGravity && lhs.linearDamping == rhs.linearDamping
            && lhs.angularDamping == rhs.angularDamping
    }
}

/// A body's velocities, as RealityKit's `PhysicsMotionComponent`: setting them sets the body's, and the simulation
/// writes a dynamic body's back after each step.
public struct PhysicsMotionComponent: Component, Equatable {
    public var linearVelocity: SIMD3<Float>
    public var angularVelocity: SIMD3<Float>

    public init() {
        self.init(linearVelocity: .zero, angularVelocity: .zero)
    }

    public init(linearVelocity: SIMD3<Float> = .zero, angularVelocity: SIMD3<Float> = .zero) {
        self.linearVelocity = linearVelocity
        self.angularVelocity = angularVelocity
    }
}

/// The simulation's settings, as RealityKit's `PhysicsSimulationComponent`. The scene simulates as the first anchor
/// with one says, or with RealityKit's defaults.
public struct PhysicsSimulationComponent: Component, Equatable {

    public struct CollisionOptions: OptionSet, Hashable, Sendable {
        public let rawValue: UInt8
        public init(rawValue: UInt8) { self.rawValue = rawValue }

        public static let none: CollisionOptions = []
        public static let reportKinematicVsStatic = CollisionOptions(rawValue: 1)
        public static let reportKinematicVsKinematic = CollisionOptions(rawValue: 2)
        public static let all: CollisionOptions = [.reportKinematicVsStatic, .reportKinematicVsKinematic]
    }

    public struct SolverIterations: Equatable, Sendable {
        public var positionIterations: Int
        public var velocityIterations: Int

        public init(positionIterations: Int = 6, velocityIterations: Int = 1) {
            self.positionIterations = positionIterations
            self.velocityIterations = velocityIterations
        }
    }

    public var gravity = SIMD3<Float>(0, -9.81, 0)
    /// Which touches between bodies that don't move by the simulation it tells of, as well as those of a dynamic
    /// body; a collision shape without a body counts as kinematic, or static when its component says so. They're
    /// told of as a trigger's are: where the entities are, without an impulse.
    public var collisionOptions: CollisionOptions = .none
    /// How hard the solver works: position iterations set Box3D's sub-steps, a default 6 giving its 4, and velocity
    /// iterations its restitution passes, a default 1 giving its 2; each scales with them.
    public var solverIterations = SolverIterations()

    #if (canImport(CoreMedia) && canImport(Darwin))
    var ownClock: CMClockOrTimebase?

    /// What it simulates by. Until it's given one it goes on as the scene's updates do, and this is the host's clock.
    public var clock: CMClockOrTimebase {
        get { ownClock ?? CMClockGetHostTimeClock() }
        set { ownClock = newValue }
    }

    public static func == (a: PhysicsSimulationComponent, b: PhysicsSimulationComponent) -> Bool {
        a.gravity == b.gravity && a.collisionOptions == b.collisionOptions && a.solverIterations == b.solverIterations && a.ownClock === b.ownClock
    }
    #endif

    public init() {}

    /// The entity whose simulation component governs an entity's simulation: the nearest at or above it.
    @MainActor
    public static func nearestSimulationEntity(for entity: Entity) -> Entity? {
        var current: Entity? = entity
        while let candidate = current {
            if candidate.components.has(PhysicsSimulationComponent.self) { return candidate }
            current = candidate.parent
        }
        return nil
    }
}

/// A capsule moved by `moveCharacter`, sliding along what it meets, as RealityKit's `CharacterControllerComponent`.
/// The capsule stands along `upVector`, centred on the entity, `height` tall including its caps.
public struct CharacterControllerComponent: Component {

    /// What a move met.
    public struct Collision {
        public var characterEntity: Entity
        public var hitEntity: Entity
        public var hitPosition: SIMD3<Float>
        public var hitNormal: SIMD3<Float>
        public var moveDirection: SIMD3<Float>
        public var moveDistance: Float

        public init(characterEntity: Entity, hitEntity: Entity, hitPosition: SIMD3<Float>, hitNormal: SIMD3<Float>,
                    moveDirection: SIMD3<Float>, moveDistance: Float) {
            self.characterEntity = characterEntity
            self.hitEntity = hitEntity
            self.hitPosition = hitPosition
            self.hitNormal = hitNormal
            self.moveDirection = moveDirection
            self.moveDistance = moveDistance
        }
    }

    /// Which sides of the capsule a move touched.
    public struct CollisionFlags: OptionSet, Hashable, Sendable {
        public init(rawValue: UInt8) { self.rawValue = rawValue }
        public let rawValue: UInt8

        public static let none: CollisionFlags = []
        public static let side = CollisionFlags(rawValue: 1)
        public static let top = CollisionFlags(rawValue: 2)
        public static let bottom = CollisionFlags(rawValue: 4)
    }

    public static let defaultRadius: Float = 0.25
    public static let defaultHeight: Float = 2
    public static let defaultSkinWidth: Float = 0.01
    public static let defaultSlopeLimit: Float = 0.785398
    public static let defaultStepLimit: Float = 0.2
    public static let defaultUpVector = SIMD3<Float>(0, 1, 0)

    public var radius: Float
    public var height: Float
    public var skinWidth: Float
    /// The steepest ground it stands on, in radians.
    public var slopeLimit: Float
    /// The highest step it climbs onto as it moves.
    public var stepLimit: Float
    public var upVector: SIMD3<Float>
    public var collisionFilter: CollisionFilter

    public init() {
        self.init(radius: Self.defaultRadius, height: Self.defaultHeight)
    }

    public init(radius: Float, height: Float, skinWidth: Float = defaultSkinWidth, slopeLimit: Float = defaultSlopeLimit,
                stepLimit: Float = defaultStepLimit, upVector: SIMD3<Float> = defaultUpVector,
                collisionFilter: CollisionFilter = .default) {
        self.radius = radius
        self.height = height
        self.skinWidth = skinWidth
        self.slopeLimit = slopeLimit
        self.stepLimit = stepLimit
        self.upVector = upVector
        self.collisionFilter = collisionFilter
    }
}

/// How a character last moved, as RealityKit's `CharacterControllerStateComponent`.
public struct CharacterControllerStateComponent: Component {
    public internal(set) var velocity: SIMD3<Float>
    public internal(set) var isOnGround: Bool

    public init() {
        velocity = .zero
        isOnGround = false
    }
}

extension CollisionComponent: SimulatedComponent {
    @MainActor public static var simulation: any SceneSimulation.Type { PhysicsSimulations.self }
}

extension PhysicsBodyComponent: SimulatedComponent {
    @MainActor public static var simulation: any SceneSimulation.Type { PhysicsSimulations.self }
}

// MARK: - Entities

/// An entity with collision shapes, as RealityKit's `HasCollision`.
@MainActor
public protocol HasCollision: Entity, HasTransform {}

public extension HasCollision where Self: Entity {
    var collision: CollisionComponent? {
        get { components[CollisionComponent.self] }
        set { if let newValue { components.set(newValue) } else { components.remove(CollisionComponent.self) } }
    }
}

/// An entity with a rigid body, as RealityKit's `HasPhysicsBody`.
@MainActor
public protocol HasPhysicsBody: HasCollision {}

public extension HasPhysicsBody where Self: Entity {
    var physicsBody: PhysicsBodyComponent? {
        get { components[PhysicsBodyComponent.self] }
        set { if let newValue { components.set(newValue) } else { components.remove(PhysicsBodyComponent.self) } }
    }

    /// Pushes its body at its centre of mass for the next step, in a reference entity's space, or without one, in its
    /// simulation's.
    func addForce(_ force: SIMD3<Float>, relativeTo referenceEntity: Entity?) {
        simulation?.addForce(inSimulation(direction: force, from: referenceEntity), at: nil, on: self)
    }

    func addForce(_ force: SIMD3<Float>, at position: SIMD3<Float>, relativeTo referenceEntity: Entity?) {
        simulation?.addForce(inSimulation(direction: force, from: referenceEntity),
                             at: inSimulation(position: position, from: referenceEntity), on: self)
    }

    func addTorque(_ torque: SIMD3<Float>, relativeTo referenceEntity: Entity?) {
        simulation?.addTorque(inSimulation(direction: torque, from: referenceEntity), on: self)
    }

    /// Drops the forces and torques waiting for the next step.
    func clearForcesAndTorques() {
        simulation?.clearForces(on: self)
    }

    func applyLinearImpulse(_ impulse: SIMD3<Float>, relativeTo referenceEntity: Entity?) {
        simulation?.applyImpulse(inSimulation(direction: impulse, from: referenceEntity), at: nil, on: self)
    }

    func applyAngularImpulse(_ impulse: SIMD3<Float>, relativeTo referenceEntity: Entity?) {
        simulation?.applyAngularImpulse(inSimulation(direction: impulse, from: referenceEntity), on: self)
    }

    func applyImpulse(_ impulse: SIMD3<Float>, at position: SIMD3<Float>, relativeTo referenceEntity: Entity?) {
        simulation?.applyImpulse(inSimulation(direction: impulse, from: referenceEntity),
                                 at: inSimulation(position: position, from: referenceEntity), on: self)
    }

    /// Moves its body, and those below it when `recursive`, to a transform, stopping them.
    func resetPhysicsTransform(_ transform: Transform, recursive: Bool = true) {
        self.transform = transform
        resetPhysicsTransform(recursive: recursive)
    }

    /// Moves its body, and those below it when `recursive`, to where their entities are, stopping them.
    func resetPhysicsTransform(recursive: Bool = true) {
        physics?.reset(self, recursive: recursive)
    }

    private var physics: PhysicsSimulations? { scene?.simulation(PhysicsSimulations.self) }

    private var simulation: PhysicsSimulation? { physics?.simulation(of: self) }

    private func inSimulation(direction: SIMD3<Float>, from reference: Entity?) -> SIMD3<Float> {
        reference?.convert(direction: direction, to: simulation?.root) ?? direction
    }

    private func inSimulation(position: SIMD3<Float>, from reference: Entity?) -> SIMD3<Float> {
        reference?.convert(position: position, to: simulation?.root) ?? position
    }
}

/// An entity with velocities, as RealityKit's `HasPhysicsMotion`.
@MainActor
public protocol HasPhysicsMotion: Entity, HasTransform {}

public extension HasPhysicsMotion where Self: Entity {
    var physicsMotion: PhysicsMotionComponent? {
        get { components[PhysicsMotionComponent.self] }
        set { if let newValue { components.set(newValue) } else { components.remove(PhysicsMotionComponent.self) } }
    }
}

/// An entity with a body and velocities, as RealityKit's `HasPhysics`.
@MainActor
public protocol HasPhysics: HasPhysicsBody, HasPhysicsMotion {}

extension ModelEntity: HasPhysics {}

extension ModelEntity {

    /// A model with a collision shape and a dynamic body of a mass.
    public convenience init(mesh: MeshResource, materials: [any SceneReality.Material] = [],
                            collisionShape: ShapeResource, mass: Float) {
        self.init(mesh: mesh, materials: materials, collisionShapes: [collisionShape], mass: mass)
    }

    public convenience init(mesh: MeshResource, materials: [any SceneReality.Material] = [],
                            collisionShapes: [ShapeResource], mass: Float) {
        self.init(mesh: mesh, materials: materials)
        components.set(CollisionComponent(shapes: collisionShapes))
        components.set(PhysicsBodyComponent(shapes: collisionShapes, mass: mass))
    }
}

extension Entity {

    /// Gives it, and those below it when `recursive`, a box around each model's mesh as its collision shape.
    public func generateCollisionShapes(recursive: Bool) {
        generateCollisionShapes(recursive: recursive, static: false)
    }

    public func generateCollisionShapes(recursive: Bool, static isStatic: Bool) {
        if let model = components[ModelComponent.self] {
            let bounds = model.mesh.bounds
            if !bounds.isEmpty {
                let shape = ShapeResource.generateBox(size: bounds.extents).offsetBy(translation: bounds.center)
                components.set(CollisionComponent(shapes: [shape], isStatic: isStatic))
            }
        }
        if recursive {
            for child in children { child.generateCollisionShapes(recursive: true, static: isStatic) }
        }
    }

    /// Its character controller, as RealityKit's `characterController`.
    public var characterController: CharacterControllerComponent? {
        get { components[CharacterControllerComponent.self] }
        set {
            if let newValue { components.set(newValue) } else { components.remove(CharacterControllerComponent.self) }
        }
    }

    /// How its character last moved.
    public var characterControllerState: CharacterControllerStateComponent? {
        get { components[CharacterControllerStateComponent.self] }
        set { components[CharacterControllerStateComponent.self] = newValue }
    }
}

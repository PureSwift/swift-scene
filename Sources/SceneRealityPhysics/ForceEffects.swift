import Foundation
import Physics3D
import SceneCore
@_spi(SceneRealityEngine) import SceneReality
#if canImport(simd)
public import simd
#endif

/// What a force effect's values do to a body, as RealityKit's `ForceMode`.
public enum ForceMode: Codable, Hashable, Sendable {
    /// Newtons, over each step.
    case force
    /// Metres per second squared, whatever the body's mass.
    case acceleration
    /// Newton seconds, at each step.
    case impulse
    /// Metres per second, at each step, whatever the body's mass.
    case velocity
}

/// The places a force effect reaches.
public enum ForceEffectBounds: Equatable, Sendable {
    case sphere(radius: Double)
}

/// How a force effect weakens away from its middle: to (1 − distance ÷ radius) raised to the rate.
public struct SpatialForceFalloff: Equatable, Sendable {

    public var bounds: ForceEffectBounds

    public var rate: Double

    /// Kept, not used: it makes no difference in Apple's simulation either.
    public var distanceOffset: Double

    public init(bounds: ForceEffectBounds, rate: Double = 1, distanceOffset: Double = 0) {
        self.bounds = bounds
        self.rate = rate
        self.distanceOffset = distanceOffset
    }

    func factor(at distance: Float) -> Float {
        guard case .sphere(let radius) = bounds, radius > 0 else { return 0 }
        let left = 1 - Double(distance) / radius
        return left > 0 ? Float(pow(left, rate)) : 0
    }
}

/// How a force effect weakens with time: to (1 − time ÷ duration) raised to the rate, then nothing.
public struct TimedForceFalloff: Equatable, Sendable {

    public var duration: TimeInterval

    public var rate: Double

    public init(duration: TimeInterval, rate: Double = 1) {
        self.duration = duration
        self.rate = rate
    }

    func factor(at time: TimeInterval) -> Float {
        guard duration > 0 else { return 0 }
        let left = 1 - time / duration
        return left > 0 ? Float(pow(left, rate)) : 0
    }
}

/// What a force effect asks to be told of the bodies it moves.
public struct PhysicsBodyParameterTypes: Codable, OptionSet, Hashable, Sendable {

    public let rawValue: UInt32

    public init(rawValue: UInt32) {
        self.rawValue = rawValue
    }

    public static let position = PhysicsBodyParameterTypes(rawValue: 1)
    public static let orientation = PhysicsBodyParameterTypes(rawValue: 2)
    public static let velocity = PhysicsBodyParameterTypes(rawValue: 4)
    public static let angularVelocity = PhysicsBodyParameterTypes(rawValue: 8)
    public static let distance = PhysicsBodyParameterTypes(rawValue: 16)
    public static let mass = PhysicsBodyParameterTypes(rawValue: 32)
    public static let inertiaTensor = PhysicsBodyParameterTypes(rawValue: 64)
}

/// One value for each body a force effect moves, in order.
public struct UnsafeForceEffectBuffer<T>: Sequence {

    let values: [T]

    public subscript(index: Int) -> T { values[index] }

    public var count: Int { values.count }

    public struct Iterator: IteratorProtocol {
        var values: IndexingIterator<[T]>

        public mutating func next() -> T? { values.next() }
    }

    public func makeIterator() -> Iterator { Iterator(values: values.makeIterator()) }
}

/// The bodies a force effect moves in a step, in the effect's own space, and the forces it gives them. Those the
/// effect's `parameterTypes` don't ask for are nil.
public struct ForceEffectParameters {

    /// The entity with the effect.
    public let entity: Entity

    public let physicsBodyCount: Int

    /// How long the step is.
    public let fixedDeltaTime: TimeInterval

    /// How long the effect has run, this step included.
    public let elapsedTime: TimeInterval

    public let positions: UnsafeForceEffectBuffer<SIMD3<Float>>?
    public let orientations: UnsafeForceEffectBuffer<Quaternion>?
    public let velocities: UnsafeForceEffectBuffer<SIMD3<Float>>?
    public let angularVelocities: UnsafeForceEffectBuffer<SIMD3<Float>>?
    /// From the effect's middle.
    public let distances: UnsafeForceEffectBuffer<Float>?
    public let masses: UnsafeForceEffectBuffer<Float>?

    /// Each body's inertia about its centre as a matrix's three columns.
    public let inertiaTensors: UnsafeForceEffectBuffer<simd_float3x3>?

    final class Output {
        var forces: [SIMD3<Float>]
        var torques: [SIMD3<Float>]

        init(count: Int) {
            forces = Array(repeating: .zero, count: count)
            torques = forces
        }
    }

    let output: Output

    public func setForce(_ force: SIMD3<Float>, index: Int) {
        output.forces[index] = force
    }

    public func setTorque(_ torque: SIMD3<Float>, index: Int) {
        output.torques[index] = torque
    }
}

/// A force effect being worked out for a step, as a handler given to `register` is told of it.
public struct ForceEffectEvent<ForceEffectType: ForceEffectProtocol> {
    public var effect: ForceEffectType
    public var parameters: ForceEffectParameters
}

/// The handlers registered for types of force effect.
@MainActor
enum ForceEffectRegistry {
    static var handlers: [ObjectIdentifier: Any] = [:]
}

/// What pushes bodies about, as RealityKit's `ForceEffectProtocol`. At each step `update` is given the bodies the
/// effect reaches, in its own space, and sets a force for each.
public protocol ForceEffectProtocol {
    var parameterTypes: PhysicsBodyParameterTypes { get }
    var forceMode: ForceMode { get }
    func update(parameters: inout ForceEffectParameters)
}

public extension ForceEffectProtocol {

    var parameterTypes: PhysicsBodyParameterTypes { [] }

    func update(parameters: inout ForceEffectParameters) {}

    /// Makes the type known, with a handler to run in place of its `update`. An effect without one needn't be
    /// registered.
    @MainActor
    static func register(_ updateHandler: (@MainActor (inout ForceEffectEvent<Self>) -> Void)? = nil) {
        ForceEffectRegistry.handlers[ObjectIdentifier(Self.self)] = updateHandler
    }

    @MainActor
    internal func run(_ parameters: inout ForceEffectParameters) {
        guard let handler = ForceEffectRegistry.handlers[ObjectIdentifier(Self.self)]
            as? @MainActor (inout ForceEffectEvent<Self>) -> Void else {
            update(parameters: &parameters)
            return
        }
        var event = ForceEffectEvent(effect: self, parameters: parameters)
        handler(&event)
        parameters = event.parameters
    }
}

/// A force effect of any type, placed and weakened.
public protocol ForceEffectBase {
    associatedtype ForceEffectType: ForceEffectProtocol
    var effect: ForceEffectType { get }
    var spatialFalloff: SpatialForceFalloff? { get }
    var timedFalloff: TimedForceFalloff? { get }
    var position: SIMD3<Float> { get }
    var orientation: Quaternion { get }
    var strengthScale: Float { get }
    var mask: CollisionGroup { get }
}

/// A force effect placed in its entity's space, as RealityKit's `ForceEffect`.
public struct ForceEffect<ForceEffectType: ForceEffectProtocol>: ForceEffectBase {

    public var effect: ForceEffectType
    public var spatialFalloff: SpatialForceFalloff?
    public var timedFalloff: TimedForceFalloff?
    public var position: SIMD3<Float>
    public var orientation: Quaternion
    public var strengthScale: Float

    /// The groups of bodies it moves.
    public var mask: CollisionGroup

    public init(effect: ForceEffectType, strengthScale: Double = 1, spatialFalloff: SpatialForceFalloff? = nil,
                timedFalloff: TimedForceFalloff? = nil, position: SIMD3<Float> = SIMD3(0, 0, 0),
                orientation: Quaternion = .identity, mask: CollisionGroup = .all) {
        self.effect = effect
        self.spatialFalloff = spatialFalloff
        self.timedFalloff = timedFalloff
        self.position = position
        self.orientation = orientation
        self.strengthScale = Float(strengthScale)
        self.mask = mask
    }
}

/// Force effects on an entity, pushing the dynamic bodies of its simulation, as RealityKit's `ForceEffectComponent`.
public struct ForceEffectComponent: Component {

    public enum SimulationState: Hashable, Sendable {
        /// From the beginning.
        case start
        case pause
        case resume
    }

    public var effects: [any ForceEffectBase]

    /// What to do from the next step, which takes it and leaves nil.
    public var simulationState: SimulationState?

    public init(effects: [any ForceEffectBase], simulationState: SimulationState = .start) {
        self.effects = effects
        self.simulationState = simulationState
    }

    public init(effect: any ForceEffectBase) {
        self.init(effects: [effect])
    }
}

extension ForceEffectComponent: SimulatedComponent {
    @MainActor public static var simulation: any SceneSimulation.Type { PhysicsSimulation.self }
}

// MARK: - Effects

/// The same force everywhere, along a direction.
public struct ConstantForceEffect: ForceEffectProtocol, Codable, Equatable, Sendable {
    public let strength: Float
    public let direction: SIMD3<Float>
    public var forceMode = ForceMode.force

    public init(strength: Double, direction: SIMD3<Float>) {
        self.strength = Float(strength)
        self.direction = direction
    }

    public var parameterTypes: PhysicsBodyParameterTypes { [] }

    public func update(parameters: inout ForceEffectParameters) {
        let force = unit(direction) * strength
        for index in 0..<parameters.physicsBodyCount { parameters.setForce(force, index: index) }
    }
}

/// The same pull toward the middle from everywhere.
public struct ConstantRadialForceEffect: ForceEffectProtocol, Codable, Equatable, Sendable {
    public let strength: Float
    public var forceMode = ForceMode.force

    public init(strength: Double) {
        self.strength = Float(strength)
    }

    public var parameterTypes: PhysicsBodyParameterTypes { .position }

    public func update(parameters: inout ForceEffectParameters) {
        guard let positions = parameters.positions else { return }
        for index in 0..<parameters.physicsBodyCount { parameters.setForce(unit(positions[index]) * -strength, index: index) }
    }
}

/// A spring toward a distance from the middle, pulling from further and pushing from nearer.
public struct RadialForceEffect: ForceEffectProtocol, Codable, Equatable, Sendable {
    public let strength: Float
    public let restDistance: Float
    public var forceMode = ForceMode.force

    public init(strength: Double, restDistance: Double) {
        self.strength = Float(strength)
        self.restDistance = Float(restDistance)
    }

    public var parameterTypes: PhysicsBodyParameterTypes { .position }

    public func update(parameters: inout ForceEffectParameters) {
        guard let positions = parameters.positions else { return }
        for index in 0..<parameters.physicsBodyCount {
            let position = positions[index]
            parameters.setForce(unit(position) * (strength * (restDistance - position.length)), index: index)
        }
    }
}

/// A push round an axis, harder further from it.
public struct VortexForceEffect: ForceEffectProtocol, Codable, Equatable, Sendable {
    public let strength: Float
    public let axis: SIMD3<Float>
    public var forceMode = ForceMode.force

    public init(strength: Double, axis: SIMD3<Float>) {
        self.strength = Float(strength)
        self.axis = axis
    }

    public var parameterTypes: PhysicsBodyParameterTypes { .position }

    public func update(parameters: inout ForceEffectParameters) {
        guard let positions = parameters.positions else { return }
        let axis = unit(axis)
        for index in 0..<parameters.physicsBodyCount {
            parameters.setForce(axis.cross(positions[index]) * strength, index: index)
        }
    }
}

/// A force against a body's movement, harder the faster it moves.
public struct DragForceEffect: ForceEffectProtocol, Codable, Equatable, Sendable {
    public let strength: Float
    public var forceMode = ForceMode.force

    public init(strength: Double) {
        self.strength = Float(strength)
    }

    public var parameterTypes: PhysicsBodyParameterTypes { .velocity }

    public func update(parameters: inout ForceEffectParameters) {
        guard let velocities = parameters.velocities else { return }
        for index in 0..<parameters.physicsBodyCount { parameters.setForce(velocities[index] * -strength, index: index) }
    }
}

/// Random pushes on what moves, harder the faster it does, and none at rest, as Apple's. The random field is
/// swift-scene's own: rougher as `smoothness` falls from 1 to 0, and changing with time at `speed`.
public struct TurbulenceForceEffect: ForceEffectProtocol, Codable, Equatable, Sendable {
    public let strength: Float
    public let smoothness: Float
    public let speed: Float
    public var forceMode = ForceMode.force

    public init(strength: Double, smoothness: Double, speed: Double) {
        self.strength = Float(strength)
        self.smoothness = Float(smoothness)
        self.speed = Float(speed)
    }

    public var parameterTypes: PhysicsBodyParameterTypes { [.position, .velocity] }

    public func update(parameters: inout ForceEffectParameters) {
        guard let positions = parameters.positions, let velocities = parameters.velocities else { return }
        let frequency = 1 + 31 * (1 - min(max(smoothness, 0), 1))
        let drift = Float(parameters.elapsedTime) * speed
        for index in 0..<parameters.physicsBodyCount {
            let place = positions[index] * frequency + SIMD3(repeating: drift)
            // Three fields far enough apart to look like they have nothing to do with each other.
            let push = SIMD3(Self.noise(place), Self.noise(place + SIMD3(31.4, 17.9, 5.3)),
                             Self.noise(place + SIMD3(-11.7, 43.1, 23.9)))
            parameters.setForce(push * (2 * strength * velocities[index].length), index: index)
        }
    }

    /// Values at whole coordinates, from −1 to 1, smoothly joined.
    static func noise(_ p: SIMD3<Float>) -> Float {
        let base = p.rounded(.down)
        let f = p - base
        let s = f * f * (SIMD3(repeating: 3) - 2 * f)
        func value(_ x: Int32, _ y: Int32, _ z: Int32) -> Float {
            func cell(_ value: Float) -> Int32 { Int32(truncatingIfNeeded: Int64(max(min(value, 1e9), -1e9))) }
            var h = UInt32(bitPattern: (cell(base.x) &+ x) &* 374_761_393 &+ (cell(base.y) &+ y) &* 668_265_263
                &+ (cell(base.z) &+ z) &* 1_274_126_177)
            h = (h ^ (h >> 13)) &* 1_274_126_177
            h ^= h >> 16
            return Float(h) / Float(UInt32.max) * 2 - 1
        }
        func mix(_ a: Float, _ b: Float, _ t: Float) -> Float { a + (b - a) * t }
        let near = mix(mix(value(0, 0, 0), value(1, 0, 0), s.x), mix(value(0, 1, 0), value(1, 1, 0), s.x), s.y)
        let far = mix(mix(value(0, 0, 1), value(1, 0, 1), s.x), mix(value(0, 1, 1), value(1, 1, 1), s.x), s.y)
        return mix(near, far, s.z)
    }
}

/// A direction at unit length, or zero for none.
private func unit(_ v: SIMD3<Float>) -> SIMD3<Float> {
    let length = v.length
    return length > 1e-9 ? v / length : .zero
}

// MARK: - Simulation

extension PhysicsSimulation {

    /// How long a component's effects have run, and whether they're running.
    struct ForceClock {
        var elapsed: TimeInterval = 0
        var isRunning = true
    }

    /// Takes components' changes of state: each is done once.
    func readForceStates() -> [(entity: Entity, component: ForceEffectComponent)] {
        guard let scene else { return [] }
        var found: [(entity: Entity, component: ForceEffectComponent)] = []
        var seen = Set<ObjectIdentifier>()
        for entity in scene.performQuery(EntityQuery(where: .has(ForceEffectComponent.self))) where entity.isActive {
            guard var component = entity.components[ForceEffectComponent.self] else { continue }
            let id = ObjectIdentifier(entity)
            seen.insert(id)
            var clock = forceClocks[id] ?? ForceClock()
            switch component.simulationState {
            case .start?: clock = ForceClock()
            case .pause?: clock.isRunning = false
            case .resume?: clock.isRunning = true
            case nil: break
            }
            forceClocks[id] = clock
            if component.simulationState != nil {
                component.simulationState = nil
                entity.components.set(component)
            }
            if clock.isRunning { found.append((entity, component)) }
        }
        forceClocks = forceClocks.filter { seen.contains($0.key) }
        return found
    }

    /// Gives bodies the forces of the effects that reach them, for a step.
    func applyForceEffects(_ components: [(entity: Entity, component: ForceEffectComponent)], step: Float) {
        for (entity, component) in components {
            let id = ObjectIdentifier(entity)
            forceClocks[id]?.elapsed += TimeInterval(step)
            let elapsed = forceClocks[id]?.elapsed ?? 0
            let root = PhysicsSimulationComponent.nearestSimulationEntity(for: entity)
            for effect in component.effects {
                let reached = records.values.filter { record in
                    guard record.isDynamic, let body = record.entity,
                          effect.mask.rawValue & record.config.filter.group.rawValue != 0 else { return false }
                    return PhysicsSimulationComponent.nearestSimulationEntity(for: body) === root
                }
                guard !reached.isEmpty else { continue }
                apply(effect, of: entity, to: reached, step: step, elapsed: elapsed)
            }
        }
    }

    private func apply<Effect: ForceEffectBase>(_ placed: Effect, of entity: Entity, to records: [Record], step: Float,
                                                elapsed: TimeInterval) {
        let fade = placed.strengthScale * (placed.timedFalloff?.factor(at: elapsed) ?? 1)
        guard fade != 0 else { return }
        // Into the effect's space, turned and moved but not scaled.
        let turn = (entity.orientation(relativeTo: nil) * placed.orientation).normalized
        let origin = entity.convert(position: placed.position, to: nil)
        let back = turn.inverse
        let wanted = placed.effect.parameterTypes
        let positions = records.map { back.act(SIMD3(b3Body_GetWorldCenter($0.body)) - origin) }
        func values<T>(_ type: PhysicsBodyParameterTypes, _ value: (Record) -> T) -> UnsafeForceEffectBuffer<T>? {
            wanted.contains(type) ? UnsafeForceEffectBuffer(values: records.map(value)) : nil
        }
        var parameters = ForceEffectParameters(
            entity: entity, physicsBodyCount: records.count, fixedDeltaTime: TimeInterval(step), elapsedTime: elapsed,
            positions: wanted.contains(.position) ? UnsafeForceEffectBuffer(values: positions) : nil,
            orientations: values(.orientation) { (back * Quaternion(b3Body_GetRotation($0.body))).normalized },
            velocities: values(.velocity) { back.act(SIMD3(b3Body_GetLinearVelocity($0.body))) },
            angularVelocities: values(.angularVelocity) { back.act(SIMD3(b3Body_GetAngularVelocity($0.body))) },
            distances: wanted.contains(.distance) ? UnsafeForceEffectBuffer(values: positions.map(\.length)) : nil,
            masses: values(.mass) { b3Body_GetMass($0.body) },
            inertiaTensors: values(.inertiaTensor) { record in
                let inertia = b3Body_GetLocalRotationalInertia(record.body)
                let local = back * Quaternion(b3Body_GetRotation(record.body))
                return simd_float3x3(columns: Self.turned(inertia, by: local))
            },
            output: .init(count: records.count)
        )
        placed.effect.run(&parameters)
        let mode = placed.effect.forceMode
        for (index, record) in records.enumerated() {
            let factor = fade * (placed.spatialFalloff?.factor(at: positions[index].length) ?? 1)
            let force = turn.act(parameters.output.forces[index]) * factor
            let torque = turn.act(parameters.output.torques[index]) * factor
            if force != .zero { push(record.body, force, mode) }
            if torque != .zero { twist(record.body, torque, mode) }
        }
    }

    private func push(_ body: b3BodyId, _ force: SIMD3<Float>, _ mode: ForceMode) {
        switch mode {
        case .force: b3Body_ApplyForceToCenter(body, b3Vec3(force), true)
        case .acceleration: b3Body_ApplyForceToCenter(body, b3Vec3(force * b3Body_GetMass(body)), true)
        case .impulse: b3Body_ApplyLinearImpulseToCenter(body, b3Vec3(force), true)
        case .velocity: b3Body_SetLinearVelocity(body, b3Vec3(SIMD3(b3Body_GetLinearVelocity(body)) + force))
        }
    }

    private func twist(_ body: b3BodyId, _ torque: SIMD3<Float>, _ mode: ForceMode) {
        switch mode {
        case .force: b3Body_ApplyTorque(body, b3Vec3(torque), true)
        case .acceleration:
            let (x, y, z) = Self.turned(b3Body_GetLocalRotationalInertia(body), by: Quaternion(b3Body_GetRotation(body)))
            b3Body_ApplyTorque(body, b3Vec3(x * torque.x + y * torque.y + z * torque.z), true)
        case .impulse: b3Body_ApplyAngularImpulse(body, b3Vec3(torque), true)
        case .velocity: b3Body_SetAngularVelocity(body, b3Vec3(SIMD3(b3Body_GetAngularVelocity(body)) + torque))
        }
    }

    /// An inertia in a body's frame, in the frame the body is turned from.
    static func turned(_ m: b3Matrix3, by q: Quaternion) -> (SIMD3<Float>, SIMD3<Float>, SIMD3<Float>) {
        // R M Rᵀ, a column at a time.
        let back = q.inverse
        func column(_ axis: SIMD3<Float>) -> SIMD3<Float> {
            let v = back.act(axis)
            return q.act(SIMD3(m.cx) * v.x + SIMD3(m.cy) * v.y + SIMD3(m.cz) * v.z)
        }
        return (column(SIMD3(1, 0, 0)), column(SIMD3(0, 1, 0)), column(SIMD3(0, 0, 1)))
    }
}

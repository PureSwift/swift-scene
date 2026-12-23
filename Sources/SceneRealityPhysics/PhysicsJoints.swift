import Foundation
import Physics3D
import SceneCore
@_spi(SceneRealityEngine) import SceneReality

/// Holds two bodies together at a pin on each, as RealityKit's `PhysicsJoint`. A joint's axes are its pins'.
public protocol PhysicsJoint: Equatable {
    var pin0: GeometricPin { get set }
    var pin1: GeometricPin { get set }
    /// Whether the two bodies collide with each other.
    var checksForInternalCollisions: Bool { get }
    /// Whether a simulation holds its bodies. A joint given to one is a copy: this one stays inactive, and the copy in
    /// the simulation entity's `PhysicsJointsComponent` is active.
    var isActive: Bool { get }
}

public extension PhysicsJoint {

    /// Adds it to the simulation its bodies are in: to the `PhysicsJointsComponent` of the entity governing it, or of
    /// the first pin's when none does. Returns that entity.
    @discardableResult
    @MainActor
    func addToSimulation() throws -> Entity {
        guard let entity0 = pin0.entity, let entity1 = pin1.entity else { throw PhysicsJointError.referencedEntityIsNil }
        for entity in [entity0, entity1] where !entity.components.has(PhysicsBodyComponent.self) {
            throw PhysicsJointError.entityDoesNotHavePhysicsBodyComponent(entityName: entity.name)
        }
        guard entity0 !== entity1 else {
            throw PhysicsJointError.referencesTheSameEntityTwice(entityName: entity0.name)
        }
        let simulation0 = PhysicsSimulationComponent.nearestSimulationEntity(for: entity0)
        let simulation1 = PhysicsSimulationComponent.nearestSimulationEntity(for: entity1)
        guard simulation0 === simulation1, entity0.scene === entity1.scene else {
            throw PhysicsJointError.entitiesInDifferentPhysicsSimulations(simulationEntity0Name: simulation0?.name,
                                                                          simulationEntity1Name: simulation1?.name)
        }
        let holder = simulation0 ?? entity0
        var component = holder.components[PhysicsJointsComponent.self] ?? PhysicsJointsComponent()
        component.joints.append(self)
        holder.components.set(component)
        return holder
    }
}

/// Why a joint can't be simulated.
enum PhysicsJointError: Error, Equatable {
    case referencedEntityIsNil
    case entityDoesNotHavePhysicsBodyComponent(entityName: String)
    case referencesTheSameEntityTwice(entityName: String)
    case entitiesInDifferentPhysicsSimulations(simulationEntity0Name: String?, simulationEntity1Name: String?)
}

/// What a joint in a simulation is there, shared by its copies.
final class JointState {
    var isActive = false
}

/// A joint this module simulates.
protocol SimulatedJoint: PhysicsJoint {
    var state: JointState? { get set }
    var motion: JointMotion { get }
}

extension SimulatedJoint {
    public var isActive: Bool { state?.isActive ?? false }
}

/// Holds the pins' places and orientations together.
public struct PhysicsFixedJoint: SimulatedJoint {
    public var pin0: GeometricPin
    public var pin1: GeometricPin
    var state: JointState?

    public init(pin0: GeometricPin, pin1: GeometricPin) {
        self.pin0 = pin0
        self.pin1 = pin1
    }

    public var checksForInternalCollisions: Bool { false }

    var motion: JointMotion { JointMotion() }

    public static func == (lhs: Self, rhs: Self) -> Bool { lhs.pin0 == rhs.pin0 && lhs.pin1 == rhs.pin1 }
}

/// Holds the pins' places together, leaving them to turn: within a cone about the first's x axis, when limited.
public struct PhysicsSphericalJoint: SimulatedJoint {
    public var pin0: GeometricPin
    public var pin1: GeometricPin
    /// How far, in radians, the second pin's x axis may swing about the first's y and z axes.
    public var angularLimitInYZ: (Float, Float)?
    public var checksForInternalCollisions: Bool
    var state: JointState?

    public init(pin0: GeometricPin, pin1: GeometricPin, angularLimitInYZ: (Float, Float)? = nil,
                checksForInternalCollisions: Bool = false) {
        self.pin0 = pin0
        self.pin1 = pin1
        self.angularLimitInYZ = angularLimitInYZ
        self.checksForInternalCollisions = checksForInternalCollisions
    }

    var motion: JointMotion {
        func limit(_ angle: Float?) -> PhysicsCustomJoint.MotionLimit { angle.map { .range(-abs($0)...abs($0)) } ?? .unlimited }
        return JointMotion(angular: (.unlimited, limit(angularLimitInYZ?.0), limit(angularLimitInYZ?.1)))
    }

    public static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.pin0 == rhs.pin0 && lhs.pin1 == rhs.pin1 && lhs.angularLimitInYZ?.0 == rhs.angularLimitInYZ?.0
            && lhs.angularLimitInYZ?.1 == rhs.angularLimitInYZ?.1
            && lhs.checksForInternalCollisions == rhs.checksForInternalCollisions
    }
}

/// A hinge about the pins' x axes.
public struct PhysicsRevoluteJoint: SimulatedJoint {
    public var pin0: GeometricPin
    public var pin1: GeometricPin
    /// How far it may turn, in radians.
    public var angularLimit: ClosedRange<Float>?
    public var checksForInternalCollisions: Bool
    var state: JointState?

    public init(pin0: GeometricPin, pin1: GeometricPin, angularLimit: ClosedRange<Float>? = nil,
                checksForInternalCollisions: Bool = false) {
        self.pin0 = pin0
        self.pin1 = pin1
        self.angularLimit = angularLimit
        self.checksForInternalCollisions = checksForInternalCollisions
    }

    var motion: JointMotion { JointMotion(angular: (.init(angularLimit), .fixed, .fixed)) }

    public static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.pin0 == rhs.pin0 && lhs.pin1 == rhs.pin1 && lhs.angularLimit == rhs.angularLimit
            && lhs.checksForInternalCollisions == rhs.checksForInternalCollisions
    }
}

/// A slide along the pins' x axes, without turning.
public struct PhysicsPrismaticJoint: SimulatedJoint {
    public var pin0: GeometricPin
    public var pin1: GeometricPin
    /// How far it may slide.
    public var linearLimit: ClosedRange<Float>?
    public var checksForInternalCollisions: Bool
    var state: JointState?

    public init(pin0: GeometricPin, pin1: GeometricPin, linearLimit: ClosedRange<Float>? = nil,
                checksForInternalCollisions: Bool = false) {
        self.pin0 = pin0
        self.pin1 = pin1
        self.linearLimit = linearLimit
        self.checksForInternalCollisions = checksForInternalCollisions
    }

    var motion: JointMotion { JointMotion(linear: (.init(linearLimit), .fixed, .fixed)) }

    public static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.pin0 == rhs.pin0 && lhs.pin1 == rhs.pin1 && lhs.linearLimit == rhs.linearLimit
            && lhs.checksForInternalCollisions == rhs.checksForInternalCollisions
    }
}

/// Keeps the pins within a range of distances, however they turn.
public struct PhysicsDistanceJoint: SimulatedJoint {
    public var pin0: GeometricPin
    public var pin1: GeometricPin
    public var distanceLimit: ClosedRange<Float>
    public var checksForInternalCollisions: Bool
    /// How far past the limits Apple's simulation lets it go. Kept, not used: Box3D's has its own.
    public var tolerance: Float = 0.01
    var state: JointState?

    public init(pin0: GeometricPin, pin1: GeometricPin, distanceLimit: ClosedRange<Float>,
                checksForInternalCollisions: Bool = false) {
        self.pin0 = pin0
        self.pin1 = pin1
        self.distanceLimit = distanceLimit
        self.checksForInternalCollisions = checksForInternalCollisions
    }

    var motion: JointMotion {
        JointMotion(linear: (.unlimited, .unlimited, .unlimited), angular: (.unlimited, .unlimited, .unlimited),
                    distance: distanceLimit)
    }

    public static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.pin0 == rhs.pin0 && lhs.pin1 == rhs.pin1 && lhs.distanceLimit == rhs.distanceLimit
            && lhs.checksForInternalCollisions == rhs.checksForInternalCollisions && lhs.tolerance == rhs.tolerance
    }
}

/// Limits movement along and about each of the pins' axes separately.
public struct PhysicsCustomJoint: SimulatedJoint {

    public enum MotionLimit: Equatable, Sendable {
        case fixed
        case unlimited
        case range(ClosedRange<Float>)

        init(_ range: ClosedRange<Float>?) {
            self = range.map(MotionLimit.range) ?? .unlimited
        }
    }

    public var pin0: GeometricPin
    public var pin1: GeometricPin
    public var linearMotionAlongX: MotionLimit
    public var linearMotionAlongY: MotionLimit
    public var linearMotionAlongZ: MotionLimit
    public var angularMotionAroundX: MotionLimit
    public var angularMotionAroundY: MotionLimit
    public var angularMotionAroundZ: MotionLimit
    public var checksForInternalCollisions: Bool
    var state: JointState?

    public init(pin0: GeometricPin, pin1: GeometricPin, linearMotionAlongX: MotionLimit = .fixed,
                linearMotionAlongY: MotionLimit = .fixed, linearMotionAlongZ: MotionLimit = .fixed,
                angularMotionAroundX: MotionLimit = .fixed, angularMotionAroundY: MotionLimit = .fixed,
                angularMotionAroundZ: MotionLimit = .fixed, checksForInternalCollisions: Bool = false) {
        self.pin0 = pin0
        self.pin1 = pin1
        self.linearMotionAlongX = linearMotionAlongX
        self.linearMotionAlongY = linearMotionAlongY
        self.linearMotionAlongZ = linearMotionAlongZ
        self.angularMotionAroundX = angularMotionAroundX
        self.angularMotionAroundY = angularMotionAroundY
        self.angularMotionAroundZ = angularMotionAroundZ
        self.checksForInternalCollisions = checksForInternalCollisions
    }

    var motion: JointMotion {
        JointMotion(linear: (linearMotionAlongX, linearMotionAlongY, linearMotionAlongZ),
                    angular: (angularMotionAroundX, angularMotionAroundY, angularMotionAroundZ))
    }

    public static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.pin0 == rhs.pin0 && lhs.pin1 == rhs.pin1 && lhs.motion == rhs.motion
            && lhs.checksForInternalCollisions == rhs.checksForInternalCollisions
    }
}

/// Joints of any type, in order, as RealityKit's `PhysicsJoints`.
public struct PhysicsJoints: BidirectionalCollection, MutableCollection, RangeReplaceableCollection,
                             ExpressibleByArrayLiteral, Equatable {

    public static func == (lhs: Self, rhs: Self) -> Bool {
        func same<J: PhysicsJoint>(_ a: J, _ b: any PhysicsJoint) -> Bool { a == b as? J }
        return lhs.count == rhs.count && zip(lhs, rhs).allSatisfy { same($0, $1) }
    }

    private var joints: [any PhysicsJoint] = []

    public init() {}

    public init<S: Sequence>(_ joints: S) where S.Element == any PhysicsJoint {
        self.joints = Array(joints)
    }

    public init(arrayLiteral elements: any PhysicsJoint...) {
        joints = elements
    }

    public var count: Int { joints.count }
    public var startIndex: Int { joints.startIndex }
    public var endIndex: Int { joints.endIndex }
    public func index(after i: Int) -> Int { i + 1 }
    public func index(before i: Int) -> Int { i - 1 }

    public subscript(position: Int) -> any PhysicsJoint {
        get { joints[position] }
        set { joints[position] = newValue }
    }

    public mutating func replaceSubrange<C: Collection>(_ subrange: Range<Int>, with newElements: C)
        where C.Element == any PhysicsJoint {
        joints.replaceSubrange(subrange, with: newElements)
    }
}

/// The joints of the simulation its entity governs, as RealityKit's `PhysicsJointsComponent`.
public struct PhysicsJointsComponent: Component, Equatable {

    public var joints: PhysicsJoints

    public init() {
        joints = []
    }

    public init(joints: PhysicsJoints) {
        self.joints = joints
    }
}

extension PhysicsJointsComponent: SimulatedComponent {
    @MainActor public static var simulation: any SceneSimulation.Type { PhysicsSimulations.self }
}

// MARK: - Simulation

/// What a joint leaves its second pin to do in its first's axes.
struct JointMotion: Equatable {

    typealias Limit = PhysicsCustomJoint.MotionLimit

    var linear: [Limit]
    var angular: [Limit]
    var distance: ClosedRange<Float>?

    init(linear: (Limit, Limit, Limit) = (.fixed, .fixed, .fixed), angular: (Limit, Limit, Limit) = (.fixed, .fixed, .fixed),
         distance: ClosedRange<Float>? = nil) {
        self.linear = [linear.0, linear.1, linear.2]
        self.angular = [angular.0, angular.1, angular.2]
        self.distance = distance
    }
}

/// A joint in a world: the Box3D joints that hold it, and the limits none of them has, kept before each step.
final class JointRecord {

    let state: JointState
    let joint: any SimulatedJoint
    let bodyA: b3BodyId
    let bodyB: b3BodyId
    let frameA: b3Transform
    let frameB: b3Transform
    private(set) var ids: [b3JointId] = []
    /// Whether it has limits Box3D's joints don't keep.
    private(set) var keepsLimits = false
    /// Whether it's a distance joint whose pins are being moved apart.
    private var isParting = false

    @MainActor
    init?(_ joint: any SimulatedJoint, state: JointState, in world: b3WorldId, bodyA: b3BodyId, bodyB: b3BodyId,
          frameA: b3Transform, frameB: b3Transform) {
        self.state = state
        self.joint = joint
        self.bodyA = bodyA
        self.bodyB = bodyB
        self.frameA = frameA
        self.frameB = frameB
        make(joint.motion, in: world)
        guard ids.allSatisfy({ b3Joint_IsValid($0) }) else { return nil }
    }

    /// Whether the joint can stay as it is for these.
    func matches(_ joint: any SimulatedJoint, bodyA: b3BodyId, bodyB: b3BodyId, frameA: b3Transform,
                 frameB: b3Transform) -> Bool {
        func same<J: SimulatedJoint>(_ own: J) -> Bool { own == joint as? J }
        func same(_ a: b3Transform, _ b: b3Transform) -> Bool { SIMD3(a.p) == SIMD3(b.p) && Quaternion(a.q) == Quaternion(b.q) }
        return BodyKey(bodyA) == BodyKey(self.bodyA) && BodyKey(bodyB) == BodyKey(self.bodyB) && same(self.joint)
            && same(frameA, self.frameA) && same(frameB, self.frameB) && ids.allSatisfy { b3Joint_IsValid($0) }
    }

    func remove() {
        for id in ids where b3Joint_IsValid(id) { b3DestroyJoint(id, true) }
        ids = []
        state.isActive = false
    }

    /// The pin's frame with its own axis, `from`, along another of the pin's. Box3D's joints turn about their frames'
    /// z axes, and slide along their x axes.
    private static func turned(_ frame: b3Transform, _ from: Int, to axis: Int) -> b3Transform {
        var start = SIMD3<Float>.zero, end = SIMD3<Float>.zero
        start[from] = 1
        end[axis] = 1
        let turn = axis == from ? Quaternion.identity : Quaternion(turning: start, to: end)
        return b3Transform(p: frame.p, q: b3Quat((Quaternion(frame.q) * turn).normalized))
    }

    private func set(_ base: inout b3JointDef, _ from: Int = 2, to axis: Int = 2) {
        base.bodyIdA = bodyA
        base.bodyIdB = bodyB
        base.localFrameA = Self.turned(frameA, from, to: axis)
        base.localFrameB = Self.turned(frameB, from, to: axis)
        base.collideConnected = joint.checksForInternalCollisions
    }

    private func make(_ motion: JointMotion, in world: b3WorldId) {
        let fixedLines = motion.linear.filter { $0 == .fixed }.count
        let fixedTurns = motion.angular.filter { $0 == .fixed }.count
        if let distance = motion.distance {
            var def = b3DefaultDistanceJointDef()
            set(&def.base)
            // Without its spring a Box3D distance joint is a rod; with one that has no stiffness, its limits hold.
            def.enableSpring = true
            def.hertz = 0
            // Asks Physics3D to follow the line between the pins as it turns in a step, for pins close together.
            def.dampingRatio = -1
            def.enableLimit = true
            def.minLength = max(distance.lowerBound, 0)
            def.maxLength = max(distance.upperBound, def.minLength)
            def.length = max(def.maxLength, 0.01)
            ids = [b3CreateDistanceJoint(world, def)]
            keepsLimits = def.minLength > 0
        } else if fixedLines == 3, fixedTurns == 3 {
            var def = b3DefaultWeldJointDef()
            set(&def.base)
            // Where a fixed joint holds makes no difference to what it does, but its solver does best without a lever:
            // a body held to one that doesn't move is held by its centre.
            let aMoves = b3Body_GetType(bodyA) == b3_dynamicBody, bMoves = b3Body_GetType(bodyB) == b3_dynamicBody
            if aMoves != bMoves {
                let center = bMoves ? SIMD3(b3Body_GetLocalCenter(bodyB)) - SIMD3(frameB.p)
                    : SIMD3(b3Body_GetLocalCenter(bodyA)) - SIMD3(frameA.p)
                let pinned = (bMoves ? Quaternion(frameB.q) : Quaternion(frameA.q)).inverse.act(center)
                def.base.localFrameA.p = b3Vec3(SIMD3(frameA.p) + Quaternion(frameA.q).act(pinned))
                def.base.localFrameB.p = b3Vec3(SIMD3(frameB.p) + Quaternion(frameB.q).act(pinned))
            }
            ids = [b3CreateWeldJoint(world, def)]
        } else if fixedLines == 3, fixedTurns == 2 {
            let axis = motion.angular.firstIndex { $0 != .fixed }!
            var def = b3DefaultRevoluteJointDef()
            set(&def.base, to: axis)
            if case .range(let range) = motion.angular[axis] {
                let most = 0.99 * Float.pi
                def.enableLimit = true
                def.lowerAngle = max(min(range.lowerBound, most), -most)
                def.upperAngle = max(min(range.upperBound, most), -most)
            }
            ids = [b3CreateRevoluteJoint(world, def)]
        } else if fixedLines == 2, fixedTurns == 3 {
            let axis = motion.linear.firstIndex { $0 != .fixed }!
            var def = b3DefaultPrismaticJointDef()
            set(&def.base, 0, to: axis)
            if case .range(let range) = motion.linear[axis] {
                def.enableLimit = true
                def.lowerTranslation = range.lowerBound
                def.upperTranslation = range.upperBound
            }
            ids = [b3CreatePrismaticJoint(world, def)]
        } else if fixedLines == 3, fixedTurns == 0 {
            var def = b3DefaultSphericalJointDef()
            set(&def.base, to: 0)
            // A cone as wide both ways is Box3D's own.
            if motion.angular[0] == .unlimited, motion.angular[1] == motion.angular[2],
               case .range(let range) = motion.angular[1], range.lowerBound == -range.upperBound {
                def.enableConeLimit = true
                def.coneAngle = min(range.upperBound, .pi)
            } else {
                keepsLimits = motion.angular.contains { $0 != .unlimited }
            }
            ids = [b3CreateSphericalJoint(world, def)]
        } else {
            makeLocks(motion, fixedTurns: fixedTurns, in: world)
        }
    }

    /// Any other mix: motion locks for what's fixed, and the rest kept before each step.
    private func makeLocks(_ motion: JointMotion, fixedTurns: Int, in world: b3WorldId) {
        // The one free turn's axis is the lock's z; a third of a turn about (1, 1, 1) puts any axis there in order.
        let free = fixedTurns == 2 ? motion.angular.firstIndex { $0 != .fixed }! : 2
        var def = b3DefaultMotionLockJointDef()
        set(&def.base)
        let turn = free == 2 ? Quaternion.identity
            : Quaternion(angle: (free == 0 ? 2 : 4) * Float.pi / 3, around: SIMD3(1, 1, 1))
        for frame in [\b3JointDef.localFrameA, \.localFrameB] {
            def.base[keyPath: frame].q = b3Quat((Quaternion(def.base[keyPath: frame].q) * turn).normalized)
        }
        let axes = [[0, 1, 2], [1, 2, 0], [2, 0, 1]][(free + 1) % 3]
        def.lockLinearX = motion.linear[axes[0]] == .fixed
        def.lockLinearY = motion.linear[axes[1]] == .fixed
        def.lockLinearZ = motion.linear[axes[2]] == .fixed
        def.lockAngularXY = fixedTurns >= 2
        ids = [b3CreateMotionLockJoint(world, def)]
        if fixedTurns == 3 {
            var second = b3DefaultMotionLockJointDef()
            set(&second.base, to: 0)
            second.lockLinearX = false
            second.lockLinearY = false
            second.lockLinearZ = false
            second.lockAngularXY = true
            ids.append(b3CreateMotionLockJoint(world, second))
        }
        keepsLimits = fixedTurns == 1 || (motion.linear + motion.angular).contains { $0 != .fixed && $0 != .unlimited }
    }

    // MARK: Limits

    /// One way the bodies may not move: what a push of 1 along it does to each, and how fast they should go that way.
    private struct Row {
        var linear: SIMD3<Float>
        var turnA: SIMD3<Float>
        var turnB: SIMD3<Float>
        /// How much faster they should go along it.
        var change: Float
    }

    /// Pushes and turns the bodies so that the step keeps the limits Box3D's joints don't, solving them together with
    /// what the joint holds fixed, which a limit's push would otherwise fight.
    func keepLimits(step: Float, gravity: SIMD3<Float>) {
        let a = Side(bodyA, frameA, gravity: gravity, step: step), b = Side(bodyB, frameB, gravity: gravity, step: step)
        let motion = joint.motion
        let apart = b.place - a.place
        let armA = a.arm + apart
        if let distance = motion.distance {
            part(a, b, apart: apart, to: max(distance.lowerBound, 0), step: step)
            return
        }
        let drift = b.velocity(at: b.arm) - a.velocity(at: armA), spin = b.spin - a.spin
        let angles = Self.angles(of: a.orientation.inverse * b.orientation)
        var fixed: [Row] = []
        var limits: [(row: Row, low: Float, high: Float)] = []
        func add(_ limit: JointMotion.Limit, _ row: Row, value: Float, speed: Float) {
            var row = row
            // Fast enough to reach a limit in the step, or to ease back to one it's past.
            func toward(_ bound: Float, past: Bool) -> Float { (bound - value) / step * (past ? 0.2 : 1) - speed }
            switch limit {
            case .unlimited: break
            case .fixed:
                row.change = toward(0, past: true)
                fixed.append(row)
            case .range(let range):
                limits.append((row, toward(range.lowerBound, past: value < range.lowerBound),
                               toward(range.upperBound, past: value > range.upperBound)))
            }
        }
        for axis in 0..<3 {
            let n = a.axis(axis)
            add(motion.linear[axis], Row(linear: n, turnA: armA.cross(n), turnB: b.arm.cross(n), change: 0),
                value: apart.dot(n), speed: drift.dot(n))
            add(motion.angular[axis], Row(linear: .zero, turnA: n, turnB: n, change: 0),
                value: angles[axis], speed: spin.dot(n))
        }
        // Which limits push is found by trying: one broken by the others' pushes starts to, one pulling stops.
        var active: [Int: Float] = [:]
        for (index, limit) in limits.enumerated() {
            if limit.low > 0 { active[index] = 1 } else if limit.high < 0 { active[index] = -1 }
        }
        for _ in 0..<8 {
            guard !active.isEmpty else { return }
            let order = active.keys.sorted()
            let rows = fixed + order.map { index in
                var row = limits[index].row
                row.change = active[index]! > 0 ? limits[index].low : limits[index].high
                return row
            }
            let pushes = Self.solve(rows, a, b)
            var settled = true
            for (index, push) in zip(order, pushes.dropFirst(fixed.count)) where push * active[index]! < 0 {
                active[index] = nil
                settled = false
            }
            for (index, limit) in limits.enumerated() where active[index] == nil && settled {
                let change = zip(rows, pushes).reduce(Float(0)) { $0 + Self.response(limit.row, $1.0, a, b) * $1.1 }
                if change < limit.low - 1e-4 { active[index] = 1 } else if change > limit.high + 1e-4 { active[index] = -1 }
                if active[index] != nil { settled = false }
            }
            guard settled else { continue }
            var linear = SIMD3<Float>.zero, turnA = SIMD3<Float>.zero, turnB = SIMD3<Float>.zero
            for (row, push) in zip(rows, pushes) {
                linear += row.linear * push
                turnA += row.turnA * push
                turnB += row.turnB * push
            }
            a.push(-linear, turning: -turnA)
            b.push(linear, turning: turnB)
            return
        }
    }

    /// Moves apart the pins of a distance joint that are much nearer than they may be. Box3D's joint pushes along the
    /// line between them as it is when a step begins, and where they're close, that line turns so far in the step that
    /// its pushes grow without end; so it keeps the least distance only once they're nearly that far apart.
    private func part(_ a: Side, _ b: Side, apart: SIMD3<Float>, to least: Float, step: Float) {
        let length = apart.length, isNear = length < least * 0.9
        let most = max(joint.motion.distance?.upperBound ?? least, least)
        if isNear != isParting {
            isParting = isNear
            for id in ids { b3DistanceJoint_SetLengthRange(id, isNear ? 0 : least, most) }
        }
        guard isNear else { return }
        // From the same place, the way they're going, or up.
        let armA = a.arm + apart
        let drift = b.velocity(at: b.arm) - a.velocity(at: armA)
        let line = length > 1e-5 ? apart / length : drift.length > 1e-5 ? drift / drift.length : SIMD3(0, 1, 0)
        let row = Row(linear: line, turnA: armA.cross(line), turnB: b.arm.cross(line),
                      change: (least - length) / step * 0.2 - drift.dot(line))
        let give = Self.response(row, row, a, b)
        guard row.change > 0, give > 1e-9 else { return }
        let push = row.change / give
        a.push(-line * push, turning: -row.turnA * push)
        b.push(line * push, turning: row.turnB * push)
    }

    /// How much faster a push of 1 along one row makes the bodies go along another.
    private static func response(_ row: Row, _ pushed: Row, _ a: Side, _ b: Side) -> Float {
        (a.inverseMass + b.inverseMass) * row.linear.dot(pushed.linear) + row.turnA.dot(a.turned(pushed.turnA))
            + row.turnB.dot(b.turned(pushed.turnB))
    }

    /// The pushes that change the bodies' speeds along every row as asked, by elimination.
    private static func solve(_ rows: [Row], _ a: Side, _ b: Side) -> [Float] {
        let n = rows.count
        var m = rows.map { row in rows.map { response(row, $0, a, b) } + [row.change] }
        for i in 0..<n { m[i][i] = m[i][i] * 1.0001 + 1e-9 }
        for i in 0..<n {
            guard let pivot = (i..<n).max(by: { abs(m[$0][i]) < abs(m[$1][i]) }), abs(m[pivot][i]) > 1e-12 else { continue }
            m.swapAt(i, pivot)
            for j in 0..<n where j != i {
                let factor = m[j][i] / m[i][i]
                for k in i...n { m[j][k] -= factor * m[i][k] }
            }
        }
        return (0..<n).map { abs(m[$0][$0]) > 1e-12 ? m[$0][n] / m[$0][$0] : 0 }
    }

    /// A rotation as a twist about x, and a swing about y and z.
    static func angles(of q: Quaternion) -> SIMD3<Float> {
        let q = q.real < 0 ? Quaternion(real: -q.real, imag: -q.imag) : q
        let length = (q.real * q.real + q.imag.x * q.imag.x).squareRoot()
        guard length > 1e-6 else { return SIMD3(0, q.imag.y > 0 ? .pi : -.pi, 0) }
        let twist = Quaternion(real: q.real / length, imag: SIMD3(q.imag.x / length, 0, 0))
        let swing = q * twist.inverse
        let sine = swing.imag.length
        let scale = sine > 1e-6 ? 2 * atan2(sine, swing.real) / sine : 2
        return SIMD3(2 * atan2(twist.imag.x, twist.real), swing.imag.y * scale, swing.imag.z * scale)
    }

    /// One body's end of the joint, as it is before a step.
    private struct Side {
        let body: b3BodyId
        /// The pin, from the world's origin and from the body's centre.
        let place: SIMD3<Float>
        let arm: SIMD3<Float>
        let orientation: Quaternion
        /// What gravity adds to its velocity in the step.
        let fall: SIMD3<Float>
        let inverseMass: Float
        let inverseInertia: b3Matrix3

        init(_ body: b3BodyId, _ frame: b3Transform, gravity: SIMD3<Float>, step: Float) {
            self.body = body
            let turn = Quaternion(b3Body_GetRotation(body))
            place = SIMD3(b3Body_GetPosition(body)) + turn.act(SIMD3(frame.p))
            arm = place - SIMD3(b3Body_GetWorldCenter(body))
            orientation = (turn * Quaternion(frame.q)).normalized
            let isDynamic = b3Body_GetType(body) == b3_dynamicBody
            fall = isDynamic ? gravity * (b3Body_GetGravityScale(body) * step) : .zero
            let mass = b3Body_GetMass(body)
            inverseMass = isDynamic && mass > 0 ? 1 / mass : 0
            inverseInertia = isDynamic ? b3Body_GetWorldInverseRotationalInertia(body)
                : b3Matrix3(cx: b3Vec3(.zero), cy: b3Vec3(.zero), cz: b3Vec3(.zero))
        }

        func axis(_ index: Int) -> SIMD3<Float> {
            var axis = SIMD3<Float>.zero
            axis[index] = 1
            return orientation.act(axis)
        }

        var spin: SIMD3<Float> { SIMD3(b3Body_GetAngularVelocity(body)) }

        func velocity(at arm: SIMD3<Float>) -> SIMD3<Float> {
            SIMD3(b3Body_GetLinearVelocity(body)) + fall + spin.cross(arm)
        }

        func turned(_ v: SIMD3<Float>) -> SIMD3<Float> {
            SIMD3(inverseInertia.cx) * v.x + SIMD3(inverseInertia.cy) * v.y + SIMD3(inverseInertia.cz) * v.z
        }

        func push(_ impulse: SIMD3<Float>, turning: SIMD3<Float>) {
            guard inverseMass > 0 else { return }
            b3Body_ApplyLinearImpulseToCenter(body, b3Vec3(impulse), true)
            b3Body_ApplyAngularImpulse(body, b3Vec3(turning), true)
        }
    }
}

extension PhysicsSimulation {

    /// Brings the world's joints up to the scene's: made, remade where their bodies, pins or limits changed, and gone
    /// where they left their component.
    func synchronizeJoints() {
        guard let scene else { return }
        var seen = Set<ObjectIdentifier>()
        for holder in scene.performQuery(EntityQuery(where: .has(PhysicsJointsComponent.self))) where holder.isActive {
            guard var component = holder.components[PhysicsJointsComponent.self] else { continue }
            var changed = false
            for index in component.joints.indices {
                guard var joint = component.joints[index] as? any SimulatedJoint else { continue }
                let state: JointState
                if let known = joint.state, !seen.contains(ObjectIdentifier(known)) {
                    state = known
                } else {
                    state = JointState()
                    joint.state = state
                    component.joints[index] = joint
                    changed = true
                }
                let id = ObjectIdentifier(state)
                guard hold(joint, state: state) else { continue }
                seen.insert(id)
            }
            if changed { holder.components.set(component) }
        }
        for (id, record) in joints where !seen.contains(id) {
            record.remove()
            joints[id] = nil
        }
    }

    /// Holds a joint's bodies, if they're both here.
    private func hold(_ joint: any SimulatedJoint, state: JointState) -> Bool {
        guard let entityA = joint.pin0.entity, let entityB = joint.pin1.entity, entityA !== entityB,
              let a = records[ObjectIdentifier(entityA)], a.entity === entityA,
              let b = records[ObjectIdentifier(entityB)], b.entity === entityB else { return false }
        func frame(_ pin: GeometricPin, _ record: Record) -> b3Transform {
            b3Transform(p: b3Vec3((pin.position ?? pin.offsetPosition) * record.config.scale), q: b3Quat((pin.orientation ?? pin.offsetOrientation).normalized))
        }
        let id = ObjectIdentifier(state)
        let frameA = frame(joint.pin0, a), frameB = frame(joint.pin1, b)
        if let record = joints[id] {
            if record.matches(joint, bodyA: a.body, bodyB: b.body, frameA: frameA, frameB: frameB) { return true }
            record.remove()
            joints[id] = nil
        }
        guard let made = JointRecord(joint, state: state, in: world, bodyA: a.body, bodyB: b.body, frameA: frameA,
                                     frameB: frameB) else { return false }
        joints[id] = made
        state.isActive = true
        b3Body_SetAwake(a.body, true)
        b3Body_SetAwake(b.body, true)
        return true
    }
}

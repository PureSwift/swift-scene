import Foundation
import SceneCore
#if canImport(simd)
import simd
#endif
@testable import SceneReality
@testable import SceneRealityPhysics
import Testing

/// Force effects, joints, pins and simulation events. The expected numbers are what Apple's RealityKit (macOS 27)
/// gave for the same entities.
@MainActor
@Suite struct ForceAndJointTests {

    let view = ARView(frame: CGRect(x: 0, y: 0, width: 16, height: 16))
    let root = AnchorEntity(world: SIMD3<Float>(0, 0, 0))

    init() {
        root.name = "root"
        view.scene.addAnchor(root)
        setGravity(.zero)
    }

    func setGravity(_ gravity: SIMD3<Float>) {
        var simulation = PhysicsSimulationComponent()
        simulation.gravity = gravity
        root.components.set(simulation)
    }

    func step(_ count: Int = 1) {
        for _ in 0..<count { view.scene.update(deltaTime: 1.0 / 60) }
    }

    @discardableResult
    func body(_ name: String = "body", at position: SIMD3<Float> = .zero, mass: Float = 1,
              mode: PhysicsBodyMode = .dynamic, velocity: SIMD3<Float> = .zero, spin: SIMD3<Float> = .zero,
              shape: ShapeResource = .generateBox(size: SIMD3(repeating: 0.1))) -> ModelEntity {
        let entity = ModelEntity()
        entity.name = name
        entity.position = position
        entity.components.set(CollisionComponent(shapes: [shape]))
        var body = PhysicsBodyComponent(shapes: [shape], mass: mass, mode: mode)
        body.linearDamping = 0
        body.angularDamping = 0
        entity.components.set(body)
        entity.components.set(PhysicsMotionComponent(linearVelocity: velocity, angularVelocity: spin))
        root.addChild(entity)
        return entity
    }

    func velocity(_ entity: Entity) -> SIMD3<Float> { entity.components[PhysicsMotionComponent.self]!.linearVelocity }

    func near(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ tolerance: Float = 1e-3) -> Bool { (a - b).length < tolerance }

    // MARK: Force effects

    func pushed<E: ForceEffectProtocol>(by effect: E, at position: SIMD3<Float> = SIMD3(1, 0, 0), mass: Float = 2,
                                        velocity start: SIMD3<Float> = .zero, steps: Int = 1, scale: Double = 1,
                                        spatial: SpatialForceFalloff? = nil, timed: TimedForceFalloff? = nil,
                                        turn: Quaternion = .identity) -> SIMD3<Float> {
        let moved = body(at: position, mass: mass, velocity: start)
        let source = Entity()
        source.components.set(ForceEffectComponent(effect: ForceEffect(
            effect: effect, strengthScale: scale, spatialFalloff: spatial, timedFalloff: timed, orientation: turn)))
        root.addChild(source)
        step(steps)
        source.removeFromParent()
        moved.removeFromParent()
        return velocity(moved)
    }

    @Test func constantForcesPushByTheirModes() {
        var effect = ConstantForceEffect(strength: 60, direction: SIMD3(2, 0, 0))
        #expect(effect.forceMode == .force)
        #expect(near(pushed(by: effect, steps: 3), SIMD3(1.5, 0, 0)))
        #expect(near(pushed(by: effect, mass: 4, steps: 3), SIMD3(0.75, 0, 0)))
        effect.forceMode = .acceleration
        #expect(near(pushed(by: effect, mass: 4, steps: 3), SIMD3(3, 0, 0)))
        effect.forceMode = .impulse
        #expect(near(pushed(by: effect, mass: 4, steps: 1), SIMD3(15, 0, 0), 0.01))
        effect.forceMode = .velocity
        #expect(near(pushed(by: effect, mass: 4, steps: 1), SIMD3(60, 0, 0), 0.01))
        effect.forceMode = .acceleration
        #expect(near(pushed(by: effect, scale: 0.5), SIMD3(0.5, 0, 0)))
        #expect(near(pushed(by: effect, turn: Quaternion(angle: .pi / 2, around: SIMD3(0, 0, 1))), SIMD3(0, 1, 0)))
    }

    @Test func effectsAboutAMiddleFollowTheirFormulas() {
        for distance in [0.5, 1, 2, 3] as [Float] {
            let place = SIMD3<Float>(distance, 0, 0)
            #expect(near(pushed(by: ConstantRadialForceEffect(strength: 60), at: place), SIMD3(-0.5, 0, 0)))
            #expect(near(pushed(by: RadialForceEffect(strength: 60, restDistance: 1), at: place),
                         SIMD3(0.5 * (1 - distance), 0, 0)))
            #expect(near(pushed(by: VortexForceEffect(strength: 60, axis: SIMD3(0, 2, 0)), at: place),
                         SIMD3(0, 0, -0.5 * distance)))
        }
        let dragged = pushed(by: DragForceEffect(strength: 3), velocity: SIMD3(2, 0, 0), steps: 3)
        #expect(near(dragged, SIMD3(1.8537, 0, 0)), "\(dragged)")
    }

    @Test func falloffsWeakenForces() {
        var effect = ConstantForceEffect(strength: 60, direction: SIMD3(1, 0, 0))
        effect.forceMode = .acceleration
        for (rate, distance, expected) in [(0.5, 1, 0.7071), (1, 0.5, 0.75), (1, 1.9, 0.05), (2, 1, 0.25), (1, 2.1, 0)]
            as [(Double, Float, Float)] {
            let pushed = pushed(by: effect, at: SIMD3(distance, 0, 0),
                                spatial: SpatialForceFalloff(bounds: .sphere(radius: 2), rate: rate))
            #expect(near(pushed, SIMD3(expected, 0, 0)), "\(rate) \(distance) \(pushed)")
        }
        for (rate, expected) in [(0.5, 3.4220), (1, 2.5), (2, 1.5278)] as [(Double, Float)] {
            let pushed = pushed(by: effect, steps: 8, timed: TimedForceFalloff(duration: 0.1, rate: rate))
            #expect(near(pushed, SIMD3(expected, 0, 0)), "\(rate) \(pushed)")
        }
    }

    @Test func turbulenceMovesOnlyWhatMoves() {
        let effect = TurbulenceForceEffect(strength: 60, smoothness: 0.5, speed: 1)
        #expect(pushed(by: effect, steps: 3) == .zero)
        #expect(!near(pushed(by: effect, velocity: SIMD3(1, 0, 0), steps: 3), SIMD3(1, 0, 0), 0.05))
    }

    @Test("Turbulence pushes as RealityKit's was measured to, by place, smoothness, speed and time")
    func turbulenceIsMeasured() {
        func push(_ x: Float, smoothness: Double, speed: Double = 0, velocity: SIMD3<Float> = SIMD3(1, 0, 0), steps: Int = 1) -> SIMD3<Float> {
            let effect = TurbulenceForceEffect(strength: 1, smoothness: smoothness, speed: speed)
            return (pushed(by: effect, at: SIMD3(x, 0.2, 0.3), mass: 1, velocity: velocity, steps: steps) - velocity) * 60
        }
        #expect(near(push(0.1, smoothness: 0.5), SIMD3(-0.2369, -0.0994, -0.1549), 1e-3))
        #expect(near(push(1.21, smoothness: 0.5), SIMD3(0.9555, -0.8400, -1.0790), 1e-3))
        #expect(near(push(1.21, smoothness: 0.5, velocity: SIMD3(0, 2, 0)), SIMD3(1.9110, -1.6801, -2.1579), 1e-3))
        #expect(near(push(0.47, smoothness: 0), SIMD3(-0.1342, 0.0370, -0.3179), 1e-3))
        #expect(near(push(0.47, smoothness: 1), SIMD3(0.3002, -0.0034, -0.3131), 1e-3))
        #expect(near(push(0.1, smoothness: 0.5, speed: 10), SIMD3(-0.3566, -0.1706, -0.3687), 1e-3))
    }

    struct Probe: ForceEffectProtocol {
        final class Log { var seen: [(SIMD3<Float>, SIMD3<Float>, Float, Float, Quaternion, SIMD3<Float>)] = []; var times: [Double] = [] }
        let log = Log()
        var parameterTypes: PhysicsBodyParameterTypes { [.position, .velocity, .distance, .mass, .orientation, .inertiaTensor] }
        var forceMode: ForceMode { .force }
        func update(parameters: inout ForceEffectParameters) {
            #expect(parameters.angularVelocities == nil)
            for i in 0..<parameters.physicsBodyCount {
                log.seen.append((parameters.positions![i], parameters.velocities![i], parameters.distances![i],
                                 parameters.masses![i], parameters.orientations![i], parameters.inertiaTensors![i].columns.0))
                parameters.setTorque(SIMD3(0, 0, 1), index: i)
            }
            log.times.append(parameters.elapsedTime)
        }
    }

    @Test func customEffectsSeeBodiesInTheirOwnSpace() throws {
        let moved = body(at: SIMD3(1, 0, 0), mass: 2, velocity: SIMD3(0, 0, 1), shape: .generateSphere(radius: 0.1))
        let source = Entity()
        source.orientation = Quaternion(angle: .pi / 2, around: SIMD3(0, 0, 1))
        source.position = SIMD3(0, 0, 2)
        let probe = Probe()
        source.components.set(ForceEffectComponent(effect: ForceEffect(effect: probe, position: SIMD3(0, 0.5, 0))))
        root.addChild(source)
        step(2)
        let seen = try #require(probe.log.seen.first)
        #expect(near(seen.0, SIMD3(0, -1.5, -2)))
        #expect(near(seen.1, SIMD3(0, 0, 1)))
        #expect(abs(seen.2 - 2.5) < 1e-4 && seen.3 == 2)
        #expect(abs(seen.4.imag.z + 0.7071) < 1e-3)
        #expect(near(seen.5, SIMD3(0.008, 0, 0), 1e-5))
        #expect(abs(probe.log.times[1] - 2.0 / 60) < 1e-6)
        #expect(moved.components[PhysicsMotionComponent.self]!.angularVelocity.z > 1)
    }

    struct Silent: ForceEffectProtocol {
        var forceMode: ForceMode { .velocity }
    }

    @Test func registeredHandlersRunInPlaceOfUpdate() {
        Silent.register { event in
            for i in 0..<event.parameters.physicsBodyCount { event.parameters.setForce(SIMD3(0, 3, 0), index: i) }
        }
        #expect(near(pushed(by: Silent()), SIMD3(0, 3, 0)))
        Silent.register()
        #expect(pushed(by: Silent()) == .zero)
    }

    @Test func effectsStartPauseAndResume() {
        let moved = body(at: SIMD3(10, 0, 0))
        let source = Entity()
        source.components.set(ForceEffectComponent(effect: ForceEffect(
            effect: ConstantForceEffect(strength: 60, direction: SIMD3(1, 0, 0)),
            timedFalloff: TimedForceFalloff(duration: 0.5))))
        root.addChild(source)
        // What Apple's had after each six steps.
        for (state, expected) in [(nil, 5.3), (.pause, 5.3), (.resume, 9.4), (.start, 14.7), (nil, 18.8)]
            as [(ForceEffectComponent.SimulationState?, Float)] {
            if let state { source.components[ForceEffectComponent.self]!.simulationState = state }
            step(6)
            #expect(abs(velocity(moved).x - expected) < 0.01, "\(velocity(moved).x) vs \(expected)")
            #expect(source.components[ForceEffectComponent.self]!.simulationState == nil)
        }
    }

    @Test func effectsReachOnlyTheirMask() {
        let moved = body(at: SIMD3(1, 0, 0))
        moved.collision?.filter = CollisionFilter(group: CollisionGroup(rawValue: 4), mask: .all)
        let source = Entity()
        let push = ConstantForceEffect(strength: 60, direction: SIMD3(1, 0, 0))
        source.components.set(ForceEffectComponent(effect: ForceEffect(effect: push, mask: CollisionGroup(rawValue: 2))))
        root.addChild(source)
        step()
        #expect(velocity(moved) == .zero)
        source.components.set(ForceEffectComponent(effect: ForceEffect(effect: push, mask: CollisionGroup(rawValue: 6))))
        step()
        #expect(near(velocity(moved), SIMD3(1, 0, 0)))
    }

    // MARK: Joints

    /// A static entity's pin and a dynamic one's, at the same place, the dynamic one's centre at `at`.
    func jointed(at position: SIMD3<Float> = .zero, velocity: SIMD3<Float> = .zero, spin: SIMD3<Float> = .zero,
                 _ make: (GeometricPin, GeometricPin) -> any PhysicsJoint) throws -> ModelEntity {
        let held = body("held", mode: .static, shape: .generateSphere(radius: 0.05))
        let moved = body("moved", at: position, velocity: velocity, spin: spin)
        let joint = make(held.pins.set(named: "0"), moved.pins.set(named: "1", position: -position))
        #expect(!joint.isActive)
        #expect(try joint.addToSimulation() === root)
        return moved
    }

    @Test func fixedJointsHold() throws {
        setGravity(SIMD3(0, -9.81, 0))
        let moved = try jointed(at: SIMD3(0.5, 0, 0)) { PhysicsFixedJoint(pin0: $0, pin1: $1) }
        step(120)
        #expect(near(moved.position, SIMD3(0.5, 0, 0), 0.01), "\(moved.position)")
        let joint = try #require(root.components[PhysicsJointsComponent.self]?.joints.first)
        #expect(joint.isActive)
        root.components[PhysicsJointsComponent.self]!.joints = []
        step(30)
        #expect(!joint.isActive)
        #expect(moved.position.y < -1)
    }

    @Test func revoluteJointsTurnAboutX() throws {
        let moved = try jointed(spin: SIMD3(2, 0, 0)) { PhysicsRevoluteJoint(pin0: $0, pin1: $1) }
        step(30)
        #expect(abs(moved.orientation.angle - 1) < 0.02, "\(moved.orientation.angle)")
        #expect(near(moved.orientation.turnAxis, SIMD3(1, 0, 0), 0.01))
    }

    @Test func revoluteJointsStopAtTheirLimits() throws {
        setGravity(SIMD3(0, -9.81, 0))
        let held = try jointed(at: SIMD3(0, 0, 0.5)) { PhysicsRevoluteJoint(pin0: $0, pin1: $1, angularLimit: -.pi / 6 ... .pi / 4) }
        step(240)
        // It swings down, turning positively about x, as far as a quarter of a half turn.
        #expect(abs(held.orientation.angle - .pi / 4) < 0.03, "\(held.orientation.angle)")
        #expect(held.position.y < -0.3)
        #expect(abs(held.position.x) < 1e-3)
    }

    @Test func prismaticJointsSlideAlongX() throws {
        setGravity(SIMD3(1, -1, -1))
        let moved = try jointed { PhysicsPrismaticJoint(pin0: $0, pin1: $1) }
        step(60)
        #expect(near(moved.position, SIMD3(0.5083, 0, 0), 0.01), "\(moved.position)")
        setGravity(SIMD3(-1, 0, 0))
        root.components.remove(PhysicsJointsComponent.self)
        for child in Array(root.children) { child.removeFromParent() }
        let limited = try jointed { PhysicsPrismaticJoint(pin0: $0, pin1: $1, linearLimit: -0.2...0.3) }
        step(120)
        #expect(near(limited.position, SIMD3(-0.2, 0, 0), 0.01), "\(limited.position)")
        setGravity(SIMD3(1, 0, 0))
        step(120)
        #expect(near(limited.position, SIMD3(0.3, 0, 0), 0.01), "\(limited.position)")
    }

    @Test func sphericalJointsSwingWithinTheirCone() throws {
        setGravity(SIMD3(0, -9.81, 0))
        let free = try jointed(at: SIMD3(0.5, 0, 0)) { PhysicsSphericalJoint(pin0: $0, pin1: $1) }
        var lowest: Float = 0
        for _ in 0..<60 {
            step()
            lowest = min(lowest, free.position.y)
            #expect(abs(free.position.length - 0.5) < 0.02)
        }
        #expect(lowest < -0.45)
        free.removeFromParent()
        root.components.remove(PhysicsJointsComponent.self)
        // Swinging down turns about z, which may go 0.6; sideways, about y, 0.3.
        for (gravity, limit) in [(SIMD3<Float>(0, -9.81, 0), 0.6), (SIMD3(0, 0, -9.81), 0.3)] as [(SIMD3<Float>, Float)] {
            setGravity(gravity)
            let moved = try jointed(at: SIMD3(0.5, 0, 0)) { PhysicsSphericalJoint(pin0: $0, pin1: $1, angularLimitInYZ: (0.3, 0.6)) }
            step(240)
            #expect(abs(moved.orientation.angle - limit) < 0.05, "\(moved.orientation.angle) vs \(limit)")
            #expect(abs(moved.position.length - 0.5) < 0.02)
            moved.removeFromParent()
            root.components.remove(PhysicsJointsComponent.self)
        }
    }

    @Test("A distance joint whose pins begin together, or stay close, holds its body without flinging it")
    func closeDistanceJoints() throws {
        for range in [0.5...1, 0.3...0.3, 0.05...0.1, 0.01...0.02] as [ClosedRange<Float>] {
            for place in [0.5, 0.55] as [Float] {
                let still = body("still", mode: .static), held = body("held", at: SIMD3(place, 0, 0))
                setGravity(SIMD3(0, -9.81, 0))
                try PhysicsDistanceJoint(pin0: still.pins.set(named: "a", position: .zero),
                                         pin1: held.pins.set(named: "b", position: SIMD3(-0.5, 0, 0)),
                                         distanceLimit: range).addToSimulation()
                var fastest: Float = 0
                for _ in 0..<240 {
                    step()
                    fastest = max(fastest, velocity(held).length)
                }
                let apart = held.convert(position: SIMD3(-0.5, 0, 0), to: still).length
                #expect(fastest < 10, "\(range) \(place)")
                #expect(apart < range.upperBound + 0.02 && apart > range.lowerBound - 0.02, "\(range) \(place) \(apart)")
                held.removeFromParent()
                still.removeFromParent()
            }
        }
    }

    @Test func distanceJointsKeepTheirRange() throws {
        setGravity(SIMD3(0, -9.81, 0))
        let held = body("held", mode: .static, shape: .generateSphere(radius: 0.05))
        let moved = body("moved", at: SIMD3(0, -0.3, 0))
        try PhysicsDistanceJoint(pin0: held.pins.set(named: "0"), pin1: moved.pins.set(named: "1"),
                                 distanceLimit: 0.2...0.5).addToSimulation()
        step(120)
        #expect(near(moved.position, SIMD3(0, -0.5, 0), 0.02), "\(moved.position)")
        setGravity(SIMD3(0, 9.81, 0))
        step(120)
        #expect(near(moved.position, SIMD3(0, -0.2, 0), 0.02), "\(moved.position)")
    }

    @Test func customJointsLimitEachAxis() throws {
        setGravity(SIMD3(1, 1, 1))
        let moved = try jointed {
            PhysicsCustomJoint(pin0: $0, pin1: $1, linearMotionAlongX: .unlimited, linearMotionAlongY: .range(-0.1...0.2))
        }
        step(30)
        #expect(near(moved.position, SIMD3(0.1292, 0.1292, 0), 0.01), "\(moved.position)")
        step(30)
        #expect(near(moved.position, SIMD3(0.5083, 0.2, 0), 0.01), "\(moved.position)")
        #expect(moved.orientation.angle < 0.02)
    }

    @Test func customJointsFixOneTurnOfThree() throws {
        let moved = try jointed(spin: SIMD3(1, 1, 1)) {
            PhysicsCustomJoint(pin0: $0, pin1: $1, angularMotionAroundX: .unlimited, angularMotionAroundY: .range(-0.2...0.2))
        }
        step(120)
        let angles = JointRecord.angles(of: moved.orientation)
        #expect(angles.x > 1.5, "\(angles)")
        #expect(abs(angles.y) < 0.25 && abs(angles.z) < 0.05, "\(angles)")
        #expect(near(moved.position, .zero, 0.02))
    }

    @Test func jointsNeedTwoBodiesOfOneSimulation() {
        let a = body("a", mode: .static), b = body("b")
        let pinA = a.pins.set(named: "p"), pinB = b.pins.set(named: "p")
        let alone = Entity()
        let outside = ModelEntity()
        outside.components.set(PhysicsBodyComponent())
        func error(_ pin0: GeometricPin, _ pin1: GeometricPin) -> PhysicsJointError? {
            do { try PhysicsFixedJoint(pin0: pin0, pin1: pin1).addToSimulation(); return nil } catch { return error as? PhysicsJointError }
        }
        #expect(error(GeometricPin(named: "none"), pinB) == .referencedEntityIsNil)
        #expect(error(alone.pins.set(named: "p"), pinB) == .entityDoesNotHavePhysicsBodyComponent(entityName: ""))
        #expect(error(pinB, pinB) == .referencesTheSameEntityTwice(entityName: "b"))
        #expect(error(outside.pins.set(named: "p"), pinB)
            == .entitiesInDifferentPhysicsSimulations(simulationEntity0Name: nil, simulationEntity1Name: "root"))
        #expect(error(pinA, pinB) == nil)
    }

    @Test func jointedBodiesCollideOnlyWhenAsked() throws {
        for checks in [false, true] {
            let held = body("held", mode: .static, shape: .generateBox(size: SIMD3(repeating: 1)))
            let moved = body("moved", at: SIMD3(0.4, 0, 0), shape: .generateBox(size: SIMD3(repeating: 1)))
            try PhysicsPrismaticJoint(pin0: held.pins.set(named: "0"), pin1: moved.pins.set(named: "1"),
                                      checksForInternalCollisions: checks).addToSimulation()
            step(240)
            #expect((moved.position.x > 0.9) == checks, "\(moved.position)")
            held.removeFromParent()
            moved.removeFromParent()
            root.components.remove(PhysicsJointsComponent.self)
        }
    }

    // MARK: Pins

    @Test func pinsPlaceAndAlignEntities() throws {
        let entity = Entity()
        entity.position = SIMD3(1, 2, 3)
        entity.orientation = Quaternion(angle: .pi / 2, around: SIMD3(0, 0, 1))
        entity.scale = SIMD3(repeating: 2)
        let pin = entity.pins.set(named: "x", position: SIMD3(1, 0, 0), orientation: Quaternion(angle: .pi / 2, around: SIMD3(0, 1, 0)))
        #expect(near(try #require(pin.position(relativeTo: nil)), SIMD3(1, 4, 3)))
        #expect(near(try #require(pin.orientation(relativeTo: nil)).imag, SIMD3(-0.5, 0.5, 0.5)))
        #expect(GeometricPin(named: "z").position(relativeTo: nil) == nil)

        let target = Entity()
        target.position = SIMD3(5, 0, 0)
        let change = try #require(entity.align(pin, to: target.pins.set(named: "t", position: SIMD3(0, 1, 0))))
        #expect(near(change.translation, SIMD3(8, 2, -4)))
        #expect(near(entity.position, SIMD3(5, 1, -2)))
        #expect(near(entity.scale, SIMD3(repeating: 2)))
        #expect(near(entity.orientation.imag, SIMD3(0, -0.7071, 0)))

        let replaced = entity.pins.set(named: "x", position: SIMD3(3, 0, 0))
        #expect(entity.pins.count == 1 && replaced != pin && entity.pins["x"] == replaced)
        entity.pins.remove(named: "x")
        #expect(entity.pins.isEmpty)
    }

    @Test func pinsCanBePlacedInAnotherSpace() throws {
        let entity = body(at: SIMD3(1, 2, 3))
        entity.scale = SIMD3(repeating: 2)
        let pin = entity.pins.set(named: "w", position: SIMD3(1, 4, 3), relativeTo: nil)
        #expect(near(pin.offsetPosition, SIMD3(0, 1, 0)))
    }

    @Test func attachedEntitiesFollowPins() throws {
        let target = Entity()
        target.position = SIMD3(1, 2, 3)
        target.scale = SIMD3(repeating: 2)
        target.orientation = Quaternion(angle: .pi / 2, around: SIMD3(0, 0, 1))
        let parent = Entity()
        parent.position = SIMD3(100, 0, 0)
        let follower = Entity()
        follower.position = SIMD3(1, 0, 0)
        follower.scale = SIMD3(repeating: 3)
        let child = Entity()
        child.position = SIMD3(1, 0, 0)
        root.addChild(target)
        root.addChild(parent)
        parent.addChild(follower)
        follower.addChild(child)
        let pin = target.pins.set(named: "t", position: SIMD3(0, 1, 0))
        follower.attach(to: pin)
        #expect(near(follower.position(relativeTo: nil), SIMD3(101, 0, 0)))
        step()
        #expect(near(follower.position(relativeTo: nil), SIMD3(-1, 4, 3)))
        #expect(near(child.position(relativeTo: nil), SIMD3(-1, 10, 3)))
        #expect(near(follower.position(relativeTo: parent), SIMD3(-101, 4, 3)))
        #expect(follower.position == SIMD3(1, 0, 0))

        follower.attach(follower.pins.set(named: "s", position: SIMD3(0, 0, 1)), to: pin)
        target.position.x = 2
        step()
        #expect(near(follower.position(relativeTo: nil), SIMD3(0, 4, 1)))
        follower.setPosition(.zero, relativeTo: nil)
        #expect(near(follower.position(relativeTo: nil), .zero))

        follower.components.remove(AttachedTransformComponent.self)
        follower.position = SIMD3(1, 0, 0)
        step()
        #expect(near(follower.position(relativeTo: nil), SIMD3(101, 0, 0)))
    }

    // MARK: Events

    @Test func simulationEventsComeRoundEachStep() {
        let moved = body(velocity: SIMD3(1, 0, 0))
        step()
        moved.position = .zero
        moved.physicsMotion?.linearVelocity = SIMD3(1, 0, 0)
        var log: [String] = []
        let will = view.scene.subscribe(to: PhysicsSimulationEvents.WillSimulate.self, on: root) { event in
            log.append("will \(event.simulationEntity.name) \((moved.position.x * 60).rounded())")
            moved.physicsMotion?.linearVelocity = SIMD3(2, 0, 0)
        }
        let did = view.scene.subscribe(to: PhysicsSimulationEvents.DidSimulate.self) { event in
            #expect(abs(event.deltaTime - 1.0 / 60) < 1e-6)
            log.append("did \((moved.position.x * 60).rounded())")
        }
        view.scene.update(deltaTime: 2.0 / 60)
        #expect(log == ["will root 0.0", "did 2.0", "will root 2.0", "did 4.0"])
        will.cancel()
        did.cancel()
    }

    @Test func fullContactInformationGivesEachPoint() throws {
        setGravity(SIMD3(0, -9.81, 0))
        let cube = ShapeResource.generateBox(size: SIMD3(repeating: 1))
        body("floor", mode: .static, shape: cube)
        let plain = body("plain", at: SIMD3(0.2, 1.02, 0), shape: cube)
        var contacts: [CollisionEvents.Began] = []
        let subscription = view.scene.subscribe(to: CollisionEvents.Began.self) { contacts.append($0) }
        step(20)
        // Told of once from each side, the one that moves first.
        #expect(contacts.count == 2 && contacts[0].entityA === plain && contacts[1].entityB === plain)
        #expect(contacts.allSatisfy { $0.contacts.isEmpty && near($0.impulseDirection, SIMD3(0, 1, 0)) })
        contacts = []
        body("floor2", at: SIMD3(10, 0, 0), mode: .static, shape: cube)
        let box = body("box", at: SIMD3(10.2, 1.02, 0), shape: cube)
        box.collision?.collisionOptions = .fullContactInformation
        step(20)
        #expect(contacts.count == 2)
        for (began, up) in zip(contacts, [Float(1), -1]) {
            #expect(began.contacts.count == 4 && (began.entityA === box) == (up == 1))
            #expect(near(began.impulseDirection, SIMD3(0, 1, 0)))
            #expect(began.contacts.allSatisfy { near($0.normal, SIMD3(0, up, 0)) && abs($0.point.y - 0.5) < 0.03 })
            #expect(began.contacts.allSatisfy { abs(abs($0.point.z) - 0.5) < 0.05 })
            #expect(abs(began.contacts.map(\.impulse).reduce(0, +) - began.impulse) < 1e-3)
        }
        subscription.cancel()
    }
}

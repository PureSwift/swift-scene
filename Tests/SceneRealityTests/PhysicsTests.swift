#if canImport(SceneRealityPhysics)
#if canImport(CoreMedia)
import CoreMedia
#endif
import Foundation
import Testing
@testable import SceneReality
import SceneRealityPhysics
import SceneCore

@Suite("Physics")
@MainActor
struct PhysicsTests {

    /// A view whose scene has an anchor at the origin.
    private func stage() -> (ARView, AnchorEntity) {
        let view = ARView(frame: CGRect(x: 0, y: 0, width: 16, height: 16), backend: HeadlessRenderBackend())
        let anchor = AnchorEntity(world: SIMD3<Float>.zero)
        view.scene.addAnchor(anchor)
        view.update(atTime: 0)
        return (view, anchor)
    }

    /// A static floor, its top at y = 0, that nothing bounces on.
    private func floor() -> ModelEntity {
        let floor = ModelEntity(mesh: .generateBox(size: [10, 1, 10]))
        floor.position = [0, -0.5, 0]
        floor.collision = CollisionComponent(shapes: [.generateBox(size: [10, 1, 10])], isStatic: true)
        floor.physicsBody = PhysicsBodyComponent(massProperties: .default,
                                                 material: .generate(friction: 0.8, restitution: 0), mode: .static)
        return floor
    }

    /// Steps a view at 60 frames a second, from its last time.
    private func run(_ view: ARView, seconds: Double, from start: Double = 0) {
        let frames = Int(seconds * 60)
        for frame in 1...frames { view.update(atTime: start + Double(frame) / 60) }
    }

    /// A floor and a flat box on it, at rest, of two materials.
    private func slab(_ floorMaterial: PhysicsMaterialResource, _ material: PhysicsMaterialResource) -> (ARView, ModelEntity) {
        let (view, anchor) = stage(), floor = floor(), box = ModelEntity(mesh: .generateBox(size: [1, 0.2, 1]))
        floor.physicsBody?.material = floorMaterial
        box.position.y = 0.1
        box.generateCollisionShapes(recursive: false)
        box.physicsBody = PhysicsBodyComponent(shapes: box.collision!.shapes, mass: 1, material: material, mode: .dynamic)
        box.physicsBody?.linearDamping = 0
        anchor.addChild(floor)
        anchor.addChild(box)
        run(view, seconds: 0.5)
        return (view, box)
    }

    @Test("Sliding bodies slow by their materials' dynamic frictions multiplied, as RealityKit's were measured to",
          arguments: [(0.8, 0.2, 0.16), (0.5, 0.5, 0.25), (1, 0.5, 0.5), (0, 1, 0), (2, 0.2, 0.4)] as [(Float, Float, Float)])
    func slides(floor: Float, box: Float, expected: Float) throws {
        for held: Float in [0, 1] {
            let (view, body) = slab(.generate(staticFriction: floor + held, dynamicFriction: floor, restitution: 0),
                                    .generate(staticFriction: box + held, dynamicFriction: box, restitution: 0))
            body.physicsMotion = PhysicsMotionComponent(linearVelocity: [4, 0, 0])
            run(view, seconds: 2.0 / 60, from: 0.5)
            let start = try #require(body.physicsMotion).linearVelocity.x
            run(view, seconds: 0.2, from: 0.5 + 2.0 / 60)
            let lost = (start - body.physicsMotion!.linearVelocity.x) * 5 / 9.81
            #expect(abs(lost - expected) < 0.01, "\(lost)")
        }
    }

    @Test("What lands at two metres a second or faster bounces by the materials' average, and what's slower doesn't",
          arguments: [(1.5, 0), (1.95, 0), (2.05, 0.6), (3, 0.6)] as [(Float, Float)])
    func bounces(speed: Float, expected: Float) throws {
        let (view, anchor) = stage(), floor = floor(), ball = ModelEntity(mesh: .generateSphere(radius: 0.1))
        floor.physicsBody?.material = .generate(friction: 0, restitution: 0.4)
        ball.position.y = 0.3
        ball.collision = CollisionComponent(shapes: [.generateSphere(radius: 0.1)])
        ball.physicsBody = PhysicsBodyComponent(shapes: ball.collision!.shapes, mass: 1,
                                                material: .generate(friction: 0, restitution: 0.8), mode: .dynamic)
        ball.physicsBody?.linearDamping = 0
        ball.physicsBody?.isAffectedByGravity = false
        ball.physicsMotion = PhysicsMotionComponent(linearVelocity: [0, -speed, 0])
        anchor.addChild(floor)
        anchor.addChild(ball)
        run(view, seconds: 0.5)
        let left = try #require(ball.physicsMotion).linearVelocity.y / speed
        #expect(abs(left - expected) < 0.01, "\(left)")
    }

    @Test("A ball set sliding comes to roll, and rolls on straight and steadily, as RealityKit's was measured to")
    func rolls() throws {
        let (view, anchor) = stage(), ball = ModelEntity(mesh: .generateSphere(radius: 0.25))
        ball.position = [-4, 0.25, 0]
        ball.collision = CollisionComponent(shapes: [.generateSphere(radius: 0.25)])
        ball.physicsBody = PhysicsBodyComponent(shapes: ball.collision!.shapes, mass: 1,
                                                material: .generate(friction: 0.8, restitution: 0), mode: .dynamic)
        ball.physicsBody?.linearDamping = 0
        ball.physicsBody?.angularDamping = 0
        anchor.addChild(floor())
        anchor.addChild(ball)
        run(view, seconds: 0.3)
        ball.physicsMotion = PhysicsMotionComponent(linearVelocity: [3, 0, 0])
        for start in [0.3, 1.3] {
            run(view, seconds: 1, from: start)
            let motion = try #require(ball.physicsMotion)
            #expect(abs(motion.linearVelocity.x - 2.143) < 0.01 && abs(motion.angularVelocity.z + 8.571) < 0.05, "\(motion)")
            #expect(abs(ball.position.z) < 0.001 && abs(motion.linearVelocity.z) < 0.001)
        }
    }

    @Test("A free body keeps its spin, up to a hundred radians a second, and its speed")
    func spins() throws {
        for (spin, kept) in [([3, 0.1, 0.1], [3, 0.1, 0.1]), ([0, 90, 0], [0, 90, 0]), ([0, 300, 0], [0, 100, 0])]
            as [(SIMD3<Float>, SIMD3<Float>)] {
            let (view, anchor) = stage(), box = ModelEntity(mesh: .generateBox(size: [1, 0.2, 0.5]))
            box.collision = CollisionComponent(shapes: [.generateBox(size: [1, 0.2, 0.5])])
            box.physicsBody = PhysicsBodyComponent(shapes: box.collision!.shapes, mass: 1, mode: .dynamic)
            box.physicsBody?.isAffectedByGravity = false
            box.physicsBody?.linearDamping = 0
            box.physicsBody?.angularDamping = 0
            box.physicsMotion = PhysicsMotionComponent(linearVelocity: [600, 0, 0], angularVelocity: spin)
            anchor.addChild(box)
            run(view, seconds: 2)
            let motion = try #require(box.physicsMotion)
            #expect((motion.angularVelocity - kept).length < 0.01 && abs(motion.linearVelocity.x - 600) < 0.01, "\(motion)")
        }
    }

    @Test("A touch is told of from each side, with all the push of its step, up on the one that moves")
    func touchesFromEachSide() throws {
        let (view, anchor) = stage(), floor = floor(), ball = ModelEntity(mesh: .generateSphere(radius: 0.1))
        ball.position.y = 1
        ball.collision = CollisionComponent(shapes: [.generateSphere(radius: 0.1)])
        ball.physicsBody = PhysicsBodyComponent(shapes: ball.collision!.shapes, mass: 2,
                                                material: .generate(friction: 0.8, restitution: 0), mode: .dynamic)
        anchor.addChild(floor)
        anchor.addChild(ball)
        var began: [String: CollisionEvents.Began] = [:], resting: [CollisionEvents.Updated] = []
        let subscriptions = [
            view.scene.subscribe(to: CollisionEvents.Began.self, on: ball) { began["ball"] = $0 },
            view.scene.subscribe(to: CollisionEvents.Began.self, on: floor) { began["floor"] = $0 },
            view.scene.subscribe(to: CollisionEvents.Updated.self, on: ball) { resting.append($0) },
        ]
        run(view, seconds: 0.8)
        let first = try #require(began["ball"]), second = try #require(began["floor"])
        #expect(first.entityA === ball && first.entityB === floor && second.entityA === floor && second.entityB === ball)
        for event in [first, second] {
            // Twice the mass at about 4.3 metres a second.
            #expect(event.impulseDirection.y > 0.999 && abs(event.impulse - 8.6) < 0.3, "\(event.impulse)")
        }
        // Resting, what holds its weight up for a sixtieth of a second.
        #expect(abs(try #require(resting.last).impulse - 2 * 9.81 / 60) < 0.001)
        _ = subscriptions
    }

    /// An entity that simulates what's below it apart from the rest.
    private func simulation(gravity: SIMD3<Float>) -> Entity {
        let entity = Entity()
        var settings = PhysicsSimulationComponent()
        settings.gravity = gravity
        entity.components.set(settings)
        return entity
    }

    private func floating(at position: SIMD3<Float>, radius: Float = 0.1) -> ModelEntity {
        let ball = ModelEntity(mesh: .generateSphere(radius: radius))
        ball.position = position
        ball.collision = CollisionComponent(shapes: [.generateSphere(radius: radius)])
        ball.physicsBody = PhysicsBodyComponent(shapes: ball.collision!.shapes, mass: 1,
                                                material: .generate(friction: 0.8, restitution: 0), mode: .dynamic)
        ball.physicsBody?.linearDamping = 0
        ball.physicsMotion = PhysicsMotionComponent()
        return ball
    }

    @Test("What's below a simulation entity is simulated by its settings, apart from everything else")
    func separateSimulations() {
        let (view, anchor) = stage()
        let right = simulation(gravity: [1, 0, 0]), nested = simulation(gravity: [0, 0, 1])
        anchor.addChild(right)
        right.addChild(nested)
        // Where they'd push each other, if they knew of each other.
        let falling = floating(at: .zero), one = floating(at: [0.05, 0, 0]), two = floating(at: [0, 0, 0.05])
        anchor.addChild(falling)
        right.addChild(one)
        nested.addChild(two)
        run(view, seconds: 0.5)
        #expect(abs(falling.position.y + 1.226) < 0.05 && falling.position.x == 0 && falling.position.z == 0)
        #expect(abs(one.position.x - 0.175) < 0.005 && one.position.y == 0 && one.position.z == 0)
        #expect(abs(two.position.z - 0.175) < 0.005 && two.position.x == 0 && two.position.y == 0)
        // Moved from one to another, it goes on as fast as it went; and so when its simulation's no more.
        right.addChild(two)
        run(view, seconds: 0.5, from: 0.5)
        #expect(abs(two.physicsMotion!.linearVelocity.x - 0.5) < 0.01 && abs(two.physicsMotion!.linearVelocity.z - 0.5) < 0.01)
        right.components.remove(PhysicsSimulationComponent.self)
        run(view, seconds: 0.5, from: 1)
        #expect(abs(two.physicsMotion!.linearVelocity.y + 4.905) < 0.05 && abs(two.physicsMotion!.linearVelocity.x - 0.5) < 0.01)
    }

    @Test("A simulation is in its entity's space, however that's moved, turned and scaled")
    func simulationSpaces() throws {
        let (view, anchor) = stage(), space = simulation(gravity: [0, -9.81, 0]), floor = floor()
        space.position = [10, 0, 0]
        space.scale = SIMD3(repeating: 2)
        // Its up is the world's left.
        space.orientation = Quaternion(angle: .pi / 2, around: SIMD3(0, 0, 1))
        let ball = floating(at: [0, 1, 0])
        anchor.addChild(space)
        space.addChild(floor)
        space.addChild(ball)
        var began: CollisionEvents.Began?
        let subscription = view.scene.subscribe(to: CollisionEvents.Began.self, on: ball) { began = $0 }
        run(view, seconds: 1)
        #expect((ball.position - SIMD3(0, 0.1, 0)).length < 0.002, "\(ball.position)")
        // Touches are told of in the world's space, and casts are there too.
        let touch = try #require(began)
        #expect((touch.position - SIMD3(10, 0, 0)).length < 0.1 && (touch.impulseDirection - SIMD3(-1, 0, 0)).length < 1e-3)
        let hits = view.scene.raycast(origin: .zero, direction: [1, 0, 0])
        #expect(hits.map(\.entity) == [ball, floor])
        #expect(abs(hits[0].distance - 9.6) < 0.005 && abs(hits[1].distance - 10) < 0.005 && hits[1].normal.x < -0.999)
        let sweep = view.scene.convexCast(convexShape: .generateSphere(radius: 0.5), fromPosition: .zero,
                                          fromOrientation: .identity, toPosition: [20, 0, 0], toOrientation: .identity)
        // Box3D stops a cast half a centimetre short, here twice that.
        #expect(sweep.first?.entity === ball && abs(sweep[0].distance - 9.1) < 0.02)
        // Pushed with no reference, it's along the simulation's axes, and with one, along that's.
        ball.applyLinearImpulse([0, 3, 0], relativeTo: nil)
        run(view, seconds: 1.0 / 60, from: 1)
        #expect(abs(ball.physicsMotion!.linearVelocity.y - 2.84) < 0.01)
        // It's carried along as the space moves.
        space.position = [0, 5, 0]
        space.orientation = .identity
        run(view, seconds: 1, from: 1 + 1.0 / 60)
        #expect((ball.position - SIMD3(0, 0.1, 0)).length < 0.002)
        #expect((ball.position(relativeTo: nil) - SIMD3(0, 5.2, 0)).length < 0.004)
        subscription.cancel()
    }

    @Test("Static friction holds a body until a push overcomes it, and then dynamic friction slows it")
    func holds() {
        let material = PhysicsMaterialResource.generate(staticFriction: 0.8, dynamicFriction: 0.2, restitution: 0)
        func push(_ force: Float) -> Float {
            let (view, box) = slab(material, material)
            for frame in 1...60 {
                box.addForce([force * 9.81, 0, 0], relativeTo: nil)
                view.update(atTime: 0.5 + Double(frame) / 60)
            }
            return box.position.x
        }
        // It holds up to 0.64 of its weight, and slides with 0.04.
        #expect(abs(push(0.3)) < 0.005 && abs(push(0.6)) < 0.005)
        let slid = push(0.7)
        #expect(abs(slid - 0.5 * 0.66 * 9.81) < 0.2, "\(slid)")
        // Less static friction than dynamic holds as the dynamic does.
        let (view, box) = slab(.generate(staticFriction: 0, dynamicFriction: 0.8, restitution: 0),
                               .generate(staticFriction: 0, dynamicFriction: 0.8, restitution: 0))
        for frame in 1...60 {
            box.addForce([5, 0, 0], relativeTo: nil)
            view.update(atTime: 0.5 + Double(frame) / 60)
        }
        #expect(abs(box.position.x) < 0.005)
    }

    #if canImport(CoreMedia)
    @Test("A simulation given a clock goes on as the clock does, whatever the scene's updates are")
    func clocks() throws {
        func fall(_ rate: Double?) throws -> Float {
            let (view, anchor) = stage(), ball = ModelEntity(mesh: .generateSphere(radius: 0.1))
            ball.generateCollisionShapes(recursive: false)
            ball.physicsBody = PhysicsBodyComponent()
            anchor.addChild(ball)
            var base: CMTimebase?
            CMTimebaseCreateWithSourceClock(allocator: nil, sourceClock: CMClockGetHostTimeClock(), timebaseOut: &base)
            let clock = try #require(base)
            var settings = PhysicsSimulationComponent()
            #expect(settings.clock === CMClockGetHostTimeClock() && settings == PhysicsSimulationComponent())
            if rate != nil {
                settings.clock = clock
                #expect(settings.clock === clock && settings != PhysicsSimulationComponent())
            }
            anchor.components.set(settings)
            for frame in 1...31 {
                CMTimebaseSetTime(clock, time: CMTime(seconds: Double(frame) / 60 * (rate ?? 0), preferredTimescale: 600_000))
                view.update(atTime: Double(frame) / 60)
            }
            return ball.position.y
        }
        let scene = try fall(nil), half = try fall(0.5)
        // One step, as there always is at first.
        let still = try fall(0)
        #expect(still < 0 && still > -0.003, "\(still)")
        #expect(abs(try fall(1) - scene) < 0.1 && scene < -1)
        #expect(abs(half * 4 - scene) < 0.2)
    }
    #endif

    @Test("Casts meet shapes where they've just been moved to, but a kinematic body where its last step left it")
    func castsAfterMoves() {
        for mode in [nil, PhysicsBodyMode.static, .kinematic, .dynamic] {
            let view = ARView(frame: CGRect(x: 0, y: 0, width: 100, height: 100), backend: HeadlessRenderBackend())
            let anchor = AnchorEntity(world: .zero), box = ModelEntity(mesh: .generateBox(size: 1))
            box.generateCollisionShapes(recursive: false)
            if let mode {
                var body = PhysicsBodyComponent()
                body.mode = mode
                body.isAffectedByGravity = false
                box.components.set(body)
            }
            anchor.addChild(box)
            view.scene.addAnchor(anchor)
            func isThere() -> Bool { !view.scene.raycast(origin: SIMD3(0, 0, 5), direction: SIMD3(0, 0, -1)).isEmpty }
            #expect(isThere())
            for _ in 0..<2 {
                box.position.x = 0.75
                // As Apple's framework has it.
                #expect(isThere() == (mode == .kinematic), "\(String(describing: mode))")
                view.scene.update(deltaTime: 1 / 60)
                #expect(!isThere())
                box.position = .zero
                #expect(isThere() == (mode != .kinematic), "\(String(describing: mode))")
                view.scene.update(deltaTime: 1 / 60)
                #expect(isThere())
            }
        }
    }

    @Test("Shapes and kinematic bodies get where they've been moved to however long an update is", arguments: [nil, PhysicsBodyMode.kinematic])
    func longUpdates(_ mode: PhysicsBodyMode?) {
        let view = ARView(frame: CGRect(x: 0, y: 0, width: 100, height: 100), backend: HeadlessRenderBackend())
        let anchor = AnchorEntity(world: .zero), box = ModelEntity(mesh: .generateBox(size: 1))
        box.generateCollisionShapes(recursive: false)
        if let mode {
            var body = PhysicsBodyComponent()
            body.mode = mode
            box.components.set(body)
        }
        anchor.addChild(box)
        view.scene.addAnchor(anchor)
        func isThere() -> Bool { !view.scene.raycast(origin: SIMD3(0, 0, 5), direction: SIMD3(0, 0, -1)).isEmpty }
        #expect(isThere())
        for duration in [1.0 / 60, 1, 30, 300] {
            box.position.x = 0.75
            view.scene.update(deltaTime: duration)
            #expect(!isThere(), "after \(duration) s")
            box.position = .zero
            view.scene.update(deltaTime: duration)
            #expect(isThere(), "after \(duration) s")
        }
    }

    @Test("Components, filters and resources start as RealityKit's do")
    func defaults() {
        #expect(CollisionGroup.default.rawValue == 1)
        #expect(CollisionGroup.all.rawValue == 0xFFFF_FFFF)
        #expect(CollisionFilter.default == CollisionFilter(group: .default, mask: .all))
        #expect(CollisionFilter.sensor == CollisionFilter(group: .all, mask: .all))

        let body = PhysicsBodyComponent()
        #expect(body.mode == .dynamic)
        #expect(body.massProperties.mass == 1)
        #expect(body.massProperties.inertia == SIMD3(repeating: 0.1))
        #expect(body.isAffectedByGravity)
        #expect(body.linearDamping == 0.02)
        #expect(body.angularDamping == 0.05)
        #expect(body.material.__restitution == 0.8)

        let collision = CollisionComponent(shapes: [.generateSphere(radius: 1)])
        #expect(collision.mode == .default)
        #expect(!collision.isStatic)
        #expect(collision.filter == .default)

        let controller = CharacterControllerComponent()
        #expect(controller.radius == 0.25)
        #expect(controller.height == 2)
        #expect(controller.upVector == SIMD3(0, 1, 0))
    }

    @Test("Shapes have RealityKit's bounds and mass properties")
    func shapes() {
        let box = ShapeResource.generateBox(size: [1, 2, 3])
        #expect(box.bounds.max == SIMD3(0.5, 1, 1.5))
        #expect(ShapeResource.generateCapsule(height: 2, radius: 0.5).bounds.max == SIMD3(0.5, 1, 0.5))
        let turned = box.offsetBy(rotation: Quaternion(angle: .pi / 2, around: [0, 1, 0]), translation: [1, 0, 0])
        #expect(abs(turned.bounds.max.x - 2.5) < 1e-5)
        #expect(abs(turned.bounds.min.z + 0.5) < 1e-5)

        let dense = PhysicsMassProperties(shape: box, density: 2)
        #expect(dense.mass == 12)
        #expect(dense.inertia == SIMD3(13, 10, 5))
        let ball = PhysicsMassProperties(shape: .generateSphere(radius: 1), mass: 3)
        #expect(abs(ball.inertia.x - 1.2) < 1e-5)
    }

    @Test("A dynamic body falls onto a static floor and rests there, telling of the collision")
    func fallAndRest() {
        let (view, anchor) = stage()
        anchor.addChild(floor())
        let box = ModelEntity(mesh: .generateBox(size: 1), collisionShape: .generateBox(size: [1, 1, 1]), mass: 1)
        // RealityKit's default material bounces; this one doesn't.
        box.physicsBody?.material = .generate(friction: 0.8, restitution: 0)
        box.position = [0, 2, 0]
        anchor.addChild(box)
        var began = 0, updated = 0, ended = 0
        var contact: SIMD3<Float>?
        let subscriptions = [
            view.scene.subscribe(to: CollisionEvents.Began.self, on: box) { event in
                began += 1
                contact = event.position
            },
            view.scene.subscribe(to: CollisionEvents.Updated.self, on: box) { _ in updated += 1 },
            view.scene.subscribe(to: CollisionEvents.Ended.self, on: box) { _ in ended += 1 },
        ]
        run(view, seconds: 3)
        #expect(abs(box.position.y - 0.5) < 0.05)
        #expect(began == 1)
        #expect(updated > 0)
        #expect(ended == 0)
        if let contact { #expect(abs(contact.y) < 0.1) }
        #expect((box.physicsMotion?.linearVelocity ?? .zero) == .zero)

        // Taking it out of the scene ends the touch.
        box.removeFromParent()
        view.update(atTime: 3 + 1.0 / 60)
        #expect(ended == 1)
        _ = subscriptions
    }

    @Test("A body that falls and comes to rest within slow updates takes its entity with it", arguments: [0.05, 0.5, 12.0])
    func restsInSlowUpdates(frame: Double) {
        let (view, anchor) = stage()
        anchor.addChild(floor())
        let box = ModelEntity(mesh: .generateBox(size: 1), collisionShape: .generateBox(size: [1, 1, 1]), mass: 1)
        box.physicsBody?.material = .generate(friction: 0.8, restitution: 0)
        box.physicsMotion = PhysicsMotionComponent()
        box.position = [0, 1, 0]
        anchor.addChild(box)
        for index in 1...30 { view.update(atTime: Double(index) * frame) }
        #expect(abs(box.position.y - 0.5) < 0.05, "\(box.position)")
        #expect(box.physicsMotion?.linearVelocity == .zero)
    }

    @Test("Steps are a sixtieth of a second, as many as RealityKit takes", arguments: [
        (0.005, [1, 0, 0, 0, 1, 0, 0, 1, 0]), (0.01, [1, 0, 1, 0, 1, 1, 0, 1]), (0.025, [1, 1, 2, 1, 2, 1]),
        (1.0 / 30, [1, 2, 2, 2]), (0.06, [1, 3, 4, 3, 4]), (12, [1, 4, 4]),
    ] as [(Double, [Int])])
    func steps(frame: Double, taken: [Int]) {
        let (view, anchor) = stage()
        let body = ModelEntity(mesh: .generateBox(size: 1), collisionShape: .generateBox(size: [1, 1, 1]), mass: 1)
        var count = 0
        let subscription = view.scene.subscribe(to: PhysicsSimulationEvents.WillSimulate.self) { event in
            #expect(abs(event.deltaTime - 1.0 / 60) < 1e-6)
            count += 1
        }
        view.scene.update(deltaTime: 1)
        #expect(count == 0, "nothing to simulate")
        anchor.components.set(PhysicsSimulationComponent())
        anchor.addChild(body)
        for steps in taken {
            count = 0
            view.scene.update(deltaTime: frame)
            #expect(count == steps)
        }
        subscription.cancel()
    }

    @Test("A force pushes for one step, however slow the frame, and waits for one when there's none")
    func forcesPerStep() {
        func speed(_ frames: [Double]) -> Float {
            let (view, anchor) = stage()
            let body = ModelEntity(mesh: .generateBox(size: 1), collisionShape: .generateBox(size: [1, 1, 1]), mass: 1)
            body.physicsBody?.isAffectedByGravity = false
            body.physicsBody?.linearDamping = 0
            body.physicsMotion = PhysicsMotionComponent()
            anchor.addChild(body)
            view.scene.update(deltaTime: 1.0 / 60)
            for frame in frames {
                body.addForce([60, 0, 0], relativeTo: nil)
                view.scene.update(deltaTime: frame)
            }
            return body.physicsMotion?.linearVelocity.x ?? -1
        }
        #expect(abs(speed([1.0 / 60]) - 1) < 1e-4)
        #expect(abs(speed([4.0 / 60]) - 1) < 1e-4)
        #expect(abs(speed([1.0 / 120]) - 0) < 1e-4)
        #expect(abs(speed([1.0 / 120, 1.0 / 120]) - 2) < 1e-4)
    }

    @Test("An impulse moves a body by its mass, and its motion component follows it")
    func impulse() {
        let (view, anchor) = stage()
        let ball = ModelEntity(mesh: .generateSphere(radius: 0.5), collisionShape: .generateSphere(radius: 0.5),
                               mass: 2)
        ball.physicsBody?.isAffectedByGravity = false
        ball.physicsBody?.linearDamping = 0
        ball.physicsMotion = PhysicsMotionComponent()
        anchor.addChild(ball)
        view.update(atTime: 1.0 / 60)
        ball.applyLinearImpulse([4, 0, 0], relativeTo: nil)
        run(view, seconds: 1, from: 1.0 / 60)
        let velocity = ball.physicsMotion?.linearVelocity ?? .zero
        #expect(abs(velocity.x - 2) < 1e-3)
        #expect(abs(ball.position.x - 2) < 0.05)
        #expect(abs(ball.position.y) < 1e-4)
    }

    @Test("Setting a motion component's velocity moves the body")
    func motion() {
        let (view, anchor) = stage()
        let ball = ModelEntity(mesh: .generateSphere(radius: 0.5), collisionShape: .generateSphere(radius: 0.5),
                               mass: 1)
        ball.physicsBody?.isAffectedByGravity = false
        ball.physicsBody?.linearDamping = 0
        anchor.addChild(ball)
        ball.physicsMotion = PhysicsMotionComponent(linearVelocity: [0, 0, -3])
        run(view, seconds: 1)
        #expect(abs(ball.position.z + 3) < 0.05)
    }

    @Test("Locked translation holds a body on its axes: it neither falls nor drifts along them, and holds where it's put")
    func translationLocks() {
        let (view, anchor) = stage()
        // Locked in height: thrown sideways under gravity, it slides without falling.
        let floater = ModelEntity(mesh: .generateBox(size: 0.5), collisionShape: .generateBox(size: [0.5, 0.5, 0.5]), mass: 1)
        floater.position = [0, 2, 0]
        floater.physicsBody?.linearDamping = 0
        floater.physicsBody?.isTranslationLocked = (false, true, false)
        floater.physicsMotion = PhysicsMotionComponent(linearVelocity: [1, 0, 2])
        // Locked across: thrown sideways, it falls straight down.
        let plumb = ModelEntity(mesh: .generateBox(size: 0.5), collisionShape: .generateBox(size: [0.5, 0.5, 0.5]), mass: 1)
        plumb.position = [5, 2, 5]
        plumb.physicsBody?.linearDamping = 0
        plumb.physicsBody?.isTranslationLocked = (true, false, true)
        plumb.physicsMotion = PhysicsMotionComponent(linearVelocity: [3, 0, -3])
        anchor.addChild(floater)
        anchor.addChild(plumb)
        run(view, seconds: 1)
        #expect(abs(floater.position.y - 2) < 0.01)
        #expect(abs(floater.position.x - 1) < 0.05 && abs(floater.position.z - 2) < 0.05)
        #expect(abs(plumb.position.x - 5) < 0.01 && abs(plumb.position.z - 5) < 0.01)
        #expect(plumb.position.y < -2)

        // Put higher, it's held at its new height.
        floater.position = [0, 4, 0]
        run(view, seconds: 0.5, from: 1)
        #expect(abs(floater.position.y - 4) < 0.01)
    }

    @Test("Rotation locked about two axes leaves a body turning about the third alone", arguments: [0, 1, 2])
    func rotationLocks(_ free: Int) {
        let (view, anchor) = stage()
        let box = ModelEntity(mesh: .generateBox(size: 0.5), collisionShape: .generateBox(size: [0.5, 0.5, 0.5]), mass: 1)
        box.physicsBody?.isAffectedByGravity = false
        box.physicsBody?.angularDamping = 0
        box.physicsBody?.isRotationLocked = (free != 0, free != 1, free != 2)
        box.physicsMotion = PhysicsMotionComponent(angularVelocity: [2, 3, 4])
        anchor.addChild(box)
        run(view, seconds: 1)
        var axis = SIMD3<Float>.zero
        axis[free] = 1
        var across = SIMD3<Float>.zero
        across[(free + 1) % 3] = 1
        // The free axis stays put; the others turn about it.
        #expect((box.orientation.act(axis) - axis).length < 0.01)
        #expect((box.orientation.act(across) - across).length > 0.5)
        #expect(abs(box.position.length) < 0.01)
    }

    @Test("Rotation locked about one axis holds a body's spin about it, and leaves it turning about the others",
          arguments: [0, 1, 2])
    func rotationLockedAboutOneAxis(_ locked: Int) {
        let (view, anchor) = stage()
        let box = ModelEntity(mesh: .generateBox(size: 0.5), collisionShape: .generateBox(size: [0.5, 0.5, 0.5]), mass: 1)
        box.physicsBody?.isAffectedByGravity = false
        box.physicsBody?.angularDamping = 0
        box.physicsBody?.isRotationLocked = (locked == 0, locked == 1, locked == 2)
        box.physicsMotion = PhysicsMotionComponent(angularVelocity: [2, 3, 4])
        anchor.addChild(box)
        var axis = SIMD3<Float>.zero
        axis[locked] = 1
        for second in 1...4 {
            run(view, seconds: 0.25, from: Double(second - 1) * 0.25)
            let spin = box.physicsMotion?.angularVelocity ?? .zero
            #expect(abs(spin[locked]) < 1e-3, "spin about the locked axis at \(second) quarter seconds")
            #expect((spin - axis * spin[locked]).length > 1, "spin about the others")
        }

        // A push off the middle that would turn it about the locked axis alone moves it without turning it.
        box.physicsMotion = PhysicsMotionComponent()
        let still = box.transform.rotation
        var offset = SIMD3<Float>.zero
        offset[(locked + 1) % 3] = 0.25
        var push = SIMD3<Float>.zero
        push[(locked + 2) % 3] = 1
        box.applyImpulse(push, at: box.position + offset, relativeTo: nil)
        run(view, seconds: 0.5, from: 1)
        #expect(abs((box.transform.rotation.vector * still.vector).sum()) > 0.9999)
        #expect((box.physicsMotion?.linearVelocity ?? .zero).length > 0.5)
    }

    @Test("A spinning box locked about y alone tumbles onto the floor and rests there without spinning about y")
    func lockedAboutYLands() {
        let (view, anchor) = stage()
        anchor.addChild(floor())
        let box = ModelEntity(mesh: .generateBox(size: 0.5), collisionShape: .generateBox(size: [0.5, 0.5, 0.5]), mass: 1)
        box.physicsBody?.material = .generate(friction: 0.8, restitution: 0)
        box.physicsBody?.isRotationLocked = (false, true, false)
        box.position = [0, 1, 0]
        box.orientation = Quaternion(angle: 0.6, around: SIMD3<Float>(1, 0, 1) / Float(2).squareRoot())
        box.physicsMotion = PhysicsMotionComponent(angularVelocity: [1, 3, -1])
        anchor.addChild(box)
        var fastest: Float = 0
        for second in 1...12 {
            run(view, seconds: 0.25, from: Double(second - 1) * 0.25)
            fastest = max(fastest, abs(box.physicsMotion?.angularVelocity.y ?? 0))
        }
        #expect(fastest < 1e-3)
        #expect(box.position.y > 0.2 && box.position.y < 0.5, "it rests on the floor")
        #expect((box.physicsMotion?.linearVelocity ?? .zero).length < 0.05)
    }

    @Test("More solver iterations hold a heavy box on a light one with less sinking")
    func solverIterations() {
        func sink(positionIterations: Int) -> Float {
            let (view, anchor) = stage()
            var settings = PhysicsSimulationComponent()
            settings.solverIterations = .init(positionIterations: positionIterations, velocityIterations: 1)
            anchor.components.set(settings)
            anchor.addChild(floor())
            func box(_ y: Float, mass: Float) -> ModelEntity {
                let box = ModelEntity(mesh: .generateBox(size: 1), collisionShape: .generateBox(size: [1, 1, 1]),
                                      mass: mass)
                box.physicsBody?.material = .generate(friction: 0.8, restitution: 0)
                box.position = [0, y, 0]
                anchor.addChild(box)
                return box
            }
            _ = box(0.5, mass: 1)
            let heavy = box(1.5, mass: 100)
            run(view, seconds: 1)
            // Resting, the heavy box's middle is 1.5 m up; what's missing is how far the two sink into each other.
            return 1.5 - heavy.position.y
        }
        // One iteration, one sub-step, lets it through; RealityKit's default six, Box3D's four sub-steps, sink it under
        // four centimetres, and twenty-four, sixteen sub-steps, a little less.
        let few = sink(positionIterations: 1)
        let usual = sink(positionIterations: 6)
        let many = sink(positionIterations: 24)
        #expect(usual < few * 0.5, "\(usual) m sunk with 6 iterations, \(few) m with 1")
        #expect(many < usual && usual < 0.04, "\(many) m sunk with 24 iterations, \(usual) m with 6")
    }

    @Test("A trigger tells of what passes through without stopping it")
    func trigger() {
        let (view, anchor) = stage()
        let zone = Entity()
        zone.components.set(CollisionComponent(shapes: [.generateBox(size: [4, 1, 4])], mode: .trigger))
        zone.components.set(PhysicsBodyComponent(massProperties: .default, material: nil, mode: .static))
        anchor.addChild(zone)
        let ball = ModelEntity(mesh: .generateSphere(radius: 0.25), collisionShape: .generateSphere(radius: 0.25),
                               mass: 1)
        ball.position = [0, 2, 0]
        anchor.addChild(ball)
        var events: [String] = []
        let subscriptions = [
            view.scene.subscribe(to: CollisionEvents.Began.self, on: zone) { _ in events.append("began") },
            view.scene.subscribe(to: CollisionEvents.Ended.self, on: zone) { _ in events.append("ended") },
        ]
        #expect(view.scene.raycast(origin: [0, 5, 0], direction: [0, -1, 0]).map(\.entity) == [ball, zone])
        run(view, seconds: 1.5)
        #expect(events == ["began", "ended"])
        #expect(ball.position.y < -1)
        _ = subscriptions
    }

    @Test("The simulation's collision options tell of a kinematic body passing static and kinematic ones")
    func kinematicTouches() {
        func touches(_ options: PhysicsSimulationComponent.CollisionOptions) -> [String] {
            let (view, anchor) = stage()
            var settings = PhysicsSimulationComponent()
            settings.collisionOptions = options
            anchor.components.set(settings)
            let wall = ModelEntity(mesh: .generateBox(size: 1))
            wall.name = "wall"
            wall.collision = CollisionComponent(shapes: [.generateBox(size: [1, 1, 1])], isStatic: true)
            wall.physicsBody = PhysicsBodyComponent(massProperties: .default, material: nil, mode: .static)
            anchor.addChild(wall)
            // A collision shape without a body is kinematic.
            let post = ModelEntity(mesh: .generateBox(size: 1))
            post.name = "post"
            post.collision = CollisionComponent(shapes: [.generateBox(size: [1, 1, 1])])
            post.position = [3, 0, 0]
            anchor.addChild(post)
            let mover = ModelEntity(mesh: .generateSphere(radius: 0.25))
            mover.collision = CollisionComponent(shapes: [.generateSphere(radius: 0.25)])
            mover.physicsBody = PhysicsBodyComponent(massProperties: .default, material: nil, mode: .kinematic)
            mover.position = [-3, 0, 0]
            anchor.addChild(mover)
            var events: [String] = []
            let subscriptions = [
                view.scene.subscribe(to: CollisionEvents.Began.self, on: mover) { events.append("began \($0.entityB.name)") },
                view.scene.subscribe(to: CollisionEvents.Ended.self, on: mover) { events.append("ended \($0.entityB.name)") },
            ]
            // Moved by hand across the wall and the post, and on past them.
            for frame in 1...120 {
                mover.position.x = -3 + 9 * Float(frame) / 120
                view.update(atTime: Double(frame) / 60)
            }
            // Casts pass over the shapes' twins.
            #expect(view.scene.raycast(origin: [0, 5, 0], direction: [0, -1, 0]).map(\.entity) == [wall])
            for query in [CollisionCastQueryType.nearest, .any] {
                #expect(view.scene.raycast(origin: [0, 5, 0], direction: [0, -1, 0], query: query).map(\.entity) == [wall])
                #expect(view.scene.raycast(origin: [3, 5, 0], direction: [0, -1, 0], query: query).map(\.entity) == [post])
            }
            _ = subscriptions
            return events
        }
        #expect(touches(.none) == [])
        #expect(touches(.reportKinematicVsStatic) == ["began wall", "ended wall"])
        #expect(touches(.reportKinematicVsKinematic) == ["began post", "ended post"])
        #expect(touches(.all) == ["began wall", "ended wall", "began post", "ended post"])
    }

    @Test("Filters keep bodies whose groups the other's mask leaves out from colliding")
    func filters() {
        let (view, anchor) = stage()
        let ground = floor()
        ground.collision?.filter = CollisionFilter(group: CollisionGroup(rawValue: 2), mask: .all)
        anchor.addChild(ground)
        let box = ModelEntity(mesh: .generateBox(size: 1), collisionShape: .generateBox(size: [1, 1, 1]), mass: 1)
        box.collision?.filter = CollisionFilter(group: .default, mask: .default)
        box.position = [0, 1, 0]
        anchor.addChild(box)
        run(view, seconds: 1)
        #expect(box.position.y < -1)
    }

    @Test("A raycast finds a shape as soon as its entity is in the scene")
    func raycast() {
        let (view, anchor) = stage()
        let box = ModelEntity(mesh: .generateBox(size: 1))
        box.position = [0, 0, -5]
        box.generateCollisionShapes(recursive: false)
        anchor.addChild(box)

        let hits = view.scene.raycast(origin: .zero, direction: [0, 0, -1])
        #expect(hits.count == 1)
        if let hit = hits.first {
            #expect(hit.entity === box)
            #expect(abs(hit.position.z + 4.5) < 1e-4)
            #expect(abs(hit.normal.z - 1) < 1e-4)
            #expect(abs(hit.distance - 4.5) < 1e-4)
            #expect(hit.shapeIndex == 0)
        }
        let segment = view.scene.raycast(from: .zero, to: [0, 0, -10])
        #expect(segment.count == 1)
        #expect(abs((segment.first?.distance ?? 0) - 4.5) < 1e-4)
        #expect(view.scene.raycast(origin: .zero, direction: [0, 0, -1], length: 4).isEmpty)
        #expect(view.scene.raycast(origin: .zero, direction: [0, 0, -1], mask: CollisionGroup(rawValue: 2)).isEmpty)

        // Relative to an entity, the hit is in its space.
        let offset = Entity()
        offset.position = [0, 0, -1]
        anchor.addChild(offset)
        let relative = view.scene.raycast(origin: .zero, direction: [0, 0, -1], relativeTo: offset)
        #expect(abs((relative.first?.position.z ?? 0) + 3.5) < 1e-4)
        #expect(abs((relative.first?.distance ?? 0) - 3.5) < 1e-4)
    }

    @Test("An entity's scale stretches its shapes along its own axes, however they're turned")
    func scaledShapes() async throws {
        let (view, anchor) = stage()
        func place(_ shape: ShapeResource, at position: SIMD3<Float>, scale: SIMD3<Float>) {
            let entity = Entity()
            entity.position = position
            entity.scale = scale
            entity.components.set(CollisionComponent(shapes: [shape], isStatic: true))
            anchor.addChild(entity)
        }
        func distance(from origin: SIMD3<Float>) -> Float? {
            view.scene.raycast(origin: origin, direction: [0, 0, -1], query: .nearest).first?.distance
        }

        // A sphere twice as wide as it's tall is an ellipsoid: a ray above its middle misses, one beside it doesn't.
        place(.generateSphere(radius: 0.5), at: [0, 0, -5], scale: [2, 1, 1])
        #expect(abs((distance(from: .zero) ?? 0) - 4.5) < 1e-3)
        #expect(distance(from: [0.8, 0, 0]) != nil)
        #expect(distance(from: [0, 0.6, 0]) == nil)

        // A box turned 45° about y, then stretched along x: a rhombus whose corners are √2 along x and √½ along z.
        let diamond = ShapeResource.generateBox(size: [1, 1, 1])
            .offsetBy(rotation: Quaternion(angle: .pi / 4, around: [0, 1, 0]))
        place(diamond, at: [10, 0, -5], scale: [2, 1, 1])
        let half = Float(0.5).squareRoot()
        #expect(abs((distance(from: [10, 0, 0]) ?? 0) - (5 - half)) < 1e-3)
        #expect(abs((distance(from: [11.2, 0, 0]) ?? 0) - (5 - half * (1 - 1.2 / (2 * half)))) < 1e-3)
        #expect(distance(from: [11.5, 0, 0]) == nil)

        // A mirrored mesh still faces the way it did.
        let quad = try await ShapeResource.generateStaticMesh(
            positions: [[0, -1, 0], [2, -1, 0], [2, 1, 0], [0, 1, 0]], faceIndices: [0, 1, 2, 0, 2, 3])
        place(quad, at: [20, 0, -5], scale: [-1, 1, 1])
        let hit = view.scene.raycast(origin: [19, 0, 0], direction: [0, 0, -1], query: .nearest).first
        #expect(abs((hit?.distance ?? 0) - 5) < 1e-3)
        #expect((hit?.normal.z ?? 0) > 0.99)
        #expect(distance(from: [21, 0, 0]) == nil, "mirrored, the quad lies left of its entity")
    }

    @Test("Several hits come nearest first, and a convex cast meets what a ray would miss")
    func casts() {
        let (view, anchor) = stage()
        for z: Float in [-3, -6] {
            let box = ModelEntity(mesh: .generateBox(size: 1))
            box.position = [0, 0, z]
            box.generateCollisionShapes(recursive: false)
            anchor.addChild(box)
        }
        let hits = view.scene.raycast(origin: .zero, direction: [0, 0, -1])
        #expect(hits.map(\.distance).map { ($0 * 10).rounded() / 10 } == [2.5, 5.5])
        #expect(view.scene.raycast(origin: .zero, direction: [0, 0, -1], query: .nearest).count == 1)
        #expect(view.scene.raycast(origin: .zero, direction: [0, 0, -1], query: .any).count == 1)

        // A ray beside the boxes misses; a sphere that wide doesn't.
        #expect(view.scene.raycast(origin: [0.8, 0, 0], direction: [0, 0, -1]).isEmpty)
        let swept = view.scene.convexCast(convexShape: .generateSphere(radius: 0.5), fromPosition: [0.8, 0, 0],
                                          fromOrientation: .identity, toPosition: [0.8, 0, -10],
                                          toOrientation: .identity, query: .nearest)
        #expect(swept.count == 1)
    }

    @Test("A convex cast turns its shape from its start's orientation to its end's as it sweeps")
    func turningCast() {
        let (view, anchor) = stage()
        func post(at position: SIMD3<Float>) -> Entity {
            let post = Entity()
            post.position = position
            post.components.set(CollisionComponent(shapes: [.generateBox(size: [0.2, 0.2, 0.2])], isStatic: true))
            anchor.addChild(post)
            return post
        }
        let plank = ShapeResource.generateBox(size: [4, 0.2, 0.2])
        let across = Quaternion.identity
        let along = Quaternion(angle: .pi / 2, around: [0, 1, 0])
        func cast(from: Quaternion, to: Quaternion, x: Float) -> [CollisionCastHit] {
            view.scene.convexCast(convexShape: plank, fromPosition: [x, 0, 0], fromOrientation: from,
                                  toPosition: [x, 0, -10], toOrientation: to, query: .nearest)
        }

        // A plank turning from across its path to along it narrows: it passes a post near its end that it would
        // meet held across.
        let far = post(at: [1.8, 0, -8])
        #expect(cast(from: across, to: across, x: 0).first?.entity === far)
        #expect(cast(from: across, to: along, x: 0).isEmpty)

        // A plank turning from along its path to across it widens: it meets a post that it would pass held along.
        let near = post(at: [21.8, 0, -8])
        #expect(cast(from: along, to: along, x: 20).isEmpty)
        let hit = cast(from: along, to: across, x: 20).first
        #expect(hit?.entity === near)
        // It reaches 1.8 m from its middle once it's within 26° of across, 71% of the way: about 7.1 m along.
        #expect((hit?.distance ?? 0) > 6.6 && (hit?.distance ?? 0) < 7.6)
    }

    @Test("A view's hit test finds the entity under a point")
    func hitTest() {
        let (view, anchor) = stage()
        let box = ModelEntity(mesh: .generateBox(size: 1))
        box.generateCollisionShapes(recursive: false)
        anchor.addChild(box)
        let center = CGPoint(x: 8, y: 8)
        let hits = view.hitTest(center, query: .all)
        #expect(hits.count == 1)
        #expect(abs((hits.first?.distance ?? 0) - 1.5) < 1e-3, "the default camera is 2 m back")
        #expect(view.entity(at: center) === box)
        #expect(view.entities(at: center).count == 1)
        #expect(view.entity(at: CGPoint(x: 0, y: 0)) == nil)
    }

    @Test("Bodies meet a character's capsule: a box dropped on it rests on its head, a ball thrown at it bounces off")
    func bodiesMeetCharacters() {
        let (view, anchor) = stage()
        anchor.addChild(floor())
        let character = Entity()
        character.position = [0, 1, 0]
        character.characterController = CharacterControllerComponent(radius: 0.5, height: 2)
        anchor.addChild(character)

        let box = ModelEntity(mesh: .generateBox(size: 0.4), collisionShape: .generateBox(size: [0.4, 0.4, 0.4]), mass: 1)
        box.physicsBody?.material = .generate(friction: 0.8, restitution: 0)
        box.position = [0, 3, 0]
        anchor.addChild(box)

        let ball = ModelEntity(mesh: .generateSphere(radius: 0.2), collisionShape: .generateSphere(radius: 0.2), mass: 1)
        ball.physicsBody?.isAffectedByGravity = false
        ball.position = [3, 1, 0]
        ball.physicsMotion = PhysicsMotionComponent(linearVelocity: [-6, 0, 0])
        anchor.addChild(ball)

        run(view, seconds: 2)
        // The capsule's top is 2 m up; the box's middle rests 0.2 m above it.
        #expect(abs(box.position.y - 2.2) < 0.1)
        #expect(ball.position.x > 0.6, "the ball never passes into the capsule")
        #expect((ball.physicsMotion?.linearVelocity.x ?? 0) > 0, "and goes back the way it came")

        // The character still moves through its own capsule, and is set down on the floor.
        character.moveCharacter(by: [0, -1, 0], deltaTime: 1.0 / 60, relativeTo: nil)
        #expect(abs(character.position.y - 1) < 0.05)
    }

    @Test("A character stands on the floor, and slides along a wall it walks into")
    func character() {
        let (view, anchor) = stage()
        anchor.addChild(floor())
        let wall = Entity()
        wall.position = [2, 1, 0]
        wall.components.set(CollisionComponent(shapes: [.generateBox(size: [1, 2, 10])], isStatic: true))
        anchor.addChild(wall)
        let character = Entity()
        character.position = [0, 1.5, 0]
        character.characterController = CharacterControllerComponent(radius: 0.5, height: 2)
        anchor.addChild(character)

        let landed = character.moveCharacter(by: [0, -2, 0], deltaTime: 1.0 / 60, relativeTo: nil)
        #expect(landed.contains(.bottom))
        #expect(abs(character.position.y - 1) < 0.05)
        #expect(character.characterControllerState?.isOnGround == true)

        var hit: Entity?
        var hitPosition: SIMD3<Float>?
        let walked = character.moveCharacter(by: [3, 0, 1], deltaTime: 1.0 / 60, relativeTo: nil) { collision in
            if collision.hitEntity === wall {
                hit = collision.hitEntity
                hitPosition = collision.hitPosition
            }
        }
        #expect(walked.contains(.side))
        #expect(hit === wall)
        #expect(abs((hitPosition?.x ?? 0) - 1.5) < 0.05, "on the wall's face, in the world")
        #expect(abs(character.position.x - 1) < 0.05, "it stops at the wall's face, less its radius")
        #expect(abs(character.position.z - 1) < 0.05, "and slides along it")

        character.teleportCharacter(to: [5, 5, 5], relativeTo: nil)
        #expect(character.position == SIMD3(5, 5, 5))
    }

    /// Moves a character on the floor, by a slab rising from x = 1 at 30°, and gives where it ends.
    private func steps(_ moves: [(Int, SIMD3<Float>)], from start: SIMD3<Float> = [0, 1.2, 0], scale: Float = 1,
                       skinWidth: Float = 0.01, ramp: Bool = false) -> (Entity, CharacterControllerComponent.CollisionFlags) {
        let (view, anchor) = stage()
        anchor.addChild(floor())
        if ramp {
            let slab = Entity(), turn = Quaternion(angle: .pi / 6, around: [0, 0, 1])
            slab.orientation = turn
            slab.position = SIMD3(1, 0, 0) + turn.act([4, -0.5, 0])
            slab.components.set(CollisionComponent(shapes: [.generateBox(size: [8, 1, 10])], isStatic: true))
            anchor.addChild(slab)
        }
        let character = Entity()
        character.position = start
        character.scale = SIMD3(repeating: scale)
        character.characterController = CharacterControllerComponent(radius: 0.25, height: 2, skinWidth: skinWidth)
        anchor.addChild(character)
        view.update(atTime: 1.0 / 60)
        var flags = CharacterControllerComponent.CollisionFlags.none
        for (count, move) in moves {
            for _ in 0..<count { flags = character.moveCharacter(by: move, deltaTime: 1.0 / 60, relativeTo: nil) }
        }
        return (character, flags)
    }

    @Test("A character keeps its skin's width from the floor, and is on the ground only as it falls onto it")
    func characterGround() {
        let down = (20, SIMD3<Float>(0, -0.05, 0))
        for (skin, gap) in [(0.001, 0.01), (0.02, 0.02), (0.1, 0.025)] as [(Float, Float)] {
            let (character, flags) = steps([down], skinWidth: skin)
            #expect(abs(character.position.y - 1 - gap) < 2e-3, "\(skin) \(character.position)")
            #expect(flags == .bottom)
        }
        let (large, _) = steps([down], from: [0, 2.2, 0], scale: 2)
        #expect(abs(large.position.y - 2.02) < 2e-3)

        let (still, none) = steps([down, (1, .zero)])
        #expect(none == .none)
        #expect(still.characterControllerState?.isOnGround == true)
        let (across, nothing) = steps([down, (5, [0.03, 0, 0])])
        #expect(nothing == .none)
        #expect(across.characterControllerState?.isOnGround == false)
        #expect(abs(across.position.x - 0.15) < 1e-3)
    }

    @Test("A character stands still on a slope, and walks down it as fast as on the flat")
    func characterOnSlopes() {
        let up = (80, SIMD3<Float>(0.03, -0.05, 0))
        let (climbed, _) = steps([up], ramp: true)
        #expect(abs(climbed.position.x - 2.4) < 2e-3)
        #expect((climbed.characterControllerState!.velocity - SIMD3(1.8, 0, 0)).length < 0.02)

        let (stood, flags) = steps([up, (60, [0, -0.05, 0])], ramp: true)
        #expect((stood.position - climbed.position).length < 2e-3, "\(stood.position) from \(climbed.position)")
        #expect(flags == .bottom)

        let (descended, _) = steps([up, (20, [-0.03, -0.05, 0])], ramp: true)
        #expect(abs(descended.position.x - 1.8) < 2e-3)
        #expect((descended.characterControllerState!.velocity - SIMD3(-1.8, -1.039, 0)).length < 0.02)
    }

    /// Where a character goes by a floor and a 60° slope that rises from x = 1.
    private func bySteepSlope(_ move: SIMD3<Float>, from start: SIMD3<Float> = [0, 1, 0], ticks: Int = 60) -> SIMD3<Float> {
        let (view, anchor) = stage()
        anchor.addChild(floor())
        let slab = Entity(), turn = Quaternion(angle: .pi / 3, around: [0, 0, 1])
        slab.orientation = turn
        slab.position = SIMD3(1, 0, 0) + turn.act([5, -0.5, 0])
        slab.components.set(CollisionComponent(shapes: [.generateBox(size: [10, 1, 20])], isStatic: true))
        anchor.addChild(slab)
        let character = Entity()
        character.position = start
        character.characterController = CharacterControllerComponent(radius: 0.25, height: 2, stepLimit: 0)
        anchor.addChild(character)
        view.update(atTime: 1.0 / 60)
        for _ in 0..<ticks { character.moveCharacter(by: move, deltaTime: 1.0 / 60, relativeTo: nil) }
        return character.position
    }

    @Test("By a slope too steep to stand on, a character stops, slides down or climbs as RealityKit's was measured to")
    func steepSlopes() {
        func near(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ tolerance: Float = 0.02) -> Bool { (a - b).length < tolerance }
        // Walking into it, even aslant, it stops altogether; walking along it, it goes on.
        #expect(near(bySteepSlope([0.03, -0.05, 0]), [0.84, 1.01, 0]))
        #expect(near(bySteepSlope([0.03, -0.05, 0.03]), [0.84, 1.01, 0.84]))
        #expect(bySteepSlope([0, -0.05, 0.03], from: [0.84, 1.02, 0]).z > 1.7)
        // Falling onto it, it slides down faster than it fell, and goes neither on nor aside.
        let before = bySteepSlope([0.02, -0.05, 0.03], from: [2, 2.9, 0], ticks: 10)
        let after = bySteepSlope([0.02, -0.05, 0.03], from: [2, 2.9, 0], ticks: 20)
        #expect(near(after - before, [-0.4665, -0.808, 0]))
        // Not falling, it climbs.
        #expect(near(bySteepSlope([0.03, 0, 0]), [1.084, 1.413, 0]))
    }

    /// A character on the floor walking 2 m along x, falling as it goes, toward a step from x = 1 to 4, or a ramp from
    /// x = 1 rising at `ramp` radians; where it ends.
    private func walk(toStep height: Float, ramp: Float? = nil,
                      stepLimit: Float = CharacterControllerComponent.defaultStepLimit) -> SIMD3<Float> {
        let (view, anchor) = stage()
        anchor.addChild(floor())
        let step = Entity()
        if let ramp {
            // A slab 4 m long, 0.1 m thick, its bottom face's near edge at x = 1 on the floor.
            let along = SIMD3<Float>(cos(ramp), sin(ramp), 0), normal = SIMD3<Float>(-sin(ramp), cos(ramp), 0)
            step.position = SIMD3(1, 0, 0) + along * 2 + normal * 0.05
            step.orientation = Quaternion(angle: ramp, around: [0, 0, 1])
            step.components.set(CollisionComponent(shapes: [.generateBox(size: [4, 0.1, 10])], isStatic: true))
        } else {
            step.position = [2.5, height / 2, 0]
            step.components.set(CollisionComponent(shapes: [.generateBox(size: [3, height, 10])], isStatic: true))
        }
        anchor.addChild(step)
        let character = Entity()
        character.position = [0, 0.9, 0]
        character.characterController = CharacterControllerComponent(radius: 0.25, height: 1.8, stepLimit: stepLimit)
        anchor.addChild(character)
        view.update(atTime: 1.0 / 60)
        for _ in 0..<80 { character.moveCharacter(by: [0.025, -0.05, 0], deltaTime: 1.0 / 60, relativeTo: nil) }
        #expect(character.characterControllerState?.isOnGround == true)
        return character.position
    }

    @Test("A character climbs a step no higher than its step limit, and stands on it")
    func climbsSteps() {
        let low = walk(toStep: 0.15)
        #expect(abs(low.x - 2) < 0.01)
        #expect(abs(low.y - (0.9 + 0.15)) < 0.02)

        let high = walk(toStep: 0.4, stepLimit: 0.5)
        #expect(abs(high.x - 2) < 0.01)
        #expect(abs(high.y - (0.9 + 0.4)) < 0.02)
    }

    @Test("A character stops at a step higher than its limit, or one whose top is steeper than its slope limit")
    func stopsAtSteps() {
        let high = walk(toStep: 0.4)
        #expect(abs(high.x - 0.75) < 0.02, "it stops at the step's face, less its radius")
        #expect(abs(high.y - 0.9) < 0.02)

        // A ramp rising at 60°, steeper than the 45° slope limit, isn't stepped up however high the step limit.
        let steep = walk(toStep: 0, ramp: .pi / 3, stepLimit: 3)
        #expect(steep.x < 1)
        #expect(steep.y < 1.1)
    }
}
#endif

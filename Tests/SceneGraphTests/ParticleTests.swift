import Testing
import SceneCore
@testable import SceneGraph

@Suite struct ParticleTests {

    /// A scene with one node emitting a system with repeatable random choices.
    private func emitting(_ configure: (ParticleSystem) -> Void) -> (Scene, Node, ParticleSystem) {
        let scene = Scene()
        let node = Node(name: "emitter")
        let system = ParticleSystem()
        system.randomSeed = 42
        configure(system)
        node.particleSystems = [system]
        scene.rootNode.addChild(node)
        return (scene, node, system)
    }

    private func run(_ scene: Scene, seconds: Double, frame: Double = 1.0 / 60) {
        var elapsed = 0.0
        while elapsed < seconds - 1e-9 {
            scene.update(by: .nanoseconds(Int64(frame * 1e9)))
            elapsed += frame
        }
    }

    @Test func birthRateBearsThatManyEachSecond() {
        let (scene, node, system) = emitting {
            $0.birthRate = 30
            $0.lifeSpan = 100
        }
        run(scene, seconds: 2)
        #expect((59...60).contains(node.particles(of: system).count))
    }

    @Test func particlesDieAtTheEndOfTheirLives() {
        let (scene, node, system) = emitting {
            $0.birthRate = 20
            $0.lifeSpan = 0.5
        }
        run(scene, seconds: 3)
        let particles = node.particles(of: system)
        #expect((9...11).contains(particles.count))
        #expect(particles.allSatisfy { $0.age < 0.5 })
    }

    @Test func velocityAndAccelerationMoveParticles() {
        let (scene, node, system) = emitting {
            $0.birthRate = 10
            $0.lifeSpan = 10
            $0.emittingDirection = SIMD3(0, 1, 0)
            $0.velocity = 2
            $0.acceleration = SIMD3(0, -1, 0)
        }
        run(scene, seconds: 1)
        for particle in node.particles(of: system) {
            let t = particle.age
            // y = v t + a t² / 2, give or take the steps' Euler error.
            #expect(abs(particle.position.y - (2 * t - 0.5 * t * t)) < 0.03)
            #expect(abs(particle.position.x) < 1e-5 && abs(particle.position.z) < 1e-5)
            #expect(abs(particle.velocity.y - (2 - t)) < 1e-3)
        }
    }

    @Test("Attraction pulls particles toward its centre, in the emitter's space, as a spring, slower for more mass",
          arguments: [Float(1), 4])
    func attractionPullsBySpringOverMass(_ mass: Float) {
        let (scene, node, system) = emitting {
            $0.birthRate = 20
            $0.lifeSpan = 100
            $0.mass = mass
            $0.attractionStrength = 1
            $0.attractionCenter = SIMD3(0, 2, 0)
        }
        node.position = SIMD3(3, 0, 0)
        run(scene, seconds: 2)
        let particles = node.particles(of: system)
        #expect(particles.count > 30)
        // Released at rest 2 below the centre: y = 2 (1 - cos(ω t)), ω = √(strength / mass).
        let omega = (1 / mass).squareRoot()
        for particle in particles {
            let expected = 2 * (1 - Elementary.cos(omega * particle.age))
            #expect(abs(particle.position.y - expected) < 0.05, "\(particle.age)")
            #expect(abs(particle.position.x - 3) < 1e-4 && abs(particle.position.z) < 1e-4)
            #expect(particle.mass == mass)
        }
    }

    @Test("In the world's space, the fields stay put when the emitter moves; in the emitter's, they move with it",
          arguments: [ParticleSystem.FieldSpace.emitter, .world])
    func fieldsLieInTheirSpace(_ space: ParticleSystem.FieldSpace) {
        let (scene, node, system) = emitting {
            $0.birthRate = 20
            $0.lifeSpan = 100
            $0.attractionStrength = 1
            $0.attractionCenter = SIMD3(0, 2, 0)
            $0.fieldSpace = space
        }
        node.position = SIMD3(3, 0, 0)
        run(scene, seconds: 1)
        let particles = node.particles(of: system)
        #expect(particles.count > 10)
        for particle in particles where particle.age > 0.2 {
            // Born at the emitter, pulled toward (0, 2, 0) beside it, or in the world, up and back to x = 0.
            #expect(particle.position.y > 0.01)
            if space == .emitter {
                #expect(abs(particle.position.x - 3) < 1e-4)
            } else {
                #expect(particle.position.x < 3 - 1e-3)
            }
        }
    }

    @Test("Particles fixed in the emitter's space find the world's fields where the world has them")
    func localParticlesFindWorldFields() {
        let (scene, node, system) = emitting {
            $0.birthRate = 20
            $0.lifeSpan = 100
            $0.isLocal = true
            $0.vortexStrength = 0
            $0.attractionStrength = 1
            $0.attractionCenter = SIMD3(3, 0, 0)
            $0.fieldSpace = .world
        }
        // The emitter sits on the world's centre of attraction: its particles, at its origin, feel no pull.
        node.position = SIMD3(3, 0, 0)
        run(scene, seconds: 1)
        let particles = node.particles(of: system)
        #expect(particles.count > 10)
        #expect(particles.allSatisfy { $0.position.length < 1e-4 })
    }

    @Test("A vortex turns particles about its axis, through the emitter, counter-clockwise looking down it")
    func vortexTurnsAboutItsAxis() {
        let (scene, node, system) = emitting {
            $0.birthRate = 20
            $0.lifeSpan = 100
            $0.emittingDirection = SIMD3(1, 0, 0)
            $0.velocity = 1
            $0.vortexStrength = 2
            $0.vortexDirection = SIMD3(0, 1, 0)
        }
        node.position = SIMD3(0, 5, 0)
        run(scene, seconds: 1)
        let old = node.particles(of: system).filter { $0.age > 0.5 }
        #expect(!old.isEmpty)
        for particle in old {
            // Out along x, turned toward -z, and never off the plane through the emitter.
            #expect(particle.position.x > 0 && particle.position.z < -0.01)
            #expect(abs(particle.position.y - 5) < 1e-4)
        }
    }

    @Test("Noise pushes resting particles different ways, the same way for the same seed, by no more than its strength")
    func noisePushesParticles() {
        let shape = Primitive.box(width: 4, height: 4, length: 4).makeMesh()
        func velocities() -> [SIMD3<Float>] {
            let (scene, node, system) = emitting {
                $0.birthRate = 40
                $0.lifeSpan = 100
                $0.emitterShape = shape
                $0.birthLocation = .volume
                $0.noiseStrength = 2
                $0.noiseScale = 0.5
                $0.noiseAnimationSpeed = 1
            }
            run(scene, seconds: 1)
            return node.particles(of: system).map(\.velocity)
        }
        let first = velocities()
        #expect(first == velocities())
        #expect(first.count > 30)
        // Pushed from rest by at most 2 on each axis, for a second at most.
        #expect(first.allSatisfy { max(abs($0.x), abs($0.y), abs($0.z)) <= 2.0001 })
        #expect(first.contains { $0.x > 0.05 } && first.contains { $0.x < -0.05 })
        #expect(first.contains { $0.y > 0.05 } && first.contains { $0.y < -0.05 })
    }

    @Test func worldSpaceParticlesStayBehindAMovingEmitter() {
        let (scene, node, system) = emitting {
            $0.birthRate = 10
            $0.lifeSpan = 10
        }
        node.position = SIMD3(5, 0, 0)
        run(scene, seconds: 0.5)
        let born = node.particles(of: system).count
        #expect(born > 0)
        #expect(node.particles(of: system).allSatisfy { $0.position == SIMD3(5, 0, 0) })
        node.position = SIMD3(-5, 0, 0)
        run(scene, seconds: 0.5)
        let particles = node.particles(of: system)
        #expect(particles.filter { $0.position.x == 5 }.count == born)
        #expect(particles.contains { $0.position.x == -5 })
    }

    @Test func emittingDirectionTurnsWithTheEmitterAndSpreadsWithinItsAngle() {
        let (scene, node, system) = emitting {
            $0.birthRate = 200
            $0.lifeSpan = 10
            $0.velocity = 1
            $0.emittingDirection = SIMD3(0, 0, 1)
            $0.spreadingAngle = 20
        }
        // Turned a quarter about y: the emitter's +z is the world's +x.
        node.orientation = Quaternion(angle: .pi / 2, around: SIMD3(0, 1, 0))
        run(scene, seconds: 1)
        let directions = node.particles(of: system).map { $0.velocity.normalized }
        let cosine = Elementary.cos(radians(degrees: 20.01))
        #expect(directions.count > 100)
        #expect(directions.allSatisfy { $0.dot(SIMD3(1, 0, 0)) >= cosine })
        #expect(directions.contains { $0.dot(SIMD3(1, 0, 0)) < Elementary.cos(radians(degrees: 10)) })
    }

    @Test func surfaceBirthsLieOnTheShapeAndVolumeOnesInside() {
        let shape = Primitive.box(width: 2, height: 1, length: 4).makeMesh()
        let (scene, node, system) = emitting {
            $0.birthRate = 200
            $0.lifeSpan = 10
            $0.emitterShape = shape
        }
        run(scene, seconds: 0.5)
        let onSurface = node.particles(of: system).map(\.position)
        #expect(onSurface.count > 50)
        for p in onSurface {
            let face = abs(abs(p.x) - 1) < 1e-4 || abs(abs(p.y) - 0.5) < 1e-4 || abs(abs(p.z) - 2) < 1e-4
            #expect(face && abs(p.x) <= 1.0001 && abs(p.y) <= 0.5001 && abs(p.z) <= 2.0001)
        }
        system.birthLocation = .volume
        system.reset()
        run(scene, seconds: 0.5)
        let inside = node.particles(of: system).map(\.position)
        #expect(inside.allSatisfy { abs($0.x) <= 1 && abs($0.y) <= 0.5 && abs($0.z) <= 2 })
        #expect(inside.contains { abs($0.x) < 0.9 && abs($0.y) < 0.4 && abs($0.z) < 1.9 })
    }

    @Test func warmupStartsFull() {
        let (scene, node, system) = emitting {
            $0.birthRate = 10
            $0.lifeSpan = 100
            $0.warmupDuration = 2
        }
        run(scene, seconds: 1.0 / 60)
        #expect((19...21).contains(node.particles(of: system).count))
    }

    @Test func emissionStopsWhenItDoesNotLoop() {
        let (scene, node, system) = emitting {
            $0.birthRate = 20
            $0.lifeSpan = 100
            $0.loops = false
            $0.emissionDuration = 0.5
        }
        run(scene, seconds: 2)
        #expect((9...10).contains(node.particles(of: system).count))
    }

    @Test func idleDurationPausesEachCycle() {
        let (scene, node, system) = emitting {
            $0.birthRate = 20
            $0.lifeSpan = 100
            $0.emissionDuration = 0.5
            $0.idleDuration = 0.5
        }
        run(scene, seconds: 2)
        // Two cycles, each emitting for half a second.
        #expect((19...20).contains(node.particles(of: system).count))
    }

    @Test func curvesEaseBetweenKeys() {
        let curve = ParticleSystem.Curve(keyTimes: [0, 0.25, 1], scalars: [0, 1, 0.5])
        #expect(curve.value(at: 0).x == 0)
        #expect(abs(curve.value(at: 0.125).x - 0.5) < 1e-6)
        #expect(curve.value(at: 0.25).x == 1)
        #expect(abs(curve.value(at: 0.625).x - 0.75) < 1e-6)
        #expect(curve.value(at: 2).x == 0.5)
        // Without key times the values spread evenly.
        #expect(abs(ParticleSystem.Curve(scalars: [0, 1, 0]).value(at: 0.75).x - 0.5) < 1e-6)
    }

    @Test func resetStartsAgain() {
        let (scene, node, system) = emitting {
            $0.birthRate = 10
            $0.lifeSpan = 100
        }
        run(scene, seconds: 1)
        #expect(!node.particles(of: system).isEmpty)
        system.reset()
        #expect(node.particles(of: system).isEmpty)
        run(scene, seconds: 0.5)
        #expect((4...5).contains(node.particles(of: system).count))
    }

    @Test func clonesShareTheSystemButNotTheParticles() {
        let (scene, node, system) = emitting {
            $0.birthRate = 10
            $0.lifeSpan = 100
        }
        run(scene, seconds: 1)
        let copy = node.clone()
        #expect(copy.particleSystems.first === system)
        #expect(copy.particles(of: system).isEmpty)
        scene.rootNode.addChild(copy)
        run(scene, seconds: 0.5)
        #expect(copy.particles(of: system).count < node.particles(of: system).count)
    }

    @Test func pausedNodesHoldTheirParticles() {
        let (scene, node, system) = emitting {
            $0.birthRate = 10
            $0.lifeSpan = 100
            $0.velocity = 1
        }
        run(scene, seconds: 0.5)
        node.isPaused = true
        let before = node.particles(of: system)
        run(scene, seconds: 0.5)
        #expect(node.particles(of: system) == before)
    }

    @Test func meshFacesTheCameraWithAQuadEach() throws {
        let (scene, node, system) = emitting {
            $0.birthRate = 10
            $0.lifeSpan = 100
            $0.size = 2
            $0.curves[.opacity] = ParticleSystem.Curve(scalars: [0.5, 0.5])
        }
        run(scene, seconds: 0.5)
        let count = node.particles(of: system).count
        // A camera at +z looking down -z: the quads lie in the xy plane, 2 wide.
        let view = Matrix4x4.lookAt(eye: SIMD3(0, 0, 10), target: .zero, up: SIMD3(0, 1, 0))
        let (_, mesh) = try #require(node.particleMeshes(world: node.worldTransform, view: view).first)
        #expect(mesh.vertexCount == count * 4)
        #expect(mesh.submeshes.first?.range.count == count * 6)
        #expect(mesh.positions.allSatisfy { abs($0.z) < 1e-5 && abs(abs($0.x) - 1) < 1e-5 && abs(abs($0.y) - 1) < 1e-5 })
        let alphas = try #require(mesh.stream(.color)).data.enumerated().filter { $0.offset % 4 == 3 }.map(\.element)
        #expect(alphas.allSatisfy { $0 == 0.5 })
        // Fully faded particles aren't drawn.
        system.curves[.opacity] = ParticleSystem.Curve(scalars: [0, 0])
        #expect(node.particleMeshes(world: node.worldTransform, view: view).isEmpty)
    }

    @Test("An image sequence plays once, loops or goes back and forth over a particle's life",
          arguments: [(ParticleSystem.ImageSequenceMode.playOnce, [1, 2, 3, 3, 3]),
                      (.looping, [1, 2, 3, 0, 1]),
                      (.autoReverse, [1, 2, 3, 2, 1])])
    func imageSequenceFrames(_ mode: ParticleSystem.ImageSequenceMode, _ expected: [Int]) {
        var particle = ParticleSystem.Particle(position: .zero, velocity: .zero, age: 0, lifeSpan: 10, size: 1, angle: 0,
                                               angularVelocity: 0, color: .one, frame: 1, frameRate: 2)
        let frames = [Float(0), 0.5, 1, 1.5, 2].map { age in
            particle.age = age
            return particle.frame(of: 4, mode: mode)
        }
        #expect(frames == expected)
        #expect(particle.frame(of: 1, mode: mode) == 0)
    }

    @Test func eachQuadShowsItsFramesCellOfTheImage() throws {
        let (scene, node, system) = emitting {
            $0.birthRate = 10
            $0.lifeSpan = 100
            $0.imageSequenceRowCount = 2
            $0.imageSequenceColumnCount = 3
            // Frame 4: the second row's middle.
            $0.imageSequenceInitialFrame = 4
        }
        run(scene, seconds: 0.5)
        let view = Matrix4x4.lookAt(eye: SIMD3(0, 0, 10), target: .zero, up: SIMD3(0, 1, 0))
        let (_, mesh) = try #require(node.particleMeshes(world: node.worldTransform, view: view).first)
        let stream = try #require(mesh.stream(.textureCoordinate(0)))
        let coordinates = (0..<stream.vertexCount).map { i in Array(stream[i]) }.map { SIMD2<Float>($0[0], $0[1]) }
        #expect(!coordinates.isEmpty)
        // Bottom left, bottom right, top right, top left of the cell, v down from the image's top.
        let cell: [SIMD2<Float>] = [SIMD2(1.0 / 3, 1), SIMD2(2.0 / 3, 1), SIMD2(2.0 / 3, 0.5), SIMD2(1.0 / 3, 0.5)]
        for (index, coordinate) in coordinates.enumerated() {
            #expect(abs(coordinate.x - cell[index % 4].x) < 1e-5 && abs(coordinate.y - cell[index % 4].y) < 1e-5)
        }
        #expect(node.particles(of: system).allSatisfy { $0.frame == 4 && $0.frameRate == 0 })
    }

    @Test func stretchedParticlesLengthenAlongTheirPath() throws {
        let (scene, node, system) = emitting {
            $0.birthRate = 10
            $0.lifeSpan = 100
            $0.size = 1
            $0.velocity = 2
            $0.emittingDirection = SIMD3(1, 0, 0)
            $0.stretchFactor = 0.5
        }
        run(scene, seconds: 0.2)
        let view = Matrix4x4.lookAt(eye: SIMD3(0, 0, 10), target: .zero, up: SIMD3(0, 1, 0))
        let (_, mesh) = try #require(node.particleMeshes(world: node.worldTransform, view: view).first)
        let quad = Array(mesh.positions.prefix(4))
        let center = quad.reduce(SIMD3<Float>.zero, +) / 4
        // 1 across, and 1 + 0.5 × 2 along x, the way it flies.
        #expect(quad.allSatisfy { abs(abs($0.x - center.x) - 1) < 1e-4 && abs(abs($0.y - center.y) - 0.5) < 1e-4 })
    }

    @Test("Lit particles are drawn diffuse only, each quad's normal facing the eye, however it's turned")
    func litParticlesFaceTheEye() throws {
        let (scene, node, system) = emitting {
            $0.birthRate = 10
            $0.lifeSpan = 100
            $0.orientation = .free
        }
        #expect(system.material.lightingModel == .unlit)
        system.isLightingEnabled = true
        #expect(system.material.lightingModel == .lambert)
        run(scene, seconds: 0.5)
        // Free quads lie in the emitter's xy plane; turned half about y, their front faces -z, away from the eye.
        node.orientation = Quaternion(angle: .pi, around: SIMD3(0, 1, 0))
        let view = Matrix4x4.lookAt(eye: SIMD3(0, 0, 10), target: .zero, up: SIMD3(0, 1, 0))
        let (_, mesh) = try #require(node.particleMeshes(world: node.worldTransform, view: view).first)
        let normals = try #require(mesh.stream(.normal)).data
        #expect(normals.count == mesh.vertexCount * 3)
        for i in stride(from: 0, to: normals.count, by: 3) {
            #expect(abs(normals[i]) < 1e-5 && abs(normals[i + 1]) < 1e-5 && abs(normals[i + 2] - 1) < 1e-5)
        }
    }

    @Test("Free particles lie in the plane of their axis, each axis within the variation of the system's")
    func freeParticlesLieInTheirAxisPlane() throws {
        let (scene, node, system) = emitting {
            $0.birthRate = 40
            $0.lifeSpan = 100
            $0.orientation = .free
            $0.freeAxis = SIMD3(0, 1, 0)
        }
        run(scene, seconds: 0.5)
        let view = Matrix4x4.lookAt(eye: SIMD3(0, 10, 0.01), target: .zero, up: SIMD3(0, 0, -1))
        var (_, mesh) = try #require(node.particleMeshes(world: node.worldTransform, view: view).first)
        // Lying flat, seen from above.
        #expect(mesh.positions.allSatisfy { abs($0.y) < 1e-5 })

        system.freeAxisVariation = 30
        system.reset()
        run(scene, seconds: 0.5)
        (_, mesh) = try #require(node.particleMeshes(world: node.worldTransform, view: view).first)
        let normals = try #require(mesh.stream(.normal)).data
        var tilts: [Float] = []
        for i in stride(from: 0, to: normals.count, by: 12) {
            tilts.append(degrees(radians: Elementary.acos(min(abs(normals[i + 1]), 1))))
        }
        #expect(tilts.count > 10)
        #expect(tilts.allSatisfy { $0 <= 30.01 })
        #expect(tilts.max()! > 10)
        #expect(node.particles(of: system).allSatisfy { $0.freeAxis != .zero })
    }

    @Test func rendererDrawsParticlesAsOneTranslucentCallPerEmitter() {
        let (scene, _, _) = emitting {
            $0.birthRate = 10
            $0.lifeSpan = 100
        }
        let camera = Node(name: "camera")
        camera.camera = Camera()
        camera.position = SIMD3(0, 0, 5)
        scene.rootNode.addChild(camera)
        run(scene, seconds: 0.5)
        let renderer = SceneRenderer(backend: HeadlessRenderBackend(), scene: scene)
        let target = RenderTargetDescriptor(width: 32, height: 32)
        var commands = RecordedCommandBuffer(target: target)
        renderer.encode(scene, target: target, into: &commands)
        let draws = commands.commands.compactMap { if case .draw(let call) = $0 { call } else { nil } }
        #expect(draws.count == 1)
        #expect(draws.first?.meshKey == nil)
        #expect(draws.first?.material.lightingModel == .unlit)
        #expect(draws.first?.material.writesToDepthBuffer == false)
        #expect(draws.first?.material.blendMode == .add)
        #expect(draws.first?.castsShadow == false)
    }
}

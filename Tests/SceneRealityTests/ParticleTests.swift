import Foundation
import Testing
@testable import SceneReality
import SceneCore
@_spi(SceneEngine) @testable import SceneGraph

@Suite("Particle emitters")
@MainActor
struct ParticleTests {

    /// A scene with an emitter at the origin; the emitter's entity.
    private func emitting(_ configure: (inout ParticleEmitterComponent) -> Void) -> (SceneReality.Scene, Entity) {
        let scene = SceneReality.Scene()
        let anchor = AnchorEntity(world: .zero)
        let entity = Entity()
        var component = ParticleEmitterComponent()
        component.randomSeed = 7
        configure(&component)
        entity.components.set(component)
        anchor.addChild(entity)
        scene.addAnchor(anchor)
        return (scene, entity)
    }

    private func count(_ scene: SceneReality.Scene, _ entity: Entity) -> Int {
        scene.particleEmitters[ObjectIdentifier(entity)]?.state.particles.count ?? 0
    }

    @Test("Particles are born at the birth rate and die after their life span")
    func birthRate() {
        let (scene, entity) = emitting {
            $0.mainEmitter.birthRate = 100
            $0.mainEmitter.lifeSpan = 10
            $0.mainEmitter.lifeSpanVariation = 0
        }
        for _ in 0..<30 { scene.update(deltaTime: 1.0 / 60) }
        #expect(abs(count(scene, entity) - 50) <= 2)

        let (short, shortEntity) = emitting {
            $0.mainEmitter.birthRate = 100
            $0.mainEmitter.lifeSpan = 0.1
            $0.mainEmitter.lifeSpanVariation = 0
        }
        for _ in 0..<60 { short.update(deltaTime: 1.0 / 60) }
        #expect(abs(count(short, shortEntity) - 10) <= 2)
    }

    @Test("Particles leave along the emission direction at the speed")
    func direction() throws {
        let (scene, entity) = emitting {
            $0.emitterShape = .point
            $0.birthDirection = .world
            $0.emissionDirection = SIMD3(1, 0, 0)
            $0.speed = 2
            $0.mainEmitter.lifeSpan = 10
        }
        scene.update(deltaTime: 0.5)
        let particles = try #require(scene.particleEmitters[ObjectIdentifier(entity)]?.state.particles)
        #expect(!particles.isEmpty)
        for particle in particles {
            #expect(abs(particle.velocity.x - 2) < 1e-4 && abs(particle.velocity.y) < 1e-4)
            #expect(particle.position.x >= 0 && particle.position.x <= 1.0001)
        }
    }

    @Test("The emitter's mass, attraction, vortex and noise reach its particles")
    func forceFields() throws {
        let (scene, entity) = emitting {
            $0.emitterShape = .point
            $0.speed = 0
            $0.mainEmitter.lifeSpan = 10
            $0.mainEmitter.mass = 2
            $0.mainEmitter.massVariation = 0.5
            $0.mainEmitter.attractionStrength = 3
            $0.mainEmitter.attractionCenter = SIMD3(0, 1, 0)
            $0.mainEmitter.vortexStrength = 0.5
            $0.mainEmitter.vortexDirection = SIMD3(1, 0, 0)
            $0.mainEmitter.noiseStrength = 0.25
            $0.mainEmitter.noiseScale = 2
            $0.mainEmitter.noiseAnimationSpeed = 4
        }
        for _ in 0..<30 { scene.update(deltaTime: 1.0 / 60) }
        let runtime = try #require(scene.particleEmitters[ObjectIdentifier(entity)])
        let system = runtime.system
        #expect(system.mass == 2 && system.massVariation == 1)
        #expect(system.attractionStrength == 3 && system.attractionCenter == SIMD3(0, 1, 0))
        #expect(system.vortexStrength == 0.5 && system.vortexDirection == SIMD3(1, 0, 0))
        #expect(system.noiseStrength == 0.25 && system.noiseScale == 2 && system.noiseAnimationSpeed == 4)
        let particles = runtime.state.particles
        #expect(!particles.isEmpty)
        #expect(particles.allSatisfy { (1.5...2.5).contains($0.mass) })
        // Born at rest, pulled up toward the centre.
        #expect(particles.filter { $0.age > 0.25 }.allSatisfy { $0.position.y > 0 })
    }

    @Test("An emitter's image sequence reaches its particles")
    func imageSequence() throws {
        let (scene, entity) = emitting {
            var sequence = ParticleEmitterComponent.ParticleEmitter.ImageSequence()
            sequence.rowCount = 4
            sequence.columnCount = 2
            sequence.initialFrame = 3
            sequence.initialFrameVariation = 1
            sequence.frameRate = 12
            sequence.frameRateVariation = 2
            sequence.animationMode = .autoReverse
            $0.mainEmitter.imageSequence = sequence
            $0.mainEmitter.lifeSpan = 10
        }
        for _ in 0..<30 { scene.update(deltaTime: 1.0 / 60) }
        let runtime = try #require(scene.particleEmitters[ObjectIdentifier(entity)])
        let system = runtime.system
        #expect(system.imageSequenceRowCount == 4 && system.imageSequenceColumnCount == 2)
        #expect(system.imageSequenceInitialFrame == 3 && system.imageSequenceInitialFrameVariation == 2)
        #expect(system.imageSequenceFrameRate == 12 && system.imageSequenceFrameRateVariation == 4)
        #expect(system.imageSequenceAnimationMode == .autoReverse)
        let particles = runtime.state.particles
        #expect(!particles.isEmpty)
        #expect(particles.allSatisfy { (2...4).contains($0.frame) && (10...14).contains($0.frameRate) })
    }

    /// An emitter at the origin bearing 10 particles a second along x at `speed`, each living `life` seconds, whose
    /// spawned emitter bears 5 when it's set off, living 10 seconds.
    private func spawning(_ occasion: ParticleEmitterComponent.SpawnOccasion, speed: Float = 2, life: Double = 0.25,
                          _ configure: (inout ParticleEmitterComponent) -> Void = { _ in })
        -> (SceneReality.Scene, Entity) {
        emitting {
            $0.emitterShape = .point
            $0.birthDirection = .world
            $0.emissionDirection = SIMD3(1, 0, 0)
            $0.speed = speed
            $0.mainEmitter.birthRate = 10
            $0.mainEmitter.lifeSpan = life
            $0.mainEmitter.lifeSpanVariation = 0
            $0.spawnOccasion = occasion
            $0.spawnVelocityFactor = 0.5
            var spawned = ParticleEmitterComponent.ParticleEmitter()
            spawned.birthRate = 5
            spawned.lifeSpan = 10
            spawned.lifeSpanVariation = 0
            $0.spawnedEmitter = spawned
            configure(&$0)
        }
    }

    @Test("Spawned on death, a frame bears its share of the rate where particles died, at their velocity's share")
    func spawnsOnDeath() throws {
        let (scene, entity) = spawning(.onDeath) { $0.spawnedEmitter?.birthRate = 300 }
        for _ in 0..<60 { scene.update(deltaTime: 1.0 / 60) }
        let runtime = try #require(scene.particleEmitters[ObjectIdentifier(entity)])
        let spawned = runtime.spawnedState.particles
        // About 10 born a second, each dying a quarter of a second later, in a frame bearing a sixtieth of 300.
        #expect(spawned.count % 5 == 0 && (30...45).contains(spawned.count))
        for particle in spawned {
            #expect(abs(particle.velocity.x - 1) < 1e-4 && abs(particle.velocity.y) < 1e-4)
            // Born half a metre out, where its parent died, and moved on at 1 m/s since.
            #expect(abs(particle.position.x - (0.5 + particle.age)) < 0.05)
        }
    }

    @Test("Spawned on birth, a frame bears as many however many are born, up at the spread's speed, in their colour")
    func spawnsOnBirth() throws {
        for rate in [Float(120), 2400] {
            let (scene, entity) = spawning(.onBirth, speed: 0, life: 10) {
                $0.mainEmitter.birthRate = rate
                $0.mainEmitter.color = .constant(.single(.red))
                $0.spawnedEmitter?.birthRate = 300
                $0.spawnedEmitter?.color = .constant(.single(.blue))
                $0.spawnInheritsParentColor = true
                $0.spawnSpreadFactor = 1
            }
            for _ in 0..<30 { scene.update(deltaTime: 1.0 / 60) }
            let runtime = try #require(scene.particleEmitters[ObjectIdentifier(entity)])
            let spawned = runtime.spawnedState.particles
            #expect((140...150).contains(spawned.count))
            let red = try #require(runtime.state.particles.first?.color)
            #expect(spawned.allSatisfy { $0.color == red })
            #expect(spawned.allSatisfy { ($0.velocity - SIMD3(0, 1, 0)).length < 1e-4 })
            // Both are drawn.
            let view = Matrix4x4.lookAt(eye: SIMD3(0, 0, 5), target: .zero, up: SIMD3(0, 1, 0))
            #expect(runtime.meshes(view: view).count == 2)
        }
    }

    @Test("A burst's particles bear none on birth")
    func burstsDoNotSpawn() throws {
        let (scene, entity) = spawning(.onBirth) {
            $0.isEmitting = false
            $0.spawnedEmitter?.birthRate = 1000
        }
        scene.update(deltaTime: 0)
        entity.components[ParticleEmitterComponent.self]?.burst()
        for _ in 0..<10 { scene.update(deltaTime: 1.0 / 60) }
        let runtime = try #require(scene.particleEmitters[ObjectIdentifier(entity)])
        #expect(!runtime.state.particles.isEmpty && runtime.spawnedState.particles.isEmpty)
    }

    /// As RealityKit's fireworks flash: its sparks shrink to a seventh of their size within a frame.
    @Test("Spawned particles are seen once as they're born, before they move on")
    func spawnsAtTheirStart() throws {
        let (scene, entity) = spawning(.onDeath) { $0.spawnedEmitter?.birthRate = 300 }
        scene.update(deltaTime: 1.0 / 60)
        let runtime = try #require(scene.particleEmitters[ObjectIdentifier(entity)])
        for _ in 0..<120 where runtime.spawnedState.particles.isEmpty { scene.update(deltaTime: 1.0 / 60) }
        #expect(!runtime.spawnedState.particles.isEmpty && runtime.spawnedState.particles.allSatisfy { $0.age == 0 })
        scene.update(deltaTime: 1.0 / 60)
        #expect(runtime.spawnedState.particles.contains { $0.age > 0 })
    }

    /// A dot's light over all its part of the image, white's being 1, as Apple's images were measured on average.
    @Test("The presets' images are as bright as RealityKit's", arguments: [
        ("fireworks", 0.69), ("impact", 0.045), ("magic", 0.028), ("rain", 0.328), ("snow", 0.248), ("sparks", 0.1744),
    ])
    func presetLight(name: String, light: Double) throws {
        let presets = ["fireworks": ParticleEmitterComponent.Presets.fireworks, "impact": ParticleEmitterComponent.Presets.impact,
                       "magic": ParticleEmitterComponent.Presets.magic, "rain": ParticleEmitterComponent.Presets.rain,
                       "snow": ParticleEmitterComponent.Presets.snow, "sparks": ParticleEmitterComponent.Presets.sparks]
        let image = try #require(presets[name]?.mainEmitter.image).read { $0.images[0] }
        let numbers = image.format == .rgba32Float
            ? image.pixels.withUnsafeBytes { bytes in (0..<(bytes.count / 4)).map { Double(bytes.loadUnaligned(fromByteOffset: $0 * 4, as: Float.self)) } }
            : image.pixels.map { Double($0) / 255 }
        let dots = stride(from: 0, to: numbers.count, by: 4).map { numbers[$0 + 1] * numbers[$0 + 3] }
        let mean = dots.reduce(0, +) / Double(dots.count)
        #expect(abs(mean - light) <= light * 0.2, "\(mean)")
        #expect(name != "magic" || dots.max()! > 15)
    }

    @Test("Spawned on update, each living particle bears the spawned birth rate each second")
    func spawnsOnUpdate() throws {
        let (scene, entity) = spawning(.onUpdate, life: 10)
        for _ in 0..<60 { scene.update(deltaTime: 1.0 / 60) }
        let runtime = try #require(scene.particleEmitters[ObjectIdentifier(entity)])
        // About 10 parents born over the second, living half of it on average: 5 particle-seconds, 25 spawned.
        #expect((20...30).contains(runtime.spawnedState.particles.count))
        #expect(runtime.spawnedState.particles.allSatisfy { $0.position.y == 0 && $0.position.x >= 0 })
    }

    /// The lengths of a timing's emitting and idle stretches, seen in frames of 0.01 seconds that bear particles or
    /// don't, leaving out the last of each, which may be cut short.
    private func stretches(_ timing: ParticleEmitterComponent.Timing, seconds: Int,
                           seed: UInt64 = 7) -> (emit: [Double], idle: [Double]) {
        let (scene, entity) = emitting {
            $0.timing = timing
            $0.randomSeed = seed
            $0.mainEmitter.birthRate = 400
            $0.mainEmitter.birthRateVariation = 0
            $0.mainEmitter.lifeSpan = 1000
            $0.mainEmitter.lifeSpanVariation = 0
        }
        var emit: [Double] = [], idle: [Double] = []
        var bearing = true, frames = 0, last = 0
        for _ in 0..<(seconds * 100) {
            scene.update(deltaTime: 0.01)
            let now = count(scene, entity)
            let bore = now > last
            last = now
            if bore == bearing { frames += 1; continue }
            if bearing { emit.append(Double(frames) / 100) } else { idle.append(Double(frames) / 100) }
            bearing = bore
            frames = 1
        }
        return (emit, idle)
    }

    @Test("Each cycle of a timing draws its own emit and idle durations, up to their variations either way")
    func timingVariations() {
        let steady = stretches(.repeating(emit: .init(duration: 0.2), idle: .init(duration: 0.4)), seconds: 6)
        #expect(steady.emit.count >= 8 && steady.idle.count >= 8)
        #expect(steady.emit.allSatisfy { abs($0 - 0.2) <= 0.021 })
        #expect(steady.idle.allSatisfy { abs($0 - 0.4) <= 0.021 })

        let varied = stretches(.repeating(emit: .init(duration: 0.2, variation: 0.1),
                                          idle: .init(duration: 0.4, variation: 0.3)), seconds: 12)
        #expect(varied.emit.count >= 10 && varied.idle.count >= 10)
        #expect(varied.emit.allSatisfy { (0.1 - 0.021 ... 0.3 + 0.021).contains($0) })
        #expect(varied.idle.allSatisfy { (0.1 - 0.021 ... 0.7 + 0.021).contains($0) })
        // Spread across their ranges, not all one length.
        #expect(varied.emit.max()! - varied.emit.min()! > 0.1)
        #expect(varied.idle.max()! - varied.idle.min()! > 0.3)

        // Emitting once, it emits for a single drawn duration, a different one with each seed.
        let once = (1...6).compactMap { seed in
            stretches(.once(emit: .init(duration: 0.5, variation: 0.25)), seconds: 2, seed: UInt64(seed)).emit.first
        }
        #expect(once.count == 6)
        #expect(once.allSatisfy { (0.25 - 0.021 ... 0.75 + 0.021).contains($0) })
        #expect(Set(once.map { ($0 * 100).rounded() }).count > 2)
    }

    @Test("With lighting enabled, particles are drawn lit, diffuse only")
    func lighting() throws {
        let (scene, entity) = emitting {
            $0.mainEmitter.birthRate = 10
            $0.mainEmitter.lifeSpan = 10
        }
        scene.update(deltaTime: 0.5)
        let runtime = try #require(scene.particleEmitters[ObjectIdentifier(entity)])
        #expect(runtime.meshes(view: .identity).first?.1.lightingModel == .unlit)
        entity.components[ParticleEmitterComponent.self]?.mainEmitter.isLightingEnabled = true
        scene.update(deltaTime: 0.1)
        #expect(runtime.meshes(view: .identity).first?.1.lightingModel == .lambert)
    }

    @Test("An evolving colour moves by its life to the evolution's power; fields lie in the simulation space; a free billboard keeps its axis")
    func evolutionFieldsAndFreeBillboards() throws {
        let (scene, entity) = emitting {
            $0.mainEmitter.birthRate = 10
            $0.mainEmitter.lifeSpan = 10
            $0.mainEmitter.color = .evolving(start: .single(.init(red: 1, green: 0, blue: 0, alpha: 1)),
                                             end: .single(.init(red: 0, green: 0, blue: 1, alpha: 1)))
            $0.mainEmitter.colorEvolutionPower = 2
            $0.fieldSimulationSpace = .local
            $0.mainEmitter.billboardMode = .free(axis: SIMD3(0, 1, 0), variation: .pi / 6)
        }
        scene.update(deltaTime: 0.1)
        let runtime = try #require(scene.particleEmitters[ObjectIdentifier(entity)])
        let system = runtime.system
        let range = try #require(system.colorRange)
        #expect(range.startA == range.startB && range.startA.x > 0.99 && range.startA.z < 0.01)
        #expect(range.endA == range.endB && (range.endA?.z ?? 0) > 0.99)
        #expect(system.colorEvolutionPower == 2)
        #expect(system.fieldSpace == .emitter)
        #expect(system.orientation == .free && system.freeAxis == SIMD3(0, 1, 0))
        #expect(abs(system.freeAxisVariation - 30) < 1e-4)

        entity.components[ParticleEmitterComponent.self]?.fieldSimulationSpace = .global
        scene.update(deltaTime: 0.1)
        #expect(system.fieldSpace == .world)
    }

    @Test("Not emitting bears none; a burst bears its count at once; stopping clears them")
    func burstAndStop() {
        let (scene, entity) = emitting {
            $0.isEmitting = false
            $0.burstCount = 25
            $0.mainEmitter.lifeSpan = 10
        }
        scene.update(deltaTime: 0.1)
        #expect(count(scene, entity) == 0)
        entity.components[ParticleEmitterComponent.self]?.burst()
        scene.update(deltaTime: 0.01)
        #expect(count(scene, entity) == 25)
        scene.update(deltaTime: 0.01)
        #expect(count(scene, entity) == 25)
        entity.components[ParticleEmitterComponent.self]?.simulationState = .stop
        scene.update(deltaTime: 0.01)
        #expect(count(scene, entity) == 0)
    }

    @Test("An emitter whose entity leaves the scene is forgotten")
    func removal() {
        let (scene, entity) = emitting { _ in }
        scene.update(deltaTime: 0.1)
        #expect(scene.particleEmitters.count == 1)
        entity.removeFromParent()
        scene.update(deltaTime: 0.1)
        #expect(scene.particleEmitters.isEmpty)
    }

    @Test("A frame draws the particles after the opaque parts, unlit and blended without writing depth")
    func drawn() throws {
        let view = ARView(frame: CGRect(x: 0, y: 0, width: 64, height: 64))
        let anchor = AnchorEntity(world: .zero)
        anchor.addChild(ModelEntity(mesh: .generateBox(size: 0.1)))
        let emitter = Entity()
        var component = ParticleEmitterComponent.Presets.snow
        component.randomSeed = 1
        emitter.components.set(component)
        anchor.addChild(emitter)
        view.scene.addAnchor(anchor)
        view.renderFrame(atTime: 0)
        view.renderFrame(atTime: 0.5)

        let encoder = RealityFrameEncoder(scene: view.scene, environment: view.environment, time: 0)
        let camera = encoder.cameraUniforms(aspectRatio: 1)
        let calls = encoder.drawCalls(from: camera.position, view: camera.viewMatrix)
        let last = try #require(calls.last)
        #expect(calls.dropLast().allSatisfy { $0.meshKey != nil })
        #expect(last.meshKey == nil)
        #expect(last.material.lightingModel == .unlit)
        #expect(last.material.writesToDepthBuffer == false)
        #expect(last.mesh.vertexCount > 0)
    }

    // MARK: As RealityKit's do, by measuring them in an ARView

    /// Particles born at once, unmoving but for what `configure` sets, after a second and a half; their scene, which
    /// their entity lives as long as, and their emitter.
    private func burst(_ count: Int = 1, seconds: Double = 1.5, turned: simd_quatf? = nil, scale: Float = 1,
                       _ configure: (inout ParticleEmitterComponent) -> Void) throws -> (scene: SceneReality.Scene, emitter: ParticleEmitterRuntime) {
        let (scene, entity) = emitting {
            $0.emitterShape = .point
            $0.birthDirection = .local
            $0.speed = 0
            $0.burstCount = count
            $0.isEmitting = false
            $0.mainEmitter.lifeSpan = 100
            $0.mainEmitter.lifeSpanVariation = 0
            configure(&$0)
        }
        if let turned { entity.orientation = turned }
        entity.scale = SIMD3(repeating: scale)
        scene.update(deltaTime: 0)
        entity.components[ParticleEmitterComponent.self]?.burst()
        if seconds == 0 { scene.update(deltaTime: 1e-6) }
        for _ in 0..<Int((seconds * 120).rounded()) { scene.update(deltaTime: 1.0 / 120) }
        return (scene, try #require(scene.particleEmitters[ObjectIdentifier(entity)]))
    }

    /// Where one such particle got to in the world.
    private func moved(turned: simd_quatf? = nil, scale: Float = 1,
                       _ configure: (inout ParticleEmitterComponent) -> Void) throws -> SIMD3<Float> {
        let (scene, runtime) = try burst(turned: turned, scale: scale, configure)
        let particle = try #require(runtime.state.particles.first)
        guard runtime.system.isLocal else { return particle.position }
        return try withExtendedLifetime(scene) {
            try #require(runtime.entity).worldMatrix.transformPoint(particle.position)
        }
    }

    private func near(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ tolerance: Float = 0.02) -> Bool {
        (a - b).length < tolerance
    }

    @Test("The acceleration is the world's, divided by the mass; damping slows by a power of e")
    func acceleration() throws {
        let side = SIMD3<Float>(1, 0, 0), quarter = simd_quatf(angle: .pi / 2, axis: SIMD3(0, 0, 1))
        #expect(near(try moved { $0.mainEmitter.acceleration = side }, side * 1.125))
        #expect(near(try moved { $0.mainEmitter.acceleration = side; $0.mainEmitter.mass = 2 }, side * 0.5625))
        for inherits in [false, true] {
            #expect(near(try moved(turned: quarter, scale: 2) {
                $0.mainEmitter.acceleration = side
                $0.particlesInheritTransform = inherits
            }, side * 1.125))
        }
        #expect(near(try moved { $0.speed = 1; $0.mainEmitter.dampingFactor = 3 }, SIMD3(0, 0.33, 0)))
        // Masses that could stray below zero are drawn from what's above it.
        let masses = try burst(2000, seconds: 0) { $0.mainEmitter.massVariation = 2 }.emitter.state.particles.map(\.mass)
        #expect(masses.allSatisfy { $0 > 0 && $0 <= 3 } && abs(masses.reduce(0, +) / 2000 - 1.5) < 0.08)
        // Thrown no way, it stays.
        #expect(near(try moved { $0.speed = 1; $0.emissionDirection = .zero }, .zero, 1e-5))
    }

    @Test("An attraction pulls as hard from anywhere, by the mass; a vortex turns clockwise looking down it, whatever the mass")
    func attractionAndVortex() throws {
        for distance in [Float(3), 30] {
            #expect(near(try moved {
                $0.mainEmitter.attractionStrength = 1
                $0.mainEmitter.attractionCenter = SIMD3(distance, 0, 0)
            }, SIMD3(1.125, 0, 0)))
        }
        #expect(near(try moved {
            $0.mainEmitter.attractionStrength = 1
            $0.mainEmitter.attractionCenter = SIMD3(3, 0, 0)
            $0.mainEmitter.mass = 2
        }, SIMD3(0.5625, 0, 0)))
        for mass in [Float(1), 2] {
            let place = try moved {
                $0.speed = 0.5
                $0.mainEmitter.vortexStrength = 1
                $0.mainEmitter.vortexDirection = SIMD3(0, 0, 1)
                $0.mainEmitter.mass = mass
            }
            // RealityKit's got to 0.26 after 1.47 s.
            #expect((0.25...0.3).contains(place.x) && (0.68...0.75).contains(place.y))
        }
    }

    @Test("The noise pushes about half its strength each way, repeats each metre at a scale of one, and ignores the mass")
    func noise() throws {
        func places(_ scale: Float, mass: Float = 1) throws -> [SIMD3<Float>] {
            try burst(256, seconds: 0.5) {
                $0.emitterShape = .box
                $0.birthLocation = .vertices(count: SIMD3(16, 16, 1))
                $0.emitterShapeSize = SIMD3(1, 1, 0)
                $0.mainEmitter.noiseStrength = 0.1
                $0.mainEmitter.noiseScale = scale
                $0.mainEmitter.mass = mass
            }.emitter.state.particles.enumerated().map { index, particle in
                let start = SIMD3((Float(index % 16) + 0.5) / 8 - 1, (Float(index / 16) + 0.5) / 8 - 1, 0)
                return (particle.position - start) / 0.125
            }
        }
        let pushes = try places(1)
        let mean = (pushes.map { $0.lengthSquared }.reduce(0, +) / Float(3 * pushes.count)).squareRoot()
        #expect((0.03...0.06).contains(mean))
        #expect(try places(1, mass: 2) == pushes)
        // An eighth of a metre apart at a scale of 8, each is at the same place of the noise.
        let same = try places(8)
        #expect(same.allSatisfy { near($0, same[0], 2e-3) } && same[0].length > 1e-3)
    }

    @Test("Shapes reach their size either side of their middle, and throw particles out as they do unstretched")
    func shapes() throws {
        let size = SIMD3<Float>(1, 0.6, 0.4)
        func born(_ shape: ParticleEmitterComponent.EmitterShape, _ location: ParticleEmitterComponent.BirthLocation,
                  _ amount: Float = 2 * .pi) throws -> [ParticleSystem.Particle] {
            try burst(4000, seconds: 0) {
                $0.emitterShape = shape
                $0.birthLocation = location
                $0.birthDirection = .normal
                $0.emitterShapeSize = size
                $0.radialAmount = amount
                $0.speed = 1
            }.emitter.state.particles
        }
        func spread(_ particles: [ParticleSystem.Particle], _ way: (ParticleSystem.Particle) -> SIMD3<Float>) -> SIMD3<Float> {
            let total = particles.map { way($0) * way($0) }.reduce(.zero, +) / Float(particles.count)
            return SIMD3(total.x.squareRoot(), total.y.squareRoot(), total.z.squareRoot())
        }
        // Root mean squares of places and ways out measured in RealityKit, as parts of the size.
        let measured: [(ParticleEmitterComponent.EmitterShape, ParticleEmitterComponent.BirthLocation, SIMD3<Float>)] = [
            (.plane, .surface, SIMD3(0.58, 0, 0.58)), (.box, .surface, SIMD3(0.745, 0.745, 0.745)),
            (.box, .volume, SIMD3(0.58, 0.58, 0.58)), (.sphere, .surface, SIMD3(0.575, 0.58, 0.58)),
            (.sphere, .volume, SIMD3(0.447, 0.45, 0.45)), (.cone, .surface, SIMD3(0.5, 0.59, 0.5)),
            (.cone, .volume, SIMD3(0.355, 0.59, 0.355)), (.cylinder, .surface, SIMD3(0.705, 0.58, 0.705)),
            (.cylinder, .volume, SIMD3(0.5, 0.58, 0.5)), (.torus, .surface, SIMD3(0.712, 0.712, 0.142)),
            (.torus, .volume, SIMD3(0.71, 0.71, 0.102)),
        ]
        for (shape, location, expected) in measured {
            let particles = try born(shape, location)
            #expect(particles.count == 4000)
            #expect(near(spread(particles) { $0.position / size }, expected, 0.03), "\(shape) \(location)")
            #expect(particles.allSatisfy { abs($0.velocity.length - 1) < 1e-3 })
        }
        #expect(try born(.plane, .surface).allSatisfy { near($0.velocity, SIMD3(0, 1, 0), 1e-4) })
        #expect(try born(.cone, .surface).allSatisfy { abs($0.velocity.y - 0.447) < 1e-3 })
        #expect(try born(.sphere, .surface).allSatisfy { near($0.velocity, $0.position / size, 1e-3) })
        // A quarter of the way around: from x toward z, or toward y about a torus.
        #expect(try born(.sphere, .surface, .pi / 2).allSatisfy { $0.position.x > -1e-4 && $0.position.z > -1e-4 })
        #expect(try born(.torus, .surface, .pi / 2).allSatisfy { $0.position.x > -1e-4 && $0.position.y > -1e-4 })
        // Places on a grid come in turn, across first and then up.
        let grid = try born(.box, .vertices(count: SIMD3(3, 4, 5)))
        #expect(near(grid[0].position / size, SIMD3(-2.0 / 3, -0.75, -0.8), 1e-4))
        #expect(near(grid[4].position / size, SIMD3(0, -0.25, -0.8), 1e-4))
        #expect(near(grid[12].position / size, SIMD3(-2.0 / 3, -0.75, -0.4), 1e-4))
        #expect(near(try born(.torus, .vertices(count: SIMD3(1, 1, 1)))[0].position, SIMD3(-0.9, 0, 0), 1e-4))
    }

    @Test("Opacity curves fade as RealityKit's; a random colour lies between its two")
    func fadesAndColors() throws {
        func fades(_ curve: ParticleEmitterComponent.ParticleEmitter.OpacityCurve) throws -> [Float] {
            let system = try burst(seconds: 0) { $0.mainEmitter.opacityCurve = curve }.emitter.system
            return [0.104, 0.349, 0.595, 0.842].map { system.curves[.opacity]?.value(at: $0).x ?? 1 }
        }
        let measured: [(ParticleEmitterComponent.ParticleEmitter.OpacityCurve, [Float])] = [
            (.constant, [1, 1, 1, 1]), (.linearFadeOut, [0.896, 0.651, 0.405, 0.158]),
            (.linearFadeIn, [0.102, 0.349, 0.593, 0.84]), (.easeFadeIn, [0.007, 0.12, 0.352, 0.702]),
            (.easeFadeOut, [0.989, 0.879, 0.648, 0.296]), (.gradualFadeInOut, [0.312, 0.887, 0.958, 0.486]),
            (.quickFadeInOut, [0.095, 0.783, 0.919, 0.239]),
        ]
        for (curve, expected) in measured {
            for (ours, apple) in zip(try fades(curve), expected) { #expect(abs(ours - apple) < 0.02, "\(curve)") }
        }
        let red = RealityColor(red: 1, green: 0, blue: 0, alpha: 1), blue = RealityColor(red: 0, green: 0, blue: 1, alpha: 1)
        let particles = try burst(200, seconds: 0) {
            $0.mainEmitter.color = .evolving(start: .random(a: red, b: blue), end: .random(a: red, b: blue))
        }.emitter.state.particles
        for color in particles.flatMap({ [$0.color, $0.endColor ?? .zero] }) {
            #expect(abs(color.x + color.z - 1) < 0.01 && color.y < 0.01)
        }
        #expect(particles.contains { $0.color.x > 0.8 } && particles.contains { $0.color.x < 0.2 })
        #expect(particles.contains { abs($0.color.x - ($0.endColor?.x ?? 0)) > 0.3 })
    }

    @Test("A particle's size is half its width; it's stretched by its speed, facing the screen only")
    func drawnSizes() throws {
        /// How far the quad reaches either side of its middle, seen from the front.
        func reach(turned: simd_quatf? = nil, scale: Float = 1,
                   _ configure: (inout ParticleEmitterComponent) -> Void) throws -> SIMD3<Float> {
            let (scene, runtime) = try burst(seconds: 0.5, turned: turned, scale: scale) {
                $0.mainEmitter.size = 0.3
                $0.mainEmitter.sizeMultiplierAtEndOfLifespan = 1
                $0.mainEmitter.opacityCurve = .constant
                $0.mainEmitter.billboardMode = .billboard
                configure(&$0)
            }
            let view = Matrix4x4.lookAt(eye: SIMD3(0, 0, 50), target: .zero, up: SIMD3(0, 1, 0))
            let corners = try withExtendedLifetime(scene) { try #require(runtime.meshes(view: view).first?.0.positions) }
            let low = corners.reduce(SIMD3(repeating: Float.infinity)) { SIMD3(min($0.x, $1.x), min($0.y, $1.y), min($0.z, $1.z)) }
            let high = corners.reduce(SIMD3(repeating: -Float.infinity)) { SIMD3(max($0.x, $1.x), max($0.y, $1.y), max($0.z, $1.z)) }
            return (high - low) / 2
        }
        let half = simd_quatf(angle: 0.5, axis: SIMD3(0, 0, 1))
        #expect(near(try reach { _ in }, SIMD3(0.3, 0.3, 0), 1e-3))
        #expect(near(try reach(scale: 2) { _ in }, SIMD3(0.3, 0.3, 0), 1e-3))
        #expect(near(try reach(scale: 2) { $0.particlesInheritTransform = true }, SIMD3(0.6, 0.6, 0), 1e-3))
        #expect(near(try reach { $0.speed = 0.5; $0.mainEmitter.stretchFactor = 1 }, SIMD3(0.3, 0.45, 0), 2e-3))
        #expect(near(try reach { $0.speed = 0.5; $0.mainEmitter.stretchFactor = 3 }, SIMD3(0.3, 0.75, 0), 2e-3))
        #expect(near(try reach(scale: 2) {
            $0.speed = 0.25
            $0.mainEmitter.stretchFactor = 1
            $0.particlesInheritTransform = true
        }, SIMD3(0.6, 0.75, 0), 2e-3))
        #expect(near(try reach {
            $0.speed = 0.5
            $0.mainEmitter.stretchFactor = 1
            $0.mainEmitter.billboardMode = .billboardYAligned
        }, SIMD3(0.3, 0.3, 0), 1e-2))
        // Free ones lie in the xy plane, turned about their axis by their angle, or by the entity they move with.
        let free = ParticleEmitterComponent.ParticleEmitter.BillboardMode.free(axis: SIMD3(0, 1, 0), variation: 0)
        #expect(near(try reach { $0.mainEmitter.billboardMode = free }, SIMD3(0.3, 0.3, 0), 1e-3))
        #expect(near(try reach(turned: half) { $0.mainEmitter.billboardMode = free }, SIMD3(0.3, 0.3, 0), 1e-3))
        #expect(near(try reach { $0.mainEmitter.billboardMode = free; $0.mainEmitter.angle = 0.5 },
                     SIMD3(0.263, 0.3, 0.144), 2e-3))
        #expect(near(try reach(turned: half) {
            $0.mainEmitter.billboardMode = free
            $0.particlesInheritTransform = true
        }, SIMD3(0.407, 0.407, 0), 2e-3))
    }

    @Test("Image sequences play half a frame late")
    func sequenceTiming() {
        func shown(_ mode: ParticleSystem.ImageSequenceMode, first: Float = 0, rate: Float = 4) -> [Int] {
            [Float](arrayLiteral: 0.2, 0.5, 0.75, 0.95, 1.06, 1.3, 1.5, 1.7).map {
                ParticleSystem.Particle(position: .zero, velocity: .zero, age: $0, lifeSpan: 3, size: 1, angle: 0,
                                        angularVelocity: 0, color: .one, frame: first, frameRate: rate)
                    .lateFrame(of: 4, mode: mode)
            }
        }
        #expect(shown(.looping) == [0, 1, 2, 3, 0, 0, 1, 2])
        #expect(shown(.playOnce) == [0, 1, 2, 3, 3, 3, 3, 3])
        #expect(shown(.autoReverse) == [0, 1, 2, 3, 3, 2, 1, 0])
        #expect(shown(.looping, first: 2, rate: 0) == [Int](repeating: 1, count: 8))
    }
}

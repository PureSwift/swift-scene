import Foundation
import Testing
@testable import SceneReality
import SceneCore
@_spi(SceneEngine) import SceneGraph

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

    @Test("A spawned emitter bursts its birth rate from each particle that dies, where it died, at its velocity's share")
    func spawnsOnDeath() throws {
        let (scene, entity) = spawning(.onDeath)
        for _ in 0..<60 { scene.update(deltaTime: 1.0 / 60) }
        let runtime = try #require(scene.particleEmitters[ObjectIdentifier(entity)])
        let spawned = runtime.spawnedState.particles
        // About 10 born a second, each dying a quarter of a second later.
        #expect(spawned.count % 5 == 0 && (30...45).contains(spawned.count))
        for particle in spawned {
            #expect(abs(particle.velocity.x - 1) < 1e-4 && abs(particle.velocity.y) < 1e-4)
            // Born half a metre out, where its parent died, and moved on at 1 m/s since.
            #expect(abs(particle.position.x - (0.5 + particle.age)) < 0.05)
        }
    }

    @Test("Spawned on birth, particles take their parent's colour when asked, and spread at the spread factor's speed")
    func spawnsOnBirth() throws {
        let (scene, entity) = spawning(.onBirth, speed: 0, life: 10) {
            $0.mainEmitter.color = .constant(.single(.red))
            $0.spawnedEmitter?.color = .constant(.single(.blue))
            $0.spawnInheritsParentColor = true
            $0.spawnSpreadFactor = 1
        }
        for _ in 0..<30 { scene.update(deltaTime: 1.0 / 60) }
        let runtime = try #require(scene.particleEmitters[ObjectIdentifier(entity)])
        let parents = runtime.state.particles, spawned = runtime.spawnedState.particles
        #expect(!parents.isEmpty)
        #expect(spawned.count == parents.count * 5)
        let red = try #require(parents.first?.color)
        #expect(spawned.allSatisfy { $0.color == red })
        #expect(spawned.allSatisfy { abs($0.velocity.length - 1) < 1e-4 })
        // Different ways.
        #expect(spawned.contains { $0.velocity.x > 0.1 } && spawned.contains { $0.velocity.x < -0.1 })
        // Both are drawn.
        let view = Matrix4x4.lookAt(eye: SIMD3(0, 0, 5), target: .zero, up: SIMD3(0, 1, 0))
        #expect(runtime.meshes(view: view).count == 2)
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
        let curve = try #require(system.curves[.color])
        let start = curve.value(at: 0), middle = curve.value(at: 0.5), end = curve.value(at: 1)
        // A quarter of the way at half its life.
        #expect(abs(middle.z - (start.z + (end.z - start.z) * 0.25)) < 0.01)
        #expect(abs(middle.x - (start.x + (end.x - start.x) * 0.25)) < 0.01)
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
}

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

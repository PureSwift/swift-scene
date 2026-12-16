import Foundation
import SceneCore
@_spi(SceneEngine) import SceneGraph

/// Emits particles from an entity, as RealityKit's `ParticleEmitterComponent`, with its defaults and presets. The
/// particles are simulated by SceneGraph's `ParticleSystem` and drawn as camera-facing quads, after the scene's
/// opaque parts.
///
/// The spawned emitter bears particles from the main emitter's: a burst of its birth rate from each as it's born or
/// dies, or that many a second from each while it lives, moving at the parent's velocity times the spawn velocity
/// factor plus the spread factor's speed in a random direction.
///
/// Each cycle of a timing draws its own emit and idle durations, up to their variations either way.
///
/// With lighting enabled, the scene's lights light particles on the side facing the camera, diffuse only. An evolving
/// colour moves from its start to its end by its life raised to the colour evolution's power. The force fields lie in
/// the emitter's space when the field simulation space is local, and in the world's when it's global. A free billboard
/// lies in the plane of its axis, each particle's axis within the variation, in radians, of it.
public struct ParticleEmitterComponent: Component {

    public enum EmitterShape: Hashable, Sendable {
        case point
        case plane
        case box
        case sphere
        case cone
        case cylinder
        case torus
    }

    public enum BirthLocation: Hashable, Sendable {
        case surface
        case volume
        case vertices(count: SIMD3<UInt>)
    }

    public enum BirthDirection: Hashable, Sendable {
        /// Along `emissionDirection` in world space.
        case world
        /// Along `emissionDirection` in the entity's space.
        case local
        /// Out of the emitter's shape.
        case normal
    }

    /// When the spawned emitter emits from each of the main emitter's particles.
    public enum SpawnOccasion: Hashable, Sendable {
        case onBirth
        case onUpdate
        case onDeath
    }

    public enum SimulationSpace: Hashable, Sendable, Codable {
        case local
        case global
    }

    public enum SimulationState: Hashable, Sendable, Codable {
        case play
        /// Particles stay where they are.
        case pause
        /// Particles are cleared, and none are born.
        case stop
    }

    /// When the emitter emits.
    public enum Timing: Hashable, Sendable {
        case once(warmUp: TimeInterval? = nil, emit: VariableDuration)
        case repeating(warmUp: TimeInterval? = nil, emit: VariableDuration, idle: VariableDuration? = nil)

        /// A duration, which each cycle draws up to its variation either way of.
        public struct VariableDuration: Hashable, Sendable {
            public let duration: TimeInterval
            public let variation: TimeInterval?

            public init(duration: TimeInterval, variation: TimeInterval? = nil) {
                self.duration = duration
                self.variation = variation
            }
        }
    }

    /// How each particle is born and looks over its life.
    public struct ParticleEmitter {

        public typealias Color = RealityColor

        public enum BillboardMode: Hashable, Sendable {
            case billboard
            case billboardYAligned
            /// Drawn in the plane the axis is the normal of, in the emitter's space; each particle's axis lies within
            /// `variation` radians of it.
            case free(axis: SIMD3<Float>, variation: Float)
        }

        public enum OpacityCurve: Hashable, Sendable {
            case linearFadeOut
            case linearFadeIn
            case gradualFadeInOut
            case quickFadeInOut
            case easeFadeIn
            case easeFadeOut
            case constant
        }

        public enum SortOrder: Hashable, Sendable {
            case increasingDepth
            case decreasingDepth
            case increasingID
            case decreasingID
            case increasingAge
            case decreasingAge
            case unsorted
        }

        public enum BlendMode: Hashable, Sendable {
            case alpha
            case opaque
            case additive
        }

        /// A grid of frames in the image, read left to right and top to bottom, played over each particle's life.
        public struct ImageSequence: Hashable, Sendable {
            public enum AnimationRepeatMode: Hashable, Sendable {
                case playOnce
                case looping
                case autoReverse
            }

            public var rowCount = 1
            public var columnCount = 1
            public var initialFrame = 0
            public var initialFrameVariation = 0
            public var frameRate: Float = 0
            public var frameRateVariation: Float = 0
            public var animationMode: AnimationRepeatMode = .playOnce

            public init() {}
        }

        /// A particle's colour, picked at birth between two when random.
        public enum ParticleColor: Equatable {
            public enum ColorValue: Equatable {
                case single(Color)
                case random(a: Color, b: Color)
            }

            case constant(ColorValue)
            /// From one colour at birth to another at death.
            case evolving(start: ColorValue, end: ColorValue)
        }

        public var birthRate: Float = 100
        public var birthRateVariation: Float = 0
        public var dampingFactor: Float = 0
        public var acceleration = SIMD3<Float>(0, 0, 0)
        /// Radians from the emission direction.
        public var spreadingAngle: Float = 0
        public var size: Float = 0.02
        public var sizeVariation: Float = 0
        public var billboardMode: BillboardMode = .billboardYAligned
        public var mass: Float = 1
        public var massVariation: Float = 0
        public var lifeSpan: Double = 1
        public var lifeSpanVariation: Double = 0.2
        /// Radians.
        public var angle: Float = 0
        public var angleVariation: Float = 0
        /// Radians a second.
        public var angularSpeed: Float = 0
        public var angularSpeedVariation: Float = 0
        public var opacityCurve: OpacityCurve = .quickFadeInOut
        public var sizeMultiplierAtEndOfLifespan: Float = 0.1
        public var sizeMultiplierAtEndOfLifespanPower: Float = 1
        public var colorEvolutionPower: Float = 1
        public var noiseStrength: Float = 0
        public var noiseScale: Float = 1
        public var noiseAnimationSpeed: Float = 0
        public var attractionStrength: Float = 0
        public var attractionCenter = SIMD3<Float>(1, 1, 0)
        public var vortexStrength: Float = 0
        public var vortexDirection = SIMD3<Float>(0, 1, 0)
        public var isLightingEnabled = false
        public var stretchFactor: Float = 0
        public var sortOrder: SortOrder = .increasingDepth
        public var blendMode: BlendMode = .alpha
        /// The image each particle shows; a plain square when nil.
        public var image: TextureResource?
        public var imageSequence: ImageSequence?
        public var color: ParticleColor = .evolving(start: .single(particleColor(1, 0.387, 0, 1)),
                                                    end: .single(particleColor(0.017, 0.205, 1, 1)))

        public init() {}
    }

    public var emitterShape: EmitterShape = .plane
    public var birthLocation: BirthLocation = .surface
    public var birthDirection: BirthDirection = .normal
    /// The shape's extent along each axis.
    public var emitterShapeSize = SIMD3<Float>(repeating: 0.1)
    public var speed: Float = 0.5
    public var speedVariation: Float = 0
    public var emissionDirection = SIMD3<Float>(0, 1, 0)
    public var radialAmount: Float = 2 * .pi
    public var torusInnerRadius: Float = 0.25
    public var spawnOccasion: SpawnOccasion = .onDeath
    public var spawnVelocityFactor: Float = 1
    public var spawnSpreadFactor: Float = 0
    public var spawnSpreadFactorVariation: Float = 0
    public var spawnInheritsParentColor = false
    public var simulationState: SimulationState = .play
    /// Whether particles move with the entity after they're born.
    public var particlesInheritTransform = false
    public var fieldSimulationSpace: SimulationSpace = .global
    /// Whether particles are born; those alive live on either way.
    public var isEmitting = true
    /// How many particles `burst()` bears.
    public var burstCount = 100
    public var burstCountVariation = 0
    public var timing: Timing = .repeating(emit: .init(duration: 1))
    public var mainEmitter = ParticleEmitter()
    public var spawnedEmitter: ParticleEmitter?

    /// Requests not yet carried out, counted so the simulation sees each once.
    var burstRequests = 0
    var restartRequests = 0
    /// Makes the particles' random choices repeat, for tests.
    var randomSeed: UInt64?

    public init() {}

    /// Bears `burstCount` particles at once, at the next update.
    public mutating func burst() {
        burstRequests &+= 1
    }

    /// Clears the particles and starts the timing again, at the next update.
    public mutating func restart() {
        restartRequests &+= 1
    }

    /// Ready-made emitters, close to RealityKit's: Apple's images aren't drawn, so each shows a soft dot.
    public struct Presets {

        public static var fireworks: ParticleEmitterComponent {
            var c = ParticleEmitterComponent()
            c.emitterShapeSize = SIMD3(0.05, 1, 0.05)
            c.fieldSimulationSpace = .local
            c.spawnInheritsParentColor = true
            c.spawnSpreadFactor = 0.2
            c.spawnSpreadFactorVariation = 0.1
            c.spawnVelocityFactor = 0.1
            c.speed = 1.4
            c.speedVariation = 0.1
            c.mainEmitter.acceleration = SIMD3(0, -0.1, 0)
            c.mainEmitter.attractionCenter = SIMD3(0, 12, 0)
            c.mainEmitter.attractionStrength = -1
            c.mainEmitter.billboardMode = .billboard
            c.mainEmitter.birthRate = 1.2
            c.mainEmitter.birthRateVariation = 1
            c.mainEmitter.blendMode = .additive
            c.mainEmitter.color = .constant(.random(a: particleColor(1, 0.253, 1, 1), b: particleColor(0, 0.991, 1, 1)))
            c.mainEmitter.dampingFactor = 3.2
            c.mainEmitter.lifeSpan = 0.52
            c.mainEmitter.lifeSpanVariation = 0
            c.mainEmitter.opacityCurve = .constant
            c.mainEmitter.size = 0.004
            c.mainEmitter.sizeMultiplierAtEndOfLifespan = 1
            c.mainEmitter.spreadingAngle = 0.1
            c.mainEmitter.image = .particleDot
            c.mainEmitter.imageSequence = ParticleEmitter.ImageSequence()
            c.spawnedEmitter = ParticleEmitter()
            return c
        }

        public static var impact: ParticleEmitterComponent {
            var c = ParticleEmitterComponent()
            c.emitterShape = .cylinder
            c.emitterShapeSize = SIMD3(0.05, 0.01, 0.05)
            c.fieldSimulationSpace = .local
            c.speedVariation = 0.1
            c.timing = .repeating(emit: .init(duration: 0.05), idle: .init(duration: 3))
            c.mainEmitter.acceleration = SIMD3(0, -0.05, 0)
            c.mainEmitter.angularSpeedVariation = 1
            c.mainEmitter.attractionCenter = SIMD3(0, -0.1, 0)
            c.mainEmitter.attractionStrength = -0.1
            c.mainEmitter.billboardMode = .billboard
            c.mainEmitter.birthRate = 2000
            c.mainEmitter.color = .constant(.random(a: particleColor(1, 1, 1, 0.26), b: particleColor(1, 1, 1, 0.07)))
            c.mainEmitter.dampingFactor = 8
            c.mainEmitter.lifeSpan = 2
            c.mainEmitter.lifeSpanVariation = 1
            c.mainEmitter.massVariation = 0.8
            c.mainEmitter.noiseStrength = 0.1
            c.mainEmitter.opacityCurve = .linearFadeOut
            c.mainEmitter.size = 0.01
            c.mainEmitter.sizeMultiplierAtEndOfLifespan = 8
            c.mainEmitter.sizeMultiplierAtEndOfLifespanPower = 0.2
            c.mainEmitter.sortOrder = .decreasingDepth
            c.mainEmitter.image = .particleDot
            c.mainEmitter.imageSequence = ParticleEmitter.ImageSequence()
            return c
        }

        public static var magic: ParticleEmitterComponent {
            var c = ParticleEmitterComponent()
            c.emissionDirection = .zero
            c.emitterShape = .sphere
            c.emitterShapeSize = SIMD3(repeating: 0.05)
            c.fieldSimulationSpace = .local
            c.spawnInheritsParentColor = true
            c.spawnOccasion = .onUpdate
            c.speed = 0.06
            c.speedVariation = 0.04
            c.timing = .repeating(warmUp: 1.5, emit: .init(duration: 1))
            c.mainEmitter.angleVariation = 0.5
            c.mainEmitter.angularSpeed = 0.25
            c.mainEmitter.angularSpeedVariation = 0.5
            c.mainEmitter.billboardMode = .billboard
            c.mainEmitter.birthRate = 40
            c.mainEmitter.blendMode = .additive
            c.mainEmitter.color = .evolving(
                start: .random(a: particleColor(1, 0.253, 1, 1), b: particleColor(0.999, 0.986, 0, 1)),
                end: .random(a: particleColor(1, 0.253, 1, 1), b: particleColor(0, 0.991, 1, 1)))
            c.mainEmitter.dampingFactor = 0.25
            c.mainEmitter.massVariation = 0.2
            c.mainEmitter.noiseAnimationSpeed = 1
            c.mainEmitter.noiseStrength = 0.1
            c.mainEmitter.opacityCurve = .gradualFadeInOut
            c.mainEmitter.size = 0.05
            c.mainEmitter.sizeMultiplierAtEndOfLifespan = 0.35
            c.mainEmitter.sizeMultiplierAtEndOfLifespanPower = 3
            c.mainEmitter.sizeVariation = 0.004
            c.mainEmitter.image = .particleDot
            c.mainEmitter.imageSequence = ParticleEmitter.ImageSequence()
            c.spawnedEmitter = ParticleEmitter()
            return c
        }

        public static var rain: ParticleEmitterComponent {
            var c = ParticleEmitterComponent()
            c.birthDirection = .world
            c.birthLocation = .volume
            c.emitterShapeSize = SIMD3(0.1, 1, 0.1)
            c.fieldSimulationSpace = .local
            c.spawnOccasion = .onBirth
            c.spawnSpreadFactor = 0.2
            c.spawnVelocityFactor = 0.4
            c.speed = -5
            c.speedVariation = 5
            c.timing = .repeating(emit: .init(duration: 0.21))
            c.mainEmitter.billboardMode = .billboard
            c.mainEmitter.birthRate = 3000
            c.mainEmitter.birthRateVariation = 1000
            c.mainEmitter.blendMode = .additive
            c.mainEmitter.color = .constant(.random(a: particleColor(1, 1, 1, 0.19), b: particleColor(1, 1, 1, 0.14)))
            c.mainEmitter.lifeSpan = 0.04
            c.mainEmitter.lifeSpanVariation = 0.002
            c.mainEmitter.noiseStrength = 4
            c.mainEmitter.opacityCurve = .constant
            c.mainEmitter.size = 0.001
            c.mainEmitter.sizeMultiplierAtEndOfLifespan = 1
            c.mainEmitter.sizeVariation = 0.001
            c.mainEmitter.spreadingAngle = 0.02
            c.mainEmitter.stretchFactor = 3
            c.mainEmitter.image = .particleDot
            c.spawnedEmitter = ParticleEmitter()
            return c
        }

        public static var snow: ParticleEmitterComponent {
            var c = ParticleEmitterComponent()
            c.birthDirection = .world
            c.emissionDirection = SIMD3(0, -1, 0)
            c.emitterShapeSize = SIMD3(0.1, 1, 0.1)
            c.fieldSimulationSpace = .local
            c.spawnOccasion = .onUpdate
            c.speed = 0.08
            c.speedVariation = 0.04
            c.mainEmitter.angle = .pi
            c.mainEmitter.angleVariation = .pi
            c.mainEmitter.angularSpeedVariation = 0.5
            c.mainEmitter.billboardMode = .billboard
            c.mainEmitter.birthRate = 500
            c.mainEmitter.birthRateVariation = 10
            c.mainEmitter.color = .evolving(start: .single(particleColor(1, 1, 1, 1)), end: .single(particleColor(1, 1, 1, 1)))
            c.mainEmitter.colorEvolutionPower = 0
            c.mainEmitter.lifeSpan = 3
            c.mainEmitter.noiseAnimationSpeed = 2
            c.mainEmitter.noiseStrength = 0.03
            c.mainEmitter.opacityCurve = .gradualFadeInOut
            c.mainEmitter.size = 0.001
            c.mainEmitter.sizeMultiplierAtEndOfLifespan = 0.8
            c.mainEmitter.sizeMultiplierAtEndOfLifespanPower = 10
            c.mainEmitter.sizeVariation = 0.002
            c.mainEmitter.image = .particleDot
            return c
        }

        public static var sparks: ParticleEmitterComponent {
            var c = ParticleEmitterComponent()
            c.birthDirection = .world
            c.emissionDirection = SIMD3(0.5, 1, 0)
            c.emitterShape = .point
            c.emitterShapeSize = SIMD3(repeating: 1)
            c.fieldSimulationSpace = .local
            c.spawnOccasion = .onBirth
            c.spawnVelocityFactor = 0.5
            c.speed = 1
            c.speedVariation = 0.4
            c.timing = .repeating(emit: .init(duration: 0.2, variation: 0.1), idle: .init(duration: 0.4, variation: 0.3))
            c.mainEmitter.acceleration = SIMD3(0, -3, 0)
            c.mainEmitter.billboardMode = .billboard
            c.mainEmitter.birthRate = 1200
            c.mainEmitter.birthRateVariation = 1000
            c.mainEmitter.blendMode = .additive
            c.mainEmitter.color = .evolving(
                start: .random(a: particleColor(1, 1, 1, 1), b: particleColor(1, 1, 1, 1)),
                end: .random(a: particleColor(0.999, 0.986, 0, 1), b: particleColor(1, 1, 1, 1)))
            c.mainEmitter.colorEvolutionPower = 0.2
            c.mainEmitter.lifeSpan = 0.4
            c.mainEmitter.lifeSpanVariation = 0.22
            c.mainEmitter.massVariation = 0.1
            c.mainEmitter.opacityCurve = .gradualFadeInOut
            c.mainEmitter.size = 0.03
            c.mainEmitter.sizeMultiplierAtEndOfLifespanPower = 0.001
            c.mainEmitter.sizeVariation = 0.003
            c.mainEmitter.spreadingAngle = 0.2
            c.mainEmitter.stretchFactor = 12
            c.mainEmitter.image = .particleDot
            c.spawnedEmitter = ParticleEmitter()
            return c
        }
    }
}

/// An sRGB colour, as the presets give them.
func particleColor(_ red: Float, _ green: Float, _ blue: Float, _ alpha: Float) -> RealityColor {
    #if canImport(AppKit) && !targetEnvironment(macCatalyst)
    NSColor(srgbRed: CGFloat(red), green: CGFloat(green), blue: CGFloat(blue), alpha: CGFloat(alpha))
    #elseif canImport(UIKit)
    UIColor(red: CGFloat(red), green: CGFloat(green), blue: CGFloat(blue), alpha: CGFloat(alpha))
    #else
    RealityColor(red: red, green: green, blue: blue, alpha: alpha)
    #endif
}

extension TextureResource {

    /// A white dot fading out to its edge, which the presets' particles show.
    static let particleDot: TextureResource = {
        let size = 32
        var pixels = [UInt8](repeating: 255, count: size * size * 4)
        for y in 0..<size {
            for x in 0..<size {
                let dx = (Float(x) + 0.5) / Float(size) * 2 - 1, dy = (Float(y) + 0.5) / Float(size) * 2 - 1
                let fade = max(0, 1 - (dx * dx + dy * dy).squareRoot())
                pixels[(y * size + x) * 4 + 3] = UInt8((fade * fade * (3 - 2 * fade) * 255).rounded())
            }
        }
        return TextureResource(image: ImageBuffer(width: size, height: size, format: .rgba8, pixels: pixels),
                               semantic: .color)
    }()
}

// MARK: - Simulation

/// One entity's emitter: the particle system its component sets up, and its live particles.
@MainActor
final class ParticleEmitterRuntime {
    weak var entity: Entity?
    let system = ParticleSystem()
    var state: ParticleEmitterState
    /// The spawned emitter's particles, born from the main emitter's, in world space.
    let spawned = ParticleSystem()
    var spawnedState: ParticleEmitterState
    /// Spawned births owed while the main emitter's particles live, and which of them bears the next.
    private var pendingSpawns: Float = 0
    private var nextParent = 0
    var bursts = 0
    var restarts = 0
    private var shapeKey: ShapeKey?

    private struct ShapeKey: Hashable {
        var shape: ParticleEmitterComponent.EmitterShape
        var size: SIMD3<Float>
        var torusInnerRadius: Float
    }

    init(entity: Entity, component: ParticleEmitterComponent) {
        self.entity = entity
        state = Self.state(component, salt: 0)
        spawnedState = Self.state(component, salt: 1)
        bursts = component.burstRequests
        restarts = component.restartRequests
    }

    /// A fresh state, keeping the births and deaths the spawned emitter is born from; the spawned emitter draws its
    /// own random numbers.
    private static func state(_ component: ParticleEmitterComponent, salt: UInt64) -> ParticleEmitterState {
        let state = ParticleEmitterState(seed: component.randomSeed.map { $0 &+ salt &* 0x9E37_79B9 }, generation: 0)
        state.recordsLifeEvents = salt == 0
        return state
    }

    private func reset(_ component: ParticleEmitterComponent) {
        state = Self.state(component, salt: 0)
        spawnedState = Self.state(component, salt: 1)
        pendingSpawns = 0
    }

    /// Moves the particles on, by the component's settings now.
    func advance(_ component: ParticleEmitterComponent, by seconds: Float, world: Matrix4x4) {
        if component.restartRequests != restarts {
            restarts = component.restartRequests
            reset(component)
        }
        switch component.simulationState {
        case .stop:
            if !state.particles.isEmpty || !spawnedState.particles.isEmpty { reset(component) }
            bursts = component.burstRequests
            return
        case .pause:
            return
        case .play:
            break
        }
        configure(component, world: world)
        if component.burstRequests != bursts {
            let requests = Int(truncatingIfNeeded: component.burstRequests &- bursts)
            bursts = component.burstRequests
            let variation = component.burstCountVariation
            for _ in 0..<max(requests, 0) {
                let count = component.burstCount + (variation > 0 ? Int.random(in: -variation...variation) : 0)
                system.burst(state, count: count, emitter: world)
            }
        }
        if !component.isEmitting { system.birthRate = 0; system.birthRateVariation = 0 }
        system.advance(state, by: seconds, emitter: world)
        spawn(component, by: seconds, world: world)
    }

    /// Bears the spawned emitter's particles from the main emitter's, and moves them on.
    private func spawn(_ component: ParticleEmitterComponent, by seconds: Float, world: Matrix4x4) {
        let (born, died) = state.takeLifeEvents()
        guard let emitter = component.spawnedEmitter else {
            if !spawnedState.particles.isEmpty { spawnedState = Self.state(component, salt: 1) }
            pendingSpawns = 0
            return
        }
        Self.apply(emitter, to: spawned)
        spawned.fieldSpace = system.fieldSpace
        spawned.emitterShape = nil
        spawned.birthDirection = .random
        spawned.velocity = component.spawnSpreadFactor
        spawned.velocityVariation = component.spawnSpreadFactorVariation * 2
        spawned.isLocal = false
        spawned.loops = true
        spawned.warmupDuration = 0
        spawned.idleDuration = 0
        // Its births are the main emitter's particles'.
        let rate = emitter.birthRate, rateVariation = emitter.birthRateVariation
        spawned.birthRate = 0
        spawned.birthRateVariation = 0

        func bear(_ count: Int, from parent: ParticleSystem.Particle) {
            let local = system.isLocal
            let position = local ? world.transformPoint(parent.position) : parent.position
            let velocity = local ? world.transformDirection(parent.velocity) : parent.velocity
            spawned.burst(spawnedState, count: count, emitter: Matrix4x4(translation: position),
                          velocity: velocity * component.spawnVelocityFactor,
                          color: component.spawnInheritsParentColor ? parent.color : nil)
        }
        func burstCount() -> Int {
            max(Int((rate + (rateVariation > 0 ? Float.random(in: -rateVariation...rateVariation) : 0)).rounded()), 0)
        }
        switch component.spawnOccasion {
        case .onBirth:
            for parent in born { bear(burstCount(), from: parent) }
        case .onDeath:
            for parent in died { bear(burstCount(), from: parent) }
        case .onUpdate:
            let parents = state.particles
            pendingSpawns += max(rate, 0) * seconds * Float(parents.count)
            while pendingSpawns >= 1, !parents.isEmpty {
                pendingSpawns -= 1
                nextParent = (nextParent + 1) % parents.count
                bear(1, from: parents[nextParent])
            }
            if parents.isEmpty { pendingSpawns = 0 }
        }
        // Births come only from bursts, which say where; the entity places the fields and free axes.
        spawned.advance(spawnedState, by: seconds, emitter: world)
    }

    /// The particles as quads facing a view, in world space, each set with what it's drawn with: the main emitter's
    /// and the spawned emitter's.
    func meshes(view: Matrix4x4) -> [(SceneCore.MeshBuffer, MaterialDescriptor)] {
        guard let entity else { return [] }
        var meshes: [(SceneCore.MeshBuffer, MaterialDescriptor)] = []
        if let mesh = system.mesh(of: state.particles, emitter: entity.worldMatrix, view: view) {
            meshes.append((mesh, system.material))
        }
        if let mesh = spawned.mesh(of: spawnedState.particles, emitter: entity.worldMatrix, view: view) {
            meshes.append((mesh, spawned.material))
        }
        return meshes
    }

    private func configure(_ component: ParticleEmitterComponent, world: Matrix4x4) {
        let emitter = component.mainEmitter

        let key = ShapeKey(shape: component.emitterShape, size: component.emitterShapeSize,
                           torusInnerRadius: component.torusInnerRadius)
        if key != shapeKey {
            shapeKey = key
            system.emitterShape = Self.shape(key)
        }
        switch component.birthLocation {
        case .surface: system.birthLocation = .surface
        case .volume: system.birthLocation = .volume
        case .vertices: system.birthLocation = .vertex
        }
        switch component.birthDirection {
        case .normal:
            system.birthDirection = .surfaceNormal
            system.emittingDirection = component.emissionDirection
        case .local:
            system.birthDirection = .constant
            system.emittingDirection = component.emissionDirection
        case .world:
            // The system turns the direction by the emitter's transform; undo that.
            system.birthDirection = .constant
            system.emittingDirection = (world.inverted ?? .identity).transformDirection(component.emissionDirection)
        }
        if component.emissionDirection == .zero, component.birthDirection != .normal { system.birthDirection = .random }
        system.velocity = component.speed
        system.velocityVariation = component.speedVariation * 2
        system.isLocal = component.particlesInheritTransform
        system.fieldSpace = component.fieldSimulationSpace == .local ? .emitter : .world

        switch component.timing {
        case .once(let warmUp, let emit):
            system.loops = false
            system.warmupDuration = Float(warmUp ?? 0)
            system.emissionDuration = Float(emit.duration)
            system.emissionDurationVariation = Float(emit.variation ?? 0) * 2
            system.idleDuration = 0
            system.idleDurationVariation = 0
        case .repeating(let warmUp, let emit, let idle):
            system.loops = true
            system.warmupDuration = Float(warmUp ?? 0)
            system.emissionDuration = Float(emit.duration)
            system.emissionDurationVariation = Float(emit.variation ?? 0) * 2
            system.idleDuration = Float(idle?.duration ?? 0)
            system.idleDurationVariation = Float(idle?.variation ?? 0) * 2
        }
        Self.apply(emitter, to: system)
    }

    /// An emitter's own settings, on a system: its births, motion, look and curves.
    static func apply(_ emitter: ParticleEmitterComponent.ParticleEmitter, to system: ParticleSystem) {
        let degrees = Float(180) / .pi
        system.birthRate = emitter.birthRate
        system.birthRateVariation = emitter.birthRateVariation * 2
        system.dampingFactor = emitter.dampingFactor
        system.acceleration = emitter.acceleration
        system.spreadingAngle = emitter.spreadingAngle * degrees
        system.size = emitter.size
        system.sizeVariation = emitter.sizeVariation * 2
        system.lifeSpan = Float(emitter.lifeSpan)
        system.lifeSpanVariation = Float(emitter.lifeSpanVariation) * 2
        system.angle = emitter.angle * degrees
        system.angleVariation = emitter.angleVariation * 2 * degrees
        system.angularVelocity = emitter.angularSpeed * degrees
        system.angularVelocityVariation = emitter.angularSpeedVariation * 2 * degrees
        system.stretchFactor = emitter.stretchFactor
        system.mass = emitter.mass
        system.massVariation = emitter.massVariation * 2
        system.attractionStrength = emitter.attractionStrength
        system.attractionCenter = emitter.attractionCenter
        system.vortexStrength = emitter.vortexStrength
        system.vortexDirection = emitter.vortexDirection
        system.noiseStrength = emitter.noiseStrength
        system.noiseScale = emitter.noiseScale
        system.noiseAnimationSpeed = emitter.noiseAnimationSpeed
        switch emitter.billboardMode {
        case .billboard: system.orientation = .billboardScreenAligned
        case .billboardYAligned: system.orientation = .billboardYAligned
        case .free(let axis, let variation):
            system.orientation = .free
            system.freeAxis = axis
            system.freeAxisVariation = max(variation, 0) * degrees
        }
        switch emitter.sortOrder {
        case .increasingDepth, .decreasingDepth: system.sortingMode = .projectedDepth
        case .increasingAge: system.sortingMode = .youngestFirst
        case .decreasingAge: system.sortingMode = .oldestFirst
        case .increasingID, .decreasingID, .unsorted: system.sortingMode = .none
        }
        switch emitter.blendMode {
        case .alpha: system.blendMode = .alpha
        case .additive: system.blendMode = .add
        case .opaque: system.blendMode = .replace
        }
        system.isLightingEnabled = emitter.isLightingEnabled
        system.image = emitter.image.map { .texture(.image($0.image)) }
        let sequence = emitter.imageSequence ?? ParticleEmitterComponent.ParticleEmitter.ImageSequence()
        system.imageSequenceRowCount = sequence.rowCount
        system.imageSequenceColumnCount = sequence.columnCount
        system.imageSequenceInitialFrame = Float(sequence.initialFrame)
        system.imageSequenceInitialFrameVariation = Float(sequence.initialFrameVariation) * 2
        system.imageSequenceFrameRate = sequence.frameRate
        system.imageSequenceFrameRateVariation = sequence.frameRateVariation * 2
        switch sequence.animationMode {
        case .playOnce: system.imageSequenceAnimationMode = .playOnce
        case .looping: system.imageSequenceAnimationMode = .looping
        case .autoReverse: system.imageSequenceAnimationMode = .autoReverse
        }

        var curves: [ParticleSystem.Property: ParticleSystem.Curve] = [:]
        let (base, spread, end) = Self.colors(emitter.color)
        system.color = base
        system.colorVariation = spread
        if let end {
            // An evolving colour runs between the midpoints of its ends, by its life to the evolution's power.
            let power = max(emitter.colorEvolutionPower, 0.001)
            if power == 1 {
                curves[.color] = ParticleSystem.Curve(keyTimes: [0, 1], values: [base, end])
            } else {
                let times: [Float] = (0...16).map { Float($0) / 16 }
                curves[.color] = ParticleSystem.Curve(keyTimes: times, values: times.map {
                    base + (end - base) * Elementary.pow($0, power)
                })
            }
        }
        if let opacity = Self.opacity(emitter.opacityCurve) { curves[.opacity] = opacity }
        if emitter.sizeMultiplierAtEndOfLifespan != 1 {
            let times: [Float] = [0, 0.25, 0.5, 0.75, 1]
            let power = max(emitter.sizeMultiplierAtEndOfLifespanPower, 0.001)
            let scale = emitter.sizeMultiplierAtEndOfLifespan
            curves[.size] = ParticleSystem.Curve(keyTimes: times, scalars: times.map {
                1 + (scale - 1) * Elementary.pow($0, power)
            })
        }
        system.curves = curves
    }

    /// The colour at birth, how far it may stray, and the colour at death when it evolves.
    private static func colors(_ color: ParticleEmitterComponent.ParticleEmitter.ParticleColor)
        -> (SIMD4<Float>, SIMD4<Float>, SIMD4<Float>?) {
        func value(_ value: ParticleEmitterComponent.ParticleEmitter.ParticleColor.ColorValue) -> (SIMD4<Float>, SIMD4<Float>) {
            switch value {
            case .single(let c): return (c.linearRGBA, .zero)
            case .random(let a, let b):
                let a = a.linearRGBA, b = b.linearRGBA
                return ((a + b) / 2, SIMD4(abs(a.x - b.x), abs(a.y - b.y), abs(a.z - b.z), abs(a.w - b.w)))
            }
        }
        switch color {
        case .constant(let c):
            let (base, spread) = value(c)
            return (base, spread, nil)
        case .evolving(let start, let end):
            let (base, spread) = value(start)
            return (base, spread, value(end).0)
        }
    }

    private static func opacity(_ curve: ParticleEmitterComponent.ParticleEmitter.OpacityCurve) -> ParticleSystem.Curve? {
        switch curve {
        case .constant: nil
        case .linearFadeOut: ParticleSystem.Curve(keyTimes: [0, 1], scalars: [1, 0])
        case .linearFadeIn: ParticleSystem.Curve(keyTimes: [0, 1], scalars: [0, 1])
        case .gradualFadeInOut: ParticleSystem.Curve(keyTimes: [0, 0.5, 1], scalars: [0, 1, 0])
        case .quickFadeInOut: ParticleSystem.Curve(keyTimes: [0, 0.1, 0.9, 1], scalars: [0, 1, 1, 0])
        case .easeFadeIn: ParticleSystem.Curve(keyTimes: [0, 0.25, 0.5, 0.75, 1], scalars: [0, 0.06, 0.25, 0.56, 1])
        case .easeFadeOut: ParticleSystem.Curve(keyTimes: [0, 0.25, 0.5, 0.75, 1], scalars: [1, 0.56, 0.25, 0.06, 0])
        }
    }

    /// The shape particles are born on, its extents the component's size; nil for a point.
    private static func shape(_ key: ShapeKey) -> SceneCore.MeshBuffer? {
        let s = key.size
        let primitive: Primitive
        switch key.shape {
        case .point: return nil
        case .plane: primitive = .floor(width: s.x, length: s.z)
        case .box: primitive = .box(width: s.x, height: s.y, length: s.z)
        case .sphere: primitive = .sphere(radius: s.x / 2, segmentCount: 16)
        case .cone: primitive = .cone(topRadius: 0, bottomRadius: s.x / 2, height: s.y, radialSegmentCount: 16)
        case .cylinder: primitive = .cylinder(radius: s.x / 2, height: s.y, radialSegmentCount: 16)
        case .torus:
            let ring = s.x / 2
            primitive = .torus(ringRadius: ring, pipeRadius: max(ring * min(key.torusInnerRadius, 1), 0.0001),
                               ringSegmentCount: 24, pipeSegmentCount: 8)
        }
        return primitive.makeMesh()
    }
}

extension Scene {

    /// Moves every active emitter's particles on, from where its entity is now.
    func advanceParticles(by seconds: Float) {
        var seen: Set<ObjectIdentifier> = []
        for entity in performQuery(EntityQuery(where: .has(ParticleEmitterComponent.self))) where entity.isActive {
            guard let component = entity.components[ParticleEmitterComponent.self] else { continue }
            let key = ObjectIdentifier(entity)
            seen.insert(key)
            let runtime = particleEmitters[key] ?? ParticleEmitterRuntime(entity: entity, component: component)
            particleEmitters[key] = runtime
            runtime.advance(component, by: seconds, world: entity.worldMatrix)
        }
        // Emitters whose entity left, was disabled or lost its component start again when they're back.
        particleEmitters = particleEmitters.filter { seen.contains($0.key) }
    }
}

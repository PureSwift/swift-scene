#if os(macOS) || os(iOS) || os(visionOS)
import Foundation
import RealityKit
import SceneCore
import SceneReality
import SceneRealityPhysics

@available(macOS 15, iOS 18, macCatalyst 18, visionOS 2, *)
extension AppleEntityCopier {

    // MARK: Lights and cameras

    mutating func copyLights(_ source: RealityKit.Entity, to entity: SceneReality.Entity) {
        if let light = source.components[RealityKit.DirectionalLightComponent.self] {
            entity.components.set(SceneReality.DirectionalLightComponent(color: light.color, intensity: light.intensity))
        }
        if let shadow = source.components[RealityKit.DirectionalLightComponent.Shadow.self] {
            var copy = SceneReality.DirectionalLightComponent.Shadow()
            copy.depthBias = shadow.depthBias
            switch shadow.shadowProjection {
            case .automatic(let distance): copy.shadowProjection = .automatic(maximumDistance: distance)
            case .fixed(let near, let far, let scale): copy.shadowProjection = .fixed(zNear: near, zFar: far, orthographicScale: scale)
            @unknown default: break
            }
            entity.components.set(copy)
        }
        if let light = source.components[RealityKit.PointLightComponent.self] {
            entity.components.set(SceneReality.PointLightComponent(
                color: light.color, intensity: light.intensity, attenuationRadius: light.attenuationRadius,
                attenuationFalloffExponent: light.attenuationFalloffExponent))
        }
        if let light = source.components[RealityKit.SpotLightComponent.self] {
            var copy = SceneReality.SpotLightComponent(
                color: light.color, intensity: light.intensity, innerAngleInDegrees: light.innerAngleInDegrees,
                outerAngleInDegrees: light.outerAngleInDegrees, attenuationRadius: light.attenuationRadius)
            copy.attenuationFalloffExponent = light.attenuationFalloffExponent
            entity.components.set(copy)
        }
        if source.components.has(RealityKit.SpotLightComponent.Shadow.self) {
            entity.components.set(SceneReality.SpotLightComponent.Shadow())
        }
        if let camera = source.components[RealityKit.PerspectiveCameraComponent.self] {
            var copy = SceneReality.PerspectiveCameraComponent(near: camera.near, far: camera.far, fieldOfViewInDegrees: camera.fieldOfViewInDegrees)
            copy.fieldOfViewOrientation = camera.fieldOfViewOrientation == .horizontal ? .horizontal : .vertical
            entity.components.set(copy)
        }
        if let camera = source.components[RealityKit.OrthographicCameraComponent.self] {
            var copy = SceneReality.OrthographicCameraComponent()
            copy.near = camera.near
            copy.far = camera.far
            copy.scale = camera.scale
            copy.scaleDirection = camera.scaleDirection == .horizontal ? .horizontal : .vertical
            entity.components.set(copy)
        }
    }

    // MARK: Physics

    mutating func copyPhysics(_ source: RealityKit.Entity, to entity: SceneReality.Entity) {
        if let collision = source.components[RealityKit.CollisionComponent.self] {
            var copy = SceneRealityPhysics.CollisionComponent(
                shapes: collision.shapes.map { shape($0) }, mode: collision.mode == .trigger ? .trigger : collision.mode == .colliding ? .colliding : .default,
                filter: Self.filter(collision.filter))
            copy.collisionOptions = .init(rawValue: collision.collisionOptions.rawValue)
            entity.components.set(copy)
        }
        if let body = source.components[RealityKit.PhysicsBodyComponent.self] {
            let mode: SceneRealityPhysics.PhysicsBodyMode = switch body.mode {
            case .static: .static
            case .kinematic: .kinematic
            default: .dynamic
            }
            let mass = body.massProperties, material = body.material
            var copy = SceneRealityPhysics.PhysicsBodyComponent(
                massProperties: .init(mass: mass.mass, inertia: mass.inertia, centerOfMass: mass.centerOfMass),
                material: .generate(staticFriction: material.__staticFriction, dynamicFriction: material.__dynamicFriction,
                                    restitution: material.__restitution),
                mode: mode)
            copy.isTranslationLocked = body.isTranslationLocked
            copy.isRotationLocked = body.isRotationLocked
            copy.isContinuousCollisionDetectionEnabled = body.isContinuousCollisionDetectionEnabled
            copy.isAffectedByGravity = body.isAffectedByGravity
            copy.linearDamping = body.linearDamping
            copy.angularDamping = body.angularDamping
            entity.components.set(copy)
        }
        if let motion = source.components[RealityKit.PhysicsMotionComponent.self] {
            entity.components.set(SceneRealityPhysics.PhysicsMotionComponent(linearVelocity: motion.linearVelocity, angularVelocity: motion.angularVelocity))
        }
        if let simulation = source.components[RealityKit.PhysicsSimulationComponent.self] {
            var copy = SceneRealityPhysics.PhysicsSimulationComponent()
            copy.gravity = simulation.gravity
            copy.collisionOptions = .init(rawValue: simulation.collisionOptions.rawValue)
            copy.solverIterations = .init(positionIterations: simulation.solverIterations.positionIterations,
                                          velocityIterations: simulation.solverIterations.velocityIterations)
            entity.components.set(copy)
        }
        if let character = source.components[RealityKit.CharacterControllerComponent.self] {
            entity.components.set(SceneRealityPhysics.CharacterControllerComponent(
                radius: character.radius, height: character.height, skinWidth: character.skinWidth, slopeLimit: character.slopeLimit,
                stepLimit: character.stepLimit, upVector: character.upVector, collisionFilter: Self.filter(character.collisionFilter)))
        }
    }

    private static func filter(_ value: RealityKit.CollisionFilter) -> SceneRealityPhysics.CollisionFilter {
        .init(group: .init(rawValue: value.group.rawValue), mask: .init(rawValue: value.mask.rawValue))
    }

    // MARK: The rest

    mutating func copyRest(_ source: RealityKit.Entity, to entity: SceneReality.Entity) {
        if let opacity = source.components[RealityKit.OpacityComponent.self] {
            entity.components.set(SceneReality.OpacityComponent(opacity: opacity.opacity))
        }
        if let shadow = source.components[RealityKit.GroundingShadowComponent.self] {
            entity.components.set(SceneReality.GroundingShadowComponent(castsShadow: shadow.castsShadow, receivesShadow: shadow.receivesShadow))
        }
        if let target = source.components[RealityKit.InputTargetComponent.self] {
            var copy = SceneReality.InputTargetComponent(allowedInputTypes: .init(rawValue: target.allowedInputTypes.rawValue))
            copy.isEnabled = target.isEnabled
            entity.components.set(copy)
        }
        if let billboard = source.components[RealityKit.BillboardComponent.self] {
            var copy = SceneReality.BillboardComponent()
            copy.blendFactor = billboard.blendFactor
            entity.components.set(copy)
        }
        if let own = source.components[RealityKit.AccessibilityComponent.self] {
            var copy = SceneReality.AccessibilityComponent()
            copy.isAccessibilityElement = own.isAccessibilityElement
            copy.label = own.label
            copy.value = own.value
            copy.systemActions = .init(rawValue: UInt8(truncatingIfNeeded: own.systemActions.rawValue))
            copy.customActions = own.customActions
            entity.components.set(copy)
        }
        if let anchoring = source.components[RealityKit.AnchoringComponent.self], let target = Self.anchor(anchoring.target) {
            entity.components.set(SceneReality.AnchoringComponent(target))
        }
        if let particles = source.components[RealityKit.ParticleEmitterComponent.self] { entity.components.set(emitter(particles)) }
    }

    /// Where an entity's anchored, but for what only a headset or a phone's camera finds.
    static func anchor(_ target: RealityKit.AnchoringComponent.Target) -> SceneReality.AnchoringComponent.Target? {
        switch target {
        case .world(let transform): .world(transform: transform)
        #if !os(macOS)
        case .plane(let alignment, let classification, let bounds):
            .plane(.init(rawValue: alignment.rawValue), classification: .init(rawValue: classification.rawValue), minimumBounds: bounds)
        case .image(let group, let name): .image(group: group, name: name)
        #endif
        #if os(visionOS)
        case .head: .head
        #endif
        default: nil
        }
    }

    // MARK: Particles

    private mutating func emitter(_ source: RealityKit.ParticleEmitterComponent) -> SceneReality.ParticleEmitterComponent {
        var copy = SceneReality.ParticleEmitterComponent()
        copy.emitterShape = Self.mirrored(source.emitterShape) ?? copy.emitterShape
        copy.birthLocation = Self.mirrored(source.birthLocation) ?? copy.birthLocation
        copy.birthDirection = Self.mirrored(source.birthDirection) ?? copy.birthDirection
        copy.emitterShapeSize = source.emitterShapeSize
        copy.speed = source.speed
        copy.speedVariation = source.speedVariation
        copy.emissionDirection = source.emissionDirection
        copy.radialAmount = source.radialAmount
        copy.torusInnerRadius = source.torusInnerRadius
        copy.spawnOccasion = Self.mirrored(source.spawnOccasion) ?? copy.spawnOccasion
        copy.spawnVelocityFactor = source.spawnVelocityFactor
        copy.spawnSpreadFactor = source.spawnSpreadFactor
        copy.spawnSpreadFactorVariation = source.spawnSpreadFactorVariation
        copy.spawnInheritsParentColor = source.spawnInheritsParentColor
        copy.simulationState = Self.mirrored(source.simulationState) ?? copy.simulationState
        copy.particlesInheritTransform = source.particlesInheritTransform
        copy.fieldSimulationSpace = Self.mirrored(source.fieldSimulationSpace) ?? copy.fieldSimulationSpace
        copy.isEmitting = source.isEmitting
        copy.burstCount = source.burstCount
        copy.burstCountVariation = source.burstCountVariation
        copy.timing = Self.mirrored(source.timing) ?? copy.timing
        copy.mainEmitter = emitter(source.mainEmitter)
        copy.spawnedEmitter = source.spawnedEmitter.map { emitter($0) }
        return copy
    }

    private mutating func emitter(_ source: RealityKit.ParticleEmitterComponent.ParticleEmitter) -> SceneReality.ParticleEmitterComponent.ParticleEmitter {
        typealias Theirs = RealityKit.ParticleEmitterComponent.ParticleEmitter
        typealias Ours = SceneReality.ParticleEmitterComponent.ParticleEmitter
        func color(_ value: Theirs.ParticleColor.ColorValue) -> Ours.ParticleColor.ColorValue {
            switch value {
            case .single(let color): .single(color)
            case .random(let a, let b): .random(a: a, b: b)
            @unknown default: .single(.white)
            }
        }
        var copy = Ours()
        copy.birthRate = source.birthRate
        copy.birthRateVariation = source.birthRateVariation
        copy.dampingFactor = source.dampingFactor
        copy.acceleration = source.acceleration
        copy.spreadingAngle = source.spreadingAngle
        copy.size = source.size
        copy.sizeVariation = source.sizeVariation
        copy.billboardMode = Self.mirrored(source.billboardMode) ?? copy.billboardMode
        copy.mass = source.mass
        copy.massVariation = source.massVariation
        copy.lifeSpan = source.lifeSpan
        copy.lifeSpanVariation = source.lifeSpanVariation
        copy.angle = source.angle
        copy.angleVariation = source.angleVariation
        copy.angularSpeed = source.angularSpeed
        copy.angularSpeedVariation = source.angularSpeedVariation
        copy.opacityCurve = Self.mirrored(source.opacityCurve) ?? copy.opacityCurve
        copy.sizeMultiplierAtEndOfLifespan = source.sizeMultiplierAtEndOfLifespan
        copy.sizeMultiplierAtEndOfLifespanPower = source.sizeMultiplierAtEndOfLifespanPower
        copy.colorEvolutionPower = source.colorEvolutionPower
        copy.noiseStrength = source.noiseStrength
        copy.noiseScale = source.noiseScale
        copy.noiseAnimationSpeed = source.noiseAnimationSpeed
        copy.attractionStrength = source.attractionStrength
        copy.attractionCenter = source.attractionCenter
        copy.vortexStrength = source.vortexStrength
        copy.vortexDirection = source.vortexDirection
        copy.isLightingEnabled = source.isLightingEnabled
        copy.stretchFactor = source.stretchFactor
        copy.sortOrder = Self.mirrored(source.sortOrder) ?? copy.sortOrder
        copy.blendMode = Self.mirrored(source.blendMode) ?? copy.blendMode
        copy.image = source.image.flatMap { texture($0) }
        copy.imageSequence = source.imageSequence.flatMap { Self.mirrored($0) }
        switch source.color {
        case .constant(let value): copy.color = .constant(color(value))
        case .evolving(let start, let end): copy.color = .evolving(start: color(start), end: color(end))
        @unknown default: break
        }
        return copy
    }
}
#endif

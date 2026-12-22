#if canImport(SceneReality)
import Foundation
import SceneReality
#else
import Foundation
import RealityKit
#endif

/// The particle emitter's defaults, and its presets'.
@MainActor
enum ParticleScenarios {
    static func run() -> Observations {
        var o = Observations()
        o.group("default") { record(ParticleEmitterComponent(), &$0) }
        o.group("fireworks") { record(.Presets.fireworks, &$0) }
        o.group("impact") { record(.Presets.impact, &$0) }
        o.group("magic") { record(.Presets.magic, &$0) }
        o.group("rain") { record(.Presets.rain, &$0) }
        o.group("snow") { record(.Presets.snow, &$0) }
        o.group("sparks") { record(.Presets.sparks, &$0) }
        o.group("burst") { o in
            var emitter = ParticleEmitterComponent()
            emitter.burst()
            o.record("isEmitting", emitter.isEmitting)
            o.record("simulationState", emitter.simulationState)
        }
        return o
    }

    static func record(_ component: ParticleEmitterComponent, _ o: inout Observations) {
        o.record("emitterShape", component.emitterShape)
        o.record("birthLocation", component.birthLocation)
        o.record("birthDirection", component.birthDirection)
        o.record("emitterShapeSize", component.emitterShapeSize)
        o.record("speed", component.speed)
        o.record("speedVariation", component.speedVariation)
        o.record("emissionDirection", component.emissionDirection)
        o.record("radialAmount", component.radialAmount)
        o.record("torusInnerRadius", component.torusInnerRadius)
        o.record("spawnOccasion", component.spawnOccasion)
        o.record("spawnVelocityFactor", component.spawnVelocityFactor)
        o.record("spawnSpreadFactor", component.spawnSpreadFactor)
        o.record("spawnSpreadFactorVariation", component.spawnSpreadFactorVariation)
        o.record("spawnInheritsParentColor", component.spawnInheritsParentColor)
        o.record("simulationState", component.simulationState)
        o.record("particlesInheritTransform", component.particlesInheritTransform)
        o.record("fieldSimulationSpace", component.fieldSimulationSpace)
        o.record("isEmitting", component.isEmitting)
        o.record("burstCount", component.burstCount)
        o.record("burstCountVariation", component.burstCountVariation)
        o.record("hasSpawnedEmitter", component.spawnedEmitter != nil)
        o.record("timing", timing(component.timing))
        o.group("main") { record(component.mainEmitter, &$0) }
        if let spawned = component.spawnedEmitter { o.group("spawned") { record(spawned, &$0) } }
    }

    static func record(_ emitter: ParticleEmitterComponent.ParticleEmitter, _ o: inout Observations) {
        o.record("birthRate", emitter.birthRate)
        o.record("birthRateVariation", emitter.birthRateVariation)
        o.record("dampingFactor", emitter.dampingFactor)
        o.record("acceleration", emitter.acceleration)
        o.record("spreadingAngle", emitter.spreadingAngle)
        o.record("size", emitter.size)
        o.record("sizeVariation", emitter.sizeVariation)
        o.record("billboardMode", emitter.billboardMode)
        o.record("mass", emitter.mass)
        o.record("massVariation", emitter.massVariation)
        o.record("lifeSpan", Float(emitter.lifeSpan))
        o.record("lifeSpanVariation", Float(emitter.lifeSpanVariation))
        o.record("angle", emitter.angle)
        o.record("angleVariation", emitter.angleVariation)
        o.record("angularSpeed", emitter.angularSpeed)
        o.record("angularSpeedVariation", emitter.angularSpeedVariation)
        o.record("opacityCurve", emitter.opacityCurve)
        o.record("sizeMultiplierAtEndOfLifespan", emitter.sizeMultiplierAtEndOfLifespan)
        o.record("sizeMultiplierAtEndOfLifespanPower", emitter.sizeMultiplierAtEndOfLifespanPower)
        o.record("colorEvolutionPower", emitter.colorEvolutionPower)
        o.record("noiseStrength", emitter.noiseStrength)
        o.record("noiseScale", emitter.noiseScale)
        o.record("noiseAnimationSpeed", emitter.noiseAnimationSpeed)
        o.record("attractionStrength", emitter.attractionStrength)
        o.record("attractionCenter", emitter.attractionCenter)
        o.record("vortexStrength", emitter.vortexStrength)
        o.record("vortexDirection", emitter.vortexDirection)
        o.record("isLightingEnabled", emitter.isLightingEnabled)
        o.record("stretchFactor", emitter.stretchFactor)
        o.record("sortOrder", emitter.sortOrder)
        o.record("blendMode", emitter.blendMode)
        o.record("hasImage", emitter.image != nil)
        o.record("hasImageSequence", emitter.imageSequence != nil)
        if let sequence = emitter.imageSequence {
            o.group("sequence") { o in
                o.record("rowCount", sequence.rowCount)
                o.record("columnCount", sequence.columnCount)
                o.record("initialFrame", sequence.initialFrame)
                o.record("initialFrameVariation", sequence.initialFrameVariation)
                o.record("frameRate", sequence.frameRate)
                o.record("frameRateVariation", sequence.frameRateVariation)
                o.record("animationMode", sequence.animationMode)
            }
        }
        o.record("color", color(emitter.color))
    }

    /// The timing's case and durations, as text that doesn't depend on how either library prints it.
    static func timing(_ timing: ParticleEmitterComponent.Timing) -> String {
        func duration(_ d: ParticleEmitterComponent.Timing.VariableDuration?) -> String {
            guard let d else { return "nil" }
            return "\(Observations.text(Float(d.duration)))±\(d.variation.map { Observations.text(Float($0)) } ?? "nil")"
        }
        func time(_ t: TimeInterval?) -> String { t.map { Observations.text(Float($0)) } ?? "nil" }
        switch timing {
        case .once(let warmUp, let emit): return "once(\(time(warmUp)), \(duration(emit)))"
        case .repeating(let warmUp, let emit, let idle): return "repeating(\(time(warmUp)), \(duration(emit)), \(duration(idle)))"
        @unknown default: return "unknown"
        }
    }

    /// The colour's case and its sRGB components.
    static func color(_ color: ParticleEmitterComponent.ParticleEmitter.ParticleColor) -> String {
        func rgba(_ c: ParticleEmitterComponent.ParticleEmitter.Color) -> String {
            #if canImport(AppKit)
            let s = c.usingColorSpace(.sRGB) ?? c
            let (r, g, b, a) = (s.redComponent, s.greenComponent, s.blueComponent, s.alphaComponent)
            #else
            let (r, g, b, a) = (c.red, c.green, c.blue, c.alpha)
            #endif
            return [r, g, b, a].map { Observations.text(Float($0)) }.joined(separator: " ")
        }
        func value(_ v: ParticleEmitterComponent.ParticleEmitter.ParticleColor.ColorValue) -> String {
            switch v {
            case .single(let c): return "single(\(rgba(c)))"
            case .random(let a, let b): return "random(\(rgba(a)), \(rgba(b)))"
            @unknown default: return "unknown"
            }
        }
        switch color {
        case .constant(let v): return "constant(\(value(v)))"
        case .evolving(let start, let end): return "evolving(\(value(start)), \(value(end)))"
        @unknown default: return "unknown"
        }
    }
}

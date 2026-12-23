import Foundation
import SceneCore

// Emitters are written as RealityKit writes them, so each reads what the other wrote. Images aren't written, as in
// RealityKit's, and neither are the collisions it writes but doesn't use here.

/// Writes and reads by name, as the keys are RealityKit's own.
private struct Key: CodingKey, ExpressibleByStringLiteral {
    let stringValue: String
    var intValue: Int? { nil }
    init(stringValue: String) { self.stringValue = stringValue }
    init(stringLiteral value: String) { stringValue = value }
    init?(intValue: Int) { nil }
}

extension ParticleEmitterComponent: Codable {

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: Key.self)
        self.init()
        func read<T: Decodable>(_ key: Key, _ value: inout T) throws { value = try values.decode(T.self, forKey: key) }
        try read("emitterShape", &emitterShape)
        try read("birthLocation", &birthLocation)
        try read("birthDirection", &birthDirection)
        try read("emitterShapeSize", &emitterShapeSize)
        try read("speed", &speed)
        try read("speedVariation", &speedVariation)
        try read("emissionDirection", &emissionDirection)
        try read("radialAmount", &radialAmount)
        try read("torusInnerRadius", &torusInnerRadius)
        try read("spawnOccasion", &spawnOccasion)
        try read("spawnVelocityFactor", &spawnVelocityFactor)
        try read("spawnSpreadFactor", &spawnSpreadFactor)
        try read("spawnSpreadFactorVariation", &spawnSpreadFactorVariation)
        try read("spawnInheritsParentColor", &spawnInheritsParentColor)
        try read("simulationState", &simulationState)
        try read("particlesInheritTransform", &particlesInheritTransform)
        try read("fieldSimulationSpace", &fieldSimulationSpace)
        try read("isEmitting", &isEmitting)
        try read("burstCount", &burstCount)
        try read("burstCountVariation", &burstCountVariation)
        try read("burstRestartCount", &burstRequests)
        try read("restartCount", &restartRequests)
        try read("mainEmitter", &mainEmitter)
        spawnedEmitter = try values.decodeIfPresent(ParticleEmitter.self, forKey: "spawnedEmitter")

        func duration(_ key: Key, _ variation: Key) throws -> Timing.VariableDuration {
            let varies = try values.decode(TimeInterval.self, forKey: variation)
            return Timing.VariableDuration(duration: try values.decode(TimeInterval.self, forKey: key),
                                           variation: varies == 0 ? nil : varies)
        }
        let emit = try duration("emissionDuration", "emissionDurationVariation")
        let idle = try duration("idleDuration", "idleDurationVariation")
        let warmUp = try values.decode(TimeInterval.self, forKey: "warmupDuration")
        let begins = warmUp == 0 ? nil : warmUp
        timing = try values.decode(Bool.self, forKey: "shouldLoop")
            ? .repeating(warmUp: begins, emit: emit, idle: idle.duration == 0 && idle.variation == nil ? nil : idle)
            : .once(warmUp: begins, emit: emit)
    }

    public func encode(to encoder: any Encoder) throws {
        var values = encoder.container(keyedBy: Key.self)
        try values.encode(emitterShape, forKey: "emitterShape")
        try values.encode(birthLocation, forKey: "birthLocation")
        try values.encode(birthDirection, forKey: "birthDirection")
        try values.encode(emitterShapeSize, forKey: "emitterShapeSize")
        try values.encode(speed, forKey: "speed")
        try values.encode(speedVariation, forKey: "speedVariation")
        try values.encode(emissionDirection, forKey: "emissionDirection")
        try values.encode(radialAmount, forKey: "radialAmount")
        try values.encode(torusInnerRadius, forKey: "torusInnerRadius")
        try values.encode(spawnOccasion, forKey: "spawnOccasion")
        try values.encode(spawnVelocityFactor, forKey: "spawnVelocityFactor")
        try values.encode(spawnSpreadFactor, forKey: "spawnSpreadFactor")
        try values.encode(spawnSpreadFactorVariation, forKey: "spawnSpreadFactorVariation")
        try values.encode(spawnInheritsParentColor, forKey: "spawnInheritsParentColor")
        try values.encode(simulationState, forKey: "simulationState")
        try values.encode(particlesInheritTransform, forKey: "particlesInheritTransform")
        try values.encode(fieldSimulationSpace, forKey: "fieldSimulationSpace")
        try values.encode(isEmitting, forKey: "isEmitting")
        try values.encode(burstCount, forKey: "burstCount")
        try values.encode(burstCountVariation, forKey: "burstCountVariation")
        try values.encode(burstRequests, forKey: "burstRestartCount")
        try values.encode(restartRequests, forKey: "restartCount")
        try values.encode(mainEmitter, forKey: "mainEmitter")
        try values.encodeIfPresent(spawnedEmitter, forKey: "spawnedEmitter")
        try values.encode(spawnedEmitter != nil, forKey: "isSpawningEnabled")

        let (warmUp, emit, idle, loops): (TimeInterval?, Timing.VariableDuration, Timing.VariableDuration?, Bool)
        switch timing {
        case .once(let before, let emitting): (warmUp, emit, idle, loops) = (before, emitting, nil, false)
        case .repeating(let before, let emitting, let resting): (warmUp, emit, idle, loops) = (before, emitting, resting, true)
        }
        try values.encode(warmUp ?? 0, forKey: "warmupDuration")
        try values.encode(emit.duration, forKey: "emissionDuration")
        try values.encode(emit.variation ?? 0, forKey: "emissionDurationVariation")
        try values.encode(idle?.duration ?? 0, forKey: "idleDuration")
        try values.encode(idle?.variation ?? 0, forKey: "idleDurationVariation")
        try values.encode(loops, forKey: "shouldLoop")

        // What RealityKit needs there to read it, as it writes them for an emitter that doesn't use them.
        try values.encode(SimulationSpace.global, forKey: "simulationSpace")
        try values.encode(Float(1), forKey: "simulationRate")
        try values.encode(false, forKey: "shouldResetSimulation")
        try values.encode([Int](), forKey: "collisionPlanes_v1")
        try values.encode([Int](), forKey: "removedCollisionPlanes")
    }
}

extension ParticleEmitterComponent.ParticleEmitter: Codable {

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: Key.self)
        self.init()
        func read<T: Decodable>(_ key: Key, _ value: inout T) throws { value = try values.decode(T.self, forKey: key) }
        try read("birthRate", &birthRate)
        try read("birthRateVariation", &birthRateVariation)
        try read("dampingFactor", &dampingFactor)
        try read("acceleration", &acceleration)
        try read("spreadingAngle", &spreadingAngle)
        try read("size", &size)
        try read("sizeVariation", &sizeVariation)
        try read("billboardMode", &billboardMode)
        try read("mass", &mass)
        try read("massVariation", &massVariation)
        try read("lifeSpan", &lifeSpan)
        try read("lifeSpanVariation", &lifeSpanVariation)
        try read("angle", &angle)
        try read("angleVariation", &angleVariation)
        try read("angularSpeed", &angularSpeed)
        try read("angularSpeedVariation", &angularSpeedVariation)
        try read("opacityCurve", &opacityCurve)
        try read("sizeMultiplierAtEndOfLifespan", &sizeMultiplierAtEndOfLifespan)
        try read("sizeMultiplierAtEndOfLifespanPower", &sizeMultiplierAtEndOfLifespanPower)
        try read("colorEvolutionPower", &colorEvolutionPower)
        try read("noiseStrength", &noiseStrength)
        try read("noiseScale", &noiseScale)
        try read("noiseAnimationSpeed", &noiseAnimationSpeed)
        try read("attractionStrength", &attractionStrength)
        try read("attractionCenter", &attractionCenter)
        try read("vortexStrength", &vortexStrength)
        try read("vortexDirection", &vortexDirection)
        try read("isLightingEnabled", &isLightingEnabled)
        try read("stretchFactor", &stretchFactor)
        try read("sortOrder", &sortOrder)
        try read("blendMode", &blendMode)
        imageSequence = try values.decodeIfPresent(ImageSequence.self, forKey: "imageSequence")

        func colors(_ a: Key, _ b: Key, _ isRange: Key) throws -> ParticleColor.ColorValue {
            func color(_ key: Key) throws -> Color { .make(linear: try values.decode(SIMD4<Float>.self, forKey: key)) }
            return try values.decode(Bool.self, forKey: isRange) ? .random(a: color(a), b: color(b)) : .single(color(a))
        }
        let start = try colors("startColorA", "startColorB", "useStartColorRange")
        color = try values.decode(Bool.self, forKey: "useEndColor")
            ? .evolving(start: start, end: try colors("endColorA", "endColorB", "useEndColorRange"))
            : .constant(start)
    }

    public func encode(to encoder: any Encoder) throws {
        var values = encoder.container(keyedBy: Key.self)
        try values.encode(birthRate, forKey: "birthRate")
        try values.encode(birthRateVariation, forKey: "birthRateVariation")
        try values.encode(dampingFactor, forKey: "dampingFactor")
        try values.encode(acceleration, forKey: "acceleration")
        try values.encode(spreadingAngle, forKey: "spreadingAngle")
        try values.encode(size, forKey: "size")
        try values.encode(sizeVariation, forKey: "sizeVariation")
        try values.encode(billboardMode, forKey: "billboardMode")
        try values.encode(mass, forKey: "mass")
        try values.encode(massVariation, forKey: "massVariation")
        try values.encode(lifeSpan, forKey: "lifeSpan")
        try values.encode(lifeSpanVariation, forKey: "lifeSpanVariation")
        try values.encode(angle, forKey: "angle")
        try values.encode(angleVariation, forKey: "angleVariation")
        try values.encode(angularSpeed, forKey: "angularSpeed")
        try values.encode(angularSpeedVariation, forKey: "angularSpeedVariation")
        try values.encode(opacityCurve, forKey: "opacityCurve")
        try values.encode(sizeMultiplierAtEndOfLifespan, forKey: "sizeMultiplierAtEndOfLifespan")
        try values.encode(sizeMultiplierAtEndOfLifespanPower, forKey: "sizeMultiplierAtEndOfLifespanPower")
        try values.encode(colorEvolutionPower, forKey: "colorEvolutionPower")
        try values.encode(noiseStrength, forKey: "noiseStrength")
        try values.encode(noiseScale, forKey: "noiseScale")
        try values.encode(noiseAnimationSpeed, forKey: "noiseAnimationSpeed")
        try values.encode(attractionStrength, forKey: "attractionStrength")
        try values.encode(attractionCenter, forKey: "attractionCenter")
        try values.encode(vortexStrength, forKey: "vortexStrength")
        try values.encode(vortexDirection, forKey: "vortexDirection")
        try values.encode(isLightingEnabled, forKey: "isLightingEnabled")
        try values.encode(stretchFactor, forKey: "stretchFactor")
        try values.encode(sortOrder, forKey: "sortOrder")
        try values.encode(blendMode, forKey: "blendMode")
        try values.encode(imageSequence, forKey: "imageSequence")

        // Colours are linear, and those that aren't used are RealityKit's own.
        func encode(_ value: ParticleColor.ColorValue?, _ a: Key, _ b: Key, _ isRange: Key,
                    unused: (SIMD4<Float>, SIMD4<Float>)) throws {
            var (first, second, ranges) = (unused.0, unused.1, false)
            switch value {
            case .single(let color)?: first = color.linearRGBA
            case .random(let from, let to)?: (first, second, ranges) = (from.linearRGBA, to.linearRGBA, true)
            case nil: break
            }
            try values.encode(first, forKey: a)
            try values.encode(second, forKey: b)
            try values.encode(ranges, forKey: isRange)
        }
        let (start, end): (ParticleColor.ColorValue, ParticleColor.ColorValue?)
        switch color {
        case .constant(let value): (start, end) = (value, nil)
        case .evolving(let from, let to): (start, end) = (from, to)
        }
        try encode(start, "startColorA", "startColorB", "useStartColorRange",
                   unused: (SIMD4(1, 0.12380964, 0, 1), SIMD4(0.99998343, 0.99999964, 1, 1)))
        try encode(end, "endColorA", "endColorB", "useEndColorRange",
                   unused: (SIMD4(0.0013309671, 0.03458923, 1, 1), SIMD4(0.11386989, 0.0064959256, 0.10626237, 1)))
        try values.encode(end != nil, forKey: "useEndColor")

        try values.encode(false, forKey: "collisions")
        try values.encode(Float(0.3), forKey: "bounce")
        try values.encode(Float(0), forKey: "friction")
    }
}

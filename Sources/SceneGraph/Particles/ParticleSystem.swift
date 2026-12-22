import SceneCore

/// How a particle system emits and draws its particles, as SceneKit's `SCNParticleSystem`. A system may be added to
/// any number of nodes: each emits its own particles from where it is, and the scene moves them on.
///
/// Particles live in world space unless `isLocal`, so they stay behind when the emitter moves. They are drawn as quads
/// of the system's image tinted by their colour, without writing depth: unlit, or with `isLightingEnabled`, lit by the
/// scene's lights on the side facing the eye, diffuse only.
public final class ParticleSystem {

    /// Where on the emitter's shape particles are born.
    public enum BirthLocation: Hashable, Sendable {
        case surface
        case volume
        case vertex
    }

    /// Which way particles are thrown.
    public enum BirthDirection: Hashable, Sendable {
        /// Along `emittingDirection`, spread by `spreadingAngle`.
        case constant
        /// Out of the emitter's surface where they are born.
        case surfaceNormal
        /// Any way at all.
        case random
    }

    /// Which way a particle's quad faces.
    public enum Orientation: Hashable, Sendable {
        /// Parallel to the screen.
        case billboardScreenAligned
        /// Toward the camera's position.
        case billboardViewAligned
        /// Upright, turning only about the world's y axis toward the camera.
        case billboardYAligned
        /// In the emitter's xy plane.
        case free
    }

    /// The order particles are drawn in.
    public enum SortingMode: Hashable, Sendable {
        /// As born: oldest first.
        case none
        /// Furthest along the view direction first.
        case projectedDepth
        /// Furthest from the camera first.
        case distance
        case oldestFirst
        case youngestFirst
    }

    /// A value a curve changes over each particle's life.
    public enum Property: Hashable, Sendable {
        /// Multiplies the colour's alpha.
        case opacity
        /// Multiplies the size.
        case size
        /// Replaces the colour, linear RGBA.
        case color
        /// Replaces the angle, in degrees.
        case angle
    }

    /// Keyframes over a particle's life, from 0 at birth to 1 at death, eased linearly between them.
    public struct Curve: Hashable, Sendable {

        /// Ascending, from 0 to 1; evenly spaced when empty.
        public var keyTimes: [Float]

        /// Scalars in x; colours in all four.
        public var values: [SIMD4<Float>]

        public init(keyTimes: [Float] = [], values: [SIMD4<Float>]) {
            self.keyTimes = keyTimes
            self.values = values
        }

        public init(keyTimes: [Float] = [], scalars: [Float]) {
            self.init(keyTimes: keyTimes, values: scalars.map { SIMD4(repeating: $0) })
        }

        /// The value a fraction of the way through a life.
        public func value(at fraction: Float) -> SIMD4<Float> {
            guard let first = values.first else { return SIMD4(repeating: 1) }
            guard values.count > 1 else { return first }
            let times = keyTimes.count == values.count
                ? keyTimes
                : values.indices.map { Float($0) / Float(values.count - 1) }
            if fraction <= times[0] { return first }
            for index in 1..<times.count where fraction <= times[index] {
                let span = times[index] - times[index - 1]
                let t = span > 0 ? (fraction - times[index - 1]) / span : 1
                return values[index - 1] + (values[index] - values[index - 1]) * t
            }
            return values[values.count - 1]
        }
    }

    /// One particle, as it is now.
    public struct Particle: Hashable, Sendable {
        /// In world space, or the emitter's when the system `isLocal`.
        public var position: SIMD3<Float>
        public var velocity: SIMD3<Float>
        /// Seconds since birth.
        public var age: Float
        /// Seconds it lives.
        public var lifeSpan: Float
        /// Its size at birth, before any curve.
        public var size: Float
        /// Degrees.
        public var angle: Float
        /// Degrees per second.
        public var angularVelocity: Float
        /// Its colour at birth, linear RGBA, before any curve.
        public var color: SIMD4<Float>
        /// The colour it's turned to by its death, linear RGBA; it keeps its own when nil.
        public var endColor: SIMD4<Float>?
        /// What the force fields' pull is divided by.
        public var mass: Float = 1
        /// The image sequence's frame it shows at birth.
        public var frame: Float = 0
        /// Frames of the image sequence it moves on each second.
        public var frameRate: Float = 0
        /// The normal of its plane with `.free` orientation, in the emitter's space; the system's `freeAxis` when zero.
        public var freeAxis: SIMD3<Float> = .zero

        /// The image sequence's frame it shows at its age, of a sequence of `count` frames played as `mode` says.
        public func frame(of count: Int, mode: ImageSequenceMode) -> Int {
            guard count > 1 else { return 0 }
            let reached = frame + frameRate * age
            let index = reached.isFinite ? Int(max(min(reached, 1e9), -1e9).rounded(.down)) : 0
            func wrapped(_ n: Int, _ m: Int) -> Int { ((n % m) + m) % m }
            switch mode {
            case .playOnce: return min(max(index, 0), count - 1)
            case .looping: return wrapped(index, count)
            case .autoReverse:
                let cycle = 2 * (count - 1)
                let step = wrapped(index, cycle)
                return step < count ? step : cycle - step
            }
        }

        /// The frame it shows at its age as RealityKit plays a sequence: half a frame late, so the first shows for a
        /// frame and a half and the last for half of one, and turning back shows the last frame twice.
        func lateFrame(of count: Int, mode: ImageSequenceMode) -> Int {
            guard count > 1 else { return 0 }
            let reached = frame + frameRate * age, all = Float(count)
            guard reached.isFinite else { return 0 }
            func wrapped(_ value: Float, _ length: Float) -> Float { value - (value / length).rounded(.down) * length }
            let at: Float
            switch mode {
            case .playOnce: at = min(max(reached, 0), all)
            case .looping: at = wrapped(reached, all)
            case .autoReverse:
                let step = wrapped(reached, 2 * all)
                at = step > all ? 2 * all - step : step
            }
            return min(max(Int((at - 0.5).rounded(.down)), 0), count - 1)
        }

        /// How far through its life it is, 0 to 1.
        public var lifeFraction: Float { lifeSpan > 0 ? min(age / lifeSpan, 1) : 1 }
    }

    // MARK: Emission

    /// Particles born each second.
    public var birthRate: Float = 1
    /// How far the birth rate may stray, as a range centred on it.
    public var birthRateVariation: Float = 0
    /// Whether emission starts again after `emissionDuration` and `idleDuration`.
    public var loops = true
    /// Seconds a cycle emits for.
    public var emissionDuration: Float = 1
    /// How far each cycle's emission may stray from `emissionDuration`, as a range centred on it.
    public var emissionDurationVariation: Float = 0
    /// Seconds a cycle waits after emitting.
    public var idleDuration: Float = 0
    /// How far each cycle's wait may stray from `idleDuration`, as a range centred on it.
    public var idleDurationVariation: Float = 0
    /// Seconds simulated at once when a node starts emitting, so it starts full.
    public var warmupDuration: Float = 0
    /// The shape particles are born on or in, in the emitter's space; a point at its origin when nil.
    public var emitterShape: MeshBuffer? {
        didSet { shapeSampler = nil }
    }
    public var birthLocation: BirthLocation = .surface
    public var birthDirection: BirthDirection = .constant
    /// In the emitter's space.
    public var emittingDirection = SIMD3<Float>(0, 0, 1)
    /// Degrees from `emittingDirection` a particle may be thrown.
    public var spreadingAngle: Float = 0
    /// Added to every particle's velocity each second, in world space (the emitter's when `isLocal`).
    public var acceleration = SIMD3<Float>(repeating: 0)
    /// How quickly particles slow: each second their velocity falls by this fraction of itself, continuously.
    public var dampingFactor: Float = 0
    /// Whether particles move with the emitter.
    public var isLocal = false

    // MARK: Image sequence

    /// How an image sequence plays over a particle's life.
    public enum ImageSequenceMode: Hashable, Sendable {
        /// Through once, then held on the last frame.
        case playOnce
        /// From the first frame again after the last.
        case looping
        /// Back from the last frame to the first, and on again.
        case autoReverse
    }

    /// Rows of frames the image is cut into, read left to right and top to bottom; one row and column show it whole.
    public var imageSequenceRowCount = 1
    public var imageSequenceColumnCount = 1
    /// The frame particles show at birth, counted from 0.
    public var imageSequenceInitialFrame: Float = 0
    /// How far the first frame may stray, as a range centred on it; it's rounded to a whole frame.
    public var imageSequenceInitialFrameVariation: Float = 0
    /// Frames a second.
    public var imageSequenceFrameRate: Float = 0
    public var imageSequenceFrameRateVariation: Float = 0
    public var imageSequenceAnimationMode: ImageSequenceMode = .playOnce

    /// Frames in the image sequence.
    var imageSequenceFrameCount: Int { max(imageSequenceRowCount, 1) * max(imageSequenceColumnCount, 1) }

    // MARK: Force fields

    /// Each particle's mass, which the fields' acceleration is divided by; gravity and `acceleration` aren't.
    public var mass: Float = 1
    public var massVariation: Float = 0
    /// How hard particles are pulled toward `attractionCenter`, as acceleration per unit of distance from it:
    /// negative pushes them away.
    public var attractionStrength: Float = 0
    /// In `fieldSpace`.
    public var attractionCenter = SIMD3<Float>(repeating: 0)
    /// How fast particles are turned about `vortexDirection`, through `fieldSpace`'s origin: acceleration per unit
    /// of distance from the axis, counter-clockwise looking down it.
    public var vortexStrength: Float = 0
    /// In `fieldSpace`.
    public var vortexDirection = SIMD3<Float>(0, 1, 0)
    /// The largest acceleration a smooth, random field pushes particles with, a different way from place to place.
    public var noiseStrength: Float = 0
    /// The size of the noise field's features.
    public var noiseScale: Float = 1
    /// How fast the noise field drifts, in units of its features a second.
    public var noiseAnimationSpeed: Float = 0
    /// The space the attraction, vortex and noise are placed in.
    public enum FieldSpace: Hashable, Sendable {
        /// The emitter's: the fields move and turn with it.
        case emitter
        /// The world's: the fields stay where they are when the emitter moves.
        case world
    }
    public var fieldSpace: FieldSpace = .emitter
    /// Particles beyond this many are not born.
    public var maximumParticleCount = 10_000

    // MARK: Particles

    public var lifeSpan: Float = 1
    public var lifeSpanVariation: Float = 0
    /// The width of a particle's quad.
    public var size: Float = 1
    public var sizeVariation: Float = 0
    /// Speed at birth.
    public var velocity: Float = 0
    public var velocityVariation: Float = 0
    /// Degrees.
    public var angle: Float = 0
    public var angleVariation: Float = 0
    /// Degrees per second.
    public var angularVelocity: Float = 0
    public var angularVelocityVariation: Float = 0
    /// Linear RGBA.
    public var color = SIMD4<Float>(1, 1, 1, 1)
    /// How far each channel of the colour may stray, as ranges centred on it.
    public var colorVariation = SIMD4<Float>(repeating: 0)
    /// How much moving particles stretch along their path: the quad's length grows by this times their speed.
    public var stretchFactor: Float = 0
    public var orientation: Orientation = .billboardScreenAligned
    /// With `.free` orientation, the normal of the plane particles lie in, in the emitter's space.
    public var freeAxis = SIMD3<Float>(0, 0, 1)
    /// Degrees each particle's free axis may stray from `freeAxis`, spread evenly over that cone.
    public var freeAxisVariation: Float = 0
    public var sortingMode: SortingMode = .none
    /// Curves over each particle's life.
    public var curves: [Property: Curve] = [:]

    // MARK: RealityKit

    /// Whose particles they are, where SceneKit's and RealityKit's move or look unlike each other.
    @_spi(SceneEngine)
    public enum Rules: Hashable, Sendable {
        case sceneKit
        /// - The acceleration is always the world's, and is divided by the mass, as the attraction is.
        /// - The attraction pulls as hard from anywhere; the vortex turns the other way, whatever the mass.
        /// - The noise is a field that repeats, its features smaller the greater its scale.
        /// - A particle thrown along no direction stays where it is.
        /// - Masses are never drawn below zero, and a size below zero is as good as one above.
        /// - The size is half a quad's width, scaled with the emitter when `isLocal`.
        /// - Only screen-aligned particles stretch: their length is multiplied by one and the stretch factor times the
        ///   speed seen, then turned by their angle.
        /// - Free particles lie in the xy plane, turned by their angle about their axis.
        /// - Image sequences play half a frame late.
        case realityKit
    }
    @_spi(SceneEngine) public var rules: Rules = .sceneKit

    /// Where particles are born in place of `emitterShape` and `birthLocation`, when there is one.
    @_spi(SceneEngine) public var birthShape: ParticleBirthShape?

    /// Colours particles are born with and turn to: each particle's is between the two of a pair, at a place of its
    /// own, and takes the place of `color` and its variation.
    @_spi(SceneEngine)
    public struct ColorRange: Hashable, Sendable {
        public var startA: SIMD4<Float>
        public var startB: SIMD4<Float>
        public var endA: SIMD4<Float>?
        public var endB: SIMD4<Float>?

        public init(start: (SIMD4<Float>, SIMD4<Float>), end: (SIMD4<Float>, SIMD4<Float>)? = nil) {
            (startA, startB) = start
            (endA, endB) = (end?.0, end?.1)
        }
    }
    @_spi(SceneEngine) public var colorRange: ColorRange?
    /// The power of how far through its life a particle is that's how far it's turned to its end colour.
    @_spi(SceneEngine) public var colorEvolutionPower: Float = 1

    // MARK: Drawing

    /// The image each particle shows; a plain square when nil.
    public var image: MaterialContents?
    public var blendMode: BlendMode = .add
    /// Whether the scene's lights light the particles, diffuse only; they show their colour as it is otherwise.
    public var isLightingEnabled = false

    /// Makes the particles' random choices repeat, for tests; each emitter draws from its own generator.
    public var randomSeed: UInt64?

    private var shapeSampler: ShapeSampler?

    /// Changes with each `reset()`, so every node's emitter starts again.
    private(set) var generation = 0

    public init() {}

    /// Clears every node's particles and starts emitting again from the start, warm-up included.
    public func reset() {
        generation &+= 1
    }

    /// The material the particles are drawn with.
    public var material: MaterialDescriptor {
        var material = MaterialDescriptor.default
        material.lightingModel = isLightingEnabled ? .lambert : .unlit
        material.diffuse = image.map { MaterialProperty($0) } ?? .color(SIMD4(1, 1, 1, 1))
        material.emission = .color(SIMD4(0, 0, 0, 1))
        material.blendMode = blendMode
        // RealityKit's opaque particles cover what's behind their whole quad, dark where they fade out.
        material.alphaMode = coversBehind ? .opaque : .blend
        material.writesToDepthBuffer = false
        material.isDoubleSided = true
        return material
    }

    private var coversBehind: Bool { rules == .realityKit && blendMode == .replace }

    // MARK: Simulation

    /// Moves an emitter's particles on by a time, and bears new ones; `emitter` is where it is in the world.
    @_spi(SceneEngine)
    public func advance(_ state: ParticleEmitterState, by seconds: Float, emitter: Matrix4x4) {
        guard seconds > 0 else { return }
        if !state.hasWarmedUp {
            state.hasWarmedUp = true
            var remaining = warmupDuration
            while remaining > 0 {
                let slice = min(remaining, 1 / 30)
                step(state, by: slice, emitter: emitter)
                remaining -= slice
            }
        }
        var remaining = seconds
        // Long frames in short steps, so falling particles keep their arcs.
        while remaining > 0 {
            let slice = min(remaining, 1 / 15)
            step(state, by: slice, emitter: emitter)
            remaining -= slice
        }
    }

    private func step(_ state: ParticleEmitterState, by seconds: Float, emitter: Matrix4x4) {
        var kept: [Particle] = []
        kept.reserveCapacity(state.particles.count)
        let fields = ForceFields(self, emitter: emitter, state: state)
        // RealityKit's is the world's, even for particles that move with their emitter.
        let pull = rules == .realityKit && isLocal
            ? (emitter.inverted ?? .identity).transformDirection(acceleration) : acceleration
        for var particle in state.particles {
            particle.age += seconds
            guard particle.age < particle.lifeSpan else {
                if state.recordsLifeEvents { state.died.append(particle) }
                continue
            }
            particle.velocity += pull / (rules == .realityKit ? particle.mass : 1) * seconds
            if let fields { particle.velocity += fields.acceleration(of: particle) * seconds }
            if dampingFactor > 0 { particle.velocity *= Elementary.pow(2.7182817, -dampingFactor * seconds) }
            particle.position += particle.velocity * seconds
            particle.angle += particle.angularVelocity * seconds
            kept.append(particle)
        }
        state.particles = kept

        let emitting = emittingSeconds(state, duration: seconds)
        state.clock += seconds
        guard emitting > 0 else { return }
        let rate = max(0, birthRate + state.random.centred(birthRateVariation))
        state.pendingBirths += rate * emitting
        while state.pendingBirths >= 1 {
            state.pendingBirths -= 1
            guard state.particles.count < maximumParticleCount else { continue }
            // Born somewhere in the step, so a steady stream doesn't come in clumps.
            var particle = bear(state, emitter: emitter)
            let head = state.random.unit() * seconds
            particle.age = head
            particle.velocity += pull / (rules == .realityKit ? particle.mass : 1) * head
            particle.position += particle.velocity * head
            particle.angle += particle.angularVelocity * head
            if particle.age < particle.lifeSpan {
                state.particles.append(particle)
                if state.recordsLifeEvents { state.born.append(particle) }
            }
        }
    }

    /// Bears a number of particles at once, whatever the emission's timing, from where the emitter is: each with
    /// `velocity` added to its own, and `color` in place of its own when there is one. They aren't kept as births.
    @_spi(SceneEngine)
    public func burst(_ state: ParticleEmitterState, count: Int, emitter: Matrix4x4,
                      velocity: SIMD3<Float> = .zero, color: SIMD4<Float>? = nil) {
        for _ in 0..<max(count, 0) where state.particles.count < maximumParticleCount {
            var particle = bear(state, emitter: emitter)
            particle.velocity += velocity
            if let color { (particle.color, particle.endColor) = (color, nil) }
            guard particle.lifeSpan > 0 else { continue }
            state.particles.append(particle)
        }
    }

    /// Seconds of a step from the state's clock that fall in an emitting part of a cycle. Each cycle strays from the
    /// durations by its own draw, made as it starts; the durations themselves are read as they are now.
    private func emittingSeconds(_ state: ParticleEmitterState, duration: Float) -> Float {
        // Repeating with no wait, it emits all along, whatever each cycle's length.
        if loops, idleDuration + abs(idleDurationVariation) / 2 <= 0 { state.cycle = nil; return duration }
        if state.cycle == nil { state.cycle = drawCycle(state, start: state.clock) }
        var emitting: Float = 0
        var start = state.clock
        let end = start + duration
        while start < end, let cycle = state.cycle {
            let emit = max(emissionDuration + cycle.emitOffset, 0)
            let idle = loops ? max(idleDuration + cycle.idleOffset, 0) : 0
            let emitEnd = cycle.start + emit
            let cycleEnd = emitEnd + idle
            guard cycleEnd > cycle.start else {
                // A cycle with no length, or too short to count this late, emits all along, if it repeats.
                if loops { emitting += end - start }
                break
            }
            guard start < cycleEnd else {
                // Once over, a single emission is done; a repeating one starts its next cycle.
                guard loops else { break }
                state.cycle = drawCycle(state, start: cycleEnd)
                continue
            }
            let segmentEnd = min(end, cycleEnd)
            if start < emitEnd { emitting += min(segmentEnd, emitEnd) - start }
            start = segmentEnd
        }
        return emitting
    }

    /// A cycle starting at a time, with its draws from the durations' variations; none is drawn without variation,
    /// so the particles' own draws stay as they were.
    private func drawCycle(_ state: ParticleEmitterState, start: Float) -> ParticleEmitterState.Cycle {
        ParticleEmitterState.Cycle(start: start,
                                   emitOffset: state.random.centred(emissionDurationVariation),
                                   idleOffset: state.random.centred(idleDurationVariation))
    }

    private func bear(_ state: ParticleEmitterState, emitter: Matrix4x4) -> Particle {
        var random = state.random
        defer { state.random = random }
        let birth = birthShape?.point(state.births, &random) ?? birthPoint(&random)
        state.births &+= 1
        var direction: SIMD3<Float>
        switch birthDirection {
        case .constant: direction = Self.spread(emittingDirection.normalizedOrZ, degrees: spreadingAngle, &random)
        case .surfaceNormal: direction = Self.spread(birth.normal.normalizedOrZ, degrees: spreadingAngle, &random)
        case .random: direction = Self.spread(SIMD3(0, 0, 1), degrees: 180, &random)
        }
        var position = birth.position
        if !isLocal {
            position = emitter.transformPoint(position)
            direction = emitter.transformDirection(direction).normalizedOrZ
        }
        if rules == .realityKit, birthDirection == .constant, emittingDirection == .zero { direction = .zero }
        let speed = velocity + random.centred(velocityVariation)
        var tint = color + SIMD4(random.centred(colorVariation.x), random.centred(colorVariation.y),
                                 random.centred(colorVariation.z), random.centred(colorVariation.w))
        tint = simdClamp(tint, 0, 1)
        var endTint: SIMD4<Float>?
        if let range = colorRange {
            tint = range.startA + (range.startB - range.startA) * random.unit()
            if let a = range.endA, let b = range.endB { endTint = a + (b - a) * random.unit() }
        }
        // Drawn only with a variation, so the other draws stay as they were.
        let axis = orientation == .free && freeAxisVariation > 0
            ? Self.spread(freeAxis.normalizedOrZ, degrees: freeAxisVariation, &random) : SIMD3<Float>.zero
        return Particle(
            position: position,
            velocity: direction * speed,
            age: 0,
            lifeSpan: max(0, lifeSpan + random.centred(lifeSpanVariation)),
            size: rules == .realityKit ? abs(size + random.centred(sizeVariation))
                : max(0, size + random.centred(sizeVariation)),
            angle: angle + random.centred(angleVariation),
            angularVelocity: angularVelocity + random.centred(angularVelocityVariation),
            color: tint,
            endColor: endTint,
            mass: max(drawnMass(&random), 0.001),
            frame: imageSequenceFrameCount > 1
                ? (imageSequenceInitialFrame + random.centred(imageSequenceInitialFrameVariation)).rounded() : 0,
            frameRate: imageSequenceFrameCount > 1
                ? imageSequenceFrameRate + random.centred(imageSequenceFrameRateVariation) : 0,
            freeAxis: axis
        )
    }

    /// RealityKit draws a mass evenly from what's above zero of the range it may stray in.
    private func drawnMass(_ random: inout ParticleRandom) -> Float {
        let least = mass - massVariation / 2
        guard rules == .realityKit, least < 0 else { return mass + random.centred(massVariation) }
        return random.unit() * max(mass + massVariation / 2, 0)
    }

    /// The attraction, vortex and noise, placed where particles are: in the world, or the emitter's space when local.
    private struct ForceFields {
        var attraction: Float
        var center: SIMD3<Float>
        var vortex: Float
        var origin: SIMD3<Float>
        var axis: SIMD3<Float>
        var noise: Float
        var noiseScale: Float
        var noiseOffset: SIMD3<Float>
        var rules: Rules
        /// From where particles are to the fields' space, and back, for the noise; nil when they're the same.
        var toFields: Matrix4x4?
        var fromFields: Matrix4x4 = .identity

        /// Nil when no field pulls.
        init?(_ system: ParticleSystem, emitter: Matrix4x4, state: ParticleEmitterState) {
            guard system.attractionStrength != 0 || system.vortexStrength != 0 || system.noiseStrength != 0 else {
                return nil
            }
            attraction = system.attractionStrength
            vortex = system.vortexStrength
            noise = system.noiseStrength
            // The fields' space, in the space particles are in: the emitter's when they're local, else the world's.
            let fields: Matrix4x4? = switch (system.fieldSpace, system.isLocal) {
            case (.emitter, true), (.world, false): nil
            case (.emitter, false): emitter
            case (.world, true): emitter.inverted ?? .identity
            }
            let place = fields ?? .identity
            center = place.transformPoint(system.attractionCenter)
            origin = place.transformPoint(.zero)
            axis = place.transformDirection(system.vortexDirection).normalizedOrZ
            if let fields {
                fromFields = fields
                toFields = fields.inverted ?? .identity
            }
            noiseScale = max(system.noiseScale, 0.0001)
            rules = system.rules
            noiseOffset = SIMD3(repeating: state.clock * system.noiseAnimationSpeed)
            if rules == .realityKit {
                // It drifts by about two of the field's features a second.
                noiseOffset = noiseOffset * (2 / Float(3).squareRoot()) + state.noiseOffset
            }
        }

        func acceleration(of particle: Particle) -> SIMD3<Float> {
            let p = particle.position
            if rules == .realityKit { return repeatingAcceleration(at: p, mass: particle.mass) }
            var a = (center - p) * attraction
            a += axis.cross(p - origin) * vortex
            if noise != 0 {
                if let toFields {
                    let field = Self.noise(toFields.transformPoint(p) / noiseScale + noiseOffset)
                    a += fromFields.transformDirection(field) * noise
                } else {
                    a += Self.noise(p / noiseScale + noiseOffset) * noise
                }
            }
            return a / particle.mass
        }

        /// The fields as RealityKit's pull.
        private func repeatingAcceleration(at p: SIMD3<Float>, mass: Float) -> SIMD3<Float> {
            var a = (p - origin).cross(axis) * vortex
            let toCenter = center - p, distance = toCenter.length
            if distance > 1e-6 { a += toCenter * (attraction / (distance * mass)) }
            if noise != 0 {
                let place = (toFields?.transformPoint(p) ?? p) * noiseScale * Float(Self.period) + noiseOffset
                let field = Self.repeatingNoise(place)
                a += (toFields == nil ? field
                      : fromFields.transformDirection(field).normalizedOrZ * field.length) * noise
            }
            return a
        }

        /// Features of the repeating noise in a metre, at a scale of one, after which it repeats.
        static let period: Int32 = 11

        /// Gradient noise that repeats every `period`, each part about half on average and seldom over one.
        static func repeatingNoise(_ p: SIMD3<Float>) -> SIMD3<Float> {
            guard p.x.isFinite, p.y.isFinite, p.z.isFinite else { return .zero }
            let size = Float(period)
            let q = p - (p / size).rounded(.down) * size
            let floor = q.rounded(.down), f = q - floor
            let t = f * f * f * (f * (f * 6 - SIMD3(repeating: 15)) + SIMD3(repeating: 10))
            var total = SIMD3<Float>.zero
            for corner in 0..<8 {
                let step = SIMD3(Float(corner & 1), Float(corner >> 1 & 1), Float(corner >> 2))
                let cell = floor + step, from = f - step
                let x = UInt64(cell.x) % UInt64(period), y = UInt64(cell.y) % UInt64(period)
                let z = UInt64(cell.z) % UInt64(period)
                var hash = ParticleRandom(seed: x | y << 8 | z << 16)
                let bits = hash.next()
                let near = t * step + (SIMD3(repeating: 1) - t) * (SIMD3(repeating: 1) - step)
                total += SIMD3(slope(bits, from), slope(bits >> 16, from), slope(bits >> 32, from))
                    * (near.x * near.y * near.z)
            }
            return total * 1.7
        }

        /// How far along one of the twelve ways from a cube's middle to its edges a place is.
        private static func slope(_ bits: UInt64, _ p: SIMD3<Float>) -> Float {
            let way = Int(bits & 0xFFFF) % 12
            let (a, b) = switch way / 4 {
            case 0: (p.x, p.y)
            case 1: (p.x, p.z)
            default: (p.y, p.z)
            }
            return (way & 1 == 0 ? a : -a) + (way & 2 == 0 ? b : -b)
        }

        /// A smooth field of vectors, each part between -1 and 1: random values at whole-numbered points, blended
        /// between them.
        static func noise(_ p: SIMD3<Float>) -> SIMD3<Float> {
            let floor = SIMD3(p.x.rounded(.down), p.y.rounded(.down), p.z.rounded(.down))
            let f = p - floor
            let t = f * f * (SIMD3(repeating: 3) - 2 * f)
            let cell = SIMD3<Int32>(Int32(truncatingIfNeeded: Int(floor.x)), Int32(truncatingIfNeeded: Int(floor.y)),
                                    Int32(truncatingIfNeeded: Int(floor.z)))
            func corner(_ x: Int32, _ y: Int32, _ z: Int32) -> SIMD3<Float> {
                var h = UInt64(UInt32(bitPattern: cell.x &+ x)) &* 0x9E37_79B9_7F4A_7C15
                h ^= UInt64(UInt32(bitPattern: cell.y &+ y)) &* 0xC2B2_AE3D_27D4_EB4F
                h ^= UInt64(UInt32(bitPattern: cell.z &+ z)) &* 0x1656_67B1_9E37_79F9
                var random = ParticleRandom(seed: h)
                return SIMD3(random.unit(), random.unit(), random.unit()) * 2 - SIMD3(repeating: 1)
            }
            func mix(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ t: Float) -> SIMD3<Float> { a + (b - a) * t }
            let x00 = mix(corner(0, 0, 0), corner(1, 0, 0), t.x)
            let x10 = mix(corner(0, 1, 0), corner(1, 1, 0), t.x)
            let x01 = mix(corner(0, 0, 1), corner(1, 0, 1), t.x)
            let x11 = mix(corner(0, 1, 1), corner(1, 1, 1), t.x)
            return mix(mix(x00, x10, t.y), mix(x01, x11, t.y), t.z)
        }
    }

    private func birthPoint(_ random: inout ParticleRandom) -> (position: SIMD3<Float>, normal: SIMD3<Float>) {
        guard let shape = emitterShape else { return (.zero, emittingDirection) }
        switch birthLocation {
        case .volume:
            let box = shape.bounds
            guard !box.isEmpty else { return (.zero, emittingDirection) }
            let t = SIMD3(random.unit(), random.unit(), random.unit())
            let position = box.min + (box.max - box.min) * t
            return (position, (position - box.center).normalizedOrZ)
        case .vertex:
            let positions = shape.positions
            guard !positions.isEmpty else { return (.zero, emittingDirection) }
            let index = min(Int(random.unit() * Float(positions.count)), positions.count - 1)
            return (positions[index], (positions[index] - shape.bounds.center).normalizedOrZ)
        case .surface:
            if shapeSampler == nil { shapeSampler = ShapeSampler(shape) }
            return shapeSampler!.sample(&random) ?? (.zero, emittingDirection)
        }
    }

    /// A direction within `degrees` of `axis`, spread evenly over the cone's solid angle.
    private static func spread(_ axis: SIMD3<Float>, degrees: Float, _ random: inout ParticleRandom) -> SIMD3<Float> {
        guard degrees > 0 else { return axis }
        let maxAngle = radians(degrees: min(degrees, 180))
        let cosTheta = 1 - random.unit() * (1 - Elementary.cos(maxAngle))
        let sinTheta = max(0, 1 - cosTheta * cosTheta).squareRoot()
        let phi = random.unit() * 2 * Float.pi
        let helper: SIMD3<Float> = abs(axis.x) < 0.9 ? SIMD3(1, 0, 0) : SIMD3(0, 1, 0)
        let u = axis.cross(helper).normalized
        let v = axis.cross(u)
        return (u * (sinTheta * Elementary.cos(phi)) + v * (sinTheta * Elementary.sin(phi)) + axis * cosTheta).normalized
    }

    /// A vector turned about an axis, counter-clockwise looking down it.
    private static func turned(_ v: SIMD3<Float>, about axis: SIMD3<Float>, degrees: Float) -> SIMD3<Float> {
        guard degrees != 0, axis.lengthSquared > 1e-12 else { return v }
        let axis = axis.normalized, turn = radians(degrees: degrees)
        let (c, s) = (Elementary.cos(turn), Elementary.sin(turn))
        return v * c + axis.cross(v) * s + axis * (axis.dot(v) * (1 - c))
    }

    // MARK: Drawing

    /// The particles as quads in world space, facing a camera, in the order they are drawn.
    @_spi(SceneEngine)
    public func mesh(of particles: [Particle], emitter: Matrix4x4, view: Matrix4x4) -> MeshBuffer? {
        guard !particles.isEmpty else { return nil }
        let eyeTransform = view.inverted ?? .identity
        let eye = eyeTransform.translation
        let cameraRight = eyeTransform.transformDirection(SIMD3(1, 0, 0)).normalizedOrZ
        let cameraUp = eyeTransform.transformDirection(SIMD3(0, 1, 0)).normalizedOrZ
        let cameraBack = eyeTransform.transformDirection(SIMD3(0, 0, 1)).normalizedOrZ

        struct Placed {
            var position: SIMD3<Float>
            var velocity: SIMD3<Float>
            var particle: Particle
        }
        var placed = particles.map { particle in
            isLocal
                ? Placed(position: emitter.transformPoint(particle.position),
                         velocity: emitter.transformDirection(particle.velocity), particle: particle)
                : Placed(position: particle.position, velocity: particle.velocity, particle: particle)
        }
        switch sortingMode {
        case .none: break
        case .projectedDepth: placed.sort { ($0.position - eye).dot(cameraBack) > ($1.position - eye).dot(cameraBack) }
        case .distance: placed.sort { ($0.position - eye).lengthSquared > ($1.position - eye).lengthSquared }
        case .oldestFirst: placed.sort { $0.particle.age > $1.particle.age }
        case .youngestFirst: placed.sort { $0.particle.age < $1.particle.age }
        }

        var positions: [SIMD3<Float>] = []
        var coordinates: [SIMD2<Float>] = []
        var colors: [SIMD4<Float>] = []
        var normals: [SIMD3<Float>] = []
        var indices: [Int] = []
        positions.reserveCapacity(placed.count * 4)
        coordinates.reserveCapacity(placed.count * 4)
        colors.reserveCapacity(placed.count * 4)
        indices.reserveCapacity(placed.count * 6)
        let emitterRight = emitter.transformDirection(SIMD3(1, 0, 0)).normalizedOrZ
        let emitterUp = emitter.transformDirection(SIMD3(0, 1, 0)).normalizedOrZ
        let columns = max(imageSequenceColumnCount, 1), rows = max(imageSequenceRowCount, 1)
        let frames = imageSequenceFrameCount
        let isRealityKit = rules == .realityKit
        let scale = isRealityKit && isLocal ? emitter.transformDirection(SIMD3(1, 0, 0)).length : 1

        for item in placed {
            let particle = item.particle
            let life = particle.lifeFraction
            var size = particle.size
            var color = particle.color
            if let end = particle.endColor {
                color += (end - color) * Elementary.pow(life, max(colorEvolutionPower, 0))
            }
            var angle = particle.angle
            if let curve = curves[.size] { size *= curve.value(at: life).x }
            if let curve = curves[.color] { color = curve.value(at: life) }
            if let curve = curves[.opacity] { color.w *= curve.value(at: life).x }
            if let curve = curves[.angle] { angle = curve.value(at: life).x }
            guard size > 0, color.w > 0 else { continue }

            var right: SIMD3<Float>
            var up: SIMD3<Float>
            switch orientation {
            case .billboardScreenAligned:
                right = cameraRight
                up = cameraUp
            case .billboardViewAligned:
                let toEye = (eye - item.position).normalizedOrZ
                right = cameraUp.cross(toEye).normalizedOrZ
                up = toEye.cross(right)
            case .billboardYAligned:
                up = SIMD3(0, 1, 0)
                var toEye = eye - item.position
                toEye.y = 0
                right = up.cross(toEye.normalizedOrZ).normalizedOrZ
            case .free where isRealityKit:
                let axis = particle.freeAxis == .zero ? freeAxis : particle.freeAxis
                (right, up) = (Self.turned(SIMD3(1, 0, 0), about: axis, degrees: angle),
                               Self.turned(SIMD3(0, 1, 0), about: axis, degrees: angle))
                if isLocal {
                    right = emitter.transformDirection(right).normalizedOrZ
                    up = emitter.transformDirection(up).normalizedOrZ
                }
                angle = 0
            case .free:
                // In the plane of its axis, upright toward the emitter's up where it can be.
                let axis = particle.freeAxis == .zero ? freeAxis : particle.freeAxis
                let normal = emitter.transformDirection(axis).normalizedOrZ
                right = abs(emitterUp.dot(normal)) < 0.999
                    ? emitterUp.cross(normal).normalizedOrZ
                    : (emitterRight - normal * emitterRight.dot(normal)).normalizedOrZ
                up = normal.cross(right)
            }
            var width = size
            var height = size
            let speed = item.velocity.length
            if isRealityKit {
                width = 2 * size * scale
                height = width
                if stretchFactor > 0, orientation == .billboardScreenAligned {
                    let along = item.velocity - cameraBack * item.velocity.dot(cameraBack)
                    if along.lengthSquared > 1e-12 {
                        up = along.normalized
                        right = up.cross(cameraBack).normalizedOrZ
                        height *= 1 + stretchFactor * along.length / max(scale, 1e-6)
                    }
                }
                if angle != 0 {
                    let turn = radians(degrees: angle)
                    let (c, s) = (Elementary.cos(turn), Elementary.sin(turn))
                    (right, up) = (right * c + up * s, up * c - right * s)
                }
            } else if stretchFactor > 0, speed > 0 {
                // Lengthened along the path as it crosses the view.
                let facing = right.cross(up).normalizedOrZ
                let along = item.velocity - facing * item.velocity.dot(facing)
                if along.lengthSquared > 1e-12 {
                    up = along.normalized
                    right = up.cross(facing).normalizedOrZ
                    height = size + stretchFactor * speed
                }
            } else if angle != 0 {
                let turn = radians(degrees: angle)
                let (c, s) = (Elementary.cos(turn), Elementary.sin(turn))
                (right, up) = (right * c + up * s, up * c - right * s)
            }
            width *= 0.5
            height *= 0.5
            let base = positions.count
            let center = item.position
            positions += [
                center - right * width - up * height,
                center + right * width - up * height,
                center + right * width + up * height,
                center - right * width + up * height,
            ]
            // Its frame's cell of the image, v down from the top.
            let frame = isRealityKit ? particle.lateFrame(of: frames, mode: imageSequenceAnimationMode)
                : particle.frame(of: frames, mode: imageSequenceAnimationMode)
            let column = Float(frame % columns), row = Float(frame / columns)
            let uLeft = column / Float(columns), uRight = (column + 1) / Float(columns)
            let vTop = row / Float(rows), vBottom = (row + 1) / Float(rows)
            coordinates += [SIMD2(uLeft, vBottom), SIMD2(uRight, vBottom), SIMD2(uRight, vTop), SIMD2(uLeft, vTop)]
            if coversBehind { color = SIMD4(color.x * color.w, color.y * color.w, color.z * color.w, 1) }
            colors += [color, color, color, color]
            // Facing the eye, so a lit particle is lit on the side that's seen.
            var facing = right.cross(up).normalizedOrZ
            if facing.dot(eye - center) < 0 { facing = -facing }
            normals += [facing, facing, facing, facing]
            indices += [base, base + 1, base + 2, base, base + 2, base + 3]
        }
        guard !positions.isEmpty else { return nil }
        return MeshBuffer(
            vertexCount: positions.count,
            streams: [
                VertexStream(semantic: .position, vectors: positions),
                VertexStream(semantic: .normal, vectors: normals),
                VertexStream(semantic: .textureCoordinate(0), vectors: coordinates),
                VertexStream(semantic: .color, vectors: colors),
            ],
            indices: IndexBuffer(indices),
            submeshes: [Submesh(range: 0..<indices.count, materialIndex: 0)]
        )
    }
}

/// An emitter's live particles: one for each node a system is added to.
@_spi(SceneEngine)
public final class ParticleEmitterState {
    public internal(set) var particles: [ParticleSystem.Particle] = []
    /// Whether births and deaths are kept in `born` and `died`, for whoever takes them.
    public var recordsLifeEvents = false
    /// Particles as they were born, but not those of a burst, while `recordsLifeEvents`, since they were last taken.
    public internal(set) var born: [ParticleSystem.Particle] = []
    /// Particles as they were when they died, while `recordsLifeEvents`, since they were last taken.
    public internal(set) var died: [ParticleSystem.Particle] = []
    /// Seconds since it started emitting.
    var clock: Float = 0
    /// When the emission's current cycle started, and how far its durations stray from the system's.
    struct Cycle {
        var start: Float
        var emitOffset: Float
        var idleOffset: Float
    }
    var cycle: Cycle?
    var pendingBirths: Float = 0
    var hasWarmedUp = false
    /// Particles born so far.
    var births = 0
    /// Where in RealityKit's repeating noise its emitter is.
    let noiseOffset: SIMD3<Float>
    var random: ParticleRandom
    /// The system's generation it was started in.
    let generation: Int

    public init(seed: UInt64?, generation: Int) {
        let seed = seed ?? .random(in: 1 ... .max)
        random = ParticleRandom(seed: seed)
        // Drawn apart, so the particles' own draws stay as they were.
        var other = ParticleRandom(seed: ~seed)
        noiseOffset = SIMD3(other.unit(), other.unit(), other.unit()) * 11
        self.generation = generation
    }

    /// The births and deaths kept since they were last taken, which are then forgotten.
    public func takeLifeEvents() -> (born: [ParticleSystem.Particle], died: [ParticleSystem.Particle]) {
        defer {
            born.removeAll(keepingCapacity: true)
            died.removeAll(keepingCapacity: true)
        }
        return (born, died)
    }
}

/// SplitMix64: quick, and repeatable from a seed.
struct ParticleRandom {
    var state: UInt64

    init(seed: UInt64) {
        state = seed
    }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    /// In 0 ..< 1.
    mutating func unit() -> Float {
        Float(next() >> 40) / Float(1 << 24)
    }

    /// In -range/2 ... range/2.
    mutating func centred(_ range: Float) -> Float {
        range == 0 ? 0 : (unit() - 0.5) * range
    }
}

/// Picks points on a mesh's surface, evenly by area.
private struct ShapeSampler {
    var triangles: [(SIMD3<Float>, SIMD3<Float>, SIMD3<Float>)] = []
    var cumulativeAreas: [Float] = []

    init(_ mesh: MeshBuffer) {
        let positions = mesh.positions
        var total: Float = 0
        for submesh in mesh.submeshes {
            for triangle in mesh.triangles(in: submesh) {
                let a = positions[triangle.x], b = positions[triangle.y], c = positions[triangle.z]
                let area = (b - a).cross(c - a).length / 2
                guard area > 0 else { continue }
                total += area
                triangles.append((a, b, c))
                cumulativeAreas.append(total)
            }
        }
    }

    func sample(_ random: inout ParticleRandom) -> (position: SIMD3<Float>, normal: SIMD3<Float>)? {
        guard let total = cumulativeAreas.last else { return nil }
        let pick = random.unit() * total
        var low = 0, high = cumulativeAreas.count - 1
        while low < high {
            let middle = (low + high) / 2
            if cumulativeAreas[middle] < pick { low = middle + 1 } else { high = middle }
        }
        let (a, b, c) = triangles[low]
        var u = random.unit(), v = random.unit()
        if u + v > 1 { (u, v) = (1 - u, 1 - v) }
        return (a + (b - a) * u + (c - a) * v, (b - a).cross(c - a).normalized)
    }
}

private func simdClamp(_ value: SIMD4<Float>, _ low: Float, _ high: Float) -> SIMD4<Float> {
    value.replacing(with: SIMD4(repeating: low), where: value .< low)
        .replacing(with: SIMD4(repeating: high), where: value .> high)
}

private extension SIMD3 where Scalar == Float {
    /// The unit vector, or +z for a zero one.
    var normalizedOrZ: SIMD3<Float> {
        let length = self.length
        return length > 1e-12 ? self / length : SIMD3(0, 0, 1)
    }
}

// MARK: - Nodes

public extension Node {

    /// The particles one of the node's systems has alive now.
    func particles(of system: ParticleSystem) -> [ParticleSystem.Particle] {
        guard let state = particleStates[ObjectIdentifier(system)], state.generation == system.generation else { return [] }
        return state.particles
    }

    /// Moves the particles of this node and those below on, and bears new ones from where each node is now.
    internal func advanceParticles(by seconds: Float, parentWorld: Matrix4x4) {
        guard !isPaused else { return }
        let world = parentWorld * transform
        for system in particleSystems {
            let key = ObjectIdentifier(system)
            let state = particleStates[key].flatMap { $0.generation == system.generation ? $0 : nil }
                ?? ParticleEmitterState(seed: system.randomSeed, generation: system.generation)
            particleStates[key] = state
            system.advance(state, by: seconds, emitter: world)
        }
        for child in children {
            child.advanceParticles(by: seconds, parentWorld: world)
        }
    }

    /// The node's particles drawn as seen through a view matrix, each system's as one mesh in world space.
    internal func particleMeshes(world: Matrix4x4, view: Matrix4x4) -> [(ParticleSystem, MeshBuffer)] {
        particleSystems.compactMap { system in
            guard let state = particleStates[ObjectIdentifier(system)], state.generation == system.generation,
                  let mesh = system.mesh(of: state.particles, emitter: world, view: view) else { return nil }
            return (system, mesh)
        }
    }
}

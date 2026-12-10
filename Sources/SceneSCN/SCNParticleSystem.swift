import Foundation
import SceneCore
import SceneGraph

public enum SCNParticleBirthLocation: Int, Sendable {
    case surface = 0
    case volume = 1
    case vertex = 2
}

public enum SCNParticleBirthDirection: Int, Sendable {
    case constant = 0
    case surfaceNormal = 1
    case random = 2
}

public enum SCNParticleOrientationMode: Int, Sendable {
    case billboardScreenAligned = 0
    case billboardViewAligned = 1
    case free = 2
    case billboardYAligned = 3
}

public enum SCNParticleSortingMode: Int, Sendable {
    case none = 0
    case projectedDepth = 1
    case distance = 2
    case oldestFirst = 3
    case youngestFirst = 4
}

/// How particles mix with what is behind them. `subtract` and `screen` draw as `additive` for now.
public enum SCNParticleBlendMode: Int, Sendable {
    case additive = 0
    case subtract = 1
    case multiply = 2
    case screen = 3
    case alpha = 4
    case replace = 5
}

/// What a property controller's animation runs over. Only `overLife` is followed so far.
public enum SCNParticleInputMode: Int, Sendable {
    case overLife = 0
    case overDistance = 1
    case overOtherProperty = 2
}

/// Changes a particle property over each particle's life, as SceneKit's `SCNParticlePropertyController`, from the
/// values and key times of a `CAKeyframeAnimation`, or a `CABasicAnimation`'s from and to values.
///
/// Opacity multiplies the system's colour's alpha, size multiplies the particle's size, colour replaces its
/// colour and angle replaces its angle, in degrees.
public final class SCNParticlePropertyController: NSObject {

    public var animation: CAAnimation

    public var inputMode: SCNParticleInputMode = .overLife

    // Kept, not used: see `SCNParticleInputMode`.
    public var inputBias: CGFloat = 0
    public var inputScale: CGFloat = 1
    public var inputOrigin: SCNNode?
    public var inputProperty: SCNParticleSystem.ParticleProperty?

    public init(animation: CAAnimation) {
        self.animation = animation
        super.init()
    }

    /// The animation as a SceneGraph curve, when it has values swift-scene understands.
    var curve: ParticleSystem.Curve? {
        let values: [Any]
        var keyTimes: [Float] = []
        if let keyframes = animation as? CAKeyframeAnimation, let given = keyframes.values {
            values = given
            keyTimes = keyframes.keyTimes?.map(\.floatValue) ?? []
        } else if let basic = animation as? CABasicAnimation, let from = basic.fromValue, let to = basic.toValue {
            values = [from, to]
        } else {
            return nil
        }
        let converted = values.compactMap(Self.value)
        guard !converted.isEmpty, converted.count == values.count else { return nil }
        return ParticleSystem.Curve(keyTimes: keyTimes.count == converted.count ? keyTimes : [], values: converted)
    }

    /// A number as a scalar in every channel; a colour as linear RGBA.
    private static func value(_ value: Any) -> SIMD4<Float>? {
        switch materialContents(value) {
        case .scalar(let scalar): SIMD4(repeating: scalar)
        case .color(let color): color
        case .none, .texture: nil
        }
    }
}

/// Emits particles from the nodes it's added to, as SceneKit's `SCNParticleSystem`, over a SceneGraph
/// `ParticleSystem`.
///
/// With `isLightingEnabled`, the scene's lights light particles, diffuse only. Changing the emitter shape geometry
/// after it is set doesn't move the particles' births until it is set again. Physics, image sequences, events and
/// modifiers aren't supported.
public final class SCNParticleSystem: NSObject, NSCopying {

    /// A property a controller changes, as SceneKit's.
    public struct ParticleProperty: RawRepresentable, Hashable, Sendable {

        public let rawValue: String

        public init(rawValue: String) {
            self.rawValue = rawValue
        }

        public static let position = ParticleProperty(rawValue: "position")
        public static let angle = ParticleProperty(rawValue: "angle")
        public static let rotationAxis = ParticleProperty(rawValue: "rotationAxis")
        public static let velocity = ParticleProperty(rawValue: "velocity")
        public static let angularVelocity = ParticleProperty(rawValue: "angularVelocity")
        public static let life = ParticleProperty(rawValue: "life")
        public static let color = ParticleProperty(rawValue: "color")
        public static let opacity = ParticleProperty(rawValue: "opacity")
        public static let size = ParticleProperty(rawValue: "size")
        public static let frame = ParticleProperty(rawValue: "frame")
        public static let frameRate = ParticleProperty(rawValue: "frameRate")
        public static let bounce = ParticleProperty(rawValue: "bounce")
        public static let charge = ParticleProperty(rawValue: "charge")
        public static let friction = ParticleProperty(rawValue: "friction")
        public static let contactPoint = ParticleProperty(rawValue: "contactPoint")
        public static let contactNormal = ParticleProperty(rawValue: "contactNormal")
    }

    /// The system in swift-scene's terms.
    public let sceneGraphParticleSystem: ParticleSystem

    private var system: ParticleSystem { sceneGraphParticleSystem }

    public override convenience init() {
        self.init(wrapping: ParticleSystem())
    }

    public init(wrapping system: ParticleSystem) {
        sceneGraphParticleSystem = system
        super.init()
    }

    /// A copy with the same settings, emitting its own particles.
    public func copy(with zone: NSZone? = nil) -> Any {
        let copy = SCNParticleSystem()
        let target = copy.sceneGraphParticleSystem
        let source = system
        target.birthRate = source.birthRate
        target.birthRateVariation = source.birthRateVariation
        target.loops = source.loops
        target.emissionDuration = source.emissionDuration
        target.idleDuration = source.idleDuration
        target.warmupDuration = source.warmupDuration
        target.emitterShape = source.emitterShape
        target.birthLocation = source.birthLocation
        target.birthDirection = source.birthDirection
        target.emittingDirection = source.emittingDirection
        target.spreadingAngle = source.spreadingAngle
        target.acceleration = source.acceleration
        target.isLocal = source.isLocal
        target.maximumParticleCount = source.maximumParticleCount
        target.lifeSpan = source.lifeSpan
        target.lifeSpanVariation = source.lifeSpanVariation
        target.size = source.size
        target.sizeVariation = source.sizeVariation
        target.velocity = source.velocity
        target.velocityVariation = source.velocityVariation
        target.angle = source.angle
        target.angleVariation = source.angleVariation
        target.angularVelocity = source.angularVelocity
        target.angularVelocityVariation = source.angularVelocityVariation
        target.color = source.color
        target.colorVariation = source.colorVariation
        target.stretchFactor = source.stretchFactor
        target.orientation = source.orientation
        target.sortingMode = source.sortingMode
        target.curves = source.curves
        target.image = source.image
        target.blendMode = source.blendMode
        target.isLightingEnabled = source.isLightingEnabled
        copy.storedImage = storedImage
        copy.storedColor = storedColor
        copy.emitterShape = emitterShape
        copy.storedBlendMode = storedBlendMode
        copy.propertyControllers = propertyControllers
        copy.speedFactor = speedFactor
        copy.particleMass = particleMass
        copy.particleMassVariation = particleMassVariation
        copy.isAffectedByGravity = isAffectedByGravity
        copy.isAffectedByPhysicsFields = isAffectedByPhysicsFields
        copy.particleDiesOnCollision = particleDiesOnCollision
        copy.isBlackPassEnabled = isBlackPassEnabled
        return copy
    }

    // MARK: Emission

    public var birthRate: CGFloat {
        get { CGFloat(system.birthRate) }
        set { system.birthRate = Float(newValue) }
    }

    public var birthRateVariation: CGFloat {
        get { CGFloat(system.birthRateVariation) }
        set { system.birthRateVariation = Float(newValue) }
    }

    public var loops: Bool {
        get { system.loops }
        set { system.loops = newValue }
    }

    public var emissionDuration: CGFloat {
        get { CGFloat(system.emissionDuration) }
        set { system.emissionDuration = Float(newValue) }
    }

    public var idleDuration: CGFloat {
        get { CGFloat(system.idleDuration) }
        set { system.idleDuration = Float(newValue) }
    }

    public var warmupDuration: CGFloat {
        get { CGFloat(system.warmupDuration) }
        set { system.warmupDuration = Float(newValue) }
    }

    /// The shape particles are born on or in; see the type's notes.
    public var emitterShape: SCNGeometry? {
        didSet { system.emitterShape = emitterShape?.sceneGraphGeometry.mesh }
    }

    public var birthLocation: SCNParticleBirthLocation {
        get {
            switch system.birthLocation {
            case .surface: .surface
            case .volume: .volume
            case .vertex: .vertex
            }
        }
        set {
            system.birthLocation = switch newValue {
            case .surface: .surface
            case .volume: .volume
            case .vertex: .vertex
            }
        }
    }

    public var birthDirection: SCNParticleBirthDirection {
        get {
            switch system.birthDirection {
            case .constant: .constant
            case .surfaceNormal: .surfaceNormal
            case .random: .random
            }
        }
        set {
            system.birthDirection = switch newValue {
            case .constant: .constant
            case .surfaceNormal: .surfaceNormal
            case .random: .random
            }
        }
    }

    public var emittingDirection: SCNVector3 {
        get { SCNVector3(system.emittingDirection) }
        set { system.emittingDirection = SIMD3(newValue) }
    }

    /// Degrees.
    public var spreadingAngle: CGFloat {
        get { CGFloat(system.spreadingAngle) }
        set { system.spreadingAngle = Float(newValue) }
    }

    public var acceleration: SCNVector3 {
        get { SCNVector3(system.acceleration) }
        set { system.acceleration = SIMD3(newValue) }
    }

    /// Whether particles move with the node they're emitted from.
    public var isLocal: Bool {
        get { system.isLocal }
        set { system.isLocal = newValue }
    }

    // MARK: Particles

    public var particleLifeSpan: CGFloat {
        get { CGFloat(system.lifeSpan) }
        set { system.lifeSpan = Float(newValue) }
    }

    public var particleLifeSpanVariation: CGFloat {
        get { CGFloat(system.lifeSpanVariation) }
        set { system.lifeSpanVariation = Float(newValue) }
    }

    public var particleSize: CGFloat {
        get { CGFloat(system.size) }
        set { system.size = Float(newValue) }
    }

    public var particleSizeVariation: CGFloat {
        get { CGFloat(system.sizeVariation) }
        set { system.sizeVariation = Float(newValue) }
    }

    public var particleVelocity: CGFloat {
        get { CGFloat(system.velocity) }
        set { system.velocity = Float(newValue) }
    }

    public var particleVelocityVariation: CGFloat {
        get { CGFloat(system.velocityVariation) }
        set { system.velocityVariation = Float(newValue) }
    }

    /// Degrees.
    public var particleAngle: CGFloat {
        get { CGFloat(system.angle) }
        set { system.angle = Float(newValue) }
    }

    public var particleAngleVariation: CGFloat {
        get { CGFloat(system.angleVariation) }
        set { system.angleVariation = Float(newValue) }
    }

    /// Degrees per second.
    public var particleAngularVelocity: CGFloat {
        get { CGFloat(system.angularVelocity) }
        set { system.angularVelocity = Float(newValue) }
    }

    public var particleAngularVelocityVariation: CGFloat {
        get { CGFloat(system.angularVelocityVariation) }
        set { system.angularVelocityVariation = Float(newValue) }
    }

    private var storedColor: Any = SIMD4<Float>(1, 1, 1, 1)

    /// A colour, as a material's; see `materialContents`.
    public var particleColor: Any {
        get { storedColor }
        set {
            storedColor = newValue
            system.color = linearColor(newValue) ?? SIMD4(1, 1, 1, 1)
        }
    }

    /// How far each channel of the colour may stray, red, green, blue and alpha. SceneKit's strays in hue,
    /// saturation and brightness.
    public var particleColorVariation: SCNVector4 {
        get { SCNVector4(system.colorVariation) }
        set { system.colorVariation = SIMD4(newValue) }
    }

    public var stretchFactor: CGFloat {
        get { CGFloat(system.stretchFactor) }
        set { system.stretchFactor = Float(newValue) }
    }

    public var orientationMode: SCNParticleOrientationMode {
        get {
            switch system.orientation {
            case .billboardScreenAligned: .billboardScreenAligned
            case .billboardViewAligned: .billboardViewAligned
            case .billboardYAligned: .billboardYAligned
            case .free: .free
            }
        }
        set {
            system.orientation = switch newValue {
            case .billboardScreenAligned: .billboardScreenAligned
            case .billboardViewAligned: .billboardViewAligned
            case .billboardYAligned: .billboardYAligned
            case .free: .free
            }
        }
    }

    public var sortingMode: SCNParticleSortingMode {
        get {
            switch system.sortingMode {
            case .none: .none
            case .projectedDepth: .projectedDepth
            case .distance: .distance
            case .oldestFirst: .oldestFirst
            case .youngestFirst: .youngestFirst
            }
        }
        set {
            system.sortingMode = switch newValue {
            case .none: .none
            case .projectedDepth: .projectedDepth
            case .distance: .distance
            case .oldestFirst: .oldestFirst
            case .youngestFirst: .youngestFirst
            }
        }
    }

    /// Controllers by the property each changes; opacity, size, colour and angle are followed.
    public var propertyControllers: [ParticleProperty: SCNParticlePropertyController]? {
        didSet {
            var curves: [ParticleSystem.Property: ParticleSystem.Curve] = [:]
            for (property, controller) in propertyControllers ?? [:] where controller.inputMode == .overLife {
                let target: ParticleSystem.Property? = switch property {
                case .opacity: .opacity
                case .size: .size
                case .color: .color
                case .angle: .angle
                default: nil
                }
                if let target, let curve = controller.curve { curves[target] = curve }
            }
            system.curves = curves
        }
    }

    // MARK: Drawing

    private var storedImage: Any?

    /// An image each particle shows, as a material's contents; a plain square when nil.
    public var particleImage: Any? {
        get { storedImage }
        set {
            storedImage = newValue
            switch materialContents(newValue) {
            case .texture(let source): system.image = .texture(source)
            default: system.image = nil
            }
        }
    }

    private var storedBlendMode: SCNParticleBlendMode = .additive

    public var blendMode: SCNParticleBlendMode {
        get { storedBlendMode }
        set {
            storedBlendMode = newValue
            system.blendMode = switch newValue {
            case .additive, .subtract, .screen: .add
            case .multiply: .multiply
            case .alpha: .alpha
            case .replace: .replace
            }
        }
    }

    /// Whether the scene's lights light the particles, diffuse only.
    public var isLightingEnabled: Bool {
        get { system.isLightingEnabled }
        set { system.isLightingEnabled = newValue }
    }

    // Kept, not used: particles don't take part in physics.
    public var isBlackPassEnabled = false
    public var speedFactor: CGFloat = 1
    public var particleMass: CGFloat = 1
    public var particleMassVariation: CGFloat = 0
    public var isAffectedByGravity = false
    public var isAffectedByPhysicsFields = false
    public var particleDiesOnCollision = false

    /// Starts emitting again from the start, on every node it's on.
    public func reset() {
        system.reset()
    }
}

// MARK: - Nodes and scenes

public extension SCNNode {

    /// The particle systems emitting from the node; nil when there are none.
    var particleSystems: [SCNParticleSystem]? {
        let systems = sceneGraphNode.particleSystems.map { system in
            particleSystemWrappers.first { $0.sceneGraphParticleSystem === system } ?? SCNParticleSystem(wrapping: system)
        }
        return systems.isEmpty ? nil : systems
    }

    func addParticleSystem(_ system: SCNParticleSystem) {
        particleSystemWrappers.append(system)
        sceneGraphNode.particleSystems.append(system.sceneGraphParticleSystem)
    }

    func removeParticleSystem(_ system: SCNParticleSystem) {
        particleSystemWrappers.removeAll { $0 === system }
        sceneGraphNode.particleSystems.removeAll { $0 === system.sceneGraphParticleSystem }
    }

    func removeAllParticleSystems() {
        particleSystemWrappers.removeAll()
        sceneGraphNode.particleSystems.removeAll()
    }
}

public extension SCNScene {

    /// Emits a system from a place in the scene, with no node of its own.
    func addParticleSystem(_ system: SCNParticleSystem, transform: SCNMatrix4) {
        let node = SCNNode()
        node.transform = transform
        node.addParticleSystem(system)
        particleEmitters.append(node)
        sceneGraphScene.rootNode.addChild(node.sceneGraphNode)
    }

    func removeParticleSystem(_ system: SCNParticleSystem) {
        for node in particleEmitters where node.sceneGraphNode.particleSystems.contains(where: { $0 === system.sceneGraphParticleSystem }) {
            node.sceneGraphNode.removeFromParent()
        }
        particleEmitters.removeAll { $0.sceneGraphNode.parent == nil }
    }

    func removeAllParticleSystems() {
        for node in particleEmitters {
            node.sceneGraphNode.removeFromParent()
        }
        particleEmitters.removeAll()
    }

    var particleSystems: [SCNParticleSystem]? {
        let systems = particleEmitters.flatMap { $0.particleSystems ?? [] }
        return systems.isEmpty ? nil : systems
    }
}

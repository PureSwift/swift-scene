import Foundation
import SceneCore
import SceneGraph

/// When a light's shadows are drawn, as SceneKit's. Every mode draws as `.forward`.
public enum SCNShadowMode: Int, Sendable {
    case forward = 0
    case deferred = 1
    case modulated = 2
}

/// A light, as SceneKit's `SCNLight`, over a SceneGraph `Light`. Directional and spot lights cast shadows;
/// `.IES`, `.probe` and `.area` lights light nothing.
public final class SCNLight: NSObject, NSCopying {

    public struct LightType: RawRepresentable, Hashable, Sendable {

        public let rawValue: String

        public init(rawValue: String) {
            self.rawValue = rawValue
        }

        public static let ambient = LightType(rawValue: "ambient")
        public static let directional = LightType(rawValue: "directional")
        public static let omni = LightType(rawValue: "omni")
        public static let spot = LightType(rawValue: "spot")
        public static let IES = LightType(rawValue: "ies")
        public static let probe = LightType(rawValue: "probe")
        public static let area = LightType(rawValue: "area")
    }

    public typealias ShadowMode = SCNShadowMode

    /// The light in swift-scene's terms.
    public let sceneGraphLight: Light

    private var storedType: LightType

    private var storedColor: Any

    private var storedShadowColor: Any

    public override convenience init() {
        self.init(wrapping: Light(LightDescriptor(kind: .omni)))
        sceneGraphLight.shadowMaximumDistance = 100
    }

    /// The SceneKit face of a SceneGraph light, which it shares.
    public init(wrapping light: Light) {
        sceneGraphLight = light
        storedType = LightType(light.kind)
        storedColor = SIMD4(light.color, 1)
        storedIntensity = light.intensity
        storedShadowColor = SIMD4<Float>(0, 0, 0, light.shadowOpacity)
        super.init()
    }

    public func copy(with zone: NSZone? = nil) -> Any {
        let copy = SCNLight(wrapping: Light(sceneGraphLight.descriptor))
        copy.storedType = storedType
        copy.storedColor = storedColor
        copy.storedIntensity = storedIntensity
        copy.name = name
        copy.shadowMode = shadowMode
        copy.shadowRadius = shadowRadius
        copy.shadowSampleCount = shadowSampleCount
        copy.storedShadowColor = storedShadowColor
        copy.shadowMapSize = shadowMapSize
        copy.categoryBitMask = categoryBitMask
        return copy
    }

    public var name: String? {
        get { sceneGraphLight.name }
        set { sceneGraphLight.name = newValue }
    }

    public var type: LightType {
        get { storedType }
        set {
            storedType = newValue
            if let kind = newValue.kind { sceneGraphLight.kind = kind }
            // Lights swift-scene can't draw are off rather than wrong.
            sceneGraphLight.intensity = newValue.kind == nil ? 0 : storedIntensity
        }
    }

    /// A colour: see `SCNColorContents`. White by default.
    public var color: Any {
        get { storedColor }
        set {
            storedColor = newValue
            sceneGraphLight.color = (linearColor(newValue) ?? SIMD4(1, 1, 1, 1)).xyz
        }
    }

    private var storedIntensity: Float = 1000

    /// Lumens, or lux for a directional light: 1000 by default.
    public var intensity: CGFloat {
        get { CGFloat(storedIntensity) }
        set {
            storedIntensity = Float(newValue)
            if storedType.kind != nil { sceneGraphLight.intensity = storedIntensity }
        }
    }

    /// Kelvin; 6500 is white.
    public var temperature: CGFloat {
        get { CGFloat(sceneGraphLight.temperature) }
        set { sceneGraphLight.temperature = Float(newValue) }
    }

    public var castsShadow: Bool {
        get { sceneGraphLight.castsShadow }
        set { sceneGraphLight.castsShadow = newValue }
    }

    public var attenuationStartDistance: CGFloat {
        get { CGFloat(sceneGraphLight.attenuationStartDistance) }
        set { sceneGraphLight.attenuationStartDistance = Float(newValue) }
    }

    public var attenuationEndDistance: CGFloat {
        get { CGFloat(sceneGraphLight.attenuationEndDistance) }
        set { sceneGraphLight.attenuationEndDistance = Float(newValue) }
    }

    public var attenuationFalloffExponent: CGFloat {
        get { CGFloat(sceneGraphLight.attenuationFalloffExponent) }
        set { sceneGraphLight.attenuationFalloffExponent = Float(newValue) }
    }

    /// Degrees.
    public var spotInnerAngle: CGFloat {
        get { CGFloat(sceneGraphLight.spotInnerAngle) }
        set { sceneGraphLight.spotInnerAngle = Float(newValue) }
    }

    /// Degrees.
    public var spotOuterAngle: CGFloat {
        get { CGFloat(sceneGraphLight.spotOuterAngle) }
        set { sceneGraphLight.spotOuterAngle = Float(newValue) }
    }

    /// Black by default. Its alpha is how much of the light a shadow keeps out; the rest of it isn't used, as
    /// SceneKit's forward shadow mode doesn't.
    public var shadowColor: Any {
        get { storedShadowColor }
        set {
            storedShadowColor = newValue
            sceneGraphLight.shadowOpacity = linearColor(newValue)?.w ?? 1
        }
    }

    /// How far a shadow is pushed from what casts it, to keep a surface from shadowing itself: 1 by default.
    public var shadowBias: CGFloat {
        get { CGFloat(sceneGraphLight.shadowDepthBias) }
        set { sceneGraphLight.shadowDepthBias = Float(newValue) }
    }

    /// How far from the point of view a directional light's shadows reach: 100 by default, and infinity for as far
    /// as whatever casts them.
    public var maximumShadowDistance: CGFloat {
        get { sceneGraphLight.shadowMaximumDistance > 0 ? CGFloat(sceneGraphLight.shadowMaximumDistance) : .infinity }
        set { sceneGraphLight.shadowMaximumDistance = newValue.isFinite ? max(Float(newValue), .leastNormalMagnitude) : 0 }
    }

    // Kept, not used: shadows draw as `.forward` ones do.
    public var shadowMode: SCNShadowMode = .forward
    public var shadowRadius: CGFloat = 3
    public var shadowSampleCount: Int = 0
    public var shadowMapSize = CGSize(width: 0, height: 0)
    public var categoryBitMask = -1
}

extension SCNLight.LightType {

    init(_ kind: LightDescriptor.Kind) {
        switch kind {
        case .ambient: self = .ambient
        case .directional: self = .directional
        case .omni: self = .omni
        case .spot: self = .spot
        }
    }

    /// What swift-scene draws it as; nil for the kinds it can't.
    var kind: LightDescriptor.Kind? {
        switch self {
        case .ambient: .ambient
        case .directional: .directional
        case .omni: .omni
        case .spot: .spot
        default: nil
        }
    }
}

/// A point of view's lens, as SceneKit's `SCNCamera`, over a SceneGraph `Camera`.
public final class SCNCamera: NSObject, NSCopying {

    /// The camera in swift-scene's terms.
    public let sceneGraphCamera: Camera

    public override convenience init() {
        self.init(wrapping: Camera(CameraDescriptor()))
    }

    /// The SceneKit face of a SceneGraph camera, which it shares.
    public init(wrapping camera: Camera) {
        sceneGraphCamera = camera
        super.init()
    }

    public func copy(with zone: NSZone? = nil) -> Any {
        let copy = SCNCamera(wrapping: Camera(sceneGraphCamera.descriptor))
        copy.name = name
        return copy
    }

    public var name: String? {
        get { sceneGraphCamera.name }
        set { sceneGraphCamera.name = newValue }
    }

    /// Degrees, along `projectionDirection`.
    public var fieldOfView: CGFloat {
        get { CGFloat(sceneGraphCamera.fieldOfView) }
        set { sceneGraphCamera.fieldOfView = Float(newValue) }
    }

    public var projectionDirection: SCNCameraProjectionDirection {
        get { sceneGraphCamera.projectionDirection == .horizontal ? .horizontal : .vertical }
        set { sceneGraphCamera.projectionDirection = newValue == .horizontal ? .horizontal : .vertical }
    }

    public var zNear: Double {
        get { Double(sceneGraphCamera.zNear) }
        set { sceneGraphCamera.zNear = Float(newValue) }
    }

    public var zFar: Double {
        get { Double(sceneGraphCamera.zFar) }
        set { sceneGraphCamera.zFar = Float(newValue) }
    }

    public var usesOrthographicProjection: Bool {
        get { sceneGraphCamera.usesOrthographicProjection }
        set { sceneGraphCamera.usesOrthographicProjection = newValue }
    }

    /// Half the height an orthographic camera sees.
    public var orthographicScale: Double {
        get { Double(sceneGraphCamera.orthographicScale) }
        set { sceneGraphCamera.orthographicScale = Float(newValue) }
    }

    /// Kept, not drawn.
    public var wantsHDR = false
    public var automaticallyAdjustsZRange = false
}

public enum SCNCameraProjectionDirection: Int, Sendable {
    case vertical = 0
    case horizontal = 1
}

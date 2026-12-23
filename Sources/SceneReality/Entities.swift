import SceneCore

// MARK: - Roles

/// An entity that draws a model, as RealityKit's `HasModel`.
@MainActor
public protocol HasModel: Entity, HasTransform {}

public extension HasModel where Self: Entity {

    var model: ModelComponent? {
        get { components[ModelComponent.self] }
        set { components[ModelComponent.self] = newValue }
    }
}

/// An entity that holds what's below it in place, as RealityKit's `HasAnchoring`.
@MainActor
public protocol HasAnchoring: Entity, HasTransform {}

public extension HasAnchoring where Self: Entity {

    var anchoring: AnchoringComponent {
        get { components[AnchoringComponent.self] ?? AnchoringComponent(.world(transform: .identity)) }
        set { anchor(to: newValue) { self.transformMatrix = newValue.placement } }
    }

    /// What its target has in AR: nothing here.
    var anchorIdentifier: UUID? { nil }

    /// Holds it to another target, where it is or where the target is.
    func reanchor(_ target: AnchoringComponent.Target, preservingWorldTransform: Bool = true) {
        var changed = anchoring
        changed.target = target
        let place = worldMatrix
        anchor(to: changed) {
            if preservingWorldTransform { setTransformMatrix(place, relativeTo: nil) } else { transformMatrix = changed.placement }
        }
    }

    /// Changes what holds it, telling its scene when that makes it anchored, or no longer.
    private func anchor(to anchoring: AnchoringComponent, _ place: () -> Void) {
        let wasAnchored = isAnchored
        if wasAnchored, !anchoring.isAvailable, let scene {
            scene.post(AnchorStateEvents.WillUnanchor(entity: self, reason: .anchorDisqualified))
            if isActive { visitEnabled { $0.tellActivity(isActive: false, in: scene) } }
        }
        components[AnchoringComponent.self] = anchoring
        place()
        guard let scene, wasAnchored != isAnchored else { return }
        scene.post(SceneEvents.AnchoredStateChanged(anchor: self, isAnchored: isAnchored))
        if isAnchored {
            scene.post(AnchorStateEvents.DidAnchor(entity: self, reason: .reanchor))
            if isActive { visitEnabled { $0.tellActivity(isActive: true, in: scene) } }
        }
    }
}

/// An entity with a directional light, as RealityKit's `HasDirectionalLight`.
@MainActor
public protocol HasDirectionalLight: Entity, HasTransform {}

public extension HasDirectionalLight where Self: Entity {

    var light: DirectionalLightComponent {
        get { components[DirectionalLightComponent.self] ?? DirectionalLightComponent() }
        set { components[DirectionalLightComponent.self] = newValue }
    }

    /// Its shadows: with one, the light casts them.
    var shadow: DirectionalLightComponent.Shadow? {
        get { components[DirectionalLightComponent.Shadow.self] }
        set { components[DirectionalLightComponent.Shadow.self] = newValue }
    }
}

/// An entity with a point light, as RealityKit's `HasPointLight`.
@MainActor
public protocol HasPointLight: Entity, HasTransform {}

public extension HasPointLight where Self: Entity {

    var light: PointLightComponent {
        get { components[PointLightComponent.self] ?? PointLightComponent() }
        set { components[PointLightComponent.self] = newValue }
    }
}

/// An entity with a spot light, as RealityKit's `HasSpotLight`.
@MainActor
public protocol HasSpotLight: Entity, HasTransform {}

public extension HasSpotLight where Self: Entity {

    var light: SpotLightComponent {
        get { components[SpotLightComponent.self] ?? SpotLightComponent() }
        set { components[SpotLightComponent.self] = newValue }
    }

    /// Its shadows: with one, the light casts them.
    var shadow: SpotLightComponent.Shadow? {
        get { components[SpotLightComponent.Shadow.self] }
        set { components[SpotLightComponent.Shadow.self] = newValue }
    }
}

/// An entity with a perspective lens, as RealityKit's `HasPerspectiveCamera`.
@MainActor
public protocol HasPerspectiveCamera: Entity, HasTransform {}

public extension HasPerspectiveCamera where Self: Entity {

    var camera: PerspectiveCameraComponent {
        get { components[PerspectiveCameraComponent.self] ?? PerspectiveCameraComponent() }
        set { components[PerspectiveCameraComponent.self] = newValue }
    }
}

// MARK: - Entities

/// An entity that draws a model, as RealityKit's `ModelEntity`.
open class ModelEntity: Entity, HasModel {

    public required init() {
        super.init()
    }

    public init(mesh: MeshResource, materials: [any Material] = []) {
        super.init()
        model = ModelComponent(mesh: mesh, materials: materials)
    }
}

/// An entity that holds what's below it to a target, as RealityKit's `AnchorEntity`. Without AR, `.world` places it
/// and `.camera` has it follow the view; what's below one with another target isn't active.
open class AnchorEntity: Entity, HasAnchoring {

    public required init() {
        super.init()
        anchoring = AnchoringComponent(.world(transform: .identity))
    }

    public init(_ target: AnchoringComponent.Target) {
        super.init()
        anchoring = AnchoringComponent(target)
    }

    public convenience init(_ target: AnchoringComponent.Target, trackingMode: AnchoringComponent.TrackingMode) {
        self.init(target, trackingMode: trackingMode, physicsSimulation: .isolated)
    }

    public convenience init(_ target: AnchoringComponent.Target, trackingMode: AnchoringComponent.TrackingMode,
                            physicsSimulation: AnchoringComponent.PhysicsSimulation = .isolated) {
        self.init(target)
        anchoring = AnchoringComponent(target, trackingMode: trackingMode, physicsSimulation: physicsSimulation)
    }

    /// An anchor at a place in the scene.
    public convenience init(world transform: Matrix4x4) {
        self.init(.world(transform: transform))
    }

    public convenience init(world position: SIMD3<Float>) {
        self.init(.world(transform: Matrix4x4(translation: position)))
    }

    public convenience init(plane alignment: AnchoringComponent.Alignment,
                            classification: AnchoringComponent.Classification = .any,
                            minimumBounds: SIMD2<Float> = .zero) {
        self.init(.plane(alignment, classification: classification, minimumBounds: minimumBounds))
    }
}

/// An entity with a directional light, as RealityKit's `DirectionalLight`.
open class DirectionalLight: Entity, HasDirectionalLight {

    public required init() {
        super.init()
        light = DirectionalLightComponent()
    }
}

public extension DirectionalLightComponent {

    /// Shadows for a directional light, as RealityKit's: with one on the light's entity, what casts shadows shades
    /// what the camera sees out to the maximum distance, in metres.
    struct Shadow: Component, Equatable {

        /// How the maximum distance is split between shadow maps. Kept: swift-scene chooses its own.
        public struct Cascades: Hashable, Sendable {
            let count: Int?
            let bias: Float

            public static var automatic: Cascades { Cascades(count: nil, bias: 0) }

            public static func fixed(_ count: Int, bias: Float = 0.0) -> Cascades { Cascades(count: count, bias: bias) }
        }

        /// What the light's shadow maps cover.
        public enum ShadowProjectionType: Hashable, Sendable {
            /// What the camera sees, out to a distance.
            case automatic(maximumDistance: Float = 5)
            /// A box along the light from its entity, its half width the scale: drawn as `automatic` out to `zFar`, as
            /// swift-scene's follow the camera.
            case fixed(zNear: Float = 0.01, zFar: Float = 10, orthographicScale: Float = 1)
        }

        public typealias ShadowMapCullMode = MaterialParameterTypes.FaceCulling

        public var shadowProjection: ShadowProjectionType

        /// How far shadows are pushed from what casts them, so a surface doesn't shade itself: 1 is the usual amount.
        public var depthBias: Float

        /// Which faces are left out of shadow maps, whatever their materials say. Kept, not used.
        public var cullModeOverride: ShadowMapCullMode?

        public var cascades = Cascades.automatic

        /// What casts its shadows; nil for what the light lights. Kept: whatever casts shadows casts every light's.
        public var layers: RenderLayer.Set?

        public var maximumDistance: Float {
            get {
                switch shadowProjection {
                case .automatic(let distance): distance
                case .fixed(_, let zFar, _): zFar
                }
            }
            set { shadowProjection = .automatic(maximumDistance: newValue) }
        }

        public init() {
            self.init(shadowProjection: .automatic(), depthBias: 1)
        }

        public init(maximumDistance: Float = 5, depthBias: Float = 1) {
            self.init(shadowProjection: .automatic(maximumDistance: maximumDistance), depthBias: depthBias)
        }

        public init(shadowProjection: ShadowProjectionType, depthBias: Float, cullMode: ShadowMapCullMode? = nil) {
            self.shadowProjection = shadowProjection
            self.depthBias = depthBias
            cullModeOverride = cullMode
        }

        public init(layers: RenderLayer.Set? = nil) {
            self.init()
            self.layers = layers
        }
    }
}

/// An entity with a point light, as RealityKit's `PointLight`.
open class PointLight: Entity, HasPointLight {

    public required init() {
        super.init()
        light = PointLightComponent()
    }
}

/// An entity with a spot light, as RealityKit's `SpotLight`.
open class SpotLight: Entity, HasSpotLight {

    public required init() {
        super.init()
        light = SpotLightComponent()
    }
}

public extension SpotLightComponent {

    /// Shadows for a spot light, as RealityKit's: with one on the light's entity, what casts shadows shades what's
    /// beyond it in the light's cone.
    struct Shadow: Component, Equatable {

        /// How smooth shadows' edges are. Kept: swift-scene's have one quality.
        public struct QualityMode: Hashable, Sendable {
            enum Level: Hashable { case low, medium, high }
            let level: Level
            public static var low: QualityMode { QualityMode(level: .low) }
            public static var medium: QualityMode { QualityMode(level: .medium) }
            public static var high: QualityMode { QualityMode(level: .high) }
        }

        /// Where a shadow map begins or ends. Kept: swift-scene works out its own.
        public enum ShadowClippingPlane: Hashable, Sendable {
            case automatic
            case fixed(Float)
        }

        public typealias ShadowMapCullMode = MaterialParameterTypes.FaceCulling

        /// How far shadows are pushed from what casts them, so a surface doesn't shade itself: 1 is the usual amount.
        public var depthBias: Float

        public var cullModeOverride: ShadowMapCullMode?
        public var zNear = ShadowClippingPlane.automatic
        public var zFar = ShadowClippingPlane.automatic
        public var quality = QualityMode.medium

        /// How wide the light is, in metres, for softer shadows. Kept, not used.
        public var lightSize: Float = 0

        /// What casts its shadows; nil for what the light lights. Kept: whatever casts shadows casts every light's.
        public var layers: RenderLayer.Set?

        public init() {
            self.init(depthBias: 1)
        }

        public init(depthBias: Float = 1) {
            self.depthBias = depthBias
        }

        public init(layers: RenderLayer.Set? = nil) {
            self.init(depthBias: 1)
            self.layers = layers
        }
    }

    /// An image a spot light shines through its cone, as RealityKit's. It fills the square about the
    /// light's outer cone, the right way up as the light sees it, and nothing shines past its edges. The transform turns it
    /// about its middle, then divides by the scale, so a scale of 2 makes it twice as big, then offsets it. A surface is lit
    /// through one image at most, and OpenGL ES 2.0 draws none.
    struct ProjectiveTexture: Component {

        public typealias TextureCoordinateTransform = MaterialParameterTypes.TextureCoordinateTransform

        public var texture: TextureResource
        public var coordinateTransform: TextureCoordinateTransform

        public init(texture: TextureResource) {
            self.init(texture: texture, coordinateTransform: TextureCoordinateTransform())
        }

        public init(texture: TextureResource, coordinateTransform: TextureCoordinateTransform) {
            self.texture = texture
            self.coordinateTransform = coordinateTransform
        }

        public init(texture: TextureResource, scale: SIMD2<Float> = [1.0, 1.0]) {
            self.init(texture: texture, coordinateTransform: TextureCoordinateTransform(scale: scale))
        }

        var property: MaterialProperty {
            let place = coordinateTransform, c = Elementary.cos(place.rotation), s = Elementary.sin(place.rotation)
            func over(_ scale: Float) -> Float { scale == 0 ? 0 : 1 / scale }
            let x = over(place.scale.x), y = over(place.scale.y)
            let turned = Matrix4x4(SIMD4(c * x, s * y, 0, 0), SIMD4(-s * x, c * y, 0, 0), SIMD4(0, 0, 1, 0),
                                   SIMD4(place.offset.x + 0.5 - (c - s) * x / 2, place.offset.y + 0.5 - (s + c) * y / 2, 0, 1))
            return MaterialProperty(.texture(.image(texture.image)), sampler: TextureSampler(wrapS: .clamp, wrapT: .clamp), contentsTransform: turned)
        }
    }
}

/// Whether an entity and those below it cast shadows from lights that cast them, as RealityKit's
/// `DynamicLightShadowComponent`; without one, they do, unless an entity above says not.
public struct DynamicLightShadowComponent: Component {
    public var castsShadow: Bool

    public init(castsShadow: Bool) {
        self.castsShadow = castsShadow
    }
}

/// An entity a view can look through, as RealityKit's `PerspectiveCamera`.
open class PerspectiveCamera: Entity, HasPerspectiveCamera {

    public required init() {
        super.init()
        camera = PerspectiveCameraComponent()
    }
}

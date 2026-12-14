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
        set {
            components[AnchoringComponent.self] = newValue
            transformMatrix = newValue.placement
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

/// An entity that holds what's below it to a target, as RealityKit's `AnchorEntity`. Without AR, `.world` places it;
/// other targets hold it at the origin.
open class AnchorEntity: Entity, HasAnchoring {

    public required init() {
        super.init()
        anchoring = AnchoringComponent(.world(transform: .identity))
    }

    public init(_ target: AnchoringComponent.Target) {
        super.init()
        anchoring = AnchoringComponent(target)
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

    /// Its shadows: with one, the light casts them.
    public var shadow: DirectionalLightComponent.Shadow? {
        get { components[DirectionalLightComponent.Shadow.self] }
        set { components[DirectionalLightComponent.Shadow.self] = newValue }
    }
}

public extension DirectionalLightComponent {

    /// Shadows for a directional light, as RealityKit's: with one on the light's entity, what casts shadows shades
    /// what the camera sees out to the maximum distance, in metres.
    struct Shadow: Component {
        public var maximumDistance: Float
        /// How far shadows are pushed from what casts them, so a surface doesn't shade itself: 1 is the usual amount.
        public var depthBias: Float

        public init(maximumDistance: Float = 5, depthBias: Float = 1) {
            self.maximumDistance = maximumDistance
            self.depthBias = depthBias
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

    /// Its shadows: with one, the light casts them.
    public var shadow: SpotLightComponent.Shadow? {
        get { components[SpotLightComponent.Shadow.self] }
        set { components[SpotLightComponent.Shadow.self] = newValue }
    }
}

public extension SpotLightComponent {

    /// Shadows for a spot light, as RealityKit's: with one on the light's entity, what casts shadows shades what's
    /// beyond it in the light's cone.
    struct Shadow: Component {
        /// How far shadows are pushed from what casts them, so a surface doesn't shade itself: 1 is the usual amount.
        public var depthBias: Float

        public init(depthBias: Float = 1) {
            self.depthBias = depthBias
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

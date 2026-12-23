import Foundation
import SceneCore

// Components that change how entities are drawn.

// MARK: - Facing the camera

/// Turns an entity, as it's drawn, to face the camera, as RealityKit's `BillboardComponent`: its +z toward the camera,
/// with the scene's up. Its transform stays as it is.
public struct BillboardComponent: Component, Hashable, Sendable {

    /// How far it turns: 0 for not at all, 1 for all the way.
    public var blendFactor: Float = 1

    public init() {}

    /// What an entity's world matrix becomes, seen from a point.
    func turned(_ world: Matrix4x4, toward eye: SIMD3<Float>) -> Matrix4x4 {
        var place = Transform(matrix: world)
        let toEye = eye - place.translation
        guard toEye.length > 1e-6, blendFactor > 0 else { return world }
        let z = toEye.normalized
        var x = SIMD3<Float>(0, 1, 0).cross(z)
        // Straight above or below there's no up to keep: the entity's own right stays.
        if x.length < 1e-4 { x = place.rotation.act(SIMD3(1, 0, 0)); x -= z * x.dot(z) }
        if x.length < 1e-4 { x = SIMD3(1, 0, 0) }
        x = x.normalized
        let y = z.cross(x)
        let facing = Transform(matrix: Matrix4x4(SIMD4(x, 0), SIMD4(y, 0), SIMD4(z, 0), SIMD4(0, 0, 0, 1))).rotation
        place.rotation = .slerp(from: place.rotation, to: facing, t: min(blendFactor, 1))
        return place.matrix
    }
}

// MARK: - Levels of detail

/// Entities of which one set is drawn at a time, by how large or near they're seen, as RealityKit's
/// `LevelOfDetailComponent`. The first level is the most detailed. With a threshold for each level but not the same
/// number of both, all are drawn.
public struct LevelOfDetailComponent: Component {

    public typealias DetailLevel = [Entity]

    /// Which level is drawn.
    public struct LevelSelection: Hashable, Sendable {
        /// The level, or nil for the strategy's.
        let level: Int?

        /// What the strategy chooses.
        public static let automatic = LevelSelection(level: nil)

        /// Always the one: the first for one there isn't.
        public static func fixed(_ level: Int) -> LevelSelection { LevelSelection(level: level) }
    }

    /// How a level is chosen.
    public struct SelectionStrategy {

        /// How large a box is seen, from each side, when a level gives way to the next.
        public struct ResolutionMetric {

            /// For a level, the pixels across the box it's good for at least, seen from each side.
            public struct DirectionalSwitchingResolutions: Hashable, Sendable {
                public var positiveX: Float = 0
                public var negativeX: Float = 0
                public var positiveY: Float = 0
                public var negativeY: Float = 0
                public var positiveZ: Float = 0
                public var negativeZ: Float = 0

                public init() {}

                public init(positiveX: Float, negativeX: Float, positiveY: Float, negativeY: Float, positiveZ: Float,
                            negativeZ: Float) {
                    self.positiveX = positiveX
                    self.negativeX = negativeX
                    self.positiveY = positiveY
                    self.negativeY = negativeY
                    self.positiveZ = positiveZ
                    self.negativeZ = negativeZ
                }

                /// The resolution seen from a direction, the sides weighted by how much each faces it.
                func resolution(from direction: SIMD3<Float>) -> Float {
                    let weights = direction * direction
                    return weights.x * (direction.x >= 0 ? positiveX : negativeX)
                        + weights.y * (direction.y >= 0 ? positiveY : negativeY)
                        + weights.z * (direction.z >= 0 ? positiveZ : negativeZ)
                }
            }

            public var switchingResolutions: [DirectionalSwitchingResolutions]

            /// In the entity's space.
            public let boundingBox: BoundingBox

            public init(switchingResolutions: [DirectionalSwitchingResolutions], boundingBox: BoundingBox) {
                self.switchingResolutions = switchingResolutions
                self.boundingBox = boundingBox
            }
        }

        enum Kind {
            case distance([Float])
            case area([Float])
            case resolution(ResolutionMetric)
        }

        let kind: Kind

        /// A level is drawn out to its distance, in metres from the camera to the entity; none past the last.
        public static func cameraDistance(_ thresholds: [Float]) -> SelectionStrategy {
            SelectionStrategy(kind: .distance(thresholds))
        }

        /// A level is drawn while the sphere about its entities covers at least its share of the view, 0 to 1; none
        /// below the last.
        public static func screenArea(_ thresholds: [Float]) -> SelectionStrategy {
            SelectionStrategy(kind: .area(thresholds))
        }

        /// A level is drawn while the box is seen at least as large as its resolution, in pixels; the last below all.
        /// RealityKit doesn't say how it measures this, and switches at other sizes.
        public static func resolutionMetric(switchingResolutions: [ResolutionMetric.DirectionalSwitchingResolutions],
                                            boundingBox: BoundingBox) -> SelectionStrategy {
            SelectionStrategy(kind: .resolution(ResolutionMetric(switchingResolutions: switchingResolutions,
                                                                 boundingBox: boundingBox)))
        }
    }

    public var levels: [DetailLevel]

    public var strategy: SelectionStrategy

    public var levelSelection = LevelSelection.automatic

    public init(levels: [DetailLevel], switchingAt strategy: SelectionStrategy) {
        self.levels = levels
        self.strategy = strategy
    }

    /// Gives an entity levels, each drawn out to a distance from the camera. The levels' entities join it, if they
    /// aren't below it already.
    @MainActor
    public static func addByCameraDistance(to entity: Entity, levels: [(entities: DetailLevel, maxDistance: Float)]) {
        add(levels.map(\.entities), to: entity, by: .cameraDistance(levels.map(\.maxDistance)))
    }

    @MainActor
    public static func addByScreenArea(to entity: Entity, levels: [(entities: DetailLevel, minArea: Float)]) {
        add(levels.map(\.entities), to: entity, by: .screenArea(levels.map(\.minArea)))
    }

    @MainActor
    public static func addByResolutionMetric(
        to entity: Entity,
        levels: [(entities: DetailLevel, switchingResolutions: SelectionStrategy.ResolutionMetric.DirectionalSwitchingResolutions)],
        boundingBox: BoundingBox
    ) {
        add(levels.map(\.entities), to: entity,
            by: .resolutionMetric(switchingResolutions: levels.map(\.switchingResolutions), boundingBox: boundingBox))
    }

    @MainActor
    private static func add(_ levels: [DetailLevel], to entity: Entity, by strategy: SelectionStrategy) {
        for level in levels {
            for part in level where part !== entity && !part.isDescendant(of: entity) { entity.addChild(part) }
        }
        entity.components.set(LevelOfDetailComponent(levels: levels, switchingAt: strategy))
    }

    /// The entities not drawn, seen through a camera by a view so many pixels high.
    @MainActor
    func hidden(for entity: Entity, camera: CameraUniforms, height: Float) -> Swift.Set<Entity> {
        guard !levels.isEmpty else { return [] }
        let shown: Int?
        if let fixed = levelSelection.level {
            shown = levels.indices.contains(fixed) ? fixed : 0
        } else {
            let world = entity.worldMatrix
            switch strategy.kind {
            case .distance(let limits):
                guard limits.count == levels.count else { return [] }
                let distance = (world.translation - camera.position).length
                shown = limits.firstIndex { distance <= $0 }
            case .area(let shares):
                guard shares.count == levels.count else { return [] }
                var bounds = BoundingBox.empty
                for part in levels.joined() { bounds.formUnion(part.visualBounds(relativeTo: nil)) }
                let area = Self.screenArea(of: bounds, camera: camera)
                shown = shares.firstIndex { area >= $0 }
            case .resolution(let metric):
                guard metric.switchingResolutions.count == levels.count else { return [] }
                let box = metric.boundingBox.transformed(by: world)
                let distance = (box.center - camera.position).length
                let size = (box.max - box.min).length / 3.0.squareRoot().asFloat
                let isParallel = camera.eye.w == 0
                let pixels = size * camera.projectionMatrix.columns.1.y * height / 2 / (isParallel ? 1 : max(distance, 1e-6))
                let toEye = (world.inverted ?? .identity).transformPoint(camera.position) - metric.boundingBox.center
                let direction = toEye.length > 0 ? toEye.normalized : SIMD3(0, 0, 1)
                shown = metric.switchingResolutions.firstIndex { pixels >= $0.resolution(from: direction) }
                    ?? levels.count - 1
            }
        }
        var hidden: Swift.Set<Entity> = []
        for (index, level) in levels.enumerated() where index != shown { hidden.formUnion(level) }
        if let shown { hidden.subtract(levels[shown]) }
        return hidden
    }

    /// The share of the view the sphere about a box covers.
    static func screenArea(of bounds: BoundingBox, camera: CameraUniforms) -> Float {
        guard !bounds.isEmpty else { return 0 }
        let radius = (bounds.max - bounds.min).length / 2
        let spread = camera.projectionMatrix.columns.0.x * camera.projectionMatrix.columns.1.y
        guard camera.eye.w != 0 else { return .pi / 4 * spread * radius * radius }
        let distance = (bounds.center - camera.position).length
        guard distance > radius else { return .infinity }
        return .pi / 4 * spread * radius * radius / (distance * distance - radius * radius)
    }
}

private extension Double {
    var asFloat: Float { Float(self) }
}

// MARK: - Order

/// Models drawn one after another in an order given them, as RealityKit's `ModelSortGroup`. Each group made is another.
public struct ModelSortGroup: Hashable, Sendable {

    /// When a group's depth is drawn, apart from its colours.
    public enum DepthPass: Hashable, Sendable {
        /// Before: only what's nearest shows.
        case prePass
        /// After: each is drawn over the ones before it.
        case postPass
    }

    /// Where a group is drawn among SwiftUI's views. Kept: there are none here.
    public enum PlanarUIPlacement: Hashable, Sendable {
        case alwaysBehind
        case inlineUI
        case alwaysInFront
    }

    private let id: UUID

    /// Nil for each model's depth with its colours.
    public let depthPass: DepthPass?

    public let planarUIPlacement: PlanarUIPlacement?

    private init(depthPass: DepthPass?, placement: PlanarUIPlacement?) {
        id = UUID()
        self.depthPass = depthPass
        planarUIPlacement = placement
    }

    public init(depthPass: DepthPass? = nil) {
        self.init(depthPass: depthPass, placement: nil)
    }

    public static let planarUIAlwaysBehind = ModelSortGroup(depthPass: nil, placement: .alwaysBehind)
    public static let planarUIInline = ModelSortGroup(depthPass: nil, placement: .inlineUI)
    public static let planarUIAlwaysInFront = ModelSortGroup(depthPass: nil, placement: .alwaysInFront)
}

/// Puts an entity's model in a group's order, as RealityKit's `ModelSortGroupComponent`: lower orders are drawn first.
/// A group is drawn where the farthest of its models would be.
public struct ModelSortGroupComponent: Component, Hashable, Sendable {

    public var group: ModelSortGroup
    public var order: Int32

    public init(group: ModelSortGroup, order: Int32) {
        self.group = group
        self.order = order
    }
}

// MARK: - Debugging

/// Draws one part of what makes up a model's look in place of it, as RealityKit's `ModelDebugOptionsComponent`.
public struct ModelDebugOptionsComponent: Component, Hashable, Sendable {

    /// What's drawn. The surface's own vectors, texture coordinates and light apart from the rest are kept, and draw
    /// the model as it is.
    public enum VisualizationMode: String, Hashable, Sendable {
        case none = "None"
        case normal = "DerivedNormal"
        case tangent = "DerivedTangent"
        case bitangent = "DerivedBitangent"
        case baseColor = "DerivedBaseColor"
        case textureCoordinates = "VertexUV"
        case finalColor = "FinalColor"
        case finalAlpha = "FinalAlpha"
        case roughness = "DerivedRoughness"
        case metallic = "DerivedMetallic"
        case ambientOcclusion = "DerivedAmbientOcclusion"
        case specular = "DerivedSpecular"
        case emissive = "DerivedEmissive"
        case clearcoat = "DerivedClearcoat"
        case clearcoatRoughness = "DerivedClearcoatRoughness"
        case clearcoatNormal = "DerivedClearcoatNormal"
        case lightingDiffuse = "IlluminationDiffuse"
        case lightingSpecular = "IlluminationSpecular"
    }

    public let visualizationMode: VisualizationMode

    public init(visualizationMode: VisualizationMode = .none) {
        self.visualizationMode = visualizationMode
    }

    /// A material that shows only the part.
    func visualized(_ material: MaterialDescriptor, opacity: Float) -> MaterialDescriptor {
        func gray(_ value: Float) -> MaterialProperty { .color(SIMD4(value, value, value, 1)) }
        func shown(_ property: MaterialProperty) -> MaterialProperty {
            if case .scalar(let value) = property.contents { return gray(value) }
            return property
        }
        let contents: MaterialProperty
        switch visualizationMode {
        case .none, .finalColor, .normal, .tangent, .bitangent, .textureCoordinates, .specular, .clearcoatNormal,
             .lightingDiffuse, .lightingSpecular: return material
        case .baseColor: contents = material.diffuse
        case .emissive: contents = material.emission
        case .roughness: contents = shown(material.roughness)
        case .metallic: contents = shown(material.metalness)
        case .ambientOcclusion:
            if case .none = material.ambientOcclusion.contents { contents = gray(1) } else { contents = material.ambientOcclusion }
        case .clearcoat: contents = gray(material.clearcoat)
        case .clearcoatRoughness: contents = gray(material.clearcoatRoughness)
        case .finalAlpha: contents = gray(material.isTranslucent ? material.transparency * opacity : opacity)
        }
        var shown = MaterialDescriptor(lightingModel: .unlit, diffuse: contents)
        shown.isDoubleSided = material.isDoubleSided
        shown.cullMode = material.cullMode
        shown.alphaMode = .opaque
        if visualizationMode == .baseColor { shown.diffuseFactor = material.diffuseFactor }
        if visualizationMode == .emissive { shown.diffuseFactor = SIMD4(material.emissionFactor, 1) }
        return shown
    }
}

// MARK: - Light

/// How much the view's environment lights an entity and those below it, as RealityKit's
/// `EnvironmentLightingConfigurationComponent`.
public struct EnvironmentLightingConfigurationComponent: Component, Hashable, Sendable {

    /// 1 for all of it, 0 for none.
    public var environmentLightingWeight: Float

    public init(environmentLightingWeight: Float = 1.0) {
        self.environmentLightingWeight = environmentLightingWeight
    }
}

/// An environment that lights a scene from within it, as RealityKit's `VirtualEnvironmentProbeComponent`. Without one
/// of the view's, the first active probe's lights the scene.
public struct VirtualEnvironmentProbeComponent: Component {

    public struct Probe {
        public var environment: EnvironmentResource
        /// The light is scaled by 2 to this power.
        public var intensityExponent: Float

        public init(environment: EnvironmentResource, intensityExponent: Float = 0) {
            self.environment = environment
            self.intensityExponent = intensityExponent
        }
    }

    public enum Source {
        case none
        case single(Probe)
        /// Two, and how far from the first toward the second, 0 to 1.
        case blend(from: Probe, to: Probe, t: Float)
    }

    /// Where a probe's light reaches. Only `global` probes light here; local ones are kept.
    public struct Influence: Hashable, Sendable {
        enum Kind: Hashable, Sendable {
            case global
            case local(parallax: BoundingBox, influence: BoundingBox, blendDistance: Float)
        }

        let kind: Kind

        public static var global: Influence { Influence(kind: .global) }

        public static func local(parallaxBounds: BoundingBox, blendDistance: Float) -> Influence {
            local(parallaxBounds: parallaxBounds, influenceBounds: parallaxBounds, blendDistance: blendDistance)
        }

        public static func local(parallaxBounds: BoundingBox, influenceBounds: BoundingBox,
                                 blendDistance: Float) -> Influence {
            Influence(kind: .local(parallax: parallaxBounds, influence: influenceBounds, blendDistance: blendDistance))
        }
    }

    public var source: Source

    public var influence: Influence

    public init(source: Source = .none) {
        self.init(source: source, influence: .global)
    }

    public init(source: Source = .none, influence: Influence = .global) {
        self.source = source
        self.influence = influence
    }

    /// The light it gives the whole scene.
    var lighting: EnvironmentLighting? {
        guard case .global = influence.kind else { return nil }
        func one(_ probe: Probe) -> EnvironmentLighting {
            EnvironmentLighting(map: probe.environment.map, intensity: Elementary.pow(2, probe.intensityExponent))
        }
        switch source {
        case .none: return nil
        case .single(let probe): return one(probe)
        case .blend(let first, let second, let t):
            if t <= 0 { return one(first) }
            if t >= 1 { return one(second) }
            let exponent = first.intensityExponent + (second.intensityExponent - first.intensityExponent) * t
            return EnvironmentLighting(map: first.environment.map, intensity: Elementary.pow(2, exponent),
                                       blendedMap: second.environment.map, blend: t)
        }
    }
}

/// Whether an entity's model casts a soft shadow on what's beneath it, and takes others', as RealityKit's
/// `GroundingShadowComponent`. Kept, not drawn, as RealityKit draws none on a Mac.
public struct GroundingShadowComponent: Component, Hashable, Sendable {

    /// How its shadow's drawn close to what's really there.
    public enum FadeBehaviorNearPhysicalObjects: Hashable, Sendable {
        case `default`
        case fade
        case constant
    }

    public var castsShadow: Bool
    public var receivesShadow: Bool
    /// Kept: there's nothing real here for it to fade near.
    public var fadeBehaviorNearPhysicalObjects = FadeBehaviorNearPhysicalObjects.default

    public init(castsShadow: Bool, receivesShadow: Bool, fadeBehaviorNearPhysicalObjects: FadeBehaviorNearPhysicalObjects) {
        self.init(castsShadow: castsShadow, receivesShadow: receivesShadow)
        self.fadeBehaviorNearPhysicalObjects = fadeBehaviorNearPhysicalObjects
    }

    public init(castsShadow: Bool) {
        self.init(castsShadow: castsShadow, receivesShadow: castsShadow)
    }

    public init(castsShadow: Bool, receivesShadow: Bool) {
        self.castsShadow = castsShadow
        self.receivesShadow = receivesShadow
    }
}

/// Light measured at points beforehand, as RealityKit's `DiffuseProbeResource`.
public final class DiffuseProbeResource: Resource, Sendable {

    let positions: [SIMD3<Float>]
    /// For each point, red, green and blue as four spherical-harmonic coefficients.
    let coefficients: [[SIMD4<Float>]]
    let tetrahedra: [SIMD4<UInt16>]

    init(positions: [SIMD3<Float>], channels: [[SIMD4<Float>]], tetrahedronIndices: [SIMD4<UInt16>]) throws {
        guard positions.count == channels.count else {
            throw RealityKitError.unreadable("\(positions.count) light probes with \(channels.count) sets of coefficients")
        }
        guard tetrahedronIndices.allSatisfy({ $0.max() < positions.count }) else {
            throw RealityKitError.unreadable("a light probe tetrahedron names a probe there isn't")
        }
        self.positions = positions
        coefficients = channels
        tetrahedra = tetrahedronIndices
    }

    @available(macOS 26.0, iOS 26.0, tvOS 26.0, watchOS 26.0, visionOS 26.0, *)
    public convenience init(positions: [SIMD3<Float>], coefficients: [InlineArray<3, SIMD4<Float>>],
                            tetrahedronIndices: [SIMD4<UInt16>]) throws {
        try self.init(positions: positions, channels: coefficients.map { [$0[0], $0[1], $0[2]] },
                      tetrahedronIndices: tetrahedronIndices)
    }

    /// The light at a point, from the probes around it; nil outside them.
    func light(at point: SIMD3<Float>) -> ProbeLight? {
        for tetrahedron in tetrahedra {
            let corners = (0..<4).map { Int(tetrahedron[$0]) }
            let a = positions[corners[0]], b = positions[corners[1]] - a, c = positions[corners[2]] - a, d = positions[corners[3]] - a
            let volume = b.dot(c.cross(d))
            guard abs(volume) > 1e-12 else { continue }
            let p = point - a
            let second = p.dot(c.cross(d)) / volume, third = b.dot(p.cross(d)) / volume, fourth = b.dot(c.cross(p)) / volume
            let weights = [1 - second - third - fourth, second, third, fourth]
            guard weights.allSatisfy({ $0 >= -1e-5 }) else { continue }
            var channels = [SIMD4<Float>](repeating: .zero, count: 3)
            for (corner, weight) in zip(corners, weights) {
                for channel in 0..<3 { channels[channel] += coefficients[corner][channel] * weight }
            }
            func harmonic(_ i: Int) -> SIMD3<Float> { SIMD3(channels[0][i], channels[1][i], channels[2][i]) }
            return ProbeLight(constant: harmonic(0), x: harmonic(1), y: harmonic(2), z: harmonic(3))
        }
        return nil
    }
}

/// Probes that light the entities that name their entity, as RealityKit's `DiffuseLightProbeGroupComponent`: an entity
/// within one of the tetrahedra they make is lit by its four, the nearest most, and one outside them all by none.
public struct DiffuseLightProbeGroupComponent: Component {
    public var resource: DiffuseProbeResource

    public init(resource: DiffuseProbeResource) {
        self.resource = resource
    }
}

/// Lights an entity by a group of probes, as RealityKit's `DiffuseLightProbeReceiverComponent`, with what else does.
public struct DiffuseLightProbeReceiverComponent: Component, Equatable {
    public var probeGroup: Entity

    public init(probeGroup: Entity) {
        self.probeGroup = probeGroup
    }
}

// MARK: - Worlds and culling

/// Puts what's below its entity in a world of its own, seen only through a portal, as RealityKit's `WorldComponent`:
/// the scene doesn't draw it but through a `PortalComponent`, and lights in one light nothing in the other.
public struct WorldComponent: Component, Hashable, Sendable {
    public init() {}
}

/// Whether an entity is skipped when others hide it, as RealityKit's `OcclusionCullingComponent`. Kept: nothing is
/// skipped, which draws the same.
public struct OcclusionCullingComponent: Component, Hashable, Sendable {
    public var isEnabled: Bool

    public init(isEnabled: Bool) {
        self.isEnabled = isEnabled
    }
}

/// How finely an entity is seen, as RealityKit's `AdaptiveResolutionComponent`, which a view keeps up to date as it
/// draws.
public struct AdaptiveResolutionComponent: Component, Hashable, Sendable {

    /// The pixels a metre of it covers, at its distance from the camera.
    public internal(set) var pixelsPerMeter: Float = 0

    public init() {}
}

/// A box, in its entity's space, outside of which the entity isn't drawn, as RealityKit's `ClippingComponent`. Its edges
/// are sharp: how they'd fade is kept.
public struct ClippingComponent: Component, Equatable {

    /// How the edges of the box fade.
    public struct FeatheredEdge: Equatable, Sendable {

        public enum Falloff: Hashable, Sendable {
            case linear
            case cubic
        }

        public var positiveEdgeInset: SIMD3<Float>
        public var negativeEdgeInset: SIMD3<Float>
        public var falloff: Falloff

        public init(symmetricEdgeInset: SIMD3<Float> = .zero, falloff: Falloff = .linear) {
            positiveEdgeInset = symmetricEdgeInset
            negativeEdgeInset = symmetricEdgeInset
            self.falloff = falloff
        }

        public static var none: FeatheredEdge { FeatheredEdge() }
    }

    public var bounds: BoundingBox
    public var shouldClipChildren = false
    public var shouldClipSelf = true
    public var featheredEdge = FeatheredEdge.none

    public init(bounds: BoundingBox) {
        self.bounds = bounds
    }
}

/// A material laid over the lit surfaces within a box, as RealityKit's `PhysicallyBasedDecalComponent`: it's cast from the
/// entity down its -z, its image's top toward +y. As RealityKit draws it on a Mac, surfaces keep their own opacity,
/// roughness, metalness and specular unless the decal has textures of them, and `receiverEntities` leaves none out.
public struct PhysicallyBasedDecalComponent: Component {

    public var baseColor: PhysicallyBasedMaterial.BaseColor?
    public var normal: PhysicallyBasedMaterial.Normal?
    public var roughness: PhysicallyBasedMaterial.Roughness?
    public var metallic: PhysicallyBasedMaterial.Metallic?
    public var specular: PhysicallyBasedMaterial.Specular?
    public var emissive: PhysicallyBasedMaterial.EmissiveColor?
    public var opacity: PhysicallyBasedMaterial.Opacity?
    /// The entities it's meant for. Kept: it's laid on all.
    public var receiverEntities: Swift.Set<Entity> = []
    public var sortOrder: Int32 = 0
    public var layers: RenderLayer.Set = [.defaultLayer]
    public var bounds = SIMD3<Float>(repeating: 1)

    public init() {}

    public init(baseColor: PhysicallyBasedMaterial.BaseColor) {
        self.baseColor = baseColor
    }

    /// The box it's laid on what's in, in its entity's space.
    var box: BoundingBox { BoundingBox(min: SIMD3(-bounds.x / 2, -bounds.y / 2, -bounds.z), max: SIMD3(bounds.x / 2, bounds.y / 2, 0)) }

    /// From its entity's space to its images'.
    private var projection: Matrix4x4 {
        Matrix4x4(translation: SIMD3(0.5, 0.5, 0)) * Matrix4x4(scale: SIMD3(1 / max(bounds.x, 1e-6), -1 / max(bounds.y, 1e-6), 1))
    }

    /// It laid over a draw; nil where it shows nothing.
    func laid(over draw: DrawCall, at place: Matrix4x4) -> DrawCall? {
        guard draw.material.lightingModel == .physicallyBased, draw.material.writesToColorBuffer,
              baseColor != nil || emissive != nil, let inverse = place.inverted,
              draw.mesh.bounds.transformed(by: inverse * draw.worldTransform).intersects(box) else { return nil }
        func drawn(_ texture: PhysicallyBasedMaterial.Texture) -> MaterialProperty {
            var property = texture.property()
            property.mappingChannel = MaterialProperty.projectedChannel
            (property.sampler.wrapS, property.sampler.wrapT) = (.clamp, .clamp)
            return property
        }
        var call = draw
        var material = draw.material
        // The surface's own shape, without what else its shaders do to its colours.
        material.shaderModifiers = material.shaderModifiers.filter { $0.key == .geometry }
        material.emission = MaterialProperty()
        material.emissionFactor = SIMD3(repeating: 1)
        if let emissive {
            let color = emissive.color.linearRGBA.xyz
            if let texture = emissive.texture {
                material.emission = drawn(texture)
                material.emissionFactor = color
            } else {
                material.emission = .color(SIMD4(color, 1))
            }
        }
        var layers = material.layers ?? SurfaceLayers()
        layers.opacityTexture = MaterialProperty()
        material.transparency = 1
        if let opacity, let texture = opacity.texture {
            layers.opacityTexture = drawn(texture)
            material.transparency = min(max(opacity.scale, 0), 1)
        }
        if let baseColor {
            material.diffuse = baseColor.texture.map(drawn) ?? .color(baseColor.tint.linearRGBA)
            material.diffuseFactor = baseColor.texture == nil ? SIMD4(repeating: 1) : baseColor.tint.linearRGBA
            if let texture = normal?.texture { material.normal = drawn(texture) }
            if let metallic, let texture = metallic.texture {
                material.metalness = drawn(texture)
                material.metalnessFactor = metallic.scale
            }
            if let roughness, let texture = roughness.texture {
                material.roughness = drawn(texture)
                material.roughnessFactor = roughness.scale
            }
            if let specular, let texture = specular.texture {
                layers.specular = specular.scale
                layers.specularTexture = drawn(texture)
            }
            material.blendMode = .alpha
        } else {
            // Light of its own, over the surface as it is.
            material.lightingModel = .unlit
            material.diffuse = .color(SIMD4(0, 0, 0, 1))
            material.diffuseFactor = SIMD4(repeating: 1)
            material.blendMode = .add
        }
        material.layers = layers
        material.alphaMode = .blend
        material.writesToDepthBuffer = false
        call.material = material
        call.castsShadow = false
        call.projection = projection * inverse
        call.clip = ClipVolume(planes: (draw.clip?.planes ?? []) + ClipVolume.planes(around: box, placed: place), cutOut: draw.clip?.cutOut ?? [])
        return call
    }
}

// MARK: - The picture

/// How a picture's bright and dark parts are fitted to a display, as RealityKit's `ToneMappingComponent`. One anywhere in a
/// scene is the whole picture's.
public struct ToneMappingComponent: Component, Hashable, Sendable {

    public var exposure: Float
    public var toeStrength: Float
    public var toeLength: Float
    public var shoulderStrength: Float
    public var shoulderLength: Float
    public var shoulderAngle: Float

    public init(exposure: Float = 0.0, toeStrength: Float = 0.25, toeLength: Float = 0.37, shoulderStrength: Float = 1.0,
                shoulderLength: Float = 0.7, shoulderAngle: Float = 1.0) {
        self.exposure = exposure
        self.toeStrength = toeStrength
        self.toeLength = toeLength
        self.shoulderStrength = shoulderStrength
        self.shoulderLength = shoulderLength
        self.shoulderAngle = shoulderAngle
    }

    var curve: ToneCurve {
        ToneCurve(exposure: exposure, toeStrength: toeStrength, toeLength: toeLength, shoulderStrength: shoulderStrength,
                  shoulderLength: shoulderLength, shoulderAngle: shoulderAngle)
    }
}

/// Makes bright parts glow, as RealityKit's `BloomComponent`, where frames are drawn with more light than shows.
public struct BloomComponent: Component, Hashable, Sendable {

    public struct BloomScope: Hashable, Sendable {
        let isHierarchical: Bool

        /// Only what's below the entity glows.
        public static let hierarchical = BloomScope(isHierarchical: true)
        public static let unbounded = BloomScope(isHierarchical: false)
    }

    public var scope: BloomScope

    public init() {
        self.init(scope: .unbounded)
    }

    public init(scope: BloomScope = .unbounded) {
        self.scope = scope
    }
}

/// How bright parts glow, as RealityKit's `BloomOptionsComponent`. One anywhere in a scene is the whole picture's.
public struct BloomOptionsComponent: Component, Hashable, Sendable {
    public var strength: Float = 0.25
    public var threshold: Float = 1
    public var blurRadius: Float = 6

    public init() {}
}

/// How edges are smoothed, as RealityKit's `AntialiasingMode`.
public enum AntialiasingMode: Hashable, Sendable {
    case none
    case multisample4X
}

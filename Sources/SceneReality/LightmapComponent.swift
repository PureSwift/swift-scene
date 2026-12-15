import SceneCore

/// Light worked out beforehand and kept in textures, as RealityKit's `LightmapResource`: an atlas, and where in it each
/// entity's parts are, by their meshes' second texture coordinates.
public final class LightmapResource: Resource, Sendable {

    /// What a texture holds.
    public enum BakeType: Hashable, Sendable {
        /// How open a place is, in red: 1 for wholly.
        case ambientOcclusion
        /// The light that reaches a place after bouncing, linear.
        case indirectDiffuseIrradiance
        /// The surface as it looks, lit.
        case finalShadedColor
    }

    /// A rectangle of one of the atlas's textures.
    public struct AtlasReference: Hashable, Sendable {
        public var atlasTextureIndex: Int
        public var atlasTextureSlice: Int
        public var uvOffset: SIMD2<Float>
        public var uvScale: SIMD2<Float>

        /// The whole of the first.
        public init() {
            atlasTextureIndex = 0
            atlasTextureSlice = 0
            uvOffset = .zero
            uvScale = SIMD2(1, 1)
        }
    }

    public struct AmbientOcclusionBakeDescriptor: Hashable, Sendable {
        let source: AtlasReference
        public init(sourceAtlasReference: AtlasReference) { source = sourceAtlasReference }
    }

    public struct IndirectDiffuseIrradianceBakeDescriptor: Hashable, Sendable {
        let source: AtlasReference
        public init(sourceAtlasReference: AtlasReference) { source = sourceAtlasReference }
    }

    public struct FinalShadedColorBakeDescriptor: Hashable, Sendable {
        let source: AtlasReference
        public init(sourceAtlasReference: AtlasReference) { source = sourceAtlasReference }
    }

    public enum BakeDescriptor: Hashable, Sendable {
        case ambientOcclusion(AmbientOcclusionBakeDescriptor)
        case indirectDiffuseIrradiance(IndirectDiffuseIrradianceBakeDescriptor)
        case finalShadedColor(FinalShadedColorBakeDescriptor)

        public var bakeType: BakeType {
            switch self {
            case .ambientOcclusion: .ambientOcclusion
            case .indirectDiffuseIrradiance: .indirectDiffuseIrradiance
            case .finalShadedColor: .finalShadedColor
            }
        }

        var source: AtlasReference {
            switch self {
            case .ambientOcclusion(let bake): bake.source
            case .indirectDiffuseIrradiance(let bake): bake.source
            case .finalShadedColor(let bake): bake.source
            }
        }
    }

    /// One part's light.
    public struct MeshPartLightmapDescriptor: Hashable, Sendable {
        let bake: BakeDescriptor

        public init(bakeDescriptor: BakeDescriptor) throws {
            guard bakeDescriptor.source.atlasTextureIndex >= 0, bakeDescriptor.source.atlasTextureSlice >= 0 else {
                throw RealityKitError.unreadable("A lightmap's atlas texture and slice are 0 or more")
            }
            bake = bakeDescriptor
        }
    }

    /// An entity's, part by part; a part past the last is lit as the last.
    public struct EntityLightmapDescriptor: Hashable, Sendable {
        let parts: [MeshPartLightmapDescriptor]

        public init(perPartData: [MeshPartLightmapDescriptor]) throws {
            parts = perPartData
        }
    }

    let textures: [TextureResource]
    let entities: [EntityLightmapDescriptor]

    public convenience init(perEntityData: [EntityLightmapDescriptor]) throws {
        try self.init(textures: [], entities: perEntityData)
    }

    /// Throws for a part whose texture or slice isn't in the atlas.
    public convenience init(atlasTextures: [TextureResource], perEntityData: [EntityLightmapDescriptor]) throws {
        for part in perEntityData.flatMap(\.parts) {
            let source = part.bake.source
            guard atlasTextures.indices.contains(source.atlasTextureIndex),
                  source.atlasTextureSlice < atlasTextures[source.atlasTextureIndex].images.count else {
                throw RealityKitError.unreadable("No slice \(source.atlasTextureSlice) of texture \(source.atlasTextureIndex) in the lightmap's atlas")
            }
        }
        try self.init(textures: atlasTextures, entities: perEntityData)
    }

    private init(textures: [TextureResource], entities: [EntityLightmapDescriptor]) throws {
        self.textures = textures
        self.entities = entities
    }

    /// Each kind of light it has.
    public var bakeTypes: [BakeType] {
        var types: [BakeType] = []
        for part in entities.flatMap(\.parts) where !types.contains(part.bake.bakeType) { types.append(part.bake.bakeType) }
        return types
    }

    /// How many entities have parts in it.
    public var entityCount: Int { entities.count { !$0.parts.isEmpty } }
}

/// Lights an entity's models with light worked out beforehand, as RealityKit's `LightmapComponent`. The OpenGL backends
/// draw it; materials with a surface shader of their own are drawn without it.
public struct LightmapComponent: Component {

    /// Which of the resource's entities an entity is.
    public typealias EntityIndex = Int

    /// Draws a part as its final shaded colour, with no lighting. A lightmap of that kind is drawn so whatever the
    /// material, which this stands for.
    public struct FinalShadedColorBakeMaterial: DescribedMaterial {
        public init() {}

        var descriptor: MaterialDescriptor { MaterialDescriptor(lightingModel: .unlit) }
    }

    public var lightmap: LightmapResource

    /// How much of the indirect light there is.
    public var indirectIrradianceContributionScale: Float = 1

    /// The entities lit, the component's own or below it. With none the component's own is the resource's first.
    public var entityIndexInLightmapResource: [Entity: EntityIndex] = [:]

    public init(resource: LightmapResource) {
        lightmap = resource
    }

    /// The light of one of an entity's parts.
    func bake(of entity: Entity, owner: Entity, part: Int) -> LightmapResource.BakeDescriptor? {
        guard let index = entityIndexInLightmapResource.isEmpty ? (entity === owner ? 0 : nil) : entityIndexInLightmapResource[entity],
              lightmap.entities.indices.contains(index) else { return nil }
        let parts = lightmap.entities[index].parts
        return parts.isEmpty ? nil : parts[min(part, parts.count - 1)].bake
    }

    /// A material lit by one.
    func lit(_ material: MaterialDescriptor, by bake: LightmapResource.BakeDescriptor) -> MaterialDescriptor {
        let source = bake.source
        guard lightmap.textures.indices.contains(source.atlasTextureIndex), material.shaderModifiers[.surface] == nil,
              case .none = material.custom.contents else { return material }
        let images = lightmap.textures[source.atlasTextureIndex].images
        guard images.indices.contains(source.atlasTextureSlice) else { return material }
        var material = material
        if bake.bakeType == .finalShadedColor { material.lightingModel = .unlit }
        material.custom = MaterialProperty(.texture(.image(images[source.atlasTextureSlice])),
                                           sampler: TextureSampler(wrapS: .clamp, wrapT: .clamp))
        let use = switch bake.bakeType {
        case .ambientOcclusion: "_surface.ambientOcclusion *= light.r;"
        // Irradiance, so a diffuse surface gives off its colour's share of it over pi.
        case .indirectDiffuseIrradiance:
            "_surface.emission.rgb += light.rgb * lightmap_scale * _surface.diffuse.rgb * (1.0 - _surface.metalness) / 3.14159265;"
        case .finalShadedColor: "_surface.diffuse = vec4(light.rgb, 1.0);"
        }
        material.shaderModifiers[.surface] = """
        #pragma arguments
        vec4 lightmap_place;
        float lightmap_scale;
        #pragma body
        // The atlas's coordinates run up, and images' rows down.
        vec2 place = vec2(v_textureCoordinate1.x, 1.0 - v_textureCoordinate1.y) * lightmap_place.zw + lightmap_place.xy;
        vec4 light = texture(u_customTexture, vec2(place.x, 1.0 - place.y));
        \(use)
        """
        material.shaderUniforms["lightmap_place"] = .vector4(SIMD4(source.uvOffset.x, source.uvOffset.y, source.uvScale.x, source.uvScale.y))
        material.shaderUniforms["lightmap_scale"] = .float(indirectIrradianceContributionScale)
        return material
    }
}

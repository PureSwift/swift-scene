/// How a shader graph's surface is lit, as RealityKit's `LightingModel`. Lit surfaces are lit as `PhysicallyBasedMaterial`
/// is, whatever the finer choices, which are kept.
public enum LightingModel: Hashable, Sendable {
    case lit(LitLightingModel)
    case unlit(UnlitLightingModel)
    /// Drawn as lit.
    case hair(HairLightingModel)

    public static func lit(diffuseModel: LitLightingModel.DiffuseModel = .hammon, specularModel: LitLightingModel.SpecularModel = .ggx,
                           isSubsurfaceScatteringEnabled: Bool = false, isMultiscatteringEnabled: Bool = true,
                           isBentNormalEnabled: Bool = false, isClearcoatEnabled: Bool = false) -> LightingModel {
        var model = LitLightingModel()
        model.diffuseModel = diffuseModel
        model.specularModel = specularModel
        model.isSubsurfaceScatteringEnabled = isSubsurfaceScatteringEnabled
        model.isMultiscatteringEnabled = isMultiscatteringEnabled
        model.isBentNormalEnabled = isBentNormalEnabled
        model.isClearcoatEnabled = isClearcoatEnabled
        return .lit(model)
    }

    public static func unlit(isTonemappingEnabled: Bool = true) -> LightingModel {
        var model = UnlitLightingModel()
        model.isTonemappingEnabled = isTonemappingEnabled
        return .unlit(model)
    }

    public static func hair() -> LightingModel { .hair(HairLightingModel()) }
}

public struct LitLightingModel: Hashable, Sendable {

    public enum DiffuseModel: Hashable, Sendable { case hammon, lambertian, orenNayar }
    public enum SpecularModel: Hashable, Sendable { case ggx, anisotropicGGX, blinnPhong, sheen }

    public var diffuseModel = DiffuseModel.hammon
    public var specularModel = SpecularModel.ggx
    public var isSubsurfaceScatteringEnabled = false
    public var isMultiscatteringEnabled = true
    public var isBentNormalEnabled = false
    public var isClearcoatEnabled = false

    public init() {}
}

public struct UnlitLightingModel: Hashable, Sendable {

    public var isTonemappingEnabled = true

    public init() {}
}

public struct HairLightingModel: Hashable, Sendable {
    public init() {}
}

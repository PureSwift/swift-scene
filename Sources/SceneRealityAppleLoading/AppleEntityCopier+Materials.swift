#if os(macOS) || os(iOS) || os(visionOS)
import Foundation
import RealityKit
import SceneCore
import SceneReality

/// A number and the texture it scales.
private protocol ScaledParameter {
    init(scale: Float, texture: SceneReality.MaterialParameters.Texture?)
}
extension SceneReality.PhysicallyBasedMaterial.Roughness: ScaledParameter {}
extension SceneReality.PhysicallyBasedMaterial.Metallic: ScaledParameter {}

@available(macOS 15, iOS 18, macCatalyst 18, visionOS 2, *)
extension AppleEntityCopier {

    mutating func material(_ source: any RealityKit.Material) -> any SceneReality.Material {
        switch source {
        case let source as RealityKit.PhysicallyBasedMaterial: return material(source)
        case let source as RealityKit.SimpleMaterial:
            var material = SceneReality.SimpleMaterial()
            material.color = .init(tint: source.color.tint, texture: texture(source.color.texture))
            material.roughness = scalar(source.roughness)
            material.metallic = scalar(source.metallic)
            material.faceCulling = Self.culling(source.faceCulling)
            material.triangleFillMode = source.triangleFillMode == .lines ? .lines : .fill
            material.readsDepth = source.readsDepth
            material.writesDepth = source.writesDepth
            return material
        case let source as RealityKit.UnlitMaterial:
            var material = SceneReality.UnlitMaterial()
            material.color = .init(tint: source.color.tint, texture: texture(source.color.texture))
            material.blending = blending(source.blending)
            material.opacityThreshold = source.opacityThreshold
            material.faceCulling = Self.culling(source.faceCulling)
            material.triangleFillMode = source.triangleFillMode == .lines ? .lines : .fill
            material.readsDepth = source.readsDepth
            material.writesDepth = source.writesDepth
            material.textureCoordinateTransform = Self.placing(source.textureCoordinateTransform)
            return material
        case is RealityKit.OcclusionMaterial: return SceneReality.OcclusionMaterial()
        default:
            miss("\(type(of: source)), drawn plain")
            return SceneReality.PhysicallyBasedMaterial()
        }
    }

    private mutating func scalar<Value: ScaledParameter>(_ source: RealityKit.MaterialScalarParameter) -> Value {
        switch source {
        case .float(let scale): Value(scale: scale, texture: nil)
        case .texture(let resource): Value(scale: 1, texture: texture(resource).map { .init($0) })
        @unknown default: Value(scale: 1, texture: nil)
        }
    }

    private static func culling(_ value: RealityKit.MaterialParameterTypes.FaceCulling) -> SceneReality.MaterialParameterTypes.FaceCulling {
        switch value {
        case .front: .front
        case .none: .none
        default: .back
        }
    }

    private static func placing(_ value: RealityKit.MaterialParameterTypes.TextureCoordinateTransform)
        -> SceneReality.MaterialParameterTypes.TextureCoordinateTransform {
        .init(offset: value.offset, scale: value.scale, rotation: value.rotation)
    }

    private mutating func blending(_ value: RealityKit.PhysicallyBasedMaterial.Blending) -> SceneReality.PhysicallyBasedMaterial.Blending {
        if case .transparent(let opacity) = value {
            return .transparent(opacity: .init(scale: opacity.scale, texture: texture(opacity.texture)))
        }
        return .opaque
    }

    private mutating func material(_ source: RealityKit.PhysicallyBasedMaterial) -> SceneReality.PhysicallyBasedMaterial {
        var material = SceneReality.PhysicallyBasedMaterial()
        material.baseColor = .init(tint: source.baseColor.tint, texture: texture(source.baseColor.texture))
        material.metallic = .init(scale: source.metallic.scale, texture: texture(source.metallic.texture))
        material.roughness = .init(scale: source.roughness.scale, texture: texture(source.roughness.texture))
        material.emissiveColor = .init(color: source.emissiveColor.color, texture: texture(source.emissiveColor.texture))
        material.emissiveIntensity = source.emissiveIntensity
        material.normal = .init(texture: texture(source.normal.texture))
        material.ambientOcclusion = .init(texture: texture(source.ambientOcclusion.texture))
        material.blending = blending(source.blending)
        material.opacityThreshold = source.opacityThreshold
        material.faceCulling = Self.culling(source.faceCulling)
        material.triangleFillMode = source.triangleFillMode == .lines ? .lines : .fill
        material.readsDepth = source.readsDepth
        material.writesDepth = source.writesDepth
        material.textureCoordinateTransform = Self.placing(source.textureCoordinateTransform)
        material.secondaryTextureCoordinateTransform = Self.placing(source.secondaryTextureCoordinateTransform)
        // One made of a USD mesh's display colour says it has a clearcoat of 1, and is drawn without.
        let isDisplayColor = source.name?.contains("_baseColor_") == true && source.clearcoat.scale == 1 && source.clearcoat.texture == nil
        material.clearcoat = isDisplayColor ? 0.0 : .init(scale: source.clearcoat.scale, texture: texture(source.clearcoat.texture))
        material.clearcoatRoughness = .init(scale: source.clearcoatRoughness.scale, texture: texture(source.clearcoatRoughness.texture))
        material.clearcoatNormal = .init(texture: texture(source.clearcoatNormal.texture))
        material.specular = .init(scale: source.specular.scale, texture: texture(source.specular.texture))
        material.sheen = source.sheen.map { .init(tint: $0.tint, texture: texture($0.texture)) }
        material.anisotropyLevel = .init(scale: source.anisotropyLevel.scale, texture: texture(source.anisotropyLevel.texture))
        material.anisotropyAngle = .init(scale: source.anisotropyAngle.scale, texture: texture(source.anisotropyAngle.texture))
        return material
    }
}
#endif

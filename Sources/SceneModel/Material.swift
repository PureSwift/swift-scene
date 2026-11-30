#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif
import SceneCore

/// What a material property means (`MDLMaterialSemantic`), with Model I/O's raw values.
public struct MaterialSemantic: RawRepresentable, Hashable, Sendable {
    public var rawValue: UInt
    public init(rawValue: UInt) { self.rawValue = rawValue }

    public static let baseColor = MaterialSemantic(rawValue: 0)
    public static let subsurface = MaterialSemantic(rawValue: 1)
    public static let metallic = MaterialSemantic(rawValue: 2)
    public static let specular = MaterialSemantic(rawValue: 3)
    public static let specularExponent = MaterialSemantic(rawValue: 4)
    public static let specularTint = MaterialSemantic(rawValue: 5)
    public static let roughness = MaterialSemantic(rawValue: 6)
    public static let anisotropic = MaterialSemantic(rawValue: 7)
    public static let anisotropicRotation = MaterialSemantic(rawValue: 8)
    public static let sheen = MaterialSemantic(rawValue: 9)
    public static let sheenTint = MaterialSemantic(rawValue: 10)
    public static let clearcoat = MaterialSemantic(rawValue: 11)
    public static let clearcoatGloss = MaterialSemantic(rawValue: 12)
    public static let emission = MaterialSemantic(rawValue: 13)
    public static let bump = MaterialSemantic(rawValue: 14)
    public static let opacity = MaterialSemantic(rawValue: 15)
    public static let interfaceIndexOfRefraction = MaterialSemantic(rawValue: 16)
    public static let materialIndexOfRefraction = MaterialSemantic(rawValue: 17)
    public static let objectSpaceNormal = MaterialSemantic(rawValue: 18)
    public static let tangentSpaceNormal = MaterialSemantic(rawValue: 19)
    public static let displacement = MaterialSemantic(rawValue: 20)
    public static let displacementScale = MaterialSemantic(rawValue: 21)
    public static let ambientOcclusion = MaterialSemantic(rawValue: 22)
    public static let ambientOcclusionScale = MaterialSemantic(rawValue: 23)
    public static let none = MaterialSemantic(rawValue: 0x8000)
    public static let userDefined = MaterialSemantic(rawValue: 0x8001)
}

/// The kind of value a material property holds (`MDLMaterialPropertyType`).
public enum MaterialPropertyType: UInt, Hashable, Sendable {
    case none = 0, string, url, texture, color, float, float2, float3, float4, matrix44, buffer
}

/// A named value of a material (`MDLMaterialProperty`).
///
/// A class, as in Model I/O: a material lists its scattering function's own property objects, and property graph
/// connections join property objects. The numeric values share one four-component vector, so `floatValue` reads
/// its first component whatever the type, and setting a value sets the type, except a color, which is kept apart.
public final class ModelMaterialProperty {

    public var name: String
    public var semantic: MaterialSemantic
    public var type: MaterialPropertyType

    private var vector = SIMD4<Float>(repeating: 0)
    private var matrixStorage = Matrix4x4.identity
    private var colorStorage: SIMD4<Float>?
    private var luminanceStorage: Float = 0

    // Setting one makes it the property's type. Initializers set the type themselves: observers don't run there.
    public var stringValue: String? { didSet { type = .string } }
    public var urlValue: URL? { didSet { type = .url } }
    public var textureSamplerValue: ModelTextureSampler? { didSet { type = .texture } }
    public var bufferValue: (any ModelMeshBuffer)? { didSet { type = .buffer } }

    /// A float property of value 0, as `initWithName:semantic:` makes.
    public init(name: String, semantic: MaterialSemantic) {
        self.name = name
        self.semantic = semantic
        type = .float
    }

    public convenience init(name: String, semantic: MaterialSemantic, float: Float) {
        self.init(name: name, semantic: semantic)
        floatValue = float
    }

    public convenience init(name: String, semantic: MaterialSemantic, float2: SIMD2<Float>) {
        self.init(name: name, semantic: semantic)
        float2Value = float2
    }

    public convenience init(name: String, semantic: MaterialSemantic, float3: SIMD3<Float>) {
        self.init(name: name, semantic: semantic)
        float3Value = float3
    }

    public convenience init(name: String, semantic: MaterialSemantic, float4: SIMD4<Float>) {
        self.init(name: name, semantic: semantic)
        float4Value = float4
    }

    public convenience init(name: String, semantic: MaterialSemantic, matrix: Matrix4x4) {
        self.init(name: name, semantic: semantic)
        matrix4x4 = matrix
    }

    /// A color property; `color` is red, green, blue and alpha in sRGB.
    public convenience init(name: String, semantic: MaterialSemantic, color: SIMD4<Float>) {
        self.init(name: name, semantic: semantic)
        colorStorage = color
        luminanceStorage = Self.luma(color.xyz)
        type = .color
    }

    public convenience init(name: String, semantic: MaterialSemantic, string: String) {
        self.init(name: name, semantic: semantic)
        stringValue = string
        type = .string
    }

    public convenience init(name: String, semantic: MaterialSemantic, url: URL) {
        self.init(name: name, semantic: semantic)
        urlValue = url
        type = .url
    }

    public convenience init(name: String, semantic: MaterialSemantic, textureSampler: ModelTextureSampler) {
        self.init(name: name, semantic: semantic)
        textureSamplerValue = textureSampler
        type = .texture
    }

    /// A property with no value: Model I/O's scattering function returns these for `specular` and `normal`.
    static func unset() -> ModelMaterialProperty {
        let property = ModelMaterialProperty(name: "", semantic: .baseColor)
        property.type = .none
        return property
    }

    // MARK: Numbers

    /// The first component. Setting it changes only that component, and makes the property a float.
    public var floatValue: Float {
        get { vector.x }
        set { vector.x = newValue; luminanceStorage = newValue; type = .float }
    }

    public var float2Value: SIMD2<Float> {
        get { SIMD2(vector.x, vector.y) }
        set { vector.x = newValue.x; vector.y = newValue.y; luminanceStorage = (newValue.x + newValue.y) / 2; type = .float2 }
    }

    public var float3Value: SIMD3<Float> {
        get { vector.xyz }
        set { vector = SIMD4(newValue, vector.w); luminanceStorage = Self.luma(newValue); type = .float3 }
    }

    public var float4Value: SIMD4<Float> {
        get { vector }
        set { vector = newValue; luminanceStorage = Self.luma(newValue.xyz); type = .float4 }
    }

    public var matrix4x4: Matrix4x4 {
        get { matrixStorage }
        set { matrixStorage = newValue; type = .matrix44 }
    }

    /// Red, green, blue and alpha in sRGB. Setting a color on a property of another type keeps its type and its
    /// luminance, as Model I/O does.
    public var color: SIMD4<Float>? {
        get { colorStorage }
        set {
            colorStorage = newValue
            if type == .color { luminanceStorage = Self.luma((newValue ?? .zero).xyz) }
        }
    }

    /// Kept up to date as values are set: a float's value, a float2's mean, and a color's Rec. 709 luma of its sRGB
    /// components, as in Model I/O. Model I/O's formula for float3 and float4 values isn't known, so they get the
    /// same luma, which differs. Setting it sets the first component too.
    public var luminance: Float {
        get { luminanceStorage }
        set { vector.x = newValue; luminanceStorage = newValue }
    }

    static func luma(_ rgb: SIMD3<Float>) -> Float {
        0.2126 * rgb.x + 0.7152 * rgb.y + 0.0722 * rgb.z
    }

    /// Takes every value of `other`, its name included (`setProperties:`).
    public func setProperties(_ other: ModelMaterialProperty) {
        name = other.name
        semantic = other.semantic
        vector = other.vector
        matrixStorage = other.matrixStorage
        colorStorage = other.colorStorage
        luminanceStorage = other.luminanceStorage
        stringValue = other.stringValue
        urlValue = other.urlValue
        textureSamplerValue = other.textureSamplerValue
        bufferValue = other.bufferValue
        type = other.type
    }

    public func copy() -> ModelMaterialProperty {
        let copy = ModelMaterialProperty(name: name, semantic: semantic)
        copy.setProperties(self)
        return copy
    }
}

// MARK: - Textures

/// How texture coordinates outside [0, 1] wrap (`MDLMaterialTextureWrapMode`).
public enum ModelTextureWrapMode: UInt, Hashable, Sendable { case clamp = 0, `repeat`, mirror }
/// `MDLMaterialTextureFilterMode`.
public enum ModelTextureFilterMode: UInt, Hashable, Sendable { case nearest = 0, linear }
/// `MDLMaterialMipMapFilterMode`.
public enum ModelMipMapFilterMode: UInt, Hashable, Sendable { case nearest = 0, linear }

/// How a texture is sampled (`MDLTextureFilter`): clamped, linear by default.
public struct ModelTextureFilter: Hashable, Sendable {
    public var sWrapMode: ModelTextureWrapMode = .clamp
    public var tWrapMode: ModelTextureWrapMode = .clamp
    public var rWrapMode: ModelTextureWrapMode = .clamp
    public var minFilter: ModelTextureFilterMode = .linear
    public var magFilter: ModelTextureFilterMode = .linear
    public var mipFilter: ModelMipMapFilterMode = .linear

    public init() {}
}

/// A texture (`MDLTexture`). Phase 4 of the plan fills this in; for now it's what a sampler refers to.
public protocol ModelTexture: AnyObject {
    var name: String { get }
}

/// A texture, its filter and a transform of its coordinates (`MDLTextureSampler`). A new sampler has an identity
/// transform, as in Model I/O, and no texture or filter.
public final class ModelTextureSampler {
    public var texture: (any ModelTexture)?
    public var hardwareFilter: ModelTextureFilter?
    public var transform: ModelTransform?

    public init(texture: (any ModelTexture)? = nil, hardwareFilter: ModelTextureFilter? = nil,
                transform: ModelTransform? = ModelTransform()) {
        self.texture = texture
        self.hardwareFilter = hardwareFilter
        self.transform = transform
    }
}

// MARK: - Scattering functions

/// The properties of a basic material (`MDLScatteringFunction`).
///
/// As in Model I/O, `specular` and `normal` are properties with no value and no name, and a material made from the
/// function lists six properties: base color, emission, the two indices of refraction and the two ambient occlusion
/// values.
open class ScatteringFunction {
    public var name = "Base"
    public let baseColor = ModelMaterialProperty(name: "baseColor", semantic: .baseColor, color: SIMD4(1, 1, 1, 1))
    public let emission = ModelMaterialProperty(name: "emission", semantic: .emission, color: SIMD4(0, 0, 0, 1))
    public let specular = ModelMaterialProperty.unset()
    public let materialIndexOfRefraction = ModelMaterialProperty(name: "materialIndexOfRefraction",
                                                            semantic: .materialIndexOfRefraction, float: 1)
    public let interfaceIndexOfRefraction = ModelMaterialProperty(name: "interfaceIndexOfRefraction",
                                                             semantic: .interfaceIndexOfRefraction, float: 1)
    public let normal = ModelMaterialProperty.unset()
    public let ambientOcclusion = ModelMaterialProperty(name: "ambientOcclusion", semantic: .ambientOcclusion, float: 0)
    public let ambientOcclusionScale = ModelMaterialProperty(name: "ambientOcclusionScale", semantic: .ambientOcclusionScale,
                                                        float: 1)

    public init() {}

    /// The properties a material made from this function starts with, in Model I/O's order.
    open var materialProperties: [ModelMaterialProperty] {
        [baseColor, emission, materialIndexOfRefraction, interfaceIndexOfRefraction, ambientOcclusion,
         ambientOcclusionScale]
    }
}

/// The physically based properties too (`MDLPhysicallyPlausibleScatteringFunction`, version 1).
///
/// This keeps a slip of Model I/O's: `anisotropic` is the property named `anisotropicRotation`, with that semantic,
/// and `anisotropicRotation` is an unset one.
open class PhysicallyPlausibleScatteringFunction: ScatteringFunction {
    public let version = 1
    public let subsurface = ModelMaterialProperty(name: "subsurface", semantic: .subsurface, float: 0)
    public let metallic = ModelMaterialProperty(name: "metallic", semantic: .metallic, float: 0)
    public let specularAmount = ModelMaterialProperty(name: "specular", semantic: .specular, float: 0)
    public let specularTint = ModelMaterialProperty(name: "specularTint", semantic: .specularTint, float: 0)
    public let roughness = ModelMaterialProperty(name: "roughness", semantic: .roughness, float: 0.9)
    public let anisotropic = ModelMaterialProperty(name: "anisotropicRotation", semantic: .anisotropicRotation, float: 0)
    public let anisotropicRotation = ModelMaterialProperty.unset()
    public let sheen = ModelMaterialProperty(name: "sheen", semantic: .sheen, float: 0.05)
    public let sheenTint = ModelMaterialProperty(name: "sheenTint", semantic: .sheenTint, float: 0)
    public let clearcoat = ModelMaterialProperty(name: "clearcoat", semantic: .clearcoat, float: 0)
    public let clearcoatGloss = ModelMaterialProperty(name: "clearcoatGloss", semantic: .clearcoatGloss, float: 0)

    public override init() {
        super.init()
    }

    open override var materialProperties: [ModelMaterialProperty] {
        [subsurface, metallic, specularAmount, specularTint, roughness, anisotropic, sheen, sheenTint, clearcoat,
         clearcoatGloss] + super.materialProperties
    }
}

// MARK: - Materials

/// Which faces a material applies to (`MDLMaterialFace`).
public enum MaterialFace: UInt, Hashable, Sendable { case front = 0, back, doubleSided }

/// A scattering function and named properties (`MDLMaterial`).
public final class ModelMaterial: Sequence {

    public var name: String
    public let scatteringFunction: ScatteringFunction
    /// Looked in for properties this material doesn't have.
    public var baseMaterial: ModelMaterial?
    public var materialFace: MaterialFace = .front
    public private(set) var properties: [ModelMaterialProperty]

    /// The function's own property objects, in its order.
    public init(name: String, scatteringFunction: ScatteringFunction) {
        self.name = name
        self.scatteringFunction = scatteringFunction
        properties = scatteringFunction.materialProperties
    }

    public var count: Int { properties.count }

    public subscript(index: Int) -> ModelMaterialProperty? {
        properties.indices.contains(index) ? properties[index] : nil
    }

    public subscript(name: String) -> ModelMaterialProperty? { property(named: name) }

    /// Replaces the property with the same name in its place, or appends.
    public func setProperty(_ property: ModelMaterialProperty) {
        if let index = properties.firstIndex(where: { $0.name == property.name }) {
            properties[index] = property
        } else {
            properties.append(property)
        }
    }

    public func removeProperty(_ property: ModelMaterialProperty) {
        properties.removeAll { $0 === property }
    }

    /// Replaces every property, as loaders that name them their own way do.
    func setProperties(_ list: [ModelMaterialProperty]) {
        properties = list
    }

    /// Back to the scattering function's properties: Model I/O removes only those added since.
    public func removeAllProperties() {
        properties = scatteringFunction.materialProperties
    }

    /// The first property named `name`, here or in the base material.
    public func property(named name: String) -> ModelMaterialProperty? {
        properties.first { $0.name == name } ?? baseMaterial?.property(named: name)
    }

    /// The last property with `semantic`, here or in the base material.
    public func property(with semantic: MaterialSemantic) -> ModelMaterialProperty? {
        properties.last { $0.semantic == semantic } ?? baseMaterial?.property(with: semantic)
    }

    public func makeIterator() -> IndexingIterator<[ModelMaterialProperty]> {
        properties.makeIterator()
    }
}

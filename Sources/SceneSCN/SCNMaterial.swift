import Foundation
import SceneCore
import SceneGraph

public enum SCNWrapMode: Int, Sendable {
    case clamp = 1
    case `repeat` = 2
    case clampToBorder = 3
    case mirror = 4
}

public enum SCNFilterMode: Int, Sendable {
    case none = 0
    case nearest = 1
    case linear = 2
}

public enum SCNBlendMode: Int, Sendable {
    case alpha = 0
    case add = 1
    case subtract = 2
    case multiply = 3
    case screen = 4
    case replace = 5
    case max = 6
}

public enum SCNCullMode: Int, Sendable {
    case back = 0
    case front = 1
}

public enum SCNTransparencyMode: Int, Sendable {
    case aOne = 0
    case rgbZero = 1
    case singleLayer = 2
    case dualLayer = 3
    public static let `default` = SCNTransparencyMode.aOne
}

public enum SCNFillMode: UInt, Sendable {
    case fill = 0
    case lines = 1
}

/// Where a shader modifier runs. See `ShaderModifierEntryPoint` for what each sees; snippets may use Metal's type
/// names (`float4`) and SceneKit's `scn_frame` and `scn_node`.
public struct SCNShaderModifierEntryPoint: RawRepresentable, Hashable, Sendable {

    public let rawValue: String

    public init(rawValue: String) {
        self.rawValue = rawValue
    }

    public static let geometry = SCNShaderModifierEntryPoint(rawValue: "SCNShaderModifierEntryPointGeometry")
    public static let surface = SCNShaderModifierEntryPoint(rawValue: "SCNShaderModifierEntryPointSurface")
    public static let lightingModel = SCNShaderModifierEntryPoint(rawValue: "SCNShaderModifierEntryPointLightingModel")
    public static let fragment = SCNShaderModifierEntryPoint(rawValue: "SCNShaderModifierEntryPointFragment")

    var entryPoint: ShaderModifierEntryPoint? {
        switch self {
        case .geometry: .geometry
        case .surface: .surface
        case .lightingModel: .lightingModel
        case .fragment: .fragment
        default: nil
        }
    }

    init(_ entryPoint: ShaderModifierEntryPoint) {
        switch entryPoint {
        case .geometry: self = .geometry
        case .surface: self = .surface
        case .lightingModel: self = .lightingModel
        case .fragment: self = .fragment
        }
    }
}

// MARK: - Material property

/// One of a material's inputs, as SceneKit's: what it holds and how a texture is laid on. Like SceneKit's, it belongs
/// to its material, and setting any of it changes the material.
public final class SCNMaterialProperty: NSObject {

    /// The property in swift-scene's terms.
    public private(set) var materialProperty: MaterialProperty

    private var storedContents: Any?

    /// Moves on each time the contents are set, so an owner needn't read an image again when only a setting changes.
    private(set) var contentsVersion = 0

    /// Told of every change, by whatever owns the property.
    var didChange: ((SCNMaterialProperty) -> Void)?

    public init(contents: Any) {
        materialProperty = MaterialProperty(materialContents(contents))
        materialProperty.hasTranslucentImage = Self.hasTranslucentImage(materialProperty.contents)
        storedContents = contents
        super.init()
    }

    init(_ property: MaterialProperty, didChange: ((SCNMaterialProperty) -> Void)? = nil) {
        materialProperty = property
        storedContents = Self.contents(of: property.contents)
        self.didChange = didChange
        super.init()
    }

    private func update(_ change: (inout MaterialProperty) -> Void) {
        change(&materialProperty)
        didChange?(self)
    }

    /// A colour, a number or an image: see `SCNColorContents` and `SCNImageContents`. It reads back as it was set; a
    /// property read from a file holds a `SIMD4<Float>` (linear), a `Float`, an `ImageBuffer` or a `String`.
    public var contents: Any? {
        get { storedContents }
        set {
            storedContents = newValue
            contentsVersion += 1
            let contents = materialContents(newValue)
            let translucent = Self.hasTranslucentImage(contents)
            update {
                $0.contents = contents
                $0.hasTranslucentImage = translucent
            }
        }
    }

    /// Whether contents are an image in memory with pixels that aren't fully opaque, which makes SceneKit blend a
    /// material that shows it.
    private static func hasTranslucentImage(_ contents: MaterialContents) -> Bool {
        guard case .texture(.image(let image)) = contents else { return false }
        return !image.isOpaque
    }

    public var intensity: CGFloat {
        get { CGFloat(materialProperty.intensity) }
        set { update { $0.intensity = Float(newValue) } }
    }

    public var wrapS: SCNWrapMode {
        get { SCNWrapMode(materialProperty.sampler.wrapS) }
        set { update { $0.sampler.wrapS = TextureWrapMode(newValue) } }
    }

    public var wrapT: SCNWrapMode {
        get { SCNWrapMode(materialProperty.sampler.wrapT) }
        set { update { $0.sampler.wrapT = TextureWrapMode(newValue) } }
    }

    public var minificationFilter: SCNFilterMode {
        get { SCNFilterMode(materialProperty.sampler.minificationFilter) }
        set { update { $0.sampler.minificationFilter = TextureFilterMode(newValue) } }
    }

    public var magnificationFilter: SCNFilterMode {
        get { SCNFilterMode(materialProperty.sampler.magnificationFilter) }
        set { update { $0.sampler.magnificationFilter = TextureFilterMode(newValue) } }
    }

    public var mipFilter: SCNFilterMode {
        get { SCNFilterMode(materialProperty.sampler.mipFilter) }
        set { update { $0.sampler.mipFilter = TextureFilterMode(newValue) } }
    }

    public var maxAnisotropy: CGFloat {
        get { CGFloat(materialProperty.sampler.maxAnisotropy) }
        set { update { $0.sampler.maxAnisotropy = Float(newValue) } }
    }

    /// How a texture is laid over the texture coordinates.
    public var contentsTransform: SCNMatrix4 {
        get { SCNMatrix4(materialProperty.contentsTransform) }
        set { update { $0.contentsTransform = Matrix4x4(newValue) } }
    }

    /// Which texture coordinates a texture is laid out by: 0 or 1.
    public var mappingChannel: Int {
        get { materialProperty.mappingChannel }
        set { update { $0.mappingChannel = newValue } }
    }

    /// Kept, but not drawn: swift-scene clamps to the edge.
    public var borderColor: Any?

    /// Takes another property's contents and settings, as they are.
    func copyState(from other: SCNMaterialProperty) {
        storedContents = other.storedContents
        contentsVersion += 1
        borderColor = other.borderColor
        update { $0 = other.materialProperty }
    }

    /// What `contents` reads as for a property that came from elsewhere.
    static func contents(of contents: MaterialContents) -> Any? {
        switch contents {
        case .none: nil
        case .color(let color): color
        case .scalar(let value): value
        case .texture(.image(let image)): image
        case .texture(.named(let name)), .texture(.path(let name)): name
        }
    }
}

extension SCNWrapMode {
    init(_ mode: TextureWrapMode) {
        switch mode {
        case .clamp: self = .clamp
        case .repeat: self = .repeat
        case .clampToBorder: self = .clampToBorder
        case .mirror: self = .mirror
        }
    }
}

extension TextureWrapMode {
    init(_ mode: SCNWrapMode) {
        switch mode {
        case .clamp: self = .clamp
        case .repeat: self = .repeat
        case .clampToBorder: self = .clampToBorder
        case .mirror: self = .mirror
        }
    }
}

extension SCNFilterMode {
    init(_ mode: TextureFilterMode) {
        switch mode {
        case .none: self = .none
        case .nearest: self = .nearest
        case .linear: self = .linear
        }
    }
}

extension TextureFilterMode {
    init(_ mode: SCNFilterMode) {
        switch mode {
        case .none: self = .none
        case .nearest: self = .nearest
        case .linear: self = .linear
        }
    }
}

// MARK: - Material

/// How a surface looks, as SceneKit's `SCNMaterial`, over a SceneGraph `Material`.
///
/// What swift-scene draws differently:
/// - `multiply` multiplies the diffuse colour, before lighting, rather than the lit result.
/// - `.constant` and `.shadowOnly` lighting draw unlit; `.subtract`, `.screen` and `.max` blending draw as `.alpha`.
/// - `reflective`, `displacement`, `selfIllumination`, `fillMode` and `transparencyMode` are kept but not drawn.
public final class SCNMaterial: NSObject, NSCopying {

    public struct LightingModel: RawRepresentable, Hashable, Sendable {

        public let rawValue: String

        public init(rawValue: String) {
            self.rawValue = rawValue
        }

        public static let phong = LightingModel(rawValue: "SCNLightingModelPhong")
        public static let blinn = LightingModel(rawValue: "SCNLightingModelBlinn")
        public static let lambert = LightingModel(rawValue: "SCNLightingModelLambert")
        public static let constant = LightingModel(rawValue: "SCNLightingModelConstant")
        public static let physicallyBased = LightingModel(rawValue: "SCNLightingModelPhysicallyBased")
        public static let shadowOnly = LightingModel(rawValue: "SCNLightingModelShadowOnly")
    }

    /// The material in swift-scene's terms, shared with every geometry that uses this one.
    public let sceneGraphMaterial: Material

    /// The diffuse factor the material had before `multiply`.
    private var baseDiffuseFactor: SIMD4<Float>

    private var storedLightingModel: LightingModel

    private var storedBlendMode: SCNBlendMode

    public override convenience init() {
        // SceneKit's default: Blinn, white, with no specular highlight.
        self.init(wrapping: Material(MaterialDescriptor()))
    }

    /// The SceneKit face of a SceneGraph material, which it shares.
    public init(wrapping material: Material) {
        sceneGraphMaterial = material
        baseDiffuseFactor = material.descriptor.diffuseFactor
        storedLightingModel = LightingModel(material.descriptor.lightingModel)
        storedBlendMode = SCNBlendMode(material.descriptor.blendMode)
        super.init()
        connectProperties()
    }

    public func copy(with zone: NSZone? = nil) -> Any {
        let copy = SCNMaterial(wrapping: Material(sceneGraphMaterial.descriptor))
        copy.baseDiffuseFactor = baseDiffuseFactor
        copy.storedLightingModel = storedLightingModel
        copy.storedBlendMode = storedBlendMode
        for (mine, theirs) in zip(allProperties, copy.allProperties) {
            theirs.copyState(from: mine)
        }
        copy.fillMode = fillMode
        copy.transparencyMode = transparencyMode
        copy.isLitPerPixel = isLitPerPixel
        copy.locksAmbientWithDiffuse = locksAmbientWithDiffuse
        copy.fresnelExponent = fresnelExponent
        return copy
    }

    private var descriptor: MaterialDescriptor {
        get { sceneGraphMaterial.descriptor }
        set { sceneGraphMaterial.descriptor = newValue }
    }

    // MARK: Properties

    public private(set) var diffuse = SCNMaterialProperty(MaterialProperty())
    public private(set) var ambient = SCNMaterialProperty(MaterialProperty())
    public private(set) var specular = SCNMaterialProperty(MaterialProperty())
    public private(set) var emission = SCNMaterialProperty(MaterialProperty())
    public private(set) var transparent = SCNMaterialProperty(MaterialProperty())
    public private(set) var normal = SCNMaterialProperty(MaterialProperty())
    public private(set) var ambientOcclusion = SCNMaterialProperty(MaterialProperty())
    public private(set) var metalness = SCNMaterialProperty(MaterialProperty())
    public private(set) var roughness = SCNMaterialProperty(MaterialProperty())
    /// Multiplies the diffuse colour; see the type's notes.
    public private(set) var multiply = SCNMaterialProperty(MaterialProperty(.color(SIMD4(1, 1, 1, 1))))
    public private(set) var reflective = SCNMaterialProperty(MaterialProperty())
    public private(set) var selfIllumination = SCNMaterialProperty(MaterialProperty())
    public private(set) var displacement = SCNMaterialProperty(MaterialProperty())

    private var allProperties: [SCNMaterialProperty] {
        [diffuse, ambient, specular, emission, transparent, normal, ambientOcclusion, metalness, roughness, multiply,
         reflective, selfIllumination, displacement]
    }

    private func connectProperties() {
        func bind(_ keyPath: WritableKeyPath<MaterialDescriptor, MaterialProperty>) -> SCNMaterialProperty {
            SCNMaterialProperty(descriptor[keyPath: keyPath]) { [unowned self] property in
                descriptor[keyPath: keyPath] = property.materialProperty
            }
        }
        diffuse = bind(\.diffuse)
        ambient = bind(\.ambient)
        specular = bind(\.specular)
        emission = bind(\.emission)
        transparent = bind(\.transparent)
        normal = bind(\.normal)
        ambientOcclusion = bind(\.ambientOcclusion)
        metalness = bind(\.metalness)
        roughness = bind(\.roughness)
        multiply.didChange = { [unowned self] property in
            let tint = property.materialProperty.color ?? SIMD4(1, 1, 1, 1)
            descriptor.diffuseFactor = baseDiffuseFactor * tint
        }
    }

    // MARK: Shading

    public var name: String? {
        get { sceneGraphMaterial.name }
        set { sceneGraphMaterial.name = newValue }
    }

    public var lightingModel: LightingModel {
        get { storedLightingModel }
        set {
            storedLightingModel = newValue
            descriptor.lightingModel = newValue.sceneGraphModel
        }
    }

    public var shininess: CGFloat {
        get { CGFloat(descriptor.shininess) }
        set { descriptor.shininess = Float(newValue) }
    }

    /// 1 for opaque, 0 for clear.
    public var transparency: CGFloat {
        get { CGFloat(descriptor.transparency) }
        set { descriptor.transparency = Float(newValue) }
    }

    public var isDoubleSided: Bool {
        get { descriptor.isDoubleSided }
        set { descriptor.isDoubleSided = newValue }
    }

    public var cullMode: SCNCullMode {
        get { descriptor.cullMode == .front ? .front : .back }
        set { descriptor.cullMode = newValue == .front ? .front : .back }
    }

    public var blendMode: SCNBlendMode {
        get { storedBlendMode }
        set {
            storedBlendMode = newValue
            descriptor.blendMode = switch newValue {
            case .add: .add
            case .multiply: .multiply
            case .replace: .replace
            case .alpha, .subtract, .screen, .max: .alpha
            }
        }
    }

    public var writesToDepthBuffer: Bool {
        get { descriptor.writesToDepthBuffer }
        set { descriptor.writesToDepthBuffer = newValue }
    }

    public var readsFromDepthBuffer: Bool {
        get { descriptor.readsFromDepthBuffer }
        set { descriptor.readsFromDepthBuffer = newValue }
    }

    /// GLSL snippets by where they run; see `SCNShaderModifierEntryPoint`.
    public var shaderModifiers: [SCNShaderModifierEntryPoint: String]? {
        get {
            let modifiers = descriptor.shaderModifiers
            guard !modifiers.isEmpty else { return nil }
            return Dictionary(uniqueKeysWithValues: modifiers.map { (SCNShaderModifierEntryPoint($0.key), $0.value) })
        }
        set {
            var modifiers: [ShaderModifierEntryPoint: String] = [:]
            for (entryPoint, source) in newValue ?? [:] {
                if let known = entryPoint.entryPoint { modifiers[known] = source }
            }
            descriptor.shaderModifiers = modifiers
        }
    }

    /// Values for the snippets' `#pragma arguments`, by name: what SceneKit sets with `setValue(_:forKey:)`.
    public var shaderUniforms: [String: ShaderUniformValue] {
        get { descriptor.shaderUniforms }
        set { descriptor.shaderUniforms = newValue }
    }

    // Kept, not drawn.
    public var fillMode: SCNFillMode = .fill
    public var transparencyMode: SCNTransparencyMode = .default
    public var isLitPerPixel = true
    public var locksAmbientWithDiffuse = true
    public var fresnelExponent: CGFloat = 0
}

extension SCNMaterial.LightingModel {

    init(_ model: LightingModel) {
        switch model {
        case .physicallyBased: self = .physicallyBased
        case .blinn: self = .blinn
        case .phong: self = .phong
        case .lambert: self = .lambert
        case .unlit: self = .constant
        }
    }

    var sceneGraphModel: LightingModel {
        switch self {
        case .physicallyBased: .physicallyBased
        case .phong: .phong
        case .lambert: .lambert
        case .constant, .shadowOnly: .unlit
        default: .blinn
        }
    }
}

extension SCNBlendMode {
    init(_ mode: BlendMode) {
        switch mode {
        case .alpha: self = .alpha
        case .add: self = .add
        case .multiply: self = .multiply
        case .replace: self = .replace
        }
    }
}

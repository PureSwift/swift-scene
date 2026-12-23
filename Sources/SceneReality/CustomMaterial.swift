import Foundation
import SceneCore
#if canImport(Metal)
public import Metal
#endif

/// Why a custom material couldn't be made.
public enum CustomMaterialError: Error, Hashable, Sendable {
    /// The library has no function by the name.
    case geometryModifierFunctionNotFound
    case surfaceShaderFunctionNotFound

    /// Kept: there's a surface to start from for every material here.
    case defaultSurfaceShaderForMaterialNotFound
}

/// Where a custom material's functions run, as RealityKit's `CustomShaderStage`.
public enum CustomShaderStage: Equatable, Hashable, Sendable {
    case geometryModifier
    case surfaceShader
}

#if canImport(Metal)
/// Constants that two shaders share or don't, for comparing them.
struct Constants: Hashable, @unchecked Sendable {
    let values: MTLFunctionConstantValues

    init(_ values: MTLFunctionConstantValues) {
        self.values = values
    }

    static func == (lhs: Constants, rhs: Constants) -> Bool { true }
    func hash(into hasher: inout Hasher) {}
}
#endif

/// A physically based material whose surface, and whose vertices, GLSL functions change, as RealityKit's
/// `CustomMaterial` does with Metal ones. The functions come from a `ShaderLibrary` and see RealityKit's parameters by
/// RealityKit's names, as fields: `params.surface.base_color` for `params.surface().set_base_color(…)`. They run where
/// SceneKit's shader modifiers run, so only the OpenGL backends draw them.
public struct CustomMaterial: DescribedMaterial {

    /// A function that moves a model's vertices.
    public struct GeometryModifier: Hashable, Sendable {
        public var name: String
        public var library: ShaderLibrary

        public init(named name: String, in library: ShaderLibrary) {
            self.name = name
            self.library = library
        }

        #if canImport(Metal)
        /// Values for a Metal function's constants: kept, GLSL functions have their own.
        public var constantValues: MTLFunctionConstantValues {
            get { constants.values }
            set { constants = Constants(newValue) }
        }

        private var constants = Constants(MTLFunctionConstantValues())

        public init(named name: String, in library: ShaderLibrary, constantValues: MTLFunctionConstantValues) {
            self.init(named: name, in: library)
            self.constantValues = constantValues
        }

        /// A Metal function, which isn't run here: a material made with it throws that it isn't found.
        public init(named name: String, in library: any MTLLibrary) {
            self.init(named: name, in: ShaderLibrary(source: ""))
        }

        public init(named name: String, in library: any MTLLibrary, constantValues: MTLFunctionConstantValues) {
            self.init(named: name, in: ShaderLibrary(source: ""), constantValues: constantValues)
        }
        #endif
    }

    /// A function that gives a model's surface its colour, roughness and the rest.
    public struct SurfaceShader: Hashable, Sendable {
        public var name: String
        public var library: ShaderLibrary

        public init(named name: String, in library: ShaderLibrary) {
            self.name = name
            self.library = library
        }

        #if canImport(Metal)
        /// Values for a Metal function's constants: kept, GLSL functions have their own.
        public var constantValues: MTLFunctionConstantValues {
            get { constants.values }
            set { constants = Constants(newValue) }
        }

        private var constants = Constants(MTLFunctionConstantValues())

        public init(named name: String, in library: ShaderLibrary, constantValues: MTLFunctionConstantValues) {
            self.init(named: name, in: library)
            self.constantValues = constantValues
        }

        /// A Metal function, which isn't run here: a material made with it throws that it isn't found.
        public init(named name: String, in library: any MTLLibrary) {
            self.init(named: name, in: ShaderLibrary(source: ""))
        }

        public init(named name: String, in library: any MTLLibrary, constantValues: MTLFunctionConstantValues) {
            self.init(named: name, in: ShaderLibrary(source: ""), constantValues: constantValues)
        }
        #endif
    }

    /// How the surface is lit.
    public enum LightingModel: Hashable, Sendable {
        case lit
        case unlit
        /// Lit, with the material's clear layer over it.
        case clearcoat
    }

    /// A value and a texture the functions read as `params.uniforms.custom_parameter` and `textures.custom`.
    public struct Custom {
        public var value: SIMD4<Float>
        public var texture: Texture?

        public init(value: SIMD4<Float> = .init(repeating: 0), texture: Texture? = nil) {
            self.value = value
            self.texture = texture
        }
    }

    /// Where textures are read. The primary transform places the material's own textures; a surface shader reads both as
    /// `params.uniforms.uv0_transform` and `uv1_transform`.
    public typealias TextureCoordinateTransform = MaterialParameterTypes.TextureCoordinateTransform

    public typealias Texture = MaterialParameters.Texture
    public typealias BaseColor = PhysicallyBasedMaterial.BaseColor
    public typealias Metallic = PhysicallyBasedMaterial.Metallic
    public typealias Roughness = PhysicallyBasedMaterial.Roughness
    public typealias EmissiveColor = PhysicallyBasedMaterial.EmissiveColor
    public typealias Specular = PhysicallyBasedMaterial.Specular
    public typealias Normal = PhysicallyBasedMaterial.Normal
    public typealias AmbientOcclusion = PhysicallyBasedMaterial.AmbientOcclusion
    public typealias Clearcoat = PhysicallyBasedMaterial.Clearcoat
    public typealias ClearcoatRoughness = PhysicallyBasedMaterial.ClearcoatRoughness
    public typealias ClearcoatNormal = PhysicallyBasedMaterial.ClearcoatNormal
    public typealias Opacity = PhysicallyBasedMaterial.Opacity
    public typealias CustomMaterialTexture = MaterialParameters.Texture
    public typealias Blending = PhysicallyBasedMaterial.Blending
    public typealias FaceCulling = MaterialParameterTypes.FaceCulling
    public typealias TriangleFillMode = MaterialParameterTypes.TriangleFillMode

    /// A material's functions, and how it's lit and blended, made once for any number of them.
    public final class Program: Hashable, Sendable {

        /// Whether they draw the same.
        public static func == (lhs: Program, rhs: Program) -> Bool {
            lhs.descriptor == rhs.descriptor && lhs.surfaceShader == rhs.surfaceShader && lhs.geometryModifier == rhs.geometryModifier
        }

        public func hash(into hasher: inout Hasher) {
            hasher.combine(descriptor)
            hasher.combine(surfaceShader)
            hasher.combine(geometryModifier)
        }

        public struct Descriptor: Hashable, Sendable {
            public var lightingModel = LightingModel.lit
            public var blendMode: MaterialParameterTypes.BlendMode?

            public init() {}
        }

        public let descriptor: Descriptor
        public let surfaceShader: SurfaceShader
        public let geometryModifier: GeometryModifier?

        /// Throws when a library hasn't a function.
        public init(surfaceShader: SurfaceShader, geometryModifier: GeometryModifier? = nil, descriptor: Descriptor) async throws {
            self.surfaceShader = surfaceShader
            self.geometryModifier = geometryModifier
            self.descriptor = descriptor
            _ = try CustomMaterial(surfaceShader: surfaceShader, geometryModifier: geometryModifier, lightingModel: descriptor.lightingModel)
        }

        fileprivate init(_ material: CustomMaterial) {
            surfaceShader = material.surfaceShader ?? SurfaceShader(named: "", in: ShaderLibrary(source: ""))
            geometryModifier = material.geometryModifier
            var descriptor = Descriptor()
            descriptor.lightingModel = material.lightingModel
            descriptor.blendMode = material.blendMode
            self.descriptor = descriptor
        }
    }

    /// Its functions and how it's lit, another's to take them up.
    public var program: Program {
        get { Program(self) }
        set {
            lightingModel = newValue.descriptor.lightingModel
            blendMode = newValue.descriptor.blendMode
            (surfaceShader, surfaceFunction, geometryModifier, geometryFunction) = (nil, nil, nil, nil)
            // A program was made with functions there are.
            try? setFunctions(surfaceShader: newValue.surfaceShader.name.isEmpty ? nil : newValue.surfaceShader,
                              geometryModifier: newValue.geometryModifier)
        }
    }

    public init(program: Program) {
        lightingModel = .lit
        self.program = program
    }

    var blendMode: MaterialParameterTypes.BlendMode?
    public var triangleFillMode: TriangleFillMode = .fill
    public var readsDepth = true
    public var writesDepth = true

    /// Which way the clear layer faces.
    public var clearcoatNormal = ClearcoatNormal()

    public private(set) var surfaceShader: SurfaceShader?
    public private(set) var geometryModifier: GeometryModifier?
    public var lightingModel: LightingModel

    public var baseColor = BaseColor()
    public var metallic: Metallic = 0.0
    public var roughness: Roughness = 1.0
    public var emissiveColor = EmissiveColor()
    public var specular: Specular = 0.5
    public var normal = Normal()
    public var ambientOcclusion = AmbientOcclusion()
    public var clearcoat: Clearcoat = 0.0
    public var clearcoatRoughness: ClearcoatRoughness = 0.0
    public var blending: Blending = .opaque
    public var opacityThreshold: Float?
    public var faceCulling: FaceCulling = .back
    public var custom = Custom()
    public var textureCoordinateTransform = TextureCoordinateTransform()
    public var secondaryTextureCoordinateTransform = TextureCoordinateTransform()

    /// The functions' GLSL, with what they use.
    private var surfaceFunction: String?
    private var geometryFunction: String?

    fileprivate var uniforms: [CustomShaderStage: [UInt8]] = [:]
    fileprivate var resources: [CustomShaderStage: Any] = [:]

    public init(surfaceShader: SurfaceShader, geometryModifier: GeometryModifier? = nil,
                lightingModel: LightingModel) throws {
        self.lightingModel = lightingModel
        try setFunctions(surfaceShader: surfaceShader, geometryModifier: geometryModifier)
    }

    /// A custom material with another's values, its functions running over them.
    public init(from material: any Material, surfaceShader: SurfaceShader,
                geometryModifier: GeometryModifier? = nil) throws {
        lightingModel = .lit
        copy(material)
        try setFunctions(surfaceShader: surfaceShader, geometryModifier: geometryModifier)
    }

    /// Another material's surface, its vertices moved.
    public init(from material: any Material, geometryModifier: GeometryModifier) throws {
        lightingModel = .lit
        copy(material)
        try setFunctions(surfaceShader: nil, geometryModifier: geometryModifier)
    }

    private mutating func setFunctions(surfaceShader: SurfaceShader?, geometryModifier: GeometryModifier?) throws {
        if let surfaceShader {
            guard let function = surfaceShader.library.function(named: surfaceShader.name) else {
                throw CustomMaterialError.surfaceShaderFunctionNotFound
            }
            surfaceFunction = function
        }
        if let geometryModifier {
            guard let function = geometryModifier.library.function(named: geometryModifier.name) else {
                throw CustomMaterialError.geometryModifierFunctionNotFound
            }
            geometryFunction = function
        }
        self.surfaceShader = surfaceShader
        self.geometryModifier = geometryModifier
    }

    private mutating func copy(_ material: any Material) {
        switch material {
        case let pbr as PhysicallyBasedMaterial:
            baseColor = pbr.baseColor
            metallic = pbr.metallic
            roughness = pbr.roughness
            emissiveColor = pbr.emissiveColor
            specular = pbr.specular
            normal = pbr.normal
            ambientOcclusion = pbr.ambientOcclusion
            clearcoat = pbr.clearcoat
            clearcoatRoughness = pbr.clearcoatRoughness
            blending = pbr.blending
            opacityThreshold = pbr.opacityThreshold
            faceCulling = pbr.faceCulling
            clearcoatNormal = pbr.clearcoatNormal
            triangleFillMode = pbr.triangleFillMode
            readsDepth = pbr.readsDepth
            writesDepth = pbr.writesDepth
        case let simple as SimpleMaterial:
            baseColor = simple.color
            metallic = simple.metallic
            roughness = simple.roughness
            faceCulling = simple.faceCulling
            if simple.color.tint.srgbRGBA.w < 1 { blending = .transparent(opacity: 1.0) }
        case let unlit as UnlitMaterial:
            baseColor = unlit.color
            blending = unlit.blending
            opacityThreshold = unlit.opacityThreshold
            faceCulling = unlit.faceCulling
            lightingModel = .unlit
        case let other as CustomMaterial:
            self = other
        default:
            break
        }
    }

    var descriptor: MaterialDescriptor {
        var pbr = PhysicallyBasedMaterial()
        pbr.textureCoordinateTransform = textureCoordinateTransform
        pbr.baseColor = baseColor
        pbr.metallic = metallic
        pbr.roughness = roughness
        pbr.emissiveColor = emissiveColor
        pbr.normal = normal
        pbr.ambientOcclusion = ambientOcclusion
        pbr.blending = blending
        pbr.opacityThreshold = opacityThreshold
        pbr.faceCulling = faceCulling
        if lightingModel == .clearcoat {
            pbr.clearcoat = clearcoat
            pbr.clearcoatRoughness = clearcoatRoughness
            pbr.clearcoatNormal = clearcoatNormal
        }
        pbr.specular = specular
        pbr.secondaryTextureCoordinateTransform = secondaryTextureCoordinateTransform
        var descriptor = pbr.descriptor
        if lightingModel == .unlit { descriptor.lightingModel = .unlit }
        MaterialDrawing(faceCulling: faceCulling, triangleFillMode: triangleFillMode, readsDepth: readsDepth, writesDepth: writesDepth,
                        blendMode: blendMode).apply(to: &descriptor)
        let placement = textureCoordinateTransform.matrix
        // Even those without textures: a surface shader's coordinates come placed.
        for property in [\MaterialDescriptor.diffuse, \.metalness, \.roughness, \.normal, \.ambientOcclusion,
                         \.emission] {
            descriptor[keyPath: property].contentsTransform = placement
        }
        if let geometryFunction {
            descriptor.shaderModifiers[.geometry] = RealityShaderSource.geometry(geometryFunction,
                                                                                calling: geometryModifier!.name)
        }
        if let surfaceFunction {
            descriptor.shaderModifiers[.surface] = RealityShaderSource.surface(
                surfaceFunction, calling: surfaceShader!.name, clearcoat: lightingModel == .clearcoat)
        }
        if !descriptor.shaderModifiers.isEmpty {
            // A modifier for each stage, so both stages declare the parameters.
            descriptor.shaderModifiers[.geometry] = descriptor.shaderModifiers[.geometry] ?? RealityShaderSource.prelude
            descriptor.shaderModifiers[.surface] = descriptor.shaderModifiers[.surface] ?? RealityShaderSource.prelude
            let opacity: Float = if case .transparent(let opacity) = blending { opacity.scale } else { 1 }
            descriptor.shaderUniforms = [
                "realitykit_custom_parameter": .vector4(custom.value),
                "realitykit_base_color_tint": .vector3(baseColor.tint.linearRGBA.xyz),
                "realitykit_opacity_scale": .float(opacity * baseColor.tint.srgbRGBA.w),
                "realitykit_roughness_scale": .float(roughness.scale),
                "realitykit_metallic_scale": .float(metallic.scale),
                "realitykit_emissive_color": .vector3(emissiveColor.color.linearRGBA.xyz),
                "realitykit_specular_scale": .float(specular.scale),
                "realitykit_uv0_transform": .matrix4(placement),
                "realitykit_uv1_transform": .matrix4(secondaryTextureCoordinateTransform.matrix),
                "textures.base_color": .int(0),
                "textures.metallic": .int(1),
                "textures.normal": .int(2),
                "textures.ambient_occlusion": .int(3),
                "textures.emissive_color": .int(4),
                "textures.custom": .int(5),
            ]
            if let texture = custom.texture { descriptor.custom = .texture(.image(texture.image)) }
        }
        return descriptor
    }
}

public extension CustomMaterial {

    /// Textures and buffers an app's uniforms point to, by the field that does.
    struct ResourceStorage<UniformsType> {
        private var textures: [PartialKeyPath<UniformsType>: TextureResource] = [:]
        private var buffers: [PartialKeyPath<UniformsType>: LowLevelBuffer] = [:]

        init() {}

        public subscript(textureResource path: KeyPath<UniformsType, UInt64>) -> TextureResource {
            get {
                guard let texture = textures[path] else { preconditionFailure("No texture has been set for the field") }
                return texture
            }
            set { textures[path] = newValue }
        }

        public subscript<BufferType>(buffer path: KeyPath<UniformsType, UnsafeMutablePointer<BufferType>?>) -> LowLevelBuffer? {
            get { buffers[path] }
            set { buffers[path] = newValue }
        }
    }

    /// Whether uniforms can point to textures and buffers: not in GLSL.
    static var supportsMutableUniformsResources: Bool { false }

    /// Changes an app's own uniforms, zero to begin with. They're kept: a GLSL function reads `custom`'s value instead.
    mutating func withMutableUniforms<UniformsType>(ofType type: UniformsType.Type, stage: CustomShaderStage,
                                                    _ callback: (inout UniformsType, inout ResourceStorage<UniformsType>) -> Void) {
        let size = MemoryLayout<UniformsType>.size
        let kept = uniforms[stage] ?? []
        withUnsafeTemporaryAllocation(byteCount: max(size, 1), alignment: MemoryLayout<UniformsType>.alignment) { buffer in
            buffer.initializeMemory(as: UInt8.self, repeating: 0)
            buffer.copyBytes(from: kept.prefix(size))
            var storage = resources[stage] as? ResourceStorage<UniformsType> ?? ResourceStorage()
            callback(&buffer.baseAddress!.assumingMemoryBound(to: UniformsType.self).pointee, &storage)
            uniforms[stage] = Array(buffer.prefix(size))
            resources[stage] = storage
        }
    }

    /// The same for both stages.
    mutating func withMutableUniforms<UniformsType>(ofType type: UniformsType.Type,
                                                    _ callback: (inout UniformsType, inout ResourceStorage<UniformsType>) -> Void) {
        withMutableUniforms(ofType: type, stage: .surfaceShader, callback)
        uniforms[.geometryModifier] = uniforms[.surfaceShader]
        resources[.geometryModifier] = resources[.surfaceShader]
    }
}

/// The GLSL around a custom material's functions: RealityKit's parameters as structs, filled from the shader's own
/// values before a function runs and read back after.
enum RealityShaderSource {

    /// The parameters' types and the uniforms they're filled from, for either stage.
    static let declarations = """
    struct realitykit_uniforms {
        float time;
        vec4 custom_parameter;
        mat4 model_to_world;
        mat4 world_to_model;
        mat4 model_to_view;
        mat4 view_to_projection;
        mat4 projection_to_view;
        mat3 uv0_transform;
        mat3 uv1_transform;
    };

    struct realitykit_material_constants {
        vec3 base_color_tint;
        float opacity_scale;
        float roughness_scale;
        float metallic_scale;
        vec3 emissive_color;
        float specular_scale;
    };

    struct realitykit_geometry {
        vec3 model_position;
        vec3 model_position_offset;
        vec3 world_position;
        vec3 view_direction;
        vec3 normal;
        vec4 tangent;
        vec2 uv0;
        vec2 uv1;
        vec4 color;
    };

    struct realitykit_surface {
        vec3 base_color;
        vec3 emissive_color;
        float roughness;
        float metallic;
        float ambient_occlusion;
        float specular;
        float opacity;
        vec3 normal;
        float clearcoat;
        float clearcoat_roughness;
    };

    struct realitykit_geometry_parameters {
        realitykit_uniforms uniforms;
        realitykit_material_constants material_constants;
        realitykit_geometry geometry;
    };

    struct realitykit_surface_parameters {
        realitykit_uniforms uniforms;
        realitykit_material_constants material_constants;
        realitykit_geometry geometry;
        realitykit_surface surface;
    };

    struct realitykit_textures {
        sampler2D base_color;
        sampler2D metallic;
        sampler2D normal;
        sampler2D ambient_occlusion;
        sampler2D emissive_color;
        sampler2D custom;
    };
    uniform realitykit_textures textures;

    realitykit_uniforms realitykit_make_uniforms() {
        realitykit_uniforms u;
        u.time = scn_frame.time;
        u.custom_parameter = realitykit_custom_parameter;
        u.model_to_world = scn_node.modelTransform;
        u.world_to_model = scn_node.inverseModelTransform;
        u.model_to_view = scn_node.modelViewTransform;
        u.view_to_projection = scn_frame.projectionTransform;
        u.projection_to_view = scn_frame.inverseProjectionTransform;
        u.uv0_transform = mat3(realitykit_uv0_transform[0].xyz, realitykit_uv0_transform[1].xyz,
                               vec3(realitykit_uv0_transform[3].xy, 1.0));
        u.uv1_transform = mat3(realitykit_uv1_transform[0].xyz, realitykit_uv1_transform[1].xyz,
                               vec3(realitykit_uv1_transform[3].xy, 1.0));
        return u;
    }

    realitykit_material_constants realitykit_make_material_constants() {
        realitykit_material_constants c;
        c.base_color_tint = realitykit_base_color_tint;
        c.opacity_scale = realitykit_opacity_scale;
        c.roughness_scale = realitykit_roughness_scale;
        c.metallic_scale = realitykit_metallic_scale;
        c.emissive_color = realitykit_emissive_color;
        c.specular_scale = realitykit_specular_scale;
        return c;
    }
    """

    static let arguments = """
    #pragma arguments
    vec4 realitykit_custom_parameter;
    vec3 realitykit_base_color_tint;
    float realitykit_opacity_scale;
    float realitykit_roughness_scale;
    float realitykit_metallic_scale;
    vec3 realitykit_emissive_color;
    float realitykit_specular_scale;
    mat4 realitykit_uv0_transform;
    mat4 realitykit_uv1_transform;
    """

    /// The declarations alone, for a stage without a function.
    static var prelude: String {
        arguments + "\n#pragma declarations\n" + declarations + "\n#pragma body\n"
    }

    /// A function that reads the material's own textures rather than others in their units, as the fragment stage has room for
    /// sixteen in all.
    private static func reading(_ function: String) -> String {
        [("base_color", "u_diffuseTexture"), ("metallic", "u_metallicRoughnessTexture"), ("normal", "u_normalTexture"),
         ("ambient_occlusion", "u_occlusionTexture"), ("emissive_color", "u_emissionTexture"), ("custom", "u_customTexture")]
            .reduce(function) { text, texture in
                text.replacingOccurrences(of: "\\btextures\\.\(texture.0)\\b", with: texture.1, options: .regularExpression)
            }
    }

    static func geometry(_ function: String, calling name: String) -> String {
        """
        \(arguments)
        #pragma declarations
        \(declarations)
        \(reading(function))
        #pragma body
        realitykit_geometry_parameters params;
        params.uniforms = realitykit_make_uniforms();
        params.material_constants = realitykit_make_material_constants();
        params.geometry.model_position = _geometry.position.xyz;
        params.geometry.model_position_offset = vec3(0.0);
        params.geometry.world_position = (scn_node.modelTransform * _geometry.position).xyz;
        params.geometry.view_direction = normalize((scn_frame.inverseViewTransform * vec4(0.0, 0.0, 0.0, 1.0)).xyz
            - params.geometry.world_position);
        params.geometry.normal = _geometry.normal;
        params.geometry.tangent = _geometry.tangent;
        params.geometry.uv0 = _geometry.texcoords[0];
        params.geometry.uv1 = _geometry.texcoords[1];
        params.geometry.color = _geometry.color;
        \(name)(params);
        _geometry.position = vec4(params.geometry.model_position + params.geometry.model_position_offset, 1.0);
        _geometry.normal = params.geometry.normal;
        _geometry.tangent = params.geometry.tangent;
        _geometry.texcoords[0] = params.geometry.uv0;
        _geometry.texcoords[1] = params.geometry.uv1;
        _geometry.color = params.geometry.color;
        """
    }

    /// With `clearcoat`, the function's clear layer is drawn; otherwise it's read, not used, as RealityKit does.
    static func surface(_ function: String, calling name: String, clearcoat: Bool) -> String {
        """
        \(arguments)
        #pragma declarations
        \(declarations)
        \(reading(function))

        // A tangent-space normal in world space, by the surface's derivatives.
        vec3 realitykit_world_normal(vec3 tangentNormal, vec3 n, vec3 position, vec2 uv) {
            vec3 q1 = dFdx(position), q2 = dFdy(position);
            vec2 st1 = dFdx(uv), st2 = dFdy(uv);
            float determinant = st1.x * st2.y - st1.y * st2.x;
            if (abs(determinant) < 1e-8) return n;
            vec3 t = normalize((q1 * st2.y - q2 * st1.y) / determinant);
            t = normalize(t - n * dot(n, t));
            vec3 b = normalize(cross(n, t)) * -sign(determinant);
            return normalize(mat3(t, b, n) * tangentNormal);
        }
        #pragma body
        realitykit_surface_parameters params;
        params.uniforms = realitykit_make_uniforms();
        params.material_constants = realitykit_make_material_constants();
        params.geometry.model_position = (scn_node.inverseModelTransform * vec4(_surface.position, 1.0)).xyz;
        params.geometry.model_position_offset = vec3(0.0);
        params.geometry.world_position = _surface.position;
        params.geometry.view_direction = _surface.view;
        params.geometry.normal = normalize(v_normal);
        params.geometry.tangent = v_tangent;
        params.geometry.uv0 = v_textureCoordinate;
        params.geometry.uv1 = v_textureCoordinate1;
        params.geometry.color = v_color;
        params.surface.base_color = _surface.diffuse.rgb;
        params.surface.emissive_color = _surface.emission.rgb;
        params.surface.roughness = _surface.roughness;
        params.surface.metallic = _surface.metalness;
        params.surface.ambient_occlusion = _surface.ambientOcclusion;
        params.surface.specular = 0.5;
        params.surface.opacity = _surface.diffuse.a;
        params.surface.normal = vec3(0.0, 0.0, 1.0);
        params.surface.clearcoat = _surface.clearCoat;
        params.surface.clearcoat_roughness = _surface.clearCoatRoughness;
        \(name)(params);
        _surface.diffuse = vec4(params.surface.base_color, params.surface.opacity);
        _surface.emission = vec4(params.surface.emissive_color, 1.0);
        _surface.roughness = params.surface.roughness;
        _surface.metalness = params.surface.metallic;
        _surface.ambientOcclusion = params.surface.ambient_occlusion;
        \(clearcoat ? """
        _surface.clearCoat = params.surface.clearcoat;
            _surface.clearCoatRoughness = params.surface.clearcoat_roughness;
        """ : "")
        if (params.surface.normal != vec3(0.0, 0.0, 1.0)) {
            _surface.normal = realitykit_world_normal(normalize(params.surface.normal), _surface.normal,
                                                      _surface.position, params.geometry.uv0);
        }
        """
    }
}

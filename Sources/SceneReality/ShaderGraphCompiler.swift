import SceneCore

/// Writes a shader graph's nodes as the GLSL of a material's shader modifiers: one for its surface, one for its
/// geometry, each computing what its shader node takes.
struct ShaderGraphCompiler {

    /// What a graph comes to.
    struct Program {
        var surface: String?
        var geometry: String?
        var images: [Image] = []
        /// The arguments its GLSL reads, and the uniforms they're read from.
        var parameters: [Parameter] = []
        var isUnlit = false
        /// Whether a view's tone curve applies to it.
        var isToneMapped = true
        var isOccluder = false
        var isPortal = false
        /// Whether its surface lets any through, rather than all or, past a threshold, none.
        var isTranslucent = false
        var hasClearcoat = false
        /// Whether it asks if the mesh has colours of its own.
        var readsColors = false
        /// Whether it reads which of a mesh's instances it's drawing.
        var readsInstance = false
        /// The definitions of nodes that aren't drawn: what they'd give reads as their inputs' defaults.
        var unsupported: [String] = []
    }

    struct Parameter: Hashable {
        var name: String
        var uniform: String
        var type: ShaderGraph.DataType
    }

    /// An image read, and how.
    struct Image: Hashable {
        enum Source: Hashable {
            case parameter(String)
            /// One of the graph's own.
            case resource(String)
        }
        var source: Source
        var sampler: TextureSampler
        /// Whether it's all of a texture's slices, faces or depths, one below another, rather than its first.
        var isWhole = false
    }

    /// The most images a material draws from: the textures its backends bind.
    static let maximumImages = 6

    /// The material's own textures that images are read from, whose properties hold them: the fragment stage has no room for
    /// samplers of their own. The normal map's comes last: a material's own normal is worked out from it.
    static let samplers = ["u_diffuseTexture", "u_metallicRoughnessTexture", "u_occlusionTexture", "u_emissionTexture", "u_customTexture",
                           "u_normalTexture"]

    enum Stage { case surface, geometry }

    /// GLSL, and the type of what it gives.
    private struct Expression {
        var code: String
        var type: ShaderGraph.DataType
        /// For a file or a string, what it is.
        var text: String?
        var parameter: String?
    }

    private final class State {
        var program = Program()
        var body: [String] = []
        var count = 0
        var known: [String: [String: Expression]] = [:]
        var stage = Stage.surface
        /// What the geometry modifier gives the surface, by name.
        var attributes: Set<String> = []
        /// Whether it gives vertices colours.
        var hasColors = false
    }

    /// A graph, and, for one that's a node of another, what its arguments are there.
    private final class Scope {
        let graph: ShaderGraph
        let path: String
        let outer: (scope: Scope, node: String)?

        init(_ graph: ShaderGraph, path: String = "", outer: (scope: Scope, node: String)? = nil) {
            self.graph = graph
            self.path = path
            self.outer = outer
        }
    }

    private let state = State()

    static func compile(_ graph: ShaderGraph) -> Program {
        let compiler = ShaderGraphCompiler(), scope = Scope(graph)
        // The mesh first: its surface reads what that gives it.
        for output in graph.outputs.sorted(by: { $0.type == .geometryModifier && $1.type != .geometryModifier }) {
            guard let edge = graph.edge(into: graph.results.name, output.name) else { continue }
            switch output.type {
            case .surfaceShader: compiler.surface(edge, scope)
            case .geometryModifier: compiler.geometry(edge, scope)
            default: continue
            }
        }
        compiler.state.program.unsupported = Array(Set(compiler.state.program.unsupported)).sorted()
        return compiler.state.program
    }

    // MARK: Shaders

    /// The shader node an edge comes from, through graphs that are nodes.
    private func shader(_ edge: ShaderGraph.Edge, _ scope: Scope) -> (ShaderGraph.Node, Scope)? {
        guard let node = scope.graph[edge.outputNode] else { return nil }
        if case .graph(let inner) = node.data {
            let port = edge.outputPort ?? inner.outputs.first?.name ?? ""
            guard let next = inner.edge(into: inner.results.name, port) else { return nil }
            return shader(next, Scope(inner, path: scope.path + node.name + "/", outer: (scope, node.name)))
        }
        if case .definition(let definition) = node.data, definition.functionalName == "dot", let next = scope.graph.edge(into: node.name, "in") {
            return shader(next, scope)
        }
        return (node, scope)
    }

    private func begin(_ stage: Stage) {
        state.stage = stage
        state.body = []
        state.known = [:]
    }

    private func surface(_ edge: ShaderGraph.Edge, _ scope: Scope) {
        guard let (node, scope) = shader(edge, scope), case .definition(let definition) = node.data else { return }
        begin(.surface)
        func read(_ name: String, _ type: ShaderGraph.DataType) -> String { converted(input(name, of: node, scope), to: type) }
        func isPlain(_ name: String, _ value: Float) -> Bool {
            // Whether an input is nothing but a number: its default, or a constant.
            guard let input = node.inputs.first(where: { $0.name == name }) else { return true }
            guard let edge = scope.graph.edge(into: node.name, name) else { return input.defaultValue?.numbers?.allSatisfy { $0 == value } ?? true }
            if case .constant(let constant) = scope.graph[edge.outputNode]?.data { return constant.numbers?.allSatisfy { $0 == value } ?? false }
            return false
        }
        var lines: [String] = []
        func opacity(_ code: String, _ name: String, threshold: String? = nil) {
            lines.append("float sg_opacity = \(code);")
            if let threshold, !isPlain(threshold, 0) {
                lines.append("if (sg_opacity < \(read(threshold, .float))) discard;")
                lines.append("sg_opacity = 1.0;")
            } else if !isPlain(name, 1) {
                state.program.isTranslucent = true
            }
        }
        func normal(_ name: String, onlyMaps: Bool = false) {
            // The mesh's own, for a material whose normal texture's place another image has.
            lines.append("_surface.normal = normalize(v_normal);")
            lines.append("if (u_isDoubleSided != 0 && dot(cross(dFdx(v_worldPosition), dFdy(v_worldPosition)), _surface.view) * dot(cross(dFdx(v_worldPosition), dFdy(v_worldPosition)), _surface.normal) < 0.0) _surface.normal = -_surface.normal;")
            guard let edge = scope.graph.edge(into: node.name, name) else { return }
            if onlyMaps, case .definition(let from) = scope.graph[edge.outputNode]?.data, !from.functionalName.hasPrefix("normal") || from.functionalName == "normal" { return }
            lines.append("_surface.normal = sg_world_normal(normalize(\(read(name, .float3))), _surface.normal, v_worldPosition, v_textureCoordinate);")
        }
        func lit(color: String, emission: String, metallic: String?, roughness: String, occlusion: String?, coat: String?, coatRoughness: String?) {
            lines.append("_surface.diffuse = vec4(\(color), sg_opacity);")
            lines.append("_surface.emission = vec4(\(emission), 1.0);")
            lines.append("_surface.metalness = \(metallic.map { read($0, .float) } ?? "0.0");")
            lines.append("_surface.roughness = \(read(roughness, .float));")
            lines.append("_surface.ambientOcclusion = \(occlusion.map { read($0, .float) } ?? "1.0");")
            if let coat, let coatRoughness, !isPlain(coat, 0) {
                state.program.hasClearcoat = true
                lines.append("_surface.clearCoat = \(read(coat, .float));")
                lines.append("_surface.clearCoatRoughness = \(read(coatRoughness, .float));")
            }
        }
        func has(_ name: String, _ value: Float) -> Bool { node.inputs.contains { $0.name == name } && !isPlain(name, value) }
        // Light that goes in and comes out beside: from lamps, spread, and from around, added.
        func scatters(_ names: [String]) {
            guard has(names[0], 0) else { return }
            let weight = read(names[0], .float), color = read(names[1], .float3), radius = read(names[2], .float), scale = read(names[3], .float3)
            lines.append("subsurface = \(weight) * (1.0 - \(read(names[4], .float)));")
            lines.append("subsurfaceReach = clamp(toWide * \(color) * (toWide * \(scale)) * \(radius), 1e-4, 1.0);")
            lines.append("_surface.emission.rgb += sg_radiance(_surface.normal) * \(color) * \(scale) * (0.787 * \(weight) * min(\(radius) * \(radius), 8.0));")
        }
        // How rough a matte surface is, by which the light from around it lessens as well.
        func matte(_ name: String, _ share: String) {
            guard has(name, 0) else { return }
            lines.append("matteRoughness = clamp(\(read(name, .float)), 0.0, 1.0);")
            lines.append("if (matteRoughness > 0.0) surroundings = \(share) * (1.0 - 0.5 * matteRoughness * matteRoughness / (matteRoughness * matteRoughness + 0.33) + 0.05 * matteRoughness);")
        }
        // The newer surface's: only what's given, as each costs a shader time. Its `specularIOR` changes nothing.
        func layers() {
            func add(_ line: String) { lines.append(line) }
            var level = [has("specular", 0.5) ? read("specular", .float) : "0.5"]
            if has("specularWeight", 1) { level.append(read("specularWeight", .float)) }
            if level != ["0.5"] { add("specularLevel = \(level.joined(separator: " * "));") }
            if has("specularColor", 1) { add("specularTint = \(read("specularColor", .float3));") }
            if has("sheenColor", 0) { add("sheen = \(read("sheenColor", .float3));") }
            if has("specularAnisotropyLevel", 0) {
                add("anisotropy = \(read("specularAnisotropyLevel", .float));")
                add("anisotropyAngle = \(read("specularAnisotropyAngle", .float));")
            }
            scatters(["subsurfaceWeight", "subsurfaceColor", "subsurfaceRadius", "subsurfaceRadiusScale", "subsurfaceScatterAnisotropy"])
            matte("baseDiffuseRoughness", inverse)
            if has("bakedIndirectIrradiance", -1) { add("bakedLight = \(read("bakedIndirectIrradiance", .float3)) * \(inverse);") }
            for (name, target) in [("clearcoatNormal", "coatNormal"), ("bentNormal", "openNormal")] where scope.graph.edge(into: node.name, name) != nil {
                add("\(target) = sg_world_normal(normalize(\(read(name, .float3))), normalize(v_normal), v_worldPosition, v_textureCoordinate);")
            }
        }
        let inverse = "0.31830989"
        lines.append("isGraph = true;")
        switch definition.functionalName {
        case "realitykit_pbr_surfaceshader":
            opacity(read("opacity", .float), "opacity", threshold: "opacityThreshold")
            lit(color: read("baseColor", .float3) + unpremultiplied(isPlain("hasPremultipliedAlpha", 0)), emission: read("emissiveColor", .float3),
                metallic: "metallic", roughness: "roughness", occlusion: "ambientOcclusion", coat: "clearcoat", coatRoughness: "clearcoatRoughness")
            normal("normal")
            layers()
        case "realitykit_hair_surfaceshader":
            // As a plain surface with a strand's highlights.
            opacity(read("opacity", .float), "opacity", threshold: "opacityThreshold")
            lit(color: read("baseColor", .float3) + unpremultiplied(isPlain("hasPremultipliedAlpha", 0)), emission: "vec3(0.0)",
                metallic: nil, roughness: "primaryRoughness", occlusion: "ambientOcclusion", coat: nil, coatRoughness: nil)
            lines.append("specularLevel = 0.5 * \(read("primarySpecular", .float));")
            if has("primarySpecularColor", 1) { lines.append("specularTint = \(read("primarySpecularColor", .float3));") }
            normal("normal")
            // Its second highlight, and light from behind it.
            for (weight, color, share) in [("secondarySpecular", "secondarySpecularColor", "0.0472"), ("backlitScale", "backlitColor", "0.0454")] where has(weight, 0) {
                lines.append("_surface.emission.rgb += sg_radiance(_surface.normal) * \(read(color, .float3)) * (\(read(weight, .float)) * \(share));")
            }
        case "UsdPreviewSurface":
            opacity(read("opacity", .float), "opacity", threshold: "opacityThreshold")
            lit(color: read("diffuseColor", .float3), emission: read("emissiveColor", .float3), metallic: "metallic", roughness: "roughness",
                occlusion: "occlusion", coat: "clearcoat", coatRoughness: "clearcoatRoughness")
            normal("normal")
            // At most twice what glass reflects.
            if has("ior", 1.5) { lines.append("specularLevel = min(sg_reflectance(\(read("ior", .float))) / 0.08, 1.0);") }
        case "standard_surface":
            opacity("dot(\(read("opacity", .float3)), vec3(1.0 / 3.0))", "opacity")
            // MaterialX's surfaces take a share of what's around them, and Apple's draws none of their sheen, film or transmission.
            let coated = has("coat", 0) && has("coat_color", 1) ? " * mix(vec3(1.0), \(read("coat_color", .float3)), \(read("coat", .float)))" : ""
            lit(color: "\(read("base_color", .float3)) * \(read("base", .float))\(coated)", emission: "\(read("emission_color", .float3)) * \(read("emission", .float))",
                metallic: "metalness", roughness: "specular_roughness", occlusion: nil, coat: "coat", coatRoughness: "coat_roughness")
            lines.append("surroundings = \(inverse);")
            if has("specular", 1) { lines.append("specularLevel = 0.5 * \(read("specular", .float));") }
            matte("diffuse_roughness", inverse)
            normal("normal", onlyMaps: true)
        case "open_pbr_surface":
            opacity(read("geometry_opacity", .float), "geometry_opacity")
            var coated = ""
            if has("coat_weight", 0) {
                let weight = read("coat_weight", .float), color = read("base_color", .float3)
                coated = " * mix(vec3(1.0), \(read("coat_color", .float3)), \(weight)) * sg_coat_darkening(\(color), \(read("coat_ior", .float)), \(weight) * \(read("coat_darkening", .float)))"
            }
            lit(color: "\(read("base_color", .float3)) * \(read("base_weight", .float))\(coated)",
                emission: "\(read("emission_color", .float3)) * \(read("emission_luminance", .float))",
                metallic: "base_metalness", roughness: "specular_roughness", occlusion: nil, coat: "coat_weight", coatRoughness: "coat_roughness")
            lines.append("surroundings = \(inverse);")
            if has("specular_weight", 1) { lines.append("specularLevel = 0.5 * \(read("specular_weight", .float));") }
            matte("base_diffuse_roughness", inverse)
            normal("geometry_normal", onlyMaps: true)
            scatters(["subsurface_weight", "subsurface_color", "subsurface_radius", "subsurface_radius_scale", "subsurface_scatter_anisotropy"])
        case "realitykit_unlit_surfaceshader":
            state.program.isUnlit = true
            state.program.isToneMapped = !isPlain("applyPostProcessToneMap", 0)
            opacity(read("opacity", .float), "opacity", threshold: "opacityThreshold")
            lines.append("_surface.diffuse = vec4(\(read("color", .float3))\(unpremultiplied(isPlain("hasPremultipliedAlpha", 0))), sg_opacity);")
        case "surface_unlit":
            state.program.isUnlit = true
            opacity(read("opacity", .float), "opacity")
            lines.append("_surface.diffuse = vec4(\(read("emission_color", .float3)) * \(read("emission", .float)), sg_opacity);")
        case "realitykit_occlusion":
            state.program.isOccluder = true
            return
        case "realitykit_portal_surface_shader":
            state.program.isPortal = true
            return
        default:
            state.program.unsupported.append(definition.name)
            return
        }
        state.program.surface = source(declaring: """
        vec3 sg_radiance(vec3 normal) {
            return u_hasEnvironment == 0 ? vec3(0.0) : environmentDiffuse(normal, u_environmentHarmonics, u_environmentRotation) * u_environmentIntensity;
        }
        vec3 sg_reflection(vec3 direction, float roughness) {
            #ifndef ENVIRONMENT_DIFFUSE_ONLY
            if (u_hasEnvironment != 0) return environmentLight(environmentUV(direction, u_environmentRotation), roughness * u_environmentLevels) * u_environmentIntensity;
            #endif
            return vec3(0.0);
        }
        float sg_reflectance(float ior) { float f = (ior - 1.0) / (ior + 1.0); return f * f; }
        vec3 sg_world_normal(vec3 t, vec3 n, vec3 position, vec2 uv) {
            vec3 q1 = dFdx(position), q2 = dFdy(position);
            vec2 st1 = dFdx(uv), st2 = dFdy(uv);
            float determinant = st1.x * st2.y - st1.y * st2.x;
            if (abs(determinant) < 1e-12) return n;
            vec3 x = normalize((q1 * st2.y - q2 * st1.y) / determinant);
            x = normalize(x - n * dot(n, x));
            return normalize(mat3(x, normalize(cross(n, x)) * -sign(determinant), n) * t);
        }
        """, body: state.body + lines)
    }

    private func unpremultiplied(_ isStraight: Bool) -> String {
        isStraight ? "" : " / max(sg_opacity, 1e-6)"
    }

    private func geometry(_ edge: ShaderGraph.Edge, _ scope: Scope) {
        guard let (node, scope) = shader(edge, scope), case .definition(let definition) = node.data else { return }
        guard ["realitykit_geometrymodifier_vertexshader", "realitykit_portal_geometry_modifier"].contains(definition.functionalName) else {
            state.program.unsupported.append(definition.name)
            return
        }
        begin(.geometry)
        func read(_ name: String, _ type: ShaderGraph.DataType) -> String? {
            scope.graph.edge(into: node.name, name) == nil ? nil : converted(input(name, of: node, scope), to: type)
        }
        // All read before any's written: what's read is the mesh's own.
        let offset = read("modelPositionOffset", .float3), color = read("color", .float4), normal = read("normal", .float3)
        let uv0 = read("uv0", .float2), uv1 = read("uv1", .float2)
        let bitangent = normal == nil ? nil : read("bitangent", .float3)
        var first: [String] = [], second: [String] = []
        func set(_ value: String?, _ type: String, _ target: String, _ write: (String) -> String) {
            guard let value else { return }
            let name = "sg_out\(first.count)"
            first.append("\(type) \(name) = \(value);")
            second.append("\(target) = \(write(name));")
        }
        set(offset, "vec3", "_geometry.position") { "vec4(_geometry.position.xyz + \($0), 1.0)" }
        set(color, "vec4", "_geometry.color") { $0 }
        set(normal, "vec3", "_geometry.normal") { $0 }
        // The mesh's tangents' other side, by its normal: which way round the coordinates go stays.
        set(bitangent, "vec3", "_geometry.tangent.xyz") { "cross(\($0), _geometry.normal) * _geometry.tangent.w" }
        set(uv0, "vec2", "_geometry.texcoords[0]") { "vec2(\($0).x, 1.0 - \($0).y)" }
        set(uv1, "vec2", "_geometry.texcoords[1]") { "vec2(\($0).x, 1.0 - \($0).y)" }
        var given: [String] = []
        for input in definition.inputs where input.name.hasPrefix("userAttribute") {
            // Ones that aren't given are as an input's default is, not as they are without a modifier.
            let value = converted(self.input(input.name, of: node, scope), to: input.type), type = input.type.glsl ?? "vec4"
            given.append("out \(type) sg_\(input.name);")
            second.append("sg_\(input.name) = \(value);")
            state.attributes.insert(input.name)
        }
        state.hasColors = color != nil
        guard !first.isEmpty || !second.isEmpty else { return }
        state.program.geometry = source(declaring: given.joined(separator: "\n"), body: state.body + first + second)
    }

    private func source(declaring functions: String, body: [String]) -> String {
        var lines = ["#pragma arguments"]
        for parameter in state.program.parameters {
            let type = switch parameter.type {
            case .bool: "int"
            case .float2x2, .half2x2, .float3x3, .half3x3: "mat4"
            default: parameter.type.glsl ?? "float"
            }
            lines.append("\(type) \(parameter.uniform);")
        }
        for (index, image) in state.program.images.enumerated() {
            lines.append("float sg_light\(index);")
            if image.isWhole { lines.append("int sg_count\(index);") }
            lines.append("int sg_levels\(index);")
        }
        if state.program.readsInstance { lines.append("int sg_instance;") }
        if state.program.readsColors { lines.append("int sg_colored;") }
        let functions = state.stage == .geometry ? functions
            : ([functions] + state.attributes.sorted().map { "in \(Self.attributeType($0)) sg_\($0);" }).joined(separator: "\n")
        let code = body.joined(separator: "\n")
        lines += ["#pragma declarations", ShaderNodes.functions, functions]
        if ["sg_noise", "sg_fractal", "sg_worley", "sg_hash"].contains(where: { code.contains($0) }) { lines.append(ShaderNodes.noise) }
        if ["sg_slice", "sg_volume", "sg_cube"].contains(where: { code.contains($0) }) { lines.append(ShaderNodes.slices) }
        lines.append("#pragma body")
        return (lines + body).joined(separator: "\n")
    }

    private static func attributeType(_ name: String) -> String { name.contains("Half2") ? "vec2" : "vec4" }

    // MARK: Values

    private func statement(_ code: String, _ type: ShaderGraph.DataType) -> Expression {
        let name = "sg_\(state.count)"
        state.count += 1
        state.body.append("\(type.glsl ?? "float") \(name) = \(code);")
        return Expression(code: name, type: type)
    }

    /// What a node's input is: what's connected to it, else its default, else, for a place or a direction, where it's
    /// drawing.
    private func input(_ name: String, of node: ShaderGraph.Node, _ scope: Scope) -> Expression {
        if let edge = scope.graph.edge(into: node.name, name) { return output(of: edge, scope) }
        guard let input = node.inputs.first(where: { $0.name == name }) else { return Expression(code: "0.0", type: .float) }
        if let value = input.defaultValue { return constant(value) }
        var function = ""
        if case .definition(let definition) = node.data { function = definition.functionalName }
        switch name {
        case "normal" where function == "normalmap": return Expression(code: "vec3(0.0, 0.0, 1.0)", type: .float3)
        case "tangent" where function == "normalmap": return Expression(code: "vec3(1.0, 0.0, 0.0)", type: .float3)
        case "in" where function == "UsdTransform2d": return zero(.float2)
        case "texcoord" where function.hasPrefix("RealityKitTextureCube"):
            return Expression(code: place("position:object") ?? "vec3(0.0)", type: .float3)
        case "texcoord" where input.type == .float3: return Expression(code: place("normal:world") ?? "vec3(0.0)", type: .float3)
        case "texcoord", "st", "in" where input.type == .float2: return Expression(code: place("uv0") ?? "vec2(0.0)", type: .float2)
        case "position": return Expression(code: place("position:object") ?? "vec3(0.0)", type: .float3)
        case "normal": return Expression(code: place("normal:world") ?? "vec3(0.0, 0.0, 1.0)", type: .float3)
        case "tangent": return Expression(code: place("tangent:world") ?? "vec3(1.0, 0.0, 0.0)", type: .float3)
        case "axis": return Expression(code: "vec3(0.0, 1.0, 0.0)", type: .float3)
        case "amount": return Expression(code: "vec3(0.0, 1.0, 1.0)", type: .float3)
        case "in": return Expression(code: "vec3(0.5, 0.5, 1.0)", type: .float3)
        default: return zero(input.type)
        }
    }

    private func zero(_ type: ShaderGraph.DataType) -> Expression {
        guard let count = type.componentCount, let value = ShaderGraph.Value(type, Array(repeating: 0, count: count)) else {
            return Expression(code: "0.0", type: type, text: "")
        }
        return constant(value)
    }

    private func constant(_ value: ShaderGraph.Value) -> Expression {
        guard let numbers = value.numbers, let glsl = value.dataType.glsl else {
            if case .string(let text) = value { return Expression(code: "0.0", type: .string, text: text) }
            return Expression(code: "0.0", type: value.dataType)
        }
        return Expression(code: Self.literal(numbers, glsl), type: value.dataType)
    }

    static func literal(_ numbers: [Float], _ type: String) -> String {
        func number(_ v: Float) -> String {
            switch type {
            case "bool": return v != 0 ? "true" : "false"
            case "int", "ivec2", "ivec3", "ivec4": return v < 0 ? "(\(Int(v)))" : "\(Int(v))"
            default:
                let finite = v.isNaN ? 0 : min(max(v, -1e38), 1e38)
                return finite < 0 ? "(\(finite))" : "\(finite)"
            }
        }
        let parts = numbers.map(number)
        return parts.count == 1 ? parts[0] : "\(type)(\(parts.joined(separator: ", ")))"
    }

    /// One type read as another: a number for all of a vector's parts, a vector without its last or with 1 after it.
    private func converted(_ value: Expression, to type: ShaderGraph.DataType) -> String {
        guard let from = value.type.glsl, let to = type.glsl, from != to else { return value.code }
        if from.hasPrefix("mat"), !to.hasPrefix("mat") {
            // A matrix's first column.
            return converted(Expression(code: "(\(value.code))[0]", type: from == "mat2" ? .float2 : from == "mat3" ? .float3 : .float4), to: type)
        }
        let code = "(\(value.code))"
        func size(_ type: ShaderGraph.DataType) -> Int { type.componentCount ?? 1 }
        switch (from, to) {
        case ("bool", "int"), ("bool", "float"): return "(\(value.code) ? \(to == "int" ? "1 : 0" : "1.0 : 0.0"))"
        case ("int", "bool"): return "(\(value.code) != 0)"
        case ("float", "bool"): return "(\(value.code) != 0.0)"
        case _ where size(value.type) == 1 || size(value.type) == size(type): return "\(to)\(code)"
        case _ where size(value.type) > size(type):
            return size(type) == 1 ? "\(to)(\(code).x)" : "\(to)(\(code).\(["xy", "xyz"][size(type) - 2]))"
        default:
            let rest = (size(value.type)..<size(type)).map { $0 == 3 ? "1.0" : "0.0" }.joined(separator: ", ")
            return "\(to)(\(code), \(rest))"
        }
    }

    private func output(of edge: ShaderGraph.Edge, _ scope: Scope) -> Expression {
        guard let node = scope.graph[edge.outputNode] else { return zero(.float) }
        let port = edge.outputPort ?? node.outputs.first?.name ?? "out"
        if edge.outputNode == scope.graph.arguments.name { return argument(port, scope) }
        let key = scope.path + node.name
        if let known = state.known[key]?[port] { return known }
        let expression: Expression
        switch node.data {
        case .constant(let value): expression = constant(value)
        case .graph(let inner):
            if let next = inner.edge(into: inner.results.name, port) {
                expression = output(of: next, Scope(inner, path: key + "/", outer: (scope, node.name)))
            } else {
                expression = inner.outputs.first { $0.name == port }.map { output in output.defaultValue.map(constant) ?? zero(output.type) } ?? zero(.float)
            }
        case .definition(let definition): expression = value(of: node, definition, port, scope)
        }
        state.known[key, default: [:]][port] = expression
        return expression
    }

    private func argument(_ name: String, _ scope: Scope) -> Expression {
        if let outer = scope.outer, let node = outer.scope.graph[outer.node] { return input(name, of: node, outer.scope) }
        guard let input = scope.graph.inputs.first(where: { $0.name == name }) else { return zero(.float) }
        if input.type == .texture { return Expression(code: "", type: .texture, parameter: name) }
        if input.type == .string { return input.defaultValue.map(constant) ?? zero(.string) }
        let parameter: Parameter
        if let known = state.program.parameters.first(where: { $0.name == name }) {
            parameter = known
        } else {
            parameter = Parameter(name: name, uniform: "sg_parameter\(state.program.parameters.count)", type: input.type)
            state.program.parameters.append(parameter)
        }
        let code = switch input.type {
        case .bool: "(\(parameter.uniform) != 0)"
        case .float2x2, .half2x2: "mat2(\(parameter.uniform))"
        case .float3x3, .half3x3: "mat3(\(parameter.uniform))"
        default: parameter.uniform
        }
        return Expression(code: code, type: input.type)
    }

    /// Where it's drawing, in the stage being written.
    private func place(_ name: String) -> String? {
        let isSurface = state.stage == .surface
        func turned(_ vector: String) -> String { "normalize((scn_node.inverseModelTransform * vec4(\(vector), 0.0)).xyz)" }
        func out(_ vector: String) -> String { "normalize((scn_node.modelTransform * vec4(\(vector), 0.0)).xyz)" }
        let eye = "(scn_frame.inverseViewTransform * vec4(0.0, 0.0, 0.0, 1.0)).xyz"
        // Coordinates' v is up in a graph, and down in meshes here, as images' rows are.
        switch name {
        case "uv0": return isSurface ? "vec2(v_textureCoordinate.x, 1.0 - v_textureCoordinate.y)" : "vec2(_geometry.texcoords[0].x, 1.0 - _geometry.texcoords[0].y)"
        case "uv1": return isSurface ? "vec2(v_textureCoordinate1.x, 1.0 - v_textureCoordinate1.y)" : "vec2(_geometry.texcoords[1].x, 1.0 - _geometry.texcoords[1].y)"
        case "color": return isSurface ? "v_color" : "_geometry.color"
        // Black where a mesh has none.
        case "ownColor":
            if isSurface && state.hasColors { return "v_color" }
            state.program.readsColors = true
            return "(sg_colored != 0 ? \(isSurface ? "v_color" : "_geometry.color") : vec4(0.0, 0.0, 0.0, 1.0))"
        case "time": return "scn_frame.time"
        case "position:object", "position:model": return isSurface ? "(scn_node.inverseModelTransform * vec4(v_worldPosition, 1.0)).xyz" : "_geometry.position.xyz"
        case "position:world": return isSurface ? "v_worldPosition" : "(scn_node.modelTransform * _geometry.position).xyz"
        case "normal:object", "normal:model": return isSurface ? "normalize((transpose(scn_node.modelTransform) * vec4(v_normal, 0.0)).xyz)" : "_geometry.normal"
        case "normal:world": return isSurface ? "normalize(v_normal)" : "normalize((transpose(scn_node.inverseModelTransform) * vec4(_geometry.normal, 0.0)).xyz)"
        case "tangent:object", "tangent:model": return isSurface ? turned("v_tangent.xyz") : "_geometry.tangent.xyz"
        case "tangent:world": return isSurface ? "normalize(v_tangent.xyz)" : out("_geometry.tangent.xyz")
        case "bitangent:object", "bitangent:model": return isSurface ? turned("cross(v_normal, v_tangent.xyz) * v_tangent.w") : "(cross(_geometry.normal, _geometry.tangent.xyz) * _geometry.tangent.w)"
        case "bitangent:world": return isSurface ? "normalize(cross(v_normal, v_tangent.xyz) * v_tangent.w)" : out("cross(_geometry.normal, _geometry.tangent.xyz) * _geometry.tangent.w")
        case "camera:world": return eye
        case "camera:object", "camera:model": return "(scn_node.inverseModelTransform * vec4(\(eye), 1.0)).xyz"
        case "view:world": return "normalize(\(eye) - \(place("position:world")!))"
        case "view:object", "view:model": return turned("\(eye) - \(place("position:world")!)")
        case "up:world": return "vec3(0.0, 1.0, 0.0)"
        case "up:object", "up:model": return turned("vec3(0.0, 1.0, 0.0)")
        case "model_to_world": return "scn_node.modelTransform"
        case "world_to_model": return "scn_node.inverseModelTransform"
        case "model_to_view": return "scn_node.modelViewTransform"
        case "world_to_view": return "scn_frame.viewTransform"
        case "view_to_projection": return "scn_frame.projectionTransform"
        case "projection_to_view": return "scn_frame.inverseProjectionTransform"
        // From the top, and near is 1.
        case "screen": return isSurface ? "vec4(gl_FragCoord.x, 1.0 / scn_frame.inverseResolution.y - gl_FragCoord.y, 1.0 - gl_FragCoord.z, gl_FragCoord.w)" : nil
        case "instance":
            state.program.readsInstance = true
            return "sg_instance"
        default: return nil
        }
    }

    private func value(of node: ShaderGraph.Node, _ definition: ShaderGraph.NodeDefinition, _ port: String, _ scope: Scope) -> Expression {
        guard let output = definition.outputs.first(where: { $0.name == port }) ?? definition.outputs.first else { return zero(.float) }
        func read(_ name: String, _ type: ShaderGraph.DataType) -> String { converted(input(name, of: node, scope), to: type) }
        func text(_ name: String) -> String { input(name, of: node, scope).text ?? "" }
        func placed(_ name: String, _ type: ShaderGraph.DataType = .float3) -> Expression {
            guard let code = place(name) else { return unsupported() }
            return statement(converted(Expression(code: code, type: type), to: output.type), output.type)
        }
        func unsupported() -> Expression {
            state.program.unsupported.append(definition.name)
            return output.defaultValue.map(constant) ?? zero(output.type)
        }
        guard let entry = ShaderNodes[definition.name] else { return unsupported() }
        if let code = entry.code[output.name] {
            // Vertices are only told apart as they're placed.
            if code.contains("gl_VertexID"), state.stage == .surface { return unsupported() }
            if code.hasPrefix("@") { return placed(String(code.dropFirst()), output.type) }
            if definition.functionalName == "constant" || definition.functionalName == "dot" {
                if output.type == .texture || output.type == .string { return input(definition.functionalName == "dot" ? "in" : "value", of: node, scope) }
                return input(definition.functionalName == "dot" ? "in" : "value", of: node, scope)
            }
            var filled = code.replacing("{T}", with: entry.type.glsl ?? "float")
            for port in definition.inputs where filled.contains("{\(port.name)}") {
                var value = read(port.name, port.type)
                if entry.elements.contains(port.name), port.type.glsl != entry.type.glsl {
                    value = converted(Expression(code: value, type: port.type), to: entry.type)
                }
                filled = filled.replacing("{\(port.name)}", with: "(\(value))")
            }
            if definition.functionalName == "convert" { filled = converted(Expression(code: filled, type: entry.type), to: output.type) }
            return statement(filled, output.type)
        }
        switch definition.functionalName {
        case "position", "normal", "tangent", "bitangent":
            return placed("\(definition.functionalName):\(text("space"))")
        case "realitykit_viewdirection": return placed("view:\(text("space"))")
        case "realitykit_cameraposition": return placed("camera:\(text("space"))")
        case "updirection": return placed("up:\(text("space"))")
        case "texcoord":
            // A mesh has two.
            let index = input("index", of: node, scope).code
            guard index == "0" || index == "1" else {
                return output.type.componentCount == 4 ? Expression(code: "vec4(0.0, 0.0, 0.0, 1.0)", type: output.type) : zero(output.type)
            }
            guard let code = place(index == "1" ? "uv1" : "uv0") else { return unsupported() }
            return statement(output.type.componentCount == 4 ? "vec4(\(code), 0.0, 0.0)" : converted(Expression(code: code, type: .float2), to: output.type), output.type)
        case "geomcolor": return placed("ownColor", .float4)
        case _ where definition.functionalName.hasPrefix("realitykit_surface_custom_attribute"):
            // As it is without a geometry modifier, else what that gave.
            let name = "userAttribute" + definition.name.dropFirst("ND_realitykit_surface_custom_attribute".count).replacing("_half", with: "Half")
            guard state.stage == .surface else { return unsupported() }
            if state.attributes.contains(name) { return Expression(code: "sg_\(name)", type: output.type) }
            return Expression(code: name.contains("Half4") ? "vec4(0.0, 0.0, 0.0, 1.0)" : name.hasSuffix("Half2_1") ? "vec2(0.0, 1.0)" : zero(output.type).code, type: output.type)
        case "geompropvalue", "UsdPrimvarReader":
            let name = text(definition.functionalName == "geompropvalue" ? "geomprop" : "varname")
            if let set = scope.graph.primvarMappings[name] ?? Self.mappings[name] {
                switch set {
                case .uv0: return placed("uv0", .float2)
                case .uv1: return placed("uv1", .float2)
                default: break
                }
            }
            if name == "displayColor" { return placed("color", .float4) }
            return statement(read(definition.functionalName == "geompropvalue" ? "default" : "fallback", output.type), output.type)
        case "transformpoint", "transformvector", "transformnormal":
            let from = text("fromspace"), to = text("tospace")
            func isWorld(_ space: String) -> Bool { space == "world" }
            let value = read("in", .float3)
            guard isWorld(from) != isWorld(to) else {
                return definition.functionalName == "transformnormal" ? statement("normalize(\(value))", output.type) : input("in", of: node, scope)
            }
            let (matrix, inverse) = isWorld(to) ? ("scn_node.modelTransform", "scn_node.inverseModelTransform") : ("scn_node.inverseModelTransform", "scn_node.modelTransform")
            switch definition.functionalName {
            case "transformpoint": return statement("(\(matrix) * vec4(\(value), 1.0)).xyz", output.type)
            case "transformvector": return statement("(\(matrix) * vec4(\(value), 0.0)).xyz", output.type)
            default: return statement("normalize((transpose(\(inverse)) * vec4(\(value), 0.0)).xyz)", output.type)
            }
        case "swizzle":
            let value = "(" + read("in", entry.type) + ")", isNumber = entry.type.componentCount == 1
            let parts = text("channels").map { channel -> String in
                switch channel {
                case "0": "0.0"
                case "1": "1.0"
                default: isNumber ? value : value + ".\(channel)"
                }
            }
            guard parts.count == output.type.componentCount, text("channels").allSatisfy({ "rgbaxyzw01".contains($0) }) else { return unsupported() }
            return statement(parts.count == 1 ? parts[0] : "\(output.type.glsl ?? "vec4")(\(parts.joined(separator: ", ")))", output.type)
        case "image", "tiledimage", "realitykit_image", "realitykit_cubeimage", "triplanarprojection", "UsdUVTexture",
             _ where definition.functionalName.hasPrefix("RealityKitTexture") || definition.functionalName == "RealityKitImageInfo":
            return image(node, definition, output, scope, entry.type)
        case "realitykit_environment_radiance":
            guard state.stage == .surface else { return unsupported() }
            // As a surface of these would reflect what's around.
            let normal = statement("normalize(\(read("normal", .float3)))", .float3).code, rough = statement("clamp(\(read("roughness", .float)), 0.0, 1.0)", .float).code
            let color = statement(read("baseColor", .float3), .float3).code, metal = statement(read("metallic", .float), .float).code
            let shine = statement("mix(vec3(0.08 * \(read("specular", .float))), \(color), \(metal))", .float3).code
            let facing = statement("clamp(abs(dot(\(normal), _surface.view)), 1e-4, 1.0)", .float).code
            return statement(output.name == "diffuseRadiance"
                ? "sg_radiance(\(normal)) * matteAlbedo(\(color) * (1.0 - \(metal)), 1.0 - \(shine), \(rough), \(facing))"
                : "sg_reflection(reflect(-_surface.view, \(normal)), \(rough)) * (\(shine) * highlightAlbedo(\(rough), \(facing)).x + highlightAlbedo(\(rough), \(facing)).y)", output.type)
        default:
            return unsupported()
        }
    }

    /// Names of texture coordinates files use.
    private static let mappings: [String: ShaderGraph.TextureCoordinate] = [
        "st": .uv0, "st0": .uv0, "UVMap": .uv0, "uv": .uv0, "uv0": .uv0, "Texture_uv": .uv0, "st1": .uv1, "uv1": .uv1,
    ]

    private func image(_ node: ShaderGraph.Node, _ definition: ShaderGraph.NodeDefinition, _ output: ShaderGraph.NodeDefinition.Output, _ scope: Scope,
                       _ type: ShaderGraph.DataType) -> Expression {
        let function = definition.functionalName, isUSD = function == "UsdUVTexture"
        let isCube = function.contains("Cube") || function == "realitykit_cubeimage", isVolume = function.contains("Texture3D"), isArray = function.contains("2DArray")
        let isPixel = function.contains("Pixel"), isRead = function.hasSuffix("Read"), isInfo = function == "RealityKitImageInfo"
        let isWhole = isCube || isVolume || isArray || (isInfo && !definition.name.contains("2d"))
        func has(_ name: String) -> Bool { definition.inputs.contains { $0.name == name } }
        func text(_ names: [String]) -> String? { names.first(where: has).map { input($0, of: node, scope).text ?? "" } }
        func read(_ name: String, _ type: ShaderGraph.DataType) -> String { converted(input(name, of: node, scope), to: type) }
        /// Whether a port's given something other than its default.
        func isGiven(_ name: String) -> Bool {
            guard has(name) else { return false }
            if scope.graph.edge(into: node.name, name) != nil { return true }
            return node.inputs.first { $0.name == name }?.defaultValue != definition.inputs.first { $0.name == name }?.defaultValue
        }
        func none() -> Expression {
            if isInfo { return zero(output.type) }
            let value = Expression(code: converted(input(isUSD ? "fallback" : "default", of: node, scope), to: type), type: type)
            return part(output.name, of: value, as: output.type)
        }
        func wrap(_ names: [String]) -> TextureWrapMode {
            switch text(names) ?? "periodic" {
            case "clamp", "clamp_to_edge", "useMetadata": .clamp
            case "mirror", "mirrored_repeat", "mirror_repeat": .mirror
            case "black", "constant", "clamp_to_border", "clamp_to_zero": .clampToBorder
            default: .repeat
            }
        }
        func filter(_ names: [String]) -> TextureFilterMode {
            ["closest", "nearest"].contains(text(names) ?? "linear") ? .nearest : .linear
        }
        let wraps = [wrap(["uaddressmode", "s_address", "u_wrap_mode", "wrapS"]), wrap(["vaddressmode", "t_address", "v_wrap_mode", "wrapT"]), wrap(["w_wrap_mode"])]
        let sampler = TextureSampler(wrapS: wraps[0], wrapT: wraps[1], minificationFilter: filter(["filtertype", "min_filter", "filter"]),
                                     magnificationFilter: filter(["filtertype", "mag_filter", "filter"]), mipFilter: filter(["filtertype", "mip_filter", "filter"]))
        /// Which of the material's images a port's file is; nil for none, or no room.
        func slot(_ port: String) -> Int? {
            let file = input(port, of: node, scope)
            let source: Image.Source
            if let parameter = file.parameter {
                source = .parameter(parameter)
            } else if let name = file.text, !name.isEmpty {
                source = .resource(name)
            } else {
                return nil
            }
            // Reading its size takes no sampler of its own.
            if isInfo, let known = state.program.images.firstIndex(where: { $0.source == source && $0.isWhole == isWhole }) { return known }
            let image = Image(source: source, sampler: isWhole || isRead || isInfo ? TextureSampler() : sampler, isWhole: isWhole)
            if let known = state.program.images.firstIndex(of: image) { return known }
            guard state.program.images.count < Self.maximumImages else {
                state.program.unsupported.append(definition.name)
                return nil
            }
            state.program.images.append(image)
            return state.program.images.count - 1
        }
        /// Files' display colours made light: what's a colour's by its node, unless its texture says.
        func light(_ raw: String, _ index: Int) -> String {
            let gamma = state.stage == .surface ? "u_gamma" : "2.2"
            let isColor = isUSD ? text(["sourceColorSpace"]) != "raw" && !["r", "g", "b", "a"].contains(output.name) : type == .cgColor3 || type == .cgColor4
            return "vec4(pow(\(raw).rgb, vec3(sg_light\(index) \(isColor ? "> 0.5 ? 1.0 : \(gamma)" : "< -0.5 ? \(gamma) : 1.0"))), \(raw).a)"
        }

        let key = scope.path + node.name
        if function == "triplanarprojection" {
            if let known = state.known[key]?["sg:texel"] { return part(output.name, of: known, as: output.type) }
            guard let x = slot("filex"), let y = slot("filey"), let z = slot("filez") else { return none() }
            let place = statement(read("position", .float3), .float3).code, normal = statement("abs(\(read("normal", .float3)))", .float3).code
            let sides = zip([x, y, z], ["yz", "xz", "xy"]).map { index, parts -> String in
                let at = "vec2(\(place).\(parts.prefix(1)), 1.0 - \(place).\(parts.suffix(1)))"
                let raw = statement(state.stage == .surface ? "texture(\(Self.samplers[index]), \(at))" : "textureLod(\(Self.samplers[index]), \(at), 0.0)", .float4)
                return light(raw.code, index)
            }
            let texel = statement("\(sides[0]) * \(normal).x + \(sides[1]) * \(normal).y + \(sides[2]) * \(normal).z", .float4)
            state.known[key, default: [:]]["sg:texel"] = texel
            return part(output.name, of: texel, as: output.type)
        }
        guard let index = slot("file") else { return none() }
        let name = Self.samplers[index], count = isWhole ? "sg_count\(index)" : "1"
        if isInfo {
            switch output.name {
            case "width": return statement("textureSize(\(name), 0).x", .int)
            case "height": return statement("textureSize(\(name), 0).y / \(count)", .int)
            default: return statement("sg_levels\(index)", .int)
            }
        }
        let texel: Expression
        if let known = state.known[key]?["sg:texel"] {
            texel = known
        } else {
            let modes = "ivec3(" + wraps.map { ["0", "1", "2", "3"][$0 == .repeat ? 0 : $0 == .clamp ? 1 : $0 == .mirror ? 2 : 3] }.joined(separator: ", ") + ")"
            let blends = sampler.magnificationFilter == .linear ? "true" : "false"
            let reading: String
            if isRead {
                // Outside, nothing.
                let at = statement("ivec3(\(read("x", .int)), \(read("y", .int)), \(isArray ? read("index", .int) : isVolume ? read("z", .int) : "0"))", .int3).code
                let level = isWhole ? "0" : read("lod", .int)
                let size = statement(isWhole ? "ivec3(textureSize(\(name), 0).x, textureSize(\(name), 0).y / \(count), \(count))" : "ivec3(textureSize(\(name), \(level)), 1)", .int3).code
                let row = isWhole ? "\(at).y + \(at).z * \(size).y" : "\(at).y"
                reading = "(all(greaterThanEqual(\(at), ivec3(0))) && all(lessThan(\(at), \(size)))) ? texelFetch(\(name), ivec2(\(at).x, \(row)), \(level)) : vec4(0.0)"
            } else if isCube {
                reading = "sg_cube(\(name), \(read("texcoord", .float3)), \(count), \(blends))"
            } else if isVolume {
                let at = statement(read("texcoord", .float3), .float3).code, shift = isGiven("offset") ? " + vec3(\(read("offset", .int3)))" : ""
                reading = "sg_volume(\(name), \(at)\(isPixel ? "" : " * vec3(textureSize(\(name), 0).x, textureSize(\(name), 0).y / \(count), \(count))")\(shift), \(count), \(modes), \(blends))"
            } else {
                var place = read(isUSD ? "st" : "texcoord", .float2)
                if function == "tiledimage" {
                    place = "((\(place)) * \(read("uvtiling", .float2)) - \(read("uvoffset", .float2))) * \(read("realworldtilesize", .float2)) / \(read("realworldimagesize", .float2))"
                }
                let uv = statement(place, .float2).code, size = "vec2(textureSize(\(name), 0))", up = "vec2(\(uv).x, 1.0 - \(uv).y)"
                // MaterialX's and USD's images have their first row, their top, where v is 1. RealityKit's own nodes read them as textures
                // are, whose first row's at 0, unless they're told not to flip them.
                var at = function == "image" || function == "tiledimage" || isUSD ? up : uv
                if has("no_flip_v"), isGiven("no_flip_v") { at = "(\(read("no_flip_v", .bool)) ? \(up) : \(uv))" }
                if isArray {
                    let shift = isGiven("offset") ? " + vec2(\(read("offset", .int2)))" : ""
                    let slice = "clamp(\(read("index", .int)), 0, \(count) - 1)"
                    reading = "sg_slice(\(name), \(at)\(isPixel ? "" : " * vec2(textureSize(\(name), 0).x, textureSize(\(name), 0).y / \(count))")\(shift), \(slice), \(count), \(modes), \(blends))"
                } else {
                    if isPixel || text(["coord"]) == "pixel" { at = "\(at) / \(size)" }
                    if isGiven("offset") { at = "\(at) + vec2(\(read("offset", .int2))) / \(size)" }
                    at = statement(at, .float2).code
                    let least = ["min_lod_clamp", "dynamic_min_lod_clamp", "lod_min"].filter(isGiven).map { read($0, .float) }
                    let most = ["max_lod_clamp", "lod_max"].filter(isGiven).map { read($0, .float) }
                    func limited(_ level: String) -> String {
                        most.reduce(least.reduce(level) { "max(\($0), \($1))" }) { "min(\($0), \($1))" }
                    }
                    let gradients = [("gradient_dPdx", "gradient_dPdy"), ("gradient2d_x", "gradient2d_y")].first { has($0.0) }
                    if let level = ["level", "lod"].first(where: has) {
                        reading = "textureLod(\(name), \(at), \(limited(read(level, .float))))"
                    } else if state.stage == .geometry {
                        // Without derivatives, as in a vertex's shader, the whole image is read.
                        reading = "textureLod(\(name), \(at), \(limited("0.0")))"
                    } else if least.isEmpty && most.isEmpty, let gradients {
                        reading = "textureGrad(\(name), \(at), \(read(gradients.0, .float2)), \(read(gradients.1, .float2)))"
                    } else if least.isEmpty && most.isEmpty {
                        reading = isGiven("bias") ? "texture(\(name), \(at), \(read("bias", .float)))" : "texture(\(name), \(at))"
                    } else {
                        let steps = gradients.map { (read($0.0, .float2), read($0.1, .float2)) } ?? ("dFdx(\(at))", "dFdy(\(at))")
                        let level = statement("sg_level(\(steps.0) * \(size), \(steps.1) * \(size))\(isGiven("bias") ? " + \(read("bias", .float))" : "")", .float)
                        reading = "textureLod(\(name), \(at), \(limited(level.code)))"
                    }
                }
            }
            let raw = statement(reading, .float4)
            var value = light(raw.code, index)
            if isUSD { value = "\(value) * \(read("scale", .float4)) + \(read("bias", .float4))" }
            texel = statement(value, .float4)
            state.known[key, default: [:]]["sg:texel"] = texel
        }
        return part(output.name, of: texel, as: output.type)
    }

    private func part(_ name: String, of value: Expression, as type: ShaderGraph.DataType) -> Expression {
        if let channel = ["r": "x", "g": "y", "b": "z", "a": "w"][name] { return statement("(\(value.code)).\(channel)", type) }
        return statement(converted(value, to: type), type)
    }
}

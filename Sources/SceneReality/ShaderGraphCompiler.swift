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
        for output in graph.outputs {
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
        func lit(color: String, emission: String, metallic: String, roughness: String, occlusion: String?, coat: String, coatRoughness: String) {
            lines.append("_surface.diffuse = vec4(\(color), sg_opacity);")
            lines.append("_surface.emission = vec4(\(emission), 1.0);")
            lines.append("_surface.metalness = \(read(metallic, .float));")
            lines.append("_surface.roughness = \(read(roughness, .float));")
            lines.append("_surface.ambientOcclusion = \(occlusion.map { read($0, .float) } ?? "1.0");")
            if !isPlain(coat, 0) {
                state.program.hasClearcoat = true
                lines.append("_surface.clearCoat = \(read(coat, .float));")
                lines.append("_surface.clearCoatRoughness = \(read(coatRoughness, .float));")
            }
        }
        switch definition.functionalName {
        case "realitykit_pbr_surfaceshader":
            opacity(read("opacity", .float), "opacity", threshold: "opacityThreshold")
            lit(color: read("baseColor", .float3) + unpremultiplied(isPlain("hasPremultipliedAlpha", 0)), emission: read("emissiveColor", .float3),
                metallic: "metallic", roughness: "roughness", occlusion: "ambientOcclusion", coat: "clearcoat", coatRoughness: "clearcoatRoughness")
            normal("normal")
        case "UsdPreviewSurface":
            opacity(read("opacity", .float), "opacity", threshold: "opacityThreshold")
            lit(color: read("diffuseColor", .float3), emission: read("emissiveColor", .float3), metallic: "metallic", roughness: "roughness",
                occlusion: "occlusion", coat: "clearcoat", coatRoughness: "clearcoatRoughness")
            normal("normal")
        case "standard_surface":
            opacity("dot(\(read("opacity", .float3)), vec3(1.0 / 3.0))", "opacity")
            lit(color: "\(read("base_color", .float3)) * \(read("base", .float))", emission: "\(read("emission_color", .float3)) * \(read("emission", .float))",
                metallic: "metalness", roughness: "specular_roughness", occlusion: nil, coat: "coat", coatRoughness: "coat_roughness")
            normal("normal", onlyMaps: true)
        case "open_pbr_surface":
            opacity(read("geometry_opacity", .float), "geometry_opacity")
            lit(color: "\(read("base_color", .float3)) * \(read("base_weight", .float))",
                emission: "\(read("emission_color", .float3)) * \(read("emission_luminance", .float)) / 1000.0",
                metallic: "base_metalness", roughness: "specular_roughness", occlusion: nil, coat: "coat_weight", coatRoughness: "coat_roughness")
            normal("geometry_normal", onlyMaps: true)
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
        set(uv0, "vec2", "_geometry.texcoords[0]") { "vec2(\($0).x, 1.0 - \($0).y)" }
        set(uv1, "vec2", "_geometry.texcoords[1]") { "vec2(\($0).x, 1.0 - \($0).y)" }
        guard !first.isEmpty else { return }
        state.program.geometry = source(declaring: "", body: state.body + first + second)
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
        for index in state.program.images.indices { lines.append("float sg_light\(index);") }
        lines += ["#pragma declarations", ShaderNodes.functions, functions, "#pragma body"]
        return (lines + body).joined(separator: "\n")
    }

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
        switch name {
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
            if code.hasPrefix("@") { return placed(String(code.dropFirst()), output.type) }
            if definition.functionalName == "constant" || definition.functionalName == "dot" {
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
            return placed(isSecond(node, scope) ? "uv1" : "uv0", .float2)
        case "geomcolor": return placed("color", .float4)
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
            guard isWorld(from) != isWorld(to) else { return input("in", of: node, scope) }
            let value = read("in", .float3)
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
        case "image", "tiledimage", "realitykit_image", "RealityKitTexture2D", "RealityKitTexture2DLOD", "UsdUVTexture":
            return image(node, definition, output, scope, entry.type)
        default:
            return unsupported()
        }
    }

    /// Names of texture coordinates files use.
    private static let mappings: [String: ShaderGraph.TextureCoordinate] = [
        "st": .uv0, "st0": .uv0, "UVMap": .uv0, "uv": .uv0, "uv0": .uv0, "Texture_uv": .uv0, "st1": .uv1, "uv1": .uv1,
    ]

    private func isSecond(_ node: ShaderGraph.Node, _ scope: Scope) -> Bool {
        input("index", of: node, scope).code == "1"
    }

    private func image(_ node: ShaderGraph.Node, _ definition: ShaderGraph.NodeDefinition, _ output: ShaderGraph.NodeDefinition.Output, _ scope: Scope,
                       _ type: ShaderGraph.DataType) -> Expression {
        let isUSD = definition.functionalName == "UsdUVTexture"
        let fallback = isUSD ? "fallback" : "default"
        func text(_ names: [String]) -> String? {
            names.first { name in definition.inputs.contains { $0.name == name } }.map { input($0, of: node, scope).text ?? "" }
        }
        func none() -> Expression {
            let value = Expression(code: converted(input(fallback, of: node, scope), to: type), type: type)
            return part(output.name, of: value, as: output.type)
        }
        let file = input("file", of: node, scope)
        let source: Image.Source
        if let parameter = file.parameter {
            source = .parameter(parameter)
        } else if let name = file.text, !name.isEmpty {
            source = .resource(name)
        } else {
            return none()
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
        let sampler = TextureSampler(wrapS: wrap(["uaddressmode", "s_address", "u_wrap_mode", "wrapS"]), wrapT: wrap(["vaddressmode", "t_address", "v_wrap_mode", "wrapT"]),
                                     minificationFilter: filter(["filtertype", "min_filter"]), magnificationFilter: filter(["filtertype", "mag_filter"]),
                                     mipFilter: filter(["filtertype", "mip_filter"]))
        let image = Image(source: source, sampler: sampler)
        let index: Int
        if let known = state.program.images.firstIndex(of: image) {
            index = known
        } else {
            guard state.program.images.count < Self.maximumImages else {
                state.program.unsupported.append(definition.name)
                return none()
            }
            index = state.program.images.count
            state.program.images.append(image)
        }
        var place = converted(input(isUSD ? "st" : "texcoord", of: node, scope), to: .float2)
        if definition.functionalName == "tiledimage" {
            func pair(_ name: String) -> String { converted(input(name, of: node, scope), to: .float2) }
            place = "((\(place)) * \(pair("uvtiling")) - \(pair("uvoffset"))) * \(pair("realworldtilesize")) / \(pair("realworldimagesize"))"
        }
        let key = scope.path + node.name
        let texel: Expression
        if let known = state.known[key]?["sg:texel"] {
            texel = known
        } else {
            // An image's first row is its top, where v is 1.
            let uv = statement(place, .float2)
            let flips = definition.inputs.contains { $0.name == "no_flip_v" } ? "(\(input("no_flip_v", of: node, scope).code) ? \(uv.code) : vec2(\(uv.code).x, 1.0 - \(uv.code).y))"
                : "vec2(\(uv.code).x, 1.0 - \(uv.code).y)"
            let level = ["level", "lod"].first { name in definition.inputs.contains { $0.name == name } }
            // Without derivatives, as in a vertex's shader, the whole image is read.
            let read = if let level { "textureLod(\(Self.samplers[index]), \(flips), \(converted(input(level, of: node, scope), to: .float)))" }
                else if state.stage == .geometry { "textureLod(\(Self.samplers[index]), \(flips), 0.0)" }
                else { "texture(\(Self.samplers[index]), \(flips))" }
            let raw = statement(read, .float4)
            let isColor = isUSD ? text(["sourceColorSpace"]) != "raw" && !["r", "g", "b", "a"].contains(output.name) : type == .cgColor3 || type == .cgColor4
            var value = isColor && state.stage == .surface ? "vec4(pow(\(raw.code).rgb, vec3(sg_light\(index) > 0.5 ? 1.0 : u_gamma)), \(raw.code).a)" : raw.code
            if isUSD { value = "\(value) * \(converted(input("scale", of: node, scope), to: .float4)) + \(converted(input("bias", of: node, scope), to: .float4))" }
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

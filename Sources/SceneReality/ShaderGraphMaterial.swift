import Foundation
import SceneCore
import SceneFormats
import SceneUSD
#if canImport(Metal)
import Metal
#endif

/// A material a network of nodes shades, as RealityKit's `ShaderGraphMaterial`: from a USD file's `Material`, as Reality
/// Composer Pro makes, from MaterialX, or made in code. The OpenGL backends draw it, but for OpenGL ES 2.0; a graph's
/// nodes that aren't drawn read as their inputs' defaults, and are named by `undrawnNodes`.
public struct ShaderGraphMaterial: DescribedMaterial, @unchecked Sendable {

    public typealias FaceCulling = MaterialParameterTypes.FaceCulling
    public typealias TriangleFillMode = MaterialParameterTypes.TriangleFillMode

    /// Why a parameter can't be set.
    public enum Error: LocalizedError, Hashable, Sendable {
        case parameterNameNotFound
        case incorrectTypeForParameterName
    }

    /// Why a file's material can't be read.
    public enum LoadError: LocalizedError, Hashable, Sendable {
        case invalidURL
        case invalidTypeFound
        case materialNameNotFound
        case resourceShareFailed
    }

    /// A graph made ready to draw.
    public struct Program: Hashable, Sendable {

        /// Whether they draw the same graph the same way.
        public static func == (lhs: Program, rhs: Program) -> Bool { lhs.descriptor == rhs.descriptor }

        public func hash(into hasher: inout Hasher) { hasher.combine(descriptor.shaderGraph.name) }

        public struct Descriptor: Equatable, @unchecked Sendable {

            /// Whether they're the same but for functions' constants, which can't be compared.
            public static func == (lhs: Self, rhs: Self) -> Bool {
                lhs.shaderGraph == rhs.shaderGraph && lhs.lightingModel == rhs.lightingModel && lhs.blendMode == rhs.blendMode
                    && lhs.isColorDitheringEnabled == rhs.isColorDitheringEnabled && lhs.inputValues == rhs.inputValues
            }

            public var shaderGraph: ShaderGraph
            public var lightingModel: LightingModel
            /// Kept, not drawn.
            public var isColorDitheringEnabled: Bool
            /// How it's blended; nil for as the graph's opacity needs.
            public var blendMode: MaterialParameterTypes.BlendMode?
            /// Its arguments' values, before any are set.
            public var inputValues: [String: MaterialParameters.Value]

            #if canImport(Metal)
            /// For functions compiled with constants. Kept.
            public var constantValues = MTLFunctionConstantValues()

            public init(shaderGraph: ShaderGraph, lightingModel: LightingModel, isColorDitheringEnabled: Bool = false,
                        blendMode: MaterialParameterTypes.BlendMode? = nil, inputValues: [String: MaterialParameters.Value] = [:],
                        constantValues: MTLFunctionConstantValues = .init()) {
                self.init(graph: shaderGraph, lightingModel: lightingModel, isColorDitheringEnabled: isColorDitheringEnabled,
                          blendMode: blendMode, inputValues: inputValues)
                self.constantValues = constantValues
            }

            /// Lit as the graph's surface shader says.
            public init(inferredFrom graph: ShaderGraph, inputValues: [String: MaterialParameters.Value] = [:],
                        constantValues: MTLFunctionConstantValues = .init()) throws {
                try self.init(graph: graph, lightingModel: Self.model(of: graph), inputValues: inputValues)
                self.constantValues = constantValues
            }
            #else
            public init(shaderGraph: ShaderGraph, lightingModel: LightingModel, isColorDitheringEnabled: Bool = false,
                        blendMode: MaterialParameterTypes.BlendMode? = nil, inputValues: [String: MaterialParameters.Value] = [:]) {
                self.init(graph: shaderGraph, lightingModel: lightingModel, isColorDitheringEnabled: isColorDitheringEnabled,
                          blendMode: blendMode, inputValues: inputValues)
            }

            /// Lit as the graph's surface shader says.
            public init(inferredFrom graph: ShaderGraph, inputValues: [String: MaterialParameters.Value] = [:]) throws {
                try self.init(graph: graph, lightingModel: Self.model(of: graph), inputValues: inputValues)
            }
            #endif

            init(graph: ShaderGraph, lightingModel: LightingModel, isColorDitheringEnabled: Bool = false,
                 blendMode: MaterialParameterTypes.BlendMode? = nil, inputValues: [String: MaterialParameters.Value] = [:]) {
                shaderGraph = graph
                self.lightingModel = lightingModel
                self.isColorDitheringEnabled = isColorDitheringEnabled
                self.blendMode = blendMode
                self.inputValues = inputValues
            }

            static func model(of graph: ShaderGraph) throws -> LightingModel {
                let program = ShaderGraphCompiler.compile(graph)
                guard program.surface != nil || program.isOccluder || program.isPortal else {
                    throw ShaderGraphError.unreadable("\(graph.name) has no surface that can be drawn")
                }
                return program.isUnlit ? .unlit() : .lit(isClearcoatEnabled: program.hasClearcoat)
            }
        }

        public let descriptor: Descriptor
        let compiled: ShaderGraphCompiler.Program

        /// Throws for a graph without a surface, or with nodes that can't be drawn.
        public init(descriptor: Descriptor) async throws {
            self.init(drawing: descriptor)
            guard compiled.unsupported.isEmpty else { throw ShaderGraphError.unsupported(compiled.unsupported) }
            _ = try Descriptor.model(of: descriptor.shaderGraph)
        }

        init(drawing descriptor: Descriptor) {
            self.descriptor = descriptor
            compiled = ShaderGraphCompiler.compile(descriptor.shaderGraph)
        }
    }

    public var program: Program {
        didSet { parameters = ShaderGraphParameters(program.descriptor.shaderGraph, program.descriptor.inputValues) }
    }

    public var name: String?
    public var faceCulling: FaceCulling = .back
    public var triangleFillMode: TriangleFillMode = .fill
    public var readsDepth = true
    public var writesDepth = true

    private var parameters: ShaderGraphParameters

    public init(program: Program) {
        self.program = program
        parameters = ShaderGraphParameters(program.descriptor.shaderGraph, program.descriptor.inputValues)
        name = program.descriptor.shaderGraph.name
    }

    /// The graph's nodes that can't be drawn, by their definitions' names.
    public var undrawnNodes: [String] { program.compiled.unsupported }

    // MARK: Parameters

    /// The graph's arguments' names.
    public var parameterNames: [String] { parameters.names }

    public static func parameterHandle(name: String) -> MaterialParameters.Handle {
        MaterialParameters.Handle(name: name)
    }

    public func getParameter(name: String) -> MaterialParameters.Value? { parameters[name] }

    public func getParameter(handle: MaterialParameters.Handle) -> MaterialParameters.Value? { parameters[handle.name] }

    public mutating func setParameter(name: String, value newValue: MaterialParameters.Value) throws {
        try parameters.set(name, newValue)
    }

    public mutating func setParameter(handle: MaterialParameters.Handle, value newValue: MaterialParameters.Value) throws {
        try parameters.set(handle.name, newValue)
    }

    // MARK: Drawing

    var descriptor: MaterialDescriptor {
        let compiled = program.compiled
        var pbr = PhysicallyBasedMaterial()
        if compiled.isTranslucent { pbr.blending = .transparent(opacity: 1.0) }
        var descriptor = pbr.descriptor
        MaterialDrawing(faceCulling: faceCulling, triangleFillMode: triangleFillMode, readsDepth: readsDepth, writesDepth: writesDepth,
                        blendMode: program.descriptor.blendMode).apply(to: &descriptor)
        if case .unlit = program.descriptor.lightingModel { descriptor.lightingModel = .unlit }
        if compiled.isOccluder { descriptor.writesToColorBuffer = false }
        parameters.draw(compiled, into: &descriptor)
        descriptor.isToneMapped = compiled.isToneMapped
        if case .unlit(let model) = program.descriptor.lightingModel, !model.isTonemappingEnabled { descriptor.isToneMapped = false }
        return descriptor
    }
}

/// A shader graph's arguments' values.
struct ShaderGraphParameters {

    private let graph: ShaderGraph
    private var values: [String: MaterialParameters.Value]

    init(_ graph: ShaderGraph, _ values: [String: MaterialParameters.Value]) {
        self.graph = graph
        self.values = values
        for input in graph.inputs where values[input.name] == nil {
            self.values[input.name] = input.defaultValue.flatMap(Self.value)
        }
    }

    var names: [String] { graph.inputs.map(\.name).sorted() }

    subscript(_ name: String) -> MaterialParameters.Value? { values[name] }

    static func value(_ value: ShaderGraph.Value) -> MaterialParameters.Value? {
        switch value {
        case .bool(let v): .bool(v)
        case .uchar(let v): .int(Int32(v))
        case .int(let v): .int(v)
        case .uint(let v): .int(Int32(truncatingIfNeeded: v))
        case .half(let v): .float(Float(v))
        case .float(let v): .float(v)
        case .float2(let v): .simd2Float(v)
        case .float3(let v): .simd3Float(v)
        case .float4(let v): .simd4Float(v)
        case .cgColor3(let v), .cgColor4(let v): .color(v)
        case .float2x2(let v), .half2x2(let v): .float2x2(v)
        case .float3x3(let v), .half3x3(let v): .float3x3(v)
        case .float4x4(let v), .half4x4(let v): .float4x4(v)
        case .half2, .half3, .half4:
            value.numbers.map { n in
                n.count == 2 ? .simd2Float(SIMD2(n[0], n[1])) : n.count == 3 ? .simd3Float(SIMD3(n[0], n[1], n[2])) : .simd4Float(SIMD4(n[0], n[1], n[2], n[3]))
            }
        case .string, .int2, .int3, .int4: nil
        }
    }

    mutating func set(_ name: String, _ value: MaterialParameters.Value) throws {
        guard let input = graph.inputs.first(where: { $0.name == name }) else { throw ShaderGraphMaterial.Error.parameterNameNotFound }
        let fits = switch (input.type, value) {
        case (.texture, .textureResource), (.texture, .texture), (.float, .float), (.half, .float), (.bool, .bool): true
        case (.int, .int), (.uint, .int), (.uchar, .int), (.float2, .simd2Float), (.half2, .simd2Float): true
        case (.float3, .simd3Float), (.half3, .simd3Float), (.float4, .simd4Float), (.half4, .simd4Float): true
        case (.cgColor3, .color), (.cgColor4, .color), (.float2x2, .float2x2), (.half2x2, .float2x2): true
        case (.float3x3, .float3x3), (.half3x3, .float3x3), (.float4x4, .float4x4), (.half4x4, .float4x4): true
        default: false
        }
        guard fits else { throw ShaderGraphMaterial.Error.incorrectTypeForParameterName }
        values[name] = value
    }

    /// Puts a compiled graph's GLSL, the arguments it reads and its images into a material.
    func draw(_ program: ShaderGraphCompiler.Program, into descriptor: inout MaterialDescriptor) {
        descriptor.shaderModifiers = [:]
        descriptor.shaderModifiers[.surface] = program.surface
        descriptor.shaderModifiers[.geometry] = program.geometry
        guard !descriptor.shaderModifiers.isEmpty else { return }
        for parameter in program.parameters {
            descriptor.shaderUniforms[parameter.uniform] = values[parameter.name].flatMap { Self.uniform($0, parameter.type) } ?? Self.zero(parameter.type)
        }
        if program.readsColors { descriptor.shaderUniforms["sg_colored"] = .int(1) }
        if program.readsInstance { descriptor.shaderUniforms["sg_instance"] = .int(0) }
        // As `ShaderGraphCompiler.samplers` has them.
        let slots: [WritableKeyPath<MaterialDescriptor, MaterialProperty>] = [\.diffuse, \.metalness, \.ambientOcclusion, \.emission, \.custom, \.normal]
        for (index, image) in program.images.enumerated() where index < slots.count {
            var texture: MaterialParameters.Texture?
            switch image.source {
            case .resource(let name): texture = graph.resources[name].map { .init($0) }
            case .parameter(let name):
                switch values[name] {
                case .textureResource(let resource): texture = .init(resource)
                case .texture(let given): texture = given
                default: break
                }
            }
            // With none, black and clear: an image's default in MaterialX.
            let resource = texture?.resource, picture = (image.isWhole ? resource?.stacked : texture?.image) ?? Self.blank
            descriptor[keyPath: slots[index]] = MaterialProperty(.texture(.image(picture)), sampler: image.sampler)
            // Floats are light already, and bytes display colours to nodes that read colours, unless the texture says what it holds.
            let isLight: Float = switch resource?.semantic {
            case _ where picture.format == .rgba32Float: 1
            case .raw, .scalar, .normal: 1
            case .color, .hdrColor: -1
            case nil: 0
            }
            descriptor.shaderUniforms["sg_light\(index)"] = .float(isLight)
            descriptor.shaderUniforms["sg_levels\(index)"] = .int(Int32(resource?.mipmapLevelCount ?? 1))
            if image.isWhole { descriptor.shaderUniforms["sg_count\(index)"] = .int(Int32(resource?.images.count ?? 1)) }
        }
    }

    private static let blank = ImageBuffer(width: 1, height: 1, format: .rgba8, pixels: [0, 0, 0, 0])

    private static func zero(_ type: ShaderGraph.DataType) -> ShaderUniformValue {
        switch type.glsl {
        case "bool", "int": .int(0)
        case "vec2": .vector2(.zero)
        case "vec3": .vector3(.zero)
        case "vec4": .vector4(.zero)
        case "mat2", "mat3", "mat4": .matrix4(.identity)
        default: .float(0)
        }
    }

    private static func uniform(_ value: MaterialParameters.Value, _ type: ShaderGraph.DataType) -> ShaderUniformValue? {
        switch value {
        case .textureResource, .texture: return nil
        case .float(let v): return .float(v)
        case .simd2Float(let v): return .vector2(v)
        case .simd3Float(let v): return .vector3(v)
        case .simd4Float(let v): return .vector4(v)
        case .color(let v):
            let linear = v.linearComponents
            return type == .cgColor3 ? .vector3(linear.xyz) : .vector4(linear)
        case .float2x2(let m):
            return .matrix4(Matrix4x4(SIMD4(m.columns[0].x, m.columns[0].y, 0, 0), SIMD4(m.columns[1].x, m.columns[1].y, 0, 0), SIMD4(0, 0, 1, 0), SIMD4(0, 0, 0, 1)))
        case .float3x3(let m):
            return .matrix4(Matrix4x4(SIMD4(m.columns[0], 0), SIMD4(m.columns[1], 0), SIMD4(m.columns[2], 0), SIMD4(0, 0, 0, 1)))
        case .float4x4(let m): return .matrix4(m)
        case .bool(let v): return .int(v ? 1 : 0)
        case .int(let v): return .int(v)
        }
    }
}

// MARK: - Reading files

public extension ShaderGraphMaterial {

    /// A USD file's material, by the path of its prim, such as `/Root/Glass`.
    init(named name: String, from url: URL) async throws {
        guard let bytes = try? [UInt8](Data(contentsOf: url)) else { throw LoadError.invalidURL }
        try self.init(named: name, reading: bytes, of: url.lastPathComponent, beside: url.deletingLastPathComponent())
    }

    /// A material of a USD file that's been read. The files it names are only found inside it, as a USDZ holds them.
    init(named name: String, from data: Data) async throws {
        try self.init(named: name, reading: [UInt8](data), of: "data", beside: nil)
    }

    private init(named name: String, reading bytes: [UInt8], of file: String, beside base: URL?) throws {
        let stage: USDStage, read: (String) -> [UInt8]?
        do {
            if bytes.starts(with: [0x50, 0x4B]) {
                let archive = try USDZArchive(bytes)
                stage = try USDStage(archive: archive)
                read = { archive[$0].map { Array($0.data) } }
            } else {
                let load = { (path: String) -> [UInt8]? in
                    guard let base else { return nil }
                    let file = URL(fileURLWithPath: path, relativeTo: base)
                    return (try? Data(contentsOf: file)).map { [UInt8]($0) }
                }
                stage = try USDStage(bytes: bytes) { path throws(SceneFormatError) in
                    guard let data = load(path) else { throw .malformed("Cannot read \(path)", offset: nil) }
                    return data
                }
                read = load
            }
        } catch {
            throw RealityKitError.unreadable("\(file): \(error)")
        }
        guard let prim = stage.prim(at: name), prim.typeName == "Material" else { throw LoadError.invalidTypeFound }
        let graph = try USDShaderGraphReader(stage: stage, read: read).graph(of: prim)
        self.init(program: Program(drawing: .init(graph: graph, lightingModel: (try? Program.Descriptor.model(of: graph)) ?? .lit())))
    }

    /// A material of a USD file in a bundle, the app's own unless one's given.
    init(named name: String, from file: String, in bundle: Bundle? = nil) async throws {
        guard let url = try? Entity.url(named: file, in: bundle) else { throw LoadError.invalidURL }
        try await self.init(named: name, from: url)
    }

    /// A MaterialX document's material, by its name.
    init(materialXLabel: String, data: Data) async throws {
        let graph = try MaterialXReader(data).graph(named: materialXLabel)
        self.init(program: Program(drawing: .init(graph: graph, lightingModel: (try? Program.Descriptor.model(of: graph)) ?? .lit())))
    }
}

/// Makes nodes and constants of a file's.
private struct GraphBuilder {

    typealias Definition = ShaderGraph.NodeDefinition

    var nodes: [String: ShaderGraph.Node] = [:]
    var edges: [ShaderGraph.Edge] = []

    mutating func name(_ wanted: String) -> String {
        var name = wanted, count = 1
        while nodes[name] != nil || name == "Arguments" || name == "Result" {
            count += 1
            name = "\(wanted)\(count)"
        }
        return name
    }

    mutating func constant(_ value: ShaderGraph.Value, _ wanted: String, into node: String, _ port: String) {
        let name = name(wanted)
        nodes[name] = .init(name: name, data: .constant(value))
        edges.append(.init(outputNode: name, outputPort: "out", inputNode: node, inputPort: port))
    }

    /// A graph of them. Edges that don't fit are left out: what they'd lead to reads its default.
    func graph(named name: String, inputs: [Definition.Input], outputs: [Definition.Output], resources: [String: TextureResource]) throws -> ShaderGraph {
        let graph = try ShaderGraph(named: name, inputs: inputs, outputs: outputs)
        try graph.replace(nodes: nodes, edges: [])
        for edge in edges { try? graph.addEdge(edge) }
        graph.resources = resources
        return graph
    }
}

/// Reads the network below a USD `Material`.
private final class USDShaderGraphReader {

    let stage: USDStage
    let read: (String) -> [UInt8]?
    private var builder = GraphBuilder()
    private var names: [String: String] = [:]
    private var resources: [String: TextureResource] = [:]
    private var material = ""
    /// Names an argument for each texture, by the input it's for and its file, instead of reading it.
    private let textureName: ((String, String) -> String)?
    private var textures: [ShaderGraph.NodeDefinition.Input] = []

    init(stage: USDStage, textureName: ((String, String) -> String)? = nil, read: @escaping (String) -> [UInt8]?) {
        self.stage = stage
        self.read = read
        self.textureName = textureName
    }

    static func type(_ name: String?) -> ShaderGraph.DataType? {
        switch name {
        case "bool": .bool
        case "int", "uchar", "uint", "int64": .int
        case "half": .half
        case "float", "double": .float
        case "string", "token": .string
        case "asset": .texture
        case "float2", "double2", "texCoord2f", "texCoord2d": .float2
        case "float3", "double3", "vector3f", "normal3f", "point3f", "vector3d", "normal3d", "point3d": .float3
        case "float4", "double4", "quatf": .float4
        case "half2", "texCoord2h": .half2
        case "half3", "vector3h", "normal3h", "point3h": .half3
        case "half4": .half4
        case "int2": .int2
        case "int3": .int3
        case "int4": .int4
        case "color3f", "color3h", "color3d": .cgColor3
        case "color4f", "color4h", "color4d": .cgColor4
        case "matrix2d": .float2x2
        case "matrix3d": .float3x3
        case "matrix4d": .float4x4
        default: nil
        }
    }

    private static func numbers(_ value: USDValue) -> [Float] {
        switch value {
        case .boolean(let v): [v ? 1 : 0]
        case .number(let text): [Float(text) ?? 0]
        case .tuple(let parts), .array(let parts): parts.flatMap(numbers)
        default: []
        }
    }

    /// A value as an input's type takes it.
    private func value(_ value: USDValue, _ type: ShaderGraph.DataType) -> ShaderGraph.Value? {
        switch value {
        case .string(let text): return .string(text)
        case .asset(let path):
            if resources[path] == nil, let bytes = read(path), let image = try? TextureImageLoader.decodeImage(bytes) {
                resources[path] = TextureResource(image: image, semantic: nil)
            }
            return .string(path)
        default: return .init(type, Self.numbers(value))
        }
    }

    private enum Source {
        case node(String, String)
        case argument(String)
        case value(USDValue)
    }

    /// What a property's connected to, or holds, through the graphs between.
    private func source(_ prim: USDPrim, _ property: String, depth: Int = 0) -> Source? {
        guard depth < 64 else { return nil }
        if textureName == nil, prim.path == material, property.hasPrefix("inputs:") { return .argument(String(property.dropFirst(7))) }
        if let connected = prim[property: property + ".connect"]?.value {
            let path: String
            switch connected {
            case .path(let target): path = target
            case .array(let targets):
                guard case .path(let target)? = targets.first else { return nil }
                path = target
            default: return nil
            }
            guard let dot = path.lastIndex(of: "."), let target = stage.prim(at: String(path[..<dot])) else { return nil }
            let name = String(path[path.index(after: dot)...])
            if target.typeName == "Shader" {
                return name.hasPrefix("outputs:") ? .node(node(target), String(name.dropFirst(8))) : source(target, name, depth: depth + 1)
            }
            return source(target, name, depth: depth + 1)
        }
        return prim[property: property]?.value.map(Source.value)
    }

    /// The node of a shader, made the first time.
    private func node(_ prim: USDPrim) -> String {
        if let known = names[prim.path] { return known }
        var id = ""
        if case .string(let text)? = prim[property: "info:id"]?.value { id = text }
        if textureName != nil, id.hasPrefix("UsdPrimvarReader_"), let reader = primvarReader(prim, String(id.dropFirst(17))) { return reader }
        let definition = ShaderGraph.NodeLibrary.shared.definition(named: id) ?? ShaderGraph.NodeLibrary.shared.definition(named: "ND_" + id)
            ?? (id == "UsdPreviewSurface" ? ShaderGraph.NodeLibrary.shared.definition(named: "ND_UsdPreviewSurface_surfaceshader") : nil)
            ?? ShaderGraph.NodeDefinition(name: id, functionalName: id, group: nil, availability: [:],
                                          inputs: prim.properties.compactMap { property in port(property, "inputs:").map { .init(name: $0, type: $1) } },
                                          outputs: prim.properties.compactMap { property in port(property, "outputs:").map { .init(name: $0, type: $1) } })
        let name = builder.name(prim.name)
        names[prim.path] = name
        builder.nodes[name] = .init(name: name, data: .definition(definition))
        for input in definition.inputs {
            // What leads to the surface is made for the input it leads to.
            let before = leading
            if definition.outputs.first?.type == .surfaceShader { leading = input.name }
            defer { leading = before }
            inputName[name] = before
            connect(source(prim, "inputs:" + input.name), input.type, prim.path + ".inputs:" + input.name, to: name, input.name)
        }
        return name
    }

    /// A mesh's value by its name, as RealityKit's graphs read one, where its texture coordinates are `UV0` and on.
    private func primvarReader(_ prim: USDPrim, _ type: String) -> String? {
        let suffixes = ["float2": "vector2", "float3": "vector3", "normal": "vector3", "point": "vector3", "vector": "vector3", "float4": "vector4",
                        "int": "integer", "matrix": "matrix44"]
        guard let definition = ShaderGraph.NodeLibrary.shared.definition(named: "ND_geompropvalue_" + (suffixes[type] ?? type)) else { return nil }
        let name = builder.name(prim.name)
        names[prim.path] = name
        builder.nodes[name] = .init(name: name, data: .definition(definition))
        if case .value(.string(let wanted))? = source(prim, "inputs:varname") {
            let set = wanted == "st" ? "0" : wanted.hasPrefix("st") ? String(wanted.dropFirst(2)) : ""
            builder.constant(.string(Int(set).map { "UV\($0)" } ?? wanted), prim.path + ".inputs:varname", into: name, "geomprop")
        }
        if let port = definition.inputs.first(where: { $0.name == "default" }) {
            connect(source(prim, "inputs:fallback"), port.type, prim.path + ".inputs:fallback", to: name, "default")
        }
        return name
    }

    /// The surface's input that's being followed.
    private var leading: String?

    private func port(_ property: USDProperty, _ prefix: String) -> (String, ShaderGraph.DataType)? {
        guard property.name.hasPrefix(prefix) else { return nil }
        var name = property.name.dropFirst(prefix.count)
        if name.hasSuffix(".connect") { name = name.dropLast(8) }
        return (String(name), Self.type(property.typeName) ?? .surfaceShader)
    }

    private func connect(_ source: Source?, _ type: ShaderGraph.DataType, _ path: String, to node: String, _ port: String) {
        switch source {
        case nil: break
        case .node(let from, var output) where textureName != nil:
            let outputs = builder.nodes[from]?.outputs ?? []
            if outputs.count == 1 { output = outputs[0].name }
            var from = from
            if type == .float3, outputs.first(where: { $0.name == output })?.type == .cgColor3,
               let convert = ShaderGraph.NodeLibrary.shared.definition(named: "ND_convert_color3_vector3") {
                let name = builder.name("convert")
                builder.nodes[name] = .init(name: name, data: .definition(convert))
                builder.edges.append(.init(outputNode: from, outputPort: output, inputNode: name, inputPort: "in"))
                (from, output) = (name, "out")
            }
            builder.edges.append(.init(outputNode: from, outputPort: output, inputNode: node, inputPort: port))
        case .value(.string(let wrap)) where textureName != nil && (port == "wrapS" || port == "wrapT"):
            // MaterialX's names for them.
            let known = ["repeat": "periodic", "black": "constant", "clamp": "clamp", "mirror": "mirror"]
            if let mode = known[wrap] { builder.constant(.string(mode), path, into: node, port) }
        case .node(let from, let output): builder.edges.append(.init(outputNode: from, outputPort: output, inputNode: node, inputPort: port))
        case .argument(let name): builder.edges.append(.init(outputNode: "Arguments", outputPort: name, inputNode: node, inputPort: port))
        case .value(.asset(let file)) where textureName != nil:
            guard !file.isEmpty, let name = textureName?(inputName[node] ?? port, file) else { break }
            if !textures.contains(where: { $0.name == name }) { textures.append(.init(name: name, type: .texture)) }
            builder.edges.append(.init(outputNode: "Arguments", outputPort: name, inputNode: node, inputPort: port))
        case .value(let held):
            if let value = value(held, type) { builder.constant(value, path, into: node, port) }
        }
    }

    /// The first input of a surface each node leads to.
    private var inputName: [String: String] = [:]

    /// A material as `USDPlayer` gives it: with a surface and a vertex output, and textures its only arguments.
    func playerGraph(of prim: USDPrim) throws -> ShaderGraph {
        material = prim.path
        for (output, type) in [("surface", ShaderGraph.DataType.surfaceShader), ("vertex", .geometryModifier)] {
            let found = output == "surface" ? source(prim, "outputs:mtlx:surface") ?? source(prim, "outputs:surface") : source(prim, "outputs:realitykit:vertex")
            connect(found, type, output, to: "Result", output)
        }
        let graph = try builder.graph(named: prim.name, inputs: textures,
                                      outputs: [.init(name: "surface", type: .surfaceShader), .init(name: "vertex", type: .geometryModifier)], resources: [:])
        graph.primvarMappings = ["UV0": .uv0, "UV1": .uv1]
        return graph
    }

    func graph(of prim: USDPrim) throws -> ShaderGraph {
        material = prim.path
        var inputs: [ShaderGraph.NodeDefinition.Input] = []
        for property in prim.properties {
            guard let (name, type) = port(property, "inputs:"), type != .surfaceShader, !inputs.contains(where: { $0.name == name }) else { continue }
            inputs.append(.init(name: name, type: type, defaultValue: property.value.flatMap { value($0, type) }))
        }
        // MaterialX's surface where there is one, else the preview.
        let outputs: [(String, ShaderGraph.DataType)] = [("realitykit:vertex", .geometryModifier), ("mtlx:surface", .surfaceShader)]
        for (name, type) in outputs {
            var found = source(prim, "outputs:" + name)
            if found == nil, type == .surfaceShader { found = source(prim, "outputs:surface") }
            connect(found, type, name, to: "Result", name)
        }
        let graph = try builder.graph(named: prim.name, inputs: inputs, outputs: outputs.map { .init(name: $0.0, type: $0.1) }, resources: resources)
        graph.primvarMappings = [:]
        return graph
    }
}

/// Reads a MaterialX document's materials.
private final class MaterialXReader {

    private let root: AssetXML
    private var builder = GraphBuilder()
    private var names: [ObjectIdentifier: String] = [:]

    init(_ data: Data) throws {
        do { root = try AssetXML.parse([UInt8](data)) } catch { throw RealityKitError.unreadable("MaterialX: \(error)") }
        guard root.name == "materialx" else { throw RealityKitError.unreadable("Not a MaterialX document") }
    }

    static func type(_ name: String?) -> ShaderGraph.DataType? {
        switch name {
        case "boolean": .bool
        case "integer": .int
        case "filename": .texture
        case "string": .string
        case "surfaceshader", "material": .surfaceShader
        default: ShaderGraph.DataType.allCases.first { ShaderNodes.suffix($0) == name }
        }
    }

    func graph(named label: String) throws -> ShaderGraph {
        let materials = root.children.filter { $0.name == "surfacematerial" }
        guard let material = materials.first(where: { $0.attributes["name"] == label }) ?? (materials.count == 1 ? materials.first : nil) else {
            throw ShaderGraphMaterial.LoadError.materialNameNotFound
        }
        guard let input = material.children.first(where: { $0.attributes["name"] == "surfaceshader" }) else {
            throw ShaderGraphMaterial.LoadError.invalidTypeFound
        }
        connect(input, .surfaceShader, in: root, to: "Result", "mtlx:surface")
        return try builder.graph(named: label, inputs: [], outputs: [.init(name: "mtlx:surface", type: .surfaceShader)], resources: [:])
    }

    /// Joins an input to what it names, or to a constant of its value.
    private func connect(_ input: AssetXML, _ type: ShaderGraph.DataType, in scope: AssetXML, to node: String, _ port: String, depth: Int = 0) {
        guard depth < 64 else { return }
        let given = input.attributes
        if let name = given["nodename"], let from = scope.children.first(where: { $0.attributes["name"] == name }) {
            let made = self.node(from, in: scope)
            let output = given["output"] ?? builder.nodes[made]?.outputs.first?.name
            builder.edges.append(.init(outputNode: made, outputPort: output, inputNode: node, inputPort: port))
        } else if let name = given["nodegraph"], let inner = root.children.first(where: { $0.name == "nodegraph" && $0.attributes["name"] == name }),
                  let output = inner.children.first(where: { $0.name == "output" && (given["output"] == nil || $0.attributes["name"] == given["output"]) }) {
            connect(output, type, in: inner, to: node, port, depth: depth + 1)
        } else if let name = given["interfacename"], let outer = scope.children.first(where: { $0.name == "input" && $0.attributes["name"] == name }) {
            connect(outer, type, in: root, to: node, port, depth: depth + 1)
        } else if let text = given["value"] {
            let value: ShaderGraph.Value?
            switch type {
            case .string, .texture: value = .string(text)
            case .bool: value = .bool(text == "true")
            default: value = .init(type, text.split(whereSeparator: { ", ".contains($0) }).compactMap { Float($0) })
            }
            if let value { builder.constant(value, "\(node).inputs:\(port)", into: node, port) }
        }
    }

    private func node(_ element: AssetXML, in scope: AssetXML) -> String {
        if let known = names[ObjectIdentifier(element)] { return known }
        let given = element.children.filter { $0.name == "input" }, library = ShaderGraph.NodeLibrary.shared, type = Self.type(element.attributes["type"])
        // By its definition's name, or by what it does and the types of what it's given.
        func fits(_ definition: ShaderGraph.NodeDefinition) -> Bool {
            guard definition.functionalName == element.name || definition.functionalName == "realitykit_" + element.name else { return false }
            let isAny = type == nil || type == .surfaceShader || definition.outputs.count > 1
            guard isAny || definition.outputs.first?.type == type else { return false }
            return given.allSatisfy { input in
                let wanted = Self.type(input.attributes["type"])
                return definition.inputs.contains { $0.name == input.attributes["name"] && $0.type == wanted }
            }
        }
        func unknown() -> ShaderGraph.NodeDefinition {
            .init(name: element.name, functionalName: element.name, group: nil, availability: [:],
                  inputs: given.map { .init(name: $0.attributes["name"] ?? "", type: Self.type($0.attributes["type"]) ?? .float) },
                  outputs: [.init(name: "out", type: type ?? .float)])
        }
        let named = element.attributes["nodedef"].flatMap { library.definition(named: $0) }
        let definition = named ?? library.definitions.first(where: fits) ?? unknown()
        let name = builder.name(element.attributes["name"] ?? element.name)
        names[ObjectIdentifier(element)] = name
        builder.nodes[name] = .init(name: name, data: .definition(definition))
        for input in given {
            guard let port = definition.inputs.first(where: { $0.name == input.attributes["name"] }) else { continue }
            connect(input, port.type, in: scope, to: name, port.name)
        }
        return name
    }
}

extension ShaderGraph {

    /// The graph of a composed stage's material as `USDPlayer` gives it. `textureName` names the argument for each texture,
    /// by the surface's input it's for and its file.
    @_spi(SceneRealityEngine) public static func player(of path: String, in stage: USDStage, textureName: @escaping (String, String) -> String) throws -> ShaderGraph {
        guard let prim = stage.prim(at: path) else { throw ShaderGraphError.unreadable("No material \(path)") }
        return try USDShaderGraphReader(stage: stage, textureName: textureName, read: { _ in nil }).playerGraph(of: prim)
    }

    /// The graph of meshes without a material, grey or in their own colours, node for node as RealityKit's.
    @_spi(SceneRealityEngine) public static func playerDefault(usesVertexColors: Bool) throws -> ShaderGraph {
        var builder = GraphBuilder()
        func add(_ name: String, _ definition: String) throws {
            guard let found = NodeLibrary.shared.definition(named: definition) else { throw ShaderGraphError.nodeNotFound([definition]) }
            builder.nodes[name] = Node(name: name, data: .definition(found))
        }
        func join(_ from: String, _ to: String, _ port: String) {
            builder.edges.append(Edge(outputNode: from, outputPort: "out", inputNode: to, inputPort: port))
        }
        try add("node_0", "ND_UsdPreviewSurface_surfaceshader")
        builder.constant(.int(0), "useSpecularWorkflow_1", into: "node_0", "useSpecularWorkflow")
        if let black = Value(.cgColor3, [0, 0, 0]) { builder.constant(black, "specularColor_2", into: "node_0", "specularColor") }
        if usesVertexColors {
            try add("node_3", "ND_geomcolor_color4")
            try add("node_4", "ND_convert_color4_color3")
            try add("node_5", "ND_extract_color4")
            join("node_3", "node_4", "in")
            join("node_3", "node_5", "in")
            builder.constant(.int(3), "index_6", into: "node_5", "index")
            join("node_4", "node_0", "diffuseColor")
            join("node_5", "node_0", "opacity")
        } else if let grey = Value(.cgColor3, [0.5, 0.5, 0.5]) {
            builder.constant(grey, "diffuseColor_3", into: "node_0", "diffuseColor")
        }
        join("node_0", "Result", "surface")
        return try builder.graph(named: "defaultSurface", inputs: [],
                                 outputs: [.init(name: "surface", type: .surfaceShader), .init(name: "vertex", type: .geometryModifier)], resources: [:])
    }
}

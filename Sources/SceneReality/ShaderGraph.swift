import Foundation
import SceneCore
#if canImport(CoreGraphics)
import CoreGraphics
#endif

#if (os(macOS) || targetEnvironment(macCatalyst)) && arch(x86_64)
/// Half precision, where Swift has no `Float16`: a whole `Float`.
public typealias RealityHalf = Float
#else
/// Half precision.
public typealias RealityHalf = Float16
#endif

/// A network of nodes that shade a surface, as RealityKit's `ShaderGraph`: values flow along its edges from its
/// arguments, through nodes of a `NodeLibrary`'s definitions, to its results.
public final class ShaderGraph: Equatable, @unchecked Sendable {

    public typealias NodeKey = String
    public typealias NodeType = Node
    public typealias NodeError = any Swift.Error
    public typealias EdgeType = Edge
    public typealias EdgeError = any Swift.Error

    // MARK: Values

    public enum Value: Hashable, @unchecked Sendable {
        case bool(Bool)
        case uchar(UInt8)
        case int(Int32)
        case uint(UInt32)
        case half(RealityHalf)
        case float(Float)
        case string(String)
        case float2(SIMD2<Float>)
        case float3(SIMD3<Float>)
        case float4(SIMD4<Float>)
        case half2(SIMD2<RealityHalf>)
        case half3(SIMD3<RealityHalf>)
        case half4(SIMD4<RealityHalf>)
        case int2(SIMD2<Int32>)
        case int3(SIMD3<Int32>)
        case int4(SIMD4<Int32>)
        case float2x2(MaterialParameters.Matrix2x2)
        case float3x3(MaterialParameters.Matrix3x3)
        case float4x4(Matrix4x4)
        case half2x2(MaterialParameters.Matrix2x2)
        case half3x3(MaterialParameters.Matrix3x3)
        case half4x4(Matrix4x4)
        /// Linear colours.
        case cgColor3(RealityCGColor)
        case cgColor4(RealityCGColor)

        public func hash(into hasher: inout Hasher) {
            hasher.combine(dataType)
            switch self {
            case .bool(let value): hasher.combine(value)
            case .uchar(let value): hasher.combine(value)
            case .int(let value): hasher.combine(value)
            case .uint(let value): hasher.combine(value)
            case .half(let value): hasher.combine(value)
            case .float(let value): hasher.combine(value)
            case .string(let value): hasher.combine(value)
            case .float2(let value): hasher.combine(value)
            case .float3(let value): hasher.combine(value)
            case .float4(let value): hasher.combine(value)
            case .half2(let value): hasher.combine(value)
            case .half3(let value): hasher.combine(value)
            case .half4(let value): hasher.combine(value)
            case .int2(let value): hasher.combine(value)
            case .int3(let value): hasher.combine(value)
            case .int4(let value): hasher.combine(value)
            case .float4x4(let value), .half4x4(let value): hasher.combine(value)
            case .cgColor3(let value), .cgColor4(let value): hasher.combine(value)
            // The smaller matrices aren't hashable either, and are few.
            case .float2x2, .float3x3, .half2x2, .half3x3: break
            }
        }

        public var dataType: DataType {
            switch self {
            case .bool: .bool
            case .uchar: .uchar
            case .int: .int
            case .uint: .uint
            case .half: .half
            case .float: .float
            case .string: .string
            case .float2: .float2
            case .float3: .float3
            case .float4: .float4
            case .half2: .half2
            case .half3: .half3
            case .half4: .half4
            case .int2: .int2
            case .int3: .int3
            case .int4: .int4
            case .float2x2: .float2x2
            case .float3x3: .float3x3
            case .float4x4: .float4x4
            case .half2x2: .half2x2
            case .half3x3: .half3x3
            case .half4x4: .half4x4
            case .cgColor3: .cgColor3
            case .cgColor4: .cgColor4
            }
        }

        /// Its numbers, matrices' by column; nil for a string.
        var numbers: [Float]? {
            switch self {
            case .bool(let v): [v ? 1 : 0]
            case .uchar(let v): [Float(v)]
            case .int(let v): [Float(v)]
            case .uint(let v): [Float(v)]
            case .half(let v): [Float(v)]
            case .float(let v): [v]
            case .string: nil
            case .float2(let v): [v.x, v.y]
            case .float3(let v): [v.x, v.y, v.z]
            case .float4(let v): [v.x, v.y, v.z, v.w]
            case .half2(let v): [Float(v.x), Float(v.y)]
            case .half3(let v): [Float(v.x), Float(v.y), Float(v.z)]
            case .half4(let v): [Float(v.x), Float(v.y), Float(v.z), Float(v.w)]
            case .int2(let v): [Float(v.x), Float(v.y)]
            case .int3(let v): [Float(v.x), Float(v.y), Float(v.z)]
            case .int4(let v): [Float(v.x), Float(v.y), Float(v.z), Float(v.w)]
            case .float2x2(let m), .half2x2(let m): m.columns.flatMap { [$0.x, $0.y] }
            case .float3x3(let m), .half3x3(let m): m.columns.flatMap { [$0.x, $0.y, $0.z] }
            case .float4x4(let m), .half4x4(let m): m.columnMajorElements
            case .cgColor3(let c): { [$0.x, $0.y, $0.z] }(c.linearComponents)
            case .cgColor4(let c): { [$0.x, $0.y, $0.z, $0.w] }(c.linearComponents)
            }
        }

        /// A value of a type from its numbers; nil when there aren't enough, or the type has none.
        init?(_ type: DataType, _ n: [Float]) {
            guard let count = type.componentCount, n.count >= count else { return nil }
            func color(_ alpha: Float) -> RealityCGColor {
                #if canImport(CoreGraphics)
                // Linear already, so kept as it is.
                if let space = CGColorSpace(name: CGColorSpace.extendedLinearSRGB),
                   let color = CGColor(colorSpace: space, components: [CGFloat(n[0]), CGFloat(n[1]), CGFloat(n[2]), CGFloat(alpha)]) { return color }
                return RealityColor.make(linear: SIMD4(n[0], n[1], n[2], alpha)).cgColor
                #else
                // Below none are kept too: a node's default may be, to say there's no colour.
                var color = RealityColor.make(linear: SIMD4(n[0], n[1], n[2], alpha))
                if n[0] < 0 { color.red = n[0] * 12.92 }
                if n[1] < 0 { color.green = n[1] * 12.92 }
                if n[2] < 0 { color.blue = n[2] * 12.92 }
                return color
                #endif
            }
            func matrix4() -> Matrix4x4 {
                Matrix4x4(SIMD4(n[0], n[1], n[2], n[3]), SIMD4(n[4], n[5], n[6], n[7]), SIMD4(n[8], n[9], n[10], n[11]), SIMD4(n[12], n[13], n[14], n[15]))
            }
            func matrix3() -> MaterialParameters.Matrix3x3 { .init(SIMD3(n[0], n[1], n[2]), SIMD3(n[3], n[4], n[5]), SIMD3(n[6], n[7], n[8])) }
            func int(_ i: Int) -> Int32 { Int32(exactly: n[i].rounded()) ?? 0 }
            switch type {
            case .bool: self = .bool(n[0] != 0)
            case .uchar: self = .uchar(UInt8(exactly: n[0].rounded()) ?? 0)
            case .int: self = .int(int(0))
            case .uint: self = .uint(UInt32(exactly: n[0].rounded()) ?? 0)
            case .half: self = .half(RealityHalf(n[0]))
            case .float: self = .float(n[0])
            case .float2: self = .float2(SIMD2(n[0], n[1]))
            case .float3: self = .float3(SIMD3(n[0], n[1], n[2]))
            case .float4: self = .float4(SIMD4(n[0], n[1], n[2], n[3]))
            case .half2: self = .half2(SIMD2(RealityHalf(n[0]), RealityHalf(n[1])))
            case .half3: self = .half3(SIMD3(RealityHalf(n[0]), RealityHalf(n[1]), RealityHalf(n[2])))
            case .half4: self = .half4(SIMD4(RealityHalf(n[0]), RealityHalf(n[1]), RealityHalf(n[2]), RealityHalf(n[3])))
            case .int2: self = .int2(SIMD2(int(0), int(1)))
            case .int3: self = .int3(SIMD3(int(0), int(1), int(2)))
            case .int4: self = .int4(SIMD4(int(0), int(1), int(2), int(3)))
            case .float2x2: self = .float2x2(.init(SIMD2(n[0], n[1]), SIMD2(n[2], n[3])))
            case .half2x2: self = .half2x2(.init(SIMD2(n[0], n[1]), SIMD2(n[2], n[3])))
            case .float3x3: self = .float3x3(matrix3())
            case .half3x3: self = .half3x3(matrix3())
            case .float4x4: self = .float4x4(matrix4())
            case .half4x4: self = .half4x4(matrix4())
            case .cgColor3: self = .cgColor3(color(1))
            case .cgColor4: self = .cgColor4(color(n[3]))
            case .string, .surfaceShader, .geometryModifier, .postLightingShader, .texture: return nil
            }
        }
    }

    public enum DataType: Hashable, Sendable, CaseIterable {
        case bool, uchar, int, uint, half, float, string
        case float2, float3, float4
        case half2, half3, half4
        case int2, int3, int4
        case float2x2, float3x3, float4x4
        case half2x2, half3x3, half4x4
        case surfaceShader, geometryModifier, postLightingShader
        case cgColor3, cgColor4
        case texture

        /// How many numbers one has; nil for what isn't made of them.
        var componentCount: Int? {
            switch self {
            case .bool, .uchar, .int, .uint, .half, .float: 1
            case .float2, .half2, .int2: 2
            case .float3, .half3, .int3, .cgColor3: 3
            case .float4, .half4, .int4, .cgColor4, .float2x2, .half2x2: 4
            case .float3x3, .half3x3: 9
            case .float4x4, .half4x4: 16
            case .string, .surfaceShader, .geometryModifier, .postLightingShader, .texture: nil
            }
        }

        /// Its type in GLSL, where half precision is whole and colours are vectors.
        var glsl: String? {
            switch self {
            case .bool: "bool"
            case .uchar, .int, .uint: "int"
            case .half, .float: "float"
            case .float2, .half2: "vec2"
            case .float3, .half3, .cgColor3: "vec3"
            case .float4, .half4, .cgColor4: "vec4"
            case .int2: "ivec2"
            case .int3: "ivec3"
            case .int4: "ivec4"
            case .float2x2, .half2x2: "mat2"
            case .float3x3, .half3x3: "mat3"
            case .float4x4, .half4x4: "mat4"
            case .string, .surfaceShader, .geometryModifier, .postLightingShader, .texture: nil
            }
        }
    }

    /// A set of a mesh's texture coordinates.
    public enum TextureCoordinate: Hashable, Sendable {
        case uv0, uv1, uv2, uv3, uv4, uv5, uv6, uv7
    }

    // MARK: Nodes

    /// What a kind of node takes and gives.
    public struct NodeDefinition: Equatable, Sendable {

        public enum Platform: String, Hashable, Sendable {
            case iOS, macOS, watchOS, tvOS, visionOS
        }

        public enum Availability: Hashable, Sendable {
            case available(introduced: OperatingSystemVersion?, deprecated: OperatingSystemVersion?, obsoleted: OperatingSystemVersion?)
            case unavailable

            public static func == (lhs: Availability, rhs: Availability) -> Bool { lhs.parts == rhs.parts }

            public func hash(into hasher: inout Hasher) { hasher.combine(parts) }

            private var parts: [[Int]?]? {
                guard case .available(let introduced, let deprecated, let obsoleted) = self else { return nil }
                return [introduced, deprecated, obsoleted].map { $0.map { [$0.majorVersion, $0.minorVersion, $0.patchVersion] } }
            }
        }

        public struct SemanticType: Hashable, Sendable {
            public let name: String
            public let values: [String]?

            public init(name: String, values: [String]? = nil) {
                self.name = name
                self.values = values
            }
        }

        public struct Output: Hashable, Sendable {
            public let name: String
            public let type: DataType
            public let semanticType: SemanticType?
            public let defaultValue: Value?

            public init(name: String, type: DataType, semanticType: SemanticType? = nil, defaultValue: Value? = nil) {
                self.name = name
                self.type = type
                self.semanticType = semanticType
                self.defaultValue = defaultValue
            }
        }

        public struct Input: Hashable, Sendable {
            public let name: String
            public let type: DataType
            public let isUniform: Bool
            public let semanticType: SemanticType?
            public let defaultValue: Value?

            public init(name: String, type: DataType, isUniform: Bool = false, semanticType: SemanticType? = nil, defaultValue: Value? = nil) {
                self.name = name
                self.type = type
                self.isUniform = isUniform
                self.semanticType = semanticType
                self.defaultValue = defaultValue
            }
        }

        /// Its name, with its types: `ND_multiply_color3`.
        public let name: String

        /// What it does, whatever its types: `multiply`.
        public let functionalName: String

        public let group: String?

        /// Where it can be used; empty for everywhere.
        public let availability: [Platform: Availability]

        public let inputs: [Input]
        public let outputs: [Output]

        /// It with other inputs or outputs.
        func with(inputs: [Input]? = nil, outputs: [Output]? = nil) -> NodeDefinition {
            NodeDefinition(name: name, functionalName: functionalName, group: group, availability: availability, inputs: inputs ?? self.inputs, outputs: outputs ?? self.outputs)
        }

        public func isAvailable(on platform: Platform, version: OperatingSystemVersion? = nil) -> Bool {
            switch availability[platform] {
            case nil: return true
            case .unavailable: return false
            case .available(let introduced, _, let obsoleted):
                guard let version else { return obsoleted == nil }
                func order(_ v: OperatingSystemVersion) -> (Int, Int, Int) { (v.majorVersion, v.minorVersion, v.patchVersion) }
                return introduced.map { order($0) <= order(version) } ?? true && obsoleted.map { order(version) < order($0) } ?? true
            }
        }
    }

    public struct Node: Equatable, Sendable {

        public enum NodeData: Equatable, Sendable {
            case definition(NodeDefinition)
            case graph(ShaderGraph)
            case constant(Value)
        }

        public var name: String
        public var data: NodeData

        public init(name: String, data: NodeData) {
            self.name = name
            self.data = data
        }

        var inputs: [NodeDefinition.Input] {
            switch data {
            case .definition(let definition): definition.inputs
            case .graph(let graph): graph.inputs
            case .constant: []
            }
        }

        var outputs: [NodeDefinition.Output] {
            switch data {
            case .definition(let definition): definition.outputs
            case .graph(let graph): graph.outputs
            case .constant(let value): [.init(name: "out", type: value.dataType)]
            }
        }
    }

    /// A value's way from a node's output to another's input. Without an output port, it's the node's first.
    public struct Edge: Hashable, Sendable {
        public var outputNode: String
        public var outputPort: String?
        public var inputNode: String
        public var inputPort: String

        public var from: String { outputNode }
        public var to: String { inputNode }

        public init(outputNode: String, outputPort: String? = nil, inputNode: String, inputPort: String) {
            self.outputNode = outputNode
            self.outputPort = outputPort
            self.inputNode = inputNode
            self.inputPort = inputPort
        }
    }

    // MARK: The graph

    public let name: String

    /// The nodes by name, its arguments and results among them.
    public private(set) var nodes: [String: Node]

    public private(set) var edges: [Edge] = []

    /// What the graph takes, as a node's outputs.
    public let arguments: Node

    /// What it gives, as a node's inputs.
    public let results: Node

    public let inputs: [NodeDefinition.Input]
    public let outputs: [NodeDefinition.Output]

    /// The mesh's texture coordinates that names of its own read.
    public var primvarMappings: [String: TextureCoordinate] = [:]

    /// Inputs that don't change once a program's made of it. Kept.
    public var functionConstantInputs: [String] = []

    let library: NodeLibrary

    /// Textures constants name, for graphs read from files.
    var resources: [String: TextureResource] = [:]

    public convenience init(named name: String, inputs: [NodeDefinition.Input], outputs: [NodeDefinition.Output]) throws {
        try self.init(named: name, inputs: inputs, outputs: outputs, nodeLibrary: .shared)
    }

    public init(named name: String, inputs: [NodeDefinition.Input], outputs: [NodeDefinition.Output], nodeLibrary: NodeLibrary) throws {
        for names in [inputs.map(\.name), outputs.map(\.name)] where Set(names).count != names.count {
            throw ShaderGraphError.portExists(name)
        }
        self.name = name
        self.inputs = inputs
        self.outputs = outputs
        library = nodeLibrary
        arguments = Node(name: "Arguments", data: .definition(NodeDefinition(
            name: "__arguments", functionalName: "__arguments", group: nil, availability: [:], inputs: [],
            outputs: inputs.map { .init(name: $0.name, type: $0.type, semanticType: $0.semanticType, defaultValue: $0.defaultValue) })))
        results = Node(name: "Result", data: .definition(NodeDefinition(
            name: "__results", functionalName: "__results", group: nil, availability: [:],
            inputs: outputs.map { .init(name: $0.name, type: $0.type, semanticType: $0.semanticType, defaultValue: $0.defaultValue) }, outputs: [])))
        nodes = [arguments.name: arguments, results.name: results]
    }

    /// Two are equal when their nodes and edges are.
    public static func == (lhs: ShaderGraph, rhs: ShaderGraph) -> Bool {
        lhs === rhs || (lhs.name == rhs.name && lhs.nodes == rhs.nodes && Set(lhs.edges) == Set(rhs.edges))
    }

    public subscript(node: String) -> Node? { nodes[node] }

    /// Replaces everything but the arguments and results, or nothing when the edges don't fit the nodes.
    public func replace(nodes: [String: Node], edges: [Edge]) throws {
        let before = (self.nodes, self.edges)
        self.nodes = nodes
        self.nodes[arguments.name] = arguments
        self.nodes[results.name] = results
        self.edges = []
        do {
            for edge in edges { try addEdge(edge) }
        } catch {
            (self.nodes, self.edges) = before
            throw error
        }
    }

    public func validateAddingNode(_ node: Node) throws {
        if nodes[node.name] != nil { throw ShaderGraphError.nodeExists(node.name) }
    }

    public func canAddNode(_ node: Node) -> Bool {
        (try? validateAddingNode(node)) != nil
    }

    /// Adds a node, and returns its name.
    @discardableResult
    public func addNode(_ node: Node) throws -> String {
        try validateAddingNode(node)
        nodes[node.name] = node
        return node.name
    }

    /// Replaces a node, leaving out edges it no longer has ports for.
    public func updateNode(_ node: Node, forKey name: String) throws {
        guard nodes[name] != nil, name != arguments.name, name != results.name else { throw ShaderGraphError.nodeNotFound([name]) }
        nodes[name] = node
        edges.removeAll { ($0.inputNode == name || $0.outputNode == name) && (try? check($0)) == nil }
    }

    /// Removes a node and its edges.
    public func removeNode(_ nodeName: String) throws {
        guard nodes[nodeName] != nil, nodeName != arguments.name, nodeName != results.name else {
            throw ShaderGraphError.nodeNotFound([nodeName])
        }
        nodes[nodeName] = nil
        edges.removeAll { $0.inputNode == nodeName || $0.outputNode == nodeName }
    }

    @discardableResult
    public func addConstant(_ value: Value, named name: String) throws -> String {
        try addNode(Node(name: name, data: .constant(value)))
    }

    /// Adds a constant named after its type.
    @discardableResult
    public func addConstant(_ value: Value) throws -> String {
        let base = "\(value.dataType)"
        var name = base, count = 1
        while nodes[name] != nil {
            count += 1
            name = "\(base)\(count)"
        }
        return try addConstant(value, named: name)
    }

    /// Whether an edge joins ports there are, of types that go together.
    private func check(_ edge: Edge) throws {
        let missing = [edge.outputNode, edge.inputNode].filter { nodes[$0] == nil }
        guard missing.isEmpty, let from = nodes[edge.outputNode], let to = nodes[edge.inputNode] else {
            throw ShaderGraphError.nodeNotFound(missing)
        }
        guard let output = edge.outputPort.map({ port in from.outputs.first { $0.name == port } }) ?? from.outputs.first else {
            throw ShaderGraphError.portNotFound(edge.outputNode, edge.outputPort ?? "out")
        }
        guard let input = to.inputs.first(where: { $0.name == edge.inputPort }) else {
            throw ShaderGraphError.portNotFound(edge.inputNode, edge.inputPort)
        }
        // A file's a texture, or the name of one.
        guard input.type == output.type || (input.type.glsl != nil && input.type.glsl == output.type.glsl)
                || (input.type == .texture && output.type == .string) else {
            throw ShaderGraphError.incompatible(input: input.type, output: output.type)
        }
    }

    public func validateAddingEdge(_ edge: Edge) throws {
        try check(edge)
        if edges.contains(where: { $0.inputNode == edge.inputNode && $0.inputPort == edge.inputPort }) {
            throw ShaderGraphError.portConnected(edge.inputNode, edge.inputPort)
        }
        // Values flow one way: what the edge leads to can't lead back to it.
        var pending = [edge.inputNode], seen: Set<String> = []
        while let name = pending.popLast() {
            if name == edge.outputNode { throw ShaderGraphError.cycle(name) }
            guard seen.insert(name).inserted else { continue }
            pending += edges.filter { $0.outputNode == name }.map(\.inputNode)
        }
    }

    public func canAddEdge(_ edge: Edge) -> Bool {
        (try? validateAddingEdge(edge)) != nil
    }

    public func containsEdge(_ edge: Edge) -> Bool {
        edges.contains(edge)
    }

    public func addEdge(_ edge: Edge) throws {
        try validateAddingEdge(edge)
        edges.append(edge)
    }

    public func connect(_ outputNode: String, outputPort: String? = nil, to inputNode: String, inputPort: String) throws {
        try addEdge(Edge(outputNode: outputNode, outputPort: outputPort, inputNode: inputNode, inputPort: inputPort))
    }

    public func connect(_ outputNode: Node, outputPort: String? = nil, to inputNode: Node, inputPort: String) throws {
        try connect(outputNode.name, outputPort: outputPort, to: inputNode.name, inputPort: inputPort)
    }

    public func removeEdge(_ edge: Edge) throws {
        guard let index = edges.firstIndex(of: edge) else { throw ShaderGraphError.edgeNotFound(edge.outputNode, edge.inputNode) }
        edges.remove(at: index)
    }

    /// Whether its results have something to give: one of them's connected, and every edge fits.
    public func validate() -> Bool {
        edges.contains { $0.inputNode == results.name } && edges.allSatisfy { (try? check($0)) != nil }
    }

    func edge(into node: String, _ port: String) -> Edge? {
        edges.first { $0.inputNode == node && $0.inputPort == port }
    }

    // MARK: Definitions

    /// The kinds of nodes a graph's made of: MaterialX's and RealityKit's that swift-scene can draw.
    public final class NodeLibrary: @unchecked Sendable {

        public struct Version: Hashable, Sendable {
            let number: Int
            public static let materialX138 = Version(number: 138)
            public static let materialX139 = Version(number: 139)
            public static let `default` = materialX139
        }

        static let shared = NodeLibrary(version: .default)

        public let version: Version

        private let storage: [NodeDefinition]
        private let byName: [String: Int]

        /// Both versions have the same nodes here.
        public init(version: Version) {
            self.version = version
            storage = ShaderNodes.definitions
            byName = Dictionary(storage.enumerated().map { ($1.name, $0) }, uniquingKeysWith: { first, _ in first })
        }

        public var definitions: some Collection<NodeDefinition> { storage }

        /// A node of a definition, named after what it does.
        public func makeNode(from definition: NodeDefinition) throws -> Node {
            guard byName[definition.name] != nil else { throw ShaderGraphError.nodeNotFound([definition.name]) }
            return Node(name: definition.functionalName, data: .definition(definition))
        }

        public func definition(named name: String) -> NodeDefinition? {
            byName[name].map { storage[$0] }
        }

        /// Those that do something, taking a type anywhere.
        public func definitions(function: String, input type: DataType) -> [NodeDefinition] {
            storage.filter { $0.functionalName == function && $0.inputs.contains { $0.type == type } }
        }

        public func definitions(function: String, output outputType: DataType) -> [NodeDefinition] {
            storage.filter { $0.functionalName == function && $0.outputs.contains { $0.type == outputType } }
        }

        public func definitions(function: String, inputs inputTypes: DataType...) -> [NodeDefinition] {
            definitions(function: function, inputs: inputTypes)
        }

        /// Those whose inputs start with the types.
        public func definitions(function: String, inputs inputTypes: [DataType]) -> [NodeDefinition] {
            storage.filter { $0.functionalName == function && $0.inputs.map(\.type).starts(with: inputTypes) }
        }
    }
}

/// Why a shader graph can't be changed or drawn.
public enum ShaderGraphError: Error, Hashable, Sendable, CustomStringConvertible {
    case nodeExists(String)
    case nodeNotFound([String])
    case portExists(String)
    case portNotFound(String, String)
    case portConnected(String, String)
    case edgeNotFound(String, String)
    case incompatible(input: ShaderGraph.DataType, output: ShaderGraph.DataType)
    case cycle(String)
    case unreadable(String)
    /// It has nodes that can't be drawn, by their definitions' names.
    case unsupported([String])

    public var description: String {
        switch self {
        case .nodeExists(let name): "Node name already exists: \(name)"
        case .nodeNotFound(let names): "Unable to find nodes: \(names)"
        case .portExists(let name): "\(name) has ports of the same name"
        case .portNotFound(let node, let port): "\(node) has no port \(port)"
        case .portConnected(let node, let port): "\(node)'s \(port) is connected already"
        case .edgeNotFound(let from, let to): "No such edge from \(from) to \(to)"
        case .incompatible(let input, let output): "Invalid data type: incompatible input \(input) and output \(output)"
        case .cycle(let name): "\(name) would lead back to itself"
        case .unreadable(let reason): reason
        case .unsupported(let names): "Nodes that can't be drawn: \(names.joined(separator: ", "))"
        }
    }
}

// MARK: - Encoding

public extension ShaderGraph {

    /// The graph as JSON, for `init(from:)`. It's swift-scene's own form, not RealityKit's.
    func encode() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return try encoder.encode(Coded(self))
    }

    /// A graph of what `encode()` gave.
    convenience init(from data: Data) throws {
        let coded: Coded
        do {
            coded = try JSONDecoder().decode(Coded.self, from: data)
        } catch {
            throw ShaderGraphError.unreadable("Not a shader graph: \(error)")
        }
        try self.init(named: coded.name, inputs: coded.inputs.map { try $0.input() }, outputs: coded.outputs.map { try $0.output() })
        try coded.fill(self)
    }
}

private extension ShaderGraph {

    struct CodedValue: Codable {
        var type: String
        var numbers: [Float]?
        var string: String?

        init(_ value: Value) {
            type = "\(value.dataType)"
            numbers = value.numbers
            if case .string(let text) = value { string = text }
        }

        func value() throws -> Value {
            if let string { return .string(string) }
            guard let value = Value(try CodedPort.type(type), numbers ?? []) else { throw ShaderGraphError.unreadable("A \(type) of nothing") }
            return value
        }
    }

    struct CodedPort: Codable {
        var name: String
        var type: String
        var isUniform: Bool
        var defaultValue: CodedValue?

        static func type(_ name: String) throws -> DataType {
            guard let type = DataType.allCases.first(where: { "\($0)" == name }) else { throw ShaderGraphError.unreadable("No type \(name)") }
            return type
        }

        func input() throws -> NodeDefinition.Input {
            .init(name: name, type: try Self.type(type), isUniform: isUniform, defaultValue: try defaultValue?.value())
        }

        func output() throws -> NodeDefinition.Output {
            .init(name: name, type: try Self.type(type), defaultValue: try defaultValue?.value())
        }
    }

    struct CodedNode: Codable {
        var name: String
        var definition: String?
        var constant: CodedValue?
        var graph: Coded?
    }

    struct Coded: Codable {
        var name: String
        var inputs: [CodedPort]
        var outputs: [CodedPort]
        var nodes: [CodedNode]
        var edges: [[String?]]

        init(_ graph: ShaderGraph) {
            name = graph.name
            inputs = graph.inputs.map { .init(name: $0.name, type: "\($0.type)", isUniform: $0.isUniform, defaultValue: $0.defaultValue.map(CodedValue.init)) }
            outputs = graph.outputs.map { .init(name: $0.name, type: "\($0.type)", isUniform: false, defaultValue: $0.defaultValue.map(CodedValue.init)) }
            nodes = graph.nodes.sorted { $0.key < $1.key }.compactMap { key, node in
                guard key != graph.arguments.name, key != graph.results.name else { return nil }
                switch node.data {
                case .definition(let definition): return CodedNode(name: key, definition: definition.name)
                case .constant(let value): return CodedNode(name: key, constant: CodedValue(value))
                case .graph(let inner): return CodedNode(name: key, graph: Coded(inner))
                }
            }
            edges = graph.edges.map { [$0.outputNode, $0.outputPort, $0.inputNode, $0.inputPort] }
        }

        func fill(_ graph: ShaderGraph) throws {
            for node in nodes {
                if let constant = node.constant {
                    try graph.addConstant(constant.value(), named: node.name)
                } else if let inner = node.graph {
                    let made = try ShaderGraph(named: inner.name, inputs: inner.inputs.map { try $0.input() },
                                               outputs: inner.outputs.map { try $0.output() })
                    try inner.fill(made)
                    try graph.addNode(Node(name: node.name, data: .graph(made)))
                } else {
                    guard let name = node.definition, let definition = graph.library.definition(named: name) else {
                        throw ShaderGraphError.unsupported([node.definition ?? node.name])
                    }
                    try graph.addNode(Node(name: node.name, data: .definition(definition)))
                }
            }
            for edge in edges {
                guard edge.count == 4, let from = edge[0], let to = edge[2], let port = edge[3] else {
                    throw ShaderGraphError.unreadable("An edge without its ends")
                }
                try graph.connect(from, outputPort: edge[1], to: to, inputPort: port)
            }
        }
    }
}

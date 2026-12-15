import Foundation
import SceneCore

/// What behaviour trees and animation graphs are read from: JSON with a list of `nodes` and one of `parameters`, each
/// an object whose one key is its type.
///
///     {"parameters": [{"Float": {"name": "speed", "value": 1}}],
///      "nodes": [{"Root": {"id": 0, "input": 1}}, …]}
///
/// RealityKit's definitions have the same outer shape, but Apple doesn't say what types of node they may have, so the
/// types here are swift-scene's own.
struct GraphDefinition<Node: GraphNode> {

    /// A value the nodes read by name, kept in the entity's `parameters`.
    struct Parameter {
        let name: String
        let value: GraphValue
    }

    var nodes: [Int: Node] = [:]
    var root: Int?
    var parameters: [Parameter] = []
    /// What's wrong with it.
    var problems: [String] = []

    private struct Key: CodingKey {
        let stringValue: String
        var intValue: Int? { nil }
        init(stringValue: String) { self.stringValue = stringValue }
        init?(intValue: Int) { nil }
    }

    private struct Entry: Decodable {
        let type: String
        let node: Result<Node, any Error>

        init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: Key.self)
            guard let key = container.allKeys.first, container.allKeys.count == 1 else {
                throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "A node is an object whose one key is its type."))
            }
            type = key.stringValue
            node = Result { try Node(type: key.stringValue, from: try container.superDecoder(forKey: key)) }
        }
    }

    private struct ParameterEntry: Decodable {
        let parameter: Parameter

        struct Body: Decodable {
            let name: String
            let value: GraphValue?
        }

        init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: Key.self)
            guard let key = container.allKeys.first, container.allKeys.count == 1 else {
                throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "A parameter is an object whose one key is its type."))
            }
            let body = try container.decode(Body.self, forKey: key)
            let value: GraphValue
            switch (key.stringValue, body.value) {
            case ("Float", let given): value = .float(given?.number ?? 0)
            case ("Int", let given): value = .int(Int(given?.number ?? 0))
            case ("Bool", .bool(let given)): value = .bool(given)
            case ("Bool", _): value = .bool(false)
            default:
                throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "There's no \(key.stringValue) parameter."))
            }
            parameter = Parameter(name: body.name, value: value)
        }
    }

    private struct File: Decodable {
        let nodes: [Entry]?
        let parameters: [ParameterEntry]?
    }

    init(_ data: Data) {
        let file: File
        do {
            file = try JSONDecoder().decode(File.self, from: data)
        } catch {
            problems = ["Failed to read JSON source data: \(GraphDefinition.describe(error))"]
            return
        }
        for (index, entry) in (file.nodes ?? []).enumerated() {
            switch entry.node {
            case .failure(let error):
                problems.append("Node \(index), \(entry.type): \(GraphDefinition.describe(error))")
            case .success(let node):
                if nodes[node.id] != nil { problems.append("Two nodes have the id \(node.id)") }
                nodes[node.id] = node
                if node.isRoot {
                    if root != nil { problems.append("There's more than one root node") }
                    root = node.id
                }
            }
        }
        parameters = (file.parameters ?? []).map(\.parameter)
        if Set(parameters.map(\.name)).count != parameters.count { problems.append("Two parameters have the same name") }
        guard root != nil else {
            if problems.isEmpty { problems.append("A root node is required") }
            return
        }
        for node in nodes.values.sorted(by: { $0.id < $1.id }) {
            for input in node.inputs where nodes[input] == nil {
                problems.append("Node \(node.id) uses node \(input), which there isn't")
            }
            for name in node.parameterNames where !parameters.contains(where: { $0.name == name }) {
                problems.append("Node \(node.id) uses the parameter \"\(name)\", which there isn't")
            }
        }
        if let looped = loop() { problems.append("Node \(looped) is below itself") }
    }

    /// A node that comes, through its inputs, back to itself.
    private func loop() -> Int? {
        var finished: Set<Int> = [], open: Set<Int> = []
        func visit(_ id: Int) -> Int? {
            if open.contains(id) { return id }
            guard !finished.contains(id), let node = nodes[id] else { return nil }
            open.insert(id)
            defer { open.remove(id); finished.insert(id) }
            for input in node.inputs { if let found = visit(input) { return found } }
            return nil
        }
        for id in nodes.keys.sorted() { if let found = visit(id) { return found } }
        return nil
    }

    private static func describe(_ error: any Error) -> String {
        switch error {
        case DecodingError.dataCorrupted(let context), DecodingError.typeMismatch(_, let context),
             DecodingError.valueNotFound(_, let context), DecodingError.keyNotFound(_, let context):
            let path = context.codingPath.map { $0.intValue.map(String.init) ?? $0.stringValue }.joined(separator: "/")
            return path.isEmpty ? context.debugDescription : "/\(path): \(context.debugDescription)"
        default: return "\(error)"
        }
    }
}

/// A node of a graph.
protocol GraphNode {
    var id: Int { get }
    var isRoot: Bool { get }
    var inputs: [Int] { get }
    var parameterNames: [String] { get }
    init(type: String, from decoder: any Decoder) throws
}

/// Why a graph couldn't be made.
enum GraphError: Error, Equatable {
    case invalidDefinition([String])
}

/// A number or a truth.
enum GraphValue: Codable, Equatable, Sendable {
    case float(Float)
    case int(Int)
    case bool(Bool)

    init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let value = try? container.decode(Bool.self) { self = .bool(value) }
        else if let value = try? container.decode(Int.self) { self = .int(value) }
        else { self = .float(try container.decode(Float.self)) }
    }

    func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .float(let value): try container.encode(value)
        case .int(let value): try container.encode(value)
        case .bool(let value): try container.encode(value)
        }
    }

    var number: Float {
        switch self {
        case .float(let value): value
        case .int(let value): Float(value)
        case .bool(let value): value ? 1 : 0
        }
    }

    /// A parameter of an entity's.
    @MainActor
    init?(_ name: String, on entity: Entity) {
        if let value = entity.parameters[name, Float.self]?.value { self = .float(value) }
        else if let value = entity.parameters[name, Int.self]?.value { self = .int(value) }
        else if let value = entity.parameters[name, Bool.self]?.value { self = .bool(value) }
        else if let value = entity.parameters[name, Double.self]?.value { self = .float(Float(value)) }
        else { return nil }
    }

    @MainActor
    func store(_ name: String, on entity: Entity) {
        let parameters = entity.parameters
        switch self {
        case .float(let value): parameters[name] = BindableValue(value)
        case .int(let value): parameters[name] = BindableValue(value)
        case .bool(let value): parameters[name] = BindableValue(value)
        }
    }
}

extension GraphDefinition {

    /// Gives an entity the parameters it hasn't.
    @MainActor
    func storeParameters(on entity: Entity) {
        for parameter in parameters where GraphValue(parameter.name, on: entity) == nil {
            parameter.value.store(parameter.name, on: entity)
        }
    }
}

/// Whether a parameter is as it should be: `{"parameter": "speed", "is": "greater", "value": 1}`.
struct GraphCondition: Decodable {

    enum Comparison: String, Decodable {
        case equal, notEqual, less, lessOrEqual, greater, greaterOrEqual
    }

    let parameter: String
    let comparison: Comparison
    let value: GraphValue

    private enum CodingKeys: String, CodingKey {
        case parameter, value
        case comparison = "is"
    }

    /// Without a comparison it's whether they're equal; without a value, whether it's true.
    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        parameter = try container.decode(String.self, forKey: .parameter)
        comparison = try container.decodeIfPresent(Comparison.self, forKey: .comparison) ?? .equal
        value = try container.decodeIfPresent(GraphValue.self, forKey: .value) ?? .bool(true)
    }

    @MainActor
    func holds(on entity: Entity) -> Bool {
        let now = (GraphValue(parameter, on: entity) ?? .float(0)).number, wanted = value.number
        return switch comparison {
        case .equal: now == wanted
        case .notEqual: now != wanted
        case .less: now < wanted
        case .lessOrEqual: now <= wanted
        case .greater: now > wanted
        case .greaterOrEqual: now >= wanted
        }
    }
}

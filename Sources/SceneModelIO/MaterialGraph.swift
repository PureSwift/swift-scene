/// ModelMaterial properties computed from others (`MDLMaterialPropertyNode`).
open class ModelMaterialPropertyNode {
    public let inputs: [ModelMaterialProperty]
    public let outputs: [ModelMaterialProperty]
    /// Sets the outputs from the inputs.
    public var evaluationFunction: ((ModelMaterialPropertyNode) -> Void)?

    public init(inputs: [ModelMaterialProperty], outputs: [ModelMaterialProperty],
                evaluationFunction: ((ModelMaterialPropertyNode) -> Void)? = nil) {
        self.inputs = inputs
        self.outputs = outputs
        self.evaluationFunction = evaluationFunction
    }

    /// Runs the evaluation function.
    open func evaluate() {
        evaluationFunction?(self)
    }
}

/// An output property feeding an input property (`MDLMaterialPropertyConnection`).
public struct ModelMaterialPropertyConnection {
    public let output: ModelMaterialProperty
    public let input: ModelMaterialProperty

    public init(output: ModelMaterialProperty, input: ModelMaterialProperty) {
        self.output = output
        self.input = input
    }
}

/// Nodes joined by connections, evaluated together (`MDLMaterialPropertyGraph`).
///
/// Model I/O states the rule that a property belongs to one node, but on macOS 27 it raises that error for any node
/// at all, so a graph of nodes can't be made there and its evaluation can't be compared. This keeps the rule and
/// evaluates the way the API describes: each node after the nodes connected into it, each connected input taking
/// its output's value first.
public final class ModelMaterialPropertyGraph: ModelMaterialPropertyNode {
    public let nodes: [ModelMaterialPropertyNode]
    public let connections: [ModelMaterialPropertyConnection]

    /// Fails if a property is an input or output of more than one node, or the connections make a cycle.
    public init(nodes: [ModelMaterialPropertyNode], connections: [ModelMaterialPropertyConnection]) throws(ModelIOError) {
        var owner: [ObjectIdentifier: Int] = [:]
        for (index, node) in nodes.enumerated() {
            for property in node.inputs + node.outputs {
                let key = ObjectIdentifier(property)
                if let existing = owner[key], existing != index {
                    throw .invalidArgument("A property can't belong to more than one node: \(property.name)")
                }
                owner[key] = index
            }
        }
        self.nodes = nodes
        self.connections = connections
        order = try Self.order(nodes, connections, owner)
        super.init(inputs: [], outputs: [])
    }

    private let order: [Int]

    /// Node indices so that every node comes after the nodes whose outputs feed it.
    private static func order(_ nodes: [ModelMaterialPropertyNode], _ connections: [ModelMaterialPropertyConnection],
                              _ owner: [ObjectIdentifier: Int]) throws(ModelIOError) -> [Int] {
        var dependencies = Array(repeating: Set<Int>(), count: nodes.count)
        for connection in connections {
            guard let from = owner[ObjectIdentifier(connection.output)],
                  let to = owner[ObjectIdentifier(connection.input)], from != to else { continue }
            dependencies[to].insert(from)
        }
        var result: [Int] = []
        var state = Array(repeating: 0, count: nodes.count) // 0 unvisited, 1 visiting, 2 done
        func visit(_ index: Int) throws(ModelIOError) {
            if state[index] == 2 { return }
            if state[index] == 1 { throw .invalidArgument("The connections make a cycle") }
            state[index] = 1
            for dependency in dependencies[index].sorted() { try visit(dependency) }
            state[index] = 2
            result.append(index)
        }
        for index in nodes.indices { try visit(index) }
        return result
    }

    public override func evaluate() {
        for index in order {
            let node = nodes[index]
            for connection in connections where node.inputs.contains(where: { $0 === connection.input }) {
                let name = connection.input.name
                connection.input.setProperties(connection.output)
                connection.input.name = name
            }
            node.evaluate()
        }
        evaluationFunction?(self)
    }
}

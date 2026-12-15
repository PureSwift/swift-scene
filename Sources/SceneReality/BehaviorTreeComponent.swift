import Foundation
import SceneCore

/// What an entity does and when, as RealityKit's `BehaviorTreeResource`, read from JSON.
///
/// Every update the tree runs from its root. A node comes to success or failure, or goes on running, and then is gone
/// on with next time; once the root has come to something the tree starts again. Apple doesn't document what its
/// definitions' nodes may be, so these, after `GraphDefinition`'s shape, are swift-scene's own:
///
/// - `Root`: `input`, the node that's run.
/// - `Sequence`: `inputs`, in order until one fails. `Selector`: in order until one succeeds.
/// - `Parallel`: `inputs` together; it succeeds once `succeeds` of them have (all, without one), and fails when they
///   can't.
/// - `Inverter`: `input`, success for failure. `Repeat`: `input`, `count` times, or for ever; a failure ends it.
/// - `Condition`: a parameter's comparison. `SetParameter`: a `parameter` and a `value`.
/// - `Wait`: `duration`, in seconds.
/// - `Action`: the name of an `action` made known with `registerAction()`, its coded `value`, and its `duration`, for
///   ever without one. It comes to what those who hear of it say, or success at its end.
/// - `SubTree`: the `name` of one of the component's `availableBehaviorTrees`.
public class BehaviorTreeResource: Resource, @unchecked Sendable {

    let definition: GraphDefinition<BehaviorNode>

    /// What's wrong with a definition; nothing for one that can be used.
    public static func validate(definition: Data) -> [String] {
        GraphDefinition<BehaviorNode>(definition).problems
    }

    public convenience init(definition: Data) throws {
        let read = GraphDefinition<BehaviorNode>(definition)
        guard read.problems.isEmpty else { throw GraphError.invalidDefinition(read.problems) }
        self.init(read)
    }

    init(_ definition: GraphDefinition<BehaviorNode>) {
        self.definition = definition
    }

    /// The values it reads, which are the entity's `parameters`.
    public var parameterNames: [String] { definition.parameters.map(\.name) }
}

struct BehaviorNode: GraphNode {

    enum Kind {
        case root(Int)
        case sequence([Int])
        case selector([Int])
        case parallel([Int], succeeds: Int)
        case inverter(Int)
        case `repeat`(Int, count: Int?)
        case condition(GraphCondition)
        case setParameter(String, GraphValue)
        case wait(TimeInterval)
        case action(any EntityAction, TimeInterval?)
        case subTree(String)
    }

    let id: Int
    let kind: Kind

    private enum CodingKeys: String, CodingKey {
        case id, input, inputs, succeeds, count, parameter, value, duration, action, name
    }

    init(type: String, from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(Int.self, forKey: .id)
        func input() throws -> Int { try container.decode(Int.self, forKey: .input) }
        func inputs() throws -> [Int] { try container.decode([Int].self, forKey: .inputs) }
        switch type {
        case "Root": kind = .root(try input())
        case "Sequence": kind = .sequence(try inputs())
        case "Selector": kind = .selector(try inputs())
        case "Parallel":
            let inputs = try inputs()
            kind = .parallel(inputs, succeeds: try container.decodeIfPresent(Int.self, forKey: .succeeds) ?? inputs.count)
        case "Inverter": kind = .inverter(try input())
        case "Repeat": kind = .repeat(try input(), count: try container.decodeIfPresent(Int.self, forKey: .count))
        case "Condition": kind = .condition(try GraphCondition(from: decoder))
        case "SetParameter":
            kind = .setParameter(try container.decode(String.self, forKey: .parameter),
                                 try container.decode(GraphValue.self, forKey: .value))
        case "Wait": kind = .wait(try container.decode(TimeInterval.self, forKey: .duration))
        case "Action":
            let name = try container.decode(String.self, forKey: .action)
            guard let read = ActionRegistry.reader(named: name) else {
                throw DecodingError.dataCorruptedError(forKey: .action, in: container, debugDescription: "No action \(name) is registered")
            }
            let value = container.contains(.value) ? try container.superDecoder(forKey: .value) : nil
            kind = .action(try read(value), try container.decodeIfPresent(TimeInterval.self, forKey: .duration))
        case "SubTree": kind = .subTree(try container.decode(String.self, forKey: .name))
        default:
            throw DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: "There's no such type of node"))
        }
    }

    var isRoot: Bool { if case .root = kind { true } else { false } }

    var inputs: [Int] {
        switch kind {
        case .root(let id), .inverter(let id), .repeat(let id, _): [id]
        case .sequence(let ids), .selector(let ids), .parallel(let ids, _): ids
        default: []
        }
    }

    var parameterNames: [String] {
        switch kind {
        case .condition(let condition): [condition.parameter]
        case .setParameter(let name, _): [name]
        default: []
        }
    }
}

/// Gives an entity behaviour, as RealityKit's `BehaviorTreeComponent`.
public struct BehaviorTreeComponent: Component {

    /// The tree that's run. Another starts from its root.
    public var behaviorTree: BehaviorTreeResource? {
        didSet {
            if behaviorTree !== oldValue { state = State() }
        }
    }

    /// Trees a tree can run in itself, by name.
    public var availableBehaviorTrees: [String: BehaviorTreeResource]

    /// Where the tree is.
    final class State {
        var runner: BehaviorRunner?
    }

    var state = State()

    public init(behaviorTree: BehaviorTreeResource?, availableBehaviorTrees: [String: BehaviorTreeResource]) {
        self.behaviorTree = behaviorTree
        self.availableBehaviorTrees = availableBehaviorTrees
        GraphUse.behaviors.use()
    }
}

/// Whether any component of a kind has been made, until when scenes needn't look for them.
final class GraphUse: @unchecked Sendable {
    static let behaviors = GraphUse()
    static let animations = GraphUse()

    private let lock = NSLock()
    private var used = false

    func use() {
        lock.lock()
        used = true
        lock.unlock()
    }

    var isUsed: Bool {
        lock.lock()
        defer { lock.unlock() }
        return used
    }
}

/// Runs an entity's tree.
@MainActor
final class BehaviorRunner {

    private let nodes: [Int: BehaviorNode]
    private let root: Int?
    /// How far each running node has got: a sequence's place, a repeat's rounds.
    private var places: [Int: Int] = [:]
    /// How long each waiting node has waited.
    private var waits: [Int: TimeInterval] = [:]
    private var results: [Int: [Int: ActionResult]] = [:]
    private var actions: [Int: Running] = [:]
    private var subTrees: [Int: BehaviorRunner] = [:]

    private final class Running {
        var controller: AnimationPlaybackController?
        var result: ActionResult?
    }

    init(_ tree: BehaviorTreeResource) {
        nodes = tree.definition.nodes
        root = tree.definition.root
    }

    /// Goes on with it for a time.
    func run(on entity: Entity, _ deltaTime: TimeInterval, _ available: [String: BehaviorTreeResource]) -> ActionResult {
        guard let root else { return .failure }
        return run(root, entity, deltaTime, available)
    }

    private func run(_ id: Int, _ entity: Entity, _ deltaTime: TimeInterval,
                     _ available: [String: BehaviorTreeResource]) -> ActionResult {
        guard let node = nodes[id] else { return .failure }
        func go(_ id: Int) -> ActionResult { run(id, entity, deltaTime, available) }
        switch node.kind {
        case .root(let input): return go(input)
        case .sequence(let inputs), .selector(let inputs):
            var ends = ActionResult.failure
            if case .selector = node.kind { ends = .success }
            var place = places[id] ?? 0
            while place < inputs.count {
                let result = go(inputs[place])
                if result == .running {
                    places[id] = place
                    return .running
                }
                if result == ends {
                    places[id] = nil
                    return ends
                }
                place += 1
            }
            places[id] = nil
            return ends == .failure ? .success : .failure
        case .parallel(let inputs, let succeeds):
            var known = results[id] ?? [:]
            for input in inputs where known[input] == nil {
                let result = go(input)
                if result != .running { known[input] = result }
            }
            let succeeded = known.values.filter { $0 == .success }.count
            let failed = known.count - succeeded
            if succeeded >= succeeds || inputs.count - failed < succeeds {
                results[id] = nil
                for input in inputs where known[input] == nil { stop(input) }
                return succeeded >= succeeds ? .success : .failure
            }
            results[id] = known
            return .running
        case .inverter(let input):
            let result = go(input)
            return result == .running ? .running : result == .success ? .failure : .success
        case .repeat(let input, let count):
            let result = go(input)
            guard result != .running else { return .running }
            let round = (places[id] ?? 0) + 1
            if result == .failure || count.map({ round >= $0 }) ?? false {
                places[id] = nil
                return result
            }
            places[id] = round
            return .running
        case .condition(let condition): return condition.holds(on: entity) ? .success : .failure
        case .setParameter(let name, let value):
            value.store(name, on: entity)
            return .success
        case .wait(let duration):
            let waited = (waits[id] ?? 0) + deltaTime
            waits[id] = waited < duration ? waited : nil
            return waited < duration ? .running : .success
        case .action(let action, let duration): return run(action, duration, id, entity)
        case .subTree(let name):
            guard let tree = available[name] else { return .failure }
            let runner = subTrees[id] ?? BehaviorRunner(tree)
            subTrees[id] = runner
            // A tree that runs itself goes no deeper than it's asked to each update.
            let result = runner.run(on: entity, deltaTime, available.filter { $0.key != name })
            if result != .running { subTrees[id] = nil }
            return result
        }
    }

    private func run(_ action: any EntityAction, _ duration: TimeInterval?, _ id: Int, _ entity: Entity) -> ActionResult {
        if let running = actions[id] {
            if running.result == nil || running.result == .running {
                guard let controller = running.controller, !controller.isValid else { return .running }
                running.result = controller.isComplete ? .success : .failure
            }
            actions[id] = nil
            if running.controller?.isValid == true { running.controller?.stop() }
            return running.result ?? .failure
        }
        func play<A: EntityAction>(_ action: A) -> AnimationPlaybackController? {
            let animation = ActionAnimation(for: action, events: [.init(startTime: 0, duration: duration ?? .infinity)],
                                            bindTarget: action.animatedValueType == nil ? nil : .transform)
            return entity.play(animation) { [running] result in running.result = result }
        }
        let running = Running()
        actions[id] = running
        running.controller = play(action)
        guard running.controller?.isValid ?? false else {
            actions[id] = nil
            return .failure
        }
        // What it said as it started counts now.
        return running.result == nil || running.result == .running ? .running : run(action, duration, id, entity)
    }

    /// Leaves off a node and those below it.
    private func stop(_ id: Int) {
        places[id] = nil
        waits[id] = nil
        results[id] = nil
        actions.removeValue(forKey: id)?.controller?.stop()
        subTrees.removeValue(forKey: id)?.stopAll()
        for input in nodes[id]?.inputs ?? [] { stop(input) }
    }

    func stopAll() {
        if let root { stop(root) }
    }
}

extension Entity {

    /// Plays a behaviour's action beside whatever else is playing, telling how it's getting on.
    func play(_ definition: any AnimationDefinition,
              _ result: @escaping (ActionResult) -> Void) -> AnimationPlaybackController? {
        guard let scene else { return nil }
        let controller = AnimationPlaybackController(entity: self, definition: definition, player: definition.makePlayer(on: self))
        controller.actionResult = result
        scene.animationControllers.append(controller)
        controller.applyNow()
        return controller
    }
}

extension Scene {

    /// Goes on with its entities' behaviour trees.
    func runBehaviors(by deltaTime: TimeInterval) {
        guard GraphUse.behaviors.isUsed else { return }
        for entity in performQuery(EntityQuery(where: .has(BehaviorTreeComponent.self))) {
            guard let component = entity.components[BehaviorTreeComponent.self], let tree = component.behaviorTree else { continue }
            let runner: BehaviorRunner
            if let known = component.state.runner {
                runner = known
            } else {
                runner = BehaviorRunner(tree)
                component.state.runner = runner
                tree.definition.storeParameters(on: entity)
            }
            _ = runner.run(on: entity, deltaTime, component.availableBehaviorTrees)
        }
    }
}

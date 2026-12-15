import Foundation
import SceneCore

/// How an entity's skeleton is posed from animations and parameters, as RealityKit's `AnimationGraphResource`, read from
/// JSON.
///
/// Each node gives a pose, or passes on what its inputs give. Apple doesn't document what its definitions' nodes may be,
/// so these, after `GraphDefinition`'s shape, are swift-scene's own. A `weight` or `speed` is a number or a parameter's
/// name:
///
/// - `Root`: `input`, whose pose the skeleton takes.
/// - `Clip`: the animation `nodeResourceMapping` has for its `id`, at a `speed`, over and over unless `loops` is false.
/// - `RestPose`: the skeleton at rest.
/// - `Blend`: `inputs` averaged by `weights`.
/// - `Blend1D`: the two of its `inputs` whose `positions` a `parameter` is between, averaged by how near it is to each.
/// - `Additive`: an `input` with an `addition`, a pose's difference from rest, put on it by a `weight`.
/// - `Mask`: an `input` with an `overlay` over the joints a blend mask of the skeleton's, by `name`, gives weight to.
/// - `StateMachine`: `states`, each with a `name`, an `input` and any `tags`, and `transitions`, each `from` one state's
///   place to another's over a `duration` once its `conditions` hold, and, with `atEnd`, once the state's clips are over.
/// - `IK`: an `input`'s pose worked toward the entity's `IKComponent`'s targets.
public class AnimationGraphResource: Resource, @unchecked Sendable {

    let definition: GraphDefinition<PoseNode>
    let resources: [Int: AnimationResource]
    let skeleton: SkeletonResource

    /// What's wrong with a definition; nothing for one that can be used.
    public static func validate(definition: Data, nodeResourceMapping: [Int: AnimationResource] = [:],
                                skeletonResource: SkeletonResource) -> [String] {
        problems(GraphDefinition<PoseNode>(definition), nodeResourceMapping, skeletonResource)
    }

    private static func problems(_ definition: GraphDefinition<PoseNode>, _ resources: [Int: AnimationResource],
                                 _ skeleton: SkeletonResource) -> [String] {
        var problems = definition.problems
        for node in definition.nodes.values.sorted(by: { $0.id < $1.id }) {
            switch node.kind {
            case .clip where resources[node.id] == nil: problems.append("Clip node \(node.id) has no animation")
            case .mask(_, _, let name, _) where !skeleton.animationEvaluation.blendMasks.contains { $0.name == name }:
                problems.append("The skeleton has no blend mask \"\(name)\"")
            default: break
            }
        }
        return problems
    }

    public convenience init(definition: Data, nodeResourceMapping: [Int: AnimationResource] = [:],
                            skeletonResource: SkeletonResource) throws {
        let read = GraphDefinition<PoseNode>(definition)
        let problems = AnimationGraphResource.problems(read, nodeResourceMapping, skeletonResource)
        guard problems.isEmpty else { throw GraphError.invalidDefinition(problems) }
        self.init(read, nodeResourceMapping, skeletonResource)
    }

    init(_ definition: GraphDefinition<PoseNode>, _ resources: [Int: AnimationResource], _ skeleton: SkeletonResource) {
        self.definition = definition
        self.resources = resources
        self.skeleton = skeleton
    }

    /// The values it reads, which are the entity's `parameters`.
    public var parameterNames: [String] { definition.parameters.map(\.name) }
}

struct PoseNode: GraphNode {

    /// A number, or the name of the parameter that has it.
    enum Amount: Decodable {
        case value(Float)
        case parameter(String)

        init(from decoder: any Decoder) throws {
            let container = try decoder.singleValueContainer()
            if let name = try? container.decode(String.self) { self = .parameter(name) }
            else { self = .value(try container.decode(Float.self)) }
        }

        var name: String? { if case .parameter(let name) = self { name } else { nil } }

        @MainActor
        func value(on entity: Entity) -> Float {
            switch self {
            case .value(let value): value
            case .parameter(let name): GraphValue(name, on: entity)?.number ?? 0
            }
        }
    }

    struct State: Decodable {
        let name: String
        let input: Int
        let tags: [String]?
    }

    struct Transition: Decodable {
        let from: Int
        let to: Int
        let duration: TimeInterval?
        let conditions: [GraphCondition]?
        let atEnd: Bool?
    }

    enum Kind {
        case root(Int)
        case clip(speed: Amount, loops: Bool)
        case restPose
        case blend([Int], [Amount])
        case blend1D([Int], [Float], String)
        case additive(Int, Int, Amount)
        case mask(Int, Int, String, Amount)
        case stateMachine([State], [Transition])
        case ik(Int)
    }

    let id: Int
    let name: String
    let kind: Kind

    private enum CodingKeys: String, CodingKey {
        case id, name, input, inputs, weights, weight, speed, loops, positions, parameter, addition, overlay, mask, states,
             transitions
    }

    init(type: String, from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(Int.self, forKey: .id)
        name = try container.decodeIfPresent(String.self, forKey: .name) ?? ""
        func input() throws -> Int { try container.decode(Int.self, forKey: .input) }
        func inputs() throws -> [Int] { try container.decode([Int].self, forKey: .inputs) }
        func weight() throws -> Amount { try container.decodeIfPresent(Amount.self, forKey: .weight) ?? .value(1) }
        func wrong(_ what: String) -> any Error {
            DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: what))
        }
        switch type {
        case "Root": kind = .root(try input())
        case "Clip":
            kind = .clip(speed: try container.decodeIfPresent(Amount.self, forKey: .speed) ?? .value(1),
                         loops: try container.decodeIfPresent(Bool.self, forKey: .loops) ?? true)
        case "RestPose": kind = .restPose
        case "Blend":
            let inputs = try inputs()
            let weights = try container.decodeIfPresent([Amount].self, forKey: .weights) ?? inputs.map { _ in .value(1) }
            guard weights.count == inputs.count else { throw wrong("It needs a weight for each input") }
            kind = .blend(inputs, weights)
        case "Blend1D":
            let inputs = try inputs(), positions = try container.decode([Float].self, forKey: .positions)
            guard positions.count == inputs.count, !inputs.isEmpty else { throw wrong("It needs a position for each input") }
            guard positions == positions.sorted() else { throw wrong("Its positions need to be in order") }
            kind = .blend1D(inputs, positions, try container.decode(String.self, forKey: .parameter))
        case "Additive": kind = .additive(try input(), try container.decode(Int.self, forKey: .addition), try weight())
        case "Mask":
            kind = .mask(try input(), try container.decode(Int.self, forKey: .overlay),
                         try container.decode(String.self, forKey: .mask), try weight())
        case "StateMachine":
            let states = try container.decode([State].self, forKey: .states)
            let transitions = try container.decodeIfPresent([Transition].self, forKey: .transitions) ?? []
            guard !states.isEmpty else { throw wrong("It needs a state") }
            guard transitions.allSatisfy({ states.indices.contains($0.from) && states.indices.contains($0.to) }) else {
                throw wrong("A transition is between states there aren't")
            }
            kind = .stateMachine(states, transitions)
        case "IK": kind = .ik(try input())
        default: throw wrong("There's no such type of node")
        }
    }

    var isRoot: Bool { if case .root = kind { true } else { false } }

    var inputs: [Int] {
        switch kind {
        case .root(let id), .ik(let id): [id]
        case .clip, .restPose: []
        case .blend(let ids, _), .blend1D(let ids, _, _): ids
        case .additive(let a, let b, _), .mask(let a, let b, _, _): [a, b]
        case .stateMachine(let states, _): states.map(\.input)
        }
    }

    var parameterNames: [String] {
        switch kind {
        case .clip(let speed, _): [speed.name].compactMap { $0 }
        case .blend(_, let weights): weights.compactMap(\.name)
        case .blend1D(_, _, let name): [name]
        case .additive(_, _, let weight), .mask(_, _, _, let weight): [weight.name].compactMap { $0 }
        case .stateMachine(_, let transitions): transitions.flatMap { $0.conditions ?? [] }.map(\.parameter)
        case .root, .restPose, .ik: []
        }
    }
}

/// Poses an entity's skeleton by a graph, as RealityKit's `AnimationGraphComponent`. Its nodes' states are as of the
/// scene's last update.
public struct AnimationGraphComponent: Component {

    /// A node that had a part in the pose.
    public protocol ActiveNode: Identifiable, Sendable {
        var id: Int { get }
        var name: String { get }

        /// Whether it began again this update.
        var wasReset: Bool { get }
    }

    public struct ActiveStateMachineNode: ActiveNode, Equatable, Sendable {
        public typealias ID = Int

        public let id: Int
        public let name: String
        public let wasReset: Bool

        /// The places of its state, and of the one before, -1 before it has changed.
        public let currentState: Int
        public let previousState: Int

        /// The place of the transition that brought it here, -1 before there's been one.
        public let lastTransition: Int
    }

    public struct ActiveClipNode: ActiveNode, Equatable, Sendable {
        public typealias ID = Int

        public let id: Int
        public let name: String
        public let wasReset: Bool

        /// How many times it's been through its clip, and how far it is through it now.
        public let currentCycle: Float
    }

    /// A tag of a state that a state machine is in.
    public struct ActiveTag: Equatable, Identifiable, Sendable {
        public typealias ID = Int

        public let id: Int
        public let name: String
    }

    public let graph: AnimationGraphResource

    final class State {
        var evaluator: PoseEvaluator?
        var nodes: [any ActiveNode] = []
        var tags: [ActiveTag] = []
    }

    let state = State()

    public init(graph: AnimationGraphResource) {
        self.graph = graph
        GraphUse.animations.use()
    }

    public var activeNodes: [any ActiveNode] { state.nodes }
    public var activeStateMachineNodes: [ActiveStateMachineNode] { state.nodes.compactMap { $0 as? ActiveStateMachineNode } }
    public var activeClipNodes: [ActiveClipNode] { state.nodes.compactMap { $0 as? ActiveClipNode } }
    public var activeTags: [ActiveTag] { state.tags }
}

/// Works out an entity's pose from a graph.
@MainActor
final class PoseEvaluator {

    private struct Plain: AnimationGraphComponent.ActiveNode {
        let id: Int
        let name: String
        let wasReset: Bool
    }

    private struct Clip {
        let definition: any AnimationDefinition
        let player: any AnimationPlayer
        var time: TimeInterval = 0
        let length: TimeInterval
    }

    private struct Machine {
        var current = 0
        var previous = -1
        var transition = -1
        var fading: (from: Int, elapsed: TimeInterval, duration: TimeInterval)?
    }

    private let graph: AnimationGraphResource
    private unowned let entity: Entity
    private let names: [String]
    private let rest: JointTransforms
    private var clips: [Int: Clip] = [:]
    private var machines: [Int: Machine] = [:]
    /// The update each node last had a part in.
    private var lastUsed: [Int: Int] = [:]
    private var update = 0
    private var poses: [Int: JointTransforms] = [:]
    private var active: [any AnimationGraphComponent.ActiveNode] = []
    private var tags: [String] = []

    init(_ graph: AnimationGraphResource, on entity: Entity) {
        self.graph = graph
        self.entity = entity
        let joints = graph.skeleton.rootJoint.all.map(\.joint)
        names = joints.map(\.name)
        rest = JointTransforms(joints.map(\.restPoseTransform))
    }

    func advance(by deltaTime: TimeInterval, _ state: AnimationGraphComponent.State) {
        update += 1
        poses = [:]
        active = []
        tags = []
        guard let root = graph.definition.root else { return }
        let pose = pose(root, deltaTime)
        state.nodes = active
        state.tags = tags.enumerated().map { .init(id: $0.offset, name: $0.element) }
        guard var component = entity.components[SkeletalPosesComponent.self], var skeletal = component.poses.default else { return }
        for (name, transform) in zip(names, pose) { skeletal[name] = transform }
        component.poses.default = skeletal
        entity.components.set(component)
    }

    private func pose(_ id: Int, _ deltaTime: TimeInterval) -> JointTransforms {
        if let known = poses[id] { return known }
        guard let node = graph.definition.nodes[id] else { return rest }
        let wasReset = lastUsed[id] != update - 1
        lastUsed[id] = update
        let pose: JointTransforms
        switch node.kind {
        case .root(let input), .ik(let input):
            active.append(Plain(id: id, name: node.name, wasReset: wasReset))
            let input = self.pose(input, deltaTime)
            if case .ik = node.kind { pose = solved(input) } else { pose = input }
        case .restPose:
            active.append(Plain(id: id, name: node.name, wasReset: wasReset))
            pose = rest
        case .clip(let speed, let loops): pose = clip(node, speed.value(on: entity), loops, wasReset, deltaTime)
        case .blend(let inputs, let weights):
            active.append(Plain(id: id, name: node.name, wasReset: wasReset))
            var result: JointTransforms?
            var total: Float = 0
            for (input, weight) in zip(inputs, weights) {
                let weight = max(weight.value(on: entity), 0)
                guard weight > 0 else { continue }
                total += weight
                let own = self.pose(input, deltaTime)
                result = result.map { .mix($0, own, weight / total) } ?? own
            }
            pose = result ?? rest
        case .blend1D(let inputs, let positions, let name):
            active.append(Plain(id: id, name: node.name, wasReset: wasReset))
            let at = GraphValue(name, on: entity)?.number ?? 0
            let above = positions.firstIndex { $0 >= at } ?? positions.count - 1
            if above == 0 || positions[above] <= at {
                pose = self.pose(inputs[above], deltaTime)
            } else {
                let span = positions[above] - positions[above - 1]
                pose = .mix(self.pose(inputs[above - 1], deltaTime), self.pose(inputs[above], deltaTime),
                            span > 0 ? (at - positions[above - 1]) / span : 1)
            }
        case .additive(let input, let addition, let weight):
            active.append(Plain(id: id, name: node.name, wasReset: wasReset))
            let base = self.pose(input, deltaTime)
            let added = JointTransforms.difference(from: rest, to: self.pose(addition, deltaTime))
            pose = .mix(base, .add(base, added), weight.value(on: entity))
        case .mask(let input, let overlay, let name, let weight):
            active.append(Plain(id: id, name: node.name, wasReset: wasReset))
            let mask = graph.skeleton.animationEvaluation.blendMasks.first { $0.name == name }?.jointWeights ?? [:]
            let base = self.pose(input, deltaTime), over = self.pose(overlay, deltaTime), weight = weight.value(on: entity)
            pose = JointTransforms(names.indices.map { .mix(base[$0], over[$0], (mask[names[$0]] ?? 0) * weight) })
        case .stateMachine(let states, let transitions): pose = machine(node, states, transitions, wasReset, deltaTime)
        }
        poses[id] = pose
        return pose
    }

    private func clip(_ node: PoseNode, _ speed: Float, _ loops: Bool, _ wasReset: Bool, _ deltaTime: TimeInterval) -> JointTransforms {
        guard let definition = graph.resources[node.id]?.definition else { return rest }
        var clip = wasReset ? nil : clips[node.id]
        if clip == nil {
            var whole = definition
            // The graph says how it repeats.
            if whole.trimDuration == .infinity { whole.trimDuration = nil }
            clip = Clip(definition: whole, player: whole.makePlayer(on: entity), length: whole.playingLength)
        } else {
            clip?.time += deltaTime * TimeInterval(speed)
        }
        guard let clip else { return rest }
        clips[node.id] = clip
        var cycle = clip.length > 0 ? clip.time / clip.length : 0
        if !loops { cycle = min(max(cycle, 0), 1) }
        active.append(AnimationGraphComponent.ActiveClipNode(id: node.id, name: node.name, wasReset: wasReset, currentCycle: Float(cycle)))
        let phase = loops ? cycle - cycle.rounded(.down) : cycle
        var pose = rest
        var output = AnimationOutput(mixer: AnimationMixer(), weight: 1, layer: 0, order: 0)
        output.capture = { [names] value, kind, entity, merge in
            guard case .joints(let id) = kind, let known = entity.pose(id)?.jointNames else { return }
            // The animation's joints are in the mesh's order; the graph's in the skeleton's.
            let places = names.map { known.firstIndex(of: $0) }
            var whole = entity.pose(id)?.jointTransforms ?? []
            for (index, place) in places.enumerated() { if let place, place < whole.count { whole[place] = pose[index] } }
            guard let joints = (merge.map { $0(whole, value, 1) } ?? value) as? JointTransforms else { return }
            for (index, place) in places.enumerated() { if let place, place < joints.count { pose[index] = joints[place] } }
        }
        clip.player.apply(at: phase * clip.length, into: output)
        return pose
    }

    private func machine(_ node: PoseNode, _ states: [PoseNode.State], _ transitions: [PoseNode.Transition],
                         _ wasReset: Bool, _ deltaTime: TimeInterval) -> JointTransforms {
        var machine = wasReset ? Machine() : machines[node.id] ?? Machine()
        if var fading = machine.fading {
            fading.elapsed += deltaTime
            machine.fading = fading.elapsed < fading.duration ? fading : nil
        }
        if !wasReset, let index = transitions.firstIndex(where: { transition in
            transition.from == machine.current && (transition.conditions ?? []).allSatisfy { $0.holds(on: entity) }
                && (transition.atEnd != true || isOver(states[machine.current].input))
        }) {
            let transition = transitions[index]
            let duration = transition.duration ?? 0
            machine.previous = machine.current
            machine.fading = duration > 0 ? (machine.current, 0, duration) : nil
            machine.current = transition.to
            machine.transition = index
        }
        machines[node.id] = machine
        active.append(AnimationGraphComponent.ActiveStateMachineNode(
            id: node.id, name: node.name, wasReset: wasReset, currentState: machine.current, previousState: machine.previous,
            lastTransition: machine.transition))
        tags += states[machine.current].tags ?? []
        guard let fading = machine.fading else { return pose(states[machine.current].input, deltaTime) }
        let from = pose(states[fading.from].input, deltaTime)
        return .mix(from, pose(states[machine.current].input, deltaTime), Float(fading.elapsed / fading.duration))
    }

    /// Whether the clips that make up a node's pose have each been through once.
    private func isOver(_ id: Int) -> Bool {
        guard let node = graph.definition.nodes[id] else { return true }
        if case .clip = node.kind {
            guard let clip = clips[id] else { return false }
            return clip.time >= clip.length
        }
        return node.inputs.filter { lastUsed[$0] == update - 1 }.allSatisfy(isOver)
    }

    private func solved(_ pose: JointTransforms) -> JointTransforms {
        guard let component = entity.components[IKComponent.self] else { return pose }
        var joints = Dictionary(zip(names, pose), uniquingKeysWith: { first, _ in first })
        for solver in component.solvers { joints = solver.solve(joints) }
        return JointTransforms(names.indices.map { joints[names[$0]] ?? pose[$0] })
    }
}

extension Scene {

    /// Poses its entities that have animation graphs.
    func advanceAnimationGraphs(by deltaTime: TimeInterval) {
        guard GraphUse.animations.isUsed else { return }
        for entity in performQuery(EntityQuery(where: .has(AnimationGraphComponent.self))) {
            guard let component = entity.components[AnimationGraphComponent.self] else { continue }
            if component.state.evaluator == nil {
                component.graph.definition.storeParameters(on: entity)
                component.state.evaluator = PoseEvaluator(component.graph, on: entity)
            }
            component.state.evaluator?.advance(by: deltaTime, component.state)
        }
    }
}

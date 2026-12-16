import Foundation
import SceneCore

/// How much a blend tree's node counts beside those blended with it, as RealityKit's `BlendWeight`.
public enum BlendWeight: Equatable, Sendable {
    case value(Float)
    /// A `Float` parameter of the entity the animation plays on.
    case parameter(_ name: String, defaultWeight: Float = 1.0)
    /// What a target holds, where it's a `Float`.
    case bindTarget(_ target: BindTarget, defaultWeight: Float = 1.0)

    @MainActor
    func value(on entity: Entity) -> Float {
        switch self {
        case .value(let value): return value
        case .parameter(let name, let otherwise):
            return entity.parameters[name, Float.self]?.value ?? otherwise
        case .bindTarget(let target, let otherwise):
            guard let (entity, kind) = target.resolve(from: entity) else { return otherwise }
            return Float.read(kind, on: entity) ?? otherwise
        }
    }
}

/// A part of a blend tree, as RealityKit's `BlendTreeNode`: an animation, or others blended.
public protocol BlendTreeNode {
    var name: String { get set }
    var weight: BlendWeight { get set }
}

/// An animation in a blend tree.
public struct BlendTreeSourceNode: BlendTreeNode {
    public var source: (any AnimationDefinition)?
    public var name: String
    public var weight: BlendWeight

    public init(source: any AnimationDefinition, name: String = "", weight: BlendWeight = .value(1.0)) {
        self.source = source
        self.name = name
        self.weight = weight
    }
}

/// Nodes blended: their average by weight, or, added, one on top of another whatever their weights.
public struct BlendTreeBlendNode: BlendTreeNode {
    public var sources: [any BlendTreeNode]
    public var name: String
    public var weight: BlendWeight
    public var isAdditive: Bool

    public init(sources: [any BlendTreeNode], name: String = "", weight: BlendWeight = .value(1.0),
                isAdditive: Bool = false) {
        self.sources = sources
        self.name = name
        self.weight = weight
        self.isAdditive = isAdditive
    }
}

/// A node that plays nothing.
public struct BlendTreeInvalidNode: BlendTreeNode {
    public var name: String
    public var weight: BlendWeight
}

/// Two nodes blended.
public func blend(_ x: any BlendTreeNode, _ y: any BlendTreeNode, name: String = "",
                  isAdditive: Bool = false) -> any BlendTreeNode {
    BlendTreeBlendNode(sources: [x, y], name: name, isAdditive: isAdditive)
}

/// Nodes blended.
public func blend(sources: [any BlendTreeNode], name: String = "", isAdditive: Bool = false) -> any BlendTreeNode {
    BlendTreeBlendNode(sources: sources, name: name, isAdditive: isAdditive)
}

/// Plays animations blended by weights that can change as it plays, as RealityKit's `BlendTreeAnimation`: its clip is
/// as long as the longest of them, and one that ends sooner counts from then on as what was there before.
public struct BlendTreeAnimation<Value: AnimatableData>: ComposedAnimation, PlayerMakingAnimation {
    public var root: any BlendTreeNode
    public var name: String
    public var isAdditive: Bool
    public var bindTarget: BindTarget
    public var blendLayer: Int32
    public var repeatMode: AnimationRepeatMode
    public var fillMode: AnimationFillMode
    public var trimStart: TimeInterval?
    public var trimEnd: TimeInterval?
    public var trimDuration: TimeInterval?
    public var offset: TimeInterval
    public var delay: TimeInterval
    public var speed: Float

    public var duration: TimeInterval { childrenLength }

    var childrenLength: TimeInterval {
        func length(_ node: any BlendTreeNode) -> TimeInterval {
            if let source = node as? BlendTreeSourceNode { return source.source?.playingLength ?? 0 }
            return (node as? BlendTreeBlendNode)?.sources.map(length).max() ?? 0
        }
        return length(root)
    }

    public init(_ root: any BlendTreeNode, name: String = "", isAdditive: Bool = false, bindTarget: BindTarget? = nil,
                blendLayer: Int32 = 0, repeatMode: AnimationRepeatMode = .none, fillMode: AnimationFillMode = [],
                trimStart: TimeInterval? = nil, trimEnd: TimeInterval? = nil, trimDuration: TimeInterval? = nil,
                offset: TimeInterval = 0, delay: TimeInterval = 0, speed: Float = 1) {
        self.root = root
        self.name = name
        self.isAdditive = isAdditive
        self.bindTarget = bindTarget ?? .implied
        self.blendLayer = blendLayer
        self.repeatMode = repeatMode
        self.fillMode = fillMode
        self.trimStart = trimStart
        self.trimEnd = trimEnd
        self.trimDuration = trimDuration
        self.offset = offset
        self.delay = delay
        self.speed = speed
    }

    @MainActor
    func makeOwnPlayer(on entity: Entity) -> any AnimationPlayer {
        guard let type = Value.self as? any Interpolable.Type else {
            return DefinitionPlayer(definition: self, sampler: nil, children: [])
        }
        return makePlayer(type, on: entity)
    }

    @MainActor
    private func makePlayer<V: Interpolable>(_ type: V.Type, on entity: Entity) -> any AnimationPlayer {
        // Every source plays the tree's target, whatever its own.
        func bound(_ node: any BlendTreeNode) -> BlendPlayer<V>.Node? {
            if let source = node as? BlendTreeSourceNode {
                guard var definition = source.source else { return nil }
                if bindTarget != .implied { definition.bindTarget = bindTarget }
                return .source(definition, definition.makePlayer(on: entity), source.weight)
            }
            guard let node = node as? BlendTreeBlendNode else { return nil }
            return .blend(node.sources.compactMap(bound), node.weight, isAdditive: node.isAdditive)
        }
        let target = bind(V.self, bindTarget, on: entity)
        return BlendPlayer<V>(definition: self, root: bound(root), entity: entity, target: target, isAdditive: isAdditive)
    }
}

/// Plays a blend tree's sources, blending what each gives.
@MainActor
struct BlendPlayer<V: Interpolable>: AnimationPlayer {

    indirect enum Node {
        case source(any AnimationDefinition, any AnimationPlayer, BlendWeight)
        case blend([Node], BlendWeight, isAdditive: Bool)

        var weight: BlendWeight {
            switch self {
            case .source(_, _, let weight): weight
            case .blend(_, let weight, _): weight
            }
        }
    }

    let definition: any AnimationDefinition
    let root: Node?
    let entity: Entity
    /// What the tree plays and what it held before; nil for a tree without a target of its own that can be found.
    let target: (entity: Entity, kind: ResolvedBindTarget, base: V)?
    let isAdditive: Bool

    func apply(at time: TimeInterval, into output: AnimationOutput) {
        guard let clip = definition.clipTime(at: time, isReversed: output.isReversed)?.shown, let root, let target else { return }
        guard var value = value(of: root, at: clip, output, target) else { return }
        if isAdditive { value = V.add(target.base, value) }
        output.write(value, to: target.kind, on: target.entity)
    }

    private func value(of node: Node, at time: TimeInterval, _ output: AnimationOutput,
                       _ target: (entity: Entity, kind: ResolvedBindTarget, base: V)) -> V? {
        switch node {
        case .source(let definition, let player, _):
            if time > definition.playingLength, !definition.fillMode.contains(.forwards) { return target.base }
            var captured: V?
            var capturing = output
            capturing.capture = { value, _, _, merge in
                let own = merge.map { $0(captured ?? target.base, value, 1) } ?? value
                captured = own as? V
            }
            player.apply(at: time, into: capturing)
            return captured ?? target.base
        case .blend(let nodes, _, let isAdditive):
            var result: V?
            var total: Float = 0
            for node in nodes {
                let weight = isAdditive ? 1 : max(node.weight.value(on: entity), 0)
                guard weight > 0, let value = value(of: node, at: time, output, target) else { continue }
                total += weight
                guard let sum = result else { result = value; continue }
                result = isAdditive ? V.add(sum, value) : V.mix(sum, value, weight / total)
            }
            return result
        }
    }

    func playbackChanged(_ change: PlaybackChange, _ controller: AnimationPlaybackController) {
        func tell(_ node: Node) {
            switch node {
            case .source(_, let player, _): player.playbackChanged(change, controller)
            case .blend(let nodes, _, _): nodes.forEach(tell)
            }
        }
        if let root { tell(root) }
    }
}

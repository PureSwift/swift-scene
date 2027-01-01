import Foundation
import SceneCore
import SceneGraph

/// How a morpher blends its targets, as SceneKit's.
public enum SCNMorpherCalculationMode: Int, Sendable {
    /// (1 - w0 - w1 - …) × base + w0 × target 0 + w1 × target 1 + …
    case normalized = 0
    /// Base + w0 × target 0 + w1 × target 1 + …
    case additive = 1
}

/// Blends a node's geometry with others, its targets, by weights, as SceneKit's `SCNMorpher`.
///
/// Positions, normals and tangents blend; a target without normals or tangents leaves the base's. A target with another
/// number of vertices does nothing. Setting a weight inside an animating `SCNTransaction` moves it there over the
/// transaction's duration, while it reads back what was set; setting `weights` happens at once. Both are as in SceneKit.
public final class SCNMorpher: NSObject {

    /// Geometries with the base's vertices, moved.
    public var targets: [SCNGeometry] = [] {
        didSet { extendWeights() }
    }

    public var calculationMode = SCNMorpherCalculationMode.normalized

    /// Whether normals are worked out from the blended vertices, those of the triangles that share each one averaged by
    /// their areas, rather than blended.
    public var unifiesNormals = false

    /// The weights as set, and as drawn.
    private var modelWeights: [Float] = []

    private(set) var drawnWeights: [Float] = []

    private var animations: [Int: WeightAnimation] = [:]

    private struct WeightAnimation {
        let from: Float
        let to: Float
        let duration: TimeInterval
        let frames: [SCNTransaction.Frame]
        var elapsed: TimeInterval = 0

        /// Lets the transactions it kept waiting go on, innermost first.
        func end() {
            frames.reversed().forEach { $0.release() }
        }
    }

    public override init() {
        super.init()
    }

    deinit {
        animations.values.forEach { $0.end() }
    }

    // MARK: Weights

    /// Each target's weight, 0 to begin with.
    public var weights: [NSNumber] {
        get { modelWeights.map { NSNumber(value: $0) } }
        set {
            let ended = animations.values
            animations = [:]
            modelWeights = newValue.map(\.floatValue)
            drawnWeights = modelWeights
            extendWeights()
            ended.forEach { $0.end() }
        }
    }

    /// Gives every target a weight. Ones left from more targets stay, as in SceneKit.
    private func extendWeights() {
        let missing = targets.count - modelWeights.count
        guard missing > 0 else { return }
        modelWeights += Array(repeating: 0, count: missing)
        drawnWeights += Array(repeating: 0, count: missing)
    }

    /// Does nothing for a target there isn't.
    public func setWeight(_ weight: CGFloat, forTargetAt targetIndex: Int) {
        guard modelWeights.indices.contains(targetIndex) else { return }
        let replaced = animations.removeValue(forKey: targetIndex)
        modelWeights[targetIndex] = Float(weight)
        if let (duration, frames) = SCNTransaction.animation() {
            animations[targetIndex] = WeightAnimation(from: drawnWeights[targetIndex], to: Float(weight), duration: duration, frames: frames)
        } else {
            drawnWeights[targetIndex] = Float(weight)
        }
        replaced?.end()
    }

    /// 0 for a target there isn't.
    public func weight(forTargetAt targetIndex: Int) -> CGFloat {
        modelWeights.indices.contains(targetIndex) ? CGFloat(modelWeights[targetIndex]) : 0
    }

    /// Sets the weight of the first target with a name.
    public func setWeight(_ weight: CGFloat, forTargetNamed targetName: String) {
        guard let index = targets.firstIndex(where: { $0.name == targetName }) else { return }
        setWeight(weight, forTargetAt: index)
    }

    public func weight(forTargetNamed targetName: String) -> CGFloat {
        targets.firstIndex { $0.name == targetName }.map(weight(forTargetAt:)) ?? 0
    }

    /// Draws with other weights than those set, as an animation from a file does.
    func draw(weights: [Float]) {
        for (index, weight) in zip(drawnWeights.indices, weights) where animations[index] == nil {
            drawnWeights[index] = weight
        }
    }

    /// Moves its transaction animations on by `seconds`.
    func advance(by seconds: TimeInterval) {
        guard !animations.isEmpty else { return }
        for (index, animation) in animations {
            var animation = animation
            animation.elapsed += seconds
            let t = Float(min(animation.elapsed / animation.duration, 1))
            drawnWeights[index] = t >= 1 ? animation.to : animation.from + (animation.to - animation.from) * t
            animations[index] = t >= 1 ? nil : animation
            if t >= 1 { animation.end() }
        }
    }

    // MARK: Copies

    /// A morpher for a copy of its node, with the same targets and weights of its own.
    func duplicate() -> SCNMorpher {
        copy(weights: modelWeights)
    }

    /// The morpher of its node's presentation: its weights are those drawn now.
    func presented() -> SCNMorpher {
        copy(weights: drawnWeights)
    }

    private func copy(weights: [Float]) -> SCNMorpher {
        let copy = SCNMorpher()
        copy.targets = targets
        copy.calculationMode = calculationMode
        copy.unifiesNormals = unifiesNormals
        copy.modelWeights = weights
        copy.drawnWeights = weights
        return copy
    }
}

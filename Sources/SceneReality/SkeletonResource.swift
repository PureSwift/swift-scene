import SceneCore

/// A skeleton of its own, apart from any mesh, as RealityKit's `SkeletonResource`: what animations are converted and
/// retargeted by.
public final class SkeletonResource: Resource, @unchecked Sendable {

    /// Gathers a joint's children.
    @resultBuilder
    public struct JointBuilder {
        public static func buildExpression(_ expression: Joint) -> [Joint] { [expression] }
        public static func buildExpression(_ expression: [Joint]) -> [Joint] { expression }
        public static func buildBlock(_ children: [Joint]...) -> [Joint] { children.flatMap { $0 } }
    }

    /// A joint and those that hang from it.
    public struct Joint: Identifiable, Sendable {
        public typealias ID = String

        public let name: String

        /// Where it's at rest, in its parent's space.
        public var restPoseTransform: Transform
        public let children: [Joint]

        public var id: String { name }

        /// Throws when two joints at or below it have the same name.
        public init(_ name: String, restPoseTransform: Transform = .identity,
                    @JointBuilder children: () throws -> [Joint] = { [] }) throws {
            try self.init(name, restPoseTransform, try children())
        }

        init(_ name: String, _ restPoseTransform: Transform, _ children: [Joint]) throws {
            self.name = name
            self.restPoseTransform = restPoseTransform
            self.children = children
            let names = all.map(\.joint.name)
            guard Set(names).count == names.count else { throw IKError.duplicateJointNames }
        }

        /// It and those below it, each after the one it hangs from, whose place in the list it's given with.
        var all: [(joint: Joint, parent: Int?)] {
            var found: [(Joint, Int?)] = []
            func add(_ joint: Joint, _ parent: Int?) {
                let index = found.count
                found.append((joint, parent))
                for child in joint.children { add(child, index) }
            }
            add(self, nil)
            return found
        }
    }

    /// How much of an animation each joint takes, by name.
    public struct BlendMask: Identifiable, Sendable {
        public typealias ID = String

        public let name: String
        public var jointWeights: [String: Float]

        public var id: String { name }

        public init(name: String, jointWeights: [String: Float]) {
            self.name = name
            self.jointWeights = jointWeights
        }
    }

    /// What the skeleton's animations may use.
    public struct AnimationEvaluation: Sendable {
        public let ikResources: [IKResource]
        public let blendMasks: [BlendMask]

        public init(ikResources: [IKResource] = [], blendMasks: [BlendMask] = []) {
            self.ikResources = ikResources
            self.blendMasks = blendMasks
        }
    }

    public let name: String
    public let rootJoint: Joint
    public let animationEvaluation: AnimationEvaluation

    public init(named name: String, rootJoint: Joint, animationEvaluation: AnimationEvaluation = .init()) throws {
        self.name = name
        self.rootJoint = rootJoint
        self.animationEvaluation = animationEvaluation
    }

    /// A mesh's skeleton, which must have one joint all the others hang from.
    public convenience init(from skeleton: MeshResource.Skeleton) throws {
        let roots = skeleton.joints.indices.filter { skeleton.joints[$0].parentIndex == nil }
        guard let root = roots.first else { throw IKError.emptySkeleton }
        guard roots.count == 1 else { throw SkeletonError.severalRootJoints(roots.map { skeleton.joints[$0].name }) }
        func joint(_ index: Int) throws -> Joint {
            let below = skeleton.joints.indices.filter { skeleton.joints[$0].parentIndex == index }
            return try Joint(skeleton.joints[index].name, skeleton.joints[index].restPoseTransform, below.map(joint))
        }
        try self.init(named: skeleton.id, rootJoint: try joint(root))
    }

    /// Where its joints rest, by name.
    var restPose: [String: Transform] {
        Dictionary(rootJoint.all.map { ($0.joint.name, $0.joint.restPoseTransform) }, uniquingKeysWith: { first, _ in first })
    }
}

/// Why a skeleton, or a match of two, couldn't be made.
enum SkeletonError: Error, Equatable {
    case severalRootJoints([String])
    /// These parts of a body weren't found in one of the skeletons.
    case unmatchedJoints([String])
    case noSkeleton
}

/// Which joints of one skeleton play which of another's, as RealityKit's `RetargetingConfiguration`.
public class RetargetingConfiguration: @unchecked Sendable {

    public let sourceSkeleton: SkeletonResource
    public let targetSkeleton: SkeletonResource

    /// Source joints by the target joints they turn.
    let matches: [String: String]
    /// What each target joint is turned by besides.
    let offsets: [String: Quaternion]
    /// What turns each skeleton to face the same way.
    let sourceTransform: Transform
    let targetTransform: Transform

    private init(_ source: SkeletonResource, _ sourceTransform: Transform, _ target: SkeletonResource,
                 _ targetTransform: Transform, _ offsets: [String: Quaternion], body: BodyPlan) throws {
        let sourceParts = body.parts(of: source), targetParts = body.parts(of: target)
        let missing = body.needed.filter { sourceParts[$0] == nil || targetParts[$0] == nil }
        guard missing.isEmpty else { throw SkeletonError.unmatchedJoints(missing) }
        var matches: [String: String] = [:]
        let sourceNames = Set(source.rootJoint.all.map(\.joint.name))
        for (joint, _) in target.rootJoint.all where sourceNames.contains(joint.name) { matches[joint.name] = joint.name }
        for (part, joint) in targetParts { if let match = sourceParts[part] { matches[joint] = match } }
        sourceSkeleton = source
        targetSkeleton = target
        self.matches = matches
        self.offsets = offsets
        self.sourceTransform = sourceTransform
        self.targetTransform = targetTransform
    }

    /// Matches the joints of two bodies with two legs by what they're called.
    public static func automatchBiped(_ sourceSkeleton: SkeletonResource, to targetSkeleton: SkeletonResource,
                                      jointOffsets: [String: Quaternion] = [:]) throws -> RetargetingConfiguration {
        try automatchBiped(sourceSkeleton, sourceTransform: .identity, to: targetSkeleton, targetTransform: .identity,
                           jointOffsets: jointOffsets)
    }

    /// Matches them, each skeleton turned first so that both stand and face alike.
    public static func automatchBiped(_ sourceSkeleton: SkeletonResource, sourceTransform: Transform = .identity,
                                      to targetSkeleton: SkeletonResource, targetTransform: Transform = .identity,
                                      jointOffsets: [String: Quaternion] = [:]) throws -> RetargetingConfiguration {
        try RetargetingConfiguration(sourceSkeleton, sourceTransform, targetSkeleton, targetTransform, jointOffsets,
                                     body: .biped)
    }

    /// Matches the joints of two bodies with four legs by what they're called.
    public static func automatchQuadruped(_ sourceSkeleton: SkeletonResource, sourceTransform: Transform = .identity,
                                          to targetSkeleton: SkeletonResource, targetTransform: Transform = .identity,
                                          jointOffsets: [String: Quaternion] = [:]) throws -> RetargetingConfiguration {
        try RetargetingConfiguration(sourceSkeleton, sourceTransform, targetSkeleton, targetTransform, jointOffsets,
                                     body: .quadruped)
    }

    /// The parts of a body, by the names skeletons commonly give them.
    struct BodyPlan {
        /// A part, and the words any one of which names it, likeliest first.
        let words: [(part: String, names: [String], isPaired: Bool)]
        /// Parts both skeletons must have.
        let needed: [String]

        static let biped = BodyPlan(words: [
            ("hips", ["hips", "pelvis", "hip"], false), ("chest", ["upperchest", "chest", "spine3", "spine2"], false),
            ("spine", ["spine", "spine1"], false), ("neck", ["neck", "neck1"], false), ("head", ["head"], false),
            ("shoulder", ["shoulder", "clavicle", "collar"], true),
            ("upperArm", ["upperarm", "uparm", "arm"], true), ("lowerArm", ["lowerarm", "forearm", "elbow"], true),
            ("hand", ["hand", "wrist"], true),
            ("upperLeg", ["upperleg", "upleg", "thigh"], true), ("lowerLeg", ["lowerleg", "calf", "shin", "knee", "leg"], true),
            ("foot", ["foot", "ankle"], true), ("toes", ["toes", "toebase", "toe", "ball"], true),
        ], needed: ["hips", "left.upperLeg", "right.upperLeg", "left.lowerLeg", "right.lowerLeg",
                    "left.upperArm", "right.upperArm"])

        static let quadruped = BodyPlan(words: [
            ("hips", ["hips", "pelvis", "hip"], false), ("chest", ["upperchest", "chest", "spine3", "spine2"], false),
            ("spine", ["spine", "spine1"], false), ("neck", ["neck", "neck1"], false), ("head", ["head"], false),
            ("tail", ["tail", "tail1"], false),
            ("upperFrontLeg", ["frontupperleg", "frontthigh", "frontupleg", "upperarm", "arm"], true),
            ("lowerFrontLeg", ["frontlowerleg", "frontcalf", "frontleg", "lowerarm", "forearm"], true),
            ("frontFoot", ["frontfoot", "frontpaw", "hand"], true),
            ("upperHindLeg", ["hindupperleg", "hindthigh", "rearupperleg", "backupperleg", "upperleg", "thigh", "upleg"], true),
            ("lowerHindLeg", ["hindlowerleg", "hindcalf", "hindleg", "rearlowerleg", "backlowerleg", "lowerleg", "calf", "leg"], true),
            ("hindFoot", ["hindfoot", "hindpaw", "rearfoot", "backfoot", "foot", "paw"], true),
        ], needed: ["hips", "left.upperFrontLeg", "right.upperFrontLeg", "left.upperHindLeg", "right.upperHindLeg"])

        /// The joints that are each part of the body; a paired part is told by its side too.
        func parts(of skeleton: SkeletonResource) -> [String: String] {
            let joints = skeleton.rootJoint.all.map { ($0.joint.name, BodyPlan.simplified($0.joint.name)) }
            var parts: [String: String] = [:]
            for (part, names, isPaired) in words {
                for side in isPaired ? ["left", "right"] : [""] {
                    for name in names {
                        guard let found = joints.first(where: { $0.1.side == side && $0.1.word == name }) else { continue }
                        parts[isPaired ? "\(side).\(part)" : part] = found.0
                        break
                    }
                }
            }
            return parts
        }

        /// A joint's name without its path, rig's prefix, case, side or punctuation, and the side it told.
        static func simplified(_ name: String) -> (word: String, side: String) {
            var last = name.split(separator: "/").last.map(String.init) ?? name
            last = last.split(separator: ":").last.map(String.init) ?? last
            var words = last.split { !$0.isLetter && !$0.isNumber }.map { $0.lowercased() }
            var side = ""
            // A side is a word of its own, or begins or ends the name.
            for (mark, named) in [("left", "left"), ("right", "right"), ("l", "left"), ("r", "right")] {
                if let index = words.firstIndex(of: mark) {
                    words.remove(at: index)
                    side = named
                    break
                }
            }
            var word = words.filter { !["mixamorig", "bip01", "bip001", "def", "jnt", "joint", "bone"].contains($0) }.joined()
            if side.isEmpty {
                for named in ["left", "right"] where word.hasPrefix(named) || word.hasSuffix(named) {
                    side = named
                    word = word.hasPrefix(named) ? String(word.dropFirst(named.count)) : String(word.dropLast(named.count))
                }
            }
            // "spine_01" and "spine1" are the same.
            if let digit = word.firstIndex(where: \.isNumber), let number = Int(word[digit...]) {
                word = String(word[..<digit]) + String(number)
            }
            return (word, side)
        }
    }
}

// MARK: - Converting animations

public extension SampledAnimation where Value == JointTransforms {

    /// What `processAndCreateAnimation` does to a skeleton's animation.
    struct SkeletalAnimationOperation {

        /// Which of a joint's movements move the whole entity.
        public struct RootMotionOptions: OptionSet, Hashable, Sendable {
            public let rawValue: UInt16

            public init(rawValue: UInt16) { self.rawValue = rawValue }

            public static let translationX = RootMotionOptions(rawValue: 1 << 0)
            public static let translationY = RootMotionOptions(rawValue: 1 << 1)
            public static let translationZ = RootMotionOptions(rawValue: 1 << 2)
            public static let rotationX = RootMotionOptions(rawValue: 1 << 3)
            public static let rotationY = RootMotionOptions(rawValue: 1 << 4)
            public static let rotationZ = RootMotionOptions(rawValue: 1 << 5)
            public static let translationXZ: RootMotionOptions = [.translationX, .translationZ]
            public static let extractAll: RootMotionOptions = [.translationX, .translationY, .translationZ,
                                                               .rotationX, .rotationY, .rotationZ]
        }

        enum Kind {
            case extractRootMotion(String, RootMotionOptions, Transform?)
            case additiveToFirstSample
            case additiveToRestPose
            case additive(SampledAnimation<JointTransforms>?)
            case remove(String)
        }

        let kind: Kind

        /// Takes a joint's movement away from it and gives it to the entity the animation plays on. The joint stays
        /// where its first sample has it, or at `lockPosition`.
        public static func extractRootMotion(jointName: String, options: RootMotionOptions = .translationXZ,
                                             lockPosition: Transform? = nil) -> SkeletalAnimationOperation {
            SkeletalAnimationOperation(kind: .extractRootMotion(jointName, options, lockPosition))
        }

        /// Makes it what's added to its first sample.
        public static func convertToAdditiveUsingFirstSample() -> SkeletalAnimationOperation {
            SkeletalAnimationOperation(kind: .additiveToFirstSample)
        }

        /// Makes it what's added to the skeleton at rest.
        public static func convertToAdditiveUsingRestPose() -> SkeletalAnimationOperation {
            SkeletalAnimationOperation(kind: .additiveToRestPose)
        }

        /// Makes it what's added to another animation, sample by sample.
        @MainActor
        public static func convertToAdditive(baseAnimation: AnimationResource) -> SkeletalAnimationOperation {
            SkeletalAnimationOperation(kind: .additive(baseAnimation.definition as? SampledAnimation<JointTransforms>))
        }

        /// Leaves a joint out of it.
        public static func removeAnimation(for jointName: String) -> SkeletalAnimationOperation {
            SkeletalAnimationOperation(kind: .remove(jointName))
        }
    }

    /// The animation with operations done to it in order. A skeleton is needed for its rest pose, and to name the joints
    /// of an animation that doesn't.
    func processAndCreateAnimation(for skeleton: SkeletonResource? = nil, operations: [SkeletalAnimationOperation],
                                   name: String = "") throws -> any AnimationDefinition {
        var animation = self
        if !name.isEmpty { animation.name = name }
        if animation.jointNames.isEmpty, let skeleton { animation.jointNames = skeleton.rootJoint.all.map(\.joint.name) }
        var motions: [SampledAnimation<Transform>] = []
        for operation in operations {
            switch operation.kind {
            case .remove(let joint):
                guard let index = animation.jointNames.firstIndex(of: joint) else { continue }
                animation.jointNames.remove(at: index)
                animation.frames = animation.frames.map { frame in
                    JointTransforms(frame.enumerated().filter { $0.offset != index }.map(\.element))
                }
            case .additiveToFirstSample:
                animation.makeAdditive { [first = animation.frames.first] _ in first }
            case .additiveToRestPose:
                guard let rest = skeleton?.restPose else { throw SkeletonError.noSkeleton }
                let pose = JointTransforms(animation.jointNames.map { rest[$0] ?? .identity })
                animation.makeAdditive { _ in pose }
            case .additive(let base):
                guard let base, !base.frames.isEmpty else { continue }
                let names = animation.jointNames
                let places = names.map { base.jointNames.firstIndex(of: $0) }
                animation.makeAdditive { index in
                    let frame = base.frames[min(index, base.frames.count - 1)]
                    guard !names.isEmpty, !base.jointNames.isEmpty else { return frame }
                    return JointTransforms(places.map { place in
                        place.flatMap { $0 < frame.count ? frame[$0] : nil } ?? .identity
                    })
                }
            case .extractRootMotion(let joint, let options, let lock):
                guard let index = animation.jointNames.firstIndex(of: joint) else { continue }
                motions.append(animation.extractMotion(ofJointAt: index, options, lockedAt: lock))
            }
        }
        guard !motions.isEmpty else { return animation }
        return AnimationGroup(group: [animation] + motions, name: animation.name)
    }

    /// The animation as another skeleton plays it, with operations then done to it in order.
    func processAndCreateAnimation(retargeting config: RetargetingConfiguration,
                                   operations: [SkeletalAnimationOperation] = [],
                                   name: String = "") throws -> any AnimationDefinition {
        try config.retargeted(self).processAndCreateAnimation(for: config.targetSkeleton, operations: operations, name: name)
    }

    private mutating func makeAdditive(to base: (Int) -> JointTransforms?) {
        frames = frames.enumerated().map { index, frame in
            base(index).map { JointTransforms.difference(from: $0, to: frame) } ?? frame
        }
        isAdditive = true
    }

    /// Takes a joint's movement from it: what's given back moves what holds it as the joint was moved.
    private mutating func extractMotion(ofJointAt index: Int, _ options: SkeletalAnimationOperation.RootMotionOptions,
                                        lockedAt lock: Transform?) -> SampledAnimation<Transform> {
        let first = frames.first.flatMap { index < $0.count ? $0[index] : nil } ?? .identity
        var moves: [Transform] = []
        for frame in frames.indices where index < frames[frame].count {
            let place = frames[frame][index]
            var moved = place.translation - first.translation
            if !options.contains(.translationX) { moved.x = 0 }
            if !options.contains(.translationY) { moved.y = 0 }
            if !options.contains(.translationZ) { moved.z = 0 }
            var turned = (place.rotation * first.rotation.inverse).normalized.turnVector
            if !options.contains(.rotationX) { turned.x = 0 }
            if !options.contains(.rotationY) { turned.y = 0 }
            if !options.contains(.rotationZ) { turned.z = 0 }
            let turn = Quaternion(turnVector: turned)
            var left = place
            left.translation = turn.inverse.act(place.translation - moved)
            left.rotation = (turn.inverse * place.rotation).normalized
            if let lock {
                if options.contains(.translationX) { left.translation.x = lock.translation.x }
                if options.contains(.translationY) { left.translation.y = lock.translation.y }
                if options.contains(.translationZ) { left.translation.z = lock.translation.z }
            }
            frames[frame][index] = left
            moves.append(Transform(scale: .one, rotation: turn, translation: moved))
        }
        return SampledAnimation<Transform>(frames: moves, name: name, tweenMode: tweenMode, frameInterval: frameInterval,
                                           bindTarget: .rootMotion, blendLayer: blendLayer, repeatMode: repeatMode,
                                           fillMode: fillMode, trimStart: trimStart, trimEnd: trimEnd,
                                           trimDuration: trimDuration, offset: offset, delay: delay, speed: speed)
    }
}

extension RetargetingConfiguration {

    /// Turns each matched joint of the target as far from its rest as its source is turned from its own, and moves the
    /// target's root as far for its size as the source's moved.
    func retargeted(_ animation: SampledAnimation<JointTransforms>) -> SampledAnimation<JointTransforms> {
        let source = sourceSkeleton.rootJoint.all, target = targetSkeleton.rootJoint.all
        let names = animation.jointNames.isEmpty ? source.map(\.joint.name) : animation.jointNames
        let columns = Dictionary(names.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
        let sourceIndices = Dictionary(source.enumerated().map { ($1.joint.name, $0) }, uniquingKeysWith: { first, _ in first })

        func places(_ joints: [(joint: SkeletonResource.Joint, parent: Int?)], under root: Transform,
                    _ local: (Int) -> Transform) -> [Transform] {
            var places: [Transform] = []
            for (index, joint) in joints.enumerated() {
                let above = joint.parent.map { places[$0] } ?? root
                let own = local(index)
                places.append(Transform(scale: .one, rotation: (above.rotation * own.rotation).normalized,
                                        translation: above.translation + above.rotation.act(own.translation)))
            }
            return places
        }
        let sourceRest = places(source, under: sourceTransform) { source[$0].joint.restPoseTransform }
        let targetRest = places(target, under: targetTransform) { target[$0].joint.restPoseTransform }

        // The joint that carries the body: the first that's matched.
        let carrier = target.indices.first { matches[target[$0].joint.name] != nil }
        let carried = carrier.flatMap { matches[target[$0].joint.name] }.flatMap { sourceIndices[$0] }
        var size: Float = 1
        if let carrier, let carried {
            func reach(_ places: [Transform], _ from: Int) -> Float {
                places.map { ($0.translation - places[from].translation).length }.max() ?? 0
            }
            let was = reach(sourceRest, carried)
            if was > 1e-5 { size = reach(targetRest, carrier) / was }
        }

        var result = animation
        result.jointNames = target.map(\.joint.name)
        result.frames = animation.frames.map { frame in
            let moved = places(source, under: sourceTransform) { index in
                let joint = source[index].joint
                guard let column = columns[joint.name], column < frame.count else { return joint.restPoseTransform }
                return frame[column]
            }
            var placed: [Quaternion] = []
            var locals: [Transform] = []
            for (index, joint) in target.enumerated() {
                let above = joint.parent.map { placed[$0] } ?? targetTransform.rotation
                var local = joint.joint.restPoseTransform
                if let from = matches[joint.joint.name].flatMap({ sourceIndices[$0] }) {
                    let turn = (moved[from].rotation * sourceRest[from].rotation.inverse).normalized
                    var wanted = (turn * targetRest[index].rotation).normalized
                    if let offset = offsets[joint.joint.name] { wanted = (wanted * offset).normalized }
                    local.rotation = (above.inverse * wanted).normalized
                    if index == carrier {
                        local.translation += above.inverse.act(moved[from].translation - sourceRest[from].translation) * size
                    }
                }
                placed.append((above * local.rotation).normalized)
                locals.append(local)
            }
            return JointTransforms(locals)
        }
        return result
    }
}

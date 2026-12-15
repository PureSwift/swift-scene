import SceneCore

/// How a skeleton's joints are to be turned to meet demands on where some of them are, as RealityKit's `IKRig`.
public struct IKRig: Sendable {

    /// The most times each constraint is worked towards a frame.
    public var maxIterations = 120

    /// How strongly joints keep to the pose they're animated in, times each one's own weight.
    public var globalFkWeight: Float = 1

    /// How strongly joints keep to their limits, times each one's own weight.
    public var globalLimitsWeight: Float = 1

    public var joints: JointCollection
    public var constraints: ConstraintsCollection = []

    var name: String

    /// The joints of a mesh's skeleton, resting as it does.
    public init(for skeleton: MeshResource.Skeleton) throws {
        let names = skeleton.joints.map(\.name)
        guard !names.isEmpty else { throw IKError.emptySkeleton }
        guard Set(names).count == names.count else { throw IKError.duplicateJointNames }
        name = skeleton.id
        joints = JointCollection(skeleton.joints.map { joint in
            Joint(name: joint.name, parentID: joint.parentIndex.map { Joint.ID(names[$0]) },
                  restTransform: joint.restPoseTransform)
        })
    }

    /// The joints at and below one.
    public init(named name: String, rootJoint: SkeletonResource.Joint) throws {
        self.name = name
        var all: [Joint] = []
        func add(_ joint: SkeletonResource.Joint, below parent: Joint.ID?) {
            let made = Joint(name: joint.name, parentID: parent, restTransform: joint.restPoseTransform)
            all.append(made)
            for child in joint.children { add(child, below: made.id) }
        }
        add(rootJoint, below: nil)
        guard Set(all.map(\.name)).count == all.count else { throw IKError.duplicateJointNames }
        joints = JointCollection(all)
    }

    /// A joint the solver can turn.
    public struct Joint: Identifiable, Sendable {

        public struct ID: Hashable, Sendable {
            let name: String

            init(_ name: String) { self.name = name }
        }

        /// How far a joint turns from rest, about each of its axes in radians.
        public struct LimitsDefinition: Sendable {

            public enum Axis: Hashable, Sendable {
                case x, y, z
            }

            public var weight: Float

            /// The axis along its bone, about which it twists; it bends about the other two.
            public var boneAxis: Axis
            public var minimumAngles: SIMD3<Float>
            public var maximumAngles: SIMD3<Float>

            public init(weight: Float = 1.0, boneAxis: Axis = .x,
                        minimumAngles: SIMD3<Float> = [-2.0 * .pi, -2.0 * .pi, -2.0 * .pi],
                        maximumAngles: SIMD3<Float> = [2.0 * .pi, 2.0 * .pi, 2.0 * .pi]) {
                self.weight = weight
                self.boneAxis = boneAxis
                self.minimumAngles = minimumAngles
                self.maximumAngles = maximumAngles
            }
        }

        public let name: String
        public var parentID: ID?

        /// Where it's at rest, in its parent's space.
        public var restTransform: Transform

        /// Whether the solver may turn it.
        public var active = true

        /// How strongly it keeps to the pose it's animated in, about each of its axes.
        public var fkWeightPerAxis: SIMD3<Float> = [1, 1, 1]

        /// How unwillingly it turns about each of its axes: 0 for freely.
        public var rotationStiffness: SIMD3<Float> = [0, 0, 0]

        public var limits: LimitsDefinition?

        public var id: ID { ID(name) }

        public init(name: String, parentID: ID? = nil, restTransform: Transform = .identity) {
            self.name = name
            self.parentID = parentID
            self.restTransform = restTransform
        }
    }

    /// A demand on where a joint is or how it's turned.
    public struct Constraint: Identifiable, Sendable {

        public struct ID: Hashable, Sendable {
            let name: String

            init(_ name: String) { self.name = name }
        }

        /// A demand on where a joint is.
        public struct IKPositionDemand: Sendable {

            public enum Mode: Hashable, Sendable {
                /// It's to be at its target.
                case reach
                /// It's to bend toward its target, as a knee or an elbow does.
                case poleVector
            }

            public var mode: Mode = .reach

            /// How many of the joints above it may turn for it.
            public var influenceDepthMaxJointCount = Int.max

            /// How much it matters along each axis of the skeleton's space.
            public var weight: SIMD3<Float> = [1, 1, 1]

            public init() {}
        }

        /// A demand on how a joint is turned.
        public struct IKOrientationDemand: Sendable {

            public enum Mode: Sendable {
                /// It's to be turned as its target is.
                case orientation
                /// An axis of it is to look at a point, turned from how it's animated.
                case additiveLookAt(targetAxis: SIMD3<Float>)
                /// An axis of it is to look at a point, turned from how it rests.
                case absoluteLookAt(targetAxis: SIMD3<Float>)
            }

            public var mode: Mode = .orientation

            /// How many of the joints above it may turn for it.
            public var influenceDepthMaxJointCount = Int.max

            /// How much it matters about each axis.
            public var weight: SIMD3<Float> = [1, 1, 1]

            public init() {}
        }

        public var name: String
        public var jointName: String

        /// The place, in the joint's space, that's to meet the demands.
        public var offset: Transform = .identity
        public var positionDemand: IKPositionDemand?
        public var orientationDemand: IKOrientationDemand?

        public var id: ID { ID(name) }

        init(_ name: String, _ jointName: String, position: SIMD3<Float>? = nil, orientation: SIMD3<Float>? = nil,
             mode: IKOrientationDemand.Mode = .orientation) {
            self.name = name
            self.jointName = jointName
            if let position {
                var demand = IKPositionDemand()
                demand.weight = position
                positionDemand = demand
            }
            if let orientation {
                var demand = IKOrientationDemand()
                demand.weight = orientation
                demand.mode = mode
                orientationDemand = demand
            }
        }

        /// A joint's place.
        public static func point(named name: String, on jointName: String,
                                 positionWeight: SIMD3<Float> = [1, 1, 1]) -> Constraint {
            Constraint(name, jointName, position: positionWeight)
        }

        /// A joint's turn.
        public static func orient(named name: String, on jointName: String,
                                  orientationWeight: SIMD3<Float> = [1, 1, 1]) -> Constraint {
            Constraint(name, jointName, orientation: orientationWeight)
        }

        /// Both, as though the target held the joint.
        public static func parent(named name: String, on jointName: String, positionWeight: SIMD3<Float> = [1, 1, 1],
                                  orientationWeight: SIMD3<Float> = [1, 1, 1]) -> Constraint {
            Constraint(name, jointName, position: positionWeight, orientation: orientationWeight)
        }

        public static func lookAtAdditive(named name: String, on jointName: String,
                                          lookingAlong targetAxis: SIMD3<Float>,
                                          orientationWeight: SIMD3<Float> = [1, 1, 1]) -> Constraint {
            Constraint(name, jointName, orientation: orientationWeight, mode: .additiveLookAt(targetAxis: targetAxis))
        }

        public static func lookAtAbsolute(named name: String, on jointName: String,
                                          lookingAlong targetAxis: SIMD3<Float>,
                                          orientationWeight: SIMD3<Float> = [1, 1, 1]) -> Constraint {
            Constraint(name, jointName, orientation: orientationWeight, mode: .absoluteLookAt(targetAxis: targetAxis))
        }
    }

    /// A rig's joints, each with a name of its own.
    public struct JointCollection: Sendable, Collection {
        public typealias Element = Joint
        public typealias Index = Int

        public struct Iterator: IteratorProtocol {
            var elements: IndexingIterator<[Joint]>

            public mutating func next() -> Element? { elements.next() }
        }

        private var elements: [Joint] = []

        init(_ elements: [Element]) {
            for element in elements where !contains(element.id) { self.elements.append(element) }
        }

        public var count: Int { elements.count }
        public var isEmpty: Bool { elements.isEmpty }
        public var startIndex: Index { 0 }
        public var endIndex: Index { elements.count }
        public func index(after index: Index) -> Index { index + 1 }
        public func makeIterator() -> Iterator { Iterator(elements: elements.makeIterator()) }

        public subscript(position: Index) -> Element {
            get { elements[position] }
            set { elements[position] = newValue }
        }

        /// Setting one that isn't in it, or nil, does nothing.
        public subscript(id: Element.ID) -> Element? {
            get { elements.first { $0.id == id } }
            set { if let newValue, newValue.id == id { set(newValue) } }
        }

        public subscript(name: String) -> Element? {
            get { elements.first { $0.name == name } }
            set { if let newValue, newValue.name == name { set(newValue) } }
        }

        public func contains(_ id: Element.ID) -> Bool { elements.contains { $0.id == id } }

        /// Replaces the one with the same id; nil is given back when there's none.
        @discardableResult
        public mutating func set(_ newValue: Element) -> Element? {
            guard let index = elements.firstIndex(where: { $0.id == newValue.id }) else { return nil }
            elements[index] = newValue
            return newValue
        }

        /// Changes the joints below one, and it too when `inclusive`.
        public mutating func forEach(descendantOf rootJointName: String, inclusive: Bool = false,
                                     update: (inout Element) -> Void) {
            var below: Set<Element.ID> = [Element.ID(rootJointName)]
            // A joint may come before its parent, so this goes round until none is added.
            var count = 0
            while count != below.count {
                count = below.count
                for joint in elements where joint.parentID.map(below.contains) ?? false { below.insert(joint.id) }
            }
            for index in elements.indices where below.contains(elements[index].id) {
                if inclusive || elements[index].name != rootJointName { update(&elements[index]) }
            }
        }
    }

    /// A rig's constraints, each with a name of its own.
    public struct ConstraintsCollection: Sendable, Collection, ExpressibleByArrayLiteral {
        public typealias Element = Constraint
        public typealias Index = Int

        public struct Iterator: IteratorProtocol {
            var elements: IndexingIterator<[Constraint]>

            public mutating func next() -> Element? { elements.next() }
        }

        private var elements: [Constraint] = []

        public init(_ elements: [Element]) {
            for element in elements where !contains(element.id) { self.elements.append(element) }
        }

        public init(arrayLiteral elements: Element...) {
            self.init(elements)
        }

        public var count: Int { elements.count }
        public var isEmpty: Bool { elements.isEmpty }
        public var startIndex: Index { 0 }
        public var endIndex: Index { elements.count }
        public func index(after index: Index) -> Index { index + 1 }
        public func makeIterator() -> Iterator { Iterator(elements: elements.makeIterator()) }

        public subscript(position: Index) -> Element {
            get { elements[position] }
            set { elements[position] = newValue }
        }

        /// Setting one that isn't in it, or nil, does nothing.
        public subscript(id: Element.ID) -> Element? {
            get { elements.first { $0.id == id } }
            set { if let newValue, newValue.id == id { set(newValue) } }
        }

        public subscript(name: String) -> Element? {
            get { elements.first { $0.name == name } }
            set { if let newValue, newValue.name == name { set(newValue) } }
        }

        public func contains(_ id: Element.ID) -> Bool { elements.contains { $0.id == id } }

        /// Replaces the one with the same id; nil is given back when there's none.
        @discardableResult
        public mutating func set(_ newValue: Element) -> Element? {
            guard let index = elements.firstIndex(where: { $0.id == newValue.id }) else { return nil }
            elements[index] = newValue
            return newValue
        }
    }
}

/// Why a rig or a skeleton couldn't be made.
enum IKError: Error, Equatable {
    case emptySkeleton
    case duplicateJointNames
    case constraintJointNotFound(String)
    case duplicateConstraintNames
}

/// A rig with an id, as RealityKit's `IKSolverDefinition`.
public struct IKSolverDefinition: Identifiable, Sendable {
    public typealias ID = Int

    public let id: ID
    public var rigDefinition: IKRig

    public init(id: ID, rig: IKRig) {
        self.id = id
        rigDefinition = rig
    }
}

/// Rigs entities can be posed by, as RealityKit's `IKResource`.
public class IKResource: Resource, @unchecked Sendable {

    public let solverDefinitions: [IKSolverDefinition]

    init(definitions: [IKSolverDefinition]) throws {
        for definition in definitions {
            for constraint in definition.rigDefinition.constraints
            where definition.rigDefinition.joints[constraint.jointName] == nil {
                throw IKError.constraintJointNotFound(constraint.jointName)
            }
        }
        solverDefinitions = definitions
    }

    public convenience init(rig: IKRig) throws {
        try self.init(definitions: [IKSolverDefinition(id: 0, rig: rig)])
    }
}

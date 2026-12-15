import SceneCore

/// Turns the joints of an entity's skeleton so that some of them meet targets, as RealityKit's `IKComponent`.
///
/// Each time the entity is drawn its solvers start from the pose it's animated in. What they come to is what's drawn:
/// the entity's `jointTransforms` stay as they were set.
public struct IKComponent: Component {

    /// Setting another makes its solvers anew.
    public var resource: IKResource? {
        didSet {
            if resource !== oldValue { solvers = IKComponent.makeSolvers(resource) }
        }
    }

    public var solvers: SolverCollection

    public init(resource: IKResource?) {
        self.resource = resource
        solvers = IKComponent.makeSolvers(resource)
    }

    private static func makeSolvers(_ resource: IKResource?) -> SolverCollection {
        SolverCollection(resource?.solverDefinitions.map { Solver($0) } ?? [])
    }

    /// The solver with an id, or the first.
    func solver(_ id: Solver.ID?) -> Solver? {
        id.map { solvers[$0] } ?? solvers.first
    }

    /// Works a rig's joints toward its constraints' targets.
    public class Solver: Identifiable {

        public struct ID: Hashable, Sendable {
            let value: Int
        }

        public let id: ID

        /// The most times each constraint is worked towards a frame.
        public var maxIterations: Int

        /// How strongly joints keep to the pose they're animated in, times each one's own weight.
        public var globalFkWeight: Float
        public var joints: JointCollection
        public var constraints: ConstraintCollection

        let rig: IKRig

        init(_ definition: IKSolverDefinition) {
            let rig = definition.rigDefinition
            self.rig = rig
            id = ID(value: definition.id)
            maxIterations = rig.maxIterations
            globalFkWeight = rig.globalFkWeight
            joints = JointCollection(rig.joints.map { Joint($0) })
            constraints = ConstraintCollection(Solver.constraints(of: rig))
        }

        private static func constraints(of rig: IKRig) -> [Constraint] {
            let places = IKPose(rig: rig).places
            let names = rig.joints.map(\.name)
            return rig.constraints.map { constraint in
                let index = names.firstIndex(of: constraint.jointName)
                return Constraint(constraint, at: index.map { places[$0] } ?? .identity)
            }
        }

        /// Puts its weights and targets back to the rig's.
        public func reset() {
            maxIterations = rig.maxIterations
            globalFkWeight = rig.globalFkWeight
            joints = JointCollection(rig.joints.map { Joint($0) })
            constraints = ConstraintCollection(Solver.constraints(of: rig))
        }
    }

    /// A joint's weights as an entity's solver has them.
    public class Joint: Identifiable {
        public typealias ID = IKRig.Joint.ID

        public let id: ID
        public var name: String { id.name }

        /// How strongly it keeps to the pose it's animated in, about each of its axes.
        public var fkWeightPerAxis: SIMD3<Float>

        /// How unwillingly it turns about each of its axes: 0 for freely.
        public var rotationStiffness: SIMD3<Float>

        init(_ joint: IKRig.Joint) {
            id = joint.id
            fkWeightPerAxis = joint.fkWeightPerAxis
            rotationStiffness = joint.rotationStiffness
        }
    }

    /// A constraint and its target.
    public class Constraint: Identifiable {
        public typealias ID = IKRig.Constraint.ID

        /// What a constraint demands.
        public struct DemandOptions: OptionSet, Hashable, Sendable {
            public let rawValue: UInt

            public init(rawValue: UInt) { self.rawValue = rawValue }

            static let position = DemandOptions(rawValue: 1)
            static let orientation = DemandOptions(rawValue: 2)
        }

        public let id: ID
        public var name: String { id.name }
        public let jointID: Joint.ID
        public let demands: DemandOptions

        /// Where the joint is to be, in the skeleton's space: at first, where it rests.
        public var target: Transform

        /// The place, in the joint's space, that's to be there.
        public var offset: Transform

        /// What a looking joint is to look at, in the skeleton's space.
        public var lookAtTargetPosition: SIMD3<Float> = .zero

        /// How far it's drawn from where it's animated to its target: 0 holds it where it's animated, 1 puts it at its
        /// target.
        public var animationOverrideWeight: (position: Float, rotation: Float) = (0, 0)

        let definition: IKRig.Constraint

        init(_ constraint: IKRig.Constraint, at place: Transform) {
            definition = constraint
            id = constraint.id
            jointID = Joint.ID(constraint.jointName)
            offset = constraint.offset
            target = Transform(matrix: place.matrix * constraint.offset.matrix)
            var demands: DemandOptions = []
            if constraint.positionDemand != nil { demands.insert(.position) }
            if constraint.orientationDemand != nil { demands.insert(.orientation) }
            self.demands = demands
        }
    }

    /// A component's solvers.
    public struct SolverCollection: Collection {
        public typealias Element = Solver
        public typealias Index = Int

        public struct Iterator: IteratorProtocol {
            var elements: IndexingIterator<[Solver]>

            public mutating func next() -> Element? { elements.next() }
        }

        private var elements: [Solver] = []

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

        public func contains(_ id: Element.ID) -> Bool { elements.contains { $0.id == id } }

        /// Replaces the one with the same id; nil is given back when there's none.
        @discardableResult
        public mutating func set(_ newValue: Element) -> Element? {
            guard let index = elements.firstIndex(where: { $0.id == newValue.id }) else { return nil }
            elements[index] = newValue
            return newValue
        }
    }

    /// A solver's joints.
    public struct JointCollection: Collection {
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
    }

    /// A solver's constraints.
    public struct ConstraintCollection: Collection {
        public typealias Element = Constraint
        public typealias Index = Int

        public struct Iterator: IteratorProtocol {
            var elements: IndexingIterator<[Constraint]>

            public mutating func next() -> Element? { elements.next() }
        }

        private var elements: [Constraint] = []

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
    }
}

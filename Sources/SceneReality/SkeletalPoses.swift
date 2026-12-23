import SceneCore

// Skeletons' poses and blend shapes' weights, as RealityKit's components of them. The encoder deforms an entity's mesh
// by them, on the CPU.

/// Where each joint is, in its parent's space.
public struct JointTransforms: RandomAccessCollection, MutableCollection, ExpressibleByArrayLiteral, Hashable, Sendable {
    public typealias Element = Transform
    public typealias Index = Int

    var elements: [Transform] = []

    public init() {}

    public init<S: Sequence>(_ elements: S) where S.Element == Transform {
        self.elements = Array(elements)
    }

    public init(arrayLiteral elements: Transform...) {
        self.elements = elements
    }

    public var startIndex: Index { 0 }
    public var endIndex: Index { elements.count }
    public func index(after i: Index) -> Index { i + 1 }
    public func index(before i: Index) -> Index { i - 1 }

    public subscript(index: Index) -> Transform {
        get { elements[index] }
        set { elements[index] = newValue }
    }
}

/// How much each blend shape is used: 0 for not at all, 1 for wholly.
public struct BlendShapeWeights: RandomAccessCollection, MutableCollection, ExpressibleByArrayLiteral, Hashable, Sendable {
    public typealias Element = Float
    public typealias Index = Int

    var elements: [Float] = []

    public init() {}

    public init<S: Sequence>(_ elements: S) where S.Element == Float {
        self.elements = Array(elements)
    }

    public init(arrayLiteral elements: Float...) {
        self.elements = elements
    }

    public var startIndex: Index { 0 }
    public var endIndex: Index { elements.count }
    public func index(after i: Index) -> Index { i + 1 }
    public func index(before i: Index) -> Index { i - 1 }

    public subscript(index: Index) -> Float {
        get { elements[index] }
        set { elements[index] = newValue }
    }
}

/// Where the joints of a skeleton are.
public struct SkeletalPose: Identifiable, Hashable, Sendable {
    public typealias ID = String

    /// The skeleton's.
    public var id: ID

    public var jointNames: [String]
    public var jointTransforms: JointTransforms

    public init(id: ID, joints: [(String, JointTransforms.Element)]) {
        self.id = id
        jointNames = joints.map(\.0)
        jointTransforms = JointTransforms(joints.map(\.1))
    }

    /// The skeleton at rest.
    public init(id: ID, from skeleton: MeshResource.Skeleton) {
        self.init(id: id, joints: skeleton.joints.map { ($0.name, $0.restPoseTransform) })
    }

    /// A joint's place; nil for one it hasn't, which can't be set.
    public subscript(joint: String) -> Transform? {
        get {
            guard let index = jointNames.firstIndex(of: joint), index < jointTransforms.count else { return nil }
            return jointTransforms[index]
        }
        set {
            guard let newValue, let index = jointNames.firstIndex(of: joint), index < jointTransforms.count else { return }
            jointTransforms[index] = newValue
        }
    }
}

/// The poses of a mesh's skeletons, each by its id.
public struct SkeletalPoseSet: Collection, Equatable {
    public typealias Element = SkeletalPose

    /// A place in the set.
    public struct Index: Comparable, Hashable, Sendable {
        let position: Int

        public static func < (lhs: Index, rhs: Index) -> Bool { lhs.position < rhs.position }
    }

    public struct Iterator: IteratorProtocol {
        var elements: IndexingIterator<[SkeletalPose]>

        public mutating func next() -> SkeletalPose? { elements.next() }
    }

    private var elements: [SkeletalPose] = []

    public init() {}

    init(_ elements: [SkeletalPose]) {
        for element in elements where !contains(element.id) { self.elements.append(element) }
    }

    /// The first. Setting it changes the first, where there's one.
    public var `default`: SkeletalPose? {
        get { elements.first }
        set {
            guard let newValue, !elements.isEmpty else { return }
            elements[0] = newValue
        }
    }

    public var count: Int { elements.count }
    public var isEmpty: Bool { elements.isEmpty }
    public var startIndex: Index { Index(position: 0) }
    public var endIndex: Index { Index(position: elements.count) }

    public func index(after i: Index) -> Index { Index(position: i.position + 1) }
    public func makeIterator() -> Iterator { Iterator(elements: elements.makeIterator()) }

    public subscript(index: Index) -> SkeletalPose {
        get { elements[index.position] }
        set { elements[index.position] = newValue }
    }

    public subscript(poseID: String) -> SkeletalPose? {
        get { elements.first { $0.id == poseID } }
        set {
            guard let newValue, let index = elements.firstIndex(where: { $0.id == poseID }) else { return }
            elements[index] = newValue
        }
    }

    public func contains(_ poseID: String) -> Bool {
        elements.contains { $0.id == poseID }
    }

    public func index(of poseID: String) -> Index? {
        elements.firstIndex { $0.id == poseID }.map { Index(position: $0) }
    }

    /// Replaces the one with the same id. A set has those it was made with: one it hasn't isn't added, and nil is given
    /// back.
    @discardableResult
    public mutating func set(_ newValue: SkeletalPose) -> SkeletalPose? {
        guard let index = elements.firstIndex(where: { $0.id == newValue.id }) else { return nil }
        elements[index] = newValue
        return newValue
    }
}

/// The poses an entity's mesh is drawn in, as RealityKit's `SkeletalPosesComponent`. An entity given a model whose mesh
/// has skeletons gets one, with each at rest.
public struct SkeletalPosesComponent: Component {
    public var poses: SkeletalPoseSet

    public init(poses: [SkeletalPose]) {
        self.poses = SkeletalPoseSet(poses)
    }
}

/// The weights of a part's blend shapes.
public struct BlendShapeWeightsData: Identifiable, Hashable, Sendable {
    public typealias ID = String

    public let id: ID
    public let weightNames: [String]
    public var weights: BlendShapeWeights

    public init(id: ID, weights: [(String, BlendShapeWeights.Element)]) {
        self.id = id
        weightNames = weights.map(\.0)
        self.weights = BlendShapeWeights(weights.map(\.1))
    }

    subscript(name: String) -> Float? {
        guard let index = weightNames.firstIndex(of: name), index < weights.count else { return nil }
        return weights[index]
    }
}

/// The weights of a mesh's parts, each by its id: a part's model, its own id and its place in the model, as
/// `body/face-0`.
public struct BlendShapeWeightsSet: Collection, Equatable {
    public typealias Element = BlendShapeWeightsData

    /// A place in the set.
    public struct Index: Comparable, Hashable, Sendable {
        let position: Int

        public static func < (lhs: Index, rhs: Index) -> Bool { lhs.position < rhs.position }
    }

    public struct Iterator: IteratorProtocol {
        var elements: IndexingIterator<[BlendShapeWeightsData]>

        public mutating func next() -> BlendShapeWeightsData? { elements.next() }
    }

    private var elements: [BlendShapeWeightsData] = []

    public init() {}

    init(_ elements: [BlendShapeWeightsData]) {
        for element in elements where !contains(element.id) { self.elements.append(element) }
    }

    /// The first. Setting it changes the first, where there's one.
    public var `default`: BlendShapeWeightsData? {
        get { elements.first }
        set {
            guard let newValue, !elements.isEmpty else { return }
            elements[0] = newValue
        }
    }

    public var count: Int { elements.count }
    public var isEmpty: Bool { elements.isEmpty }
    public var startIndex: Index { Index(position: 0) }
    public var endIndex: Index { Index(position: elements.count) }

    public func index(after i: Index) -> Index { Index(position: i.position + 1) }
    public func makeIterator() -> Iterator { Iterator(elements: elements.makeIterator()) }

    public subscript(index: Index) -> BlendShapeWeightsData {
        get { elements[index.position] }
        set { elements[index.position] = newValue }
    }

    public subscript(blendShapeName: String) -> BlendShapeWeightsData? {
        get { elements.first { $0.id == blendShapeName } }
        set {
            guard let newValue, let index = elements.firstIndex(where: { $0.id == blendShapeName }) else { return }
            elements[index] = newValue
        }
    }

    public func contains(_ blendShapeName: String) -> Bool {
        elements.contains { $0.id == blendShapeName }
    }

    public func index(of blendShapeName: String) -> Index? {
        elements.firstIndex { $0.id == blendShapeName }.map { Index(position: $0) }
    }

    /// Replaces the one with the same id. A set has those it was made with: one it hasn't isn't added, and nil is given
    /// back.
    @discardableResult
    public mutating func set(_ newValue: BlendShapeWeightsData) -> BlendShapeWeightsData? {
        guard let index = elements.firstIndex(where: { $0.id == newValue.id }) else { return nil }
        elements[index] = newValue
        return newValue
    }
}

/// Which weights a mesh takes.
public class BlendShapeWeightsMapping: Resource, @unchecked Sendable {
    let data: [BlendShapeWeightsData]

    public init(blendShapeName: String, weightNames: [String]) {
        data = [BlendShapeWeightsData(id: blendShapeName, weights: weightNames.map { ($0, 0) })]
    }

    /// Those of each part that has blend shapes.
    public init(meshResource: MeshResource) {
        data = meshResource.contents.models.flatMap { model in
            model.parts.enumerated().filter { !$1.blendShapeNames.isEmpty }.map { index, part in
                BlendShapeWeightsData(id: "\(model.id)/\(part.id)-\(index)", weights: part.blendShapeNames.map { ($0, 0) })
            }
        }
    }
}

/// How much each of its mesh's blend shapes is used, as RealityKit's `BlendShapeWeightsComponent`.
public struct BlendShapeWeightsComponent: Component {
    public var weightSet: BlendShapeWeightsSet

    public init(weightsMapping: BlendShapeWeightsMapping) {
        weightSet = BlendShapeWeightsSet(weightsMapping.data)
    }
}

public extension HasModel {

    /// The names of its blend shapes, by part: one part with none for a mesh without.
    var blendWeightNames: [[String]] {
        guard let weights = components[BlendShapeWeightsComponent.self]?.weightSet, !weights.isEmpty else {
            guard let mesh = model?.mesh else { return [] }
            let data = BlendShapeWeightsMapping(meshResource: mesh).data
            return data.isEmpty ? [[]] : data.map(\.weightNames)
        }
        return weights.map(\.weightNames)
    }

    /// How much each is used, as `BlendShapeWeightsComponent` has it.
    var blendWeights: [[Float]] {
        get {
            guard let weights = components[BlendShapeWeightsComponent.self]?.weightSet, !weights.isEmpty else {
                return blendWeightNames.map { Array(repeating: 0, count: $0.count) }
            }
            return weights.map { Array($0.weights) }
        }
        set {
            guard let mesh = model?.mesh else { return }
            var component = components[BlendShapeWeightsComponent.self]
                ?? BlendShapeWeightsComponent(weightsMapping: BlendShapeWeightsMapping(meshResource: mesh))
            for (index, weights) in zip(component.weightSet.indices, newValue) where weights.count == component.weightSet[index].weights.count {
                component.weightSet[index].weights = BlendShapeWeights(weights)
            }
            if !component.weightSet.isEmpty { components.set(component) }
        }
    }

    /// What's drawn of it in place of its materials.
    var modelDebugOptions: ModelDebugOptionsComponent? {
        get { components[ModelDebugOptionsComponent.self] }
        set { components[ModelDebugOptionsComponent.self] = newValue }
    }

    /// The names of its first skeleton's joints.
    var jointNames: [String] {
        get { components[SkeletalPosesComponent.self]?.poses.default?.jointNames ?? [] }
        set {
            guard var component = components[SkeletalPosesComponent.self] else { return }
            component.poses.default?.jointNames = newValue
            components.set(component)
        }
    }

    /// Where they are, each in its parent's space.
    var jointTransforms: [Transform] {
        get { components[SkeletalPosesComponent.self]?.poses.default.map { Array($0.jointTransforms) } ?? [] }
        set {
            guard var component = components[SkeletalPosesComponent.self] else { return }
            component.poses.default?.jointTransforms = JointTransforms(newValue)
            components.set(component)
        }
    }
}

extension Entity {

    /// What's drawn for its mesh: the mesh, or for one with skeletons or blend shapes, a mesh of its own.
    func drawnMesh(_ resource: MeshResource) -> (key: ResourceKey, mesh: SceneCore.MeshBuffer) {
        let weights = components[BlendShapeWeightsComponent.self]?.weightSet
        let poses = (components[SkeletalPosesComponent.self]?.poses).map(solvedPoses)
        if let deformers = components[MeshDeformerComponent.self] {
            let own = deformed ?? DeformedMesh()
            deformed = own
            own.update(resource, deformers, weights: weights, poses: poses)
            return (own.key, own.mesh)
        }
        guard weights != nil || poses != nil, let deformation = resource.deformation else {
            deformed = nil
            return (resource.key, resource.mesh)
        }
        let own = deformed ?? DeformedMesh()
        deformed = own
        own.update(resource, deformation, weights: weights, poses: poses)
        return (own.key, own.mesh)
    }

    /// Gives it its mesh's skeletons at rest, unless it has poses.
    func addPoses(for mesh: MeshResource) {
        guard let skeletons = mesh.deformation?.skeletons, !skeletons.isEmpty,
              !hasComponent(SkeletalPosesComponent.self) else { return }
        setComponent(SkeletalPosesComponent(poses: skeletons.map { SkeletalPose(id: $0.id, from: $0) }))
    }
}

import SceneCore

// What a mesh is made of, as RealityKit's `MeshResource.Contents`: models of parts, the places they're drawn at, and the
// skeletons that move them.

public extension MeshResource {

    /// A mesh's models, where each is drawn, and their skeletons.
    struct Contents {
        public var instances = MeshInstanceCollection()
        public var models = MeshModelCollection()
        public var skeletons = MeshSkeletonCollection()

        public init() {}
    }

    /// Parts drawn together.
    struct Model: Identifiable {
        public typealias ID = String

        public var id: String
        public var parts: MeshPartCollection

        public init(id: String, parts: [Part]) {
            self.id = id
            self.parts = MeshPartCollection(parts)
        }

        public init(id modelID: String, descriptors: [MeshDescriptor]) throws {
            self.init(id: modelID, parts: try descriptors.flatMap { try $0.parts() })
        }
    }

    /// A place a model is drawn at.
    struct Instance: Identifiable {
        public typealias ID = String

        public var id: String
        public var model: String
        public var transform: Matrix4x4

        public init(id: String, model: String, at transform: Matrix4x4? = nil) {
            self.id = id
            self.model = model
            self.transform = transform ?? .identity
        }
    }

    /// Triangles of one material.
    struct Part: Identifiable, MeshBufferContainer {
        public typealias ID = String

        public var id: String
        public var materialIndex: Int

        /// The skeleton its influences' joints are in.
        public var skeletonID: String?

        /// What a file's lines and points join, a pair of vertices a line and one a point, in place of triangles, which
        /// are all that RealityKit's parts have.
        var strokes: (primitive: PrimitiveType, indices: [UInt32])?

        private var storage = MeshBufferStorage()
        private var influencesPerVertex = 1

        public init(id: String, materialIndex: Int) {
            self.id = id
            self.materialIndex = materialIndex
        }

        public var buffers: [MeshBuffers.Identifier: AnyMeshBuffer] { storage.buffers }
        public var blendShapeNames: [String] { storage.blendShapeNames }

        public subscript<S: MeshBufferSemantic>(semantic: S) -> MeshBuffer<S.Element>? {
            get { storage[semantic] }
            set { storage[semantic] = newValue }
        }

        /// Three vertices a triangle, counter-clockwise from the front; nil for each three in turn.
        public var triangleIndices: MeshBuffers.TriangleIndices? {
            get { self[MeshBuffers.triangleIndices] }
            set { self[MeshBuffers.triangleIndices] = newValue?.usingRate(.faceVarying) }
        }

        /// The joints that move each vertex.
        public var jointInfluences: JointInfluences? {
            get {
                self[MeshBuffers.jointInfluences].map { JointInfluences(influences: $0, influencesPerVertex: influencesPerVertex) }
            }
            set {
                self[MeshBuffers.jointInfluences] = newValue?.influences
                influencesPerVertex = newValue?.influencesPerVertex ?? 1
            }
        }

        var vertexInfluences: Int { influencesPerVertex }
    }

    /// The same number of influences for each vertex, one vertex after another.
    struct JointInfluences {
        public let influences: MeshBuffers.JointInfluences
        let influencesPerVertex: Int

        public init(influences: MeshBuffers.JointInfluences, influencesPerVertex: Int) {
            self.influences = influences
            self.influencesPerVertex = Swift.max(influencesPerVertex, 1)
        }
    }

    /// Joints that move a mesh's vertices.
    struct Skeleton: Identifiable, Hashable, Sendable {
        public typealias ID = String

        public struct Joint: Hashable, Sendable {
            public var name: String

            /// The joint it hangs from, which comes before it.
            public var parentIndex: Int?

            /// From the mesh's space to the joint's, as the mesh was made.
            public var inverseBindPoseMatrix: Matrix4x4

            /// Where it's at rest, in its parent's space.
            public var restPoseTransform: Transform

            public init(name: String, parentIndex: Int?, inverseBindPoseMatrix: Matrix4x4, restPoseTransform: Transform) {
                self.name = name
                self.parentIndex = parentIndex
                self.inverseBindPoseMatrix = inverseBindPoseMatrix
                self.restPoseTransform = restPoseTransform
            }

            public func hash(into hasher: inout Hasher) {
                hasher.combine(name)
                hasher.combine(parentIndex)
                hasher.combine(inverseBindPoseMatrix)
                hasher.combine(restPoseTransform)
            }
        }

        public var id: String
        public var joints: [Joint]

        public init(id: String, joints: [Joint]) {
            self.id = id
            self.joints = joints
        }

        /// Nil unless there's as many of each as joints. Without rest poses, joints rest as they were bound.
        public init?(id: String, jointNames: [String], inverseBindPoseMatrices: [Matrix4x4],
                     restPoseTransforms: [Transform]? = nil, parentIndices: [Int?]? = nil) {
            let count = jointNames.count
            guard inverseBindPoseMatrices.count == count, restPoseTransforms.map({ $0.count == count }) ?? true,
                  parentIndices.map({ $0.count == count }) ?? true else { return nil }
            self.init(id: id, joints: jointNames.indices.map { index in
                let parent = parentIndices?[index]
                let bind = inverseBindPoseMatrices[index].inverted ?? .identity
                let inParent = parent.flatMap { inverseBindPoseMatrices.indices.contains($0) ? inverseBindPoseMatrices[$0] * bind : nil }
                return Joint(name: jointNames[index], parentIndex: parent, inverseBindPoseMatrix: inverseBindPoseMatrices[index],
                             restPoseTransform: restPoseTransforms?[index] ?? Transform(matrix: inParent ?? bind))
            })
        }

        /// What moves a vertex from where it was bound to where joints at these places, each in its parent's space, put
        /// it.
        func skinningMatrices(_ local: [Transform]) -> [Matrix4x4] {
            var model: [Matrix4x4] = []
            for (index, joint) in joints.enumerated() {
                let own = (index < local.count ? local[index] : joint.restPoseTransform).matrix
                if let parent = joint.parentIndex, model.indices.contains(parent) {
                    model.append(model[parent] * own)
                } else {
                    model.append(own)
                }
            }
            return zip(model, joints).map { $0 * $1.inverseBindPoseMatrix }
        }
    }
}

/// Models, each with an id of its own.
public struct MeshModelCollection: Collection, ExpressibleByArrayLiteral {

    public struct Iterator: IteratorProtocol {
        var elements: IndexingIterator<[MeshResource.Model]>

        public mutating func next() -> MeshResource.Model? { elements.next() }
    }

    private var elements: [MeshResource.Model] = []

    public init() {}

    /// Of those with the same id, the first is kept.
    public init(_ elements: [MeshResource.Model]) {
        for element in elements { insert(element) }
    }

    public init(arrayLiteral: MeshResource.Model...) {
        self.init(arrayLiteral)
    }

    public var count: Int { elements.count }
    public var isEmpty: Bool { elements.isEmpty }
    public var startIndex: Int { 0 }
    public var endIndex: Int { elements.count }

    public func index(after i: Int) -> Int { i + 1 }
    public func formIndex(after i: inout Int) { i += 1 }
    public func makeIterator() -> Iterator { Iterator(elements: elements.makeIterator()) }

    public subscript(position: Int) -> MeshResource.Model { elements[position] }

    /// The one with an id. Setting one whose own id differs, or nil, removes it.
    public subscript(id: String) -> MeshResource.Model? {
        get { elements.first { $0.id == id } }
        set {
            guard let newValue, newValue.id == id else {
                remove(id: id)
                return
            }
            update(newValue)
        }
    }

    /// Adds one, unless there's one with its id already.
    @discardableResult
    public mutating func insert(_ element: MeshResource.Model) -> Bool {
        guard self[element.id] == nil else { return false }
        elements.append(element)
        return true
    }

    /// Adds one, or puts it in the place of the one with its id.
    @discardableResult
    public mutating func update(_ element: MeshResource.Model) -> MeshResource.Model? {
        if let index = elements.firstIndex(where: { $0.id == element.id }) {
            elements[index] = element
        } else {
            elements.append(element)
        }
        return element
    }

    @discardableResult
    public mutating func remove(id: String) -> MeshResource.Model? {
        guard let index = elements.firstIndex(where: { $0.id == id }) else { return nil }
        return elements.remove(at: index)
    }

    public mutating func removeAll() {
        elements.removeAll()
    }
}

/// Places models are drawn at, each with an id of its own.
public struct MeshInstanceCollection: Collection, ExpressibleByArrayLiteral {

    public struct Iterator: IteratorProtocol {
        var elements: IndexingIterator<[MeshResource.Instance]>

        public mutating func next() -> MeshResource.Instance? { elements.next() }
    }

    private var elements: [MeshResource.Instance] = []

    public init() {}

    /// Of those with the same id, the first is kept.
    public init(_ elements: [MeshResource.Instance]) {
        for element in elements { insert(element) }
    }

    public init(arrayLiteral: MeshResource.Instance...) {
        self.init(arrayLiteral)
    }

    public var count: Int { elements.count }
    public var isEmpty: Bool { elements.isEmpty }
    public var startIndex: Int { 0 }
    public var endIndex: Int { elements.count }

    public func index(after i: Int) -> Int { i + 1 }
    public func formIndex(after i: inout Int) { i += 1 }
    public func makeIterator() -> Iterator { Iterator(elements: elements.makeIterator()) }

    public subscript(position: Int) -> MeshResource.Instance { elements[position] }

    /// The one with an id. Setting one whose own id differs, or nil, removes it.
    public subscript(id: String) -> MeshResource.Instance? {
        get { elements.first { $0.id == id } }
        set {
            guard let newValue, newValue.id == id else {
                remove(id: id)
                return
            }
            update(newValue)
        }
    }

    /// Adds one, unless there's one with its id already.
    @discardableResult
    public mutating func insert(_ element: MeshResource.Instance) -> Bool {
        guard self[element.id] == nil else { return false }
        elements.append(element)
        return true
    }

    /// Adds one, or puts it in the place of the one with its id.
    @discardableResult
    public mutating func update(_ element: MeshResource.Instance) -> MeshResource.Instance? {
        if let index = elements.firstIndex(where: { $0.id == element.id }) {
            elements[index] = element
        } else {
            elements.append(element)
        }
        return element
    }

    @discardableResult
    public mutating func remove(id: String) -> MeshResource.Instance? {
        guard let index = elements.firstIndex(where: { $0.id == id }) else { return nil }
        return elements.remove(at: index)
    }

    public mutating func removeAll() {
        elements.removeAll()
    }
}

/// Parts, each with an id of its own.
public struct MeshPartCollection: Collection, ExpressibleByArrayLiteral {

    public struct Iterator: IteratorProtocol {
        var elements: IndexingIterator<[MeshResource.Part]>

        public mutating func next() -> MeshResource.Part? { elements.next() }
    }

    private var elements: [MeshResource.Part] = []

    public init() {}

    /// Of those with the same id, the first is kept.
    public init(_ elements: [MeshResource.Part]) {
        for element in elements { insert(element) }
    }

    public init(arrayLiteral: MeshResource.Part...) {
        self.init(arrayLiteral)
    }

    public var count: Int { elements.count }
    public var isEmpty: Bool { elements.isEmpty }
    public var startIndex: Int { 0 }
    public var endIndex: Int { elements.count }

    public func index(after i: Int) -> Int { i + 1 }
    public func formIndex(after i: inout Int) { i += 1 }
    public func makeIterator() -> Iterator { Iterator(elements: elements.makeIterator()) }

    public subscript(position: Int) -> MeshResource.Part { elements[position] }

    /// The one with an id. Setting one whose own id differs, or nil, removes it.
    public subscript(id: String) -> MeshResource.Part? {
        get { elements.first { $0.id == id } }
        set {
            guard let newValue, newValue.id == id else {
                remove(id: id)
                return
            }
            update(newValue)
        }
    }

    /// Adds one, unless there's one with its id already.
    @discardableResult
    public mutating func insert(_ element: MeshResource.Part) -> Bool {
        guard self[element.id] == nil else { return false }
        elements.append(element)
        return true
    }

    /// Adds one, or puts it in the place of the one with its id.
    @discardableResult
    public mutating func update(_ element: MeshResource.Part) -> MeshResource.Part? {
        if let index = elements.firstIndex(where: { $0.id == element.id }) {
            elements[index] = element
        } else {
            elements.append(element)
        }
        return element
    }

    @discardableResult
    public mutating func remove(id: String) -> MeshResource.Part? {
        guard let index = elements.firstIndex(where: { $0.id == id }) else { return nil }
        return elements.remove(at: index)
    }

    public mutating func removeAll() {
        elements.removeAll()
    }
}

/// Skeletons, each with an id of its own.
public struct MeshSkeletonCollection: Collection, ExpressibleByArrayLiteral {

    public struct Iterator: IteratorProtocol {
        var elements: IndexingIterator<[MeshResource.Skeleton]>

        public mutating func next() -> MeshResource.Skeleton? { elements.next() }
    }

    private var elements: [MeshResource.Skeleton] = []

    public init() {}

    /// Of those with the same id, the first is kept.
    public init(_ elements: [MeshResource.Skeleton]) {
        for element in elements { insert(element) }
    }

    public init(arrayLiteral: MeshResource.Skeleton...) {
        self.init(arrayLiteral)
    }

    public var count: Int { elements.count }
    public var isEmpty: Bool { elements.isEmpty }
    public var startIndex: Int { 0 }
    public var endIndex: Int { elements.count }

    public func index(after i: Int) -> Int { i + 1 }
    public func formIndex(after i: inout Int) { i += 1 }
    public func makeIterator() -> Iterator { Iterator(elements: elements.makeIterator()) }

    public subscript(position: Int) -> MeshResource.Skeleton { elements[position] }

    /// The one with an id. Setting one whose own id differs, or nil, removes it.
    public subscript(id: String) -> MeshResource.Skeleton? {
        get { elements.first { $0.id == id } }
        set {
            guard let newValue, newValue.id == id else {
                remove(id: id)
                return
            }
            update(newValue)
        }
    }

    /// Adds one, unless there's one with its id already.
    @discardableResult
    public mutating func insert(_ element: MeshResource.Skeleton) -> Bool {
        guard self[element.id] == nil else { return false }
        elements.append(element)
        return true
    }

    /// Adds one, or puts it in the place of the one with its id.
    @discardableResult
    public mutating func update(_ element: MeshResource.Skeleton) -> MeshResource.Skeleton? {
        if let index = elements.firstIndex(where: { $0.id == element.id }) {
            elements[index] = element
        } else {
            elements.append(element)
        }
        return element
    }

    @discardableResult
    public mutating func remove(id: String) -> MeshResource.Skeleton? {
        guard let index = elements.firstIndex(where: { $0.id == id }) else { return nil }
        return elements.remove(at: index)
    }

    public mutating func removeAll() {
        elements.removeAll()
    }
}

// MARK: - Contents and drawn meshes

extension MeshResource.Contents {

    /// The mesh the backends draw, with a submesh for each drawn model's parts, in order, holding every instance of it;
    /// and what deforms it: nil when nothing does.
    func makeMesh() throws -> (mesh: SceneCore.MeshBuffer, deformation: MeshDeformation?, ranges: [MeshPartRange]) {
        if let lost = instances.first(where: { models[$0.model] == nil }) {
            throw RealityKitError.invalidMesh("\(lost.id): no model \(lost.model)")
        }
        var placed: [(part: MeshResource.Part, index: Int, model: String, instance: String, transform: Matrix4x4)] = []
        for model in models {
            let places = instances.filter { $0.model == model.id }
            for (index, part) in model.parts.enumerated() {
                for place in places { placed.append((part, index, model.id, place.id, place.transform)) }
            }
        }
        let vertexCount = placed.reduce(0) { $0 + $1.part.positions.count }
        var positions: [SIMD3<Float>] = []
        var normals: [SIMD3<Float>] = []
        positions.reserveCapacity(vertexCount)
        normals.reserveCapacity(vertexCount)
        var tangents: [SIMD4<Float>] = []
        // A shader finds no tangent where there are none, so they're drawn with only when every part has them.
        // Lines and points, which seldom have any, don't keep them from the rest.
        let hasTangents = placed.contains { $0.part.tangents != nil }
            && placed.allSatisfy { $0.part.tangents?.count == $0.part.positions.count || $0.part.strokes != nil && $0.part.tangents == nil }
        var colors: [SIMD4<Float>] = []
        let hasColors = placed.contains { $0.part[MeshBuffers.colors] != nil }
        let sets = (0..<8).filter { set in placed.contains { $0.part.coordinates(set) != nil } }
        var coordinates = [[SIMD2<Float>]](repeating: [], count: 8)
        var indices: [Int] = []
        var submeshes: [Submesh] = []
        var last: (model: String, index: Int)?
        /// Their normals are none, as in a file that gives them none, but triangles' are up.
        func missingNormal(_ part: MeshResource.Part) -> SIMD3<Float> { part.strokes == nil ? SIMD3(0, 1, 0) : .zero }
        var deformed: [MeshDeformation.Part] = []
        var ranges: [MeshPartRange] = []

        for (part, index, model, instance, transform) in placed {
            let points = part.positions.elements, count = points.count, base = positions.count
            ranges.append(MeshPartRange(model: model, instance: instance, part: part.id, vertices: base ..< base + count, transform: transform))
            let triangles = part.strokes?.indices ?? part.triangleIndices?.elements ?? (0..<UInt32(count - count % 3)).map { $0 }
            guard part.strokes != nil || triangles.count % 3 == 0 else {
                throw RealityKitError.invalidMesh("\(part.id): \(triangles.count) indices aren't whole triangles")
            }
            if let past = triangles.first(where: { Int($0) >= count }) {
                throw RealityKitError.invalidMesh("\(part.id): index \(past) past \(count) positions")
            }
            func fitted<T>(_ buffer: MeshBuffer<T>?, _ missing: T) -> [T]? {
                guard let elements = buffer?.elements else { return nil }
                return elements.count >= count ? Array(elements.prefix(count))
                    : elements + Array(repeating: missing, count: count - elements.count)
            }
            let own = fitted(part.normals, missingNormal(part)) ?? (part.strokes != nil
                ? Array(repeating: missingNormal(part), count: count)
                : MeshDescriptor.smoothNormals(points, stride(from: 0, to: triangles.count, by: 3).map {
                    SIMD3(Int(triangles[$0]), Int(triangles[$0 + 1]), Int(triangles[$0 + 2]))
                }))
            let turned = transform.normalMatrix
            let isPlaced = transform != .identity
            positions += isPlaced ? points.map(transform.transformPoint) : points
            normals += isPlaced ? own.map { turned.transformDirection($0).normalizedOrZero } : own
            if hasTangents, let along = part.tangents?.elements {
                let across = fitted(part.bitangents, .zero)
                tangents += along.indices.map { i in
                    let side = across.map { own[i].cross(along[i]).dot($0[i]) < 0 ? Float(-1) : 1 } ?? 1
                    return SIMD4(isPlaced ? transform.transformDirection(along[i]).normalizedOrZero : along[i], side)
                }
            } else if hasTangents {
                tangents += Array(repeating: SIMD4(0, 0, 0, 1), count: count)
            }
            if hasColors {
                colors += fitted(part[MeshBuffers.colors], .one) ?? Array(repeating: .one, count: count)
            }
            for set in sets {
                // RealityKit's v runs up; swift-scene's, as SceneKit's, down.
                coordinates[set] += (part.coordinates(set).map { fitted($0, .zero)! } ?? Array(repeating: .zero, count: count))
                    .map { SIMD2($0.x, 1 - $0.y) }
            }
            let start = indices.count
            indices += triangles.map { base + Int($0) }
            if let last, last == (model, index) {
                submeshes[submeshes.count - 1].range = submeshes[submeshes.count - 1].range.lowerBound..<indices.count
            } else {
                submeshes.append(Submesh(primitive: part.strokes?.primitive ?? .triangles, range: start..<indices.count,
                                         materialIndex: part.materialIndex))
            }
            last = (model, index)

            let influences = part.skeletonID == nil ? nil : part.jointInfluences
            guard influences != nil || !part.blendShapeNames.isEmpty else { continue }
            deformed.append(MeshDeformation.Part(
                weights: "\(model)/\(part.id)-\(index)", base: base, count: count, transform: transform,
                shapes: part.blendShapeNames.map { name in
                    // Turned with the normals and tangents, and by as much as those were made longer or shorter.
                    func turns(_ buffer: MeshBuffer<SIMD3<Float>>?, _ along: [SIMD3<Float>]?, by matrix: Matrix4x4) -> [SIMD3<Float>]? {
                        guard let turns = fitted(buffer, .zero), let along else { return nil }
                        guard isPlaced else { return turns }
                        return zip(turns, along).map { turn, along in
                            let length = matrix.transformDirection(along).length
                            return length > 0 ? matrix.transformDirection(turn) / length : .zero
                        }
                    }
                    return MeshDeformation.Shape(
                        name: name, offsets: fitted(part.blendShapeOffsets(named: name), .zero) ?? [],
                        normals: turns(part[MeshBuffers.blendShapeNormals(named: name)], own, by: turned),
                        tangents: hasTangents ? turns(part[MeshBuffers.blendShapeTangents(named: name)], part.tangents?.elements, by: transform) : nil)
                },
                skeleton: part.skeletonID, influences: influences?.influences.elements ?? [],
                influencesPerVertex: part.vertexInfluences))
        }

        var streams = [VertexStream(semantic: .position, vectors: positions),
                       VertexStream(semantic: .normal, vectors: normals)]
        if hasTangents { streams.append(VertexStream(semantic: .tangent, vectors: tangents)) }
        if hasColors { streams.append(VertexStream(semantic: .color, vectors: colors)) }
        for set in sets { streams.append(VertexStream(semantic: .textureCoordinate(set), vectors: coordinates[set])) }
        let mesh = SceneCore.MeshBuffer(vertexCount: positions.count, streams: streams, indices: IndexBuffer(indices),
                                        submeshes: submeshes)
        return (mesh, deformed.isEmpty ? nil : MeshDeformation(parts: deformed, skeletons: skeletons), ranges)
    }

    /// What a drawn mesh is made of: one model, with a part for each of its submeshes.
    init(_ mesh: SceneCore.MeshBuffer, withStrokes: Bool = false) {
        self.init()
        models = [MeshResource.Model(id: "MeshModel", parts: Self.parts(of: mesh, name: "MeshPart", withStrokes: withStrokes))]
        instances = [MeshResource.Instance(id: "MeshModel-0", model: "MeshModel")]
    }

    /// A drawn mesh's parts, each given more by those of the mesh's vertices it has. Lines and points are left out unless
    /// they're asked for, since RealityKit's parts are of triangles.
    static func parts(of mesh: SceneCore.MeshBuffer, name: String, withStrokes: Bool = false,
                      adding: (inout MeshResource.Part, [Int]) -> Void = { _, _ in }) -> [MeshResource.Part] {
        func vectors(_ semantic: VertexSemantic) -> [SIMD4<Float>]? {
            guard let stream = mesh.stream(semantic) else { return nil }
            return (0..<mesh.vertexCount).map { vertex in
                var value = SIMD4<Float>(0, 0, 0, 1)
                for (index, component) in stream[vertex].prefix(4).enumerated() { value[index] = component }
                return value
            }
        }
        let positions = mesh.positions
        let normals = vectors(.normal), tangents = vectors(.tangent), colors = vectors(.color)
        let coordinates = (0..<8).map { vectors(.textureCoordinate($0)) }
        var parts: [MeshResource.Part] = []
        for (number, submesh) in mesh.submeshes.enumerated() {
            let triangles = mesh.triangles(in: submesh).flatMap { [$0.x, $0.y, $0.z] }
            let strokes = withStrokes ? mesh.strokes(in: submesh) : nil, corners = strokes?.vertices ?? triangles
            guard !corners.isEmpty else { continue }
            var part = MeshResource.Part(id: submesh.name ?? (number == 0 ? name : "\(name)[\(number)]"),
                                         materialIndex: submesh.materialIndex)
            // A part that's all of the mesh keeps its vertices' order.
            let isWhole = mesh.submeshes.count == 1 && mesh.indices != nil
            var vertices = isWhole ? Array(0..<mesh.vertexCount) : []
            var known: [Int: UInt32] = [:]
            let indices = corners.map { vertex -> UInt32 in
                if isWhole { return UInt32(vertex) }
                if let index = known[vertex] { return index }
                known[vertex] = UInt32(vertices.count)
                vertices.append(vertex)
                return UInt32(vertices.count - 1)
            }
            if let strokes {
                part.strokes = (strokes.primitive, indices)
            } else {
                part.triangleIndices = MeshBuffers.TriangleIndices(indices)
            }
            part.positions = MeshBuffer(vertices.map { positions[$0] })
            if let normals { part.normals = MeshBuffer(vertices.map { normals[$0].xyz }) }
            if let normals, let tangents {
                part.tangents = MeshBuffer(vertices.map { tangents[$0].xyz })
                part.bitangents = MeshBuffer(vertices.map { normals[$0].xyz.cross(tangents[$0].xyz) * tangents[$0].w })
            }
            if let colors { part[MeshBuffers.colors] = MeshBuffer(vertices.map { colors[$0] }) }
            for (set, values) in coordinates.enumerated() {
                guard let values else { continue }
                part[MeshBuffers.textureCoordinates(set)] = MeshBuffer(vertices.map { SIMD2(values[$0].x, 1 - values[$0].y) })
            }
            adding(&part, vertices)
            parts.append(part)
        }
        return parts
    }
}

private extension SceneCore.MeshBuffer {

    /// A submesh's lines, two vertices each, or its points; nil for triangles.
    func strokes(in submesh: Submesh) -> (primitive: PrimitiveType, vertices: [Int])? {
        let vertices = submesh.range.map { vertex(at: $0) }
        switch submesh.primitive {
        case .triangles, .triangleStrip: return nil
        case .points: return (.points, vertices)
        case .lines: return (.lines, Array(vertices.dropLast(vertices.count % 2)))
        case .lineStrip: return (.lines, zip(vertices, vertices.dropFirst()).flatMap { [$0, $1] })
        }
    }
}

private extension MeshResource.Part {

    /// A set of texture coordinates, however it's held.
    func coordinates(_ set: Int) -> MeshBuffers.TextureCoordinates? {
        if let coordinates = self[MeshBuffers.textureCoordinates(set)] { return coordinates }
        let semantics = [2: MeshBuffers.uv2, 3: MeshBuffers.uv3, 4: MeshBuffers.uv4, 5: MeshBuffers.uv5, 6: MeshBuffers.uv6, 7: MeshBuffers.uv7]
        return semantics[set].flatMap { self[$0] }.map { MeshBuffer($0.elements.map { SIMD2($0.x, $0.y) }) }
    }
}

extension SIMD3<Float> {
    var normalizedOrZero: SIMD3<Float> { length > 0 ? normalized : .zero }
}

// MARK: - Deformation

/// Where one of a mesh's parts is in what's drawn, for each of its model's instances.
struct MeshPartRange {
    var model: String
    var instance: String
    var part: String
    var vertices: Range<Int>
    /// The instance's place, which its vertices are drawn at already.
    var transform: Matrix4x4
}

/// What blend shapes and joints do to a mesh, part by part. The vertices are moved here, not by the GPU.
struct MeshDeformation {

    struct Shape {
        var name: String
        var offsets: [SIMD3<Float>]
        var normals: [SIMD3<Float>]?
        var tangents: [SIMD3<Float>]?
    }

    struct Part {
        /// What `BlendShapeWeightsSet` knows its weights by.
        var weights: String
        var base: Int
        var count: Int
        /// The instance's place, which its vertices are drawn at already.
        var transform: Matrix4x4
        var shapes: [Shape]
        var skeleton: String?
        var influences: [MeshJointInfluence]
        var influencesPerVertex: Int
    }

    var parts: [Part]
    var skeletons: MeshSkeletonCollection

    /// The mesh as weights and poses leave it: all of it, or the parts that start at some vertices.
    func deform(_ mesh: SceneCore.MeshBuffer, weights: BlendShapeWeightsSet?, poses: SkeletalPoseSet?, only bases: Set<Int>? = nil,
                turningNormals: Bool = true) -> SceneCore.MeshBuffer {
        guard var positions = mesh.streams.first(where: { $0.semantic == .position })?.data else { return mesh }
        var normals = mesh.stream(.normal)?.data, tangents = mesh.stream(.tangent)?.data
        func get(_ data: [Float], _ vertex: Int, _ stride: Int) -> SIMD3<Float> {
            SIMD3(data[vertex * stride], data[vertex * stride + 1], data[vertex * stride + 2])
        }
        func set(_ value: SIMD3<Float>, _ data: inout [Float], _ vertex: Int, _ stride: Int) {
            for i in 0..<3 { data[vertex * stride + i] = value[i] }
        }
        for part in parts where bases?.contains(part.base) ?? true {
            if let data = weights?[part.weights] {
                for shape in part.shapes {
                    guard let weight = data[shape.name], weight != 0 else { continue }
                    for (index, offset) in shape.offsets.enumerated() where offset != .zero {
                        set(get(positions, part.base + index, 3) + part.transform.transformDirection(offset) * weight,
                            &positions, part.base + index, 3)
                    }
                    guard turningNormals else { continue }
                    if normals != nil, let turns = shape.normals {
                        for (index, turn) in turns.enumerated() where turn != .zero {
                            set(get(normals!, part.base + index, 3) + turn * weight, &normals!, part.base + index, 3)
                        }
                    }
                    if tangents != nil, let turns = shape.tangents {
                        for (index, turn) in turns.enumerated() where turn != .zero {
                            set(get(tangents!, part.base + index, 4) + turn * weight, &tangents!, part.base + index, 4)
                        }
                    }
                }
            }
            guard let skeleton = part.skeleton.flatMap({ skeletons[$0] }), !part.influences.isEmpty,
                  let pose = poses?[skeleton.id] ?? poses?.default else { continue }
            let back = part.transform.inverted ?? .identity
            let joints = skeleton.skinningMatrices(Array(pose.jointTransforms)).map { part.transform * $0 * back }
            for index in 0..<part.count {
                var sum = Matrix4x4(.zero, .zero, .zero, .zero)
                var total: Float = 0
                let first = index * part.influencesPerVertex
                for influence in part.influences.dropFirst(first).prefix(part.influencesPerVertex)
                where influence.weight != 0 && joints.indices.contains(influence.jointIndex) {
                    let m = joints[influence.jointIndex], w = influence.weight
                    sum.columns.0 += m.columns.0 * w
                    sum.columns.1 += m.columns.1 * w
                    sum.columns.2 += m.columns.2 * w
                    sum.columns.3 += m.columns.3 * w
                    total += w
                }
                guard total > 0 else { continue }
                let vertex = part.base + index
                let moved = sum * SIMD4(get(positions, vertex, 3), 1) / total
                set(moved.xyz, &positions, vertex, 3)
                guard turningNormals else { continue }
                if normals != nil {
                    set(sum.normalMatrix.transformDirection(get(normals!, vertex, 3)).normalizedOrZero, &normals!, vertex, 3)
                }
                if tangents != nil {
                    set(sum.transformDirection(get(tangents!, vertex, 4)).normalizedOrZero, &tangents!, vertex, 4)
                }
            }
        }
        let streams = mesh.streams.map { stream in
            switch stream.semantic {
            case .position: VertexStream(semantic: .position, componentCount: 3, data: positions)
            case .normal: VertexStream(semantic: .normal, componentCount: stream.componentCount, data: normals!)
            case .tangent: VertexStream(semantic: .tangent, componentCount: 4, data: tangents!)
            default: stream
            }
        }
        // The bounds stay as they were made: RealityKit's don't follow a pose either.
        return SceneCore.MeshBuffer(vertexCount: mesh.vertexCount, streams: streams, indices: mesh.indices,
                                    submeshes: mesh.submeshes, bounds: mesh.bounds)
    }
}

/// An entity's mesh as its weights and poses last left it, so it's deformed only when they change.
final class DeformedMesh {

    private var source: ResourceKey?
    private var weights: BlendShapeWeightsSet?
    private var poses: SkeletalPoseSet?
    private(set) var key = ResourceKey.unique()
    private(set) var mesh = SceneCore.MeshBuffer.empty
    /// What deformed it, if not its poses and weights alone.
    private var deformers: [MeshDeformationStack]?

    func update(_ resource: MeshResource, _ component: MeshDeformerComponent, weights: BlendShapeWeightsSet?, poses: SkeletalPoseSet?) {
        guard component.runsEveryFrame || source != resource.key || self.weights != weights || self.poses != poses
                || deformers != component.deformations else { return }
        source = resource.key
        self.weights = weights
        self.poses = poses
        deformers = component.deformations
        mesh = component.deform(resource, weights: weights, poses: poses)
        key.revision &+= 1
    }

    func update(_ resource: MeshResource, _ deformation: MeshDeformation, weights: BlendShapeWeightsSet?, poses: SkeletalPoseSet?) {
        guard source != resource.key || self.weights != weights || self.poses != poses || deformers != nil else { return }
        deformers = nil
        source = resource.key
        self.weights = weights
        self.poses = poses
        mesh = deformation.deform(resource.mesh, weights: weights, poses: poses)
        key.revision &+= 1
    }
}

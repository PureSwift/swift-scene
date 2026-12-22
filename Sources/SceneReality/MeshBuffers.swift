import SceneCore

/// A buffer of vertices' or faces' values, as RealityKit's `MeshBuffer`.
public struct MeshBuffer<Element>: Sequence {

    public struct Iterator: IteratorProtocol {
        var elements: IndexingIterator<[Element]>

        public mutating func next() -> Element? { elements.next() }
    }

    public let elements: [Element]

    /// What there's a value for: each vertex, unless it's told otherwise.
    public var rate: MeshBuffers.Rate = .vertex

    public init<S: Sequence>(_ elements: S) where S.Element == Element {
        self.elements = Array(elements)
    }

    /// The elements at indices, in their order.
    public init(elements: [Element], indices: [UInt32]) {
        self.elements = indices.map { elements[Int($0)] }
    }

    public var count: Int { elements.count }

    public func makeIterator() -> Iterator {
        Iterator(elements: elements.makeIterator())
    }

    /// The same values, for each of something else.
    public func usingRate(_ rate: MeshBuffers.Rate) -> MeshBuffer<Element> {
        var copy = self
        copy.rate = rate
        return copy
    }

    public func forEach(_ body: (Element, Element) throws -> Void) rethrows {
        for i in stride(from: 0, to: count - 1, by: 2) { try body(elements[i], elements[i + 1]) }
    }

    public func forEach(_ body: (Element, Element, Element) throws -> Void) rethrows {
        for i in stride(from: 0, to: count - 2, by: 3) { try body(elements[i], elements[i + 1], elements[i + 2]) }
    }

    public func forEach(_ body: (Element, Element, Element, Element) throws -> Void) rethrows {
        for i in stride(from: 0, to: count - 3, by: 4) {
            try body(elements[i], elements[i + 1], elements[i + 2], elements[i + 3])
        }
    }
}

extension MeshBuffer: Equatable where Element: Equatable {}

/// How much one joint moves one vertex, as RealityKit's `MeshJointInfluence`.
public struct MeshJointInfluence: Hashable, Sendable {
    public var jointIndex: Int
    public var weight: Float

    public init() {
        self.init(jointIndex: 0, weight: 0)
    }

    public init(jointIndex: Int, weight: Float) {
        self.jointIndex = jointIndex
        self.weight = weight
    }
}

/// The kinds of buffers a mesh is made of, as RealityKit's `MeshBuffers`.
public enum MeshBuffers {
    public typealias Positions = MeshBuffer<SIMD3<Float>>
    public typealias Normals = MeshBuffer<SIMD3<Float>>
    public typealias Tangents = MeshBuffer<SIMD3<Float>>
    public typealias Bitangents = MeshBuffer<SIMD3<Float>>
    public typealias TextureCoordinates = MeshBuffer<SIMD2<Float>>
    public typealias UVs = MeshBuffer<SIMD4<Float>>
    public typealias TriangleIndices = MeshBuffer<UInt32>
    public typealias JointInfluences = MeshBuffer<MeshJointInfluence>
    public typealias BlendShapeOffsets = MeshBuffer<SIMD3<Float>>

    /// What a buffer has a value for.
    public enum Rate: Hashable, Sendable {
        case vertex
        case face
        /// Each corner of each face.
        case faceVarying
    }

    public enum ElementType: Hashable, Sendable {
        case int8, uInt8, int16, uInt16, int32, uInt32
        case float, double
        case simd2Float, simd3Float, simd4Float
        case jointInfluence

        static func of(_ type: Any.Type) -> ElementType? {
            switch type {
            case is Int8.Type: .int8
            case is UInt8.Type: .uInt8
            case is Int16.Type: .int16
            case is UInt16.Type: .uInt16
            case is Int32.Type: .int32
            case is UInt32.Type: .uInt32
            case is Float.Type: .float
            case is Double.Type: .double
            case is SIMD2<Float>.Type: .simd2Float
            case is SIMD3<Float>.Type: .simd3Float
            case is SIMD4<Float>.Type: .simd4Float
            case is MeshJointInfluence.Type: .jointInfluence
            default: nil
            }
        }
    }

    /// What names a buffer.
    public struct Identifier: Hashable, Sendable, CustomStringConvertible {
        public let name: String
        public let isCustom: Bool
        public let isBlendShape: Bool

        init(_ name: String, isCustom: Bool = false, isBlendShape: Bool = false) {
            self.name = name
            self.isCustom = isCustom
            self.isBlendShape = isBlendShape
        }

        public var description: String { isCustom ? "\"\(name)\"" : name }

        static func uv(_ index: Int) -> Identifier { Identifier(index == 0 ? "vertexUV" : "vertexUV\(index)") }

        public static let positions = Identifier("vertexPosition")
        public static let normals = Identifier("vertexNormal")
        public static let tangents = Identifier("vertexTangent")
        public static let bitangents = Identifier("vertexBitangent")
        public static let textureCoordinates = uv(0)
        public static let textureCoordinates1 = uv(1)
        public static let textureCoordinates2 = uv(2)
        public static let textureCoordinates3 = uv(3)
        public static let textureCoordinates4 = uv(4)
        public static let textureCoordinates5 = uv(5)
        public static let textureCoordinates6 = uv(6)
        public static let textureCoordinates7 = uv(7)
        public static let uv2 = uv(2)
        public static let uv3 = uv(3)
        public static let uv4 = uv(4)
        public static let uv5 = uv(5)
        public static let uv6 = uv(6)
        public static let uv7 = uv(7)
        public static let triangleIndices = Identifier("indexTriangles")
        public static let jointInfluences = Identifier("skinnedAnimationJointInfluences")
    }

    /// A buffer's name and what it holds.
    public struct Semantic<Element>: MeshBufferSemantic, Sendable {
        public typealias ID = Identifier

        public let id: Identifier

        init(_ id: Identifier) {
            self.id = id
        }
    }

    public static let positions = Semantic<SIMD3<Float>>(.positions)
    public static let normals = Semantic<SIMD3<Float>>(.normals)
    public static let tangents = Semantic<SIMD3<Float>>(.tangents)
    public static let bitangents = Semantic<SIMD3<Float>>(.bitangents)
    public static let textureCoordinates = Semantic<SIMD2<Float>>(.textureCoordinates)
    public static let textureCoordinates1 = Semantic<SIMD2<Float>>(.textureCoordinates1)
    public static let textureCoordinates2 = Semantic<SIMD2<Float>>(.textureCoordinates2)
    public static let textureCoordinates3 = Semantic<SIMD2<Float>>(.textureCoordinates3)
    public static let textureCoordinates4 = Semantic<SIMD2<Float>>(.textureCoordinates4)
    public static let textureCoordinates5 = Semantic<SIMD2<Float>>(.textureCoordinates5)
    public static let textureCoordinates6 = Semantic<SIMD2<Float>>(.textureCoordinates6)
    public static let textureCoordinates7 = Semantic<SIMD2<Float>>(.textureCoordinates7)
    public static let uv2 = Semantic<SIMD4<Float>>(.uv2)
    public static let uv3 = Semantic<SIMD4<Float>>(.uv3)
    public static let uv4 = Semantic<SIMD4<Float>>(.uv4)
    public static let uv5 = Semantic<SIMD4<Float>>(.uv5)
    public static let uv6 = Semantic<SIMD4<Float>>(.uv6)
    public static let uv7 = Semantic<SIMD4<Float>>(.uv7)
    public static let triangleIndices = Semantic<UInt32>(.triangleIndices)
    public static let jointInfluences = Semantic<MeshJointInfluence>(.jointInfluences)

    public static func textureCoordinates(_ index: Int) -> Semantic<SIMD2<Float>> {
        Semantic(.uv(index))
    }

    public static func blendShapeOffsets(named name: String) -> Semantic<SIMD3<Float>> {
        Semantic(Identifier(name, isBlendShape: true))
    }

    /// A colour for each vertex, which RealityKit has no buffer for.
    static let colors = custom("vertexColor", type: SIMD4<Float>.self)

    /// How a blend shape turns each vertex's normal and tangent, which RealityKit has no buffers for either.
    static func blendShapeNormals(named name: String) -> Semantic<SIMD3<Float>> {
        custom("blendShapeNormal:\(name)", type: SIMD3<Float>.self)
    }

    static func blendShapeTangents(named name: String) -> Semantic<SIMD3<Float>> {
        custom("blendShapeTangent:\(name)", type: SIMD3<Float>.self)
    }

    /// A buffer of an app's own.
    public static func custom<Value>(_ name: String, type: Value.Type) -> Semantic<Value> {
        Semantic(Identifier(name, isCustom: true))
    }
}

/// A buffer's name and, as its `Element`, what it holds.
public protocol MeshBufferSemantic: Identifiable where ID == MeshBuffers.Identifier {
    associatedtype Element
    var id: MeshBuffers.Identifier { get }
}

/// A buffer of anything, as RealityKit's `AnyMeshBuffer`.
public struct AnyMeshBuffer: Identifiable {
    public let id: MeshBuffers.Identifier
    public let count: Int
    public let rate: MeshBuffers.Rate
    public let elementType: MeshBuffers.ElementType
    let buffer: Any

    /// Nil for elements of a type meshes don't hold.
    init?<Element>(_ buffer: MeshBuffer<Element>, id: MeshBuffers.Identifier) {
        guard let type = MeshBuffers.ElementType.of(Element.self) else { return nil }
        self.id = id
        self.buffer = buffer
        count = buffer.count
        rate = buffer.rate
        elementType = type
    }

    /// The buffer, when it holds these.
    public func get<Value>(_ type: Value.Type = Value.self) -> MeshBuffer<Value>? {
        buffer as? MeshBuffer<Value>
    }
}

/// What has buffers: a mesh's parts and descriptors.
public protocol MeshBufferContainer {

    var buffers: [MeshBuffers.Identifier: AnyMeshBuffer] { get }

    /// The names of its blend shapes, in the order they were given.
    var blendShapeNames: [String] { get }

    /// The buffer of a kind; setting a type of element meshes don't hold removes it.
    subscript<S: MeshBufferSemantic>(semantic: S) -> MeshBuffer<S.Element>? { get set }
}

public extension MeshBufferContainer {

    /// The vertices' positions; empty until they're set.
    var positions: MeshBuffers.Positions {
        get { self[MeshBuffers.positions] ?? MeshBuffers.Positions([]) }
        set { self[MeshBuffers.positions] = newValue }
    }

    var normals: MeshBuffers.Normals? {
        get { self[MeshBuffers.normals] }
        set { self[MeshBuffers.normals] = newValue }
    }

    var tangents: MeshBuffers.Tangents? {
        get { self[MeshBuffers.tangents] }
        set { self[MeshBuffers.tangents] = newValue }
    }

    var bitangents: MeshBuffers.Tangents? {
        get { self[MeshBuffers.bitangents] }
        set { self[MeshBuffers.bitangents] = newValue }
    }

    var textureCoordinates: MeshBuffers.TextureCoordinates? {
        get { self[MeshBuffers.textureCoordinates] }
        set { self[MeshBuffers.textureCoordinates] = newValue }
    }

    var textureCoordinates1: MeshBuffers.TextureCoordinates? {
        get { self[MeshBuffers.textureCoordinates1] }
        set { self[MeshBuffers.textureCoordinates1] = newValue }
    }

    var textureCoordinates2: MeshBuffers.TextureCoordinates? {
        get { self[MeshBuffers.textureCoordinates2] }
        set { self[MeshBuffers.textureCoordinates2] = newValue }
    }

    var textureCoordinates3: MeshBuffers.TextureCoordinates? {
        get { self[MeshBuffers.textureCoordinates3] }
        set { self[MeshBuffers.textureCoordinates3] = newValue }
    }

    var textureCoordinates4: MeshBuffers.TextureCoordinates? {
        get { self[MeshBuffers.textureCoordinates4] }
        set { self[MeshBuffers.textureCoordinates4] = newValue }
    }

    var textureCoordinates5: MeshBuffers.TextureCoordinates? {
        get { self[MeshBuffers.textureCoordinates5] }
        set { self[MeshBuffers.textureCoordinates5] = newValue }
    }

    var textureCoordinates6: MeshBuffers.TextureCoordinates? {
        get { self[MeshBuffers.textureCoordinates6] }
        set { self[MeshBuffers.textureCoordinates6] = newValue }
    }

    var textureCoordinates7: MeshBuffers.TextureCoordinates? {
        get { self[MeshBuffers.textureCoordinates7] }
        set { self[MeshBuffers.textureCoordinates7] = newValue }
    }

    var uv2: MeshBuffers.UVs? {
        get { self[MeshBuffers.uv2] }
        set { self[MeshBuffers.uv2] = newValue }
    }

    var uv3: MeshBuffers.UVs? {
        get { self[MeshBuffers.uv3] }
        set { self[MeshBuffers.uv3] = newValue }
    }

    var uv4: MeshBuffers.UVs? {
        get { self[MeshBuffers.uv4] }
        set { self[MeshBuffers.uv4] = newValue }
    }

    var uv5: MeshBuffers.UVs? {
        get { self[MeshBuffers.uv5] }
        set { self[MeshBuffers.uv5] = newValue }
    }

    var uv6: MeshBuffers.UVs? {
        get { self[MeshBuffers.uv6] }
        set { self[MeshBuffers.uv6] = newValue }
    }

    var uv7: MeshBuffers.UVs? {
        get { self[MeshBuffers.uv7] }
        set { self[MeshBuffers.uv7] = newValue }
    }

    /// How far a blend shape moves each vertex.
    func blendShapeOffsets(named name: String) -> MeshBuffers.BlendShapeOffsets? {
        self[MeshBuffers.blendShapeOffsets(named: name)]
    }

    mutating func setBlendShapeOffsets(named name: String, buffer: MeshBuffers.BlendShapeOffsets?) {
        self[MeshBuffers.blendShapeOffsets(named: name)] = buffer
    }
}

/// The buffers of a part or a descriptor.
struct MeshBufferStorage {

    private(set) var buffers: [MeshBuffers.Identifier: AnyMeshBuffer] = [:]

    private(set) var blendShapeNames: [String] = []

    subscript<S: MeshBufferSemantic>(semantic: S) -> MeshBuffer<S.Element>? {
        get { buffers[semantic.id]?.get() }
        set {
            buffers[semantic.id] = newValue.flatMap { AnyMeshBuffer($0, id: semantic.id) }
            guard semantic.id.isBlendShape else { return }
            let name = semantic.id.name
            if buffers[semantic.id] == nil {
                blendShapeNames.removeAll { $0 == name }
            } else if !blendShapeNames.contains(name) {
                blendShapeNames.append(name)
            }
        }
    }
}

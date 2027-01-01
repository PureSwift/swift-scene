import Foundation
import SceneCore
import SceneGraph

// MARK: - Sources

/// One attribute of a geometry's vertices, as SceneKit's `SCNGeometrySource`, kept as floats.
public final class SCNGeometrySource: NSObject {

    public struct Semantic: RawRepresentable, Hashable, Sendable {

        public let rawValue: String

        public init(rawValue: String) {
            self.rawValue = rawValue
        }

        public static let vertex = Semantic(rawValue: "kGeometrySourceSemanticVertex")
        public static let normal = Semantic(rawValue: "kGeometrySourceSemanticNormal")
        public static let color = Semantic(rawValue: "kGeometrySourceSemanticColor")
        public static let texcoord = Semantic(rawValue: "kGeometrySourceSemanticTexcoord")
        public static let tangent = Semantic(rawValue: "kGeometrySourceSemanticTangent")
        public static let vertexCrease = Semantic(rawValue: "kGeometrySourceSemanticVertexCrease")
        public static let edgeCrease = Semantic(rawValue: "kGeometrySourceSemanticEdgeCrease")
        public static let boneWeights = Semantic(rawValue: "kGeometrySourceSemanticBoneWeights")
        public static let boneIndices = Semantic(rawValue: "kGeometrySourceSemanticBoneIndices")
    }

    public let semantic: Semantic

    /// The attribute's values: `componentsPerVector` floats a vertex.
    public let values: [Float]

    public let vectorCount: Int

    public let componentsPerVector: Int

    public init(semantic: Semantic, values: [Float], componentsPerVector: Int) {
        precondition(componentsPerVector > 0 && values.count % componentsPerVector == 0, "A source's values are whole vectors")
        self.semantic = semantic
        self.values = values
        self.componentsPerVector = componentsPerVector
        self.vectorCount = values.count / componentsPerVector
        super.init()
    }

    public convenience init(vertices: [SCNVector3]) {
        self.init(semantic: .vertex, values: vertices.flatMap { [$0.x, $0.y, $0.z] }, componentsPerVector: 3)
    }

    public convenience init(normals: [SCNVector3]) {
        self.init(semantic: .normal, values: normals.flatMap { [$0.x, $0.y, $0.z] }, componentsPerVector: 3)
    }

    public convenience init(textureCoordinates: [CGPoint]) {
        self.init(semantic: .texcoord, values: textureCoordinates.flatMap { [Float($0.x), Float($0.y)] }, componentsPerVector: 2)
    }

    /// Values read from bytes: floats of 4 or 8 bytes, or unsigned integers of 1, 2 or 4 bytes (as they are, not
    /// normalized). Each vector starts `dataStride` bytes after the last, from `dataOffset`.
    public convenience init(
        data: Data,
        semantic: Semantic,
        vectorCount: Int,
        usesFloatComponents: Bool,
        componentsPerVector: Int,
        bytesPerComponent: Int,
        dataOffset: Int,
        dataStride: Int
    ) {
        let bytes = [UInt8](data)
        var values: [Float] = []
        values.reserveCapacity(vectorCount * componentsPerVector)
        for vector in 0..<vectorCount {
            for component in 0..<componentsPerVector {
                let start = dataOffset + vector * dataStride + component * bytesPerComponent
                guard start + bytesPerComponent <= bytes.count else {
                    values.append(0)
                    continue
                }
                var bits: UInt64 = 0
                for byte in 0..<bytesPerComponent {
                    bits |= UInt64(bytes[start + byte]) << (8 * UInt64(byte))
                }
                switch (usesFloatComponents, bytesPerComponent) {
                case (true, 4): values.append(Float(bitPattern: UInt32(truncatingIfNeeded: bits)))
                case (true, 8): values.append(Float(Double(bitPattern: bits)))
                default: values.append(Float(bits))
                }
            }
        }
        self.init(semantic: semantic, values: values, componentsPerVector: componentsPerVector)
    }

    /// The source a mesh's stream is; nil for one SceneKit has no name for.
    convenience init?(_ stream: VertexStream) {
        let semantic: Semantic
        switch stream.semantic {
        case .position: semantic = .vertex
        case .normal: semantic = .normal
        case .tangent: semantic = .tangent
        case .color: semantic = .color
        case .textureCoordinate: semantic = .texcoord
        case .jointIndices: semantic = .boneIndices
        case .jointWeights: semantic = .boneWeights
        case .custom(let name): semantic = Semantic(rawValue: name)
        case .bitangent: return nil
        }
        self.init(semantic: semantic, values: stream.data, componentsPerVector: stream.componentCount)
    }

    var vertexSemantic: VertexSemantic {
        switch semantic {
        case .vertex: .position
        case .normal: .normal
        case .color: .color
        case .texcoord: .textureCoordinate(0)
        case .tangent: .tangent
        case .boneWeights: .jointWeights
        case .boneIndices: .jointIndices
        default: .custom(semantic.rawValue)
        }
    }
}

// MARK: - Elements

/// What an element's vertices make, as SceneKit's.
public enum SCNGeometryPrimitiveType: Int, Sendable {
    case triangles = 0
    case triangleStrip = 1
    case line = 2
    case point = 3
    case polygon = 4
}

/// How a geometry's vertices make primitives, as SceneKit's `SCNGeometryElement`: one submesh, with its own material.
public final class SCNGeometryElement: NSObject {

    public typealias PrimitiveType = SCNGeometryPrimitiveType

    public let primitiveType: SCNGeometryPrimitiveType

    public let indices: [Int]

    public init<Index: BinaryInteger>(indices: [Index], primitiveType: SCNGeometryPrimitiveType) {
        self.indices = indices.map { Int($0) }
        self.primitiveType = primitiveType
        super.init()
    }

    /// Indices read from bytes, `bytesPerIndex` (1, 2 or 4) each, little-endian.
    public convenience init(data: Data?, primitiveType: SCNGeometryPrimitiveType, primitiveCount: Int, bytesPerIndex: Int) {
        let bytes = [UInt8](data ?? Data())
        let count = bytes.count / max(bytesPerIndex, 1)
        let indices: [Int] = (0..<count).map { i in
            (0..<bytesPerIndex).reduce(0) { $0 | Int(bytes[i * bytesPerIndex + $1]) << (8 * $1) }
        }
        self.init(indices: indices, primitiveType: primitiveType)
    }

    public var primitiveCount: Int {
        switch primitiveType {
        case .triangles: indices.count / 3
        case .triangleStrip: max(indices.count - 2, 0)
        case .line: indices.count / 2
        case .point: indices.count
        case .polygon: 0
        }
    }

    /// The element a mesh's submesh is; a line strip's as separate lines.
    convenience init(_ submesh: Submesh, of mesh: MeshBuffer) {
        let indices = submesh.range.map { mesh.vertex(at: $0) }
        switch submesh.primitive {
        case .triangles: self.init(indices: indices, primitiveType: .triangles)
        case .triangleStrip: self.init(indices: indices, primitiveType: .triangleStrip)
        case .lines: self.init(indices: indices, primitiveType: .line)
        case .lineStrip: self.init(indices: zip(indices, indices.dropFirst()).flatMap { [$0, $1] }, primitiveType: .line)
        case .points: self.init(indices: indices, primitiveType: .point)
        }
    }

    var meshPrimitive: PrimitiveType_ {
        switch primitiveType {
        case .triangles, .polygon: .triangles
        case .triangleStrip: .triangleStrip
        case .line: .lines
        case .point: .points
        }
    }
}

typealias PrimitiveType_ = SceneCore.PrimitiveType

// MARK: - Geometry

/// What a node shows, as SceneKit's `SCNGeometry`, over a SceneGraph `Geometry`: a mesh and its materials.
public class SCNGeometry: NSObject, NSCopying {

    /// The geometry in swift-scene's terms.
    public let sceneGraphGeometry: Geometry

    private var materialList: [SCNMaterial]

    private var sourceList: [SCNGeometrySource] = []

    private var elementList: [SCNGeometryElement] = []

    public override convenience init() {
        self.init(wrapping: Geometry(.mesh(.empty)), materials: [])
    }

    /// The SceneKit face of a SceneGraph geometry, which it shares, its materials as `materials`.
    public convenience init(wrapping geometry: Geometry) {
        self.init(wrapping: geometry, materials: geometry.materials.map(SCNMaterial.init(wrapping:)))
    }

    init(wrapping geometry: Geometry, materials: [SCNMaterial]) {
        sceneGraphGeometry = geometry
        materialList = materials
        super.init()
        sceneGraphGeometry.materials = materials.map(\.sceneGraphMaterial)
    }

    /// A mesh from vertex sources and elements. Each element is a submesh with its own material, in order; a polygon
    /// element draws as triangles.
    public convenience init(sources: [SCNGeometrySource], elements: [SCNGeometryElement]?) {
        self.init(wrapping: Geometry(.mesh(SCNGeometry.mesh(sources: sources, elements: elements ?? []))), materials: [])
        sourceList = sources
        elementList = elements ?? []
    }

    static func mesh(sources: [SCNGeometrySource], elements: [SCNGeometryElement]) -> MeshBuffer {
        let vertexCount = sources.first { $0.semantic == .vertex }?.vectorCount ?? sources.first?.vectorCount ?? 0
        var channel = 0
        var streams: [VertexStream] = []
        for source in sources where source.vectorCount == vertexCount {
            var semantic = source.vertexSemantic
            if source.semantic == .texcoord {
                semantic = .textureCoordinate(channel)
                channel += 1
            }
            guard !streams.contains(where: { $0.semantic == semantic }) else { continue }
            streams.append(VertexStream(semantic: semantic, componentCount: source.componentsPerVector, data: source.values))
        }
        var indices: [Int] = []
        var submeshes: [Submesh] = []
        for (index, element) in elements.enumerated() {
            let start = indices.count
            indices += element.indices
            submeshes.append(Submesh(primitive: element.meshPrimitive, range: start..<indices.count, materialIndex: index))
        }
        if elements.isEmpty {
            submeshes = [Submesh(primitive: .triangles, range: 0..<vertexCount, materialIndex: 0)]
            return MeshBuffer(vertexCount: vertexCount, streams: streams, submeshes: submeshes)
        }
        return MeshBuffer(vertexCount: vertexCount, streams: streams, indices: IndexBuffer(indices), submeshes: submeshes)
    }

    /// A copy sharing the mesh and the materials, as SceneKit's: set the copy's `materials` to change only its own.
    public func copy(with zone: NSZone? = nil) -> Any {
        let copy = SCNGeometry(wrapping: Geometry(sceneGraphGeometry.source), materials: materialList)
        copy.name = name
        copy.sourceList = sourceList
        copy.elementList = elementList
        return copy
    }

    public var name: String? {
        get { sceneGraphGeometry.name }
        set { sceneGraphGeometry.name = newValue }
    }

    /// The materials, one for each element in turn, repeating when there are fewer.
    public var materials: [SCNMaterial] {
        get { materialList }
        set {
            materialList = newValue
            sceneGraphGeometry.materials = newValue.map(\.sceneGraphMaterial)
        }
    }

    public var firstMaterial: SCNMaterial? {
        get {
            if materialList.isEmpty { materials = [SCNMaterial()] }
            return materialList.first
        }
        set {
            guard let newValue else {
                materials = []
                return
            }
            if materialList.isEmpty { materials = [newValue] } else { materials[0] = newValue }
        }
    }

    public func material(named name: String) -> SCNMaterial? {
        materialList.first { $0.name == name }
    }

    /// What the geometry was made from, or, for a built-in shape or one from a file, what its mesh holds.
    public var sources: [SCNGeometrySource] {
        sourceList.isEmpty ? sceneGraphGeometry.mesh.streams.compactMap(SCNGeometrySource.init) : sourceList
    }

    public var elements: [SCNGeometryElement] {
        guard sourceList.isEmpty else { return elementList }
        let mesh = sceneGraphGeometry.mesh
        return mesh.submeshes.map { SCNGeometryElement($0, of: mesh) }
    }

    public var elementCount: Int { max(elementList.count, sceneGraphGeometry.mesh.submeshes.count) }

    public func element(at elementIndex: Int) -> SCNGeometryElement {
        elements[elementIndex]
    }

    public func sources(for semantic: SCNGeometrySource.Semantic) -> [SCNGeometrySource] {
        sources.filter { $0.semantic == semantic }
    }

    /// The mesh's bounds, in its own space.
    public var boundingBox: (min: SCNVector3, max: SCNVector3) {
        let box = sceneGraphGeometry.boundingBox
        return box.isEmpty ? (SCNVector3Zero, SCNVector3Zero) : (SCNVector3(box.min), SCNVector3(box.max))
    }

    /// Replaces a built-in shape's mesh with its dimensions now.
    func reshape(_ primitive: Primitive) {
        sceneGraphGeometry.source = .primitive(primitive)
    }
}

// MARK: - Built-in shapes

/// A box, its faces' materials in SceneKit's order: front (+z), right, back, left, top, bottom, its edges and corners
/// rounded by `chamferRadius` in `chamferSegmentCount` steps.
public final class SCNBox: SCNGeometry {

    public var width: CGFloat { didSet { update() } }
    public var height: CGFloat { didSet { update() } }
    public var length: CGFloat { didSet { update() } }
    public var chamferRadius: CGFloat { didSet { update() } }
    public var chamferSegmentCount: Int = 5 { didSet { update() } }

    public init(width: CGFloat, height: CGFloat, length: CGFloat, chamferRadius: CGFloat) {
        (self.width, self.height, self.length, self.chamferRadius) = (width, height, length, chamferRadius)
        super.init(wrapping: Geometry(.box(width: Float(width), height: Float(height), length: Float(length),
                                           chamferRadius: Float(chamferRadius))), materials: [])
    }

    public convenience init() {
        self.init(width: 1, height: 1, length: 1, chamferRadius: 0)
    }

    private func update() {
        reshape(.box(width: Float(width), height: Float(height), length: Float(length),
                     chamferRadius: Float(chamferRadius), chamferSegmentCount: chamferSegmentCount))
    }
}

public final class SCNSphere: SCNGeometry {

    public var radius: CGFloat { didSet { update() } }
    public var segmentCount: Int = 48 { didSet { update() } }
    /// Kept, not drawn: spheres are UV spheres.
    public var isGeodesic = false

    public init(radius: CGFloat) {
        self.radius = radius
        super.init(wrapping: Geometry(.sphere(radius: Float(radius), segmentCount: 48)), materials: [])
    }

    public convenience init() {
        self.init(radius: 0.5)
    }

    private func update() {
        reshape(.sphere(radius: Float(radius), segmentCount: segmentCount))
    }
}

/// A cylinder: its materials are the side, the top and the bottom.
public final class SCNCylinder: SCNGeometry {

    public var radius: CGFloat { didSet { update() } }
    public var height: CGFloat { didSet { update() } }
    public var radialSegmentCount: Int = 48 { didSet { update() } }

    public init(radius: CGFloat, height: CGFloat) {
        (self.radius, self.height) = (radius, height)
        super.init(wrapping: Geometry(.cylinder(radius: Float(radius), height: Float(height))), materials: [])
    }

    public convenience init() {
        self.init(radius: 0.5, height: 1)
    }

    private func update() {
        reshape(.cylinder(radius: Float(radius), height: Float(height), radialSegmentCount: radialSegmentCount))
    }
}

/// A cone: its materials are the side, the top and the bottom.
public final class SCNCone: SCNGeometry {

    public var topRadius: CGFloat { didSet { update() } }
    public var bottomRadius: CGFloat { didSet { update() } }
    public var height: CGFloat { didSet { update() } }
    public var radialSegmentCount: Int = 48 { didSet { update() } }

    public init(topRadius: CGFloat, bottomRadius: CGFloat, height: CGFloat) {
        (self.topRadius, self.bottomRadius, self.height) = (topRadius, bottomRadius, height)
        super.init(wrapping: Geometry(.cone(topRadius: Float(topRadius), bottomRadius: Float(bottomRadius), height: Float(height))), materials: [])
    }

    private func update() {
        reshape(.cone(topRadius: Float(topRadius), bottomRadius: Float(bottomRadius), height: Float(height), radialSegmentCount: radialSegmentCount))
    }
}

/// A plane in x and y, facing +z.
public final class SCNPlane: SCNGeometry {

    public var width: CGFloat { didSet { update() } }
    public var height: CGFloat { didSet { update() } }
    /// Rounds the corners, in `cornerSegmentCount` steps each.
    public var cornerRadius: CGFloat = 0 { didSet { update() } }
    public var cornerSegmentCount: Int = 10 { didSet { update() } }

    public init(width: CGFloat, height: CGFloat) {
        (self.width, self.height) = (width, height)
        super.init(wrapping: Geometry(.plane(width: Float(width), height: Float(height))), materials: [])
    }

    public convenience init() {
        self.init(width: 1, height: 1)
    }

    private func update() {
        reshape(.plane(width: Float(width), height: Float(height), cornerRadius: Float(cornerRadius),
                       cornerSegmentCount: cornerSegmentCount))
    }
}

/// A tube: its materials are the outside, the inside, the top and the bottom.
public final class SCNTube: SCNGeometry {

    public var innerRadius: CGFloat { didSet { update() } }
    public var outerRadius: CGFloat { didSet { update() } }
    public var height: CGFloat { didSet { update() } }
    public var radialSegmentCount: Int = 48 { didSet { update() } }

    public init(innerRadius: CGFloat, outerRadius: CGFloat, height: CGFloat) {
        (self.innerRadius, self.outerRadius, self.height) = (innerRadius, outerRadius, height)
        super.init(wrapping: Geometry(.tube(innerRadius: Float(innerRadius), outerRadius: Float(outerRadius), height: Float(height))), materials: [])
    }

    private func update() {
        reshape(.tube(innerRadius: Float(innerRadius), outerRadius: Float(outerRadius), height: Float(height), radialSegmentCount: radialSegmentCount))
    }
}

public final class SCNTorus: SCNGeometry {

    public var ringRadius: CGFloat { didSet { update() } }
    public var pipeRadius: CGFloat { didSet { update() } }
    public var ringSegmentCount: Int = 48 { didSet { update() } }
    public var pipeSegmentCount: Int = 24 { didSet { update() } }

    public init(ringRadius: CGFloat, pipeRadius: CGFloat) {
        (self.ringRadius, self.pipeRadius) = (ringRadius, pipeRadius)
        super.init(wrapping: Geometry(.torus(ringRadius: Float(ringRadius), pipeRadius: Float(pipeRadius))), materials: [])
    }

    private func update() {
        reshape(.torus(ringRadius: Float(ringRadius), pipeRadius: Float(pipeRadius), ringSegmentCount: ringSegmentCount, pipeSegmentCount: pipeSegmentCount))
    }
}

/// A capsule; its height includes the round ends.
public final class SCNCapsule: SCNGeometry {

    public var capRadius: CGFloat { didSet { update() } }
    public var height: CGFloat { didSet { update() } }

    public init(capRadius: CGFloat, height: CGFloat) {
        (self.capRadius, self.height) = (capRadius, height)
        super.init(wrapping: Geometry(.capsule(capRadius: Float(capRadius), height: Float(height))), materials: [])
    }

    private func update() {
        reshape(.capsule(capRadius: Float(capRadius), height: Float(height)))
    }
}

/// A pyramid standing on x and z: its materials are the front, right, back and left faces and the bottom.
public final class SCNPyramid: SCNGeometry {

    public var width: CGFloat { didSet { update() } }
    public var height: CGFloat { didSet { update() } }
    public var length: CGFloat { didSet { update() } }

    public init(width: CGFloat, height: CGFloat, length: CGFloat) {
        (self.width, self.height, self.length) = (width, height, length)
        super.init(wrapping: Geometry(.pyramid(width: Float(width), height: Float(height), length: Float(length))), materials: [])
    }

    private func update() {
        reshape(.pyramid(width: Float(width), height: Float(height), length: Float(length)))
    }
}

/// The plane of x and z, facing up; a width or length of 0 reaches far. Reflections are not drawn.
public final class SCNFloor: SCNGeometry {

    public var width: CGFloat = 0 { didSet { update() } }
    public var length: CGFloat = 0 { didSet { update() } }
    public var reflectivity: CGFloat = 0.25

    public init() {
        super.init(wrapping: Geometry(.floor()), materials: [])
    }

    private func update() {
        reshape(.floor(width: Float(width), length: Float(length)))
    }
}

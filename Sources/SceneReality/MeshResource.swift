import Foundation
import SceneCore
import SceneGraph

/// The shape a model draws, as RealityKit's `MeshResource`: a SceneCore mesh, with a part for each material index.
public final class MeshResource: Resource, @unchecked Sendable {

    private let lock = NSLock()
    private var storedMesh: SceneCore.MeshBuffer
    private var storedKey = ResourceKey.unique()
    private var storedContents: Contents?
    private var storedDeformation: MeshDeformation?
    private var storedRanges: [MeshPartRange]?

    /// The low-level mesh it draws, and that mesh's revision when it was last read.
    private var followed: (mesh: LowLevelMesh, revision: UInt64)?

    /// The mesh the backends draw.
    public var mesh: SceneCore.MeshBuffer {
        lock.lock()
        defer { lock.unlock() }
        refresh()
        return storedMesh
    }

    /// The mesh's bounds, in its own space.
    public var bounds: BoundingBox { mesh.bounds }

    /// How many materials its parts use: none for a mesh without parts.
    public var expectedMaterialCount: Int {
        mesh.submeshes.map { $0.materialIndex + 1 }.max() ?? 0
    }

    /// A mesh resource for a SceneCore mesh.
    public init(mesh: SceneCore.MeshBuffer) {
        self.storedMesh = mesh
    }

    /// A mesh of contents: models drawn at each of their instances, or once each where there are none.
    public convenience init(from contents: Contents) throws {
        var contents = contents
        if contents.instances.isEmpty {
            contents.instances = MeshInstanceCollection(contents.models.map { Instance(id: "\($0.id)_instance", model: $0.id) })
        }
        let made = try contents.makeMesh()
        self.init(mesh: made.mesh)
        storedContents = contents
        storedDeformation = made.deformation
        storedRanges = made.ranges
    }

    public static func generate(from contents: Contents) throws -> MeshResource {
        try MeshResource(from: contents)
    }

    /// The models, parts and skeletons it was made of; for a shape, those its mesh amounts to.
    public var contents: Contents {
        lock.lock()
        defer { lock.unlock() }
        refresh()
        return storedContents ?? Contents(storedMesh)
    }

    /// The low-level mesh it was made from.
    public var lowLevelMesh: LowLevelMesh? {
        lock.lock()
        defer { lock.unlock() }
        return followed?.mesh
    }

    func follow(_ mesh: LowLevelMesh) {
        lock.lock()
        defer { lock.unlock() }
        followed = (mesh, mesh.revision)
    }

    /// Reads a low-level mesh again when it's changed. The lock is held.
    private func refresh() {
        guard let (mesh, revision) = followed, mesh.revision != revision else { return }
        followed = (mesh, mesh.revision)
        storedMesh = mesh.makeMesh()
        storedKey.revision &+= 1
    }

    /// What its entity's weights and poses do to it.
    var deformation: MeshDeformation? {
        lock.lock()
        defer { lock.unlock() }
        return storedDeformation
    }

    /// Where its parts' vertices are. A shape's vertices are all one part's, as RealityKit's shapes have them.
    var partRanges: [MeshPartRange] {
        lock.lock()
        defer { lock.unlock() }
        refresh()
        return storedRanges ?? [MeshPartRange(model: "MeshModel", instance: "MeshModel-0", part: "MeshPart", vertices: 0 ..< storedMesh.vertexCount, transform: .identity)]
    }

    /// A part's place among its model's.
    public func meshPartIndex(modelID: String, partID: String) -> Int? {
        contents.models[modelID]?.parts.firstIndex { $0.id == partID }
    }

    /// Replaces what everything using the resource draws.
    public func replace(with content: Contents) throws {
        let new = try MeshResource(from: content)
        lock.lock()
        defer { lock.unlock() }
        storedRanges = new.storedRanges
        storedMesh = new.storedMesh
        storedContents = new.storedContents
        followed = nil
        storedDeformation = new.storedDeformation
        storedKey.revision &+= 1
    }

    /// The key a backend keeps the mesh's buffers by; its revision changes with the mesh.
    var key: ResourceKey {
        lock.lock()
        defer { lock.unlock() }
        refresh()
        return storedKey
    }

    /// Replaces the mesh everything using the resource draws, as a skinned or animated mesh changes.
    func replace(with mesh: SceneCore.MeshBuffer) {
        lock.lock()
        defer { lock.unlock() }
        storedRanges = nil
        storedMesh = mesh
        storedContents = nil
        followed = nil
        storedDeformation = nil
        storedKey.revision &+= 1
    }

    /// A built-in shape, as one part unless each of its parts is to have a material of its own.
    /// A capsule standing along y, as collision shapes are.
    @_spi(SceneRealityEngine) public static func generateCapsule(height: Float, radius: Float) -> MeshResource {
        primitive(.capsule(capRadius: radius, height: height))
    }

    private static func primitive(_ primitive: Primitive, oneMaterial: Bool = true) -> MeshResource {
        var mesh = primitive.makeMesh()
        if oneMaterial, let first = mesh.submeshes.first, let last = mesh.submeshes.last {
            mesh.submeshes = [Submesh(range: first.range.lowerBound..<last.range.upperBound, materialIndex: 0)]
        }
        return MeshResource(mesh: mesh)
    }

    // MARK: Generated shapes

    /// A cube about the origin, its edges and corners rounded by a corner radius.
    public static func generateBox(size: Float, cornerRadius: Float = 0) -> MeshResource {
        generateBox(size: SIMD3(repeating: size), cornerRadius: cornerRadius)
    }

    public static func generateBox(size: SIMD3<Float>, cornerRadius: Float = 0) -> MeshResource {
        primitive(.box(width: size.x, height: size.y, length: size.z, chamferRadius: cornerRadius))
    }

    /// A box about the origin, its edges and corners rounded by a corner radius; with `splitFaces`, each face takes its
    /// own material: front, right, back, left, top, bottom.
    public static func generateBox(width: Float, height: Float, depth: Float, cornerRadius: Float = 0,
                                   splitFaces: Bool = false) -> MeshResource {
        primitive(.box(width: width, height: height, length: depth, chamferRadius: cornerRadius), oneMaterial: !splitFaces)
    }

    public static func generateSphere(radius: Float) -> MeshResource {
        primitive(.sphere(radius: radius))
    }

    /// A rectangle in the plane of x and y, facing +z, its corners rounded by a corner radius.
    public static func generatePlane(width: Float, height: Float, cornerRadius: Float = 0) -> MeshResource {
        primitive(.plane(width: width, height: height, cornerRadius: cornerRadius))
    }

    /// A rectangle in the plane of x and z, facing +y, its corners rounded by a corner radius; its texture covers it
    /// once, the image's top toward -z.
    public static func generatePlane(width: Float, depth: Float, cornerRadius: Float = 0) -> MeshResource {
        primitive(.horizontalPlane(width: width, length: depth, cornerRadius: cornerRadius))
    }

    /// A cylinder about the y axis, centred on the origin.
    public static func generateCylinder(height: Float, radius: Float) -> MeshResource {
        primitive(.cylinder(radius: radius, height: height))
    }

    /// A cone about the y axis, its base below the origin and its point above.
    public static func generateCone(height: Float, radius: Float) -> MeshResource {
        primitive(.cone(topRadius: 0, bottomRadius: radius, height: height))
    }

    // MARK: Meshes from descriptors

    /// A mesh of the descriptors' parts.
    public static func generate(from descriptors: [MeshDescriptor]) throws -> MeshResource {
        try MeshResource(from: descriptors)
    }

    public convenience init(from descriptors: [MeshDescriptor]) throws {
        var contents = Contents()
        for (index, descriptor) in descriptors.enumerated() {
            var id = descriptor.name.isEmpty ? "MeshModel" : descriptor.name
            if contents.models[id] != nil { id += "[\(index)]" }
            contents.models.insert(Model(id: id, parts: try descriptor.parts()))
            contents.instances.insert(Instance(id: "\(id)-0", model: id))
        }
        try self.init(from: contents)
    }
}

// MARK: - Mesh descriptors

/// One part of a mesh to make, as RealityKit's `MeshDescriptor`: its positions, the other attributes it has, its faces,
/// and the material each face takes.
public struct MeshDescriptor: MeshBufferContainer {

    /// How the positions make faces.
    public enum Primitives {
        /// Three indices a triangle, counter-clockwise from the front.
        case triangles([UInt32])
        case trianglesAndQuads(triangles: [UInt32], quads: [UInt32])
        /// Each count is how many of the indices, in turn, make a polygon.
        case polygons([UInt8], [UInt32])
    }

    /// Which material each face takes.
    public enum Materials {
        case allFaces(UInt32)
        /// One for each face, in the order the faces are given.
        case perFace([UInt32])
    }

    public var name: String
    private var storage = MeshBufferStorage()
    public var buffers: [MeshBuffers.Identifier: AnyMeshBuffer] { storage.buffers }
    public var blendShapeNames: [String] { storage.blendShapeNames }

    public subscript<S: MeshBufferSemantic>(semantic: S) -> MeshBuffer<S.Element>? {
        get { storage[semantic] }
        set { storage[semantic] = newValue }
    }

    public var primitives: Primitives?
    public var materials: Materials = .allFaces(0)

    public init(name: String = "") {
        self.name = name
        positions = MeshBuffers.Positions([])
    }

    /// A triangle: its corners' vertices, their places among the primitives' indices, and its face's number.
    struct Triangle {
        var vertices: SIMD3<Int>
        var corners: SIMD3<Int>
        var face: Int
    }

    func triangles() throws -> [Triangle] {
        let count = positions.count
        var triangles: [Triangle] = []
        var face = 0
        func fan(_ indices: [UInt32], _ range: Range<Int>, corner: Int) throws {
            for index in indices[range] where Int(index) >= count {
                throw RealityKitError.invalidMesh("\(name): index \(index) past \(count) positions")
            }
            for i in range.dropFirst().dropLast() {
                triangles.append(Triangle(vertices: SIMD3(Int(indices[range.lowerBound]), Int(indices[i]), Int(indices[i + 1])),
                                          corners: SIMD3(range.lowerBound, i, i + 1) &+ corner, face: face))
            }
            face += 1
        }
        func groups(_ indices: [UInt32], of size: Int, corner: Int = 0) throws {
            guard indices.count % size == 0 else {
                throw RealityKitError.invalidMesh("\(name): \(indices.count) indices aren't whole faces of \(size)")
            }
            for start in stride(from: 0, to: indices.count, by: size) {
                try fan(indices, start..<start + size, corner: corner)
            }
        }
        switch primitives {
        case .none:
            try groups((0..<UInt32(count - count % 3)).map { $0 }, of: 3)
        case .triangles(let indices):
            try groups(indices, of: 3)
        case let .trianglesAndQuads(tris, quads):
            try groups(tris, of: 3)
            try groups(quads, of: 4, corner: tris.count)
        case let .polygons(counts, indices):
            var start = 0
            for count in counts.map(Int.init) {
                guard start + count <= indices.count else {
                    throw RealityKitError.invalidMesh("\(name): polygon counts run past \(indices.count) indices")
                }
                try fan(indices, start..<start + count, corner: 0)
                start += count
            }
        }
        return triangles
    }

    /// A part for each material its faces take. Values given for each face, or each corner of one, are given to
    /// vertices of their own.
    func parts() throws -> [MeshResource.Part] {
        let triangles = try triangles()
        let faces = (triangles.last?.face ?? -1) + 1
        let corners = (triangles.map { $0.corners.max() }.max() ?? -1) + 1
        var isShared = true
        for (id, buffer) in buffers {
            let needed = switch buffer.rate {
            case .vertex: positions.count
            case .face: faces
            case .faceVarying: corners
            }
            guard buffer.rate == .vertex ? buffer.count == needed : buffer.count >= needed else {
                throw RealityKitError.invalidMesh("\(name): \(buffer.count) values of \(id.name) for \(needed)")
            }
            if buffer.rate != .vertex { isShared = false }
        }
        var byMaterial: [Int: [Triangle]] = [:]
        for triangle in triangles {
            let material: Int
            switch materials {
            case .allFaces(let index): material = Int(index)
            case .perFace(let indices):
                guard triangle.face < indices.count else {
                    throw RealityKitError.invalidMesh("\(name): no material for face \(triangle.face)")
                }
                material = Int(indices[triangle.face])
            }
            byMaterial[material, default: []].append(triangle)
        }
        var made = self
        if made.normals == nil {
            made.normals = MeshBuffers.Normals(Self.smoothNormals(positions.elements, triangles.map(\.vertices)))
        }
        return byMaterial.keys.sorted().enumerated().map { order, material in
            let triangles = byMaterial[material]!
            var part = MeshResource.Part(id: order == 0 ? name : "\(name)[\(order)]", materialIndex: material)
            // Which vertex, corner and face each of the part's vertices is.
            var vertices: [(vertex: Int, corner: Int, face: Int)] = []
            var indices: [UInt32] = []
            var known: [Int: UInt32] = [:]
            for triangle in triangles {
                for i in 0..<3 {
                    if isShared, let index = known[triangle.vertices[i]] {
                        indices.append(index)
                    } else {
                        known[triangle.vertices[i]] = UInt32(vertices.count)
                        indices.append(UInt32(vertices.count))
                        vertices.append((triangle.vertices[i], triangle.corners[i], triangle.face))
                    }
                }
            }
            func copy<S: MeshBufferSemantic>(_ semantic: S) {
                guard let buffer = made[semantic] else { return }
                part[semantic] = MeshBuffer(vertices.map { place in
                    switch buffer.rate {
                    case .vertex: buffer.elements[place.vertex]
                    case .face: buffer.elements[place.face]
                    case .faceVarying: buffer.elements[place.corner]
                    }
                })
            }
            copy(MeshBuffers.positions)
            copy(MeshBuffers.normals)
            copy(MeshBuffers.tangents)
            copy(MeshBuffers.bitangents)
            for index in 0..<8 { copy(MeshBuffers.textureCoordinates(index)) }
            for (index, semantic) in [(2, MeshBuffers.uv2), (3, MeshBuffers.uv3), (4, MeshBuffers.uv4), (5, MeshBuffers.uv5),
                                      (6, MeshBuffers.uv6), (7, MeshBuffers.uv7)] where part[MeshBuffers.textureCoordinates(index)] == nil {
                copy(semantic)
            }
            for name in blendShapeNames { copy(MeshBuffers.blendShapeOffsets(named: name)) }
            part.triangleIndices = MeshBuffers.TriangleIndices(indices)
            return part
        }
    }

    /// Each vertex's normal: the area-weighted sum of its faces', of unit length.
    static func smoothNormals(_ positions: [SIMD3<Float>], _ triangles: [SIMD3<Int>]) -> [SIMD3<Float>] {
        var normals = Array(repeating: SIMD3<Float>.zero, count: positions.count)
        for t in triangles {
            let a = positions[t.x], b = positions[t.y], c = positions[t.z]
            let n = (b - a).cross(c - a)
            normals[t.x] += n
            normals[t.y] += n
            normals[t.z] += n
        }
        return normals.map { $0.length > 0 ? $0.normalized : SIMD3(0, 1, 0) }
    }
}

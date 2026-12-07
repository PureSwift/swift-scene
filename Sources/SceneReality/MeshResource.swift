import Foundation
import SceneCore
import SceneGraph

/// The shape a model draws, as RealityKit's `MeshResource`: a SceneCore mesh, with a part for each material index.
public final class MeshResource: @unchecked Sendable {

    private let lock = NSLock()
    private var storedMesh: SceneCore.MeshBuffer
    private var storedKey = ResourceKey.unique()

    /// The mesh the backends draw.
    public var mesh: SceneCore.MeshBuffer {
        lock.lock()
        defer { lock.unlock() }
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

    /// The key a backend keeps the mesh's buffers by; its revision changes with the mesh.
    var key: ResourceKey {
        lock.lock()
        defer { lock.unlock() }
        return storedKey
    }

    /// Replaces the mesh everything using the resource draws, as a skinned or animated mesh changes.
    func replace(with mesh: SceneCore.MeshBuffer) {
        lock.lock()
        defer { lock.unlock() }
        storedMesh = mesh
        storedKey.revision &+= 1
    }

    /// A built-in shape, with every part using the first material.
    private static func primitive(_ primitive: Primitive, oneMaterial: Bool = true) -> MeshResource {
        var mesh = primitive.makeMesh()
        if oneMaterial {
            for index in mesh.submeshes.indices { mesh.submeshes[index].materialIndex = 0 }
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
        try self.init(mesh: MeshDescriptor.combine(descriptors))
    }
}

// MARK: - Mesh buffers

/// A mesh attribute's values, one per vertex, as RealityKit's `MeshBuffer`.
public struct MeshBuffer<Element>: Sequence {

    public let elements: [Element]

    public init<S: Sequence>(_ elements: S) where S.Element == Element {
        self.elements = Array(elements)
    }

    public var count: Int { elements.count }

    public func makeIterator() -> IndexingIterator<[Element]> {
        elements.makeIterator()
    }
}

/// The attributes a mesh descriptor takes, as RealityKit's `MeshBuffers`.
public enum MeshBuffers {
    public typealias Positions = MeshBuffer<SIMD3<Float>>
    public typealias Normals = MeshBuffer<SIMD3<Float>>
    public typealias Tangents = MeshBuffer<SIMD3<Float>>
    public typealias Bitangents = MeshBuffer<SIMD3<Float>>
    public typealias TextureCoordinates = MeshBuffer<SIMD2<Float>>
}

/// One part of a mesh to make, as RealityKit's `MeshDescriptor`: its positions, the other attributes it has, its faces,
/// and the material each face takes.
public struct MeshDescriptor {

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
    public var positions: MeshBuffers.Positions
    /// Made from the faces where not given.
    public var normals: MeshBuffers.Normals?
    public var tangents: MeshBuffers.Tangents?
    public var bitangents: MeshBuffers.Bitangents?
    /// 0, 0 at an image's bottom left, as RealityKit's.
    public var textureCoordinates: MeshBuffers.TextureCoordinates?
    public var primitives: Primitives?
    public var materials: Materials = .allFaces(0)

    public init(name: String = "") {
        self.name = name
        positions = MeshBuffers.Positions([])
    }

    /// The faces as triangles of vertex indices, with each triangle's face number.
    func triangles() throws -> [(SIMD3<Int>, face: Int)] {
        let count = positions.count
        var triangles: [(SIMD3<Int>, face: Int)] = []
        func check(_ index: UInt32) throws -> Int {
            guard Int(index) < count else {
                throw RealityKitError.invalidMesh("\(name): index \(index) past \(count) positions")
            }
            return Int(index)
        }
        func fan(_ polygon: ArraySlice<UInt32>, face: Int) throws {
            let indices = try polygon.map(check)
            guard indices.count >= 3 else { return }
            for i in 1..<(indices.count - 1) {
                triangles.append((SIMD3(indices[0], indices[i], indices[i + 1]), face))
            }
        }
        var face = 0
        func groups(_ indices: [UInt32], of size: Int) throws {
            guard indices.count % size == 0 else {
                throw RealityKitError.invalidMesh("\(name): \(indices.count) indices aren't whole faces of \(size)")
            }
            for start in stride(from: 0, to: indices.count, by: size) {
                try fan(indices[start..<start + size], face: face)
                face += 1
            }
        }
        switch primitives {
        case .none:
            try groups((0..<UInt32(count - count % 3)).map { $0 }, of: 3)
        case .triangles(let indices):
            try groups(indices, of: 3)
        case let .trianglesAndQuads(tris, quads):
            try groups(tris, of: 3)
            try groups(quads, of: 4)
        case let .polygons(counts, indices):
            var start = 0
            for count in counts.map(Int.init) {
                guard start + count <= indices.count else {
                    throw RealityKitError.invalidMesh("\(name): polygon counts run past \(indices.count) indices")
                }
                try fan(indices[start..<start + count], face: face)
                face += 1
                start += count
            }
        }
        return triangles
    }

    /// The descriptors as one mesh: their vertices one after another, a submesh for each material index.
    static func combine(_ descriptors: [MeshDescriptor]) throws -> SceneCore.MeshBuffer {
        var positions: [SIMD3<Float>] = []
        var normals: [SIMD3<Float>] = []
        var uvs: [SIMD2<Float>] = []
        var byMaterial: [Int: [Int]] = [:]
        let hasUVs = descriptors.contains { $0.textureCoordinates != nil }
        for descriptor in descriptors {
            let count = descriptor.positions.count
            for (buffer, label) in [(descriptor.normals?.count, "normals"), (descriptor.textureCoordinates?.count, "texture coordinates")] {
                if let buffer, buffer != count {
                    throw RealityKitError.invalidMesh("\(descriptor.name): \(buffer) \(label) for \(count) positions")
                }
            }
            let base = positions.count
            let triangles = try descriptor.triangles()
            positions += descriptor.positions.elements
            normals += descriptor.normals?.elements ?? smoothNormals(descriptor.positions.elements, triangles.map(\.0))
            if hasUVs {
                // RealityKit's v runs up; swift-scene's, as SceneKit's, down.
                uvs += descriptor.textureCoordinates?.elements.map { SIMD2($0.x, 1 - $0.y) }
                    ?? Array(repeating: .zero, count: count)
            }
            for (triangle, face) in triangles {
                let material: Int
                switch descriptor.materials {
                case .allFaces(let index): material = Int(index)
                case .perFace(let indices):
                    guard face < indices.count else {
                        throw RealityKitError.invalidMesh("\(descriptor.name): no material for face \(face)")
                    }
                    material = Int(indices[face])
                }
                byMaterial[material, default: []] += [base + triangle.x, base + triangle.y, base + triangle.z]
            }
        }
        var indices: [Int] = []
        var submeshes: [Submesh] = []
        for material in byMaterial.keys.sorted() {
            let part = byMaterial[material]!
            submeshes.append(Submesh(range: indices.count..<indices.count + part.count, materialIndex: material))
            indices += part
        }
        var streams = [VertexStream(semantic: .position, vectors: positions),
                       VertexStream(semantic: .normal, vectors: normals)]
        if hasUVs { streams.append(VertexStream(semantic: .textureCoordinate(0), vectors: uvs)) }
        return SceneCore.MeshBuffer(vertexCount: positions.count, streams: streams, indices: IndexBuffer(indices),
                                    submeshes: submeshes)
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

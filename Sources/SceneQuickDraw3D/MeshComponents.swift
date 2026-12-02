// QuickDraw 3D's mesh edges and components, following Apple's "Geometric Objects" chapter.

import SceneCore

/// `TQ3MeshComponent`: vertices joined to one another by unbroken paths of edges, with the edges and faces among them.
///
/// A mesh of two separate cubes has two components. A vertex on no edge is a component of its own.
public struct Q3MeshComponent: Hashable, Sendable {
    /// Indices into the mesh's vertices, in order.
    public var vertices: [Int]
    /// The component's edges, as the mesh's `edges` gives them.
    public var edges: [SIMD2<Int>]
    /// Indices into the mesh's faces, in order.
    public var faces: [Int]

    public init(vertices: [Int], edges: [SIMD2<Int>], faces: [Int]) {
        self.vertices = vertices
        self.edges = edges
        self.faces = faces
    }

    /// `Q3Mesh_GetComponentNumVertices`.
    public var numVertices: Int { vertices.count }
    /// `Q3Mesh_GetComponentNumEdges`.
    public var numEdges: Int { edges.count }
}

extension Q3MeshData {

    /// The mesh's edges, each once, as its faces' contours first run through them: from a vertex to the next in a
    /// contour, and from the last back to the first.
    public var edges: [SIMD2<Int>] {
        var seen = Set<SIMD2<Int>>()
        var edges: [SIMD2<Int>] = []
        for contour in faces.lazy.flatMap(\.contours) {
            let valid = validVertices(contour)
            guard valid.count > 1 else { continue }
            for i in valid.indices {
                let a = valid[i], b = valid[(i + 1) % valid.count]
                guard a != b, seen.insert(SIMD2(min(a, b), max(a, b))).inserted else { continue }
                edges.append(SIMD2(a, b))
            }
        }
        return edges
    }

    /// `Q3Mesh_GetNumComponents`, and the components `Q3Mesh_FirstMeshComponent` and `Q3Mesh_NextMeshComponent`
    /// iterate: in the order of their first vertices.
    public var components: [Q3MeshComponent] {
        let (of, count) = componentOfVertices()
        var components = Array(repeating: Q3MeshComponent(vertices: [], edges: [], faces: []), count: count)
        for v in vertices.indices { components[of[v]].vertices.append(v) }
        for edge in edges { components[of[edge.x]].edges.append(edge) }
        for f in faces.indices {
            if let c = componentIndex(ofFace: f, vertexComponents: of) { components[c].faces.append(f) }
        }
        return components
    }

    /// `Q3Mesh_GetVertexComponent`: the index in `components` of the vertex's component.
    public func componentIndex(ofVertex v: Int) -> Int? {
        guard vertices.indices.contains(v) else { return nil }
        return componentOfVertices().of[v]
    }

    /// `Q3Mesh_GetFaceComponent`: nil for a face with no vertices in the mesh.
    public func componentIndex(ofFace f: Int) -> Int? {
        guard faces.indices.contains(f) else { return nil }
        return componentIndex(ofFace: f, vertexComponents: componentOfVertices().of)
    }

    /// `Q3Mesh_GetEdgeComponent`.
    public func componentIndex(ofEdge edge: SIMD2<Int>) -> Int? {
        componentIndex(ofVertex: edge.x)
    }

    /// `Q3Mesh_GetComponentBoundingBox`.
    public func boundingBox(of component: Q3MeshComponent) -> Q3BoundingBox {
        Q3BoundingBox(points: component.vertices.filter { vertices.indices.contains($0) }.map { vertices[$0].point })
    }

    /// `Q3Mesh_GetComponentOrientable`: whether the component's faces can be turned so that every edge two of them
    /// share runs one way in one and the other way in the other.
    public func isOrientable(_ component: Q3MeshComponent) -> Bool {
        isOrientable(faces: component.faces)
    }

    /// `Q3Mesh_GetOrientable`: whether every component is orientable. A Möbius strip isn't.
    public var isOrientable: Bool {
        isOrientable(faces: Array(faces.indices))
    }

    // MARK: Working them out

    private func validVertices(_ contour: [Int]) -> [Int] {
        contour.filter { vertices.indices.contains($0) }
    }

    /// Each vertex's component, by joining the ends of every edge, numbered in the order of their first vertices.
    private func componentOfVertices() -> (of: [Int], count: Int) {
        var parent = Array(vertices.indices)
        func root(_ v: Int) -> Int {
            var v = v
            while parent[v] != v {
                parent[v] = parent[parent[v]]
                v = parent[v]
            }
            return v
        }
        for edge in edges {
            let a = root(edge.x), b = root(edge.y)
            if a != b { parent[max(a, b)] = min(a, b) }
        }
        var number: [Int: Int] = [:]
        let of = vertices.indices.map { v in
            let r = root(v)
            if let n = number[r] { return n }
            number[r] = number.count
            return number[r]!
        }
        return (of, number.count)
    }

    private func componentIndex(ofFace f: Int, vertexComponents of: [Int]) -> Int? {
        faces[f].contours.lazy.flatMap { $0 }.first { vertices.indices.contains($0) }.map { of[$0] }
    }

    /// Turns faces one by one from each first, so that shared edges run opposite ways, and fails on a face that
    /// would have to be turned both ways.
    private func isOrientable(faces chosen: [Int]) -> Bool {
        let included = Set(chosen)
        // Each edge's uses: by which face, and whether it runs from its lower vertex to its higher.
        var uses: [SIMD2<Int>: [(face: Int, upward: Bool)]] = [:]
        for f in chosen {
            for contour in faces[f].contours {
                let valid = validVertices(contour)
                guard valid.count > 1 else { continue }
                for i in valid.indices {
                    let a = valid[i], b = valid[(i + 1) % valid.count]
                    guard a != b else { continue }
                    uses[SIMD2(min(a, b), max(a, b)), default: []].append((f, a < b))
                }
            }
        }
        var turned: [Int: Bool] = [:]
        for start in chosen where turned[start] == nil {
            turned[start] = false
            var queue = [start]
            while let f = queue.popLast() {
                for contour in faces[f].contours {
                    let valid = validVertices(contour)
                    guard valid.count > 1 else { continue }
                    for i in valid.indices {
                        let a = valid[i], b = valid[(i + 1) % valid.count]
                        guard a != b, let shared = uses[SIMD2(min(a, b), max(a, b))] else { continue }
                        for use in shared where use.face != f && included.contains(use.face) {
                            // The same way round means one of the two is turned.
                            let needed = turned[f]! != (use.upward == (a < b))
                            if let already = turned[use.face] {
                                if already != needed { return false }
                            } else {
                                turned[use.face] = needed
                                queue.append(use.face)
                            }
                        }
                    }
                }
            }
        }
        return true
    }
}

/// A mesh's adjacency, worked out once for as long as the mesh doesn't change: what Apple's mesh iterators walk.
public struct Q3MeshTopology: Sendable {
    /// The mesh's edges, as `Q3MeshData.edges` gives them.
    public let edges: [SIMD2<Int>]
    /// The faces whose contours run along each edge, each once and in order, by the edge's vertices, lower first.
    public let edgeFaces: [SIMD2<Int>: [Int]]
    /// The faces each vertex is in, in order.
    public let vertexFaces: [[Int]]
    /// The edges at each vertex, in the order of `edges`.
    public let vertexEdges: [[SIMD2<Int>]]
    /// The mesh's components, as `Q3MeshData.components` gives them.
    public let components: [Q3MeshComponent]
    /// The index in `components` of each vertex's component.
    public let vertexComponents: [Int]

    /// The faces along an edge given either way round.
    public func faces(along edge: SIMD2<Int>) -> [Int] {
        edgeFaces[Q3MeshData.edgeKey(edge)] ?? []
    }

    /// `Q3Mesh_GetEdgeOnBoundary`: an edge on fewer than two faces.
    public func isOnBoundary(_ edge: SIMD2<Int>) -> Bool {
        faces(along: edge).count < 2
    }

    /// `Q3Mesh_GetVertexOnBoundary`: a vertex at the end of an edge on the boundary.
    public func isOnBoundary(vertex: Int) -> Bool {
        vertexEdges[vertex].contains { isOnBoundary($0) }
    }

    /// The vertices joined to a vertex by an edge, in the order of its edges.
    public func neighbors(of vertex: Int) -> [Int] {
        vertexEdges[vertex].map { $0.x == vertex ? $0.y : $0.x }
    }
}

extension Q3MeshData {

    /// An edge given either way round, as `edgeAttributeSets` and `Q3MeshTopology.edgeFaces` key it.
    public static func edgeKey(_ edge: SIMD2<Int>) -> SIMD2<Int> {
        SIMD2(Swift.min(edge.x, edge.y), Swift.max(edge.x, edge.y))
    }

    /// The mesh's adjacency as it is now.
    public var topology: Q3MeshTopology {
        let edges = edges
        var edgeFaces: [SIMD2<Int>: [Int]] = [:]
        var vertexFaces = Array(repeating: [Int](), count: vertices.count)
        for (f, face) in faces.enumerated() {
            for v in Set(face.contours.joined()) where vertices.indices.contains(v) { vertexFaces[v].append(f) }
            for edge in self.edges(ofFace: f) { edgeFaces[Self.edgeKey(edge), default: []].append(f) }
        }
        var vertexEdges = Array(repeating: [SIMD2<Int>](), count: vertices.count)
        for edge in edges {
            vertexEdges[edge.x].append(edge)
            vertexEdges[edge.y].append(edge)
        }
        let (of, _) = componentOfVertices()
        return Q3MeshTopology(edges: edges, edgeFaces: edgeFaces, vertexFaces: vertexFaces, vertexEdges: vertexEdges,
                              components: components, vertexComponents: of)
    }

    /// The edges a face's contours run along, each once, in the order the contours run.
    public func edges(ofFace face: Int) -> [SIMD2<Int>] {
        var seen = Set<SIMD2<Int>>()
        return faces[face].contours.indices.flatMap { edges(ofContour: $0, face: face) }
            .filter { seen.insert(Self.edgeKey($0)).inserted }
    }

    /// The edges a contour runs along, from each vertex to the next and from the last back to the first.
    public func edges(ofContour contour: Int, face: Int) -> [SIMD2<Int>] {
        let valid = validVertices(faces[face].contours[contour])
        guard valid.count > 1 else { return [] }
        return valid.indices.compactMap { i in
            let a = valid[i], b = valid[(i + 1) % valid.count]
            return a == b ? nil : SIMD2(a, b)
        }
    }
}

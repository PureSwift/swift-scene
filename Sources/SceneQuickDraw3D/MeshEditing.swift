// Editing a QuickDraw 3D mesh a vertex, a face or a contour at a time, as Apple's "Creating and Editing Meshes"
// describes it.
//
// Every part is named by its index, and an edit renumbers the parts after the one it adds or removes. The mesh's
// corners and edge attribute sets follow their vertices and faces, and go with them.

extension Q3MeshData {

    // MARK: Vertices and faces

    /// `Q3Mesh_VertexNew`: the new vertex's index.
    public mutating func addVertex(_ vertex: Q3Vertex3D) -> Int {
        vertices.append(vertex)
        return vertices.count - 1
    }

    /// `Q3Mesh_FaceNew`: a face of one contour through vertices the mesh has, and its index.
    /// `Q3Error.parameterOutOfRange` for a vertex it hasn't, or none.
    public mutating func addFace(_ contour: [Int], attributeSet: Q3AttributeSet? = nil) throws(Q3Error) -> Int {
        guard !contour.isEmpty, contour.allSatisfy(vertices.indices.contains) else { throw .parameterOutOfRange }
        faces.append(Face(contours: [contour], attributeSet: attributeSet))
        return faces.count - 1
    }

    /// `Q3Mesh_FaceDelete`: removes the face and its corners, leaving its vertices.
    public mutating func removeFace(_ face: Int) {
        removeFaces([face])
    }

    /// `Q3Mesh_VertexDelete`: removes the vertex and every face it's in, and returns those faces' indices as they
    /// were, in order.
    @discardableResult
    public mutating func removeVertex(_ vertex: Int) -> [Int] {
        let removed = faces.indices.filter { faces[$0].contours.contains { $0.contains(vertex) } }
        removeFaces(removed)
        vertices.remove(at: vertex)
        func renumbered(_ v: Int) -> Int { v > vertex ? v - 1 : v }
        for f in faces.indices {
            faces[f].contours = faces[f].contours.map { $0.map(renumbered) }
        }
        corners = corners.compactMap { corner in
            guard corner.vertex != vertex else { return nil }
            var corner = corner
            corner.vertex = renumbered(corner.vertex)
            return corner
        }
        var sets: [SIMD2<Int>: Q3AttributeSet] = [:]
        for (edge, set) in edgeAttributeSets where edge.x != vertex && edge.y != vertex {
            sets[SIMD2(renumbered(edge.x), renumbered(edge.y))] = set
        }
        edgeAttributeSets = sets
        return removed
    }

    // MARK: Contours

    /// `Q3Mesh_FaceToContour`: moves a face's contours into another face as holes, after its own, and removes the
    /// face with its attribute set and corners. Returns the container's index after the removal and the index in
    /// it of the first contour moved.
    public mutating func moveContours(ofFace face: Int, into container: Int) -> (face: Int, contour: Int) {
        let first = faces[container].contours.count
        faces[container].contours += faces[face].contours
        removeFace(face)
        return (container > face ? container - 1 : container, first)
    }

    /// `Q3Mesh_ContourToFace`: takes a contour out of its face to make a face of its own, without an attribute
    /// set, and returns the new face's index. A face's only contour is already a face, so that face's index.
    ///
    /// Corners of the face at vertices only the contour has go with it.
    public mutating func separateContour(_ contour: Int, ofFace face: Int) -> Int {
        guard faces[face].contours.count > 1 else { return face }
        let moved = faces[face].contours.remove(at: contour)
        faces.append(Face(contours: [moved]))
        let new = faces.count - 1
        let remaining = Set(faces[face].contours.joined())
        for c in corners.indices where !remaining.contains(corners[c].vertex) && moved.contains(corners[c].vertex) {
            corners[c].faces = corners[c].faces.map { $0 == face ? new : $0 }
        }
        return new
    }

    // MARK: Corners and edges

    /// `Q3Mesh_GetNumCorners`: the corners with attribute sets.
    public var cornerCount: Int {
        corners.reduce(0) { $0 + ($1.attributeSet == nil ? 0 : 1) }
    }

    /// `Q3Mesh_GetCornerAttributeSet`: the set of the vertex in the face, if the corner has one.
    public func cornerAttributeSet(vertex: Int, face: Int) -> Q3AttributeSet? {
        corners.first { $0.vertex == vertex && $0.faces.contains(face) }?.attributeSet
    }

    /// `Q3Mesh_SetCornerAttributeSet`: gives the vertex the set in the face, sharing a corner with the vertex's
    /// other faces that have the same set, or takes the face's corner away with nil.
    public mutating func setCornerAttributeSet(_ set: Q3AttributeSet?, vertex: Int, face: Int) {
        for c in corners.indices where corners[c].vertex == vertex { corners[c].faces.removeAll { $0 == face } }
        corners.removeAll { $0.vertex == vertex && $0.faces.isEmpty }
        guard let set else { return }
        if let c = corners.firstIndex(where: { $0.vertex == vertex && $0.attributeSet === set }) {
            corners[c].faces.append(face)
        } else {
            corners.append(Corner(vertex: vertex, faces: [face], attributeSet: set))
        }
    }

    /// `Q3Mesh_GetEdgeAttributeSet`, for an edge given either way round.
    public func attributeSet(ofEdge edge: SIMD2<Int>) -> Q3AttributeSet? {
        edgeAttributeSets[Self.edgeKey(edge)]
    }

    /// `Q3Mesh_SetEdgeAttributeSet`.
    public mutating func setAttributeSet(_ set: Q3AttributeSet?, ofEdge edge: SIMD2<Int>) {
        edgeAttributeSets[Self.edgeKey(edge)] = set
    }

    // MARK: Faces' measures

    /// `Q3Mesh_GetFaceNumVertices`: the vertices of all the face's contours, a vertex a contour visits twice
    /// counted twice.
    public func vertexCount(ofFace face: Int) -> Int {
        faces[face].contours.reduce(0) { $0 + $1.count }
    }

    /// `Q3Mesh_GetFacePlaneEquation`: the plane ax + by + cz + d = 0 of the face's outline, as Newell's method
    /// fits it to vertices that needn't all lie in it, with a unit normal facing the side the outline runs
    /// counterclockwise around. A face too small to span a plane has a zero normal.
    public func planeEquation(ofFace face: Int) -> (normal: Q3Vector3D, constant: Float) {
        let points = (faces[face].contours.first ?? []).filter(vertices.indices.contains).map { vertices[$0].point }
        guard !points.isEmpty else { return (.zero, 0) }
        var normal = Q3Vector3D.zero
        var centroid = Q3Point3D.zero
        for (i, p) in points.enumerated() {
            let q = points[(i + 1) % points.count]
            normal += Q3Vector3D((p.y - q.y) * (p.z + q.z), (p.z - q.z) * (p.x + q.x), (p.x - q.x) * (p.y + q.y))
            centroid += p
        }
        centroid /= Float(points.count)
        normal = Q3Math.length(normal) > 0 ? Q3Math.normalize(normal) : .zero
        return (normal, -Q3Math.dot(normal, centroid))
    }

    // MARK: Renumbering

    /// Removes faces, in any order, with their corners and any edge set left without an edge.
    private mutating func removeFaces(_ removed: [Int]) {
        guard !removed.isEmpty else { return }
        let gone = Set(removed)
        faces = faces.indices.filter { !gone.contains($0) }.map { faces[$0] }
        // The new index of each face that stays.
        var shift = 0
        var renumbered: [Int] = []
        for f in 0 ..< faces.count + gone.count {
            if gone.contains(f) { shift += 1; renumbered.append(-1) } else { renumbered.append(f - shift) }
        }
        corners = corners.compactMap { corner in
            var corner = corner
            corner.faces = corner.faces.compactMap { renumbered.indices.contains($0) && renumbered[$0] >= 0 ? renumbered[$0] : nil }
            return corner.faces.isEmpty ? nil : corner
        }
        if !edgeAttributeSets.isEmpty {
            let live = Set(edges.map(Self.edgeKey))
            edgeAttributeSets = edgeAttributeSets.filter { live.contains($0.key) }
        }
    }
}

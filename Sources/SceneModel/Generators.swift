import SceneCore

// Model I/O's generated shapes: boxes, ellipsoids and hemispheres, planes, cylinders, cones, capsules and icosahedra,
// in the vertex order, index order, proportions and names Model I/O gives them. An extent is a box's or plane's size,
// a sphere's or cylinder's radii, and a cone's diameters, as in Model I/O. Each mesh has one interleaved buffer of
// position, normal and texture coordinate (`VertexDescriptor.positionNormalTextureCoordinate`), 16-bit indices, and
// a physically plausible material.

extension ModelMesh {

    /// A box of `extent`, each face divided into `segments` (`initBoxWithExtent:segments:inwardNormals:geometryType:`).
    /// Quads and lines are made as such; any other geometry type gives triangles.
    public static func box(extent: SIMD3<Float>, segments: SIMD3<UInt32> = SIMD3(1, 1, 1), inwardNormals: Bool = false,
                           geometryType: GeometryType = .triangles,
                           allocator: (any ModelMeshBufferAllocator)? = nil) -> ModelMesh {
        Shape.box(extent: extent, segments: segments, inward: inwardNormals, geometryType: geometryType)
            .mesh(allocator: allocator)
    }

    /// An ellipsoid of radii `extent`, of `segments` around and from pole to pole
    /// (`initSphereWithExtent:segments:inwardNormals:geometryType:`).
    public static func sphere(extent: SIMD3<Float>, segments: SIMD2<UInt32>, inwardNormals: Bool = false,
                              geometryType: GeometryType = .triangles,
                              allocator: (any ModelMeshBufferAllocator)? = nil) -> ModelMesh {
        Shape.ellipsoid(radii: extent, segments: segments, inward: inwardNormals, hemisphere: false, geometryType: geometryType)
            .mesh(allocator: allocator)
    }

    /// The upper half of an ellipsoid (`initHemisphereWithExtent:segments:inwardNormals:cap:geometryType:`).
    public static func hemisphere(extent: SIMD3<Float>, segments: SIMD2<UInt32>, inwardNormals: Bool = false,
                                  cap: Bool = true, geometryType: GeometryType = .triangles,
                                  allocator: (any ModelMeshBufferAllocator)? = nil) -> ModelMesh {
        Shape.ellipsoid(radii: extent, segments: segments, inward: inwardNormals, hemisphere: true, geometryType: geometryType)
            .mesh(allocator: allocator)
    }

    /// A cylinder of radii `extent.x` and `extent.z` and height `extent.y`
    /// (`initCylinderWithExtent:segments:inwardNormals:topCap:bottomCap:geometryType:`).
    public static func cylinder(extent: SIMD3<Float>, segments: SIMD2<UInt32>, inwardNormals: Bool = false,
                                topCap: Bool = true, bottomCap: Bool = true, geometryType: GeometryType = .triangles,
                                allocator: (any ModelMeshBufferAllocator)? = nil) -> ModelMesh {
        Shape.cylinder(extent: extent, segments: segments, inward: inwardNormals, topCap: topCap, bottomCap: bottomCap,
                       geometryType: geometryType)
            .mesh(allocator: allocator)
    }

    /// A capsule `extent.y` tall: a cylinder of radii `extent.x` and `extent.z` between two half ellipsoids
    /// (`initCapsuleWithExtent:cylinderSegments:hemisphereSegments:inwardNormals:geometryType:`).
    public static func capsule(extent: SIMD3<Float>, cylinderSegments: SIMD2<UInt32>, hemisphereSegments: Int32,
                               inwardNormals: Bool = false, geometryType: GeometryType = .triangles,
                               allocator: (any ModelMeshBufferAllocator)? = nil) -> ModelMesh {
        Shape.capsule(extent: extent, segments: cylinderSegments, hemisphereSegments: Int(hemisphereSegments),
                      inward: inwardNormals, geometryType: geometryType)
            .mesh(allocator: allocator)
    }

    /// A cone of base diameters `extent.x` and `extent.z` and height `extent.y`, point up
    /// (`initConeWithExtent:segments:inwardNormals:cap:geometryType:`). Model I/O always makes the base.
    public static func cone(extent: SIMD3<Float>, segments: SIMD2<UInt32>, inwardNormals: Bool = false, cap: Bool = true,
                            geometryType: GeometryType = .triangles,
                            allocator: (any ModelMeshBufferAllocator)? = nil) -> ModelMesh {
        Shape.cone(extent: extent, segments: segments, inward: inwardNormals, geometryType: geometryType)
            .mesh(allocator: allocator)
    }

    /// A plane across the two largest dimensions of `extent` (`initPlaneWithExtent:segments:geometryType:`).
    public static func plane(extent: SIMD3<Float>, segments: SIMD2<UInt32> = SIMD2(1, 1),
                             geometryType: GeometryType = .triangles,
                             allocator: (any ModelMeshBufferAllocator)? = nil) -> ModelMesh {
        Shape.plane(extent: extent, segments: segments, geometryType: geometryType).mesh(allocator: allocator)
    }

    /// A regular icosahedron scaled to `extent` (`initIcosahedronWithExtent:inwardNormals:geometryType:`).
    public static func icosahedron(extent: SIMD3<Float>, inwardNormals: Bool = false, geometryType: GeometryType = .triangles,
                                   allocator: (any ModelMeshBufferAllocator)? = nil) -> ModelMesh {
        Shape.icosahedron(extent: extent, inward: inwardNormals, geometryType: geometryType).mesh(allocator: allocator)
    }
}

// MARK: - The class methods

extension ModelMesh {

    /// `newBoxWithDimensions:segments:geometryType:inwardNormals:allocator:`: the same as `box`.
    public static func newBox(dimensions: SIMD3<Float>, segments: SIMD3<UInt32>, geometryType: GeometryType = .triangles,
                              inwardNormals: Bool = false, allocator: (any ModelMeshBufferAllocator)? = nil) -> ModelMesh {
        box(extent: dimensions, segments: segments, inwardNormals: inwardNormals, geometryType: geometryType, allocator: allocator)
    }

    /// `newEllipsoidWithRadii:radialSegments:verticalSegments:geometryType:inwardNormals:hemisphere:allocator:`.
    public static func newEllipsoid(radii: SIMD3<Float>, radialSegments: Int, verticalSegments: Int,
                                    geometryType: GeometryType = .triangles, inwardNormals: Bool = false, hemisphere: Bool,
                                    allocator: (any ModelMeshBufferAllocator)? = nil) -> ModelMesh {
        let segments = SIMD2(UInt32(clamping: radialSegments), UInt32(clamping: verticalSegments))
        return hemisphere
            ? self.hemisphere(extent: radii, segments: segments, inwardNormals: inwardNormals, geometryType: geometryType,
                              allocator: allocator)
            : sphere(extent: radii, segments: segments, inwardNormals: inwardNormals, geometryType: geometryType,
                     allocator: allocator)
    }

    /// `newCylinderWithHeight:radii:radialSegments:verticalSegments:geometryType:inwardNormals:allocator:`.
    public static func newCylinder(height: Float, radii: SIMD2<Float>, radialSegments: Int, verticalSegments: Int,
                                   geometryType: GeometryType = .triangles, inwardNormals: Bool = false,
                                   allocator: (any ModelMeshBufferAllocator)? = nil) -> ModelMesh {
        cylinder(extent: SIMD3(radii.x, height, radii.y),
                 segments: SIMD2(UInt32(clamping: radialSegments), UInt32(clamping: verticalSegments)),
                 inwardNormals: inwardNormals, geometryType: geometryType, allocator: allocator)
    }

    /// `newCapsuleWithHeight:radii:radialSegments:verticalSegments:hemisphereSegments:geometryType:inwardNormals:allocator:`.
    public static func newCapsule(height: Float, radii: SIMD2<Float>, radialSegments: Int, verticalSegments: Int,
                                  hemisphereSegments: Int, geometryType: GeometryType = .triangles, inwardNormals: Bool = false,
                                  allocator: (any ModelMeshBufferAllocator)? = nil) -> ModelMesh {
        capsule(extent: SIMD3(radii.x, height, radii.y),
                cylinderSegments: SIMD2(UInt32(clamping: radialSegments), UInt32(clamping: verticalSegments)),
                hemisphereSegments: Int32(clamping: hemisphereSegments), inwardNormals: inwardNormals,
                geometryType: geometryType, allocator: allocator)
    }

    /// `newEllipticalConeWithHeight:radii:radialSegments:verticalSegments:geometryType:inwardNormals:allocator:`. As in
    /// Model I/O, the radii are taken as the base's diameters.
    public static func newEllipticalCone(height: Float, radii: SIMD2<Float>, radialSegments: Int, verticalSegments: Int,
                                         geometryType: GeometryType = .triangles, inwardNormals: Bool = false,
                                         allocator: (any ModelMeshBufferAllocator)? = nil) -> ModelMesh {
        cone(extent: SIMD3(radii.x, height, radii.y),
             segments: SIMD2(UInt32(clamping: radialSegments), UInt32(clamping: verticalSegments)),
             inwardNormals: inwardNormals, geometryType: geometryType, allocator: allocator)
    }

    /// `newPlaneWithDimensions:segments:geometryType:allocator:`: a plane across x and z.
    public static func newPlane(dimensions: SIMD2<Float>, segments: SIMD2<UInt32>, geometryType: GeometryType = .triangles,
                                allocator: (any ModelMeshBufferAllocator)? = nil) -> ModelMesh {
        plane(extent: SIMD3(dimensions.x, 0, dimensions.y), segments: segments, geometryType: geometryType, allocator: allocator)
    }

    /// `newIcosahedronWithRadius:inwardNormals:geometryType:allocator:`.
    public static func newIcosahedron(radius: Float, inwardNormals: Bool = false, geometryType: GeometryType = .triangles,
                                      allocator: (any ModelMeshBufferAllocator)? = nil) -> ModelMesh {
        icosahedron(extent: SIMD3(repeating: radius), inwardNormals: inwardNormals, geometryType: geometryType,
                    allocator: allocator)
    }
}

/// A generated shape before it becomes a mesh.
struct Shape {
    var positions: [SIMD3<Float>] = []
    var normals: [SIMD3<Float>] = []
    var textureCoordinates: [SIMD2<Float>] = []
    var indices: [UInt32] = []
    var geometryType = GeometryType.triangles
    /// The names Model I/O gives the mesh, its submesh and its material.
    var name = ""
    var submeshName = ""
    var materialName = "material"

    @discardableResult
    mutating func add(_ position: SIMD3<Float>, _ normal: SIMD3<Float>, _ textureCoordinate: SIMD2<Float>) -> UInt32 {
        positions.append(position)
        normals.append(normal)
        textureCoordinates.append(textureCoordinate)
        return UInt32(positions.count - 1)
    }

    /// Normals reversed and triangles wound the other way.
    mutating func turnInward() {
        normals = normals.map { -$0 }
        guard geometryType == .triangles else { return }
        var index = 0
        while index + 2 < indices.count {
            indices.swapAt(index + 1, index + 2)
            index += 3
        }
    }

    /// Each triangle's three edges.
    mutating func makeLines() {
        guard geometryType == .triangles else { return }
        var lines: [UInt32] = []
        var index = 0
        while index + 2 < indices.count {
            let (a, b, c) = (indices[index], indices[index + 1], indices[index + 2])
            lines += [a, b, b, c, c, a]
            index += 3
        }
        indices = lines
        geometryType = .lines
    }

    /// Lines for a `lines` geometry type; triangles for anything else a shape doesn't make itself.
    mutating func finish(geometryType requested: GeometryType, inward: Bool) {
        if inward { turnInward() }
        if requested == .lines { makeLines() }
    }

    func mesh(allocator: (any ModelMeshBufferAllocator)?) -> ModelMesh {
        let allocator = allocator ?? ModelDataAllocator()
        var bytes = [UInt8](repeating: 0, count: positions.count * 32)
        bytes.withUnsafeMutableBytes { buffer in
            let base = buffer.baseAddress!
            for index in positions.indices {
                let vertex = base + index * 32
                VertexFormat.float3.write(SIMD4(positions[index], 0), to: vertex)
                VertexFormat.float3.write(SIMD4(normals[index], 0), to: vertex + 12)
                VertexFormat.float2.write(SIMD4(textureCoordinates[index].x, textureCoordinates[index].y, 0, 0), to: vertex + 24)
            }
        }
        let vertexBuffer = allocator.makeBuffer(bytes: bytes, type: .vertex)
        let material = ModelMaterial(name: materialName, scatteringFunction: PhysicallyPlausibleScatteringFunction())
        let submesh = ModelSubmesh(name: submeshName, indices: indices, indexType: .uInt16, geometryType: geometryType,
                                   material: material, allocator: allocator)
        return ModelMesh(vertexBuffer: vertexBuffer, vertexCount: positions.count,
                         descriptor: .positionNormalTextureCoordinate, submeshes: [submesh], name: name)
    }
}

extension Shape {

    // MARK: Box

    static func box(extent: SIMD3<Float>, segments: SIMD3<UInt32>, inward: Bool, geometryType: GeometryType) -> Shape {
        var shape = Shape(name: "box", submeshName: "box-0", materialName: "box-Material")
        let h = extent / 2
        let s = SIMD3<Int>(Int(max(segments.x, 1)), Int(max(segments.y, 1)), Int(max(segments.z, 1)))
        // Each face: its first corner, the directions of u and v across it, their segment counts, and its normal.
        let faces: [(SIMD3<Float>, SIMD3<Float>, SIMD3<Float>, Int, Int, SIMD3<Float>)] = [
            (SIMD3(h.x, h.y, h.z), SIMD3(0, 0, -extent.z), SIMD3(0, -extent.y, 0), s.z, s.y, SIMD3(1, 0, 0)),
            (SIMD3(-h.x, h.y, -h.z), SIMD3(0, 0, extent.z), SIMD3(0, -extent.y, 0), s.z, s.y, SIMD3(-1, 0, 0)),
            (SIMD3(-h.x, h.y, -h.z), SIMD3(extent.x, 0, 0), SIMD3(0, 0, extent.z), s.x, s.z, SIMD3(0, 1, 0)),
            (SIMD3(-h.x, -h.y, h.z), SIMD3(extent.x, 0, 0), SIMD3(0, 0, -extent.z), s.x, s.z, SIMD3(0, -1, 0)),
            // Model I/O's z faces have negative zeros, which its OBJ export writes as -0.
            (SIMD3(-h.x, h.y, h.z), SIMD3(extent.x, 0, 0), SIMD3(0, -extent.y, 0), s.x, s.y, SIMD3(-0.0, 0, 1)),
            (SIMD3(h.x, h.y, -h.z), SIMD3(-extent.x, 0, 0), SIMD3(0, -extent.y, 0), s.x, s.y, SIMD3(-0.0, -0.0, -1)),
        ]
        for (origin, u, v, su, sv, normal) in faces {
            let base = UInt32(shape.positions.count)
            let width = su + 1
            for j in 0...sv {
                for i in 0...su {
                    let fu = Float(i) / Float(su), fv = Float(j) / Float(sv)
                    shape.add(origin + u * fu + v * fv, normal, SIMD2(fu, fv))
                }
            }
            for j in 0..<sv {
                for i in 0..<su {
                    let a = base + UInt32(j * width + i), b = a + 1, c = a + UInt32(width), d = c + 1
                    switch geometryType {
                    case .lines: shape.indices += [a, b, a, c, b, d, c, d]
                    case .quads: shape.indices += inward ? [a, b, d, c] : [a, c, d, b]
                    default: shape.indices += [a, d, b, a, c, d]
                    }
                }
            }
        }
        shape.geometryType = geometryType == .lines || geometryType == .quads ? geometryType : .triangles
        // Inward triangles wind the other way; quads were wound so above.
        if inward { shape.turnInward() }
        return shape
    }

    // MARK: Ellipsoid

    /// An ellipsoid of `radii`, or its upper half, as rows from the top pole down.
    ///
    /// As in Model I/O: a hemisphere's rows are the full sphere's, with one more past the bottom pole when the row
    /// count is odd, and only its upper half indexed; a sphere has a row of zeros after its last. Inward normals point
    /// in but keep the winding, `cap` changes nothing, and lines outline each quad of the grid.
    static func ellipsoid(radii: SIMD3<Float>, segments: SIMD2<UInt32>, inward: Bool, hemisphere: Bool,
                          geometryType: GeometryType) -> Shape {
        var shape = hemisphere ? Shape(name: "sphere", submeshName: "sphere-0")
            : Shape(name: "ellipsoid", submeshName: "ellipsoid-0")
        let radial = Int(max(segments.x, 3)), vertical = Int(max(segments.y, 2))
        let width = radial + 1
        let rows = vertical + 1 + (hemisphere && vertical % 2 == 1 ? 1 : 0)
        for j in 0..<rows {
            let phi = Float(j) * .pi / Float(vertical)
            for i in 0...radial {
                let theta = Float(i) * 2 * .pi / Float(radial)
                let unit = SIMD3(Elementary.sin(phi) * Elementary.cos(theta), Elementary.cos(phi),
                                 Elementary.sin(phi) * Elementary.sin(theta))
                let p = unit * radii
                let normal = (p / (radii * radii)).normalized
                shape.add(p, inward ? -normal : normal, SIMD2(Float(i) / Float(radial), Float(j) / Float(vertical)))
            }
        }
        if !hemisphere {
            for _ in 0..<width { shape.add(.zero, .zero, .zero) }
        }
        let bands = hemisphere ? vertical / 2 : vertical
        let w = UInt32(width)
        for j in 0..<bands {
            for i in 0..<radial {
                let a = UInt32(j * width + i)
                shape.indices += geometryType == .lines ? [a, a + 1, a + 1, a + w + 1, a + w + 1, a + w, a + w, a]
                    : [a, a + w + 1, a + w, a, a + 1, a + w + 1]
            }
        }
        shape.geometryType = geometryType == .lines ? .lines : .triangles
        return shape
    }

    // MARK: Plane

    /// A plane across the two largest dimensions of `extent`, lying flat along the smallest (the first of equal
    /// ones). As in Model I/O, the normal is the negative of u × v, so +y for the usual xz plane but -x and -z for
    /// the others; and lines draw each cell's two edges from its first corner, then the far row and column.
    static func plane(extent: SIMD3<Float>, segments: SIMD2<UInt32>, geometryType: GeometryType) -> Shape {
        var shape = Shape(name: "plane", submeshName: "submesh", materialName: "plane-Material")
        let flat = extent.x <= extent.y && extent.x <= extent.z ? 0 : extent.y <= extent.z ? 1 : 2
        let (ua, va) = flat == 0 ? (1, 2) : flat == 2 ? (0, 1) : (0, 2)
        var normal = SIMD3<Float>.zero
        normal[flat] = flat == 1 ? 1 : -1
        let su = Int(max(segments.x, 1)), sv = Int(max(segments.y, 1))
        let width = su + 1
        for j in 0...sv {
            for i in 0...su {
                let fu = Float(i) / Float(su), fv = Float(j) / Float(sv)
                var p = SIMD3<Float>.zero
                p[ua] = (fu - 0.5) * extent[ua]
                p[va] = (fv - 0.5) * extent[va]
                shape.add(p, normal, SIMD2(fu, fv))
            }
        }
        func corner(_ i: Int, _ j: Int) -> UInt32 { UInt32(j * width + i) }
        for j in 0..<sv {
            for i in 0..<su {
                let a = corner(i, j), b = corner(i + 1, j), c = corner(i, j + 1), d = corner(i + 1, j + 1)
                switch geometryType {
                case .lines: shape.indices += [b, a, a, c]
                case .quads: shape.indices += [a, c, d, b]
                default: shape.indices += [b, a, c, b, c, d]
                }
            }
        }
        if geometryType == .lines {
            for i in 0..<su { shape.indices += [corner(i, sv), corner(i + 1, sv)] }
            for j in 0..<sv { shape.indices += [corner(su, j), corner(su, j + 1)] }
        }
        shape.geometryType = geometryType == .lines || geometryType == .quads ? geometryType : .triangles
        return shape
    }

    // MARK: Cylinder

    /// A ring's point at segment `i`: Model I/O's start at +z and turn toward -x.
    static func ring(_ i: Int, _ segments: Int) -> (sin: Float, cos: Float) {
        let theta = Float(i) * 2 * .pi / Float(segments)
        return (Elementary.sin(theta), Elementary.cos(theta))
    }

    /// As in Model I/O: the side's normals point away from the axis through each vertex, which isn't the ellipse's
    /// normal; the bottom cap's fan uses the second-to-last vertex as its center, the right one only when there is a
    /// top cap too; inward normals keep the winding; and lines outline the side's quads and draw each cap's spokes.
    static func cylinder(extent: SIMD3<Float>, segments: SIMD2<UInt32>, inward: Bool, topCap: Bool, bottomCap: Bool,
                         geometryType: GeometryType) -> Shape {
        var shape = Shape(name: "cylinder", submeshName: "")
        let radial = Int(max(segments.x, 3)), vertical = Int(max(segments.y, 1))
        let width = radial + 1
        let (rx, rz, half) = (extent.x, extent.z, extent.y / 2)
        func point(_ i: Int, _ y: Float) -> SIMD3<Float> {
            let (s, c) = ring(i, radial)
            return SIMD3(-s * rx, y, c * rz)
        }
        var bottomRing: UInt32?
        if bottomCap {
            bottomRing = UInt32(shape.positions.count)
            for i in 0...radial {
                let (s, c) = ring(i, radial)
                shape.add(point(i, -half), SIMD3(0, -1, 0), SIMD2(0.5 + 0.5 * s, 5.0 / 6 + c / 6))
            }
        }
        let side = UInt32(shape.positions.count)
        for j in 0...vertical {
            let y = -half + Float(j) * 2 * half / Float(vertical)
            for i in 0...radial {
                let p = point(i, y)
                shape.add(p, SIMD3(p.x, 0, p.z).normalized,
                          SIMD2(Float(i) / Float(radial), 2.0 / 3 - Float(j) / Float(3 * vertical)))
            }
        }
        var topRing: UInt32?
        if topCap {
            topRing = UInt32(shape.positions.count)
            for i in 0...radial {
                let (s, c) = ring(i, radial)
                shape.add(point(i, half), SIMD3(0, 1, 0), SIMD2(0.5 + 0.5 * s, 1.0 / 6 - c / 6))
            }
        }
        if bottomCap { shape.add(SIMD3(0, -half, 0), SIMD3(0, -1, 0), SIMD2(0.5, 5.0 / 6)) }
        let topCenter = topCap ? shape.add(SIMD3(0, half, 0), SIMD3(0, 1, 0), SIMD2(0.5, 1.0 / 6)) : 0
        let bottomCenter = UInt32(max(shape.positions.count - 2, 0))
        let lines = geometryType == .lines
        let w = UInt32(width)
        if let bottomRing {
            for i in 0..<w {
                let (a, b) = (bottomRing + i, bottomRing + (i + 1) % w)
                shape.indices += lines ? [bottomCenter, a, a, b] : [bottomCenter, a, b]
            }
        }
        if lines {
            for j in 0..<UInt32(vertical) {
                for i in 0..<w {
                    let a = side + j * w + i, an = side + j * w + (i + 1) % w, b = a + w, bn = an + w
                    shape.indices += [a, an, an, bn, bn, b, b, a]
                }
            }
        } else {
            bands(&shape, first: side, rows: vertical + 1, width: width)
        }
        if let topRing {
            for i in 0..<w {
                let (a, b) = (topRing + i, topRing + (i + 1) % w)
                shape.indices += lines ? [topCenter, a, a, b] : [topCenter, b, a]
            }
        }
        if inward { shape.normals = shape.normals.map { -$0 } }
        shape.geometryType = lines ? .lines : .triangles
        return shape
    }

    /// Two triangles between each pair of neighbors in each pair of rows, the last joining the first.
    static func bands(_ shape: inout Shape, first: UInt32, rows: Int, width: Int) {
        guard rows > 1 else { return }
        let w = UInt32(width)
        for j in 0..<UInt32(rows - 1) {
            for i in 0..<w {
                let next = (i + 1) % w
                let a = first + j * w + i, an = first + j * w + next, b = a + w, bn = an + w
                shape.indices += [a, b, bn, an, a, bn]
            }
        }
    }

    // MARK: Cone

    /// A cone of base diameters `extent.x` and `extent.z` and height `extent.y`, point up, always with its base.
    ///
    /// This reproduces Model I/O's side, which isn't a cone's true shading: the normals are
    /// `normalize(x, -extent.x / (4 extent.y), z)`, so they turn down toward the tip; texture u is
    /// `(1 + cos θ) / 4`; and each row's v is 3 / radial segments below the last, starting at 2/3. Inward normals keep
    /// the winding.
    static func cone(extent: SIMD3<Float>, segments: SIMD2<UInt32>, inward: Bool, geometryType: GeometryType) -> Shape {
        var shape = Shape(name: "cone", submeshName: "cone-Submesh", materialName: "cone-Material")
        let radial = Int(max(segments.x, 3)), vertical = Int(max(segments.y, 1))
        let width = radial + 1
        let (rx, rz, height) = (extent.x / 2, extent.z / 2, extent.y)
        let half = height / 2
        let lean = extent.x / (4 * extent.y)
        let step = 3 / Float(radial)
        for i in 0...radial {
            let (s, c) = ring(i, radial)
            shape.add(SIMD3(-s * rx, -half, c * rz), SIMD3(0, -1, 0), SIMD2(0.5 - 0.5 * s, 5.0 / 6 - c / 6))
        }
        let side = UInt32(shape.positions.count)
        for j in 0...vertical {
            let t = Float(j) / Float(vertical)
            for i in 0...radial {
                let (s, c) = ring(i, radial)
                let p = SIMD3(-s * rx * (1 - t), -half + t * height, c * rz * (1 - t))
                shape.add(p, SIMD3(p.x, -lean, p.z).normalized, SIMD2((1 + c) / 4, 2.0 / 3 - Float(j) * step))
            }
        }
        let center = shape.add(SIMD3(0, -half, 0), SIMD3(0, -1, 0), SIMD2(0.5, 5.0 / 6))
        for i in 0..<UInt32(radial) { shape.indices += [center, i, i + 1] }
        let w = UInt32(width)
        for j in 0..<UInt32(vertical) {
            for i in 0..<UInt32(radial) {
                let a = side + j * w + i, b = a + w
                shape.indices += [a, b, b + 1, a, b + 1, a + 1]
            }
        }
        if inward { shape.normals = shape.normals.map { -$0 } }
        if geometryType == .lines { shape.makeLines() }
        return shape
    }

    // MARK: Capsule

    /// A capsule `extent.y` tall, as Model I/O makes it.
    ///
    /// The ring's radius along x is `extent.z` and along z `extent.x`, the ends are `extent.z` tall, and the
    /// cylinder between them is `extent.y` less both ends, which can be negative: its rows then run downward. Normals
    /// point away from each end's center, and from the axis on the cylinder; texture v runs linearly from the top.
    /// When `extent.y` is no more than `extent.z`, Model I/O makes an ellipsoid of radii `extent.x`, `extent.y / 2`
    /// and `extent.z` with `hemisphereSegments` rows instead, named as one. Inward normals keep the winding.
    static func capsule(extent: SIMD3<Float>, segments: SIMD2<UInt32>, hemisphereSegments: Int, inward: Bool,
                        geometryType: GeometryType) -> Shape {
        if extent.y <= extent.z {
            return ellipsoid(radii: SIMD3(extent.x, extent.y / 2, extent.z),
                             segments: SIMD2(segments.x, UInt32(clamping: max(hemisphereSegments, 0))), inward: inward,
                             hemisphere: false, geometryType: geometryType)
        }
        var shape = Shape(name: "capsule", submeshName: "")
        let radial = Int(max(segments.x, 3)), vertical = Int(max(segments.y, 1)), cap = max(hemisphereSegments, 1)
        let width = radial + 1
        let (rx, rz, ry) = (extent.z, extent.x, extent.z)
        let total = extent.y / 2
        let half = total - ry
        func addRing(scale: Float, y: Float, center: Float) {
            for i in 0...radial {
                let (s, c) = ring(i, radial)
                let p = SIMD3(-s * rx * scale, y, c * rz * scale)
                shape.add(p, SIMD3(p.x, p.y - center, p.z).normalized, SIMD2(Float(i) / Float(radial), (total - y) / (2 * total)))
            }
        }
        var rows = 0
        for k in 1..<cap {
            let alpha = Float(k) * .pi / 2 / Float(cap)
            addRing(scale: Elementary.sin(alpha), y: -half - ry * Elementary.cos(alpha), center: -half)
            rows += 1
        }
        for j in 0...vertical {
            let y = -half + Float(j) * 2 * half / Float(vertical)
            addRing(scale: 1, y: y, center: y)
            rows += 1
        }
        for k in stride(from: cap - 1, through: 1, by: -1) {
            let alpha = Float(k) * .pi / 2 / Float(cap)
            addRing(scale: Elementary.sin(alpha), y: half + ry * Elementary.cos(alpha), center: half)
            rows += 1
        }
        let bottom = shape.add(SIMD3(0, -half - ry, 0), SIMD3(0, -1, 0), SIMD2(0.5, 1))
        let top = shape.add(SIMD3(0, half + ry, 0), SIMD3(0, 1, 0), SIMD2(0.5, 0))
        let w = UInt32(width)
        for i in 0..<w { shape.indices += [bottom, i, (i + 1) % w] }
        bands(&shape, first: 0, rows: rows, width: width)
        let last = UInt32(rows - 1) * w
        for i in 0..<w { shape.indices += [top, last + (i + 1) % w, last + i] }
        if inward { shape.normals = shape.normals.map { -$0 } }
        if geometryType == .lines { shape.makeLines() }
        return shape
    }

    // MARK: Icosahedron

    /// As in Model I/O: the normals point along the position, inward normals keep the winding, and lines draw each
    /// of the 30 edges once.
    static func icosahedron(extent: SIMD3<Float>, inward: Bool, geometryType: GeometryType) -> Shape {
        var shape = Shape(name: "icosahedron", submeshName: "icosahedron-0", materialName: "icosahedron-Material")
        let y = 1 / Float(5).squareRoot(), r = 2 / Float(5).squareRoot()
        func add(_ unit: SIMD3<Float>, _ uv: SIMD2<Float>) {
            let p = unit * extent
            shape.add(p, inward ? -p.normalized : p.normalized, uv)
        }
        for k in 0..<5 {
            let angle = (36 + 72 * Float(k)) * .pi / 180
            add(SIMD3(r * Elementary.cos(angle), y, r * Elementary.sin(angle)),
                SIMD2(0.5 + 0.5 * Elementary.cos(angle / 2), (1 + y) / 2))
        }
        for k in 0..<5 {
            let angle = 72 * Float(k) * .pi / 180
            add(SIMD3(r * Elementary.cos(angle), -y, r * Elementary.sin(angle)),
                SIMD2(0.5 + 0.5 * Elementary.cos(angle / 2), (1 - y) / 2))
        }
        add(SIMD3(0, 1, 0), SIMD2(0.5, 1))
        add(SIMD3(0, -1, 0), SIMD2(0.5, 0))
        if geometryType == .lines {
            for i in 0..<UInt32(5) { shape.indices += [10, i] }
            for i in 0..<UInt32(5) {
                let next = (i + 1) % 5
                shape.indices += [i, 5 + i, i, next, i, 5 + next, 5 + i, 5 + next]
            }
            for i in 0..<UInt32(5) { shape.indices += [11, 5 + i] }
            shape.geometryType = .lines
            return shape
        }
        for i in 0..<UInt32(5) { shape.indices += [10, (i + 1) % 5, i] }
        for i in 0..<UInt32(5) {
            let next = (i + 1) % 5
            shape.indices += [i, 5 + next, 5 + i, next, 5 + next, i]
        }
        for i in 0..<UInt32(5) { shape.indices += [11, 5 + i, 5 + (i + 1) % 5] }
        return shape
    }
}

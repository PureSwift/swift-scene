import Foundation
import SceneCore

/// The shapes RealityKit generates, laid out as its were measured to be: the same vertices and triangles in the same
/// order, with the same normals, tangents and texture coordinates.
struct ShapeMesh {

    private var positions: [SIMD3<Float>] = []
    private var normals: [SIMD3<Float>] = []
    private var tangents: [SIMD4<Float>] = []
    private var coordinates: [SIMD2<Float>] = []
    private var indices: [Int] = []
    /// How many indices there were after each face of a box.
    private var faceEnds: [Int] = []

    /// How many flat sides stand for a circle, and how many a rounded corner's quarter.
    private static let around = 64, corner = 16

    /// The mesh drawn, as one part, or as one for each of a box's faces.
    func mesh(splitFaces: Bool = false) -> SceneCore.MeshBuffer {
        var submeshes = [Submesh(range: 0..<indices.count, materialIndex: 0)]
        if splitFaces {
            submeshes = faceEnds.enumerated().map { face, end in
                Submesh(range: (face == 0 ? 0 : faceEnds[face - 1])..<end, materialIndex: face)
            }
        }
        return SceneCore.MeshBuffer(
            vertexCount: positions.count,
            streams: [VertexStream(semantic: .position, vectors: positions), VertexStream(semantic: .normal, vectors: normals),
                      VertexStream(semantic: .tangent, vectors: tangents),
                      VertexStream(semantic: .textureCoordinate(0), vectors: coordinates)],
            indices: IndexBuffer(indices), submeshes: submeshes)
    }

    /// Adds a vertex, its texture coordinate running up from the bottom.
    private mutating func add(_ position: SIMD3<Float>, normal: SIMD3<Float>, tangent: SIMD3<Float>, _ u: Float, _ v: Float) {
        positions.append(position)
        normals.append(normal)
        tangents.append(SIMD4(tangent, 1))
        // The renderers' textures run down from the top.
        coordinates.append(SIMD2(u, 1 - v))
    }

    /// Adds the two triangles between two rows' vertices: a lower one's, and the one above it.
    private mutating func addQuad(_ lower: Int, _ upper: Int) {
        indices += [lower, lower + 1, upper + 1, lower, upper + 1, upper]
    }

    // MARK: Flat and rounded rectangles

    /// A rectangle standing on x and y and facing z, or, lying down, on x and -z and facing y.
    static func plane(width: Float, height: Float, cornerRadius: Float, isLying: Bool) -> ShapeMesh {
        var shape = ShapeMesh()
        let half = SIMD2(width, height) / 2, radius = min(cornerRadius, half.x, half.y)
        let normal: SIMD3<Float> = isLying ? SIMD3(0, 1, 0) : SIMD3(0, 0, 1)
        func add(_ x: Float, _ y: Float) {
            shape.add(isLying ? SIMD3(x, 0, -y) : SIMD3(x, y, 0), normal: normal, tangent: SIMD3(1, 0, 0),
                      share(x, of: width), share(y, of: height))
        }
        // The corners, or where the corners' circles have their centres.
        let inner = half - max(radius, 0)
        for y in [-inner.y, inner.y] { for x in [-inner.x, inner.x] { add(x, y) } }
        shape.addQuad(0, 2)
        guard radius > 0 else { return shape }

        // The outline, anticlockwise from the bottom edge's left end.
        add(-inner.x, -half.y)
        let centres = [SIMD2(inner.x, -inner.y), inner, SIMD2(-inner.x, inner.y), -inner]
        for (turn, centre) in centres.enumerated() {
            for step in 0...corner where turn < 3 || step < corner {
                let angle = (Float(turn) - 1 + Float(step) / Float(corner)) * .pi / 2
                add(centre.x + radius * cos(angle), centre.y + radius * sin(angle))
            }
        }
        let outline = 4, count = shape.positions.count - outline
        // Each side from the corner's centre before it to the one after, then the corner's fan.
        for (side, (from, to)) in [(0, 1), (1, 3), (3, 2), (2, 0)].enumerated() {
            let begin = outline + side * (corner + 1)
            shape.indices += [begin, begin + 1, to, begin, to, from]
            for step in 1...corner {
                shape.indices += [to, begin + step, outline + (begin + step + 1 - outline) % count]
            }
        }
        return shape
    }

    /// A box, its faces in order: front, top, back, bottom, right, left.
    static func box(size: SIMD3<Float>, cornerRadius: Float) -> ShapeMesh {
        var shape = ShapeMesh()
        let half = size / 2, radius = max(min(cornerRadius, half.min()), 0)
        let x = SIMD3<Float>(1, 0, 0), y = SIMD3<Float>(0, 1, 0), z = SIMD3<Float>(0, 0, 1)
        for (right, up) in [(x, y), (x, -z), (-x, y), (x, z), (-z, y), (z, y)] {
            shape.addFace(right: right, up: up, half: half, radius: radius)
            shape.faceEnds.append(shape.indices.count)
        }
        return shape
    }

    private mutating func addFace(right: SIMD3<Float>, up: SIMD3<Float>, half: SIMD3<Float>, radius: Float) {
        let facing = right.cross(up), base = positions.count
        guard radius > 0 else {
            for v in [0, 1] as [Float] {
                for u in [0, 1] as [Float] {
                    add((facing + right * (2 * u - 1) + up * (2 * v - 1)) * half, normal: facing, tangent: right, u, v)
                }
            }
            return addQuad(base, base + 2)
        }
        let inner = half - radius
        let width = 2 * (right * half).length, height = 2 * (up * half).length
        // Across a face: which side of its middle, how far out along the rounding, and how far over the face.
        func places(_ length: Float) -> [(side: Float, out: Float, share: Float)] {
            let edge = length > 0 ? radius / length : 0
            return (0...Self.corner).map { (-1, 1 - Float($0) / Float(Self.corner), Float($0) / Float(Self.corner) * edge) }
                + (0...Self.corner).map { (1, Float($0) / Float(Self.corner), 1 - (1 - Float($0) / Float(Self.corner)) * edge) }
        }
        let columns = places(width), rows = places(height)
        let third = Float(1) / Float(3).squareRoot(), halved = Float(0.5).squareRoot()
        for row in rows {
            for column in columns {
                // Between the ways the face, its two edges and its corner point.
                let s = column.out, t = row.out
                let along = s * (1 - t) * halved + s * t * third, above = t * (1 - s) * halved + s * t * third
                let ahead = (1 - s) * (1 - t) + (s * (1 - t) + t * (1 - s)) * halved + s * t * third
                let normal = (right * (along * column.side) + up * (above * row.side) + facing * ahead).normalized
                add((facing + right * column.side + up * row.side) * inner + normal * radius, normal: normal,
                    tangent: (right - normal * normal.dot(right)).normalized, column.share, row.share)
            }
        }
        for row in 0..<rows.count - 1 {
            for column in 0..<columns.count - 1 {
                addQuad(base + row * columns.count + column, base + (row + 1) * columns.count + column)
            }
        }
    }

    // MARK: Round shapes

    /// Which way a place around the y axis is from it, going from x towards -z, and the way it goes.
    private static func place(_ step: Int) -> (out: SIMD3<Float>, on: SIMD3<Float>) {
        let angle = 2 * Float.pi * Float(step % around) / Float(around)
        return (SIMD3(cos(angle), 0, -sin(angle)), SIMD3(-sin(angle), 0, -cos(angle)))
    }

    static func sphere(radius: Float) -> ShapeMesh {
        var shape = ShapeMesh()
        for ring in 0...around {
            let v = Float(ring) / Float(around), isPole = ring == 0 || ring == around
            let angle = (v - 0.5) * .pi
            // Each triangle at a pole has that pole for its own.
            for step in 0..<(isPole ? around : around + 1) {
                let (out, on) = place(step)
                let normal = isPole ? SIMD3(0, ring == 0 ? -1 : 1, 0) : out * cos(angle) + SIMD3(0, sin(angle), 0)
                shape.add(normal * radius, normal: normal, tangent: on, (Float(step) + (isPole ? 0.5 : 0)) / Float(around), v)
            }
        }
        let first = around, row = around + 1, last = first + (around - 2) * row
        for step in 0..<around { shape.indices += [step, first + step + 1, first + step] }
        for ring in 0..<around - 2 {
            for step in 0..<around { shape.addQuad(first + ring * row + step, first + (ring + 1) * row + step) }
        }
        for step in 0..<around { shape.indices += [last + step, last + step + 1, last + row + step] }
        return shape
    }

    static func cylinder(height: Float, radius: Float) -> ShapeMesh {
        var shape = ShapeMesh()
        for v in [0, 1] as [Float] {
            for step in 0...around {
                let (out, on) = place(step)
                shape.add(out * radius + SIMD3(0, (v - 0.5) * height, 0), normal: out, tangent: on, Float(step) / Float(around), v)
            }
        }
        for step in 0..<around { shape.addQuad(step, around + 1 + step) }
        shape.addDisc(at: -height / 2, radius: radius, up: -1)
        shape.addDisc(at: height / 2, radius: radius, up: 1)
        return shape
    }

    static func cone(height: Float, radius: Float) -> ShapeMesh {
        var shape = ShapeMesh()
        let slope = SIMD2(height, radius), length = (slope * slope).sum().squareRoot()
        let lean = length > 0 ? slope / length : SIMD2(1, 0)
        for (count, v) in [(around + 1, 0), (around, 1)] as [(Int, Float)] {
            for step in 0..<count {
                let (out, on) = place(step)
                shape.add(out * (radius * (1 - v)) + SIMD3(0, (v - 0.5) * height, 0), normal: out * lean.x + SIMD3(0, lean.y, 0),
                          tangent: on, v == 0 ? Float(step) / Float(around) : 0.5, v)
            }
        }
        for step in 0..<around { shape.indices += [step, step + 1, around + 1 + step] }
        shape.addDisc(at: -height / 2, radius: radius, up: -1)
        return shape
    }

    /// Adds a cylinder's or cone's end, facing up or down.
    private mutating func addDisc(at y: Float, radius: Float, up: Float) {
        let middle = positions.count
        add(SIMD3(0, y, 0), normal: SIMD3(0, up, 0), tangent: SIMD3(1, 0, 0), 0.5, 0.5)
        for step in 0..<Self.around {
            let (out, _) = Self.place(step)
            add(SIMD3(out.x * radius, y, out.z * up * radius), normal: SIMD3(0, up, 0), tangent: SIMD3(1, 0, 0),
                0.5 + out.x / 2, 0.5 - out.z / 2)
        }
        for step in 0..<Self.around { indices += [middle, middle + 1 + step, middle + 1 + (step + 1) % Self.around] }
    }

    /// How far across a length about zero a place is.
    private static func share(_ place: Float, of length: Float) -> Float { length > 0 ? place / length + 0.5 : 0 }
}

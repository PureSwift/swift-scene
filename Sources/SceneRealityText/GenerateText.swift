import Foundation
import SceneCore
import SceneReality

public extension MeshResource {

    /// The system's font at its usual size: RealityKit's own on tvOS, which names none.
    @usableFromInline
    internal static var defaultTextFont: Font {
        #if os(tvOS)
        .systemFont(ofSize: 16)
        #else
        .systemFont(ofSize: Font.systemFontSize)
        #endif
    }

    /// Text as a solid: the glyphs' outlines from FreeType, filled front and back and walled between, `extrusionDepth`
    /// deep about z = 0, as RealityKit makes it. Sizes are the font's points taken as metres.
    ///
    /// Without a container frame the text's bottom left is at the origin, its last line's descent resting on y = 0.
    /// With one, the first line starts at the frame's top, lines are broken by `lineBreakMode` to its width, and lines
    /// below it are left out. The front, back and walls are each a part, all with the first material. Where no font
    /// can be read the mesh is empty.
    static func generateText(_ string: String, extrusionDepth: Float = 0.25,
                             font: MeshResource.Font = MeshResource.defaultTextFont,
                             containerFrame: CGRect = .zero, alignment: CTTextAlignment = .left,
                             lineBreakMode: CTLineBreakMode = .byTruncatingTail) -> MeshResource {
        MeshResource(mesh: TextMesh.make(string, extrusionDepth: extrusionDepth, font: font, frame: containerFrame,
                                         alignment: alignment, lineBreakMode: lineBreakMode))
    }
}

enum TextMesh {

    /// How far a glyph's lines may stray from its curves, as a fraction of its em: a millimetre on text a metre tall.
    static let flatness: Float = 0.001

    static func make(_ string: String, extrusionDepth: Float, font: MeshResource.Font, frame: CGRect,
                     alignment: CTTextAlignment, lineBreakMode: CTLineBreakMode) -> SceneCore.MeshBuffer {
        guard !string.isEmpty, let file = FontFile(font),
              let glyphs = TextGlyphs.load(file, for: string, flatness: flatness) else { return empty }
        let layout = TextLayout(string, font: glyphs, size: file.size, frame: frame, alignment: alignment,
                                lineBreakMode: lineBreakMode)
        return extrude(layout, depth: max(extrusionDepth, 0))
    }

    static let empty = SceneCore.MeshBuffer(vertexCount: 0, streams: [
        VertexStream(semantic: .position, vectors: [SIMD3<Float>]()),
    ], indices: IndexBuffer([Int]()), submeshes: [])

    /// The glyphs filled front and back, and walled between when there's depth.
    static func extrude(_ layout: TextLayout, depth: Float) -> SceneCore.MeshBuffer {
        var positions: [SIMD3<Float>] = []
        var normals: [SIMD3<Float>] = []
        var coordinates: [SIMD2<Float>] = []
        var front: [Int] = [], back: [Int] = [], walls: [Int] = []
        let half = depth / 2

        for placed in layout.glyphs where !placed.glyph.contours.isEmpty {
            let contours = placed.glyph.contours.map { $0.map { placed.origin + $0 * layout.scale } }
            let points = contours.flatMap { $0 }
            let triangles = Triangulation.triangulate(contours)

            // Front, facing +z, and back, facing -z, wound the other way.
            for (z, normal, reversed) in [(half, SIMD3<Float>(0, 0, 1), false), (-half, SIMD3<Float>(0, 0, -1), true)] {
                let base = positions.count
                for p in points {
                    positions.append(SIMD3(p.x, p.y, z))
                    normals.append(normal)
                    coordinates.append(SIMD2(p.x, -p.y))
                }
                for t in triangles {
                    let corners = reversed ? [t.x, t.z, t.y] : [t.x, t.y, t.z]
                    if reversed { back += corners.map { $0 + base } } else { front += corners.map { $0 + base } }
                }
            }
            guard depth > 0 else { continue }

            // Walls round each contour, each edge facing out of the filled shape; curves are smooth across their
            // joins, corners sharp.
            for contour in contours {
                let count = contour.count
                let outward = Self.outwardSign(contour, all: contours)
                let edgeNormals: [SIMD2<Float>] = (0..<count).map { i in
                    let d = contour[(i + 1) % count] - contour[i]
                    let n = SIMD2(-d.y, d.x) * outward
                    let length = (n * n).sum().squareRoot()
                    return length > 0 ? n / length : .zero
                }
                let smoothness: Float = 0.82 // cos 35°
                func vertexNormal(edge: Int, neighbour: Int) -> SIMD2<Float> {
                    let a = edgeNormals[edge], b = edgeNormals[(neighbour + count) % count]
                    guard (a * b).sum() > smoothness else { return a }
                    let sum = a + b
                    let length = (sum * sum).sum().squareRoot()
                    return length > 0 ? sum / length : a
                }
                var along: Float = 0
                for i in 0..<count {
                    let a = contour[i], b = contour[(i + 1) % count]
                    let length = ((b - a) * (b - a)).sum().squareRoot()
                    guard length > 0 else { continue }
                    let na = vertexNormal(edge: i, neighbour: i - 1), nb = vertexNormal(edge: i, neighbour: i + 1)
                    let base = positions.count
                    positions += [SIMD3(a.x, a.y, half), SIMD3(a.x, a.y, -half), SIMD3(b.x, b.y, half), SIMD3(b.x, b.y, -half)]
                    normals += [SIMD3(na.x, na.y, 0), SIMD3(na.x, na.y, 0), SIMD3(nb.x, nb.y, 0), SIMD3(nb.x, nb.y, 0)]
                    coordinates += [SIMD2(along, 0), SIMD2(along, depth), SIMD2(along + length, 0), SIMD2(along + length, depth)]
                    along += length
                    // Wound counter-clockwise seen from outside.
                    let n = edgeNormals[i]
                    let faceNormal = (positions[base + 1] - positions[base]).cross(positions[base + 3] - positions[base])
                    if faceNormal.x * n.x + faceNormal.y * n.y >= 0 {
                        walls += [base, base + 1, base + 3, base, base + 3, base + 2]
                    } else {
                        walls += [base, base + 3, base + 1, base, base + 2, base + 3]
                    }
                }
            }
        }
        guard !positions.isEmpty else { return empty }

        var submeshes: [Submesh] = []
        var indices: [Int] = []
        for part in [front, back, walls] where !part.isEmpty {
            submeshes.append(Submesh(range: indices.count..<(indices.count + part.count), materialIndex: 0))
            indices += part
        }
        return SceneCore.MeshBuffer(
            vertexCount: positions.count,
            streams: [
                VertexStream(semantic: .position, vectors: positions),
                VertexStream(semantic: .normal, vectors: normals),
                VertexStream(semantic: .textureCoordinate(0), vectors: coordinates),
            ],
            indices: IndexBuffer(indices),
            submeshes: submeshes
        )
    }

    /// 1 when an edge's left-hand normal points out of the filled shape, -1 when it points in: tested at the
    /// contour's longest edge by the even-odd rule over the glyph's contours.
    static func outwardSign(_ contour: [SIMD2<Float>], all contours: [[SIMD2<Float>]]) -> Float {
        let count = contour.count
        var longest = 0
        var longestLength: Float = 0
        for i in 0..<count {
            let d = contour[(i + 1) % count] - contour[i]
            let length = (d * d).sum()
            if length > longestLength { longest = i; longestLength = length }
        }
        let a = contour[longest], b = contour[(longest + 1) % count]
        let d = b - a
        let left = SIMD2(-d.y, d.x) / max(longestLength.squareRoot(), 1e-12)
        let probe = (a + b) / 2 + left * max(longestLength.squareRoot() * 1e-3, 1e-6)
        var inside = false
        for other in contours {
            var j = other.count - 1
            for i in 0..<other.count {
                let p = other[i], q = other[j]
                if (p.y > probe.y) != (q.y > probe.y),
                   probe.x < (q.x - p.x) * (probe.y - p.y) / (q.y - p.y) + p.x {
                    inside.toggle()
                }
                j = i
            }
        }
        return inside ? -1 : 1
    }
}

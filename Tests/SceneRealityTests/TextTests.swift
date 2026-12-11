import Foundation
import Testing
@testable import SceneReality
@testable import SceneRealityText
import SceneCore

/// Whether a font can be read here: FontConfig finds one, or the platform's own.
@MainActor
private func hasFont() -> Bool {
    !MeshResource.generateText("I", font: .systemFont(ofSize: 0.1)).mesh.submeshes.isEmpty
}

/// On the main actor, as RealityKit generates text: off it, AppKit may give Helvetica at 12 points for a system font.
@Suite("Generated text", .enabled("Needs a font") { await hasFont() })
@MainActor
struct TextTests {

    let font = MeshResource.Font.systemFont(ofSize: 0.1)

    @Test("Front, back and walls are each a part, all with the first material")
    func parts() {
        let mesh = MeshResource.generateText("O", extrusionDepth: 0.2, font: font).mesh
        #expect(mesh.submeshes.count == 3)
        #expect(mesh.submeshes.allSatisfy { $0.materialIndex == 0 })
        #expect(MeshResource.generateText("O", extrusionDepth: 0, font: font).mesh.submeshes.count == 2)
        #expect(MeshResource.generateText("", font: font).expectedMaterialCount == 0)
        #expect(MeshResource.generateText(" ", font: font).expectedMaterialCount == 0)
    }

    @Test("The front faces +z at half the depth, the back -z; walls face out of the letter")
    func normals() throws {
        let mesh = MeshResource.generateText("I", extrusionDepth: 0.2, font: font).mesh
        let positions = mesh.positions
        let stream = try #require(mesh.stream(.normal))
        let normals = (0..<stream.vertexCount).map { SIMD3<Float>(stream[$0]) }
        let center = mesh.bounds.center
        for submesh in mesh.submeshes.prefix(2) {
            for triangle in mesh.triangles(in: submesh) {
                let a = positions[triangle.x], b = positions[triangle.y], c = positions[triangle.z]
                let faceNormal = (b - a).cross(c - a)
                // Wound counter-clockwise about the way the face looks.
                #expect(faceNormal.z * normals[triangle.x].z > 0)
                #expect(abs(abs(a.z) - 0.1) < 1e-5)
            }
        }
        for triangle in mesh.triangles(in: mesh.submeshes[2]) {
            let a = positions[triangle.x], b = positions[triangle.y], c = positions[triangle.z]
            let faceNormal = (b - a).cross(c - a)
            let middle = (a + b + c) / 3
            // An I is convex: every wall faces away from its middle.
            #expect(faceNormal.x * (middle.x - center.x) + faceNormal.y * (middle.y - center.y) > 0)
        }
    }

    @Test("Wrapped lines stay within the frame's width; truncated ones in one line")
    func wrapping() {
        let frame = CGRect(x: 0, y: 0, width: 0.4, height: 2)
        let text = "WWW WWW WWW WWW"
        let wrapped = MeshResource.generateText(text, font: font, containerFrame: frame, lineBreakMode: .byWordWrapping)
        let one = MeshResource.generateText("WWW", font: font)
        #expect(wrapped.bounds.max.x <= 0.4 + 1e-4)
        #expect(wrapped.bounds.extents.y > one.bounds.extents.y * 2)

        let truncated = MeshResource.generateText(text, font: font, containerFrame: frame, lineBreakMode: .byTruncatingTail)
        #expect(truncated.bounds.max.x <= 0.4 + 1e-4)
        #expect(truncated.bounds.extents.y < one.bounds.extents.y * 1.5)

        // A frame too short for a second line shows only the first.
        let short = CGRect(x: 0, y: 0, width: 0.4, height: 0.15)
        let cut = MeshResource.generateText(text, font: font, containerFrame: short, lineBreakMode: .byWordWrapping)
        #expect(cut.bounds.extents.y < one.bounds.extents.y * 1.5)
    }

    @Test("FontConfig finds a file for a generic family, and FreeType reads its glyphs")
    func fontConfig() throws {
        let found = try #require(FontFile.find(pattern: "sans-serif"))
        let glyphs = try #require(TextGlyphs.load(FontFile(path: found.path, index: found.index, size: 1), for: "Ag",
                                                  flatness: 0.001))
        #expect(glyphs.glyphs["A"]?.contours.isEmpty == false)
        #expect(glyphs.ascender > 0 && glyphs.descender > 0)
    }

    @Test("Curves are cut into as many lines as keep them within the tolerance; a contour's closing point isn't repeated")
    func flattening() {
        let quad: [TextGlyphs.Segment] = [
            .move(SIMD2(0, 0)),
            .line(SIMD2(10, 0)),
            .quad(SIMD2(10, 10), SIMD2(0, 10)),
            .line(SIMD2(0, 0)),
            .close,
        ]
        // The quadratic bends by |(10, 0) - 2(10, 10) + (0, 10)| = √200: six lines keep it within 0.1, as √200 / 4·36.
        let contours = TextGlyphs.flatten(quad, tolerance: 0.1)
        #expect(contours.count == 1)
        #expect(contours[0].count == 2 + 6)
        #expect(contours[0].first != contours[0].last)
        // A tenth the tolerance takes about √10 times the lines, √(√200 / 0.04) = 18.8; a curve that hardly bends
        // takes one.
        #expect(TextGlyphs.flatten(quad, tolerance: 0.01)[0].count == 2 + 19)
        let straight = TextGlyphs.flatten([.move(.zero), .line(SIMD2(10, 0)), .quad(SIMD2(10, 5), SIMD2(10.01, 10)), .close],
                                          tolerance: 0.1)
        #expect(straight[0].count == 3)

        // Every point of a cubic lies within the tolerance of its lines.
        let start = SIMD2<Float>(0, 0), c1 = SIMD2<Float>(0, 40), c2 = SIMD2<Float>(60, 40), end = SIMD2<Float>(60, 0)
        let cut = TextGlyphs.flatten([.move(start), .cubic(c1, c2, end), .close], tolerance: 0.05)[0]
        func cubic(_ t: Float) -> SIMD2<Float> {
            let u = 1 - t
            return start * (u * u * u) + c1 * (3 * u * u * t) + c2 * (3 * u * t * t) + end * (t * t * t)
        }
        func distance(_ p: SIMD2<Float>, _ a: SIMD2<Float>, _ b: SIMD2<Float>) -> Float {
            let ab = b - a, t = max(0, min(1, ((p - a) * ab).sum() / (ab * ab).sum()))
            let d = p - (a + ab * t)
            return (d * d).sum().squareRoot()
        }
        let lines = cut.count - 1
        #expect(lines > 6 && lines <= 32)
        var worst: Float = 0
        for i in 0..<lines {
            for k in 0...10 {
                let t = (Float(i) + Float(k) / 10) / Float(lines)
                worst = max(worst, distance(cubic(t), cut[i], cut[i + 1]))
            }
        }
        #expect(worst <= 0.05)
    }
}

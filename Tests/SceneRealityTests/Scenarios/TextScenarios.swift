#if canImport(SceneReality)
import Foundation
import SceneReality
import SceneRealityText
#else
import Foundation
import RealityKit
#endif

/// How generated text is laid out: where it starts, how deep it is and how its lines and frame place it. Glyph sizes
/// depend on the font, so only signs, ratios and depths are recorded.
@MainActor
enum TextScenarios {
    static func run() -> Observations {
        var o = Observations()
        let font = MeshResource.Font.systemFont(ofSize: 0.1)

        let a = MeshResource.generateText("A", extrusionDepth: 0.25, font: font)
        o.record("a.minZ", a.bounds.min.z)
        o.record("a.maxZ", a.bounds.max.z)
        o.record("a.materials", a.expectedMaterialCount)
        o.record("a.minX>=0", a.bounds.min.x >= -0.001)
        o.record("a.minY>=0", a.bounds.min.y >= -0.001)
        o.record("a.height<size", a.bounds.max.y < 0.1)

        let thin = MeshResource.generateText("A", extrusionDepth: 0.01, font: font)
        o.record("thin.minZ", thin.bounds.min.z)
        o.record("thin.maxZ", thin.bounds.max.z)

        let flat = MeshResource.generateText("A", extrusionDepth: 0, font: font)
        o.record("flat.minZ", flat.bounds.min.z)
        o.record("flat.maxZ", flat.bounds.max.z)

        let g = MeshResource.generateText("g", extrusionDepth: 0.25, font: font)
        o.record("g.minY<0", g.bounds.min.y < -0.001)

        let defaults = MeshResource.generateText("A")
        o.record("defaults.minZ", defaults.bounds.min.z)
        o.record("defaults.maxZ", defaults.bounds.max.z)
        o.record("defaults.size", defaults.bounds.max.y / a.bounds.max.y)

        let wide = MeshResource.generateText("AA", extrusionDepth: 0.25, font: font)
        o.record("wide.wider", wide.bounds.extents.x > a.bounds.extents.x * 1.5)

        let lines = MeshResource.generateText("A\nA", extrusionDepth: 0.25, font: font)
        o.record("lines.taller", lines.bounds.extents.y > a.bounds.extents.y * 1.5)
        o.record("lines.secondBelow", lines.bounds.min.y < a.bounds.min.y - 0.05)
        o.record("lines.topSame", abs(lines.bounds.max.y - a.bounds.max.y) < 0.001)

        let empty = MeshResource.generateText("", extrusionDepth: 0.25, font: font)
        o.record("empty.materials", empty.expectedMaterialCount)

        let frame = CGRect(x: 0.5, y: 0.25, width: 1, height: 0.5)
        let left = MeshResource.generateText("A", extrusionDepth: 0.25, font: font, containerFrame: frame,
                                             alignment: .left, lineBreakMode: .byWordWrapping)
        o.record("frame.left.start", left.bounds.min.x >= 0.5 && left.bounds.min.x < 0.52)
        o.record("frame.left.top", Float(frame.maxY) - left.bounds.max.y < 0.1)
        o.record("frame.left.inside", left.bounds.min.y > Float(frame.minY))
        let center = MeshResource.generateText("A", extrusionDepth: 0.25, font: font, containerFrame: frame,
                                               alignment: .center, lineBreakMode: .byWordWrapping)
        o.record("frame.center.middle", abs((center.bounds.min.x + center.bounds.max.x) / 2 - 1) < 0.01)
        let right = MeshResource.generateText("A", extrusionDepth: 0.25, font: font, containerFrame: frame,
                                              alignment: .right, lineBreakMode: .byWordWrapping)
        o.record("frame.right.end", abs(right.bounds.max.x - 1.5) < 0.01)

        let wrapped = MeshResource.generateText("AAAA AAAA AAAA AAAA", extrusionDepth: 0.25, font: font,
                                                containerFrame: CGRect(x: 0, y: 0, width: 0.3, height: 2),
                                                alignment: .left, lineBreakMode: .byWordWrapping)
        o.record("wrapped.within", wrapped.bounds.max.x <= 0.301)
        o.record("wrapped.lines", wrapped.bounds.extents.y > a.bounds.extents.y * 2.5)
        return o
    }
}

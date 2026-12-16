import Foundation
import SceneCore
import SceneGraph
@testable import SceneUSD
import Testing

/// The USD Working Group's sample assets (https://github.com/usd-wg/assets), against what OpenUSD 26.11 makes of
/// them (`generate-usd-wg-reference.py` writes `usd-wg-reference.json`).
///
/// The assets aren't in this repository: `Tools/fetch-usd-wg-assets.sh <directory>` fetches the pinned commit, and
/// `USD_WG_ASSETS=<directory>` runs these tests. With `SCENE_REQUIRE_USD_WG_ASSETS=1`, as in CI, missing assets fail.
///
/// Each file OpenUSD opens must load, but for the few listed in `expectedFailures`, and draw the same gprims, for the
/// `default` and `proxy` purposes at the start time code: each with the same local bounds (but for skinned meshes,
/// which are posed) and transform to the stage's root, and the same materials bound for `preview`.
@Suite struct USDSampleAssetTests {
    struct Reference: Decodable {
        struct File: Decodable {
            struct Gprim: Decodable {
                var range: [Double]
                var matrix: [Double]
                var materials: [String]
                var skinned: Bool
            }
            var opens: Bool
            var gprims: [String: Gprim]?
        }
        var commit: String?
        var files: [String: File]
    }

    /// Files OpenUSD opens that this reader rejects, with the reason each throws.
    static let expectedFailures: [String: String] = [
        // A projective matrix, which SceneGraph's affine transforms can't hold.
        "test_assets/schemaTests/usdGeom/transforms/weird_matrix_transform.usda": "Non-affine USD transforms",
    ]

    static let directory = ProcessInfo.processInfo.environment["USD_WG_ASSETS"].map { URL(fileURLWithPath: $0) }
    static let required = ProcessInfo.processInfo.environment["SCENE_REQUIRE_USD_WG_ASSETS"] == "1"

    static let reference = Result { () throws -> Reference in
        let url = try #require(Bundle.module.url(forResource: "usd-wg-reference", withExtension: "json", subdirectory: "Fixtures"))
        return try JSONDecoder().decode(Reference.self, from: Data(contentsOf: url))
    }

    static let files = ((try? reference.get())?.files.keys.sorted()) ?? []

    @Test func assetsArePresentAtTheReferencedCommit() throws {
        guard let directory = Self.directory else {
            #expect(!Self.required, "USD_WG_ASSETS isn't set; Tools/fetch-usd-wg-assets.sh fetches the assets")
            return
        }
        let commit = try String(contentsOf: directory.appendingPathComponent("COMMIT"), encoding: .utf8)
        #expect(commit.trimmingCharacters(in: .whitespacesAndNewlines) == (try Self.reference.get().commit ?? ""))
    }

    static func load(_ file: URL) throws -> Scene {
        let folder = file.deletingLastPathComponent()
        let decoder = USDSceneDecoder(resourceLoader: { path in
            [UInt8](try Data(contentsOf: folder.appendingPathComponent(path.removingPercentEncoding ?? path)))
        })
        return try decoder.decodeScene([UInt8](try Data(contentsOf: file)))
    }

    /// The node at a prim path, under the scene's root.
    static func node(_ path: String, in scene: Scene) -> Node? {
        var node: Node? = scene.rootNode
        for name in path.split(separator: "/") { node = node?.children.first { $0.name == String(name) } }
        return node
    }

    @Test(.enabled(if: directory != nil), arguments: files)
    func drawsWhatOpenUSDDraws(_ path: String) throws {
        let expected = try #require(try Self.reference.get().files[path])
        guard expected.opens else { return }
        let url = try #require(Self.directory).appendingPathComponent(path)
        if let reason = Self.expectedFailures[path] {
            #expect { _ = try Self.load(url) } throws: { String(describing: $0).contains(reason) }
            return
        }
        try Self.compare(try Self.load(url), with: expected.gprims ?? [:], path)
    }

    /// Checks that `scene` draws `gprims`, as the reference records them.
    static func compare(_ scene: Scene, with gprims: [String: Reference.File.Gprim], _ path: String) throws {
        let root = scene.rootNode.worldTransform.inverted ?? .identity
        var drawn: Set<String> = []
        func visit(_ node: Node, _ path: String) {
            guard !node.isHidden else { return }
            if node.geometry != nil { drawn.insert(path) }
            for child in node.children { visit(child, path + "/" + (child.name ?? "")) }
        }
        for child in scene.rootNode.children { visit(child, "/" + (child.name ?? "")) }
        #expect(drawn == Set(gprims.keys), "\(path): drawn gprims")
        for (prim, gprim) in gprims.sorted(by: { $0.key < $1.key }) {
            guard let node = Self.node(prim, in: scene), let geometry = node.geometry else { continue }
            // OpenUSD's matrices are row-major with translation in the last row: our column-major elements.
            let world = (root * node.worldTransform).columnMajorElements
            let scale = max(1, gprim.matrix.map(abs).max() ?? 1)
            #expect(zip(world, gprim.matrix).allSatisfy { abs(Double($0) - $1) <= 1e-4 * scale }, "\(path) \(prim): transform \(world) vs \(gprim.matrix)")
            if !gprim.skinned {
                let positions = geometry.mesh.positions
                var low = SIMD3<Float>(repeating: .infinity), high = -low
                for p in positions { low = pointwiseMin(low, p); high = pointwiseMax(high, p) }
                let ours = [low.x, low.y, low.z, high.x, high.y, high.z].map(Double.init)
                let size = max(1e-3, zip(gprim.range.prefix(3), gprim.range.suffix(3)).map { abs($1 - $0) }.max() ?? 0)
                #expect(zip(ours, gprim.range).allSatisfy { abs($0 - $1) <= 1e-4 * size }, "\(path) \(prim): bounds \(ours) vs \(gprim.range)")
            }
            let none = MaterialDescriptor.default.name ?? ""
            let materials = Set(geometry.mesh.submeshes.map { geometry.materials[$0.materialIndex % geometry.materials.count].descriptor.name ?? "" })
            #expect(materials == Set(gprim.materials.map { $0.isEmpty || $0 == "-" ? none : $0 }), "\(path) \(prim): materials")
        }
    }
}

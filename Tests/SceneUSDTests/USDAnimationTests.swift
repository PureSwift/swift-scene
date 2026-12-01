import Foundation
import SceneCore
import SceneGraph
@testable import SceneUSD
import Testing

/// Time-sampled transforms and points, and UsdSkel skinning, against what OpenUSD 26.11 computes for the same files
/// (`generate-animation.py` writes the fixtures and `animation-reference.json`).
@Suite struct USDAnimationTests {

    struct Reference: Decodable {
        var times: [Double]
        var transforms: [String: [String: [Float]]]
        var points: [String: [String: [[Float]]]]
    }

    static let references = Result { () throws -> [String: Reference] in
        let url = try #require(Bundle.module.url(forResource: "animation-reference", withExtension: "json", subdirectory: "Fixtures"))
        return try JSONDecoder().decode([String: Reference].self, from: Data(contentsOf: url))
    }

    static func scene(_ file: String) throws -> (Scene, USDSceneRuntime) {
        let scene = try USDSceneDecoder().decodeScene(try USDTimeSampleTests.fixture(file))
        let runtime = try #require(scene.systems.first { $0 is USDSceneRuntime } as? USDSceneRuntime)
        return (scene, runtime)
    }

    static func node(_ path: String, in scene: Scene) -> Node? {
        var node: Node? = scene.rootNode
        for name in path.split(separator: "/") {
            node = node?.children.first { $0.name == String(name) }
        }
        return node
    }

    static func key(_ time: Double) -> String { String(time) }

    @Test(arguments: ["animation.usda", "skinning.usda"])
    func transformsAndPointsMatchOpenUSD(_ file: String) throws {
        let reference = try #require(try Self.references.get()[file])
        let (scene, runtime) = try Self.scene(file)
        for time in reference.times {
            try runtime.apply(at: time)
            for (path, frames) in reference.transforms {
                // Skeletons' joints aren't nodes; every Xformable prim is.
                let node = try #require(Self.node(path, in: scene), "\(path)")
                let expected = try #require(frames[Self.key(time)])
                #expect(close(node.worldTransform.columnMajorElements, expected, 1e-4), "\(file) \(path) at \(time)")
            }
            for (path, frames) in reference.points {
                let node = try #require(Self.node(path, in: scene), "\(path)")
                let expected = try #require(frames[Self.key(time)]).map { SIMD3($0[0], $0[1], $0[2]) }
                let world = try #require(node.geometry?.mesh).positions.map { node.worldTransform.transformPoint($0) }
                // Vertices are the points of each triangle corner, so compare as sets of points.
                let unmatched = world.filter { vertex in !expected.contains { ($0 - vertex).length < 1e-4 } }
                let unused = expected.filter { point in !world.contains { ($0 - point).length < 1e-4 } }
                #expect(unmatched.isEmpty && unused.isEmpty, "\(file) \(path) at \(time): \(unmatched) vs \(unused)")
            }
        }
    }

    @Test func runtimeLoopsThroughTheStageTime() throws {
        let (scene, runtime) = try Self.scene("animation.usda")
        #expect(runtime.startTimeCode == 0 && runtime.endTimeCode == 48 && runtime.timeCodesPerSecond == 24)
        scene.update(by: .milliseconds(500))
        #expect(abs(runtime.timeCode - 12) < 1e-9)
        scene.update(by: .milliseconds(2000))
        #expect(abs(runtime.timeCode - 12) < 1e-9, "2.5 seconds is 60 time codes, 12 past the end")
        runtime.loops = false
        #expect(runtime.timeCode == 48)
    }

    @Test func staticStagesHaveNoRuntime() throws {
        let text = "#usda 1.0\n( metersPerUnit = 1 )\ndef Xform \"Still\" { double3 xformOp:translate = (1, 2, 3)\n uniform token[] xformOpOrder = [\"xformOp:translate\"] }\n"
        let scene = try USDSceneDecoder().decodeScene(try USDStage(usda: Array(text.utf8)))
        #expect(!scene.systems.contains { $0 is USDSceneRuntime })
    }

    /// Joint weights left unnormalized, as a skinner that normalized them would, don't match OpenUSD's points.
    @Test func skinningUsesTheWeightsAsAuthored() throws {
        let reference = try #require(try Self.references.get()["skinning.usda"])
        let (scene, runtime) = try Self.scene("skinning.usda")
        try runtime.apply(at: 0)
        let leg = try #require(Self.node("/World/Offset/Character/Leg", in: scene))
        let expected = try #require(reference.points["/World/Offset/Character/Leg"]?["0.0"])
        // The last point's weights are 0.1 and 0.3.
        let last = SIMD3(expected[5][0], expected[5][1], expected[5][2])
        let world = try #require(leg.geometry?.mesh).positions.map { leg.worldTransform.transformPoint($0) }
        #expect(world.contains { ($0 - last).length < 1e-4 })
    }
}

func close(_ a: [Float], _ b: [Float], _ tolerance: Float) -> Bool {
    a.count == b.count && zip(a, b).allSatisfy { abs($0 - $1) <= tolerance * max(1, abs($1)) }
}

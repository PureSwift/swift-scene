import Foundation
import SceneCore
import SceneGraph
@testable import SceneUSD
import Testing

/// Every UsdLux light type, display colors and opacity (inherited too), and subdivision surfaces, from `breadth.usda`.
/// OpenUSD 26.11 resolves the lights' inputs, schema fallbacks included, and the meshes' primvars
/// (`generate-breadth.py`); the tests check the decoder's mapping of those values.
@Suite struct USDBreadthTests {

    struct Reference: Decodable {
        struct Light: Decodable { var type: String; var inputs: [String: [Float]] }
        struct Primvar: Decodable { var interpolation: String; var values: [[Float]] }
        struct Mesh: Decodable {
            var subdivisionScheme: String
            var points: [[Float]]
            var displayColor: Primvar?
            var displayOpacity: Primvar?
        }
        var lights: [String: Light]
        var meshes: [String: Mesh]
    }

    static let reference = Result { () throws -> Reference in
        let url = try #require(Bundle.module.url(forResource: "breadth-reference", withExtension: "json", subdirectory: "Fixtures"))
        return try JSONDecoder().decode(Reference.self, from: Data(contentsOf: url))
    }

    static func scene() throws -> Scene {
        try USDSceneDecoder().decodeScene(try USDTimeSampleTests.fixture("breadth.usda"))
    }

    @Test func lightsMapOpenUSDsResolvedInputs() throws {
        let reference = try Self.reference.get()
        let scene = try Self.scene()
        for (path, expected) in reference.lights {
            let node = try #require(USDAnimationTests.node(path, in: scene), "\(path)")
            let light = try #require(node.light, "\(path)")
            func input(_ name: String) -> Float? { expected.inputs[name]?.first }
            let normalize = input("inputs:normalize") == 1
            var area: Float = 1
            var kind = LightDescriptor.Kind.omni
            switch expected.type {
            case "DistantLight":
                kind = .directional
                if !normalize, let angle = input("inputs:angle"), angle > 0 {
                    area = 2 * .pi * (1 - cos(angle * .pi / 180 / 2))
                }
            case "SphereLight":
                if !normalize, input("treatAsPoint") != 1, let r = input("inputs:radius"), r > 0 { area = .pi * r * r }
            case "DiskLight":
                kind = .spot
                if !normalize { area = .pi * pow(input("inputs:radius")!, 2) }
            case "RectLight":
                kind = .spot
                if !normalize { area = input("inputs:width")! * input("inputs:height")! }
            case "CylinderLight":
                if !normalize, input("treatAsLine") != 1 { area = 2 * input("inputs:radius")! * input("inputs:length")! }
            default:
                kind = .ambient
            }
            var outer: Float = 180
            if let angle = input("inputs:shaping:cone:angle"), angle < 90, kind == .omni || kind == .spot {
                kind = .spot
                outer = 2 * angle
            }
            let strength = input("inputs:intensity")! * pow(2, input("inputs:exposure")!) * 1000 * area
            #expect(light.kind == kind, "\(path) kind")
            #expect(abs(light.intensity - strength) <= 1e-3 * max(1, strength), "\(path) intensity \(light.intensity) vs \(strength)")
            let color = expected.inputs["inputs:color"]!
            #expect(light.color == SIMD3(color[0], color[1], color[2]), "\(path) color")
            let temperature = input("inputs:enableColorTemperature") == 1 ? input("inputs:colorTemperature")! : 6500
            #expect(light.temperature == temperature, "\(path) temperature")
            #expect(light.castsShadow == (kind != .ambient && (input("inputs:shadow:enable") ?? 1) == 1), "\(path) shadows")
            if kind == .spot {
                #expect(light.spotOuterAngle == outer, "\(path) cone")
                #expect(abs(light.spotInnerAngle - outer * (1 - (input("inputs:shaping:cone:softness") ?? 0))) < 1e-4, "\(path) inner cone")
            }
        }
    }

    @Test func displayColorsAndOpacityFollowOpenUSDsPrimvars() throws {
        let reference = try Self.reference.get()
        let scene = try Self.scene()
        for (path, expected) in reference.meshes {
            let node = try #require(USDAnimationTests.node(path, in: scene), "\(path)")
            let mesh = try #require(node.geometry?.mesh)
            let colors = try #require(mesh.stream(.color), "\(path) has no colors")
            let positions = mesh.positions
            for vertex in 0..<mesh.vertexCount {
                let point = try #require(expected.points.firstIndex { SIMD3($0[0], $0[1], $0[2]) == positions[vertex] })
                let rgb = expected.displayColor.map { $0.interpolation == "constant" ? $0.values[0] : $0.values[point] } ?? [1, 1, 1]
                let alpha = expected.displayOpacity.map { $0.interpolation == "constant" ? $0.values[0][0] : $0.values[point][0] } ?? 1
                #expect(Array(colors[vertex]) == rgb + [alpha], "\(path) vertex \(vertex)")
            }
        }
    }

    @Test func subdivisionSurfacesAreSmoothCages() throws {
        let scene = try Self.scene()
        let mesh = try #require(USDAnimationTests.node("/World/Cube", in: scene)?.geometry?.mesh)
        let normals = try #require(mesh.stream(.normal))
        // Each corner of the cube has one normal across its three faces, along its diagonal; the authored ones apply
        // only to a polygonal mesh.
        for (vertex, position) in mesh.positions.enumerated() {
            let n = SIMD3(normals[vertex].map { $0 })
            #expect((SIMD3(n[0], n[1], n[2]) - position.normalized).length < 1e-5, "vertex \(vertex)")
        }
        #expect(mesh.vertexCount == 36)
    }
}

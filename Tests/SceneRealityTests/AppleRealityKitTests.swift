import Foundation
import SceneReality
import Testing

/// Each scenario in `Scenarios/` against what Apple's RealityKit observed running it (`Tools/realitykit-oracle`).
@MainActor
@Suite struct AppleRealityKitTests {
    static func recorded(_ name: String) throws -> [String: String] {
        let url = try #require(Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "Fixtures/oracle"))
        return try JSONDecoder().decode([String: String].self, from: Data(contentsOf: url))
    }

    @Test(arguments: ["transforms", "resources", "defaults", "animations", "physics", "particles", "text"])
    func observesWhatAppleRealityKitObserves(_ name: String) throws {
        let expected = try Self.recorded(name)
        let observed = try #require(scenarios.first { $0.name == name }).run().dictionary
        #expect(Set(observed.keys) == Set(expected.keys), "\(name): observations")
        for key in expected.keys.sorted() {
            guard let ours = observed[key] else { continue }
            #expect(ours == expected[key], "\(name) \(key): \(ours) vs \(expected[key]!)")
        }
    }
}

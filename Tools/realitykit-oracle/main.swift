// Records Apple's RealityKit as reference data for SceneReality's tests. macOS only; never part of a build or test. It
// produces data only: no Apple code or binaries are copied, and the tests compare against its JSON.
//
//   Tools/realitykit-oracle/run.sh
//
// Runs every scenario in Tests/SceneRealityTests/Scenarios against Apple's RealityKit and writes what each observed to
// Tests/SceneRealityTests/Fixtures/oracle/<scenario>.json, one key and its value per line, sorted.
import Foundation
import RealityKit

let output = URL(fileURLWithPath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
try MainActor.assumeIsolated {
    for scenario in scenarios {
        let observed = scenario.run().dictionary
        var lines = ["{"]
        let keys = observed.keys.sorted()
        for (index, key) in keys.enumerated() {
            let encoded = String(decoding: try JSONEncoder().encode([key: observed[key]!]), as: UTF8.self)
            lines.append("  " + encoded.dropFirst().dropLast() + (index < keys.count - 1 ? "," : ""))
        }
        lines.append("}")
        try (lines.joined(separator: "\n") + "\n").write(to: output.appendingPathComponent(scenario.name + ".json"),
                                                          atomically: true, encoding: .utf8)
        print("\(scenario.name): \(keys.count) observations")
    }
}

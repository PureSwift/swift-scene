// Records Apple's USDKit as reference data for SceneUSDKit's tests. macOS 27 or later only; never part of a build or
// test. It produces data only: no Apple code or binaries are copied, and the tests compare against its JSON.
//
//   Tools/usdkit-oracle/run.sh
//
// Runs every scenario in Tests/SceneUSDKitTests/Scenarios against Apple's USDKit and writes what each observed to
// Tests/SceneUSDKitTests/Fixtures/oracle/<scenario>.json, one key and its value per line, sorted.
import Foundation
import USDKit

// On macOS 27.0.1 (26A434), USDKit's value type registry is set up right only by a layer that's read before anything else
// is used. Set up by a static value type such as `.bool`, it's left without most types, so that USDA can't be parsed and
// schemas have no definitions; `ValueType.type(named:)` or `USDStage.open` before it's set up crashes.
try USDLayer().importContents(from: "#usda 1.0\n")

let output = URL(fileURLWithPath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
for scenario in scenarios {
    let observed = scenario.run().dictionary
    var lines = ["{"]
    let keys = observed.keys.sorted()
    for (index, key) in keys.enumerated() {
        let encoded = String(decoding: try JSONEncoder().encode([key: observed[key]!]), as: UTF8.self)
        lines.append("  " + encoded.dropFirst().dropLast() + (index < keys.count - 1 ? "," : ""))
    }
    lines.append("}")
    try (lines.joined(separator: "\n") + "\n").write(to: output.appendingPathComponent(scenario.name + ".json"), atomically: true, encoding: .utf8)
    print("\(scenario.name): \(keys.count) observations")
}

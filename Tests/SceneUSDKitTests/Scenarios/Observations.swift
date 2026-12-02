// Shared by SceneUSDKit's tests and Tools/usdkit-oracle: the same scenarios compile against SceneUSDKit (in the tests)
// and against Apple's USDKit (in the oracle, which records what it observes), so each is also a source-compatibility
// test.

/// What a scenario observed: named results, each as text.
struct Observations {
    private(set) var entries: [(key: String, value: String)] = []
    private var prefix: [String] = []

    /// Records `value` as `key`, under the current group.
    mutating func record(_ key: String, _ value: Any?) {
        let text = value.map { String(describing: $0) } ?? "nil"
        entries.append(((prefix + [key]).joined(separator: "."), text))
    }

    /// Records what `body` observes under `name`.
    mutating func group(_ name: String, _ body: (inout Observations) -> Void) {
        prefix.append(name)
        body(&self)
        prefix.removeLast()
    }

    var dictionary: [String: String] { Dictionary(entries, uniquingKeysWith: { _, last in last }) }
}

/// Every scenario, by name.
let scenarios: [(name: String, run: @Sendable () -> Observations)] = [
    ("values", ValueScenarios.run),
    ("paths", PathScenarios.run),
    ("layers", LayerScenarios.run),
    ("schemas", SchemaScenarios.run),
    ("instances", InstanceScenarios.run),
    ("metadata", MetadataScenarios.run),
    ("objects", ObjectScenarios.run),
]

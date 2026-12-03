// Shared by SceneReality's tests and Tools/realitykit-oracle: the same scenarios compile against SceneReality (in the
// tests) and against Apple's RealityKit (in the oracle, which records what it observes), so each is also a
// source-compatibility test.

/// What a scenario observed: named results, each as text, numbers to three places.
struct Observations {
    private(set) var entries: [(key: String, value: String)] = []
    private var prefix: [String] = []

    /// Records `value` as `key`, under the current group.
    mutating func record(_ key: String, _ value: Any?) {
        let text = value.map { String(describing: $0) } ?? "nil"
        entries.append(((prefix + [key]).joined(separator: "."), text))
    }

    mutating func record(_ key: String, _ value: Float) {
        record(key, Self.text(value))
    }

    mutating func record(_ key: String, _ value: SIMD2<Float>) {
        record(key, "(\(Self.text(value.x)), \(Self.text(value.y)))")
    }

    mutating func record(_ key: String, _ value: SIMD3<Float>) {
        record(key, "(\(Self.text(value.x)), \(Self.text(value.y)), \(Self.text(value.z)))")
    }

    /// Records what `body` observes under `name`.
    mutating func group(_ name: String, _ body: (inout Observations) -> Void) {
        prefix.append(name)
        body(&self)
        prefix.removeLast()
    }

    var dictionary: [String: String] { Dictionary(entries, uniquingKeysWith: { _, last in last }) }

    /// A number to three places, without a sign on zero.
    static func text(_ value: Float) -> String {
        guard value.isFinite, abs(value) < 1e9 else { return value.isNaN ? "nan" : value > 0 ? "inf" : "-inf" }
        let rounded = (value * 1000).rounded() / 1000
        let shown = rounded == 0 ? 0 : rounded
        let thousandths = Int((shown * 1000).rounded())
        let sign = thousandths < 0 ? "-" : ""
        let magnitude = abs(thousandths)
        let fraction = String(magnitude % 1000)
        return "\(sign)\(magnitude / 1000).\(String(repeating: "0", count: 3 - fraction.count))\(fraction)"
    }
}

/// Every scenario, by name.
@MainActor
let scenarios: [(name: String, run: @MainActor () -> Observations)] = [
    ("transforms", TransformScenarios.run),
    ("resources", ResourceScenarios.run),
    ("defaults", DefaultScenarios.run),
    ("animations", AnimationScenarios.run),
    ("physics", PhysicsScenarios.run),
    ("particles", ParticleScenarios.run),
    ("text", TextScenarios.run),
]

import Foundation
#if canImport(SceneUSDKit)
import SceneUSDKit
#else
import USDKit
#endif

/// Instancing: which prims are instances, which share a prototype, the prototypes' prims and instance proxies (the
/// prims below an instance, as its prototype's), and what the stage's traversals visit. Prototypes are named here by
/// their first instance in `instances`, as `<prototype of /Path>`: their numbers (`/__Prototype_N`) follow the order
/// OpenUSD made them, which depends on the stage's edits and, for a stage opened as it is, on a hash table's order.
enum InstanceScenarios {
    /// The stage, built through the API (Apple's USDKit on macOS 27.0.1 doesn't read `instanceable` or `variants` from
    /// text): an asset with a nested instance, a second asset referencing it, and instances of each. Prims are made
    /// instanceable last, since neither USDKit authors below an instance.
    static func build() throws -> USDStage {
        let stage = try USDStage(displayName: "Instances")
        func define(_ path: USDLayer.Path, _ type: USDToken, references target: USDLayer.Path? = nil, weight: Double? = nil) throws {
            let prim = stage.definePrim(at: path, type: type)
            if let target { try prim.references.add(to: target) }
            if let weight { _ = prim.makeAttribute(named: "weight", as: .type(named: "double")).setValue(weight) }
        }
        try define("/Leaf", "Xform")
        // Apple's USDKit on macOS 27.0.1 fails a process's first `makeAttribute`.
        _ = stage.prim(at: "/Leaf").makeAttribute(named: "first", as: .type(named: "double"))
        try define("/Leaf/Geo", "Cube", weight: 3)
        try define("/Asset", "Xform")
        try define("/Asset/Body", "Mesh", weight: 2)
        try define("/Asset/Inner", "Xform", references: "/Leaf")
        try define("/Blue", "Xform", references: "/Asset")
        try define("/Blue/Blue", "Scope")
        try define("/Other", "Xform")
        try define("/Other/Ball", "Sphere")
        try define("/Z", "Xform", references: "/Other")
        try define("/Group", "Scope")
        try define("/Group/B", "Xform", references: "/Blue")
        try define("/Group/A", "Xform", references: "/Asset")
        // An instance's own opinions on its descendants don't reach them.
        _ = stage.overridePrim(at: "/Group/A/Body").makeAttribute(named: "weight", as: .type(named: "double")).setValue(5.0)
        try define("/Group/C", "Xform", references: "/Asset")
        try define("/Group/C/Extra", "Mesh")
        try define("/Group/NotInstanceable", "Xform", references: "/Asset")
        // Instanceable without composition arcs: not an instance.
        try define("/Group/NoArcs", "Xform")
        try define("/Group/NoArcs/X", "Cube")
        for (path, instanceable) in [("/Asset/Inner", true), ("/Z", true), ("/Group/B", true), ("/Group/A", true), ("/Group/C", true),
                                     ("/Group/NotInstanceable", false), ("/Group/NoArcs", true)] as [(USDLayer.Path, Bool)] {
            stage.rootLayer.prim(at: path)?.isInstanceable = instanceable
        }
        return stage
    }

    static let instances: [USDLayer.Path] = [
        "/Asset/Inner", "/Z", "/Group/A", "/Group/B", "/Group/C", "/Group/NotInstanceable", "/Group/NoArcs", "/Blue/Inner",
        "/Group/NotInstanceable/Inner", "/Group/A/Inner", "/Group/B/Inner",
    ]
    static let proxies: [USDLayer.Path] = [
        "/Group/A/Body", "/Group/A/Inner/Geo", "/Group/C/Extra", "/Group/A/Bogus", "/Z/Ball", "/Group/B/Blue", "/Group/B/Inner/Geo",
    ]
    /// Paths in each prototype, from its root.
    static let prototypePaths = ["", "/Body", "/Inner", "/Inner/Geo", "/Ball", "/Blue", "/Geo", "/Bogus"]

    static func run() -> Observations {
        var observations = Observations()
        guard let stage = try? build() else { return observations }
        // Each prototype's name here: its first instance's.
        var names: [String: String] = [:]
        for path in instances {
            let prototype = stage.prim(at: path).prototype
            if prototype.isValid, names[prototype.path.description] == nil { names[prototype.path.description] = "<prototype of \(path)>" }
        }
        func named(_ path: USDLayer.Path) -> String {
            let text = path.description
            for (prototype, name) in names where text == prototype || text.hasPrefix(prototype + "/") { return name + text.dropFirst(prototype.count) }
            return text
        }
        func record(_ prim: USDPrim, _ observations: inout Observations) {
            observations.record("isValid", prim.isValid)
            guard prim.isValid else { return }
            observations.record("path", named(prim.path))
            observations.record("isPrototype", prim.isPrototype)
            let prototype = prim.prototype
            observations.record("prototype", prototype.isValid ? named(prototype.path) : "invalid")
            observations.record("prototype.isNumbered", prototype.isValid && prototype.path.description.hasPrefix("/__Prototype_"))
            observations.record("children", prim.children.map { named($0.path) })
            observations.record("allChildren", prim.children(where: .all).map { named($0.path) })
            observations.record("instanceChildren", prim.children(where: .isInstance).map { named($0.path) })
            observations.record("isMesh", prim.isSchema("Mesh"))
            let weight = prim.attribute(named: "weight")
            observations.record("weight", weight.isValid ? (weight.value() as Double?).map { "\($0)" } ?? "nil" : "invalid")
        }
        for path in instances + proxies {
            observations.group(path.description) { record(stage.prim(at: path), &$0) }
        }
        for (prototype, name) in names.sorted(by: { $0.value < $1.value }) {
            for suffix in prototypePaths {
                observations.group(name + suffix) { record(stage.prim(at: USDLayer.Path(stringLiteral: prototype + suffix)), &$0) }
            }
        }
        observations.record("prototypes", names.count)
        observations.record("pseudoRoot.children", stage.pseudoRoot.children.map(\.path.description))
        observations.record("descendants", stage.descendants.map(\.path.description))
        observations.record("descendants.all", stage.descendants(where: .all).map(\.path.description))
        observations.record("descendants.instances", stage.descendants(where: .isInstance).map(\.path.description))
        // An edit that leaves the instances as they are leaves their prototypes' paths too.
        let before = instances.map { stage.prim(at: $0).prototype.path }
        stage.definePrim(at: "/Unrelated", type: "Scope")
        observations.record("afterEdit.prototypesKept", instances.map { stage.prim(at: $0).prototype.path } == before)
        // Neither authors in a prototype or below an instance.
        observations.group("author") { observations in
            let body = stage.prim(at: "/Group/A/Body")
            observations.record("overrideProxy", stage.overridePrim(at: "/Group/A/Body").isValid)
            observations.record("defineProxy", stage.definePrim(at: "/Group/A/Body", type: "Mesh").isValid)
            observations.record("defineUnderInstance", stage.definePrim(at: "/Group/A/New", type: "Scope").isValid)
            observations.record("defineInPrototype", stage.definePrim(at: USDLayer.Path(stringLiteral: stage.prim(at: "/Group/A").prototype.path.description + "/New"),
                                                                      type: "Scope").isValid)
            observations.record("setOnProxy", body.attribute(named: "weight").setValue(8.0))
            observations.record("makeOnProxy", body.makeAttribute(named: "fresh", as: .type(named: "double")).isValid)
            observations.record("weight", (body.attribute(named: "weight").value() as Double?).map { "\($0)" } ?? "nil")
            observations.record("instance.makeAttribute", stage.prim(at: "/Group/A").makeAttribute(named: "own", as: .type(named: "double")).isValid)
        }
        return observations
    }
}

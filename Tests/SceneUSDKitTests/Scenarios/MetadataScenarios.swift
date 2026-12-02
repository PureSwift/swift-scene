import Foundation
#if canImport(SceneUSDKit)
import SceneUSDKit
#else
import USDKit
#endif

/// Stage objects and their metadata: `USDStage.Object` for prims and properties, and the metadata every stage object
/// reads and authors through `MetadataCollection` — composed and authored metadata, typed reads and writes, key paths
/// into dictionaries, and the named accessors (`customData`, `assetInfo`, `documentation`, `displayName`, `isHidden`).
enum MetadataScenarios {
    /// The stage, built through the API: an asset with metadata, a prim that references it and authors its own, a
    /// mesh, and a prim with an attribute and a relationship. (Apple's USDKit on macOS 27.0.1 loads no schema
    /// definitions, so schema-defined properties are left to `MetadataTests`, against OpenUSD.)
    static func build() throws -> USDStage {
        let stage = try USDStage(displayName: "Metadata")
        // Apple's USDKit on macOS 27.0.1 fails a process's first `makeAttribute`.
        _ = stage.definePrim(at: "/Scratch", type: "").makeAttribute(named: "first", as: .type(named: "double"))
        var asset = stage.definePrim(at: "/Asset", type: "Xform")
        asset.customData = ["x": USDValue(Int32(1)), "y": USDValue(Int32(2))]
        asset.setCustomDataByKey("nested:a", value: USDValue("weak"))
        asset.documentation = "Asset docs."
        var ref = stage.definePrim(at: "/Ref", type: "Xform")
        try ref.references.add(to: "/Asset")
        ref.customData = ["y": USDValue(Int32(3))]
        ref.setCustomDataByKey("nested:b", value: USDValue("strong"))
        _ = stage.definePrim(at: "/Mesh", type: "Mesh")
        let world = stage.definePrim(at: "/World", type: "Xform")
        _ = world.makeAttribute(named: "weight", as: .type(named: "double")).setValue(2.0)
        _ = world.makeRelationship(named: "rel")
        return stage
    }

    static let keys: [USDToken] = [
        "documentation", "displayName", "hidden", "kind", "active", "typeName", "specifier", "customData", "assetInfo",
        "variability", "custom", "instanceable", "bogus",
    ]

    static func run() -> Observations {
        var observations = Observations()
        guard let stage = try? build() else { return observations }

        // Objects.
        func object(_ object: USDStage.Object, _ o: inout Observations) {
            o.record("isValid", object.isValid)
            o.record("name", object.name.string)
            o.record("path", object.path)
            o.record("primPath", object.primPath)
            o.record("prim", object.prim.path)
            o.record("asPrim", USDPrim(object)?.path.description ?? "nil")
            o.record("asProperty", USDPrim.Property(object)?.path.description ?? "nil")
            o.record("asAttribute", USDPrim.Attribute(object)?.path.description ?? "nil")
            o.record("asRelationship", USDPrim.Relationship(object)?.path.description ?? "nil")
        }
        for path: USDLayer.Path in ["/World", "/World.weight", "/World.rel", "/World.bogus", "/Bogus", "/"] {
            observations.group("object(\(path))") { object(stage.object(at: path), &$0) }
        }
        let world = stage.prim(at: "/World")
        observations.group("prim.object(weight)") { object(world.object(at: "weight"), &$0) }
        observations.group("Object(prim)") { object(USDStage.Object(world), &$0) }
        observations.group("Object(attribute)") { object(USDStage.Object(world.attribute(named: "weight")), &$0) }
        observations.group("Object(relationship)") { object(USDStage.Object(world.relationship(named: "rel")), &$0) }
        observations.group("Object(property)") { object(USDStage.Object(world.property(named: "rel")), &$0) }
        observations.group("Object()") { object(USDStage.Object(), &$0) }
        observations.record("Object.equal", stage.object(at: "/World") == USDStage.Object(world))
        observations.record("Object.unequal", stage.object(at: "/World") == stage.object(at: "/World.weight"))

        // Metadata as each object reads it. (Apple's USDKit on macOS 27.0.1 throws a C++ exception, ending the process,
        // reading an invalid prim's metadata, so none is read here.)
        func read<C: USDStage.Object.MetadataCollection>(_ collection: C, _ o: inout Observations) {
            o.record("all", collection.allMetadata.sorted { $0.key.string < $1.key.string }.map { "\($0.key.string)=\($0.value)" })
            o.record("authored", collection.allAuthoredMetadata.keys.map(\.string).sorted())
            for key in keys {
                o.record("has.\(key.string)", "\(collection.hasMetadata(key))/\(collection.hasAuthoredMetadata(key))")
            }
            o.record("documentation", collection.documentation)
            o.record("hasAuthoredDocumentation", collection.hasAuthoredDocumentation)
            o.record("displayName", collection.displayName)
            o.record("isHidden", collection.isHidden)
            o.record("customData", collection.customData.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" })
            o.record("hasCustomData", "\(collection.hasCustomData)/\(collection.hasAuthoredCustomData)")
            o.record("assetInfo", collection.assetInfo.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" })
            o.record("hasAssetInfo", "\(collection.hasAssetInfo)/\(collection.hasAuthoredAssetInfo)")
            o.record("string(documentation)", collection.metadata("documentation") as String?)
            o.record("token(documentation)", (collection.metadata("documentation") as USDToken?)?.string)
            o.record("token(typeName)", (collection.metadata("typeName") as USDToken?)?.string)
            o.record("string(typeName)", collection.metadata("typeName") as String?)
            o.record("bool(active)", collection.metadata("active") as Bool?)
            o.record("int32(customData:y)", collection.metadata("customData", keyPath: "y") as Int32?)
            o.record("int64(customData:y)", collection.metadata("customData", keyPath: "y") as Int64?)
            o.record("double(customData:y)", collection.metadata("customData", keyPath: "y") as Double?)
            o.record("string(customData:nested:a)", collection.metadata("customData", keyPath: "nested:a") as String?)
            o.record("has(customData:nested:b)", "\(collection.hasMetadata("customData", keyPath: "nested:b"))/\(collection.hasAuthoredMetadata("customData", keyPath: "nested:b"))")
            o.record("has(customData:x)", "\(collection.hasMetadata("customData", keyPath: "x"))/\(collection.hasAuthoredMetadata("customData", keyPath: "x"))")
            o.record("customDataByKey(nested:a)", collection.customDataByKey("nested:a"))
            o.record("hasCustomDataByKey(nested)", "\(collection.hasCustomDataByKey("nested"))/\(collection.hasAuthoredCustomDataByKey("nested"))")
        }
        observations.group("read") { o in
            o.group("/Asset") { read(stage.prim(at: "/Asset"), &$0) }
            o.group("/Ref") { read(stage.prim(at: "/Ref"), &$0) }
            o.group("/Mesh") { read(stage.prim(at: "/Mesh"), &$0) }
            o.group("/World") { read(world, &$0) }
            o.group("/World.weight") { read(world.attribute(named: "weight"), &$0) }
            o.group("/World.rel") { read(world.relationship(named: "rel"), &$0) }
            o.group("/World.rel.property") { read(world.property(named: "rel"), &$0) }
            o.group("pseudoRoot") { read(stage.pseudoRoot, &$0) }
            o.group("object(/Ref)") { read(stage.object(at: "/Ref"), &$0) }
        }

        // Writing metadata.
        func attempt(_ o: inout Observations, _ name: String, _ body: () throws -> Void) {
            do { try body(); o.record(name, "ok") } catch { o.record(name, "threw") }
        }
        func write<C: USDStage.Object.MetadataCollection>(_ collection: C, _ o: inout Observations) {
            var collection = collection
            attempt(&o, "set.documentation", { try collection.setMetadata("documentation", value: "Set docs.") })
            attempt(&o, "set.documentation.token", { try collection.setMetadata("displayName", value: USDToken("Token name")) })
            attempt(&o, "set.documentation.int", { try collection.setMetadata("documentation", value: Int32(4)) })
            o.record("documentation.int", "\(collection.metadata("documentation") as Int32?, default: "nil")/\(collection.metadata("documentation") as String?, default: "nil")")
            attempt(&o, "set.hidden", { try collection.setMetadata("hidden", value: true) })
            attempt(&o, "set.kind", { try collection.setMetadata("kind", value: USDToken("component")) })
            attempt(&o, "set.kind.string", { try collection.setMetadata("kind", value: "group") })
            attempt(&o, "set.bogus", { try collection.setMetadata("bogus", value: "x") })
            attempt(&o, "set.typeName", { try collection.setMetadata("typeName", value: USDToken("Scope")) })
            attempt(&o, "set.customData:a:b", { try collection.setMetadata("customData", keyPath: "a:b", value: Int32(7)) })
            attempt(&o, "set.customData:v", { try collection.setMetadata("customData", keyPath: "v", value: USDValue.Vec3f(1, 2, 3)) })
            attempt(&o, "set.customData:d", { try collection.setMetadata("customData", keyPath: "d", value: 0.5) })
            attempt(&o, "set.documentation:x", { try collection.setMetadata("documentation", keyPath: "x", value: "y") })
            attempt(&o, "set.assetInfo:name", { try collection.setMetadata("assetInfo", keyPath: "name", value: "Asset") })
            o.record("afterSet", collection.allAuthoredMetadata.sorted { $0.key.string < $1.key.string }.map { "\($0.key.string)=\($0.value)" })
            o.record("customData:a:b", collection.metadata("customData", keyPath: "a:b") as Int32?)
            attempt(&o, "clear.customData:a:b", { try collection.clearMetadata("customData", keyPath: "a:b") })
            o.record("customData.afterClearKey", collection.customData.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" })
            attempt(&o, "clear.hidden", { try collection.clearMetadata("hidden") })
            attempt(&o, "clear.bogus", { try collection.clearMetadata("bogus") })
            attempt(&o, "clear.notAuthored", { try collection.clearMetadata("instanceable") })
            o.record("afterClear", collection.allAuthoredMetadata.keys.map(\.string).sorted())
            // The named accessors.
            collection.documentation = "Named docs."
            collection.displayName = "Named"
            collection.isHidden = true
            collection.setCustomDataByKey("p:q", value: USDValue("deep"))
            collection.setAssetInfoByKey("version", value: USDValue("1.0"))
            o.record("named", collection.allAuthoredMetadata.sorted { $0.key.string < $1.key.string }.map { "\($0.key.string)=\($0.value)" })
            o.record("hasAuthoredNamed", [collection.hasAuthoredDocumentation, collection.hasAuthoredDisplayName, collection.hasAuthoredHidden,
                                         collection.hasAuthoredCustomDataByKey("p:q"), collection.hasAuthoredAssetInfoByKey("version")])
            collection.clearCustomDataByKey("p:q")
            collection.clearAssetInfoByKey("version")
            collection.clearDocumentation()
            collection.clearDisplayName()
            collection.clearHidden()
            o.record("clearedNamed", collection.allAuthoredMetadata.sorted { $0.key.string < $1.key.string }.map { "\($0.key.string)=\($0.value)" })
            collection.customData = ["k": USDValue(Int32(1))]
            collection.assetInfo = ["identifier": USDValue("id")]
            o.record("setDictionaries", collection.allAuthoredMetadata.sorted { $0.key.string < $1.key.string }.map { "\($0.key.string)=\($0.value)" })
            collection.clearCustomData()
            collection.clearAssetInfo()
            o.record("clearedDictionaries", collection.allAuthoredMetadata.keys.map(\.string).sorted())
        }
        observations.group("write") { o in
            o.group("/World") { write(stage.prim(at: "/World"), &$0) }
            o.group("/World.weight") { write(stage.prim(at: "/World").attribute(named: "weight"), &$0) }
            o.group("/World.rel") { write(stage.prim(at: "/World").relationship(named: "rel"), &$0) }
            o.group("object(/Ref)") { write(stage.object(at: "/Ref"), &$0) }
            o.group("pseudoRoot") { write(stage.pseudoRoot, &$0) }
        }
        return observations
    }
}

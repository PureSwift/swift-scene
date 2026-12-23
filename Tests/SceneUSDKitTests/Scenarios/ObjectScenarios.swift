import Foundation
#if canImport(SceneUSDKit)
import SceneUSDKit
#else
import USDKit
#endif

/// The handles themselves: how prims, properties, stages, time codes, predicates, references and payloads describe
/// themselves and compare, empty handles, converting between property kinds, the stage's timing and default prim, and
/// editing a layer's specs through their children, properties, relocates, substitutions and default values.
enum ObjectScenarios {
    /// Descriptions name anonymous layers by address, which differs from run to run, and qualify types by module.
    static func text(_ value: Any) -> String {
        String(describing: value).replacingOccurrences(of: #"anon:0x[0-9a-f]+:"#, with: "anon:", options: .regularExpression)
            .replacingOccurrences(of: "SceneUSDKit.", with: "USDKit.")
    }

    static func run() -> Observations {
        var observations = Observations()
        guard let stage = try? USDStage(displayName: "Objects") else { return observations }
        // Apple's USDKit on macOS 27.0.1 fails a process's first `makeAttribute`.
        _ = stage.definePrim(at: "/Scratch", type: "").makeAttribute(named: "first", as: .type(named: "double"))
        let world = stage.definePrim(at: "/World", type: "Xform")
        let size = world.makeAttribute(named: "inputs:size", as: .type(named: "double"))
        let deep = world.makeAttribute(named: "a:b:c", as: .type(named: "int"))
        let binding = world.makeRelationship(named: "material:binding")
        let off = stage.definePrim(at: "/Off", type: "")
        stage.rootLayer.prim(at: "/Off")?.isActive = false
        _ = stage.definePrim(at: "/Proto", type: "Xform")
        _ = stage.definePrim(at: "/Proto/Child", type: "Mesh")
        let instance = stage.definePrim(at: "/Inst", type: "Xform")
        try? instance.references.add(to: "/Proto")
        stage.rootLayer.prim(at: "/Inst")?.isInstanceable = true

        observations.group("describe") { o in
            o.record("prim", text(world))
            o.record("pseudoRoot", text(stage.pseudoRoot))
            o.record("missingPrim", text(stage.prim(at: "/Nope")))
            o.record("inactive", text(off))
            o.record("instance", text(instance))
            o.record("proxy", text(stage.prim(at: "/Inst/Child")))
            o.record("prototype", text(instance.prototype))
            o.record("prototypeChild", text(instance.prototype.children.first.map(text) ?? "nil"))
            o.record("attribute", text(size))
            o.record("relationship", text(binding))
            o.record("attributeProperty", text(USDPrim.Property(size)))
            o.record("relationshipProperty", text(USDPrim.Property(binding)))
            o.record("missingAttribute", text(world.attribute(named: "nope")))
            o.record("attributeOnMissingPrim", text(stage.prim(at: "/Nope").attribute(named: "x")))
            o.record("emptyPrim", text(USDPrim()))
            o.record("emptyProperty", text(USDPrim.Property()))
            o.record("emptyAttribute", text(USDPrim.Attribute()))
            o.record("emptyRelationship", text(USDPrim.Relationship()))
        }
        observations.group("predicate") { o in
            let predicates: [(String, USDPrim.Predicate)] = [
                ("all", .all), ("none", .none), ("hasDefSpecifier", .hasDefSpecifier), ("isAbstract", .isAbstract),
                ("isActive", .isActive), ("isComponent", .isComponent), ("isDefined", .isDefined), ("isGroup", .isGroup),
                ("isInstance", .isInstance), ("isLoaded", .isLoaded), ("isModel", .isModel), ("notActive", !.isActive),
                ("notModel", !.isModel), ("both", [.isActive, .isDefined]),
            ]
            for (name, predicate) in predicates { o.record(name, predicate.description) }
        }
        observations.group("timeCode") { o in
            let codes: [(String, USDStage.TimeCode)] = [
                ("default", .default), ("earliest", .earliest), ("one", USDStage.TimeCode(1)), ("half", USDStage.TimeCode(1.5)),
                ("negative", USDStage.TimeCode(-2.25)), ("preTime", USDStage.TimeCode(preTime: 2)),
            ]
            for (name, code) in codes { o.record(name, code.description) }
            o.record("safeStep", USDStage.TimeCode.safeStep())
            o.record("safeStepSmall", USDStage.TimeCode.safeStep(maxValue: 100, maxCompression: 2))
        }
        observations.group("equality") { o in
            let other = try? USDStage(displayName: "Other")
            o.record("samePrim", world == stage.prim(at: "/World"))
            o.record("samePrimHash", world.hashValue == stage.prim(at: "/World").hashValue)
            o.record("otherPrim", world == stage.prim(at: "/Nope"))
            o.record("sameStage", stage == stage.prim(at: "/World").stage)
            o.record("otherStage", other.map { stage == $0 } ?? true)
            o.record("otherStagesRoot", other.map { stage.pseudoRoot == $0.pseudoRoot } ?? true)
            o.record("sameAttribute", size == world.attribute(named: "inputs:size"))
            o.record("sameProperty", USDPrim.Property(size) == world.property(named: "inputs:size"))
            o.record("sameRelationship", binding == world.relationship(named: "material:binding"))
            o.record("emptyPrims", USDPrim() == USDPrim())
            o.record("emptyAttributes", USDPrim.Attribute() == USDPrim.Attribute())
            o.record("set", Set([world, stage.prim(at: "/World"), off]).count)
        }
        observations.group("empty") { o in
            o.record("prim.isValid", USDPrim().isValid)
            o.record("prim.path", USDPrim().path)
            o.record("attribute.isValid", USDPrim.Attribute().isValid)
            o.record("attribute.path", USDPrim.Attribute().path)
            o.record("property.isValid", USDPrim.Property().isValid)
            o.record("relationship.isValid", USDPrim.Relationship().isValid)
        }
        observations.group("properties") { o in
            for property in [USDPrim.Property(size), USDPrim.Property(deep), USDPrim.Property(binding), world.property(named: "plain")] {
                o.record(property.name.string + ".baseName", property.baseName.string)
                o.record(property.name.string + ".namespace", property.namespace.string)
            }
            o.record("hasProperty.size", world.hasProperty(named: "inputs:size"))
            o.record("hasProperty.nope", world.hasProperty(named: "nope"))
            o.record("relationshipAt.absolute", world.relationship(at: "/World.material:binding").isValid)
            o.record("relationshipAt.relative", world.relationship(at: ".material:binding").isValid)
            o.record("relationshipAt.attribute", world.relationship(at: "/World.inputs:size").isValid)
            o.record("attributeFromRelationship", USDPrim.Attribute(USDPrim.Property(binding)) == nil)
            o.record("attributeFromAttribute", USDPrim.Attribute(USDPrim.Property(size))?.path ?? "nil")
            o.record("relationshipFromRelationship", USDPrim.Relationship(USDPrim.Property(binding))?.path ?? "nil")
            o.record("relationshipFromAttribute", USDPrim.Relationship(USDPrim.Property(size)) == nil)
        }
        observations.group("arcs") { o in
            var reference = USDPrim.Reference(assetPath: "a.usda", primPath: "/A", customData: ["k": USDValue(Int32(1))])
            o.record("reference", reference)
            o.record("reference.isInternal", reference.isInternal)
            o.record("internal.isInternal", USDPrim.Reference(primPath: "/X").isInternal)
            o.record("plain", USDPrim.Reference(assetPath: "a.usda"))
            o.record("equalWithoutCustomData", USDPrim.Reference(assetPath: "a.usda") == USDPrim.Reference(assetPath: "a.usda"))
            o.record("equalWithCustomData", reference == USDPrim.Reference(assetPath: "a.usda", primPath: "/A"))
            reference.assetPath = "b.usda"
            reference.primPath = nil
            reference.layerOffset = USDLayer.TimeOffset(offset: 2, scale: 3)
            reference.customData["z"] = USDValue("s")
            reference.setCustomData("k", to: USDValue(Int32(5)))
            o.record("edited", reference)
            var payload = USDPrim.Payload(assetPath: "p.usda")
            payload.assetPath = "q.usda"
            payload.primPath = "/Q"
            payload.layerOffset = USDLayer.TimeOffset(offset: 1, scale: 2)
            o.record("payload", payload)
        }
        observations.group("export") { o in
            o.record("textureQualities", USDStage.ExportOptions.TextureQuality.standard == .standard)
            o.record("differentQualities", USDStage.ExportOptions.TextureQuality.low == .medium)
            o.record("lowIsDefault", USDStage.ExportOptions.preferSmallTextureFiles(quality: .low) == .preferSmallTextureFiles)
            o.record("standardIsDefault", USDStage.ExportOptions.preferSmallTextureFiles(quality: .standard) == .preferSmallTextureFiles)
            o.record("meshes", ([.preferSmallMeshFiles] as USDStage.ExportOptions) == .preferSmallMeshFiles)
            o.record("both", ([.preferSmallMeshFiles, .preferSmallTextureFiles] as USDStage.ExportOptions) == .preferSmallMeshFiles)
            o.record("set", Set<USDStage.ExportOptions>([.preferSmallMeshFiles, .preferSmallMeshFiles, []]).count)
        }
        observations.group("timing") { o in
            o.record("timeCodesPerSecond", stage.timeCodesPerSecond)
            o.record("timeCodeRange", stage.timeCodeRange)
            stage.timeCodesPerSecond = 30
            stage.timeCodeRange = USDStage.TimeCode(1)...USDStage.TimeCode(10)
            o.record("edited.timeCodesPerSecond", stage.timeCodesPerSecond)
            o.record("edited.timeCodeRange", stage.timeCodeRange)
            o.record("edited.authored", stage.rootLayer.field(at: "/", name: "endTimeCode") ?? "nil")
            o.record("defaultPrim", stage.defaultPrim?.path.description ?? "nil")
            stage.defaultPrim = world
            o.record("edited.defaultPrim", stage.defaultPrim?.path.description ?? "nil")
            o.record("edited.defaultPrimField", stage.rootLayer.field(at: "/", name: "defaultPrim") ?? "nil")
            stage.defaultPrim = nil
            o.record("cleared.defaultPrim", stage.defaultPrim?.path.description ?? "nil")
        }
        #if !((os(macOS) || targetEnvironment(macCatalyst)) && arch(x86_64))
        observations.group("halves") { o in
            // Half-precision metadata, kept in custom data.
            let half: Float16 = 1.5
            o.record("half.set", (try? world.setMetadata("customData", keyPath: "h", value: half)) != nil)
            o.record("half", world.metadata("customData", keyPath: "h").map { (value: Float16) in "\(value)" } ?? "nil")
            o.record("vec2h.set", (try? world.setMetadata("customData", keyPath: "v2", value: USDValue.Vec2h(1, 2))) != nil)
            o.record("vec2h", world.metadata("customData", keyPath: "v2").map { (value: USDValue.Vec2h) in "\(value.simd)" } ?? "nil")
            o.record("vec3h.set", (try? world.setMetadata("customData", keyPath: "v3", value: USDValue.Vec3h(1, 2, 3))) != nil)
            o.record("vec3h", world.metadata("customData", keyPath: "v3").map { (value: USDValue.Vec3h) in "\(value.simd)" } ?? "nil")
            o.record("vec4h.set", (try? world.setMetadata("customData", keyPath: "v4", value: USDValue.Vec4h(1, 2, 3, 4))) != nil)
            o.record("vec4h", world.metadata("customData", keyPath: "v4").map { (value: USDValue.Vec4h) in "\(value.simd)" } ?? "nil")
            let quat = USDValue.Quath(real: 1, imaginary: USDValue.Vec3h(0, 0, 0))
            o.record("quath.set", (try? world.setMetadata("customData", keyPath: "q", value: quat)) != nil)
            o.record("quath", world.metadata("customData", keyPath: "q").map { (value: USDValue.Quath) in "\(value.real)" } ?? "nil")
        }
        #endif
        observations.group("specs", specs)
        observations.group("relocated", relocated)
        observations.group("package", package)
        return observations
    }

    /// The prims a stage composes: relocates on a prim are kept in its spec but don't move what it references.
    static func relocated(_ o: inout Observations) {
        guard let stage = try? USDStage(displayName: "Relocated") else { return }
        _ = stage.definePrim(at: "/Model", type: "Xform")
        _ = stage.definePrim(at: "/Model/Child", type: "Mesh")
        _ = stage.definePrim(at: "/Model/Child/Leaf", type: "")
        let root = stage.definePrim(at: "/Root", type: "Xform")
        try? root.references.add(to: "/Model")
        func names() -> [String] {
            var names: [String] = []
            func walk(_ prim: USDPrim) { for child in prim.children { names.append(child.path.description); walk(child) } }
            walk(stage.pseudoRoot)
            return names
        }
        o.record("before", names())
        stage.rootLayer.prim(at: "/Root")?.relocates = ["/Root/Child": "/Root/Moved"]
        o.record("after", names())
        o.record("moved", stage.prim(at: "/Root/Moved").isValid)
        if let reopened = try? USDStage.open(rootLayer: stage.rootLayer) {
            o.record("reopened.moved", reopened.prim(at: "/Root/Moved").isValid)
            o.record("reopened.child", reopened.prim(at: "/Root/Child").isValid)
        }
    }

    /// What a package holds of a stage's session layer: nothing, as OpenUSD's packager leaves it out.
    static func package(_ o: inout Observations) {
        guard let root = try? USDLayer(displayName: "PackageRoot"), let session = try? USDLayer(displayName: "PackageSession"),
              USDPrim.Spec(parentLayer: root, name: "Root", specifier: .def) != nil,
              USDPrim.Spec(parentLayer: session, name: "SessionOnly", specifier: .def) != nil,
              let stage = try? USDStage.open(rootLayer: root, sessionLayer: session) else { return }
        o.record("composed", stage.prim(at: "/SessionOnly").isValid)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("ObjectScenarios-\(UUID().uuidString).usdz")
        defer { try? FileManager.default.removeItem(at: url) }
        do {
            try stage.exportPackage(to: url)
            let packaged = try USDStage.open(url)
            o.record("root", packaged.prim(at: "/Root").isValid)
            o.record("sessionOnly", packaged.prim(at: "/SessionOnly").isValid)
        } catch {
            o.record("error", "\(error)")
        }
    }

    /// Editing a layer's specs through the lists and dictionaries they hold, read back after a round trip through
    /// USDA and Crate.
    static func specs(_ o: inout Observations) {
        guard let layer = try? USDLayer(displayName: "Specs"),
              let root = USDPrim.Spec(parentLayer: layer, name: "Root", specifier: .def),
              let other = USDPrim.Spec(parentLayer: layer, name: "Other", specifier: .def),
              let a = USDPrim.Spec(parentPrimSpec: root, name: "A", specifier: .def),
              USDPrim.Spec(parentPrimSpec: root, name: "B", specifier: .def) != nil,
              let c = USDPrim.Spec(parentPrimSpec: root, name: "C", specifier: .def),
              let d = USDPrim.Spec(parentPrimSpec: other, name: "D", specifier: .def),
              USDPrim.Attribute.Spec(owner: root, name: "x", typeName: .type(named: "double")) != nil,
              let y = USDPrim.Attribute.Spec(owner: root, name: "y", typeName: .type(named: "int")),
              let z = USDPrim.Relationship.Spec(owner: other, name: "z"),
              let yProperty = USDPrim.Property.Spec(USDLayer.Spec(y)), let zProperty = USDPrim.Property.Spec(USDLayer.Spec(z))
        else { return }
        root.children = [c, a, d]
        o.record("children", root.children.map(\.name.string))
        o.record("otherChildren", other.children.map(\.name.string))
        o.record("removedChild", layer.prim(at: "/Root/B") == nil)
        root.properties = [yProperty, zProperty]
        o.record("properties", root.properties.map(\.name.string))
        o.record("otherProperties", other.properties.map(\.name.string))
        y.defaultValue = USDValue(Int32(3))
        o.record("defaultValue", y.defaultValue ?? "nil")
        y.defaultValue = nil
        o.record("clearedDefaultValue", y.defaultValue ?? "nil")
        y.defaultValue = USDValue(Int32(4))
        root.relocates = ["/Root/A": "/Root/Moved", "/Root/C/Deep": "/Other/Deep"]
        o.record("relocates", root.relocates.map { $0.sorted { $0.key.description < $1.key.description }.map { "\($0.key) -> \($0.value)" } } ?? [])
        root.prefixSubstitutions = ["p": USDValue("q")]
        root.suffixSubstitutions = ["s": USDValue("t")]
        o.record("prefixSubstitutions", text(root.prefixSubstitutions))
        o.record("suffixSubstitutions", text(root.suffixSubstitutions))
        let relocate: USDLayer.Relocate = (source: "/Root/A", target: "/Root/Moved")
        o.record("relocate", "\(relocate.source) -> \(relocate.target)")
        let variants: USDPrim.VariantsMap = ["look": ["red", "blue"]]
        o.record("variantsMap", variants.count)

        for format in ["usda", "usdc"] {
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("ObjectScenarios-\(UUID().uuidString).\(format)")
            defer { try? FileManager.default.removeItem(at: url) }
            o.group(format) { o in
                do {
                    try layer.export(to: url)
                    let reopened = try USDLayer.open(url.path)
                    let prim = reopened.prim(at: "/Root")
                    o.record("children", prim?.children.map(\.name.string) ?? [])
                    o.record("properties", prim?.properties.map(\.name.string) ?? [])
                    o.record("relocates", prim?.relocates.map { $0.sorted { $0.key.description < $1.key.description }.map { "\($0.key) -> \($0.value)" } } ?? [])
                    o.record("prefixSubstitutions", text(prim?.prefixSubstitutions ?? [:]))
                    o.record("default", reopened.attribute(at: "/Root.y")?.defaultValue ?? "nil")
                } catch {
                    o.record("error", "\(error)")
                }
            }
        }
        root.relocates = nil
        root.prefixSubstitutions = [:]
        o.record("clearedRelocates", root.relocates.map { "\($0)" } ?? "nil")
        o.record("clearedPrefixSubstitutions", text(root.prefixSubstitutions))
        o.record("clearedFields", root.fields.map(\.string).sorted())
    }
}

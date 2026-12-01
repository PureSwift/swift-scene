import Foundation
#if canImport(System)
import System
#endif
#if canImport(SceneUSDKit)
import SceneUSDKit
#else
import USDKit
#endif

/// `USDLayer`: creating, importing, traversing, reading specs and fields, authoring, time samples, exporting and
/// reopening.
enum LayerScenarios {
    static let source = """
    #usda 1.0
    (
        defaultPrim = "World"
        doc = "A layer."
        endTimeCode = 48
        metersPerUnit = 0.01
        startTimeCode = 1
        timeCodesPerSecond = 24
        upAxis = "Z"
    )

    def Xform "World" (
        kind = "assembly"
        customData = {
            string note = "hello"
            int count = 3
        }
        variants = {
            string look = "red"
        }
        prepend variantSets = "look"
    )
    {
        double3 xformOp:translate = (1, 2, 3)
        uniform token[] xformOpOrder = ["xformOp:translate"]

        def Mesh "Body" (
            prepend references = @lib.usda@</Model>
            inherits = </_class_Body>
            active = true
            instanceable = false
        )
        {
            point3f[] points = [(0, 0, 0), (1, 0, 0), (0, 1, 0)]
            int[] faceVertexCounts = [3]
            int[] faceVertexIndices = [0, 1, 2]
            color3f[] primvars:displayColor = [(1, 0, 0)] (
                interpolation = "constant"
            )
            custom float opacity = 0.5 (
                doc = "How opaque."
            )
            float opacity.timeSamples = {
                1: 0,
                24: 1,
            }
            rel material:binding = </World/Looks/Red>
            uniform bool doubleSided = 1
            asset texture = @textures/color.png@
            string label = "body"
            matrix4d xformOp:transform = ( (1, 0, 0, 0), (0, 1, 0, 0), (0, 0, 1, 0), (0, 0, 0, 1) )
        }

        def Scope "Looks"
        {
            def Material "Red"
            {
                token outputs:surface.connect = </World/Looks/Red/Surface.outputs:surface>
            }
        }

        variantSet "look" = {
            "red" {
                over "Body"
                {
                    color3f[] primvars:displayColor = [(1, 0, 0)]
                }
            }
            "blue" {
            }
        }
    }

    class "_class_Body"
    {
    }

    over "Extra"
    {
    }
    """

    static func run() -> Observations {
        var o = Observations()
        let scratch = FileManager.default.temporaryDirectory.appendingPathComponent("usdkit-scenario-\(getpid())")
        try? FileManager.default.removeItem(at: scratch)
        try? FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: scratch) }
        func clean(_ text: String) -> String { text.replacingOccurrences(of: scratch.path, with: "<scratch>") }

        o.group("anonymous") { o in
            guard let layer = try? USDLayer(displayName: "Scratch") else { o.record("created", false); return }
            o.record("created", true)
            o.record("isValid", layer.isValid)
            o.record("isAnonymous", layer.isAnonymous)
            o.record("isDirty", layer.isDirty)
            o.record("displayName", layer.displayName)
            o.record("identifierPrefix", layer.identifier.hasPrefix("anon:"))
            o.record("identifierSuffix", layer.identifier.hasSuffix(":Scratch"))
            o.record("resolvedPath", layer.resolvedPath)
            o.record("findsItself", USDLayer.find(identifier: layer.identifier) == layer)
            o.record("defaultPrim", layer.defaultPrim)
            o.record("startTimeCode", layer.startTimeCode?.value)
            o.record("timeCodesPerSecond", layer.timeCodesPerSecond)
            o.record("subLayerPaths", layer.subLayerPaths.map(\.authoredPath))
            o.record("rootSpecType", layer.specType(at: .absoluteRoot))
            o.record("rootFields", layer.fields(at: .absoluteRoot).map(\.string).sorted())
            o.record("allTimeSamples", layer.allTimeSamples.map(\.value).sorted())
        }

        guard let layer = try? USDLayer(displayName: "Imported") else { return o }
        o.group("import") { o in
            do {
                try layer.importContents(from: source)
                o.record("succeeded", true)
            } catch {
                o.record("succeeded", false)
            }
            o.record("isDirty", layer.isDirty)
            o.record("defaultPrim", layer.defaultPrim)
            o.record("startTimeCode", layer.startTimeCode?.value)
            o.record("endTimeCode", layer.endTimeCode?.value)
            o.record("timeCodesPerSecond", layer.timeCodesPerSecond)
            o.record("allTimeSamples", layer.allTimeSamples.map(\.value).sorted())
            var paths: [String] = []
            layer.traverse(at: .absoluteRoot) { paths.append($0.description) }
            o.record("traversal", paths)
            for path in paths {
                let at = USDLayer.Path(path)
                o.group(path) { o in
                    o.record("specType", layer.specType(at: at))
                    let fields = layer.fields(at: at).map(\.string).sorted()
                    o.record("fields", fields)
                    for field in fields {
                        let value = layer.field(at: at, name: USDToken(field))
                        o.record("field.\(field).typeName", value?.typeName)
                        o.record("field.\(field).arrayCount", value?.arrayCount)
                        o.record("field.\(field).text", text(value))
                    }
                    o.record("timeSamples", layer.timeSamples(at: at).map(\.value).sorted())
                }
            }
            o.record("bogusSpecType", layer.specType(at: "/Nowhere"))
            o.record("bogusFields", layer.fields(at: "/Nowhere").map(\.string))
            o.record("bogusField", layer.field(at: "/World", name: "bogus") == nil)
            o.record("sample1", text(layer.timeSample(at: "/World/Body.opacity", time: 1.0)))
            o.record("sample12", text(layer.timeSample(at: "/World/Body.opacity", time: 12.0)))
        }

        o.group("specs") { o in
            guard let world = layer.prim(at: "/World") else { o.record("world", nil); return }
            o.record("world.name", world.name)
            o.record("world.typeName", world.typeName)
            o.record("world.specifier", world.specifier)
            o.record("world.kind", world.kind)
            o.record("world.children", world.children.map(\.name.string))
            o.record("world.childrenOrder", world.childrenOrder?.map(\.string))
            o.record("world.properties", world.properties.map(\.name.string))
            o.record("world.attributes", world.attributes.map(\.name.string))
            o.record("world.customDataKeys", world.customData.keys.sorted())
            o.record("world.variantSetNames", world.variantSetNames.map(\.string))
            o.record("world.variantNames", world.variantNames(in: "look").map(\.string).sorted())
            o.record("world.variantSelection", world.variantSelection(for: "look"))
            o.record("world.parent", world.parent?.name)
            o.record("world.pseudoRootPath", world.pseudoRoot?.path.description)
            o.record("world.path", world.path.description)
            o.record("world.specType", world.specType)
            o.record("world.isInert", world.isInert())
            o.record("world.infoKeys", world.infoKeys.map(\.string).sorted())
            guard let body = layer.prim(at: "/World/Body") else { return }
            o.record("body.references", body.references?.map { "\($0.assetPath ?? "nil")|\($0.primPath?.description ?? "nil")" })
            o.record("body.inherits", body.inherits?.map(\.description))
            o.record("body.isActive", body.isActive)
            o.record("body.isInstanceable", body.isInstanceable)
            o.record("body.relationships", body.relationships.map(\.name.string))
            if let opacity = layer.attribute(at: "/World/Body.opacity") {
                o.record("opacity.typeName", opacity.typeName)
                o.record("opacity.variability", opacity.variability)
                o.record("opacity.isCustom", opacity.isCustom)
                o.record("opacity.documentation", opacity.documentation)
                o.record("opacity.default", text(opacity.defaultValue))
                o.record("opacity.owner", opacity.owner?.path.description)
            }
            if let order = layer.attribute(at: "/World.xformOpOrder") {
                o.record("xformOpOrder.variability", order.variability)
                o.record("xformOpOrder.isCustom", order.isCustom)
            }
            if let binding = layer.relationship(at: "/World/Body.material:binding") {
                o.record("binding.targets", binding.targetPaths?.map(\.description))
            }
            if let surface = layer.attribute(at: "/World/Looks/Red.outputs:surface") {
                o.record("surface.connections", surface.connectionPaths?.map(\.description))
            }
        }

        o.group("authoring") { o in
            guard let scratchLayer = try? USDLayer(displayName: "Authored") else { return }
            let root = USDPrim.Spec(parentLayer: scratchLayer, name: "Root", specifier: .def, typeName: "Xform")
            o.record("root.created", root != nil)
            guard let root else { return }
            let child = USDPrim.Spec(parentPrimSpec: root, name: "Child", specifier: .over)
            o.record("child.path", child?.path.description)
            o.record("invalidName", USDPrim.Spec(parentPrimSpec: root, name: "1bad", specifier: .def) == nil)
            o.record("duplicate", USDPrim.Spec(parentPrimSpec: root, name: "Child", specifier: .def) == nil)
            let size = USDPrim.Attribute.Spec(owner: root, name: "size", typeName: .type(named: "double"))
            o.record("size.created", size != nil)
            o.record("size.setDefault", size?.setField("default", to: 2.5))
            o.record("size.default", text(size?.defaultValue))
            o.record("size.isCustom", size?.isCustom)
            o.record("size.variability", size?.variability)
            let target = USDPrim.Relationship.Spec(owner: root, name: "target")
            o.record("target.created", target != nil)
            o.record("target.isCustom", target?.isCustom)
            scratchLayer.setTimeSample(at: "/Root.size", time: 2.0, value: 3.5)
            scratchLayer.setTimeSample(at: "/Root.size", time: 1.0, value: 1.5)
            o.record("samples", scratchLayer.timeSamples(at: "/Root.size").map(\.value).sorted())
            scratchLayer.eraseTimeSample(at: "/Root.size", time: 2.0)
            o.record("samplesAfterErase", scratchLayer.timeSamples(at: "/Root.size").map(\.value).sorted())
            scratchLayer.defaultPrim = "Root"
            scratchLayer.startTimeCode = 1.0
            scratchLayer.subLayerPaths = ["base.usda"]
            scratchLayer.setField(at: "/Root", name: "kind", value: USDToken("component"))
            o.record("kindField", text(scratchLayer.field(at: "/Root", name: "kind")))
            o.record("rootFields", scratchLayer.fields(at: .absoluteRoot).map(\.string).sorted())
            o.record("primFields", scratchLayer.fields(at: "/Root").map(\.string).sorted())
            o.record("isDirty", scratchLayer.isDirty)
            _ = USDPrim.Spec(parentPrimSpec: root, name: "Plain", specifier: .def)
            _ = USDPrim.Spec(parentLayer: scratchLayer, name: "Abstract", specifier: .class, typeName: "Mesh")
            target?.setField("targetPaths", to: USDLayer.ListOperation<USDLayer.Path>(prependedItems: ["/Root/Child"]))
            root.setField("apiSchemas", to: USDLayer.ListOperation<USDToken>(prependedItems: ["MaterialBindingAPI"]))
            root.setField("references", to: USDLayer.ListOperation<USDPrim.Reference>(
                explicitItems: [USDPrim.Reference(assetPath: "lib.usda", primPath: "/Model")]))
            root.setField("inheritPaths", to: USDLayer.ListOperation<USDLayer.Path>(appendedItems: ["/Abstract"]))
            root.setField("active", to: false)
            root.setField("documentation", to: "Docs.")
            for path in ["/", "/Root", "/Root.size", "/Root.target", "/Root/Child", "/Root/Plain", "/Abstract"] {
                let at = USDLayer.Path(path)
                o.group("field" + path) { o in
                    o.record("specType", scratchLayer.specType(at: at))
                    let fields = scratchLayer.fields(at: at).map(\.string).sorted()
                    o.record("names", fields)
                    for field in fields {
                        let value = scratchLayer.field(at: at, name: USDToken(field))
                        o.record(field + ".typeName", value?.typeName)
                        o.record(field + ".arrayCount", value?.arrayCount)
                        o.record(field + ".text", text(value))
                    }
                }
            }
            o.record("root.children", root.children.map(\.name.string))
            o.record("root.properties", root.properties.map(\.name.string))
            o.record("root.attributes", root.attributes.map(\.name.string))
            o.record("root.relationships", root.relationships.map(\.name.string))
            o.record("root.references", root.references?.map { "\($0.assetPath ?? "nil")|\($0.primPath?.description ?? "nil")" })
            o.record("root.inherits", root.inherits?.map(\.description))
            o.record("root.isActive", root.isActive)
            o.record("root.documentation", root.documentation)
            o.record("root.infoKeys", root.infoKeys.map(\.string).sorted())
            o.record("root.metadataInfoKeys", root.metadataInfoKeys.map(\.string).sorted())
            o.record("target.targetPaths", target?.targetPaths?.map(\.description))
            o.record("root.typeName", root.typeName)
            o.record("plain.typeName", scratchLayer.prim(at: "/Root/Plain")?.typeName)
            o.record("abstract.specifier", scratchLayer.prim(at: "/Abstract")?.specifier)
            var order: [String] = []
            scratchLayer.traverse(at: .absoluteRoot) { order.append($0.description) }
            o.record("traversal", order)
            root.removeChild(child!)
            o.record("childrenAfterRemove", root.children.map(\.name.string))
            o.record("childSpecAfterRemove", scratchLayer.specType(at: "/Root/Child"))
            do {
                try root.rename(to: "Renamed")
                o.record("renamed", scratchLayer.prim(at: "/Renamed")?.name)
                o.record("renamedAttribute", scratchLayer.attribute(at: "/Renamed.size") != nil)
            } catch {
                o.record("renameFailed", true)
            }
            let file = scratch.appendingPathComponent("authored.usda")
            do {
                try scratchLayer.export(to: file)
                o.record("exported", true)
                let reopened = try USDLayer.open(file.path)
                o.record("reopened.identifier", clean(reopened.identifier))
                o.record("reopened.isAnonymous", reopened.isAnonymous)
                o.record("reopened.resolvedPath", reopened.resolvedPath.map { clean($0.description) })
                o.record("reopened.defaultPrim", reopened.defaultPrim)
                o.record("reopened.subLayerPaths", reopened.subLayerPaths.map(\.authoredPath))
                var paths: [String] = []
                reopened.traverse(at: .absoluteRoot) { paths.append($0.description) }
                o.record("reopened.traversal", paths)
                o.record("reopened.size", text(reopened.field(at: "/Renamed.size", name: "default")))
                o.record("reopened.samples", reopened.timeSamples(at: "/Renamed.size").map(\.value).sorted())
                o.record("reopened.kind", text(reopened.field(at: "/Renamed", name: "kind")))
                o.record("reopened.findsIt", USDLayer.find(identifier: reopened.identifier) == reopened)
            } catch {
                o.record("exportFailed", "\(error)")
            }
        }

        o.group("files") { o in
            let path = scratch.appendingPathComponent("created.usda").path
            do {
                let created = try USDLayer.open(path, options: .createNew)
                o.record("created.isAnonymous", created.isAnonymous)
                o.record("created.isDirty", created.isDirty)
                o.record("created.fileExists", FileManager.default.fileExists(atPath: path))
                _ = USDPrim.Spec(parentLayer: created, name: "A", specifier: .def)
                o.record("created.dirtyAfterEdit", created.isDirty)
                try created.save()
                o.record("created.dirtyAfterSave", created.isDirty)
                o.record("created.savedExists", FileManager.default.fileExists(atPath: path))
                let again = try USDLayer.open(path)
                o.record("openAgainIsSame", again == created)
                _ = USDPrim.Spec(parentLayer: created, name: "B", specifier: .def)
                try created.reload()
                var paths: [String] = []
                created.traverse(at: .absoluteRoot) { paths.append($0.description) }
                o.record("afterReload", paths)
            } catch {
                o.record("error", "\(error)")
            }
            do {
                _ = try USDLayer.open(scratch.appendingPathComponent("missing.usda").path)
                o.record("missingOpens", true)
            } catch {
                o.record("missingOpens", false)
            }
            do {
                let bad = scratch.appendingPathComponent("bad.usda")
                try "#usda 1.0\ndef \"A\" {".write(to: bad, atomically: true, encoding: .utf8)
                _ = try USDLayer.open(bad.path)
                o.record("malformedOpens", true)
            } catch {
                o.record("malformedOpens", false)
            }
        }

        o.group("listOperation") { o in
            var op = USDLayer.ListOperation<USDToken>(prependedItems: ["a"], appendedItems: ["b"], deletedItems: ["c"])
            o.record("isExplicit", op.isExplicit)
            o.record("hasKeys", op.hasKeys)
            o.record("applied", op.appliedItems.map(\.string))
            o.record("prepended", op.items(for: .prepended).map(\.string))
            o.record("hasA", op.has(item: "a"))
            o.record("hasC", op.has(item: "c"))
            try? op.setItems(["d", "e"], for: .appended)
            o.record("afterSet", op.appliedItems.map(\.string))
            op.compose(stronger: USDLayer.ListOperation(prependedItems: ["z"]), for: .prepended)
            o.record("afterCompose", op.items(for: .prepended).map(\.string))
            let explicit = USDLayer.ListOperation<USDToken>(explicitItems: ["x", "y"])
            o.record("explicit.isExplicit", explicit.isExplicit)
            o.record("explicit.applied", explicit.appliedItems.map(\.string))
            o.record("explicit.prepended", explicit.items(for: .prepended).map(\.string))
            var cleared = explicit
            cleared.clear()
            o.record("cleared.isExplicit", cleared.isExplicit)
            o.record("cleared.hasKeys", cleared.hasKeys)
            cleared.clearAndMakeExplicit()
            o.record("explicitCleared.isExplicit", cleared.isExplicit)
            do {
                var mixed = USDLayer.ListOperation<USDToken>(explicitItems: ["x"])
                try mixed.setItems(["q"], for: .prepended)
                o.record("setPrependedOnExplicit", mixed.isExplicit)
            } catch {
                o.record("setPrependedOnExplicitThrows", true)
            }
            o.record("typeName", USDValue(op).typeName)
        }
        return o
    }

    /// A value as text: its type, and its contents where the type is one this reads.
    static func text(_ value: USDValue?) -> String {
        guard let value else { return "nil" }
        func read<T: USDValueProtocol>(_ type: T.Type) -> String? { value.value(as: T.self).map { "\($0)" } }
        let readers: [() -> String?] = [
            { read(Bool.self) }, { read(Int32.self) }, { read(Int64.self) }, { read(Float.self) }, { read(Double.self) },
            { read(String.self) }, { read(USDToken.self) }, { read(USDLayer.Path.self) }, { read(USDValue.Vec3d.self) },
            { read(USDValue.Vec3f.self) }, { read(USDValue.Matrix4d.self) }, { read(USDPrim.Specifier.self) },
            { read(USDPrim.Property.Variability.self) }, { read(USDLayer.AssetPath.self) },
            { value.value(as: USDLayer.ListOperation<USDToken>.self).map { "tokens \($0.appliedItems.map(\.string))" } },
            { value.value(as: USDLayer.ListOperation<USDLayer.Path>.self).map { "paths \($0.appliedItems.map(\.description))" } },
        ]
        let contents = readers.lazy.compactMap { $0() }.first ?? "?"
        return value.typeName + " " + contents
    }
}

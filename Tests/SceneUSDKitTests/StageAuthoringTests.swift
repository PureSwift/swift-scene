import Foundation
@testable import SceneUSDKit
import Testing

/// Authoring on stages, against how OpenUSD 26.11 authors (`generate-authoring-reference.py` writes
/// `authoring-reference.json`): each scenario in `authoring/scenarios.json` performs its operations on a stage whose
/// root layer has `stage/weak.usda` as a sublayer, and the results and the root layer's specs must be OpenUSD's.
@Suite struct StageAuthoringTests {
    struct Operation: Decodable {
        var op: String
        var path: String
        var type: String?
        var name: String?
        var custom: Bool?
        var variability: String?
        var value: Value?
        var time: Double?
        var targets: [String]?
        var key: String?
        var asset: String?
        var prim: String?
        var offset: [Double]?
        var position: String?
        var items: [Item]?
        var target: String?
        var set: String?
        var variant: String?
        var ops: [Operation]?
        var schema: String?
        var instance: String?
        var number: Double?
        var kind: String?
        var specifier: String?

        struct Item: Decodable {
            var asset: String?
            var prim: String?
            var offset: [Double]?
        }

        /// A literal's text, or a flag.
        enum Value: Decodable {
            case text(String)
            case flag(Bool)
            init(from decoder: any Decoder) throws {
                let container = try decoder.singleValueContainer()
                if let flag = try? container.decode(Bool.self) { self = .flag(flag) } else { self = .text(try container.decode(String.self)) }
            }
            var text: String { if case .text(let text) = self { text } else { "" } }
            var flag: Bool { if case .flag(let flag) = self { flag } else { false } }
        }
    }
    struct Scenario: Decodable {
        var name: String
        var ops: [Operation]
    }
    struct Expected: Decodable {
        var results: [Outcome]
        var specs: [SdfReadingTests.Spec]
        var notices: [[Notice]]
    }

    struct Notice: Decodable, Equatable {
        var resynced: [String]
        var changed: [String]
    }

    /// Notices merged as one: the resynced paths not under another resynced path, and the changed paths not at or
    /// under a resynced one, each sorted; nil when there's nothing.
    static func merged(_ notices: [Notice]) -> Notice? {
        func covers(_ ancestor: String, _ path: String) -> Bool {
            ancestor == "/" ? path != "/" : path.hasPrefix(ancestor + "/") || path.hasPrefix(ancestor + ".")
        }
        let resynced = Set(notices.flatMap(\.resynced))
        let minimal = resynced.filter { path in !resynced.contains { covers($0, path) } }
        let changed = Set(notices.flatMap(\.changed)).filter { path in !minimal.contains { $0 == path || covers($0, path) } }
        guard !minimal.isEmpty || !changed.isEmpty else { return nil }
        return Notice(resynced: minimal.sorted(), changed: changed.sorted())
    }

    /// An operation's result: whether it succeeded, or for one that reads, JSON text of what it read.
    enum Outcome: Decodable, Equatable, CustomStringConvertible {
        case flag(Bool)
        case text(String)
        init(from decoder: any Decoder) throws {
            let container = try decoder.singleValueContainer()
            if let flag = try? container.decode(Bool.self) { self = .flag(flag) } else { self = .text(try container.decode(String.self)) }
        }
        var description: String { switch self { case .flag(let flag): "\(flag)"; case .text(let text): text } }
    }

    /// JSON text as Python's `json.dumps(..., sort_keys=True)` writes it.
    static func json(_ value: Any) -> String {
        switch value {
        case let flag as Bool: return flag ? "true" : "false"
        case let text as String: return "\"" + text + "\""
        case let list as [Any]: return "[" + list.map(json).joined(separator: ", ") + "]"
        case let dictionary as [String: Any]:
            return "{" + dictionary.keys.sorted().map { json($0) + ": " + json(dictionary[$0]!) }.joined(separator: ", ") + "}"
        default: return "null"
        }
    }

    static func position(_ name: String?) -> USDPrim.ListPosition {
        switch name {
        case "frontOfPrependList": .frontOfPrependList
        case "frontOfAppendList": .frontOfAppendList
        case "backOfAppendList": .backOfAppendList
        default: .backOfPrependList
        }
    }

    static func offset(_ pair: [Double]?) -> USDLayer.TimeOffset {
        pair.map { USDLayer.TimeOffset(offset: $0[0], scale: $0[1]) } ?? USDLayer.TimeOffset()
    }

    static func reference(_ item: Operation.Item) -> USDPrim.Reference {
        USDPrim.Reference(assetPath: item.asset, primPath: item.prim.map { USDLayer.Path(unchecked: $0) }, layerOffset: offset(item.offset))
    }

    static func payload(_ item: Operation.Item) -> USDPrim.Payload {
        USDPrim.Payload(assetPath: item.asset, primPath: item.prim.map { USDLayer.Path(unchecked: $0) }, layerOffset: offset(item.offset))
    }

    static let fixtures = SdfReadingTests.root.appendingPathComponent("Tests/SceneUSDKitTests/Fixtures")

    static let scenarios = Result { () throws -> [Scenario] in
        try JSONDecoder().decode([Scenario].self, from: Data(contentsOf: fixtures.appendingPathComponent("authoring/scenarios.json")))
    }

    static let reference = Result { () throws -> [String: Expected] in
        try JSONDecoder().decode([String: Expected].self, from: Data(contentsOf: fixtures.appendingPathComponent("authoring-reference.json")))
    }

    /// The sublayer every scenario's root layer has, by identifier.
    static let weak = fixtures.appendingPathComponent("stage/weak.usda").standardizedFileURL.path

    static let names = ((try? scenarios.get())?.map(\.name)) ?? []

    /// A value of a USD type from its USDA literal.
    static func literal(_ type: String, _ text: String) throws -> USDValue {
        let layer = try USDLayer(displayName: "Literal")
        try layer.importContents(from: "#usda 1.0\ndef \"X\"\n{\n    \(type) v = \(text)\n}\n")
        return try #require(layer.field(at: "/X.v", name: "default"))
    }

    static func perform(_ operation: Operation, on stage: USDStage) throws -> Outcome {
        if let text = try read(operation, on: stage) { return .text(text) }
        return .flag(try edit(operation, on: stage))
    }

    /// What a reading operation reads, as JSON text; nil for one that edits.
    static func read(_ operation: Operation, on stage: USDStage) throws -> String? {
        let prim = stage.prim(at: USDLayer.Path(unchecked: operation.path))
        switch operation.op {
        case "readArcs":
            return json(["inherits": prim.inherits.inheritedPaths.map(\.description), "inheritsAuthored": prim.hasAuthoredInherits,
                         "payloads": prim.hasAuthoredPayloads, "references": prim.hasAuthoredReferences,
                         "specializes": prim.hasAuthoredSpecializes] as [String: Any])
        case "readSchemas":
            return json(["applied": prim.appliedSchemas.map(\.string), "binding": prim.hasAPISchema("MaterialBindingAPI"),
                         "collection": prim.hasAPISchema("CollectionAPI", instanceName: "parts"), "isXform": prim.isSchema("Xform")] as [String: Any])
        case "readTransform":
            let matrix = prim.transform(at: .default).map { m in (0..<16).map { m._storage[$0] } } ?? []
            let rounded = matrix.map { "\(($0 * 1e6).rounded() / 1e6 + 0.0)" }
            return "{\"ops\": " + json(prim.transformOperations.map(\.name.string)) + ", \"transform\": [" + rounded.joined(separator: ", ") + "]}"
        case "readStage":
            return "{\"metersPerUnit\": \(stage.metersPerUnit), \"muted\": \(stage.isLayerMuted(weak)), \"prims\": "
                + json(stage.allDescendants.map(\.path.description)) + ", \"upAxis\": " + json(stage.upAxis.string) + "}"
        case "readVariants":
            let set = USDPrim.VariantSet(prim: prim, name: operation.set!)
            return json(["names": prim.variantSets.names, "selections": prim.variantSets.selections,
                         "variants": set.variantNames, "selection": prim.variantSets.selections[operation.set!] ?? "",
                         "valid": set.isValid] as [String: Any])
        default:
            return nil
        }
    }

    static func edit(_ operation: Operation, on stage: USDStage) throws -> Bool {
        let path = USDLayer.Path(unchecked: operation.path)
        let item = Operation.Item(asset: operation.asset, prim: operation.prim, offset: operation.offset)
        let prim = stage.prim(at: path)
        let set = operation.set.map { USDPrim.VariantSet(prim: prim, name: $0) }
        switch operation.op {
        case "addReference": try prim.references.add(reference(item), position: position(operation.position)); return true
        case "removeReference": try prim.references.remove(reference(item)); return true
        case "clearReferences": try prim.references.clear(); return true
        case "setReferences": try prim.references.set(operation.items!.map(reference)); return true
        case "addPayload": try prim.payloads.add(payload(item), position: position(operation.position)); return true
        case "removePayload": try prim.payloads.remove(payload(item)); return true
        case "clearPayloads": try prim.payloads.clear(); return true
        case "setPayloads": try prim.payloads.set(operation.items!.map(payload)); return true
        case "addInherit": try prim.inherits.add(USDLayer.Path(unchecked: operation.target!), position: position(operation.position)); return true
        case "removeInherit": try prim.inherits.remove(USDLayer.Path(unchecked: operation.target!)); return true
        case "clearInherits": try prim.inherits.clear(); return true
        case "setInherits": try prim.inherits.set(operation.targets!.map { USDLayer.Path(unchecked: $0) }); return true
        case "addSpecialize": try prim.specializes.add(USDLayer.Path(unchecked: operation.target!), position: position(operation.position)); return true
        case "removeSpecialize": try prim.specializes.remove(USDLayer.Path(unchecked: operation.target!)); return true
        case "clearSpecializes": try prim.specializes.clear(); return true
        case "setSpecializes": try prim.specializes.set(operation.targets!.map { USDLayer.Path(unchecked: $0) }); return true
        case "applyAPI":
            if let instance = operation.instance { try prim.applyAPISchema(USDToken(operation.schema!), instanceName: USDToken(instance)) }
            else { try prim.applyAPISchema(USDToken(operation.schema!)) }
            return true
        case "removeAPI":
            if let instance = operation.instance { try prim.removeAPISchema(USDToken(operation.schema!), instanceName: USDToken(instance)) }
            else { try prim.removeAPISchema(USDToken(operation.schema!)) }
            return true
        case "addTransformOp":
            let kind = try #require(USDTransformOperation.Kind.allCases.first { "\($0)" == operation.kind })
            prim.addTransformOperation(type: kind)
            return prim.transformOperations.contains { $0.kind == kind }
        case "clearTransformOps": prim.clearTransformOperations(); return true
        case "setUpAxis": stage.upAxis = USDToken(operation.value!.text); return true
        case "setMetersPerUnit": stage.metersPerUnit = operation.number!; return true
        case "muteWeak": stage.muteLayer(weak); return true
        case "unmuteWeak": stage.unmuteLayer(weak); return true
        case "addVariantSet": return try prim.variantSets.add(operation.set!).isValid
        case "addVariant": try set!.add(operation.variant!); return true
        case "setSelection": try set!.setSelection(operation.variant!); return true
        case "clearSelection": try set!.clearSelection(); return true
        case "blockSelection": try set!.blockSelection(); return true
        case "inVariant":
            let previous = stage.editTarget
            defer { stage.editTarget = previous }
            return try set!.withEditTarget { target in
                stage.editTarget = target
                return try operation.ops!.allSatisfy { try perform($0, on: stage) == .flag(true) }
            }
        default: break
        }
        switch operation.op {
        case "definePrim": return stage.definePrim(at: path, type: USDToken(operation.type ?? "")).isValid
        case "overridePrim": return stage.overridePrim(at: path).isValid
        case "removePrim": return stage.removePrim(at: path)
        case "makeAttribute":
            let variability: USDPrim.Property.Variability = operation.variability == "uniform" ? .uniform : .varying
            return stage.prim(at: path).makeAttribute(named: USDToken(operation.name!), as: .type(named: USDToken(operation.type!)),
                                                      custom: operation.custom!, variability: variability).isValid
        case "makeRelationship":
            return stage.prim(at: path).makeRelationship(named: USDToken(operation.name!), custom: operation.custom!).isValid
        case "setValue":
            let attribute = stage.attribute(at: path)
            guard attribute.isValid, attribute.typeName.name == operation.type else { return false }
            let value = try literal(operation.type!, operation.value!.text)
            return attribute.setStoredValue(try #require(value.stored), at: operation.time.map { USDStage.TimeCode($0) } ?? .default)
        case "clear": return stage.attribute(at: path).clear()
        case "setTargets":
            let relationship = stage.relationship(at: path)
            relationship.targets = operation.targets!.map { USDLayer.Path(unchecked: $0) }
            return relationship.isValid
        case "setConnections":
            let attribute = stage.attribute(at: path)
            attribute.connections = operation.targets!.map { USDLayer.Path(unchecked: $0) }
            return attribute.isValid
        case "setMetadata":
            stage.prim(at: path).setMetadata(USDToken(operation.key!), value: try literal(operation.type!, operation.value!.text))
            return true
        case "clearMetadata":
            try stage.prim(at: path).clearMetadata(USDToken(operation.key!))
            return true
        case "setDocumentation":
            stage.prim(at: path).documentation = operation.value!.text
            return true
        case "setHidden":
            stage.prim(at: path).isHidden = operation.value!.flag
            return true
        case "setCustomDataByKey":
            stage.prim(at: path).setCustomDataByKey(USDToken(operation.key!), value: try literal(operation.type!, operation.value!.text))
            return true
        default:
            return try editLayer(operation, of: stage)
        }
    }

    /// Edits made through the root layer rather than the stage.
    static func editLayer(_ operation: Operation, of stage: USDStage) throws -> Bool {
        let layer = stage.rootLayer
        let path = USDLayer.Path(unchecked: operation.path)
        switch operation.op {
        case "layerDefinePrim":
            let specifier: USDPrim.Specifier = switch operation.specifier { case "over": .over; case "class": .class; default: .def }
            let name = path.specName
            if path.owner == .absoluteRoot {
                return USDPrim.Spec(parentLayer: layer, name: name, specifier: specifier, typeName: operation.type ?? "") != nil
            }
            let parent = try #require(layer.prim(at: path.owner))
            return USDPrim.Spec(parentPrimSpec: parent, name: name, specifier: specifier, typeName: operation.type ?? "") != nil
        case "layerRemovePrim":
            let parent = path.owner == .absoluteRoot ? layer.prim(at: path)?.pseudoRoot : layer.prim(at: path.owner)
            guard let parent, let child = layer.prim(at: path) else { return false }
            parent.removeChild(child)
            return true
        case "layerCreateAttribute":
            return USDPrim.Attribute.Spec(layer: layer, attributePath: path, typeName: .type(named: USDToken(operation.type!))) != nil
        case "layerSetField":
            layer.setField(at: path, name: USDToken(operation.key!), value: try literal(operation.type!, operation.value!.text))
            return true
        case "layerClearField":
            return try #require(layer.spec(at: path)).clearField(USDToken(operation.key!))
        case "layerSetTimeSample":
            layer.setTimeSample(at: path, time: USDLayer.TimeCode(operation.time!), value: try literal(operation.type!, operation.value!.text))
            return true
        default:
            Issue.record("Unknown operation \(operation.op)")
            return false
        }
    }

    @Test(arguments: names)
    func authorsWhatOpenUSDAuthors(_ name: String) throws {
        let scenario = try #require(try Self.scenarios.get().first { $0.name == name })
        let expected = try #require(try Self.reference.get()[name])
        let root = try USDLayer(displayName: "root.usda")
        root.subLayerPaths = [USDLayer.AssetPath(Self.fixtures.appendingPathComponent("stage/weak.usda").path)]
        let stage = try USDStage.open(rootLayer: root)
        // Each operation's notices: one per authoring call, as many as an operation makes calls.
        nonisolated(unsafe) var received: [Notice] = []
        let token = stage.addObserver(for: USDStage.ObjectsDidChange.self) { notice in
            received.append(Notice(resynced: notice.resyncedPaths.map(\.description), changed: notice.changedPaths.map(\.description)))
        }
        var results: [Outcome] = []
        for (index, operation) in scenario.ops.enumerated() {
            received = []
            results.append(try Self.perform(operation, on: stage))
            if operation.op != "inVariant" { #expect(received.count <= 1, "\(name) #\(index) \(operation.op): \(received.count) notices") }
            let expectedNotice = Self.merged(expected.notices[index])
            #expect(Self.merged(received) == expectedNotice,
                    "\(name) #\(index) \(operation.op) \(operation.path): \(String(describing: Self.merged(received))) vs \(String(describing: expectedNotice))")
        }
        withExtendedLifetime(token) {}
        #expect(results == expected.results, "\(name): results \(results) vs \(expected.results)")
        var specs = SdfReadingTests.observed(root)
        if let index = specs.firstIndex(where: { $0.path == "/" }) {
            specs[index].fields["subLayers"] = nil
            specs[index].fields["subLayerOffsets"] = nil
        }
        #expect(specs.map(\.path) == expected.specs.map(\.path), "\(name): specs")
        for spec in expected.specs {
            guard let ours = specs.first(where: { $0.path == spec.path }) else { continue }
            #expect(ours.type == spec.type, "\(name) \(spec.path): type")
            #expect(ours.fields == spec.fields, "\(name) \(spec.path): \(ours.fields) vs \(spec.fields)")
        }
    }

    /// However many threads open a file at once, they get one layer: a stage tells its layers apart by which they are.
    @Test func threadsOpeningAFileAtOnceGetOneLayer() async throws {
        let file = Self.fixtures.appendingPathComponent("stage/weak.usda").path
        for round in 0..<50 {
            // Its own spelling of the path, which nothing else has open.
            let path = file.replacingOccurrences(of: "/weak.usda", with: "/" + String(repeating: "./", count: round + 1) + "weak.usda")
            let layers = try await withThrowingTaskGroup(of: SdfLayerData.self) { group in
                for _ in 0..<16 { group.addTask { try USDLayer.open(path).data } }
                return try await group.reduce(into: [SdfLayerData]()) { $0.append($1) }
            }
            #expect(Set(layers.map { ObjectIdentifier($0) }).count == 1)
        }
    }

    /// A stage is told of edits made through another stage that uses its layers, and of a layer's contents being
    /// replaced, as the prims that come and go, as OpenUSD tells it.
    @Test func stagesSharingALayerAreToldOfEachOthersEdits() throws {
        let layer = try USDLayer(displayName: "shared.usda")
        let editor = try USDStage.open(rootLayer: layer)
        let observed = try USDStage.open(rootLayer: layer)
        nonisolated(unsafe) var received: [Notice] = []
        let token = observed.addObserver(for: USDStage.ObjectsDidChange.self) { notice in
            received.append(Notice(resynced: notice.resyncedPaths.map(\.description), changed: notice.changedPaths.map(\.description)))
        }
        _ = editor.definePrim(at: "/A", type: "Xform")
        #expect(received == [Notice(resynced: ["/A"], changed: [])])
        received = []
        editor.prim(at: "/A").documentation = "d"
        #expect(received == [Notice(resynced: [], changed: ["/A"])])
        received = []
        try layer.importContents(from: "#usda 1.0\ndef \"B\" {}\n")
        #expect(received == [Notice(resynced: ["/A", "/B"], changed: [])])
        withExtendedLifetime(token) {}
    }
}

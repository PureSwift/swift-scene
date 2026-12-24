import SceneFormats
import SceneUSD

/// Reads a Crate (`.usdc`) layer into specs and fields: SceneUSD decodes each spec's fields, and the values are typed
/// as `SdfTextReader` types USDA's, by the attribute's type or OpenUSD's metadata schema.
enum SdfCrateReader {
    static func read(_ bytes: [UInt8], into data: SdfLayerData) throws {
        let tables = try USDCSpecTables(bytes)
        let reader = try USDCValueReader(bytes, paths: tables.paths)
        data.specs = [:]
        for spec in tables.specs {
            guard let type = specType(spec.kind) else { continue }
            var fields: [(name: String, representation: UInt64)] = []
            for index in tables.fieldTables.fieldSets[spec.fieldSetIndex...].prefix(while: { $0 != UInt32.max }) {
                let field = tables.fieldTables.fields[Int(index)]
                fields.append((field.name, field.valueRepresentation))
            }
            var stored = SdfLayerData.SpecData(type: type)
            let typeName = try fields.first { $0.name == "typeName" }.map { try text(reader.decode($0.representation)) }
            for (name, representation) in fields {
                stored.fields.append((name, try value(name, representation, reader, typeName: typeName, spec: type)))
            }
            // SceneUSD spells a prim in a variant `/V{set=sel}/Child`; Sdf spells it `/V{set=sel}Child`.
            data.specs[String(spec.path.split(separator: "}/", omittingEmptySubsequences: false).joined(separator: "}"))] = stored
        }
        if data.specs["/"] == nil { throw USDLayerError(errorDescription: "Crate layer has no pseudo-root") }
        completeSpecs(data)
    }

    /// What OpenUSD's Crate reader supplies that a file may leave out: required fields' fallbacks (`custom`,
    /// `variability`, `specifier`), and a spec for each target or connection its list adds.
    private static func completeSpecs(_ data: SdfLayerData) {
        for (key, spec) in data.specs {
            var spec = spec
            switch spec.type {
            case .attribute, .relationship:
                if spec.field("custom") == nil { spec.fields.append(("custom", USDValue(false))) }
                if spec.field("variability") == nil {
                    spec.fields.append(("variability", USDValue(spec.type == .relationship ? USDPrim.Property.Variability.uniform : .varying)))
                }
                let list = spec.type == .relationship ? "targetPaths" : "connectionPaths"
                let children = spec.type == .relationship ? "targetChildren" : "connectionChildren"
                if spec.field(children) == nil,
                   let operation = spec.field(list)?.value(as: USDLayer.ListOperation<USDLayer.Path>.self),
                   !operation.appliedItems.isEmpty {
                    let path = USDLayer.Path(unchecked: key)
                    for target in operation.appliedItems {
                        data.specs[path.appending(target: target).text] = SdfLayerData.SpecData(
                            type: spec.type == .relationship ? .relationshipTarget : .connection)
                    }
                    spec.fields.append((children, .children(operation.appliedItems.map { USDToken($0.text) }, children)))
                }
            case .prim, .variant:
                if spec.field("specifier") == nil { spec.fields.insert(("specifier", USDValue(USDPrim.Specifier.over)), at: 0) }
            default:
                break
            }
            data.specs[key] = spec
        }
    }

    private static func specType(_ kind: USDCSpecTables.Spec.Kind) -> USDLayer.SpecType? {
        switch kind {
        case .attribute: .attribute
        case .connection: .connection
        case .prim: .prim
        case .pseudoRoot: .pseudoRoot
        case .relationship: .relationship
        case .relationshipTarget: .relationshipTarget
        case .variant: .variant
        case .variantSet: .variantSet
        default: nil
        }
    }

    private static func value(_ name: String, _ representation: UInt64, _ reader: USDCValueReader, typeName: String?,
                              spec: USDLayer.SpecType) throws -> USDValue {
        func decoded() throws -> SdfTextReader.Raw { raw(try reader.decode(representation)) }
        func edit<T: USDLayer._ListOperationElement>(_ item: (SdfTextReader.Raw) throws -> T) throws -> USDValue {
            let applied = try SdfTextReader.items(try decoded()).map(item)
            guard let edit = try reader.listEdit(representation) else {
                return USDValue(USDLayer.ListOperation(explicitItems: applied))
            }
            func items(_ values: [SceneUSD.USDValue]) throws -> [T] { try values.map { try item(raw($0)) } }
            return USDValue(USDLayer.ListOperation(prependedItems: try items(edit.prepended),
                                                   appendedItems: try items(edit.added + edit.appended),
                                                   deletedItems: try items(edit.deleted)))
        }
        switch name {
        case "specifier":
            let word = try text(try reader.decode(representation))
            return USDValue(word == "def" ? USDPrim.Specifier.def : word == "class" ? .class : .over)
        case "variability":
            return USDValue(try text(try reader.decode(representation)) == "uniform" ? USDPrim.Property.Variability.uniform : .varying)
        case "typeName":
            return USDValue(USDToken(try text(try reader.decode(representation))))
        case "primChildren", "properties", "variantSetChildren", "variantChildren", "primOrder", "propertyOrder",
             "targetChildren", "connectionChildren":
            return .children(try SdfTextReader.items(try decoded()).map { USDToken(try SdfTextReader.text($0)) }, name)
        case "references": return try edit(SdfTextReader.reference)
        case "payload": return try edit { try SdfTextReader.payload($0) }
        case "inheritPaths", "specializes", "targetPaths", "connectionPaths": return try edit(SdfTextReader.path)
        case "apiSchemas": return try edit { USDToken(try SdfTextReader.text($0)) }
        case "variantSetNames", "clipSets": return try edit { try SdfTextReader.text($0) }
        case "variantSelection":
            guard case .dictionary(let entries) = try reader.decode(representation) else { return .variantSelection([:]) }
            var selections: [String: String] = [:]
            for (key, entry) in entries { selections[key] = try text(entry.value) }
            return .variantSelection(selections)
        case "relocates" where spec == .prim || spec == .variant:
            guard case .array(let pairs) = try reader.decode(representation) else { return .relocates([:]) }
            var map: USDLayer.RelocatesMap = [:]
            for pair in pairs {
                guard case .tuple(let parts) = pair, parts.count == 2, case .path(let source) = parts[0],
                      case .path(let target) = parts[1] else { throw USDLayerError(errorDescription: "Invalid Crate relocates") }
                map[USDLayer.Path(unchecked: source)] = USDLayer.Path(unchecked: target)
            }
            return .relocates(map)
        case "subLayers":
            return .strings(try SdfTextReader.items(try decoded()).map(SdfTextReader.text))
        case "subLayerOffsets":
            guard case .array(let items) = try reader.decode(representation) else { return .offsets([]) }
            return .offsets(items.map { item in
                guard case .tuple(let parts) = item, parts.count == 2, case .number(let a) = parts[0], case .number(let b) = parts[1] else {
                    return USDLayer.TimeOffset()
                }
                return USDLayer.TimeOffset(offset: Double(a) ?? 0, scale: Double(b) ?? 1)
            })
        case "default":
            return try SdfTextReader.typed(try decoded(), typeName ?? "token")
        case "timeSamples":
            var samples: [Double: USDValue] = [:]
            for sample in try reader.timeSamples(representation) {
                samples[sample.time] = try SdfTextReader.typed(raw(sample.value), typeName ?? "token")
            }
            return .timeSamples(samples)
        default:
            let raw = try decoded()
            let context: SdfTextReader.Context = spec == .pseudoRoot ? .layer : spec == .prim || spec == .variant ? .prim : .property
            return try SdfTextReader.typed(raw, SdfTextReader.metadataType(name, context) ?? SdfTextReader.inferredType(raw))
        }
    }

    private static func text(_ value: SceneUSD.USDValue) throws -> String {
        switch value {
        case .string(let text), .asset(let text), .path(let text): return text
        default: throw USDLayerError(errorDescription: "Expected text in a Crate field")
        }
    }

    /// SceneUSD's decoded value as a value to type.
    static func raw(_ value: SceneUSD.USDValue) -> SdfTextReader.Raw {
        switch value {
        case .number(let spelling): return .number(spelling)
        case .string(let text): return .string(text)
        case .asset(let text): return .asset(text)
        case .path(let text): return .path(text)
        case .boolean(let flag): return .word(flag ? "true" : "false")
        case .array(let items): return .list(items.map(raw))
        case .tuple(let items):
            // A reference: asset, prim path, and a layer offset.
            if items.count >= 2, case .asset = items[0], case .path = items[1] {
                let arc = SdfTextReader.Raw.tuple([raw(items[0]), raw(items[1])])
                if items.count == 4, case .number(let a) = items[2], case .number(let b) = items[3],
                   let offset = Double(a), let scale = Double(b), offset != 0 || scale != 1 {
                    return .offset(arc, offset, scale)
                }
                return arc
            }
            return .tuple(items.map(raw))
        case .dictionary(let entries):
            return .dictionary(entries.keys.sorted().map { (entries[$0]!.typeName, $0, raw(entries[$0]!.value)) })
        case .blocked: return .word("None")
        }
    }
}

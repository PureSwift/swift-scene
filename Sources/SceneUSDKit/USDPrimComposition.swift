// A prim's composition arcs and variant sets: read as the stage composes them, and edited in the edit target as
// OpenUSD's `UsdReferences`, `UsdPayloads`, `UsdInherits`, `UsdSpecializes` and `UsdVariantSets` edit them.

extension USDPrim {
    public var hasAuthoredReferences: Bool { hasAuthored("references") }
    public var hasAuthoredPayloads: Bool { hasAuthored("payload") }
    public var hasAuthoredInherits: Bool { hasAuthored("inheritPaths") }
    public var hasAuthoredSpecializes: Bool { hasAuthored("specializes") }

    /// Whether any of its specs authors a list-op field with something in it.
    private func hasAuthored(_ field: String) -> Bool {
        entry?.index.nodes.contains { node in
            guard let value = node.field(field) else { return false }
            if let paths = value.value(as: USDLayer.ListOperation<USDLayer.Path>.self) { return paths.hasKeys }
            if let references = value.value(as: USDLayer.ListOperation<Reference>.self) { return references.hasKeys }
            if let payloads = value.value(as: USDLayer.ListOperation<Payload>.self) { return payloads.hasKeys }
            return true
        } ?? false
    }

    // MARK: Editing list operations

    /// Edits a list-op field of the edit target's spec for the prim, creating it as an `over`; clears the field when
    /// `edit` gives nil.
    func editList<T: USDLayer._ListOperationElement>(_ field: String, _ type: T.Type,
                                                                 _ edit: (USDLayer.ListOperation<T>?) -> USDLayer.ListOperation<T>?) throws {
        try stage.data.changing { try _editList(field, type, edit) }
    }

    private func _editList<T: USDLayer._ListOperationElement>(_ field: String, _ type: T.Type,
                                                               _ edit: (USDLayer.ListOperation<T>?) -> USDLayer.ListOperation<T>?) throws {
        guard isValid, path.kind == .prim else { throw USDLayerError(errorDescription: "No prim at \(path)") }
        let specPath = USDLayer.Path(unchecked: stage.editTarget.specPath(path.text))
        let current = stage.data.targetLayer.field(specPath, field)?.value(as: USDLayer.ListOperation<T>.self)
        guard let edited = edit(current) else {
            stage.data.targetLayer.clearField(specPath, field)
            return
        }
        // An edit that leaves the list as it was writes nothing.
        guard current.map({ USDValue($0) != USDValue(edited) }) ?? true else { return }
        stage.data.setPrimField(path.text, field, USDValue(edited))
    }

    /// `item` added at `position`: within the explicit list when there is one, else moved to the front or back of the
    /// prepended or appended list (only that list changes).
    func add<T: USDLayer._ListOperationElement>(_ item: T, _ field: String, _ position: ListPosition) throws {
        try editList(field, T.self) { current in
            var operation = current ?? USDLayer.ListOperation<T>()
            let front = position == .frontOfPrependList || position == .frontOfAppendList
            func insert(_ list: inout [T]) {
                list.removeAll { $0 == item }
                if front { list.insert(item, at: 0) } else { list.append(item) }
            }
            if operation.explicit != nil {
                insert(&operation.explicit!)
            } else if position == .frontOfPrependList || position == .backOfPrependList {
                insert(&operation.prepended)
            } else {
                insert(&operation.appended)
            }
            return operation
        }
    }

    /// `item` removed: from the explicit list when there is one, else from the prepended and appended lists and
    /// added to the deleted list.
    func remove<T: USDLayer._ListOperationElement>(_ item: T, _ field: String) throws {
        try editList(field, T.self) { current in
            var operation = current ?? USDLayer.ListOperation<T>()
            if operation.explicit != nil {
                operation.explicit!.removeAll { $0 == item }
            } else {
                operation.prepended.removeAll { $0 == item }
                operation.appended.removeAll { $0 == item }
                if !operation.deleted.contains(item) { operation.deleted.append(item) }
            }
            return operation
        }
    }

    /// The edits removed: the field cleared.
    fileprivate func clearList<T: USDLayer._ListOperationElement>(_ field: String, _ type: T.Type) throws {
        try editList(field, T.self) { _ in nil }
    }

    /// The list set explicitly.
    fileprivate func setList<T: USDLayer._ListOperationElement>(_ items: [T], _ field: String) throws {
        try editList(field, T.self) { _ in USDLayer.ListOperation(explicitItems: items) }
    }

    // MARK: Arcs

    /// The prim's references, edited in the edit target.
    public struct ReferenceCollection: Sendable {
        public let prim: USDPrim
        public func add(_ reference: Reference, position: ListPosition = .backOfPrependList) throws {
            try prim.add(reference, "references", position)
        }
        public func add(to primPath: USDLayer.Path?, from assetPath: String, layerOffset: USDLayer.TimeOffset = .init(),
                        position: ListPosition = .backOfPrependList) throws {
            try add(Reference(assetPath: assetPath, primPath: primPath, layerOffset: layerOffset), position: position)
        }
        /// Adds an internal reference, to a prim in the same layer stack.
        public func add(to primPath: USDLayer.Path, layerOffset: USDLayer.TimeOffset = .init(), position: ListPosition = .backOfPrependList) throws {
            try add(Reference(primPath: primPath, layerOffset: layerOffset), position: position)
        }
        public func remove(_ reference: Reference) throws { try prim.remove(reference, "references") }
        public func clear() throws { try prim.clearList("references", Reference.self) }
        public func set(_ references: [Reference]) throws { try prim.setList(references, "references") }
    }

    /// The prim's payloads, edited in the edit target.
    public struct PayloadCollection: Sendable {
        public let prim: USDPrim
        public func add(_ payload: Payload, position: ListPosition = .backOfPrependList) throws { try prim.add(payload, "payload", position) }
        public func add(to primPath: USDLayer.Path?, from assetPath: String, layerOffset: USDLayer.TimeOffset = .init(),
                        position: ListPosition = .backOfPrependList) throws {
            try add(Payload(assetPath: assetPath, primPath: primPath, layerOffset: layerOffset), position: position)
        }
        public func add(to primPath: USDLayer.Path, layerOffset: USDLayer.TimeOffset = .init(), position: ListPosition = .backOfPrependList) throws {
            try add(Payload(primPath: primPath, layerOffset: layerOffset), position: position)
        }
        public func remove(_ payload: Payload) throws { try prim.remove(payload, "payload") }
        public func clear() throws { try prim.clearList("payload", Payload.self) }
        public func set(_ payloads: [Payload]) throws { try prim.setList(payloads, "payload") }
    }

    /// The classes the prim inherits, edited in the edit target.
    public struct InheritCollection: Sendable {
        public let prim: USDPrim
        public func add(_ primPath: USDLayer.Path, position: ListPosition = .backOfPrependList) throws { try prim.add(primPath, "inheritPaths", position) }
        public func remove(_ primPath: USDLayer.Path) throws { try prim.remove(primPath, "inheritPaths") }
        public func clear() throws { try prim.clearList("inheritPaths", USDLayer.Path.self) }
        public func set(_ primPaths: [USDLayer.Path]) throws { try prim.setList(primPaths, "inheritPaths") }
        /// The paths it inherits directly, composed across its specs.
        public var inheritedPaths: [USDLayer.Path] {
            (prim.entry.map { UsdComposer.composedPaths($0.index.nodes, "inheritPaths") } ?? []).map { USDLayer.Path(unchecked: $0) }
        }
    }

    /// The prims the prim specializes, edited in the edit target.
    public struct SpecializeCollection: Sendable {
        public let prim: USDPrim
        public func add(_ primPath: USDLayer.Path, position: ListPosition = .backOfPrependList) throws { try prim.add(primPath, "specializes", position) }
        public func remove(_ primPath: USDLayer.Path) throws { try prim.remove(primPath, "specializes") }
        public func clear() throws { try prim.clearList("specializes", USDLayer.Path.self) }
        public func set(_ primPaths: [USDLayer.Path]) throws { try prim.setList(primPaths, "specializes") }
    }

    // MARK: Variants

    public typealias VariantSelectionMap = [USDToken: USDToken]
    /// Variant names by variant set.
    public typealias VariantsMap = [USDToken: [USDToken]]

    /// The prim's variant sets.
    public struct VariantSetCollection: Sendable {
        public let prim: USDPrim

        /// The names of its variant sets, composed across its specs.
        public var names: [String] { prim.entry.map { UsdComposer.composedList($0.index.nodes, "variantSetNames", String.self) } ?? [] }

        /// The selection each set has, as the strongest spec authors it (empty for a blocked selection).
        public var selections: [String: String] { prim.entry.map { UsdComposer.selections(in: $0.index.sites) } ?? [:] }

        public subscript(name: String) -> VariantSet? {
            let set = VariantSet(prim: prim, name: name)
            return set.isValid ? set : nil
        }

        /// Adds a variant set: its spec, and its name at the back of the prepended `variantSets` list.
        @discardableResult
        public func add(_ name: String) throws -> VariantSet {
            try prim.stage.data.changing { try _add(name) }
        }

        private func _add(_ name: String) throws -> VariantSet {
            try prim.add(name, "variantSetNames", .backOfPrependList)
            _ = try VariantSet(prim: prim, name: name).setSpec()
            return VariantSet(prim: prim, name: name)
        }
    }

    /// A single variant set on a prim.
    public struct VariantSet: Sendable, Hashable {
        public let prim: USDPrim
        public let name: String

        public init(prim: USDPrim, name: String) {
            self.prim = prim
            self.name = name
        }

        public static func == (lhs: VariantSet, rhs: VariantSet) -> Bool { lhs.prim.path == rhs.prim.path && lhs.name == rhs.name }
        public func hash(into hasher: inout Hasher) {
            hasher.combine(prim.path)
            hasher.combine(name)
        }

        public var isValid: Bool { prim.isValid && prim.variantSets.names.contains(name) }

        /// The variants its specs define, in name order.
        public var variantNames: [String] {
            guard let entry = prim.entry else { return [] }
            var names = Set<String>()
            for node in entry.index.nodes {
                let set = USDLayer.Path(unchecked: node.path).appendingVariantSet(USDToken(name))
                for variant in node.layer.names(set, "variantChildren") { names.insert(variant.string) }
            }
            return names.sorted()
        }

        /// The composed selection, nil when there's none or it's blocked.
        public var selection: String? {
            guard let selected = prim.variantSets.selections[name], !selected.isEmpty else { return nil }
            return selected
        }

        /// The selection the edit target authors.
        public var authoredSelection: String? {
            let spec = USDLayer.Path(unchecked: prim.stage.editTarget.specPath(prim.path.text))
            return prim.stage.data.targetLayer.field(spec, "variantSelection")?.variantSelectionValue?[name]
        }

        /// Adds a variant: its spec, an `over`, in the edit target's variant set spec.
        public func add(_ variant: String) throws { try prim.stage.data.changing { try _add(variant) } }

        private func _add(_ variant: String) throws {
            let set = try setSpec()
            let layer = prim.stage.data.targetLayer
            let path = set.appendingVariant(USDToken(variant))
            if layer.specs[path.text] == nil {
                layer.createSpec(path, type: .variant, listedIn: "variantChildren", parent: set)
                layer.setField(path, "specifier", USDValue(USDPrim.Specifier.over))
            }
        }

        public func setSelection(_ variant: String) throws { try select(variant) }
        public func clearSelection() throws { try select(nil) }
        /// Selects no variant, hiding weaker selections.
        public func blockSelection() throws { try select("") }

        private func select(_ variant: String?) throws { try prim.stage.data.changing { try _select(variant) } }

        private func _select(_ variant: String?) throws {
            guard prim.isValid else { throw USDLayerError(errorDescription: "No prim at \(prim.path)") }
            let spec = USDLayer.Path(unchecked: prim.stage.editTarget.specPath(prim.path.text))
            var selections = prim.stage.data.targetLayer.field(spec, "variantSelection")?.variantSelectionValue ?? [:]
            selections[name] = variant
            prim.stage.data.setPrimField(prim.path.text, "variantSelection", .variantSelection(selections))
        }

        /// The edit target's variant set spec, created with the prim's spec where missing.
        fileprivate func setSpec() throws -> USDLayer.Path {
            guard prim.isValid, let primSpec = prim.stage.data.primSpec(prim.path.text, specifier: .over) else {
                throw USDLayerError(errorDescription: "No prim at \(prim.path)")
            }
            let parent = USDLayer.Path(unchecked: primSpec)
            let set = parent.appendingVariantSet(USDToken(name))
            let layer = prim.stage.data.targetLayer
            if layer.specs[set.text] == nil { layer.createSpec(set, type: .variantSet, listedIn: "variantSetChildren", parent: parent) }
            return set
        }

        /// Runs the body with an edit target that authors into the selected variant, in `layer` (the stage's edit
        /// target's layer by default); set the stage's `editTarget` to it to author there.
        public func withEditTarget<R>(layer: USDLayer? = nil, _ body: (USDStage.EditTarget) throws -> R) rethrows -> R {
            let stage = prim.stage
            let data = layer?.data ?? stage.data.targetLayer
            guard let selection else { return try body(USDStage.EditTarget(data: data)) }
            let spec = stage.editTarget.specPath(prim.path.text) + "{" + name + "=" + selection + "}"
            return try body(USDStage.EditTarget(data: data, variant: .init(prim: prim.path.text, spec: spec)))
        }
    }
}

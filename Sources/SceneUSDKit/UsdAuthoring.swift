// Authoring on a stage: edits go to the edit target's layer, as OpenUSD writes them. A prim's spec, and its
// ancestors', are created as needed: `over`s where the stage has the prim, `def`s where a definition is asked for.

extension USDStage.EditTarget {
    /// The edit target's spec path for a path on the stage: the same path, or for a variant's edit target, the path
    /// inside the variant (`/Prim{set=variant}Child`).
    func specPath(_ stagePath: String) -> String {
        guard let variant else { return stagePath }
        if stagePath == variant.prim { return variant.spec }
        for separator in ["/", "."] where stagePath.hasPrefix(variant.prim + separator) {
            let rest = stagePath.dropFirst(variant.prim.count + 1)
            return variant.spec + (separator == "/" ? "" : ".") + rest
        }
        return stagePath
    }
}

extension UsdStageData {
    /// The layer edits go to.
    var targetLayer: SdfLayerData { editTarget.data ?? rootLayer }

    /// The spec path of a prim in the edit target's layer, creating it and its ancestors' specs when missing: the prim's
    /// with `specifier`, and each missing ancestor's as `def` when `definesAncestors` and the stage doesn't define it,
    /// else `over`. Nil when a spec can't be created (a variant spec the target names is missing).
    func primSpec(_ stagePath: String, specifier: USDPrim.Specifier, definesAncestors: Bool = false) -> String? {
        guard !isInstancingProxy(stagePath) else { return nil }
        let layer = targetLayer
        let target = editTarget
        let path = USDLayer.Path(unchecked: stagePath)
        let specPath = target.specPath(stagePath)
        if layer.specs[specPath] != nil { return specPath }
        guard path.kind == .prim, let parent = path.parent else { return nil }
        let parentSpec: String
        if parent.kind == .absoluteRoot {
            parentSpec = "/"
        } else if target.variant?.prim == parent.text {
            // The variant spec itself, which the variant set must already have.
            guard layer.specs[target.variant!.spec] != nil else { return nil }
            parentSpec = target.variant!.spec
        } else {
            let defined = prim(parent.text)?.flags.isDefined ?? false
            guard let spec = primSpec(parent.text, specifier: definesAncestors && !defined ? .def : .over,
                                      definesAncestors: definesAncestors) else { return nil }
            parentSpec = spec
        }
        let spec = USDLayer.Path(unchecked: specPath)
        layer.createSpec(spec, type: .prim, listedIn: "primChildren", parent: USDLayer.Path(unchecked: parentSpec))
        layer.setField(spec, "specifier", USDValue(specifier))
        return specPath
    }

    /// The spec path of a property in the edit target's layer, creating it (and its prim's spec, as an `over`) with
    /// `fields` when missing.
    func propertySpec(_ stagePath: String, type: USDLayer.SpecType, fields: [(String, USDValue)]) -> String? {
        let path = USDLayer.Path(unchecked: stagePath)
        guard !isInstancingProxy(path.primPath.text) else { return nil }
        let specPath = editTarget.specPath(stagePath)
        let layer = targetLayer
        if let existing = layer.specs[specPath] { return existing.type == type ? specPath : nil }
        guard let primSpec = primSpec(path.primPath.text, specifier: .over) else { return nil }
        let spec = USDLayer.Path(unchecked: specPath)
        layer.createSpec(spec, type: type, listedIn: "properties", parent: USDLayer.Path(unchecked: primSpec))
        for (name, value) in fields { layer.setField(spec, name, value) }
        return specPath
    }

    /// Sets a field of the edit target's spec for a prim, creating the spec as an `over`.
    @discardableResult
    func setPrimField(_ stagePath: String, _ name: String, _ value: USDValue?) -> Bool {
        if value == nil {
            let specPath = editTarget.specPath(stagePath)
            return targetLayer.clearField(USDLayer.Path(unchecked: specPath), name)
        }
        guard let spec = primSpec(stagePath, specifier: .over) else { return false }
        targetLayer.setField(USDLayer.Path(unchecked: spec), name, value!)
        return true
    }
}

extension USDValue {
    /// A dictionary with `value` at a `:`-separated key path, making the dictionaries on the way; nil removes it.
    static func dictionary(_ dictionary: [String: USDValue], setting keyPath: String, to value: USDValue?) -> [String: USDValue] {
        var keys = keyPath.split(separator: ":").map(String.init)
        guard !keys.isEmpty else { return dictionary }
        let first = keys.removeFirst()
        var result = dictionary
        if keys.isEmpty {
            result[first] = value
        } else {
            let inner = Self.dictionary(dictionary[first]?.dictionaryValue ?? [:], setting: keys.joined(separator: ":"), to: value)
            result[first] = inner.isEmpty && value == nil ? nil : .dictionary(inner)
        }
        return result
    }
}

/// An attribute's values from value clips, as time samples in the stage's time, with the layer stack whose `clips`
/// metadata brings them in.
struct UsdClipSamples {
    let stackIdentifier: String
    let samples: [Double: USDValue]
}

extension UsdStageData {
    /// The samples value clips give an attribute: from the `clips` (one clip set) of its prim or the nearest ancestor
    /// that authors them, its prim found in each clip layer below the clips' `primPath`. Each active clip gives the
    /// samples whose clip times its `times` map into its active range, a sample at each `times` entry in that range,
    /// and, after the first, one where it becomes active; as in OpenUSD, values interpolate across a switch.
    func clipSamples(_ attribute: USDLayer.Path) -> UsdClipSamples? {
        let primPath = attribute.primPath
        var anchor: USDLayer.Path? = primPath
        while let current = anchor, current.kind == .prim {
            if let entry = prim(current.text), let node = entry.index.nodes.first(where: { $0.field("clips") != nil }),
               let sets = node.field("clips")?.dictionaryValue {
                return samples(sets, anchor: current, node: node, prim: primPath, attribute: attribute.name.string)
            }
            anchor = current.parent
        }
        return nil
    }

    private func samples(_ sets: [String: USDValue], anchor: USDLayer.Path, node: UsdNode, prim: USDLayer.Path,
                         attribute: String) -> UsdClipSamples? {
        guard let set = (sets["default"] ?? (sets.count == 1 ? sets.first!.value : nil))?.dictionaryValue,
              let assets = Self.elements(set["assetPaths"]), let clipPrim = set["primPath"]?.value(as: String.self),
              let active = Self.pairs(set["active"]), !assets.isEmpty, !active.isEmpty else { return nil }
        let times = Self.pairs(set["times"]) ?? []
        let layers = assets.map { asset -> SdfLayerData? in
            guard let path = asset.value(as: USDLayer.AssetPath.self)?.authoredPath else { return nil }
            return Self.open(path, anchoredAt: node.layer)
        }
        let clipPath = clipPrim + prim.text.dropFirst(anchor.text.count) + "." + attribute

        func clipTime(_ t: Double) -> Double {
            guard let first = times.first, let last = times.last else { return t }
            if t <= first.0 { return first.1 }
            if t >= last.0 { return last.1 }
            for (a, b) in zip(times, times.dropFirst()) where a.0 <= t && t <= b.0 {
                return b.0 == a.0 ? b.1 : a.1 + (t - a.0) * (b.1 - a.1) / (b.0 - a.0)
            }
            return last.1
        }
        func stageTimes(for c: Double, in range: Range<Double>) -> [Double] {
            guard !times.isEmpty else { return range.contains(c) ? [c] : [] }
            var result: [Double] = []
            for (a, b) in zip(times, times.dropFirst()) where b.0 > a.0 && b.1 != a.1 {
                let fraction = (c - a.1) / (b.1 - a.1)
                if fraction >= 0, fraction <= 1 {
                    let t = a.0 + fraction * (b.0 - a.0)
                    if range.contains(t) { result.append(t) }
                }
            }
            return result
        }

        var samples: [Double: USDValue] = [:]
        let ordered = active.sorted { $0.0 < $1.0 }
        for (k, entry) in ordered.enumerated() {
            let index = Int(entry.1)
            guard layers.indices.contains(index), let layer = layers[index], let spec = layer.specs[clipPath], spec.type == .attribute else { continue }
            let start = k == 0 ? -Double.greatestFiniteMagnitude : entry.0
            let end = k + 1 < ordered.count ? ordered[k + 1].0 : Double.greatestFiniteMagnitude
            let source = spec.field("timeSamples")?.timeSampleMap ?? [:]
            func value(at stage: Double) -> USDValue? {
                source.isEmpty ? spec.field("default") : UsdValueResolution.interpolated(source, at: clipTime(stage))
            }
            var found = Set<Double>()
            for time in source.keys { found.formUnion(stageTimes(for: time, in: start..<end)) }
            for mapping in times where (start..<end).contains(mapping.0) { found.insert(mapping.0) }
            if k > 0 { found.insert(start) }
            if found.isEmpty { found.insert(start > -Double.greatestFiniteMagnitude ? start : times.first?.0 ?? 0) }
            for time in found { if let v = value(at: time) { samples[time] = v } }
        }
        return samples.isEmpty ? nil : UsdClipSamples(stackIdentifier: node.stackIdentifier, samples: samples)
    }

    /// An array value's elements.
    private static func elements(_ value: USDValue?) -> [USDValue]? {
        guard let stored = value?.stored, stored.count != nil, let items = stored.value.base as? [USDValue._Stored] else { return nil }
        return items.map { USDValue(stored: $0) }
    }

    /// A `double2[]`'s pairs.
    private static func pairs(_ value: USDValue?) -> [(Double, Double)]? {
        elements(value)?.compactMap { $0.value(as: USDValue.Vec2d.self).map { ($0.x, $0.y) } }
    }
}

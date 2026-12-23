#if (os(macOS) || targetEnvironment(macCatalyst)) && arch(x86_64)
import SceneCore
#endif
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

// A composed prim's properties: their names, the specs that hold opinions of them, and the values those resolve to,
// as `UsdAttribute::Get` and `UsdRelationship::GetTargets` resolve them.

extension UsdPrimEntry {
    /// The names of the properties its specs author, in dictionary order, as `UsdPrim::GetAuthoredPropertyNames`.
    var authoredPropertyNames: [String] {
        var names = Set<String>()
        for node in index.nodes {
            for name in node.layer.names(USDLayer.Path(unchecked: node.path), "properties") { names.insert(name.string) }
        }
        return names.sorted(by: UsdDictionaryOrder.less)
    }

    /// The names of the properties its specs author or its schemas define, in dictionary order, as
    /// `UsdPrim::GetPropertyNames`.
    var propertyNames: [String] {
        Set(authoredPropertyNames).union(definition.properties.keys).sorted(by: UsdDictionaryOrder.less)
    }

    /// What its type and applied API schemas define.
    var definition: UsdPrimDefinition {
        let typeName = index.field("typeName")?.value(as: USDToken.self)?.string ?? ""
        let apiSchemas = UsdComposer.composedList(index.nodes, "apiSchemas", USDToken.self).map(\.string)
        return UsdSchemaRegistry.definition(typeName: typeName, apiSchemas: apiSchemas)
    }

    /// The specs of a property, strongest first, each at its path in its layer.
    func propertyNodes(_ name: String) -> [UsdNode] {
        index.nodes.compactMap { node in
            let path = node.path + "." + name
            guard let spec = node.layer.specs[path], spec.type == .attribute || spec.type == .relationship else { return nil }
            return UsdNode(layer: node.layer, path: path, offset: node.offset, mappings: node.mappings, stackIdentifier: node.stackIdentifier)
        }
    }

    /// The specs of a property, strongest first, with its schema's definition, if it has one, last: the opinions its
    /// value, type and metadata resolve from.
    func resolvedPropertyNodes(_ name: String) -> [UsdNode] {
        propertyNodes(name) + (definition.node(name).map { [$0] } ?? [])
    }
}

/// `TfDictionaryLessThan`: case-insensitive, with runs of digits compared as numbers, and case breaking ties.
enum UsdDictionaryOrder {
    static func less(_ a: String, _ b: String) -> Bool {
        let x = Array(a.unicodeScalars), y = Array(b.unicodeScalars)
        var i = 0, j = 0
        var tie: Bool?
        func isDigit(_ c: Unicode.Scalar) -> Bool { c.value >= 48 && c.value <= 57 }
        func lower(_ c: Unicode.Scalar) -> UInt32 { c.value >= 65 && c.value <= 90 ? c.value + 32 : c.value }
        while i < x.count, j < y.count {
            if isDigit(x[i]) && isDigit(y[j]) {
                var m = i, n = j
                while m < x.count, isDigit(x[m]) { m += 1 }
                while n < y.count, isDigit(y[n]) { n += 1 }
                let l = x[i..<m].drop { $0 == "0" }, r = y[j..<n].drop { $0 == "0" }
                if l.count != r.count { return l.count < r.count }
                for (p, q) in zip(l, r) where p != q { return p.value < q.value }
                if tie == nil, m - i != n - j { tie = m - i > n - j }
                i = m
                j = n
                continue
            }
            let p = lower(x[i]), q = lower(y[j])
            if p != q { return p < q }
            if tie == nil, x[i] != y[j] { tie = x[i].value < y[j].value }
            i += 1
            j += 1
        }
        if i < x.count || j < y.count { return i >= x.count }
        return tie ?? false
    }
}

/// How attribute values resolve on a stage.
enum UsdValueResolution {
    /// The value at `time` (nil for the default time): from the strongest spec with time samples (at a numeric time)
    /// or a default. A value block, or no opinion, is nil.
    /// Value clips are as strong as the layer stack that authors them: weaker than its time samples, stronger than
    /// its defaults.
    static func value(_ nodes: [UsdNode], at time: Double?, clips: UsdClipSamples? = nil) -> USDValue? {
        var clipsChecked = false
        for node in nodes {
            guard let spec = node.spec else { continue }
            if let time, let samples = spec.field("timeSamples")?.timeSampleMap, !samples.isEmpty {
                let local = node.offset.scale == 0 ? time : (time - node.offset.offset) / node.offset.scale
                return interpolated(samples, at: local)
            }
            if let time, let clips, !clipsChecked, node.stackIdentifier == clips.stackIdentifier {
                clipsChecked = true
                return interpolated(clips.samples, at: time)
            }
            if let value = spec.field("default") { return value.isBlock ? nil : value }
        }
        return nil
    }

    /// The times of the strongest spec's samples (or the clips'), in the stage's time.
    static func sampleTimes(_ nodes: [UsdNode], clips: UsdClipSamples? = nil) -> [Double] {
        for node in nodes {
            guard let spec = node.spec else { continue }
            if let samples = spec.field("timeSamples")?.timeSampleMap, !samples.isEmpty {
                return samples.keys.map(node.offset.apply).sorted()
            }
            if let clips, node.stackIdentifier == clips.stackIdentifier { return clips.samples.keys.sorted() }
            if spec.field("default") != nil { return [] }
        }
        return []
    }

    /// Samples at a time: the sample there, held before the first and after the last, else interpolated between the
    /// two around it, linearly (spherically for quaternions) when the type interpolates and neither is a block.
    static func interpolated(_ samples: [Double: USDValue], at time: Double) -> USDValue? {
        let times = samples.keys.sorted()
        func resolved(_ value: USDValue?) -> USDValue? { value.flatMap { $0.isBlock ? nil : $0 } }
        if let exact = samples[time] { return resolved(exact) }
        guard let upperIndex = times.firstIndex(where: { $0 > time }) else { return resolved(samples[times.last!]) }
        guard upperIndex > 0 else { return resolved(samples[times[0]]) }
        let t0 = times[upperIndex - 1], t1 = times[upperIndex]
        guard let lower = resolved(samples[t0]) else { return nil }
        guard let upper = resolved(samples[t1]), let a = lower.stored, let b = upper.stored else { return lower }
        let alpha = (time - t0) / (t1 - t0)
        return lerp(a, b, alpha).map { USDValue(stored: $0) } ?? lower
    }

    /// `(1 - alpha) × a + alpha × b` in the type's own arithmetic, as `Usd_Lerp` and `GfSlerp` compute it; nil when
    /// the type doesn't interpolate.
    static func lerp(_ a: USDValue._Stored, _ b: USDValue._Stored, _ alpha: Double) -> USDValue._Stored? {
        guard a.typeName == b.typeName, a.count == b.count else { return nil }
        if a.count != nil {
            guard let x = a.value.base as? [USDValue._Stored], let y = b.value.base as? [USDValue._Stored] else { return nil }
            var result: [USDValue._Stored] = []
            for (p, q) in zip(x, y) {
                guard let value = lerp(p, q, alpha) else { return nil }
                result.append(value)
            }
            return USDValue._Stored(typeName: a.typeName, value: result, count: result.count)
        }
        let s0 = 1 - alpha
        func float(_ p: Float, _ q: Float) -> Float { Float(Double(p) * s0 + Double(q) * alpha) }
        #if !((os(macOS) || targetEnvironment(macCatalyst)) && arch(x86_64))
        func half(_ p: Float16, _ q: Float16) -> Float16 { Float16(Double(p) * s0 + Double(q) * alpha) }
        #endif
        // Vectors scale each component in double, round it to the component type, then add in that type.
        func vf(_ p: Float, _ q: Float) -> Float { Float(Double(p) * s0) + Float(Double(q) * alpha) }
        #if !((os(macOS) || targetEnvironment(macCatalyst)) && arch(x86_64))
        func vh(_ p: Float16, _ q: Float16) -> Float16 { Float16(Float(Float16(Double(p) * s0)) + Float(Float16(Double(q) * alpha))) }
        #endif
        func vd(_ p: Double, _ q: Double) -> Double { p * s0 + q * alpha }
        func stored(_ value: some Hashable) -> USDValue._Stored { USDValue._Stored(typeName: a.typeName, value: AnyHashable(value)) }
        switch (a.value.base, b.value.base) {
        case let (p as Double, q as Double): return stored(p * s0 + q * alpha)
        case let (p as Float, q as Float): return stored(float(p, q))
        #if (os(macOS) || targetEnvironment(macCatalyst)) && arch(x86_64)
        case let (p as _USDHalves, q as _USDHalves) where p.bits.count == q.bits.count:
            return stored(lerp(p, q, alpha))
        #else
        case let (p as Float16, q as Float16): return stored(half(p, q))
        #endif
        case let (p as USDLayer.TimeCode, q as USDLayer.TimeCode): return stored(USDLayer.TimeCode(p.value * s0 + q.value * alpha))
        case let (p as USDValue.Vec2d, q as USDValue.Vec2d): return stored(USDValue.Vec2d(vd(p.x, q.x), vd(p.y, q.y)))
        case let (p as USDValue.Vec3d, q as USDValue.Vec3d): return stored(USDValue.Vec3d(vd(p.x, q.x), vd(p.y, q.y), vd(p.z, q.z)))
        case let (p as USDValue.Vec4d, q as USDValue.Vec4d):
            return stored(USDValue.Vec4d(vd(p.x, q.x), vd(p.y, q.y), vd(p.z, q.z), vd(p.w, q.w)))
        case let (p as USDValue.Vec2f, q as USDValue.Vec2f): return stored(USDValue.Vec2f(vf(p.x, q.x), vf(p.y, q.y)))
        case let (p as USDValue.Vec3f, q as USDValue.Vec3f): return stored(USDValue.Vec3f(vf(p.x, q.x), vf(p.y, q.y), vf(p.z, q.z)))
        case let (p as USDValue.Vec4f, q as USDValue.Vec4f):
            return stored(USDValue.Vec4f(vf(p.x, q.x), vf(p.y, q.y), vf(p.z, q.z), vf(p.w, q.w)))
        #if !((os(macOS) || targetEnvironment(macCatalyst)) && arch(x86_64))
        case let (p as USDValue.Vec2h, q as USDValue.Vec2h): return stored(USDValue.Vec2h(vh(p.x, q.x), vh(p.y, q.y)))
        case let (p as USDValue.Vec3h, q as USDValue.Vec3h): return stored(USDValue.Vec3h(vh(p.x, q.x), vh(p.y, q.y), vh(p.z, q.z)))
        case let (p as USDValue.Vec4h, q as USDValue.Vec4h):
            return stored(USDValue.Vec4h(vh(p.x, q.x), vh(p.y, q.y), vh(p.z, q.z), vh(p.w, q.w)))
        #endif
        case let (p as USDValue.Matrix2d, q as USDValue.Matrix2d):
            var m = p; for i in 0..<4 { m._storage[i] = vd(p._storage[i], q._storage[i]) }; return stored(m)
        case let (p as USDValue.Matrix3d, q as USDValue.Matrix3d):
            var m = p; for i in 0..<9 { m._storage[i] = vd(p._storage[i], q._storage[i]) }; return stored(m)
        case let (p as USDValue.Matrix4d, q as USDValue.Matrix4d):
            var m = p; for i in 0..<16 { m._storage[i] = vd(p._storage[i], q._storage[i]) }; return stored(m)
        case let (p as USDValue.Quatd, q as USDValue.Quatd):
            let (s0, s1) = slerpScales(dot: (0..<4).reduce(0) { $0 + p._storage[$1] * q._storage[$1] }, alpha)
            var r = p; for i in 0..<4 { r._storage[i] = p._storage[i] * s0 + q._storage[i] * s1 }; return stored(r)
        case let (p as USDValue.Quatf, q as USDValue.Quatf):
            let (s0, s1) = slerpScales(dot: Double((0..<4).reduce(Float(0)) { $0 + p._storage[$1] * q._storage[$1] }), alpha)
            var r = p; for i in 0..<4 { r._storage[i] = Float(Double(p._storage[i]) * s0) + Float(Double(q._storage[i]) * s1) }; return stored(r)
        #if !((os(macOS) || targetEnvironment(macCatalyst)) && arch(x86_64))
        case let (p as USDValue.Quath, q as USDValue.Quath):
            let (s0, s1) = slerpScales(dot: Double((0..<4).reduce(Float(0)) { $0 + Float(p._storage[$1]) * Float(q._storage[$1]) }), alpha)
            var r = p
            for i in 0..<4 { r._storage[i] = Float16(Float(Float16(Double(p._storage[i]) * s0)) + Float(Float16(Double(q._storage[i]) * s1))) }
            return stored(r)
        #endif
        default:
            return nil
        }
    }

    #if (os(macOS) || targetEnvironment(macCatalyst)) && arch(x86_64)
    /// Halves interpolated as `lerp` interpolates `Float16` and its vectors and quaternions, by bit pattern.
    private static func lerp(_ p: _USDHalves, _ q: _USDHalves, _ alpha: Double) -> _USDHalves {
        let s0 = 1 - alpha
        // `Float(Float16(x))`, and a `Float16` as a `Float`.
        func rounded(_ x: Double) -> Float { HalfFloat.float(fromBits: HalfFloat.bits(from: x)) }
        func float(_ bits: UInt16) -> Float { HalfFloat.float(fromBits: bits) }
        let x = p.values, y = q.values
        switch p.typeName {
        case "pxr_half::half":
            return _USDHalves(typeName: p.typeName, [x[0] * s0 + y[0] * alpha])
        case "GfQuath":
            let (s0, s1) = slerpScales(dot: Double(p.bits.indices.reduce(Float(0)) { $0 + float(p.bits[$1]) * float(q.bits[$1]) }), alpha)
            return _USDHalves(typeName: p.typeName, bits: x.indices.map { HalfFloat.bits(from: rounded(x[$0] * s0) + rounded(y[$0] * s1)) })
        default:
            return _USDHalves(typeName: p.typeName, bits: x.indices.map { HalfFloat.bits(from: rounded(x[$0] * s0) + rounded(y[$0] * alpha)) })
        }
    }
    #endif

    /// `GfSlerp`'s weights for the two quaternions, from their dot product.
    private static func slerpScales(dot: Double, _ alpha: Double) -> (Double, Double) {
        var cosTheta = dot
        var flip = false
        if cosTheta < 0 { cosTheta = -cosTheta; flip = true }
        var s0 = 1 - alpha, s1 = alpha
        if 1 - cosTheta > 0.00001 {
            let theta = acos(cosTheta), sinTheta = sin(theta)
            s0 = sin((1 - alpha) * theta) / sinTheta
            s1 = sin(alpha * theta) / sinTheta
        }
        return (s0, flip ? -s1 : s1)
    }

    /// A path list (`targetPaths`, `connectionPaths`) composed across the specs, weakest first, each spec's paths
    /// made absolute at its prim and mapped to the stage's namespace.
    static func paths(_ nodes: [UsdNode], _ field: String) -> [USDLayer.Path] {
        var result: [String] = []
        for node in nodes.reversed() {
            guard let operation = node.field(field)?.value(as: USDLayer.ListOperation<USDLayer.Path>.self) else { continue }
            let prim = USDLayer.Path(unchecked: node.path).primPath
            func map(_ items: [USDLayer.Path]) -> [USDLayer.Path] {
                items.compactMap { path in
                    node.mapToStage(path.isAbsolute ? path.text : path.absolute(at: prim).text).map { USDLayer.Path(unchecked: $0) }
                }
            }
            let mapped: USDLayer.ListOperation<USDLayer.Path> = operation.isExplicit
                ? USDLayer.ListOperation(explicitItems: map(operation.items(for: .explicit)))
                : USDLayer.ListOperation(prependedItems: map(operation.items(for: .prepended)), appendedItems: map(operation.items(for: .appended)),
                                         deletedItems: map(operation.items(for: .deleted)))
            result = mapped.applied(to: result.map { USDLayer.Path(unchecked: $0) }).map(\.text)
        }
        return result.map { USDLayer.Path(unchecked: $0) }
    }
}

/// An object's metadata, composed as `UsdObject::GetAllAuthoredMetadata` composes it.
enum UsdMetadata {
    /// Fields that aren't metadata: an object's children, composition arcs, values and value clips.
    static let excluded: Set<String> = [
        "primChildren", "properties", "variantSetChildren", "variantChildren", "targetChildren", "connectionChildren",
        "references", "payload", "inheritPaths", "specializes", "variantSetNames", "variantSelection", "primOrder",
        "propertyOrder", "connectionPaths", "targetPaths", "timeSamples", "default", "clips", "clipSets",
    ]

    /// Every key its specs author: the strongest opinion, dictionaries merged key by key with stronger entries
    /// winning, and list operations applied weakest first into the list they make.
    static func all(_ nodes: [UsdNode]) -> [String: USDValue] {
        var keys: [String] = []
        for node in nodes {
            for field in node.spec?.fields ?? [] where !excluded.contains(field.name) && !keys.contains(field.name) { keys.append(field.name) }
        }
        var result: [String: USDValue] = [:]
        for key in keys { result[key] = value(nodes, key) }
        return result
    }

    /// One key's composed value.
    static func value(_ nodes: [UsdNode], _ key: String) -> USDValue? {
        let values = nodes.compactMap { $0.field(key) }
        guard let strongest = values.first else { return nil }
        if var merged = strongest.dictionaryValue {
            // Weaker dictionaries merge in, until a weaker opinion that isn't one, which OpenUSD resolves to instead.
            for value in values.dropFirst() {
                guard let weaker = value.dictionaryValue else { return value }
                merged = merge(merged, over: weaker)
            }
            return .dictionary(merged)
        }
        if strongest.value(as: USDLayer.ListOperation<USDToken>.self) != nil {
            return USDValue(USDLayer.ListOperation(explicitItems: UsdComposer.composedList(nodes, key, USDToken.self)))
        }
        if strongest.value(as: USDLayer.ListOperation<String>.self) != nil {
            return USDValue(USDLayer.ListOperation(explicitItems: UsdComposer.composedList(nodes, key, String.self)))
        }
        return strongest
    }

    static func merge(_ strong: [String: USDValue], over weak: [String: USDValue]) -> [String: USDValue] {
        var result = weak
        for (key, value) in strong {
            if let inner = value.dictionaryValue, let weaker = weak[key]?.dictionaryValue {
                result[key] = .dictionary(merge(inner, over: weaker))
            } else {
                result[key] = value
            }
        }
        return result
    }
}

// How stage objects describe and compare themselves, as Apple's USDKit does: descriptions are OpenUSD's
// `UsdDescribe`, and handles are equal when they name the same path on the same stage.

extension UsdStageData {
    /// `UsdDescribe(stage)`: its root and session layers.
    var describedStage: String {
        "stage with rootLayer @\(rootLayer.identifier)@" + (sessionLayer.map { ", sessionLayer @\($0.identifier)@" } ?? "")
    }

    /// `Usd_DescribePrimData`: whether it's active, its type, whether it's an instance, an instance proxy or in a
    /// prototype, its path, its prototype, and the prim index it composes from.
    func describePrim(_ path: USDLayer.Path) -> String {
        guard path.kind == .prim || path.kind == .absoluteRoot, let entry = prim(path.text) else { return "null prim" }
        let text = path.text
        let typeName = entry.index.field("typeName")?.value(as: USDToken.self)?.string ?? ""
        let isInPrototype = text.hasPrefix("/__Prototype_")
        var prototype: String?
        var source: String?
        if entry.flags.isInstance { prototype = prototypePath(of: entry) }
        if entry.isInstanceProxy, let instance = USDLayer.Path(unchecked: text).ancestors.reversed().first(where: {
            $0.text != text && $0.kind == .prim && prim($0.text)?.flags.isInstance == true
        }), let instanceEntry = prim(instance.text), let root = prototypePath(of: instanceEntry) {
            prototype = root + text.dropFirst(instance.text.count)
            source = sourcePath(of: prototype!)
        }
        if isInPrototype { source = sourcePath(of: text) }
        var words = entry.flags.isActive ? "" : "inactive "
        if !typeName.isEmpty { words += "'\(typeName)' " }
        if entry.isInstanceProxy { words += "instance proxy " } else if entry.flags.isInstance { words += "instance " }
        words += "prim "
        if isInPrototype { words += "in prototype " }
        words += "<\(text)> "
        if let prototype { words += "with prototype <\(prototype)> " }
        if let source { words += "using prim index <\(source)> " }
        return words + "on " + describedStage
    }

    /// The prim index a prim in a prototype composes from: its prototype's first instance's, at its path there.
    private func sourcePath(of prototypePrim: String) -> String? {
        guard let first = prototypePrim.split(separator: "/").first else { return nil }
        let root = "/" + first
        guard let instance = instancing.sources[root]?.path else { return nil }
        return instance + prototypePrim.dropFirst(root.count)
    }
}

extension USDStage: Equatable {
    public static func == (lhs: USDStage, rhs: USDStage) -> Bool { lhs.data === rhs.data }
}

extension USDStage {
    /// The stage empty handles belong to, which has no prims.
    internal static let detached = USDStage(displayName: "")
}

extension USDPrim: Hashable {
    /// An invalid prim, on no stage of its own.
    public init() { self.init(stage: .detached, path: .empty) }

    public static func == (lhs: USDPrim, rhs: USDPrim) -> Bool { lhs.stage == rhs.stage && lhs.path == rhs.path }
    public func hash(into hasher: inout Hasher) {
        hasher.combine(ObjectIdentifier(stage.data))
        hasher.combine(path)
    }
}

extension USDPrim.Property: Hashable, CustomStringConvertible {
    public init() { self.init(stage: .detached, path: .empty) }

    public static func == (lhs: Self, rhs: Self) -> Bool { lhs.stage == rhs.stage && lhs.path == rhs.path }
    public func hash(into hasher: inout Hasher) {
        hasher.combine(ObjectIdentifier(stage.data))
        hasher.combine(path)
    }

    public var description: String {
        let kind = isAttribute ? "attribute" : isRelationship ? "relationship" : "property"
        return "\(kind) '\(name)' on \(stage.data.describePrim(path.primPath))"
    }
}

extension USDPrim.Attribute: Hashable, CustomStringConvertible {
    public init() { self.init(stage: .detached, path: .empty) }

    public static func == (lhs: Self, rhs: Self) -> Bool { lhs.stage == rhs.stage && lhs.path == rhs.path }
    public func hash(into hasher: inout Hasher) {
        hasher.combine(ObjectIdentifier(stage.data))
        hasher.combine(path)
    }

    public var description: String { "attribute '\(name)' on \(stage.data.describePrim(path.primPath))" }
}

extension USDPrim.Relationship: Hashable, CustomStringConvertible {
    public init() { self.init(stage: .detached, path: .empty) }

    public static func == (lhs: Self, rhs: Self) -> Bool { lhs.stage == rhs.stage && lhs.path == rhs.path }
    public func hash(into hasher: inout Hasher) {
        hasher.combine(ObjectIdentifier(stage.data))
        hasher.combine(path)
    }

    public var description: String { "relationship '\(name)' on \(stage.data.describePrim(path.primPath))" }
}

extension USDStage.TimeCode: CustomStringConvertible {
    public var description: String {
        guard let value else { return "default" }
        return isPreTime ? "PreTime(\(value))" : "\(value)"
    }

    /// The smallest step between time codes that stays distinguishable up to `maxValue`, allowing `maxCompression`
    /// times the scale (`UsdTimeCode::SafeStep`).
    public static func safeStep(maxValue: Double = 1e6, maxCompression: Double = 10.0) -> Double {
        maxValue * Double.ulpOfOne * maxCompression * 2
    }
}

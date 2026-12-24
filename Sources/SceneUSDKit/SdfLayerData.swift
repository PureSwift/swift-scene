import Synchronization
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

/// A layer's scene description as OpenUSD's `SdfData` holds it: specs at paths, each with its fields in the order they
/// were first set. A prim's children and properties are fields too (`primChildren`, `properties`), as are a variant
/// set's variants (`variantChildren`) and a prim's variant sets (`variantSetChildren`).
final class SdfLayerData: @unchecked Sendable {
    struct SpecData {
        var type: USDLayer.SpecType
        var fields: [(name: String, value: USDValue)] = []

        func field(_ name: String) -> USDValue? { fields.first { $0.name == name }?.value }

        mutating func set(_ name: String, _ value: USDValue) {
            if let index = fields.firstIndex(where: { $0.name == name }) { fields[index].value = value }
            else { fields.append((name, value)) }
        }

        @discardableResult
        mutating func clear(_ name: String) -> Bool {
            guard let index = fields.firstIndex(where: { $0.name == name }) else { return false }
            fields.remove(at: index)
            return true
        }
    }

    let identifier: String
    var displayName: String
    let isAnonymous: Bool
    /// The file the layer reads from and saves to.
    var filePath: String?
    var isDirty = false
    var isMuted = false
    /// Whether the layer's file is Crate, which a `.usd` file may be: saving it keeps the format it was read in.
    var isCrate = false
    var specs: [String: SpecData] = ["/": SpecData(type: .pseudoRoot)] {
        didSet { version.add(1, ordering: .relaxed) }
    }

    /// Counts every change to the layer's specs, so a stage composed from it knows to compose again.
    let version = Atomic<Int>(0)

    /// An edit of a layer, as a stage's change notices classify them.
    struct Change {
        enum Kind { case created(USDLayer.SpecType), removed(USDLayer.SpecType), field(String) }
        let layer: SdfLayerData
        let path: String
        let kind: Kind
    }

    /// The edits each thread is recording while a stage authors on it (`UsdStageData.changing`): an authoring call
    /// runs on one thread, and records only what it edits there.
    private static let changes = Mutex<[UInt: (depth: Int, log: [Change])]>([:])

    /// The calling thread.
    static var thread: UInt {
        #if canImport(Darwin)
        UInt(bitPattern: pthread_self())
        #else
        UInt(pthread_self())
        #endif
    }

    static func beginRecording() {
        let thread = Self.thread
        changes.withLock { $0[thread, default: (0, [])].depth += 1 }
    }

    /// Whether this thread isn't recording.
    static var isRecordingIdle: Bool {
        let thread = Self.thread
        return changes.withLock { $0[thread] == nil }
    }

    /// The edits since this thread's outermost `beginRecording`, when this ends it.
    static func endRecording() -> [Change]? {
        let thread = Self.thread
        return changes.withLock { recordings -> [Change]? in
            guard var recording = recordings[thread] else { return nil }
            recording.depth -= 1
            guard recording.depth == 0 else {
                recordings[thread] = recording
                return nil
            }
            recordings[thread] = nil
            return recording.log
        }
    }

    func record(_ path: String, _ kind: Change.Kind) {
        let thread = Self.thread
        Self.changes.withLock { recordings in
            guard recordings[thread] != nil else { return }
            recordings[thread]!.log.append(Change(layer: self, path: path, kind: kind))
        }
    }

    init(identifier: String, displayName: String, isAnonymous: Bool, filePath: String?) {
        self.identifier = identifier
        self.displayName = displayName
        self.isAnonymous = isAnonymous
        self.filePath = filePath
    }

    // MARK: Registry

    private struct Weak { weak var layer: SdfLayerData? }
    private static let registry = Mutex<[String: Weak]>([:])
    private static let anonymousCount = Atomic<Int>(0)

    static func find(_ identifier: String) -> SdfLayerData? {
        registry.withLock { $0[identifier]?.layer }
    }

    static func register(_ layer: SdfLayerData) {
        registry.withLock { $0[layer.identifier] = Weak(layer: layer) }
    }

    /// Registers a layer just read from its file, unless another thread did first: gives the one that's open.
    static func registerOpened(_ layer: SdfLayerData) -> SdfLayerData {
        registry.withLock { layers in
            if let open = layers[layer.identifier]?.layer { return open }
            layers[layer.identifier] = Weak(layer: layer)
            return layer
        }
    }

    /// A new anonymous layer, `anon:0x…:<display name>`.
    static func anonymous(displayName: String) -> SdfLayerData {
        let number = anonymousCount.add(1, ordering: .relaxed).newValue
        let layer = SdfLayerData(identifier: "anon:0x" + String(0x6000_0000_0000 + UInt64(number) * 0x40, radix: 16) + ":" + displayName,
                                 displayName: displayName, isAnonymous: true, filePath: nil)
        register(layer)
        return layer
    }

    // MARK: Specs and fields

    func spec(_ path: USDLayer.Path) -> SpecData? { specs[path.text] }

    func field(_ path: USDLayer.Path, _ name: String) -> USDValue? { specs[path.text]?.field(name) }

    /// Runs edits to this layer as one change block, so stages observing it post one notice for them.
    func changing<R>(_ body: () throws -> R) rethrows -> R { try UsdChangeBlock.run(body) }

    func setField(_ path: USDLayer.Path, _ name: String, _ value: USDValue) {
        changing { setFieldUnblocked(path, name, value) }
    }

    private func setFieldUnblocked(_ path: USDLayer.Path, _ name: String, _ value: USDValue) {
        guard specs[path.text] != nil else { return }
        if value.isEmpty { clearField(path, name); return }
        specs[path.text]!.set(name, value)
        record(path.text, .field(name))
        isDirty = true
    }

    @discardableResult
    func clearField(_ path: USDLayer.Path, _ name: String) -> Bool {
        changing { clearFieldUnblocked(path, name) }
    }

    private func clearFieldUnblocked(_ path: USDLayer.Path, _ name: String) -> Bool {
        guard specs[path.text]?.clear(name) == true else { return false }
        record(path.text, .field(name))
        isDirty = true
        return true
    }

    /// The names a list field (`primChildren`, `properties` …) holds.
    func names(_ path: USDLayer.Path, _ field: String) -> [USDToken] {
        self.field(path, field)?.stored?.value.base as? [USDToken] ?? []
    }

    /// Sets a list of children. As in OpenUSD, the field is removed and added again, so it moves after the others.
    func setNames(_ path: USDLayer.Path, _ field: String, _ names: [USDToken]) {
        changing { setNamesUnblocked(path, field, names) }
    }

    private func setNamesUnblocked(_ path: USDLayer.Path, _ field: String, _ names: [USDToken]) {
        clearField(path, field)
        if !names.isEmpty { setField(path, field, .children(names, field)) }
    }

    /// Creates a spec at `path`, listed by its parent in `listField`. False when one exists.
    @discardableResult
    func createSpec(_ path: USDLayer.Path, type: USDLayer.SpecType, listedIn listField: String?, parent: USDLayer.Path) -> Bool {
        changing { createSpecUnblocked(path, type: type, listedIn: listField, parent: parent) }
    }

    private func createSpecUnblocked(_ path: USDLayer.Path, type: USDLayer.SpecType, listedIn listField: String?, parent: USDLayer.Path) -> Bool {
        guard specs[path.text] == nil, specs[parent.text] != nil else { return false }
        specs[path.text] = SpecData(type: type)
        record(path.text, .created(type))
        if let listField { setNames(parent, listField, names(parent, listField) + [path.specName]) }
        isDirty = true
        return true
    }

    /// Removes the spec at `path`, everything under it, and its entry in its parent's list.
    func removeSpec(_ path: USDLayer.Path, listedIn listField: String?, parent: USDLayer.Path) {
        changing { removeSpecUnblocked(path, listedIn: listField, parent: parent) }
    }

    private func removeSpecUnblocked(_ path: USDLayer.Path, listedIn listField: String?, parent: USDLayer.Path) {
        let prefix = path.text
        if let type = specs[prefix]?.type { record(prefix, .removed(type)) }
        for key in specs.keys where key == prefix || key.hasPrefix(prefix + "/") || key.hasPrefix(prefix + ".") || key.hasPrefix(prefix + "{") {
            specs[key] = nil
        }
        if let listField { setNames(parent, listField, names(parent, listField).filter { $0 != path.specName }) }
        isDirty = true
    }

    /// Moves the spec at `from` and everything under it to `to`.
    func moveSpec(from: USDLayer.Path, to: USDLayer.Path) {
        changing { moveSpecUnblocked(from: from, to: to) }
    }

    private func moveSpecUnblocked(from: USDLayer.Path, to: USDLayer.Path) {
        let old = from.text, new = to.text
        if let type = specs[old]?.type {
            record(old, .removed(type))
            record(new, .created(type))
        }
        var moved: [String: SpecData] = [:]
        for (key, spec) in specs where key == old || key.hasPrefix(old + "/") || key.hasPrefix(old + ".") || key.hasPrefix(old + "{") {
            moved[new + key.dropFirst(old.count)] = spec
            specs[key] = nil
        }
        specs.merge(moved) { _, new in new }
        isDirty = true
    }

    /// Sets a property's `targetPaths` or `connectionPaths` to an explicit list, with a spec for each path, listed
    /// in path order, as OpenUSD's list editor leaves them.
    func setTargets(_ property: USDLayer.Path, _ field: String, _ paths: [USDLayer.Path]) {
        changing { setTargetsUnblocked(property, field, paths) }
    }

    private func setTargetsUnblocked(_ property: USDLayer.Path, _ field: String, _ paths: [USDLayer.Path]) {
        guard let spec = specs[property.text] else { return }
        let childField = field == "targetPaths" ? "targetChildren" : "connectionChildren"
        let childType: USDLayer.SpecType = spec.type == .relationship ? .relationshipTarget : .connection
        for old in names(property, childField) where !paths.contains(where: { $0.text == old.string }) {
            let target = property.appending(target: USDLayer.Path(unchecked: old.string)).text
            if let type = specs[target]?.type { record(target, .removed(type)) }
            specs[target] = nil
        }
        setField(property, field, USDValue(USDLayer.ListOperation(explicitItems: paths)))
        for path in paths where specs[property.appending(target: path).text] == nil {
            specs[property.appending(target: path).text] = SpecData(type: childType)
            record(property.appending(target: path).text, .created(childType))
        }
        let sorted = Set(paths.map(\.text)).sorted().map { USDToken($0) }
        if sorted.isEmpty { clearField(property, childField) } else { setField(property, childField, .children(sorted, childField)) }
    }

    /// Every spec's path under `path`, as OpenUSD's `SdfLayer::Traverse` visits them: each list of children in the
    /// order the spec's fields hold them, each child's specs before the child, and the spec itself last.
    func traverse(_ path: USDLayer.Path, _ body: (USDLayer.Path) -> Void) {
        guard let spec = specs[path.text] else { return }
        for field in spec.fields {
            switch field.name {
            case "properties": for name in names(path, field.name) { traverse(path.appendingProperty(name), body) }
            case "primChildren": for name in names(path, field.name) { traverse(path.appendingChild(name), body) }
            case "variantSetChildren": for name in names(path, field.name) { traverse(path.appendingVariantSet(name), body) }
            case "variantChildren": for name in names(path, field.name) { traverse(path.appendingVariant(name), body) }
            case "targetChildren", "connectionChildren":
                for name in names(path, field.name) { traverse(path.appending(target: USDLayer.Path(unchecked: name.string)), body) }
            default: break
            }
        }
        body(path)
    }

    /// Moves the spec's children lists to the end of its fields, in this order, as OpenUSD's text parser leaves them.
    func orderChildLists(_ path: USDLayer.Path, _ order: [String]) {
        guard var spec = specs[path.text] else { return }
        for name in order {
            guard let index = spec.fields.firstIndex(where: { $0.name == name }) else { continue }
            spec.fields.append(spec.fields.remove(at: index))
        }
        specs[path.text] = spec
    }

    /// Replaces the layer's contents with `other`'s.
    func replaceContents(with other: SdfLayerData) {
        changing {
            // As OpenUSD reports it: the specs removed and added, and the fields that differ on the others.
            for (path, old) in specs where other.specs[path] == nil { record(path, .removed(old.type)) }
            for (path, new) in other.specs {
                guard let old = specs[path] else { record(path, .created(new.type)); continue }
                guard old.type == new.type else {
                    record(path, .removed(old.type))
                    record(path, .created(new.type))
                    continue
                }
                for name in Set(old.fields.map(\.name) + new.fields.map(\.name)).sorted() where old.field(name) != new.field(name) {
                    record(path, .field(name))
                }
            }
            specs = other.specs
        }
    }
}

extension USDValue {
    /// A `std::vector<TfToken>`, as a spec's children lists are.
    static func tokens(_ names: [USDToken]) -> USDValue {
        USDValue(stored: _Stored(typeName: "__1::vector<TfToken, __1::allocator<TfToken>>", value: names))
    }

    /// A list of a spec's children: names, but paths for targets and connections.
    static func children(_ names: [USDToken], _ field: String) -> USDValue {
        guard field == "targetChildren" || field == "connectionChildren" else { return .tokens(names) }
        return USDValue(stored: _Stored(typeName: "__1::vector<SdfPath, __1::allocator<SdfPath>>", value: names))
    }

    /// A `std::vector<std::string>`, as a layer's sublayers are.
    static func strings(_ strings: [String]) -> USDValue {
        USDValue(stored: _Stored(typeName: "__1::vector<string, __1::allocator<string>>", value: strings))
    }

    /// A `std::vector<SdfLayerOffset>`, as a layer's sublayer offsets are.
    static func offsets(_ offsets: [USDLayer.TimeOffset]) -> USDValue {
        USDValue(stored: _Stored(typeName: "__1::vector<SdfLayerOffset, __1::allocator<SdfLayerOffset>>", value: offsets))
    }

    /// An `SdfTimeSampleMap`: values by time.
    static func timeSamples(_ samples: [Double: USDValue]) -> USDValue {
        USDValue(stored: _Stored(typeName: "__1::map<double, VtValue, __1::less<double>, __1::allocator<__1::pair<double const, VtValue>>>",
                                 value: _TimeSamples(samples: samples)))
    }

    var timeSampleMap: [Double: USDValue]? { (stored?.value.base as? _TimeSamples)?.samples }
    var stringList: [String]? { stored?.value.base as? [String] }
    var offsetList: [USDLayer.TimeOffset]? { stored?.value.base as? [USDLayer.TimeOffset] }
    var tokenList: [USDToken]? { stored?.value.base as? [USDToken] }
}

/// Time samples, kept by value.
struct _TimeSamples: Hashable, @unchecked Sendable {
    var samples: [Double: USDValue]

    static func == (lhs: _TimeSamples, rhs: _TimeSamples) -> Bool { lhs.samples == rhs.samples }
    func hash(into hasher: inout Hasher) { hasher.combine(samples.keys.sorted()) }
}

extension USDLayer.Path {
    /// The last element's name: a prim's or property's name, or a variant set's or variant's.
    var specName: USDToken {
        if text.hasSuffix("}"), let open = text.lastIndex(of: "{") {
            let selection = text[text.index(after: open)..<text.index(before: text.endIndex)]
            let parts = selection.split(separator: "=", omittingEmptySubsequences: false)
            return USDToken(String(parts.count == 2 && !parts[1].isEmpty ? parts[1] : parts[0]))
        }
        guard let separator = text.lastIndex(where: { $0 == "/" || $0 == "." || $0 == "}" }) else { return USDToken(text) }
        return USDToken(String(text[text.index(after: separator)...]))
    }

    /// A child prim's path; a variant's children follow its selection directly: `/Prim{set=variant}Child`.
    func appendingChild(_ name: USDToken) -> USDLayer.Path {
        if text.hasSuffix("}") { return USDLayer.Path(unchecked: text + name.string) }
        return USDLayer.Path(unchecked: (text == "/" ? "" : text) + "/" + name.string)
    }

    func appendingProperty(_ name: USDToken) -> USDLayer.Path { USDLayer.Path(unchecked: text + "." + name.string) }

    /// A variant set's spec path: `/Prim{set=}`.
    func appendingVariantSet(_ name: USDToken) -> USDLayer.Path { USDLayer.Path(unchecked: text + "{" + name.string + "=}") }

    /// A variant's spec path, from its set's: `/Prim{set=variant}`.
    func appendingVariant(_ name: USDToken) -> USDLayer.Path {
        USDLayer.Path(unchecked: String(text.dropLast(2)) + "=" + name.string + "}")
    }

    /// The path of the spec that lists this one: a property's or child's prim, a variant's set, a set's prim.
    var owner: USDLayer.Path {
        if text.hasSuffix("=}"), let open = text.lastIndex(of: "{") { return USDLayer.Path(unchecked: String(text[..<open])) }
        if text.hasSuffix("}") { return USDLayer.Path(unchecked: String(text.dropLast().prefix { $0 != "=" }) + "=}") }
        guard let separator = text.lastIndex(where: { $0 == "/" || $0 == "." || $0 == "}" }) else { return .absoluteRoot }
        if text[separator] == "}" { return USDLayer.Path(unchecked: String(text[...separator])) }
        return separator == text.startIndex ? .absoluteRoot : USDLayer.Path(unchecked: String(text[..<separator]))
    }
}

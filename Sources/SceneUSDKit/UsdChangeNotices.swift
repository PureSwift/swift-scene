#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif
import Synchronization

// Change notices: each authoring call on a stage posts one `ObjectsDidChange` with the paths its layer edits resync
// (whose composition changed: a prim or property added or removed, a composition field edited) and the paths whose
// information only changed (values, other metadata), as OpenUSD's `UsdNotice::ObjectsChanged` reports them for the
// call's change blocks together.

extension USDStage {
    /// Something that happened on a stage, which observers can be told of.
    public protocol Notice {
        var stage: USDStage { get }
        static func _addObserver(of stage: USDStage, using observer: @escaping (Self) -> Void) -> ObservationToken
    }

    /// Objects on the stage changed: those under `resyncedPaths` were composed again; only the information of
    /// those at `changedPaths` changed.
    public struct ObjectsDidChange: Notice {
        public let stage: USDStage
        internal let resynced: [USDLayer.Path]
        internal let changed: [USDLayer.Path]

        public var resyncedPaths: some Collection<USDLayer.Path> { resynced }
        public var changedPaths: some Collection<USDLayer.Path> { changed }

        public static func _addObserver(of stage: USDStage, using observer: @escaping (ObjectsDidChange) -> Void) -> ObservationToken {
            ObservationToken(registration: stage.data.addObserver(observer))
        }
    }

    /// Keeps an observer registered while it exists.
    public struct ObservationToken: @unchecked Sendable {
        internal let registration: UsdObserverRegistration
    }

    /// Registers an observer of a kind of notice, until the returned token is released.
    public func addObserver<N: Notice>(for noticeType: N.Type, using observer: @escaping (N) -> Void) -> ObservationToken {
        N._addObserver(of: self, using: observer)
    }
}

/// Removes its observer from the stage when released.
final class UsdObserverRegistration: @unchecked Sendable {
    weak var stage: UsdStageData?
    let id: Int

    init(stage: UsdStageData, id: Int) {
        self.stage = stage
        self.id = id
    }

    deinit { stage?.removeObserver(id) }
}

/// A stage's observers and the edits it is recording.
final class UsdStageObservers: @unchecked Sendable {
    /// An observer, which runs where the edit is made.
    struct Handler: @unchecked Sendable { let call: (USDStage.ObjectsDidChange) -> Void }
    let observers = Mutex<(next: Int, handlers: [Int: Handler])>((0, [:]))
}

extension UsdStageData {
    func addObserver(_ handler: @escaping (USDStage.ObjectsDidChange) -> Void) -> UsdObserverRegistration {
        let id = notices.observers.withLock { state -> Int in
            state.next += 1
            state.handlers[state.next] = UsdStageObservers.Handler(call: handler)
            return state.next
        }
        return UsdObserverRegistration(stage: self, id: id)
    }

    func removeObserver(_ id: Int) { notices.observers.withLock { _ = $0.handlers.removeValue(forKey: id) } }

    /// Runs an authoring call, then posts one notice for the edits it made to the stage's layers.
    func changing<R>(_ body: () throws -> R) rethrows -> R {
        // The layers themselves, held while the call runs, so none is mistaken for another at its address.
        let used = usedLayers
        let layers = Set(used.map { ObjectIdentifier($0) })
        let rootLayers = Set(rootStack.map { ObjectIdentifier($0.layer) })
        let outermost = SdfLayerData.isRecordingIdle
        if outermost { beginSnapshot() }
        SdfLayerData.beginRecording()
        defer {
            if let changes = SdfLayerData.endRecording() {
                let before = outermost ? endSnapshot() : [:]
                post(classify(changes.filter { layers.contains(ObjectIdentifier($0.layer)) }, before: before, rootLayers: rootLayers))
            }
        }
        return try withExtendedLifetime(used) { try body() }
    }

    /// Posts a notice unless it's empty.
    func post(_ paths: (resynced: [String], changed: [String])) {
        guard !paths.resynced.isEmpty || !paths.changed.isEmpty else { return }
        let notice = USDStage.ObjectsDidChange(stage: USDStage(data: self), resynced: paths.resynced.map { USDLayer.Path(unchecked: $0) },
                                               changed: paths.changed.map { USDLayer.Path(unchecked: $0) })
        let handlers = notices.observers.withLock { state in state.handlers.keys.sorted().map { state.handlers[$0]! } }
        for handler in handlers { handler.call(notice) }
    }

    /// The stage paths layer edits resync and change, given the prims composed before them.
    private func classify(_ changes: [SdfLayerData.Change], before: [String: UsdPrimEntry?],
                          rootLayers: Set<ObjectIdentifier>) -> (resynced: [String], changed: [String]) {
        var resynced = Set<String>(), changed = Set<String>()
        var created = Set<String>()
        func stagePath(_ spec: String) -> USDLayer.Path { USDLayer.Path(unchecked: spec).strippingAllVariantSelections() }
        func existed(_ path: String) -> Bool { (before[path] ?? nil) != nil }
        for change in changes {
            let path = stagePath(change.path)
            switch change.kind {
            case .created(let type):
                switch type {
                case .prim: created.insert(change.path)
                case .attribute, .relationship: resynced.insert(path.text)
                case .variantSet: resynced.insert(path.primPath.text)
                case .relationshipTarget, .connection: changed.insert(path.text.prefix { $0 != "[" }.description)
                default: changed.insert(path.primPath.text)
                }
            case .removed(let type):
                switch type {
                case .relationshipTarget, .connection: changed.insert(path.text.prefix { $0 != "[" }.description)
                default: resynced.insert(path.text)
                }
            case .field(let name):
                if change.path == "/" {
                    if Self.listFields.contains(name) { continue }
                    if name == "subLayers" || name == "subLayerOffsets" { resynced.insert("/") } else { changed.insert("/") }
                    continue
                }
                guard let spec = change.layer.specs[change.path] else { continue }
                switch spec.type {
                case .prim, .variant:
                    if Self.listFields.contains(name) { continue }
                    if name == "specifier" && spec.type == .variant {
                        // A new variant adds nothing until it's selected.
                        changed.insert(path.text)
                    } else if name == "specifier" {
                        // A new `over` on a prim the stage has adds nothing to its composition.
                        let isOver = spec.field("specifier")?.value(as: USDPrim.Specifier.self) == .over
                        if created.contains(change.path) && isOver && existed(path.text) { changed.insert(path.text) } else { resynced.insert(path.text) }
                    } else if Self.resyncFields.contains(name) {
                        resynced.insert(path.text)
                    } else {
                        changed.insert(path.text)
                    }
                case .attribute, .relationship:
                    if name == "typeName" && !created.contains(change.path) { resynced.insert(path.text) } else { changed.insert(path.text) }
                default:
                    break
                }
            }
        }
        // A new prim spec on a prim the stage didn't have resyncs it, whatever its fields say.
        for spec in created {
            let path = stagePath(spec).text
            if !existed(path) { resynced.insert(path) }
        }
        // Prims whose composition reads a resynced prim, in the root layer stack, are resynced too: as OpenUSD knows
        // from every prim index it has, this knows from every prim the stage has composed.
        for (path, specs) in primReads where !resynced.contains(path) {
            let reads = specs.contains { spec in
                rootLayers.contains(spec.layer) && spec.path != path && resynced.contains { target in
                    target != "/" && !path.hasPrefix(target + "/") && !target.contains(".")
                        && (spec.path == target || spec.path.hasPrefix(target + "/") || spec.path.hasPrefix(target + "{"))
                }
            }
            if reads { resynced.insert(path) }
        }
        func covered(_ path: String, by set: Set<String>, strictly: Bool) -> Bool {
            set.contains { ancestor in
                (!strictly && ancestor == path) || (ancestor != "/" && (path.hasPrefix(ancestor + "/") || path.hasPrefix(ancestor + ".")))
                    || (ancestor == "/" && path != "/")
            }
        }
        let minimal = resynced.filter { !covered($0, by: resynced, strictly: true) }
        let infoOnly = changed.filter { !covered($0, by: minimal, strictly: false) }
        return (minimal.sorted(), infoOnly.sorted())
    }

    /// Lists of children, which the specs they list report themselves.
    private static let listFields: Set<String> = ["primChildren", "properties", "variantSetChildren", "variantChildren"]

    /// Prim fields whose change changes how the prim composes.
    private static let resyncFields: Set<String> = [
        "typeName", "active", "kind", "references", "payload", "inheritPaths", "specializes", "variantSetNames",
        "variantSelection", "apiSchemas", "instanceable", "clips", "clipSets",
    ]
}

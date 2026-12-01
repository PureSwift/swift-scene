extension USDLayer {
    /// Which list of a list operation.
    public enum ListOperationType {
        case explicit
        case deleted
        case prepended
        case appended
    }

    /// A type a `ListOperation` can hold.
    public protocol _ListOperationElement: Hashable {
        /// The C++ element name in `SdfListOp<…>`.
        static var _listOperationElementName: String { get }
    }

    /// An edit of a list, as `SdfListOp` holds it: either an explicit list that replaces weaker ones, or items to
    /// delete, prepend and append.
    public struct ListOperation<T> where T: USDLayer._ListOperationElement {
        internal var explicit: [T]?
        internal var prepended: [T] = []
        internal var appended: [T] = []
        internal var deleted: [T] = []

        public init(explicitItems: [T]) { explicit = Self.unique(explicitItems) }

        public init(prependedItems: [T] = [], appendedItems: [T] = [], deletedItems: [T] = []) {
            prepended = Self.unique(prependedItems)
            appended = Self.unique(appendedItems)
            deleted = Self.unique(deletedItems)
        }

        /// Whether it says anything: an explicit list (even empty), or items to edit with.
        public var hasKeys: Bool { explicit != nil || !prepended.isEmpty || !appended.isEmpty || !deleted.isEmpty }

        /// Whether `item` is in any of its lists.
        public func has(item: T) -> Bool {
            (explicit ?? []).contains(item) || prepended.contains(item) || appended.contains(item) || deleted.contains(item)
        }

        public var isExplicit: Bool { explicit != nil }

        public func items(for operation: USDLayer.ListOperationType) -> [T] {
            switch operation {
            case .explicit: explicit ?? []
            case .prepended: prepended
            case .appended: appended
            case .deleted: deleted
            }
        }

        /// The list it makes from an empty one.
        public var appliedItems: [T] { applied(to: []) }

        /// The list it makes from `list`: deleted items removed, prepended ones moved to the front and appended ones
        /// to the end; or the explicit list.
        func applied(to list: [T]) -> [T] {
            if let explicit { return explicit }
            var result = list.filter { !deleted.contains($0) }
            result = prepended + result.filter { !prepended.contains($0) }
            result = result.filter { !appended.contains($0) } + appended
            return result
        }

        /// Sets one list. Setting an explicit list makes the operation explicit; setting another makes it not.
        public mutating func setItems(_ items: [T], for operation: USDLayer.ListOperationType) throws {
            let items = Self.unique(items)
            switch operation {
            case .explicit:
                self = ListOperation(explicitItems: items)
            default:
                if explicit != nil { explicit = nil }
                switch operation {
                case .prepended: prepended = items
                case .appended: appended = items
                default: deleted = items
                }
            }
        }

        public mutating func clear() { self = ListOperation() }

        public mutating func clearAndMakeExplicit() { self = ListOperation(explicitItems: []) }

        public mutating func replaceItems(in operation: USDLayer.ListOperationType, at index: Int, count: Int,
                                          with newItems: [T]) throws {
            var list = items(for: operation)
            let start = min(max(index, 0), list.count), end = min(start + max(count, 0), list.count)
            list.replaceSubrange(start..<end, with: newItems)
            try setItems(list, for: operation)
        }

        /// Composes `stronger`'s list of `operation` over this one's, as `SdfListOp::ComposeOperations` does.
        public mutating func compose(stronger: USDLayer.ListOperation<T>, for operation: USDLayer.ListOperationType) {
            switch operation {
            case .explicit:
                if let strongerExplicit = stronger.explicit { explicit = strongerExplicit }
            case .prepended:
                prepended = stronger.prepended + prepended.filter { !stronger.prepended.contains($0) }
            case .appended:
                appended = appended.filter { !stronger.appended.contains($0) } + stronger.appended
            case .deleted:
                deleted = deleted + stronger.deleted.filter { !deleted.contains($0) }
            }
        }

        private static func unique(_ items: [T]) -> [T] {
            var seen = Set<T>()
            return items.filter { seen.insert($0).inserted }
        }
    }
}

extension USDLayer.ListOperation: Equatable, Hashable {}
extension USDLayer.ListOperation: @unchecked Sendable {}

extension USDLayer.ListOperation: USDValueProtocol {
    public static var _cppTypeName: String { "SdfListOp<" + T._listOperationElementName + ">" }
    public static func _store(_ value: USDLayer.ListOperation<T>) -> USDValue._Stored {
        USDValue._Stored(typeName: _cppTypeName, value: value)
    }
    public static func _load(_ stored: USDValue._Stored) -> USDLayer.ListOperation<T>? {
        stored.typeName == _cppTypeName ? stored.value.base as? USDLayer.ListOperation<T> : nil
    }
}

extension USDToken: USDLayer._ListOperationElement { public static var _listOperationElementName: String { "TfToken" } }
extension String: USDLayer._ListOperationElement { public static var _listOperationElementName: String { "string" } }
extension USDLayer.Path: USDLayer._ListOperationElement { public static var _listOperationElementName: String { "SdfPath" } }
extension Int32: USDLayer._ListOperationElement { public static var _listOperationElementName: String { "int" } }
extension UInt32: USDLayer._ListOperationElement { public static var _listOperationElementName: String { "unsigned int" } }
extension Int64: USDLayer._ListOperationElement { public static var _listOperationElementName: String { "long long" } }
extension UInt64: USDLayer._ListOperationElement { public static var _listOperationElementName: String { "unsigned long long" } }
extension Int: USDLayer._ListOperationElement { public static var _listOperationElementName: String { "long long" } }
extension UInt: USDLayer._ListOperationElement { public static var _listOperationElementName: String { "unsigned long long" } }
extension USDPrim.Reference: USDLayer._ListOperationElement { public static var _listOperationElementName: String { "SdfReference" } }
extension USDPrim.Payload: USDLayer._ListOperationElement { public static var _listOperationElementName: String { "SdfPayload" } }

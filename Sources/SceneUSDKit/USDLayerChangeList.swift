// `SdfChangeList`, as Apple's USDKit declares it: what changed in a layer, by path. Apple's API declares the type but
// hands one out nowhere, so nothing here makes one either; it's here so code naming it builds.

extension USDLayer {
    /// The changes to one layer, by path (`SdfChangeList`).
    public struct ChangeList {
        public internal(set) var entries: [(USDLayer.Path, Entry)]

        init(entries: [(USDLayer.Path, Entry)] = []) { self.entries = entries }

        /// What changed at one path (`SdfChangeList::Entry`).
        public struct Entry {
            /// Each metadata field that changed, with its values before and after.
            public internal(set) var infoChanged: [(USDToken, InfoChange)]
            public internal(set) var flags: Flags

            init(infoChanged: [(USDToken, InfoChange)] = [], flags: Flags = Flags()) {
                self.infoChanged = infoChanged
                self.flags = flags
            }

            /// A field's value before and after the change.
            public struct InfoChange {
                public internal(set) var oldValue: USDValue?
                public internal(set) var newValue: USDValue?

                init(oldValue: USDValue?, newValue: USDValue?) {
                    self.oldValue = oldValue
                    self.newValue = newValue
                }
            }

            /// The kinds of change at the path.
            public struct Flags {
                public internal(set) var didChangeIdentifier = false
                public internal(set) var didChangeResolvedPath = false
                public internal(set) var didReplaceContent = false
                public internal(set) var didReloadContent = false
                public internal(set) var didReorderChildren = false
                public internal(set) var didReorderProperties = false
                public internal(set) var didRename = false
                public internal(set) var didChangePrimVariantSets = false
                public internal(set) var didChangePrimInheritPaths = false
                public internal(set) var didChangePrimSpecializes = false
                public internal(set) var didChangePrimReferences = false
                public internal(set) var didChangeAttributeTimeSamples = false
                public internal(set) var didChangeAttributeConnection = false
                public internal(set) var didChangeRelationshipTargets = false
                public internal(set) var didAddTarget = false
                public internal(set) var didRemoveTarget = false
                public internal(set) var didAddInertPrim = false
                public internal(set) var didAddNonInertPrim = false
                public internal(set) var didRemoveInertPrim = false
                public internal(set) var didRemoveNonInertPrim = false
                public internal(set) var didAddPropertyWithOnlyRequiredFields = false
                public internal(set) var didAddProperty = false
                public internal(set) var didRemovePropertyWithOnlyRequiredFields = false
                public internal(set) var didRemoveProperty = false

                init() {}

                /// The names of the flags that are set, in declaration order.
                var setNames: [String] {
                    let all: [(String, Bool)] = [
                        ("didChangeIdentifier", didChangeIdentifier),
                        ("didChangeResolvedPath", didChangeResolvedPath),
                        ("didReplaceContent", didReplaceContent),
                        ("didReloadContent", didReloadContent),
                        ("didReorderChildren", didReorderChildren),
                        ("didReorderProperties", didReorderProperties),
                        ("didRename", didRename),
                        ("didChangePrimVariantSets", didChangePrimVariantSets),
                        ("didChangePrimInheritPaths", didChangePrimInheritPaths),
                        ("didChangePrimSpecializes", didChangePrimSpecializes),
                        ("didChangePrimReferences", didChangePrimReferences),
                        ("didChangeAttributeTimeSamples", didChangeAttributeTimeSamples),
                        ("didChangeAttributeConnection", didChangeAttributeConnection),
                        ("didChangeRelationshipTargets", didChangeRelationshipTargets),
                        ("didAddTarget", didAddTarget),
                        ("didRemoveTarget", didRemoveTarget),
                        ("didAddInertPrim", didAddInertPrim),
                        ("didAddNonInertPrim", didAddNonInertPrim),
                        ("didRemoveInertPrim", didRemoveInertPrim),
                        ("didRemoveNonInertPrim", didRemoveNonInertPrim),
                        ("didAddPropertyWithOnlyRequiredFields", didAddPropertyWithOnlyRequiredFields),
                        ("didAddProperty", didAddProperty),
                        ("didRemovePropertyWithOnlyRequiredFields", didRemovePropertyWithOnlyRequiredFields),
                        ("didRemoveProperty", didRemoveProperty),
                    ]
                    return all.filter(\.1).map(\.0)
                }
            }
        }
    }
}

extension USDLayer.ChangeList: @unchecked Sendable {}
extension USDLayer.ChangeList.Entry: @unchecked Sendable {}
extension USDLayer.ChangeList.Entry.InfoChange: @unchecked Sendable {}
extension USDLayer.ChangeList.Entry.Flags: @unchecked Sendable {}

extension USDLayer.ChangeList: CustomStringConvertible, CustomDebugStringConvertible {
    public var description: String {
        entries.map { "<\($0.0.text)>: \($0.1)" }.joined(separator: "\n")
    }
    public var debugDescription: String { description }
}

extension USDLayer.ChangeList.Entry: CustomStringConvertible, CustomDebugStringConvertible {
    public var description: String {
        var parts = flags.setNames
        parts += infoChanged.map { "\($0.0.string) changed" }
        return parts.isEmpty ? "no changes" : parts.joined(separator: ", ")
    }
    public var debugDescription: String { description }
}

extension USDLayer.ChangeList.Entry.Flags: CustomStringConvertible, CustomDebugStringConvertible {
    public var description: String { "[" + setNames.joined(separator: ", ") + "]" }
    public var debugDescription: String { description }
}

extension USDLayer {
    /// A path in a layer's namespace, as `SdfPath` spells and reads it: prims separated by `/`, a property after `.`,
    /// a variant selection in `{set=variant}`, a relationship target in `[…]`.
    public struct Path: Sendable {
        public let text: String

        /// The empty path.
        public init() { text = "" }

        /// The path `path` spells, or the empty path when it isn't valid.
        public init(_ path: String) { text = Self.isValid(path) ? Self.canonical(path) : "" }

        /// The path `path` spells, or nil when it isn't valid.
        public init?(validating path: String) {
            guard Self.isValid(path) else { return nil }
            text = Self.canonical(path)
        }

        internal init(unchecked text: String) { self.text = text }

        /// `a/b/../c` as `a/c`, `./a` as `a`.
        private static func canonical(_ path: String) -> String { path }

        /// Whether `path` is a path: an absolute or relative prim path, optionally with a variant selection, a
        /// property, a target and a relational attribute.
        static func isValid(_ path: String) -> Bool {
            if path.isEmpty || path == "/" || path == "." { return !path.isEmpty }
            // Absolute paths can't climb.
            if path.hasPrefix("/"), path.split(separator: "/").contains("..") { return false }
            // A relative property path: `.name`.
            if path.hasPrefix("."), !path.hasPrefix(".."), !path.hasPrefix("./") {
                return isValid("/A" + path)
            }
            var rest = Substring(path)
            if rest.hasPrefix("/") { rest = rest.dropFirst() }
            // Prim elements, each a name or `..`, with optional variant selections.
            var expectsElement = true
            while let first = rest.first, first != "." || rest.hasPrefix("..") || (expectsElement && rest.hasPrefix(".")) {
                if rest.hasPrefix("..") { rest = rest.dropFirst(2) }
                else if first == "{" {
                    guard let close = rest.firstIndex(of: "}") else { return false }
                    let selection = rest[rest.index(after: rest.startIndex)..<close]
                    let parts = selection.split(separator: "=", omittingEmptySubsequences: false)
                    guard parts.count == 2, USDToken.isValidIdentifier(String(parts[0])),
                          parts[1].isEmpty || parts[1].allSatisfy({ $0 == "_" || $0 == "-" || $0 == "|" || $0.isLetter || $0.isNumber }) else { return false }
                    rest = rest[rest.index(after: close)...]
                    expectsElement = false
                    continue
                } else {
                    let name = rest.prefix { $0 != "/" && $0 != "." && $0 != "{" && $0 != "[" }
                    guard USDToken.isValidIdentifier(String(name)) else { return false }
                    rest = rest.dropFirst(name.count)
                }
                expectsElement = false
                if rest.hasPrefix("/") {
                    rest = rest.dropFirst()
                    expectsElement = true
                    guard !rest.isEmpty else { return false }
                } else if !rest.hasPrefix("{") {
                    break
                }
            }
            if rest.isEmpty { return !expectsElement || path.hasPrefix("/") && path.count == 1 }
            guard rest.hasPrefix(".") else { return false }
            rest = rest.dropFirst()
            let property = rest.prefix { $0 != "[" }
            guard USDToken.isValidIdentifier(String(property), namespaced: true) else { return false }
            rest = rest.dropFirst(property.count)
            if rest.isEmpty { return true }
            guard rest.hasPrefix("["), let close = rest.lastIndex(of: "]") else { return false }
            let target = String(rest[rest.index(after: rest.startIndex)..<close])
            guard isValid(target) else { return false }
            rest = rest[rest.index(after: close)...]
            if rest.isEmpty { return true }
            guard rest.hasPrefix(".") else { return false }
            return USDToken.isValidIdentifier(String(rest.dropFirst()), namespaced: true)
        }
    }
}

extension USDLayer.Path {
    public static let empty = USDLayer.Path(unchecked: "")
    public static let absoluteRoot = USDLayer.Path(unchecked: "/")
}

extension USDLayer.Path {
    /// What a path names.
    public enum Kind: Sendable {
        case empty
        case absoluteRoot
        case prim
        case property
        case primVariantSelection
        case target
        case mapper
        case mapperArgument
        case expression
    }

    public var kind: Kind {
        if text.isEmpty { return .empty }
        if text == "/" { return .absoluteRoot }
        if text.hasSuffix("]") { return .target }
        if propertyStart != nil { return .property }
        if text.hasSuffix("}") { return .primVariantSelection }
        return .prim
    }

    /// Where the property part starts: the `.` before a property name, outside a target.
    private var propertyStart: String.Index? {
        let head = text.firstIndex(of: "[").map { text[..<$0] } ?? text[...]
        var index = head.endIndex
        while index > head.startIndex {
            index = head.index(before: index)
            let character = head[index]
            if character == "/" || character == "}" { return nil }
            if character == "." {
                let before = index > head.startIndex ? head[head.index(before: index)] : "/"
                // `..` and `./` are relative prim elements, not properties.
                if before == "." || before == "/" { return nil }
                let after = head.index(after: index)
                if after < head.endIndex, head[after] == "." || head[after] == "/" { return nil }
                return index
            }
        }
        return nil
    }
}

extension USDLayer.Path {
    /// The path's elements after any leading `/`: prim names (or `..`), `{set=variant}` selections, `.property`
    /// names, `[target]`s.
    var elements: [String] {
        var result: [String] = []
        var rest = Substring(text.hasPrefix("/") ? text.dropFirst() : text[...])
        while let first = rest.first {
            switch first {
            case "/":
                rest = rest.dropFirst()
            case "{":
                let close = rest.firstIndex(of: "}") ?? rest.endIndex
                result.append(String(rest[...close]))
                rest = rest[rest.index(after: close)...]
            case "[":
                var depth = 0
                var end = rest.startIndex
                for index in rest.indices {
                    if rest[index] == "[" { depth += 1 } else if rest[index] == "]" { depth -= 1; if depth == 0 { end = index; break } }
                }
                result.append(String(rest[...end]))
                rest = rest[rest.index(after: end)...]
            case "." where rest.hasPrefix(".."):
                result.append("..")
                rest = rest.dropFirst(2)
            case "." where rest.count == 1 || rest.dropFirst().first == "/":
                rest = rest.dropFirst()
            case ".":
                let name = rest.dropFirst().prefix { $0 != "[" && $0 != "." }
                result.append("." + name)
                rest = rest.dropFirst(1 + name.count)
            default:
                let name = rest.prefix { $0 != "/" && $0 != "." && $0 != "{" && $0 != "[" }
                result.append(String(name))
                rest = rest.dropFirst(name.count)
            }
        }
        return result
    }

    /// The path made of `elements`, absolute or not.
    static func make(_ elements: [String], absolute: Bool) -> USDLayer.Path {
        var text = absolute ? "/" : ""
        var previous: String?
        for element in elements {
            let isPrim = !element.hasPrefix("{") && !element.hasPrefix("[") && !(element.hasPrefix(".") && element != "..")
            if isPrim, let previous, !previous.hasPrefix("{") { text += "/" }
            text += element
            previous = element
        }
        if text.isEmpty { return absolute ? .absoluteRoot : USDLayer.Path(unchecked: ".") }
        return USDLayer.Path(unchecked: text)
    }

    private static func isPrimElement(_ element: String) -> Bool {
        !element.hasPrefix("{") && !element.hasPrefix("[") && !(element.hasPrefix(".") && element != "..")
    }

    public var isAbsolute: Bool { text.hasPrefix("/") }
    public var isRootPrim: Bool { kind == .prim && isAbsolute && elements.count == 1 }
    public var isPrimProperty: Bool { kind == .property && !text.contains("[") }
    public var isNamespacedProperty: Bool { kind == .property && name.string.contains(":") }
    public var isRelationalAttribute: Bool { kind == .property && text.contains("]") }

    /// The last element's name: a prim's or property's; a variant's, or its set's when no variant is selected; empty
    /// for a target.
    public var name: USDToken {
        switch kind {
        case .empty: return USDToken()
        case .absoluteRoot: return USDToken("/")
        case .target: return USDToken()
        default:
            guard let last = elements.last else { return USDToken(text == "." ? "." : "") }
            if last.hasPrefix("{") {
                let parts = last.dropFirst().dropLast().split(separator: "=", omittingEmptySubsequences: false)
                return USDToken(String(parts.count == 2 && !parts[1].isEmpty ? parts[1] : parts[0]))
            }
            return USDToken(last.hasPrefix(".") && last != ".." ? String(last.dropFirst()) : last)
        }
    }

    /// How many elements the path has: prims, variant selections, properties and targets.
    public var depth: Int { elements.count }

    /// A target path's target, or a relational attribute's.
    public var target: USDLayer.Path? {
        guard let element = elements.last(where: { $0.hasPrefix("[") }), kind == .target || isRelationalAttribute else { return nil }
        return USDLayer.Path(unchecked: String(element.dropFirst().dropLast()))
    }

    /// The variant selection a variant selection path ends with.
    public var variantSelection: (set: String, variant: String)? {
        guard kind == .primVariantSelection, let last = elements.last else { return nil }
        let parts = last.dropFirst().dropLast().split(separator: "=", omittingEmptySubsequences: false)
        guard parts.count == 2 else { return nil }
        return (String(parts[0]), String(parts[1]))
    }
}

extension USDLayer.Path {
    public var parent: USDLayer.Path? {
        switch kind {
        case .empty, .absoluteRoot: return nil
        default:
            if text == "." { return USDLayer.Path(unchecked: "..") }
            if !isAbsolute, elements.allSatisfy({ $0 == ".." }) { return USDLayer.Path(unchecked: text + "/..") }
            return Self.make(Array(elements.dropLast()), absolute: isAbsolute)
        }
    }

    /// The prim the path is in: without its trailing properties, targets and variant selections.
    public var primPath: USDLayer.Path {
        guard kind != .absoluteRoot, kind != .empty, text != "." else { return .empty }
        var elements = self.elements
        while let last = elements.last, !Self.isPrimElement(last) { elements.removeLast() }
        return Self.make(elements, absolute: isAbsolute)
    }

    /// The path's ancestors, nearest first, up to but not including the root.
    public var ancestors: [USDLayer.Path] {
        guard text != "." else { return [] }
        var result: [USDLayer.Path] = []
        var current = parent
        while let path = current, path.kind != .absoluteRoot, path.kind != .empty, path.text != "." {
            result.append(path)
            current = path.parent
            if path.text.hasSuffix("..") { break }
        }
        return result
    }
}

extension USDLayer.Path {
    /// The path with a relative path's elements appended.
    public func appending(path newSuffix: USDLayer.Path) -> USDLayer.Path {
        guard !newSuffix.isAbsolute else { return newSuffix }
        if newSuffix.text.isEmpty || newSuffix.text == "." { return self }
        if newSuffix.text.hasPrefix(".") && !newSuffix.text.hasPrefix("..") { return USDLayer.Path(unchecked: text + newSuffix.text) }
        var base = self
        var rest = Substring(newSuffix.text)
        while rest.hasPrefix("..") {
            base = base.parent ?? .empty
            rest = rest.dropFirst(2)
            if rest.hasPrefix("/") { rest = rest.dropFirst() }
        }
        guard !rest.isEmpty else { return base }
        if rest.hasPrefix(".") { return USDLayer.Path(unchecked: base.text + rest) }
        return USDLayer.Path(unchecked: (base.text == "/" ? "" : base.text) + "/" + rest)
    }

    public func appending(child name: USDToken) -> USDLayer.Path {
        if text.hasSuffix("}") { return USDLayer.Path(unchecked: text + name.string) }
        return USDLayer.Path(unchecked: (text == "/" ? "" : text) + "/" + name.string)
    }

    public func appending(property name: USDToken) -> USDLayer.Path { USDLayer.Path(unchecked: text + "." + name.string) }

    public func appending(variantSet: USDToken, variant: USDToken) -> USDLayer.Path {
        USDLayer.Path(unchecked: text + "{" + variantSet.string + "=" + variant.string + "}")
    }

    public func appending(target name: USDLayer.Path) -> USDLayer.Path { USDLayer.Path(unchecked: text + "[" + name.text + "]") }

    public func appending(relationalAttribute name: USDToken) -> USDLayer.Path {
        USDLayer.Path(unchecked: text + "." + name.string)
    }
}

extension USDLayer.Path {
    public func replacing(name newName: USDToken) -> USDLayer.Path {
        switch kind {
        case .prim: return (parent ?? .empty).appending(child: newName)
        case .property: return primPath.appending(property: newName)
        default: return self
        }
    }

    public func replacing(target newTarget: USDLayer.Path) -> USDLayer.Path {
        guard kind == .target, let parent else { return self }
        return parent.appending(target: newTarget)
    }

    public func strippingAllVariantSelections() -> USDLayer.Path {
        guard kind != .empty, kind != .absoluteRoot else { return self }
        return Self.make(elements.filter { !$0.hasPrefix("{") }, absolute: isAbsolute)
    }

    /// A relative path made absolute from `anchor`.
    public func absolute(at anchor: USDLayer.Path) -> USDLayer.Path { isAbsolute ? self : anchor.appending(path: self) }

    /// The path relative to `anchor`.
    public func relative(to anchor: USDLayer.Path) -> USDLayer.Path {
        guard isAbsolute, anchor.isAbsolute else { return self }
        let common = commonPrefix(with: anchor)
        var ups = anchor.depth - common.depth
        var result: [String] = []
        while ups > 0 { result.append(".."); ups -= 1 }
        let remainder = text.dropFirst(common.text == "/" ? 1 : common.text.count)
        let tail = remainder.hasPrefix("/") ? String(remainder.dropFirst()) : String(remainder)
        if tail.hasPrefix(".") { return USDLayer.Path(unchecked: (result.isEmpty ? "" : result.joined(separator: "/")) + tail) }
        if !tail.isEmpty { result.append(tail) }
        return USDLayer.Path(unchecked: result.isEmpty ? "." : result.joined(separator: "/"))
    }

    public func hasPrefix(_ prefix: USDLayer.Path) -> Bool {
        if prefix == self || prefix == .absoluteRoot && isAbsolute { return true }
        guard text.hasPrefix(prefix.text) else { return false }
        let next = text[text.index(text.startIndex, offsetBy: prefix.text.count)]
        return next == "/" || next == "." || next == "{" || next == "["
    }

    public func commonPrefix(with other: USDLayer.Path) -> USDLayer.Path {
        var candidate: USDLayer.Path? = self
        while let path = candidate {
            if other.hasPrefix(path) { return path }
            candidate = path.parent
        }
        return isAbsolute && other.isAbsolute ? .absoluteRoot : .empty
    }
}

extension USDLayer.Path: ExpressibleByStringLiteral {
    public init(stringLiteral: String) { self.init(stringLiteral) }
}

extension USDLayer.Path: ExpressibleByStringInterpolation {}

extension USDLayer.Path: Equatable, Hashable {}

extension USDLayer.Path: Comparable {
    public static func < (lhs: USDLayer.Path, rhs: USDLayer.Path) -> Bool { lhs.text < rhs.text }
}

extension USDLayer.Path: CustomStringConvertible {
    public var description: String { text }
}

extension USDLayer.Path: _USDKeptAsItself { public static var _cppTypeName: String { "SdfPath" } }

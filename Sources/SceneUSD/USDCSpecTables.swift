import SceneFormats

/// Crate prim/property paths and spec records. Values remain encoded in `fieldTables`.
/// Variant, target and mapper path syntax is not supported yet.
/// Layout reference: OpenUSD v26.11 crateFile.cpp, _ReadSpecs/_ReadCompressedPaths.
public struct USDCSpecTables: Sendable {
    public struct Spec: Equatable, Sendable {
        public enum Kind: UInt32, Sendable {
            case attribute = 1, connection, expression, mapper, mapperArgument
            case prim, pseudoRoot, relationship, relationshipTarget, variant, variantSet
        }
        public let path: String
        public let kind: Kind
        /// Offset into the flat, sentinel-terminated field-set index stream.
        public let fieldSetIndex: Int
    }

    /// Sparse on-disk path indices can leave unused slots nil.
    public let paths: [String?]
    public let specs: [Spec]
    public let fieldTables: USDCFieldTables

    public init(_ bytes: [UInt8], maximumCount: Int = 1_000_000) throws(SceneFormatError) {
        let file = try USDCFile(bytes)
        fieldTables = try USDCFieldTables(bytes)
        func section(_ name: String) throws(SceneFormatError) -> USDCBinaryReader {
            guard let section = file.sections.first(where: { $0.name == name }) else {
                throw .malformed("Missing USDC \(name) section", offset: nil)
            }
            return USDCBinaryReader(bytes: bytes[section.range])
        }
        func integers(_ reader: inout USDCBinaryReader, count: Int) throws(SceneFormatError) -> [UInt32] {
            let size = try reader.count64()
            return try USDCIntegerCoding.decode32(reader.read(size), count: count, maximumCount: maximumCount)
        }
        var reader = try section("PATHS")
        let pathCount = try reader.count64(), encodedCount = try reader.count64()
        guard pathCount <= maximumCount, encodedCount <= pathCount else {
            throw .malformed("USDC path count exceeds limit", offset: reader.offset)
        }
        let indices = try integers(&reader, count: encodedCount)
        let elements = try integers(&reader, count: encodedCount).map { Int32(bitPattern: $0) }
        let jumps = try integers(&reader, count: encodedCount).map { Int32(bitPattern: $0) }
        try reader.finish()
        paths = try Self.buildPaths(indices: indices, elements: elements, jumps: jumps,
                                    pathCount: pathCount, tokens: file.tokens)
        reader = try section("SPECS")
        let count = try reader.count64()
        guard count <= maximumCount else { throw .malformed("USDC spec count exceeds limit", offset: reader.offset) }
        let pathIndices = try integers(&reader, count: count)
        let fieldIndices = try integers(&reader, count: count)
        let kinds = try integers(&reader, count: count)
        try reader.finish()
        var specs: [Spec] = []
        var seen: Set<String> = []
        for index in 0..<count {
            let pathIndex = Int(pathIndices[index]), fieldIndex = Int(fieldIndices[index])
            guard paths.indices.contains(pathIndex), let path = paths[pathIndex], seen.insert(path).inserted,
                  let kind = Spec.Kind(rawValue: kinds[index]),
                  fieldTables.fieldSets.indices.contains(fieldIndex) else {
                throw .malformed("Invalid USDC spec reference or kind", offset: nil)
            }
            specs.append(Spec(path: path, kind: kind, fieldSetIndex: fieldIndex))
        }
        self.specs = specs
    }

    /// What a path element names; it decides which elements may follow it.
    private enum PathKind { case prim, property, target }

    static func buildPaths(indices: [UInt32], elements: [Int32], jumps: [Int32], pathCount: Int,
                           tokens: [String], maximumPathBytes: Int = 64 * 1024 * 1024) throws(SceneFormatError) -> [String?] {
        guard pathCount >= 0, indices.count <= pathCount, elements.count == indices.count, jumps.count == indices.count else {
            throw .malformed("Invalid USDC path table sizes", offset: nil)
        }
        func isIdentifier(_ text: Substring) -> Bool {
            guard let first = text.first, first == "_" || first.isLetter else { return false }
            return text.allSatisfy { $0 == "_" || $0.isLetter || $0.isNumber }
        }
        var paths = [String?](repeating: nil, count: pathCount)
        var visited = Set<Int>()
        var names = Set<String>()
        var pending: [(index: Int, parent: String?, kind: PathKind?)] = indices.isEmpty ? [] : [(0, nil, nil)]
        var pathBytes = 0
        while let item = pending.popLast() {
            let index = item.index
            guard indices.indices.contains(index), visited.insert(index).inserted else {
                throw .malformed("Invalid or repeated USDC path jump", offset: nil)
            }
            let destination = Int(indices[index])
            let tokenIndex = Int(Int64(elements[index]).magnitude)
            guard paths.indices.contains(destination), paths[destination] == nil, tokens.indices.contains(tokenIndex) else {
                throw .malformed("Invalid USDC path or token index", offset: nil)
            }
            let path: String
            let kind: PathKind
            if let parent = item.parent, let parentKind = item.kind {
                let token = tokens[tokenIndex]
                if elements[index] < 0 {
                    // A property of a prim, or a relational attribute of a relationship target.
                    let parts = token.split(separator: ":", omittingEmptySubsequences: false)
                    guard parentKind != .property, parent != "/", !parts.isEmpty, parts.allSatisfy(isIdentifier) else {
                        throw .unsupported("USDC non-identifier property path element")
                    }
                    path = parent + "." + token
                    kind = .property
                } else if token.hasPrefix("{") {
                    // A variant selection, "{set=selection}", which prims may then be children of.
                    guard parentKind == .prim, token.hasSuffix("}"), token.utf8.count >= 4 else {
                        throw .malformed("Invalid USDC variant path element", offset: nil)
                    }
                    let body = token.dropFirst().dropLast()
                    let halves = body.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
                    guard halves.count == 2, isIdentifier(halves[0]),
                          halves[1].allSatisfy({ $0 == "_" || $0 == "-" || $0 == "|" || $0.isLetter || $0.isNumber }) else {
                        throw .unsupported("USDC variant path element \(token)")
                    }
                    path = parent + token
                    kind = .prim
                } else if token.hasPrefix("[") {
                    // A relationship target or attribute connection, "[/target/path]".
                    guard parentKind == .property, token.hasSuffix("]"), token.utf8.count >= 4,
                          token.dropFirst().first == "/",
                          !token.dropFirst().dropLast().contains(where: { "[]{} \t\n".contains($0) }) else {
                        throw .malformed("Invalid USDC target path element", offset: nil)
                    }
                    path = parent + token
                    kind = .target
                } else {
                    guard parentKind == .prim, isIdentifier(token[...]) else {
                        throw .unsupported("USDC non-identifier prim path element")
                    }
                    path = parent + (parent == "/" ? "" : "/") + token
                    kind = .prim
                }
            } else {
                guard index == 0 else { throw .malformed("Multiple USDC root paths", offset: nil) }
                path = "/"
                kind = .prim
            }
            guard path.utf8.count <= maximumPathBytes - pathBytes, names.insert(path).inserted else {
                throw .malformed("Duplicate USDC path or path-byte limit exceeded", offset: nil)
            }
            pathBytes += path.utf8.count
            paths[destination] = path
            let jump = Int(jumps[index])
            if jump > 0 {
                guard jump < indices.count - index else { throw .malformed("USDC sibling jump outside table", offset: nil) }
                pending.append((index + jump, item.parent, item.kind))
                pending.append((index + 1, path, kind))
            } else if jump == -1 {
                pending.append((index + 1, path, kind))
            } else if jump == 0 {
                pending.append((index + 1, item.parent, item.kind))
            }
        }
        guard visited.count == indices.count else { throw .malformed("Unreachable USDC path records", offset: nil) }
        return paths
    }
}

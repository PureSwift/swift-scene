import Foundation

/// GLSL functions a `CustomMaterial` runs, by name: what an `MTLLibrary` is to RealityKit's, for the GLSL swift-scene
/// draws with.
///
/// A surface shader is `void name(inout realitykit_surface_parameters params)` and a geometry modifier is
/// `void name(inout realitykit_geometry_parameters params)`. A function takes with it the constants, structs and other
/// functions of the library it names, and the library's preprocessor lines.
public struct ShaderLibrary: Hashable, Sendable {

    /// One top-level declaration of the source, and the name it declares.
    struct Item: Hashable, Sendable {
        var name: String?
        var text: String
        var isPreprocessor: Bool
    }

    /// The library's GLSL.
    public let source: String

    let items: [Item]

    public init(source: String) {
        self.source = source
        items = Self.split(source)
    }

    /// A library of a GLSL file.
    public init(contentsOf url: URL) throws {
        self.init(source: try String(contentsOf: url, encoding: .utf8))
    }

    /// The `.glsl` files in a bundle as one library, as `makeDefaultLibrary()` gives an app's Metal functions.
    public static func makeDefaultLibrary(bundle: Bundle = .main) throws -> ShaderLibrary {
        // Paths, not URLs: swift-corelibs-foundation's urls(forResourcesWithExtension:subdirectory:) gives NSURLs,
        // whose lastPathComponent is optional, where Apple's gives URLs.
        let urls = bundle.paths(forResourcesOfType: "glsl", inDirectory: nil)
            .map { URL(fileURLWithPath: $0) }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
        return ShaderLibrary(source: try urls.map { try String(contentsOf: $0, encoding: .utf8) }.joined(separator: "\n"))
    }

    /// The names of the library's functions.
    public var functionNames: [String] {
        items.filter { !$0.isPreprocessor && $0.text.contains("(") && $0.text.hasSuffix("}") }.compactMap(\.name)
    }

    /// A function's GLSL, with what it uses from the library before it; nil when the library has no such function.
    func function(named name: String) -> String? {
        guard items.contains(where: { $0.name == name && !$0.isPreprocessor }) else { return nil }
        var needed: Set<Int> = []
        var pending = [name]
        while let next = pending.popLast() {
            for (index, item) in items.enumerated() where item.name == next && needed.insert(index).inserted {
                pending += Self.identifiers(in: item.text).filter { $0 != next }
            }
        }
        return items.enumerated()
            .filter { $0.element.isPreprocessor || needed.contains($0.offset) }
            .map(\.element.text)
            .joined(separator: "\n")
    }

    // MARK: Reading GLSL

    /// The source's top-level declarations, in order: preprocessor lines, functions, structs, constants.
    static func split(_ source: String) -> [Item] {
        let text = stripComments(source)
        var items: [Item] = []
        var current = ""
        var depth = 0
        var atLineStart = true
        var index = text.startIndex
        func finish() {
            let trimmed = current.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { items.append(Item(name: declaredName(trimmed), text: trimmed, isPreprocessor: false)) }
            current = ""
        }
        while index < text.endIndex {
            let character = text[index]
            if depth == 0, atLineStart, character == "#" {
                // A preprocessor line, to its end.
                let end = text[index...].firstIndex(of: "\n") ?? text.endIndex
                items.append(Item(name: nil, text: String(text[index..<end]), isPreprocessor: true))
                index = end
                continue
            }
            current.append(character)
            if !character.isWhitespace { atLineStart = false }
            if character == "\n" { atLineStart = true }
            switch character {
            case "{": depth += 1
            case "}":
                depth -= 1
                if depth == 0 {
                    // A struct's closing brace is followed by its semicolon.
                    let rest = text[text.index(after: index)...]
                    if let next = rest.firstIndex(where: { !$0.isWhitespace }), rest[next] == ";" {
                        current += rest[rest.startIndex...next]
                        index = next
                    }
                    finish()
                }
            case ";" where depth == 0: finish()
            default: break
            }
            index = text.index(after: index)
        }
        finish()
        return items
    }

    /// The name a declaration declares: a function's, a struct's, or a constant's.
    static func declaredName(_ declaration: String) -> String? {
        let words = identifiers(in: declaration)
        if let structIndex = words.firstIndex(of: "struct"), structIndex + 1 < words.count {
            return words[structIndex + 1]
        }
        let head = declaration.prefix { $0 != "(" && $0 != "=" && $0 != ";" && $0 != "{" && $0 != "[" }
        return identifiers(in: String(head)).last
    }

    /// The identifiers in some GLSL, in order.
    static func identifiers(in text: String) -> [String] {
        var words: [String] = []
        var word = ""
        for character in text {
            if character.isLetter || character == "_" || (character.isNumber && !word.isEmpty) {
                word.append(character)
            } else if !word.isEmpty {
                words.append(word)
                word = ""
            }
        }
        if !word.isEmpty { words.append(word) }
        return words
    }

    /// The source without its comments.
    static func stripComments(_ source: String) -> String {
        var result = ""
        var index = source.startIndex
        while index < source.endIndex {
            let rest = source[index...]
            if rest.hasPrefix("//") {
                index = rest.firstIndex(of: "\n") ?? source.endIndex
            } else if rest.hasPrefix("/*") {
                let body = source[source.index(index, offsetBy: 2)...]
                index = body.range(of: "*/").map(\.upperBound) ?? source.endIndex
                result.append(" ")
            } else {
                result.append(source[index])
                index = source.index(after: index)
            }
        }
        return result
    }
}

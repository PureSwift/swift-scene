/// A GLSL shader stage in Metal's language, and what it takes.
///
/// The stage becomes a struct: its uniforms, inputs, outputs and globals are members and its functions methods, which
/// find them by name as GLSL's do, and an entry function makes one, runs its `main` and gives its outputs.
struct MetalShaderSource {

    enum Stage {
        case vertex
        case fragment
    }

    /// A uniform, or a member of one that's a struct, by its GLSL name.
    struct Uniform: Equatable {
        /// `u_model`, or `scn_frame.time`.
        var name: String
        var type: String
        /// How many, in an array; 1 for one alone.
        var count: Int
        var offset: Int
    }

    /// Where the entry function takes what isn't a vertex's own: buffers below are vertex streams.
    static let uniformBuffer = 16
    static let firstBlockBuffer = 17
    static let frameBuffer = 30

    static let entryPoint = "shaderMain"
    /// How many sampler places a stage that calls compiled functions keeps for its own textures, shared among them, of
    /// the sixteen a stage may have: the rest are for the functions' own.
    static let sharedSamplers = 8
    /// How many textures' places in the shared ones follow the frame's numbers in its buffer.
    static let sharedSamplerPlaces = 32

    var source = ""
    var uniforms: [Uniform] = []
    var uniformSize = 0
    /// Uniform blocks by name, each in the buffer after the last's.
    var blocks: [String] = []
    /// Samplers by name, each the texture and sampler of its place.
    var samplers: [String] = []
    /// A vertex stage's inputs, each the attribute of its place.
    var attributes: [String] = []
    /// Samplers whose textures are given again as halves, after the samplers' own, for compiled functions that read those.
    var halves: [String] = []
    /// Compiled functions the stage calls, by their names in `MetalShaderFunctions`, to be linked with it.
    var functions: [String] = []
    /// Whether its textures are read through shared sampler places, picked for each draw, rather than one each.
    var sharesSamplers: Bool { !functions.isEmpty }
}

struct GLSLTranslator {

    private typealias Shader = MetalShaderSource

    private let stage: MetalShaderSource.Stage
    private let tokens: [GLSLToken]
    private var index = 0

    /// A variable at the shader's top level.
    private struct Variable {
        var type: String
        var name: String
        /// The numbers in its brackets; nil for one that isn't an array.
        var size: [GLSLToken]?
        var value: [GLSLToken] = []
        var line = 0
    }
    private struct Structure {
        var name: String
        var members: [Variable]
        var line: Int
    }
    private enum Item {
        case structure(Structure)
        case global(Variable, isConstant: Bool)
        case function(type: String, name: GLSLToken, parameters: [[GLSLToken]], body: [GLSLToken])
    }

    private var items: [Item] = []
    private var structures: [String: Structure] = [:]
    private var memberNames: Set<String> = []
    private var uniforms: [Variable] = []
    private var blocks: [(name: String, members: [Variable])] = []
    private var samplers: [Variable] = []
    private var inputs: [(variable: Variable, isFlat: Bool)] = []
    private var outputs: [(variable: Variable, isFlat: Bool)] = []
    /// What uniforms are written as.
    private var places: [String: String] = [:]
    /// Every name in the functions `main` comes to, and in globals' values.
    private var used: Set<String> = []
    /// Uniforms that are structs of samplers, and each one's samplers' places among `samplers`.
    private var samplerStructures: [(variable: Variable, samplers: [Int])] = []
    /// Samplers read through `scene_metal_half`.
    private var halves: [String] = []
    /// Compiled functions a `#pragma scene_metal` line names: whether a surface's or a geometry's, where it's kept, and its name.
    private var functions: [(kind: String, id: String, name: String)] = []

    static func translate(_ source: String, stage: MetalShaderSource.Stage) throws(GLSLError) -> MetalShaderSource {
        var translator = GLSLTranslator(stage: stage, tokens: try GLSLPreprocessor.tokens(of: source))
        for line in source.split(separator: "\n") where line.contains("#pragma") {
            let words = line.split(whereSeparator: { $0 == " " || $0 == "\t" || $0 == "\r" }).map(String.init)
            guard words.count == 5, words[0] == "#pragma", words[1] == "scene_metal", words[2] == "surface" || words[2] == "geometry",
                  !translator.functions.contains(where: { $0.id == words[3] }) else { continue }
            translator.functions.append((words[2], words[3], words[4]))
        }
        try translator.parse()
        return try translator.write()
    }

    private init(stage: MetalShaderSource.Stage, tokens: [GLSLToken]) {
        self.stage = stage
        self.tokens = tokens
    }

    // MARK: Reading

    private static let types: [String: String] = [
        "float": "float", "int": "int", "uint": "uint", "bool": "bool", "void": "void",
        "vec2": "float2", "vec3": "float3", "vec4": "float4", "ivec2": "int2", "ivec3": "int3", "ivec4": "int4",
        "uvec2": "uint2", "uvec3": "uint3", "uvec4": "uint4", "bvec2": "bool2", "bvec3": "bool3", "bvec4": "bool4",
        "mat2": "float2x2", "mat3": "float3x3", "mat4": "float4x4", "mat2x2": "float2x2", "mat3x3": "float3x3", "mat4x4": "float4x4",
        "mat2x3": "float2x3", "mat2x4": "float2x4", "mat3x2": "float3x2", "mat3x4": "float3x4", "mat4x2": "float4x2", "mat4x3": "float4x3",
        "sampler2D": "_sampler2D", "sampler2DShadow": "_sampler2DShadow",
    ]

    /// A type's size and alignment in a Metal buffer.
    private static let layouts: [String: (size: Int, alignment: Int)] = [
        "float": (4, 4), "int": (4, 4), "uint": (4, 4), "bool": (4, 4),
        "vec2": (8, 8), "vec3": (16, 16), "vec4": (16, 16), "ivec2": (8, 8), "ivec3": (16, 16), "ivec4": (16, 16),
        "uvec2": (8, 8), "uvec3": (16, 16), "uvec4": (16, 16),
        "mat2": (16, 8), "mat3": (48, 16), "mat4": (64, 16), "mat2x2": (16, 8), "mat3x3": (48, 16), "mat4x4": (64, 16),
        "mat3x4": (48, 16), "mat4x3": (64, 16),
    ]

    private static let ignored: Set<String> = [
        "highp", "mediump", "lowp", "smooth", "centroid", "noperspective", "invariant", "precise",
    ]

    /// Names GLSL lets a shader use that Metal's language keeps for itself.
    private static let reserved: Set<String> = [
        "alignas", "alignof", "and", "and_eq", "asm", "auto", "bitand", "bitor", "catch", "char", "class", "compl", "constexpr",
        "constant", "decltype", "delete", "device", "double", "enum", "explicit", "export", "extern", "fragment", "friend", "goto",
        "half", "half2", "half3", "half4", "float2", "float3", "float4", "int2", "int3", "int4", "uint2", "uint3", "uint4",
        "bool2", "bool3", "bool4", "short", "ushort", "uchar", "inline", "kernel", "long", "mutable", "namespace", "new", "noexcept",
        "nullptr", "operator", "or", "or_eq", "private", "protected", "public", "register", "sampler", "short", "signed", "size_t",
        "sizeof", "static", "template", "texture2d", "depth2d", "this", "thread", "threadgroup", "throw", "try", "typedef", "typeid", "typename",
        "union", "unsigned", "using", "vec", "vertex", "virtual", "volatile", "wchar_t", "xor", "xor_eq", "array", "metal", "ray_data",
        "object_data", "patch", "intersection", "visible", "stitchable", "mesh", "object", "bfloat", "M_PI_F", "INFINITY", "NAN",
    ]

    private static func safe(_ name: String) -> String { reserved.contains(name) ? "_r_" + name : name }

    private func failure(_ message: String) -> GLSLError {
        GLSLError(line: index < tokens.count ? tokens[index].line : tokens.last?.line ?? 0, message: message)
    }

    private mutating func next(_ expected: String? = nil) throws(GLSLError) -> GLSLToken {
        guard index < tokens.count else { throw failure("the shader ends early") }
        let token = tokens[index]
        if let expected, token.text != expected { throw failure("'\(token.text)' : syntax error, expected '\(expected)'") }
        index += 1
        return token
    }

    private func peek(_ ahead: Int = 0) -> String { index + ahead < tokens.count ? tokens[index + ahead].text : "" }

    /// The tokens inside a bracket that's just been opened, past whose end it moves.
    private mutating func inside(_ opening: String, _ closing: String) throws(GLSLError) -> [GLSLToken] {
        let start = index
        var depth = 1
        while index < tokens.count {
            if tokens[index].text == opening { depth += 1 }
            if tokens[index].text == closing {
                depth -= 1
                if depth == 0 {
                    index += 1
                    return Array(tokens[start..<(index - 1)])
                }
            }
            index += 1
        }
        throw failure("'\(opening)' without '\(closing)'")
    }

    /// Names after a type, to the `;` that ends them: `a, b[3] = …`.
    private mutating func variables(of type: String) throws(GLSLError) -> [Variable] {
        var result: [Variable] = []
        var typeSize: [GLSLToken]?
        if peek() == "[" {
            _ = try next()
            typeSize = try inside("[", "]")
        }
        while true {
            let name = try next()
            guard name.kind == .name else { throw failure("'\(name.text)' : syntax error, expected a name") }
            var variable = Variable(type: type, name: name.text, size: typeSize, line: name.line)
            if peek() == "[" {
                _ = try next()
                variable.size = try inside("[", "]")
            }
            if peek() == "=" {
                _ = try next()
                var depth = 0
                while depth > 0 || (peek() != "," && peek() != ";") {
                    let token = try next()
                    if ["(", "[", "{"].contains(token.text) { depth += 1 }
                    if [")", "]", "}"].contains(token.text) { depth -= 1 }
                    variable.value.append(token)
                }
            }
            result.append(variable)
            if peek() == "," {
                _ = try next()
                continue
            }
            _ = try next(";")
            return result
        }
    }

    private mutating func members() throws(GLSLError) -> [Variable] {
        _ = try next("{")
        var result: [Variable] = []
        while peek() != "}" {
            while Self.ignored.contains(peek()) { index += 1 }
            let type = try next().text
            result += try variables(of: type)
        }
        _ = try next("}")
        return result
    }

    private mutating func parse() throws(GLSLError) {
        while index < tokens.count {
            var qualifiers: Set<String> = []
            while true {
                let text = peek()
                if text == "layout" {
                    index += 1
                    _ = try next("(")
                    _ = try inside("(", ")")
                } else if ["uniform", "in", "out", "const", "flat"].contains(text) || Self.ignored.contains(text) {
                    qualifiers.insert(text)
                    index += 1
                } else { break }
            }
            guard index < tokens.count else { return }
            switch peek() {
            case ";":
                index += 1
                continue
            case "precision":
                while try next().text != ";" {}
                continue
            case "struct":
                index += 1
                let name = try next()
                let structure = Structure(name: name.text, members: try members(), line: name.line)
                structures[name.text] = structure
                memberNames.formUnion(structure.members.map(\.name))
                items.append(.structure(structure))
                if peek() == ";" { index += 1 } else { try declare(variables(of: name.text), qualifiers) }
                continue
            default:
                break
            }
            let type = try next()
            guard type.kind == .name else { throw failure("'\(type.text)' : syntax error") }
            if qualifiers.contains("uniform"), peek() == "{" {
                blocks.append((type.text, try members()))
                _ = try next(";")
                continue
            }
            guard Self.types[type.text] != nil || structures[type.text] != nil else {
                index -= 1
                throw failure("'\(type.text)' : undeclared type")
            }
            if peek(1) == "(" {
                let name = try next()
                _ = try next("(")
                let parameters = try Self.split(inside("(", ")"))
                // One declared before it's written: methods needn't be.
                if peek() == ";" {
                    index += 1
                    continue
                }
                _ = try next("{")
                let body = try inside("{", "}")
                items.append(.function(type: type.text, name: name, parameters: parameters, body: body))
                continue
            }
            try declare(variables(of: type.text), qualifiers)
        }
    }

    private mutating func declare(_ variables: [Variable], _ qualifiers: Set<String>) throws(GLSLError) {
        for variable in variables {
            if qualifiers.contains("uniform") {
                if variable.type.hasPrefix("sampler") { samplers.append(variable) } else { uniforms.append(variable) }
            } else if qualifiers.contains("in") {
                inputs.append((variable, qualifiers.contains("flat")))
            } else if qualifiers.contains("out") {
                outputs.append((variable, qualifiers.contains("flat")))
            } else {
                items.append(.global(variable, isConstant: qualifiers.contains("const")))
            }
        }
    }

    /// What's between a call's or a declaration's commas.
    private static func split(_ tokens: [GLSLToken]) -> [[GLSLToken]] {
        var result: [[GLSLToken]] = [[]], depth = 0
        for token in tokens {
            if ["(", "[", "{"].contains(token.text) { depth += 1 }
            if [")", "]", "}"].contains(token.text) { depth -= 1 }
            if token.text == ",", depth == 0 { result.append([]) } else { result[result.count - 1].append(token) }
        }
        return result.count == 1 && (result[0].isEmpty || result[0].map(\.text) == ["void"]) ? [] : result
    }

    // MARK: Writing

    /// Text that keeps to GLSL's lines, for a compiler's errors to name them.
    private struct Writer {
        var text = ""
        /// What the function being written returns when it's given up on.
        var nothing = ""
        /// Nowhere yet, so the first line is named.
        var line = -10

        mutating func go(to wanted: Int) {
            guard wanted != line else { return }
            if wanted > line, wanted - line < 4 {
                text += String(repeating: "\n", count: wanted - line)
            } else {
                text += "\n#line \(wanted)\n"
            }
            line = wanted
        }

        mutating func add(_ code: String) { text += code + " " }
    }

    /// Puts each `==` and `!=`, with what's on its sides, in `_isAll()` or `_isAny()`: GLSL compares vectors whole.
    private static func comparingWhole(_ tokens: [GLSLToken]) -> [GLSLToken] {
        guard tokens.contains(where: { $0.text == "==" || $0.text == "!=" }) else { return tokens }
        let ends: Set<String> = [",", ";", "?", ":", "&&", "||", "^^", "&", "|", "^", "==", "!=", "=", "+=", "-=", "*=", "/=", "%=", "&=", "|=", "^=", "<<=", ">>=",
                                 "return", "else", "do", "{", "}"]
        let opening: Set<String> = ["(", "["], closing: Set<String> = [")", "]"]
        var before: [Int: [GLSLToken]] = [:], after: [Int: Int] = [:]
        for (index, token) in tokens.enumerated() where token.text == "==" || token.text == "!=" {
            var first = index, last = index, depth = 0
            while first > 0 {
                let text = tokens[first - 1].text
                if closing.contains(text) { depth += 1 }
                if opening.contains(text) { depth -= 1 }
                if depth < 0 || (depth == 0 && ends.contains(text)) { break }
                first -= 1
            }
            depth = 0
            while last + 1 < tokens.count {
                let text = tokens[last + 1].text
                if opening.contains(text) { depth += 1 }
                if closing.contains(text) { depth -= 1 }
                if depth < 0 || (depth == 0 && ends.contains(text)) { break }
                last += 1
            }
            var name = tokens[first], bracket = tokens[first]
            name.kind = .name
            name.text = token.text == "==" ? "_isAll" : "_isAny"
            bracket.kind = .mark
            bracket.text = "("
            // One that has others in its brackets goes round them.
            before[first] = [name, bracket] + (before[first] ?? [])
            after[last, default: 0] += 1
        }
        var result: [GLSLToken] = []
        result.reserveCapacity(tokens.count + before.count * 3)
        for (index, token) in tokens.enumerated() {
            result += before[index] ?? []
            result.append(token)
            for _ in 0..<(after[index] ?? 0) {
                var bracket = token
                bracket.kind = .mark
                bracket.text = ")"
                result.append(bracket)
            }
        }
        return result
    }

    private func write(_ given: [GLSLToken], isWithin: Bool = false, to writer: inout Writer) throws(GLSLError) {
        // What's within brackets has been seen to with what they're in.
        let tokens = isWithin ? given : Self.comparingWhole(given)
        var index = 0
        /// Where the bracket opened at a place closes.
        func end(_ start: Int, _ opening: String, _ closing: String) throws(GLSLError) -> Int {
            var depth = 0
            for place in start..<tokens.count {
                if tokens[place].text == opening { depth += 1 }
                if tokens[place].text == closing { depth -= 1 }
                if depth == 0 { return place }
            }
            throw GLSLError(line: tokens[start].line, message: "'\(opening)' without '\(closing)'")
        }
        while index < tokens.count {
            let token = tokens[index]
            if token.line > writer.line { writer.go(to: token.line) }
            let following = index + 1 < tokens.count ? tokens[index + 1].text : ""
            let isMember = index > 0 && tokens[index - 1].text == "."
            index += 1
            guard token.kind == .name else {
                if token.kind == .number {
                    writer.add(token.text.lowercased().hasSuffix("lf") ? String(token.text.dropLast(2)) : token.text)
                } else {
                    // Exclusive or, of truths.
                    writer.add(token.text == "^^" ? "!=" : token.text)
                }
                continue
            }
            let name = token.text
            if isMember {
                // Metal has no s, t, p and q.
                if !memberNames.contains(name), name.count <= 4, name.allSatisfy({ "stpq".contains($0) }) {
                    writer.add(String(name.map { ["s": "x", "t": "y", "p": "z", "q": "w"][$0]! }))
                } else {
                    writer.add(Self.safe(name))
                }
                continue
            }
            if Self.ignored.contains(name) { continue }
            let isStructure = structures[name] != nil
            if let type = Self.types[name] ?? (isStructure ? Self.safe(name) : nil) {
                if following == "[" {
                    let close = try end(index, "[", "]")
                    if close + 1 < tokens.count, tokens[close + 1].text == "(" {
                        // An array made of its elements.
                        let last = try end(close + 1, "(", ")")
                        writer.add("{")
                        try write(Array(tokens[(close + 2)..<last]), isWithin: true, to: &writer)
                        writer.add("}")
                        index = last + 1
                    } else if close + 1 < tokens.count, tokens[close + 1].kind == .name {
                        // The size before the name goes after it.
                        writer.add(type + " " + Self.safe(tokens[close + 1].text) + " [")
                        try write(Array(tokens[(index + 1)..<close]), isWithin: true, to: &writer)
                        writer.add("]")
                        index = close + 2
                    } else {
                        writer.add(type)
                    }
                } else if following == "(", isStructure {
                    let last = try end(index, "(", ")")
                    writer.add(type + " {")
                    try write(Array(tokens[(index + 1)..<last]), isWithin: true, to: &writer)
                    writer.add("}")
                    index = last + 1
                } else if following == "(", name != "void", type.last?.isNumber == true {
                    writer.add("_" + name.replacing("mat2x2", with: "mat2").replacing("mat3x3", with: "mat3").replacing("mat4x4", with: "mat4"))
                } else {
                    writer.add(type)
                }
                continue
            }
            switch name {
            // GLSL's ends the shader, where Metal's goes on; and with two of them to go on from, Metal draws zeros.
            case "discard":
                writer.add("{ discard_fragment(); return \(writer.nothing); }")
                if following == ";" { index += 1 }
            case "main": writer.add("_main")
            // A sampler's texture as halves, which RealityKit's functions give a compiled shader.
            case "scene_metal_half" where following == "(" && index + 2 < tokens.count && tokens[index + 2].text == ")":
                writer.add("_h_" + tokens[index + 1].text)
                index += 3
            // A picture drawn from the bottom row up, as OpenGL's are, or from the top down.
            case "dFdy": writer.add("_up * dfdy")
            case "dFdx": writer.add("dfdx")
            case "texture", "texture2D", "textureLod", "texture2DLod", "textureLodEXT", "textureGrad", "textureSize", "texelFetch",
                 "textureOffset", "textureProj", "texture2DProj":
                writer.add(following == "(" ? "_" + name.replacing("texture2D", with: "texture").replacing("LodEXT", with: "Lod") : Self.safe(name))
            default: writer.add(places[name] ?? Self.safe(name))
            }
        }
    }

    /// Where a struct's members are in a buffer, one after another, and how much room they take.
    private func layout(_ members: [Variable], prefix: String, from start: Int, into uniforms: inout [MetalShaderSource.Uniform]) throws(GLSLError)
        -> (end: Int, alignment: Int) {
        var offset = start, most = 4
        for member in members {
            var count = 1
            if let size = member.size {
                guard let number = GLSLPreprocessor.number(size), number > 0 else {
                    throw GLSLError(line: member.line, message: "'\(member.name)' : array size must be a number")
                }
                count = number
            }
            func place(_ alignment: Int) {
                offset = (offset + alignment - 1) / alignment * alignment
                most = max(most, alignment)
            }
            if let layout = Self.layouts[member.type] {
                place(layout.alignment)
                uniforms.append(.init(name: prefix + member.name, type: member.type, count: count, offset: offset))
                offset += layout.size * count
            } else if let structure = structures[member.type] {
                var unused: [MetalShaderSource.Uniform] = []
                let (size, alignment) = try layout(structure.members, prefix: "", from: 0, into: &unused)
                let stride = (size + alignment - 1) / alignment * alignment
                place(alignment)
                for element in 0..<count {
                    let name = prefix + member.name + (member.size == nil ? "" : "[\(element)]") + "."
                    _ = try layout(structure.members, prefix: name, from: offset + stride * element, into: &uniforms)
                }
                offset += stride * count
            } else {
                throw GLSLError(line: member.line, message: "'\(member.type)' : type can't be a uniform's")
            }
        }
        return (offset, most)
    }

    private func declaration(_ variable: Variable, isUniform: Bool = false) throws(GLSLError) -> String {
        // A uniform bool is set as a number.
        let type = isUniform && variable.type == "bool" ? "int" : Self.types[variable.type] ?? Self.safe(variable.type)
        var size = ""
        if let tokens = variable.size {
            var writer = Writer()
            writer.line = .max
            try write(tokens, to: &writer)
            size = "[" + writer.text + "]"
        }
        return type + " " + Self.safe(variable.name) + size
    }

    /// Finds what `main` comes to, leaving out the functions it doesn't: Metal counts every sampler that's declared
    /// against the few a shader may have, where OpenGL counts those that are read.
    private mutating func findUsed() {
        func names(_ tokens: [GLSLToken]) -> Set<String> { Set(tokens.lazy.filter { $0.kind == .name }.map(\.text)) }
        var functions: [String: Set<String>] = [:]
        for item in items {
            switch item {
            case .function(_, let name, let parameters, let body): functions[name.text, default: []].formUnion(names(body + parameters.joined()))
            case .global(let variable, _): used.formUnion(names(variable.value + (variable.size ?? [])))
            case .structure: break
            }
        }
        var waiting = Array(used) + ["main"], reached: Set<String> = []
        while let name = waiting.popLast() {
            guard let body = functions[name], reached.insert(name).inserted else { continue }
            waiting += body.subtracting(used)
            used.formUnion(body)
        }
        items.removeAll { if case .function(_, let name, _, _) = $0 { !reached.contains(name.text) } else { false } }
    }

    /// Takes samplers out of the uniforms that are structs of them, as `materials.base`: each has a place of its own.
    private mutating func gatherSamplers() {
        samplers.removeAll { !used.contains($0.name) }
        for uniform in uniforms where used.contains(uniform.name) && uniform.size == nil {
            guard let structure = structures[uniform.type], !structure.members.isEmpty,
                  structure.members.allSatisfy({ $0.type.hasPrefix("sampler") && $0.size == nil }) else { continue }
            // Those read by name; or all of them, where the struct's handed on whole.
            var read: Set<String> = [], isWhole = false
            for case .function(_, _, _, let body) in items {
                for (index, token) in body.enumerated() where token.text == uniform.name && (index == 0 || body[index - 1].text != ".") {
                    if index + 2 < body.count, body[index + 1].text == "." { read.insert(body[index + 2].text) } else { isWhole = true }
                }
            }
            if isWhole { read = Set(structure.members.map(\.name)) }
            var places: [Int] = []
            for member in structure.members {
                guard read.contains(member.name) else {
                    // It has to have something: what's there already will do, as it isn't read.
                    places.append(-1)
                    continue
                }
                places.append(samplers.count)
                samplers.append(Variable(type: member.type, name: uniform.name + "." + member.name, line: uniform.line))
            }
            samplerStructures.append((uniform, places.map { place in place >= 0 ? place : places.first { $0 >= 0 } ?? 0 }))
        }
        uniforms.removeAll { uniform in samplerStructures.contains { $0.variable.name == uniform.name } }
        for case .function(_, _, _, let body) in items {
            for index in body.indices.dropLast(3) where body[index].text == "scene_metal_half" && body[index + 1].text == "(" {
                let name = body[index + 2].text
                if samplers.contains(where: { $0.name == name }), !halves.contains(name) { halves.append(name) }
            }
        }
    }

    private mutating func write() throws(GLSLError) -> MetalShaderSource {
        var shader = MetalShaderSource()
        findUsed()
        gatherSamplers()
        // As a linker drops them, what isn't read isn't there.
        uniforms.removeAll { !used.contains($0.name) }
        blocks.removeAll { !$0.members.contains { used.contains($0.name) } }
        for uniform in uniforms { places[uniform.name] = "_u." + Self.safe(uniform.name) }
        for (number, block) in blocks.enumerated() {
            for member in block.members { places[member.name] = "_b\(number)." + Self.safe(member.name) }
        }
        let (size, _) = try layout(uniforms, prefix: "", from: 0, into: &shader.uniforms)
        shader.uniformSize = (size + 15) / 16 * 16
        shader.blocks = blocks.map(\.name)
        shader.samplers = samplers.map(\.name)
        shader.halves = halves
        shader.functions = functions.map(\.id)
        let isVertex = stage == .vertex
        let sharesSamplers = shader.sharesSamplers
        /// The sampler a texture is read through: its own, or the shared one a draw picks for it.
        func samplerPlace(_ number: Int) -> String {
            sharesSamplers ? "_s[_whole.places[\(min(number, Shader.sharedSamplerPlaces - 1))]]" : "_s\(number)"
        }

        var body = Writer()
        body.add("struct _Shader {")
        for item in items {
            switch item {
            case .structure(let structure):
                body.go(to: structure.line)
                body.add("struct " + Self.safe(structure.name) + " {")
                for member in structure.members { body.add(try declaration(member) + ";") }
                body.add("};")
            case .global(let variable, let isConstant):
                body.go(to: variable.line)
                // An array may be sized by a whole number, which must be known beforehand.
                body.add((isConstant && variable.type == "int" && variable.size == nil ? "static constexpr constant " : "") + (try declaration(variable)))
                if !variable.value.isEmpty {
                    body.add("=")
                    try write(variable.value, to: &body)
                }
                body.add(";")
            case .function(let type, let name, let parameters, let code):
                body.go(to: name.line)
                var templates: [String] = [], list: [String] = []
                for (number, parameter) in parameters.enumerated() {
                    var words = parameter.filter { !Self.ignored.contains($0.text) && $0.text != "const" }
                    let isChanged = words.first?.text == "out" || words.first?.text == "inout"
                    if isChanged || words.first?.text == "in" { words.removeFirst() }
                    guard let typeName = words.first?.text, let type = Self.types[typeName] ?? (structures[typeName] == nil ? nil : Self.safe(typeName)) else {
                        throw GLSLError(line: name.line, message: "'\(name.text)' : a parameter's type isn't known")
                    }
                    words.removeFirst()
                    let named = words.first { $0.kind == .name }.map { Self.safe($0.text) } ?? ""
                    if let open = words.firstIndex(where: { $0.text == "[" }), let close = words.lastIndex(where: { $0.text == "]" }) {
                        if isChanged {
                            var size = Writer()
                            size.line = .max
                            try write(Array(words[(open + 1)..<close]), to: &size)
                            list.append("thread \(type) (&\(named))[\(size.text)]")
                        } else {
                            // One that's only read may be a uniform or a variable, which are in different memory.
                            templates.append("typename _T\(number)")
                            list.append("_T\(number) \(named)")
                        }
                    } else {
                        list.append((isChanged ? "thread \(type) &" : type + " ") + named)
                    }
                }
                if !templates.isEmpty { body.add("template <" + templates.joined(separator: ", ") + ">") }
                body.add((Self.types[type] ?? Self.safe(type)) + " " + (name.text == "main" ? "_main" : Self.safe(name.text))
                         + "(" + list.joined(separator: ", ") + ") {")
                body.nothing = type == "void" ? "" : "{}"
                try write(code, to: &body)
                body.add("}")
            }
        }

        // What the struct is made with, and the entry function takes.
        var members = "", taken: [String] = [], given: [String] = [], setters: [String] = [], entry: [String] = [], before = "", after = ""
        func take(_ type: String, _ name: String, _ value: String) {
            members += type + name + ";\n"
            taken.append(type + name + "_")
            setters.append("\(name)(\(name)_)")
            given.append(value)
        }
        members += "float _up = 1.0;\n"
        if !uniforms.isEmpty {
            members += "struct _Uniforms {\n"
            for uniform in uniforms { members += try declaration(uniform, isUniform: true) + ";\n" }
            members += "};\n"
            take("constant _Uniforms &", "_u", "_u")
            entry.append("constant _Shader::_Uniforms &_u [[buffer(\(Shader.uniformBuffer))]]")
        }
        for (number, block) in blocks.enumerated() {
            members += "struct _Block\(number) {\n"
            for member in block.members { members += try declaration(member, isUniform: true) + ";\n" }
            members += "};\n"
            take("constant _Block\(number) &", "_b\(number)", "_b\(number)")
            entry.append("constant _Shader::_Block\(number) &_b\(number) [[buffer(\(Shader.firstBlockBuffer + number))]]")
        }
        for (number, sampler) in samplers.enumerated() {
            if !sampler.name.contains(".") {
                take((Self.types[sampler.type] ?? "_sampler2D") + " ", Self.safe(sampler.name), "{ _t\(number), \(samplerPlace(number)) }")
            }
            entry.append((sampler.type == "sampler2DShadow" ? "depth2d<float>" : "texture2d<float>") + " _t\(number) [[texture(\(number))]]")
            if !sharesSamplers { entry.append("sampler _s\(number) [[sampler(\(number))]]") }
        }
        if sharesSamplers, !samplers.isEmpty { entry.append("array<sampler, \(Shader.sharedSamplers)> _s [[sampler(0)]]") }
        for (number, name) in halves.enumerated() {
            let place = samplers.count + number
            take("texture2d<half> ", "_h_" + name, "_t\(place)")
            entry.append("texture2d<half> _t\(place) [[texture(\(place))]]")
        }
        for structure in samplerStructures {
            take(Self.safe(structure.variable.type) + " ", Self.safe(structure.variable.name),
                 "{ " + structure.samplers.map { "{ _t\($0), \(samplerPlace($0)) }" }.joined(separator: ", ") + " }")
        }
        var structs = ""
        if sharesSamplers {
            structs += "struct _Frame { float4 frame; int places[\(Shader.sharedSamplerPlaces)]; };\n"
            entry.append("constant _Frame &_whole [[buffer(\(Shader.frameBuffer))]]")
        } else {
            entry.append("constant float4 &_frame [[buffer(\(Shader.frameBuffer))]]")
        }
        func builtin(_ name: String, _ type: String, _ attribute: String, _ value: String) {
            guard used.contains(name) else { return }
            members += "\(type) \(name);\n"
            entry.append("\(attribute)")
            before += "_shader.\(name) = \(value);\n"
        }
        for (variable, _) in inputs + outputs where variable.size != nil || variable.type.hasPrefix("mat") {
            throw GLSLError(line: variable.line, message: "'\(variable.name)' : arrays and matrices can't go between stages")
        }
        let read = inputs.map(\.variable).filter { used.contains($0.name) }
        for variable in read {
            members += try declaration(variable) + ";\n"
            before += "_shader.\(Self.safe(variable.name)) = _in.\(Self.safe(variable.name));\n"
        }
        for (variable, _) in outputs { members += try declaration(variable) + ";\n" }
        if !read.isEmpty {
            structs += "struct _In {\n"
            for (number, variable) in read.enumerated() {
                let isFlat = inputs.contains { $0.variable.name == variable.name && $0.isFlat }
                structs += try declaration(variable) + (isVertex ? " [[attribute(\(number))]];\n" : " [[user(\(variable.name))\(isFlat ? ", flat" : "")]];\n")
            }
            structs += "};\n"
            entry.insert("_In _in [[stage_in]]", at: 0)
        }
        if isVertex {
            shader.attributes = read.map(\.name)
            builtin("gl_VertexID", "int", "uint _vertex [[vertex_id]]", "int(_vertex)")
            builtin("gl_InstanceID", "int", "uint _instance [[instance_id]]", "int(_instance)")
            members += "float4 gl_Position;\nfloat gl_PointSize = 1.0;\n"
            structs += "struct _Out {\nfloat4 _position [[position, invariant]];\nfloat _size [[point_size]];\n"
            for (variable, isFlat) in outputs {
                structs += try declaration(variable) + " [[user(\(variable.name))\(isFlat ? ", flat" : "")]];\n"
                after += "_out.\(Self.safe(variable.name)) = _shader.\(Self.safe(variable.name));\n"
            }
            structs += "};\n"
            // OpenGL's depth is -1…1 before it's divided, and Metal's 0…1.
            after += """
                float4 _p = _shader.gl_Position;
                _out._position = float4(_p.x, _p.y * -_frame.x, (_p.z + _p.w) * 0.5, _p.w);
                _out._size = _shader.gl_PointSize;

                """
        } else {
            if used.contains("gl_FragCoord") || used.contains("gl_FrontFacing") {
                builtin("gl_FragCoord", "float4", "float4 _place [[position]]",
                        "float4(_place.x, _frame.x > 0.0 ? _place.y : _frame.y - _place.y, _place.zw)")
                builtin("gl_FrontFacing", "bool", "bool _isFront [[front_facing]]", "_isFront")
            }
            before += "_shader._up = _frame.x;\n"
            if !outputs.isEmpty {
                structs += "struct _Out {\n"
                for (number, output) in outputs.enumerated() {
                    structs += try declaration(output.variable) + " [[color(\(number))]];\n"
                    after += "_out.\(Self.safe(output.variable.name)) = _shader.\(Self.safe(output.variable.name));\n"
                }
                structs += "};\n"
            }
        }
        let hasOutput = isVertex || !outputs.isEmpty
        members += "_Shader(\(taken.joined(separator: ", ")))" + (setters.isEmpty ? "" : " : " + setters.joined(separator: ", ")) + " {}\n"
        var called = ""
        if !functions.isEmpty {
            called = RealityKitShaderFunctions.declarations + functions.map {
                $0.kind == "surface" ? RealityKitShaderFunctions.surface(id: $0.id, name: $0.name)
                    : RealityKitShaderFunctions.geometry(id: $0.id, name: $0.name)
            }.joined()
        }
        shader.source = Self.prelude + (isVertex ? Self.vertexPrelude : Self.fragmentPrelude) + called + body.text
            + "\n#line 100000\n" + members + "};\n" + structs
            + "\(isVertex ? "vertex" : "fragment") \(hasOutput ? "_Out" : "void") \(Shader.entryPoint)(\(entry.joined(separator: ",\n    "))) {\n"
            + (sharesSamplers ? "float4 _frame = _whole.frame;\n" : "")
            + "_Shader _shader" + (given.isEmpty ? "" : "(" + given.joined(separator: ", ") + ")") + ";\n"
            + before + "_shader._main();\n" + (hasOutput ? "_Out _out;\n" + after + "return _out;\n" : "") + "}\n"
        return shader
    }

    // MARK: What GLSL has and Metal lacks

    private static let prelude = """
        #include <metal_stdlib>
        using namespace metal;
        struct _sampler2D { texture2d<float> t; sampler s; };
        struct _sampler2DShadow { depth2d<float> t; sampler s; };

        // Each part made the whole's kind of number first, as Metal puts together only what's alike.
        template <typename T> float _float(T a) { return float(a); }
        template <typename T, int N> vec<float, N> _float(vec<T, N> a) { return vec<float, N>(a); }
        template <typename T> int _int(T a) { return int(a); }
        template <typename T, int N> vec<int, N> _int(vec<T, N> a) { return vec<int, N>(a); }
        template <typename T> uint _uint(T a) { return uint(a); }
        template <typename T, int N> vec<uint, N> _uint(vec<T, N> a) { return vec<uint, N>(a); }
        template <typename T> bool _bool(T a) { return bool(a); }
        template <typename T, int N> vec<bool, N> _bool(vec<T, N> a) { return vec<bool, N>(a); }
        template <typename... A> float2 _vec2(A... a) { return float2(_float(a)...); }
        template <typename T> float2 _vec2(vec<T, 3> v) { return float2(v.xy); }
        template <typename T> float2 _vec2(vec<T, 4> v) { return float2(v.xy); }
        template <typename... A> float3 _vec3(A... a) { return float3(_float(a)...); }
        template <typename T> float3 _vec3(vec<T, 4> v) { return float3(v.xyz); }
        template <typename... A> float4 _vec4(A... a) { return float4(_float(a)...); }
        template <typename... A> int2 _ivec2(A... a) { return int2(_int(a)...); }
        template <typename T> int2 _ivec2(vec<T, 3> v) { return int2(v.xy); }
        template <typename T> int2 _ivec2(vec<T, 4> v) { return int2(v.xy); }
        template <typename... A> int3 _ivec3(A... a) { return int3(_int(a)...); }
        template <typename T> int3 _ivec3(vec<T, 4> v) { return int3(v.xyz); }
        template <typename... A> int4 _ivec4(A... a) { return int4(_int(a)...); }
        template <typename... A> uint2 _uvec2(A... a) { return uint2(_uint(a)...); }
        template <typename T> uint2 _uvec2(vec<T, 3> v) { return uint2(v.xy); }
        template <typename T> uint2 _uvec2(vec<T, 4> v) { return uint2(v.xy); }
        template <typename... A> uint3 _uvec3(A... a) { return uint3(_uint(a)...); }
        template <typename T> uint3 _uvec3(vec<T, 4> v) { return uint3(v.xyz); }
        template <typename... A> uint4 _uvec4(A... a) { return uint4(_uint(a)...); }
        template <typename... A> bool2 _bvec2(A... a) { return bool2(_bool(a)...); }
        template <typename... A> bool3 _bvec3(A... a) { return bool3(_bool(a)...); }
        template <typename... A> bool4 _bvec4(A... a) { return bool4(_bool(a)...); }
        template <typename... A> float2x2 _mat2(A... a) { return float2x2(a...); }
        inline float2x2 _mat2(float4 v) { return float2x2(v.xy, v.zw); }
        inline float2x2 _mat2(float2x2 m) { return m; }
        inline float2x2 _mat2(float3x3 m) { return float2x2(m[0].xy, m[1].xy); }
        inline float2x2 _mat2(float4x4 m) { return float2x2(m[0].xy, m[1].xy); }
        template <typename... A> float3x3 _mat3(A... a) { return float3x3(a...); }
        inline float3x3 _mat3(float3x3 m) { return m; }
        inline float3x3 _mat3(float4x4 m) { return float3x3(m[0].xyz, m[1].xyz, m[2].xyz); }
        inline float3x3 _mat3(float2x2 m) { return float3x3(float3(m[0], 0.0), float3(m[1], 0.0), float3(0.0, 0.0, 1.0)); }
        template <typename... A> float4x4 _mat4(A... a) { return float4x4(a...); }
        inline float4x4 _mat4(float4x4 m) { return m; }
        inline float4x4 _mat4(float3x3 m) {
            return float4x4(float4(m[0], 0.0), float4(m[1], 0.0), float4(m[2], 0.0), float4(0.0, 0.0, 0.0, 1.0));
        }

        inline bool _isAll(bool a) { return a; }
        inline bool _isAny(bool a) { return a; }
        template <int N> bool _isAll(vec<bool, N> a) { return all(a); }
        template <int N> bool _isAny(vec<bool, N> a) { return any(a); }
        template <typename T> vec<bool, 2> lessThan(vec<T, 2> a, vec<T, 2> b) { return a < b; }
        template <typename T> vec<bool, 3> lessThan(vec<T, 3> a, vec<T, 3> b) { return a < b; }
        template <typename T> vec<bool, 4> lessThan(vec<T, 4> a, vec<T, 4> b) { return a < b; }
        template <typename T> vec<bool, 2> lessThanEqual(vec<T, 2> a, vec<T, 2> b) { return a <= b; }
        template <typename T> vec<bool, 3> lessThanEqual(vec<T, 3> a, vec<T, 3> b) { return a <= b; }
        template <typename T> vec<bool, 4> lessThanEqual(vec<T, 4> a, vec<T, 4> b) { return a <= b; }
        template <typename T> vec<bool, 2> greaterThan(vec<T, 2> a, vec<T, 2> b) { return a > b; }
        template <typename T> vec<bool, 3> greaterThan(vec<T, 3> a, vec<T, 3> b) { return a > b; }
        template <typename T> vec<bool, 4> greaterThan(vec<T, 4> a, vec<T, 4> b) { return a > b; }
        template <typename T> vec<bool, 2> greaterThanEqual(vec<T, 2> a, vec<T, 2> b) { return a >= b; }
        template <typename T> vec<bool, 3> greaterThanEqual(vec<T, 3> a, vec<T, 3> b) { return a >= b; }
        template <typename T> vec<bool, 4> greaterThanEqual(vec<T, 4> a, vec<T, 4> b) { return a >= b; }
        template <typename T> vec<bool, 2> equal(vec<T, 2> a, vec<T, 2> b) { return a == b; }
        template <typename T> vec<bool, 3> equal(vec<T, 3> a, vec<T, 3> b) { return a == b; }
        template <typename T> vec<bool, 4> equal(vec<T, 4> a, vec<T, 4> b) { return a == b; }
        template <typename T> vec<bool, 2> notEqual(vec<T, 2> a, vec<T, 2> b) { return a != b; }
        template <typename T> vec<bool, 3> notEqual(vec<T, 3> a, vec<T, 3> b) { return a != b; }
        template <typename T> vec<bool, 4> notEqual(vec<T, 4> a, vec<T, 4> b) { return a != b; }

        inline float mod(float x, float y) { return x - y * floor(x / y); }
        inline float2 mod(float2 x, float2 y) { return x - y * floor(x / y); }
        inline float3 mod(float3 x, float3 y) { return x - y * floor(x / y); }
        inline float4 mod(float4 x, float4 y) { return x - y * floor(x / y); }
        inline float2 mod(float2 x, float y) { return x - y * floor(x / y); }
        inline float3 mod(float3 x, float y) { return x - y * floor(x / y); }
        inline float4 mod(float4 x, float y) { return x - y * floor(x / y); }
        inline float atan(float y, float x) { return atan2(y, x); }
        inline float2 atan(float2 y, float2 x) { return atan2(y, x); }
        inline float3 atan(float3 y, float3 x) { return atan2(y, x); }
        inline float4 atan(float4 y, float4 x) { return atan2(y, x); }
        template <typename T> T radians(T x) { return x * 0.017453292519943295; }
        template <typename T> T degrees(T x) { return x * 57.29577951308232; }
        template <typename T> T inversesqrt(T x) { return rsqrt(x); }
        template <typename T> T roundEven(T x) { return rint(x); }
        inline float2 mix(float2 a, float2 b, float c) { return mix(a, b, float2(c)); }
        inline float3 mix(float3 a, float3 b, float c) { return mix(a, b, float3(c)); }
        inline float4 mix(float4 a, float4 b, float c) { return mix(a, b, float4(c)); }
        inline float mix(float a, float b, bool c) { return c ? b : a; }
        inline float2 mix(float2 a, float2 b, bool2 c) { return select(a, b, c); }
        inline float3 mix(float3 a, float3 b, bool3 c) { return select(a, b, c); }
        inline float4 mix(float4 a, float4 b, bool4 c) { return select(a, b, c); }
        inline float dot(float a, float b) { return a * b; }
        inline float length(float a) { return abs(a); }
        inline float distance(float a, float b) { return abs(a - b); }
        inline float normalize(float a) { return sign(a); }
        inline int floatBitsToInt(float x) { return as_type<int>(x); }
        inline uint floatBitsToUint(float x) { return as_type<uint>(x); }
        inline float intBitsToFloat(int x) { return as_type<float>(x); }
        inline float uintBitsToFloat(uint x) { return as_type<float>(x); }
        inline float2x2 matrixCompMult(float2x2 a, float2x2 b) { return float2x2(a[0] * b[0], a[1] * b[1]); }
        inline float3x3 matrixCompMult(float3x3 a, float3x3 b) { return float3x3(a[0] * b[0], a[1] * b[1], a[2] * b[2]); }
        inline float4x4 matrixCompMult(float4x4 a, float4x4 b) { return float4x4(a[0] * b[0], a[1] * b[1], a[2] * b[2], a[3] * b[3]); }
        inline float2x2 outerProduct(float2 a, float2 b) { return float2x2(a * b.x, a * b.y); }
        inline float3x3 outerProduct(float3 a, float3 b) { return float3x3(a * b.x, a * b.y, a * b.z); }
        inline float4x4 outerProduct(float4 a, float4 b) { return float4x4(a * b.x, a * b.y, a * b.z, a * b.w); }
        inline float2x2 inverse(float2x2 m) {
            return float2x2(float2(m[1].y, -m[0].y), float2(-m[1].x, m[0].x)) * (1.0 / determinant(m));
        }
        inline float3x3 inverse(float3x3 m) {
            float3 a = cross(m[1], m[2]), b = cross(m[2], m[0]), c = cross(m[0], m[1]);
            return transpose(float3x3(a, b, c)) * (1.0 / dot(m[0], a));
        }
        inline float4x4 inverse(float4x4 m) {
            float3 a = m[0].xyz, b = m[1].xyz, c = m[2].xyz, d = m[3].xyz;
            float x = m[0].w, y = m[1].w, z = m[2].w, w = m[3].w;
            float3 s = cross(a, b), t = cross(c, d), u = a * y - b * x, v = c * w - d * z;
            float over = 1.0 / (dot(s, v) + dot(t, u));
            s *= over; t *= over; u *= over; v *= over;
            float3 r0 = cross(b, v) + t * y, r1 = cross(v, a) - t * x, r2 = cross(d, u) + s * w, r3 = cross(u, c) - s * z;
            return transpose(float4x4(float4(r0, -dot(b, t)), float4(r1, dot(a, t)), float4(r2, -dot(d, s)), float4(r3, dot(c, s))));
        }

        inline float4 _textureLod(_sampler2D s, float2 uv, float lod) { return s.t.sample(s.s, uv, level(lod)); }
        inline float4 _textureGrad(_sampler2D s, float2 uv, float2 x, float2 y) { return s.t.sample(s.s, uv, gradient2d(x, y)); }
        inline int2 _textureSize(_sampler2D s, int lod) { return int2(s.t.get_width(uint(lod)), s.t.get_height(uint(lod))); }
        inline int2 _textureSize(_sampler2DShadow s, int lod) { return int2(s.t.get_width(uint(lod)), s.t.get_height(uint(lod))); }
        inline float4 _texelFetch(_sampler2D s, int2 p, int lod) { return s.t.read(uint2(p), uint(lod)); }
        inline float _texture(_sampler2DShadow s, float3 p) { return s.t.sample_compare(s.s, p.xy, p.z, level(0)); }
        inline float _textureLod(_sampler2DShadow s, float3 p, float lod) { return s.t.sample_compare(s.s, p.xy, p.z, level(0)); }

        """

    private static let vertexPrelude = """
        inline float4 _texture(_sampler2D s, float2 uv) { return s.t.sample(s.s, uv, level(0)); }
        inline float4 _textureProj(_sampler2D s, float3 p) { return s.t.sample(s.s, p.xy / p.z, level(0)); }

        """

    private static let fragmentPrelude = """
        inline float4 _texture(_sampler2D s, float2 uv) { return s.t.sample(s.s, uv); }
        inline float4 _texture(_sampler2D s, float2 uv, float lod) { return s.t.sample(s.s, uv, bias(lod)); }
        inline float4 _textureProj(_sampler2D s, float3 p) { return s.t.sample(s.s, p.xy / p.z); }
        inline float4 _textureOffset(_sampler2D s, float2 uv, int2 offset) { return s.t.sample(s.s, uv, offset); }

        """
}

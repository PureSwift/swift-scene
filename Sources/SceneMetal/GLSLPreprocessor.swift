/// A piece of GLSL: a name, a number or a mark, and the line it's on.
struct GLSLToken: Equatable {

    enum Kind {
        case name
        case number
        case mark
    }

    var kind: Kind
    var text: String
    var line: Int
    /// Whether there's a space or a line's start before it, by which `#define F (x)` isn't a function.
    var isSpaced = true
}

/// Why GLSL couldn't be made Metal's language.
struct GLSLError: Error, Equatable, CustomStringConvertible {
    var line: Int
    var message: String
    var description: String { "ERROR: 0:\(line): \(message)" }
}

/// Splits GLSL into tokens, following its `#` lines and replacing macros, so what's left is the language alone.
struct GLSLPreprocessor {

    private struct Macro {
        /// Nil for one that isn't called.
        var parameters: [String]?
        var body: [GLSLToken]
    }

    private var macros: [String: Macro] = [:]
    /// For each `#if` that's open: whether what follows is kept, and whether a branch has been.
    private var conditions: [(isKept: Bool, wasKept: Bool, isOuterKept: Bool)] = []
    private var output: [GLSLToken] = []

    static func tokens(of source: String) throws(GLSLError) -> [GLSLToken] {
        var preprocessor = GLSLPreprocessor()
        preprocessor.define("__VERSION__", "330")
        preprocessor.define("GL_core_profile", "1")
        // For a shader to tell that it's Metal's language it's becoming.
        preprocessor.define("SCENE_METAL", "1")
        try preprocessor.run(source)
        return preprocessor.output
    }

    private mutating func define(_ name: String, _ value: String) {
        macros[name] = Macro(parameters: nil, body: [GLSLToken(kind: .number, text: value, line: 0)])
    }

    private var isKept: Bool { conditions.last?.isKept ?? true }

    private mutating func run(_ source: String) throws(GLSLError) {
        var pending: [GLSLToken] = []
        for (line, tokens) in try Self.lines(of: source) {
            guard tokens.first?.text == "#" else {
                if isKept { pending += tokens }
                continue
            }
            // A macro's arguments may go over lines, but not past a directive.
            output += try expand(pending, hidden: [])
            pending = []
            try directive(Array(tokens.dropFirst()), line: line)
        }
        guard conditions.isEmpty else { throw GLSLError(line: 0, message: "#if without #endif") }
        output += try expand(pending, hidden: [])
    }

    private mutating func directive(_ tokens: [GLSLToken], line: Int) throws(GLSLError) {
        guard let name = tokens.first?.text else { return }
        let rest = Array(tokens.dropFirst())
        switch name {
        case "ifdef", "ifndef":
            guard let macro = rest.first?.text else { throw GLSLError(line: line, message: "#\(name) of nothing") }
            open((macros[macro] != nil) == (name == "ifdef"))
        case "if":
            open(isKept ? try evaluate(rest, line: line) != 0 : false)
        case "elif":
            guard let last = conditions.popLast() else { throw GLSLError(line: line, message: "#elif without #if") }
            let isKept = last.isOuterKept && !last.wasKept ? try evaluate(rest, line: line) != 0 : false
            conditions.append((isKept, last.wasKept || isKept, last.isOuterKept))
        case "else":
            guard let last = conditions.popLast() else { throw GLSLError(line: line, message: "#else without #if") }
            conditions.append((last.isOuterKept && !last.wasKept, true, last.isOuterKept))
        case "endif":
            guard conditions.popLast() != nil else { throw GLSLError(line: line, message: "#endif without #if") }
        case _ where !isKept:
            return
        case "define":
            guard let macro = rest.first, macro.kind == .name else { throw GLSLError(line: line, message: "#define of nothing") }
            guard rest.count > 1, rest[1].text == "(", !rest[1].isSpaced else {
                macros[macro.text] = Macro(parameters: nil, body: Array(rest.dropFirst()))
                return
            }
            guard let end = rest.firstIndex(where: { $0.text == ")" }) else { throw GLSLError(line: line, message: "#define without )") }
            macros[macro.text] = Macro(parameters: rest[2..<end].filter { $0.text != "," }.map(\.text), body: Array(rest[(end + 1)...]))
        case "undef":
            if let macro = rest.first?.text { macros[macro] = nil }
        case "error":
            throw GLSLError(line: line, message: "#error " + rest.map(\.text).joined(separator: " "))
        default:
            // #version, #extension, #pragma and #line say nothing here.
            return
        }
    }

    private mutating func open(_ condition: Bool) {
        let isOuterKept = isKept
        conditions.append((isOuterKept && condition, condition, isOuterKept))
    }

    // MARK: Macros

    /// Tokens with macros replaced, but for those already being replaced.
    private func expand(_ tokens: [GLSLToken], hidden: Set<String>) throws(GLSLError) -> [GLSLToken] {
        var result: [GLSLToken] = []
        result.reserveCapacity(tokens.count)
        var index = 0
        while index < tokens.count {
            let token = tokens[index]
            index += 1
            guard token.kind == .name, !hidden.contains(token.text), let macro = macros[token.text] else {
                result.append(token)
                continue
            }
            func placed(_ body: [GLSLToken]) -> [GLSLToken] {
                body.map { var token = $0; token.line = tokens[index - 1].line; return token }
            }
            guard let parameters = macro.parameters else {
                result += try expand(placed(macro.body), hidden: hidden.union([token.text]))
                continue
            }
            // Named without being called, it's only a name.
            guard index < tokens.count, tokens[index].text == "(" else {
                result.append(token)
                continue
            }
            var arguments: [[GLSLToken]] = [[]], depth = 0, end = index
            while end < tokens.count {
                let next = tokens[end].text
                if next == "(" || next == "[" { depth += 1 }
                if next == ")" || next == "]" { depth -= 1 }
                if depth == 0 { break }
                if next == ",", depth == 1 { arguments.append([]) } else if end > index { arguments[arguments.count - 1].append(tokens[end]) }
                end += 1
            }
            guard end < tokens.count else { throw GLSLError(line: token.line, message: "'\(token.text)' : call without )") }
            if parameters.isEmpty, arguments == [[]] { arguments = [] }
            guard arguments.count == parameters.count else {
                throw GLSLError(line: token.line, message: "'\(token.text)' : macro given \(arguments.count) arguments for \(parameters.count)")
            }
            var values: [String: [GLSLToken]] = [:]
            for (name, argument) in zip(parameters, arguments) { values[name] = try expand(argument, hidden: hidden) }
            var body: [GLSLToken] = []
            for part in placed(macro.body) {
                if part.kind == .name, let value = values[part.text] { body += value } else { body.append(part) }
            }
            index = end + 1
            result += try expand(body, hidden: hidden.union([token.text]))
        }
        return result
    }

    // MARK: Conditions

    /// The number an array's size comes to; nil when it isn't one of numbers alone.
    static func number(_ tokens: [GLSLToken]) -> Int? {
        guard !tokens.isEmpty, !tokens.contains(where: { $0.kind == .name }) else { return nil }
        var condition = Condition(tokens: tokens, line: 0)
        guard let value = try? condition.value(atLeast: 0), condition.isAtEnd else { return nil }
        return value
    }

    private func evaluate(_ tokens: [GLSLToken], line: Int) throws(GLSLError) -> Int {
        // `defined` names a macro without replacing it.
        var plain: [GLSLToken] = [], index = 0
        while index < tokens.count {
            guard tokens[index].text == "defined" else {
                plain.append(tokens[index])
                index += 1
                continue
            }
            let isInParentheses = index + 1 < tokens.count && tokens[index + 1].text == "("
            let name = index + (isInParentheses ? 2 : 1)
            guard name < tokens.count else { throw GLSLError(line: line, message: "defined of nothing") }
            plain.append(GLSLToken(kind: .number, text: macros[tokens[name].text] == nil ? "0" : "1", line: line))
            index = name + (isInParentheses ? 2 : 1)
        }
        var condition = Condition(tokens: try expand(plain, hidden: []), line: line)
        let value = try condition.value(atLeast: 0)
        guard condition.isAtEnd else { throw GLSLError(line: line, message: "#if isn't an expression") }
        return value
    }

    /// A `#if`'s expression, of whole numbers.
    private struct Condition {

        let tokens: [GLSLToken]
        let line: Int
        var index = 0

        var isAtEnd: Bool { index >= tokens.count }

        static let precedence: [String: Int] = [
            "||": 1, "&&": 2, "|": 3, "^": 4, "&": 5, "==": 6, "!=": 6, "<": 7, ">": 7, "<=": 7, ">=": 7,
            "<<": 8, ">>": 8, "+": 9, "-": 9, "*": 10, "/": 10, "%": 10,
        ]

        mutating func value(atLeast least: Int) throws(GLSLError) -> Int {
            var left = try operand()
            while !isAtEnd, let precedence = Self.precedence[tokens[index].text], precedence > least {
                let mark = tokens[index].text
                index += 1
                let right = try value(atLeast: precedence)
                switch mark {
                case "||": left = left != 0 || right != 0 ? 1 : 0
                case "&&": left = left != 0 && right != 0 ? 1 : 0
                case "|": left |= right
                case "^": left ^= right
                case "&": left &= right
                case "==": left = left == right ? 1 : 0
                case "!=": left = left != right ? 1 : 0
                case "<": left = left < right ? 1 : 0
                case ">": left = left > right ? 1 : 0
                case "<=": left = left <= right ? 1 : 0
                case ">=": left = left >= right ? 1 : 0
                case "<<": left <<= right
                case ">>": left >>= right
                case "+": left &+= right
                case "-": left &-= right
                case "*": left &*= right
                default:
                    guard right != 0 else { throw GLSLError(line: line, message: "#if divides by zero") }
                    left = mark == "/" ? left / right : left % right
                }
            }
            return left
        }

        private mutating func operand() throws(GLSLError) -> Int {
            guard !isAtEnd else { throw GLSLError(line: line, message: "#if of nothing") }
            let token = tokens[index]
            index += 1
            switch token.text {
            case "!": return try operand() == 0 ? 1 : 0
            case "-": return -(try operand())
            case "+": return try operand()
            case "~": return ~(try operand())
            case "(":
                let inside = try value(atLeast: 0)
                guard !isAtEnd, tokens[index].text == ")" else { throw GLSLError(line: line, message: "#if without )") }
                index += 1
                return inside
            default:
                // A name that's no macro is 0.
                guard token.kind == .number else { return 0 }
                return Int(token.text.filter(\.isNumber)) ?? 0
            }
        }
    }

    // MARK: Tokens

    private static let marks: Set<String> = [
        "<<=", ">>=", "++", "--", "<=", ">=", "==", "!=", "&&", "||", "^^", "+=", "-=", "*=", "/=", "%=", "&=", "|=", "^=", "<<", ">>",
    ]

    /// Each line's tokens, without comments, lines that end in `\` being one with the next.
    private static func lines(of source: String) throws(GLSLError) -> [(Int, [GLSLToken])] {
        let bytes = Array(source.utf8)
        var result: [(Int, [GLSLToken])] = [], tokens: [GLSLToken] = []
        var line = 1, start = 1, index = 0, isSpaced = true
        func text(_ range: Range<Int>) -> String { String(decoding: bytes[range], as: UTF8.self) }
        func at(_ index: Int) -> UInt8 { index < bytes.count ? bytes[index] : 0 }
        func isDigit(_ c: UInt8) -> Bool { c >= 48 && c <= 57 }
        func isLetter(_ c: UInt8) -> Bool { c >= 65 && c <= 90 || c >= 97 && c <= 122 || c == 95 }
        while index < bytes.count {
            let c = bytes[index]
            switch c {
            case 10:
                if !tokens.isEmpty { result.append((start, tokens)) }
                tokens = []
                line += 1
                start = line
                index += 1
                isSpaced = true
            case 32, 9, 13:
                index += 1
                isSpaced = true
            case 92 where at(index + 1) == 10:
                line += 1
                index += 2
            case 47 where at(index + 1) == 47:
                while index < bytes.count, bytes[index] != 10 { index += 1 }
            case 47 where at(index + 1) == 42:
                index += 2
                while index < bytes.count, !(bytes[index] == 42 && at(index + 1) == 47) {
                    if bytes[index] == 10 { line += 1 }
                    index += 1
                }
                index += 2
                isSpaced = true
            case _ where isLetter(c):
                let from = index
                while isLetter(at(index)) || isDigit(at(index)) { index += 1 }
                tokens.append(GLSLToken(kind: .name, text: text(from..<index), line: line, isSpaced: isSpaced))
                isSpaced = false
            case _ where isDigit(c) || c == 46 && isDigit(at(index + 1)):
                let from = index
                let isHexadecimal = c == 48 && (at(index + 1) | 32) == 120
                while true {
                    let next = at(index)
                    if isDigit(next) || next == 46 || isLetter(next) { index += 1 } else if !isHexadecimal, next == 43 || next == 45,
                        at(index - 1) | 32 == 101 { index += 1 } else { break }
                }
                tokens.append(GLSLToken(kind: .number, text: text(from..<index), line: line, isSpaced: isSpaced))
                isSpaced = false
            default:
                guard c < 128 else { throw GLSLError(line: line, message: "a character GLSL doesn't have") }
                var length = 1
                for longer in [3, 2] where index + longer <= bytes.count && marks.contains(text(index..<(index + longer))) {
                    length = longer
                    break
                }
                tokens.append(GLSLToken(kind: .mark, text: text(index..<(index + length)), line: line, isSpaced: isSpaced))
                index += length
                isSpaced = false
            }
        }
        if !tokens.isEmpty { result.append((start, tokens)) }
        return result
    }
}

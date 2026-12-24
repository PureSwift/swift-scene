import SceneCore

/// The nodes shader graphs are made of, and the GLSL that does what they do: a node's functions over each of the types
/// it takes, named as MaterialX's and RealityKit's are.
enum ShaderNodes {

    typealias DataType = ShaderGraph.DataType
    typealias Definition = ShaderGraph.NodeDefinition

    /// What a port's type is, beside its node's own.
    enum Port {
        /// The node's own type.
        case own
        /// The node's own type, or a number for all its parts in the variants named `FA`. Read as the node's own.
        case element
        /// One number, as precise as the node's own type.
        case scalar
        case type(DataType)
    }

    struct Input {
        var name: String
        var port: Port
        /// Its default, repeated for each part; nil for none.
        var value: Float? = nil
        var text: String? = nil
        var isUniform = false
    }

    static func i(_ name: String, _ port: Port = .element, _ value: Float? = 0) -> Input {
        Input(name: name, port: port, value: value)
    }

    static func s(_ name: String, _ text: String = "") -> Input {
        Input(name: name, port: .type(.string), value: nil, text: text, isUniform: true)
    }

    static let floats: [DataType] = [.float, .half]
    static let vectors: [DataType] = [.float2, .half2, .float3, .half3, .float4, .half4]
    static let colors: [DataType] = [.cgColor3, .cgColor4]
    static let numbers = floats + vectors + colors
    static let integers: [DataType] = [.int2, .int3, .int4]
    static let matrices: [DataType] = [.float2x2, .float3x3, .float4x4]

    static func suffix(_ type: DataType) -> String {
        switch type {
        case .bool: "boolean"
        case .int, .uint, .uchar: "integer"
        case .half: "half"
        case .float: "float"
        case .string: "string"
        case .float2: "vector2"
        case .float3: "vector3"
        case .float4: "vector4"
        case .half2: "half2"
        case .half3: "half3"
        case .half4: "half4"
        case .int2: "integer2"
        case .int3: "integer3"
        case .int4: "integer4"
        case .float2x2, .half2x2: "matrix22"
        case .float3x3, .half3x3: "matrix33"
        case .float4x4, .half4x4: "matrix44"
        case .cgColor3: "color3"
        case .cgColor4: "color4"
        case .surfaceShader: "surfaceshader"
        case .geometryModifier: "vertexshader"
        case .postLightingShader: "postlightingshader"
        case .texture: "filename"
        }
    }

    /// One number as precise as a type.
    static func scalar(_ type: DataType) -> DataType {
        switch type {
        case .half, .half2, .half3, .half4: .half
        case .int, .int2, .int3, .int4: .int
        default: .float
        }
    }

    /// A node's definition, and, for those that are an expression of their inputs, the GLSL of each output, with its
    /// inputs in braces and its own type as `{T}`.
    struct Entry {
        var definition: Definition
        var code: [String: String]
        /// The inputs read as the node's own type.
        var elements: Set<String>
        var type: DataType
    }

    struct Builder {
        var entries: [Entry] = []

        func value(_ input: Input, _ type: DataType) -> ShaderGraph.Value? {
            if let text = input.text { return .string(text) }
            guard let value = input.value, let count = type.componentCount else { return nil }
            if matrices.contains(type) {
                let side = count == 4 ? 2 : count == 9 ? 3 : 4
                return .init(type, (0..<count).map { $0 % (side + 1) == 0 ? value : 0 })
            }
            return .init(type, Array(repeating: value, count: count))
        }

        mutating func one(_ name: String, _ function: String, _ group: String, own: DataType, isScaled: Bool = false, _ inputs: [Input],
                          _ outputs: [(String, Port)], _ code: [String: String]) {
            func type(_ port: Port) -> DataType {
                switch port {
                case .own: own
                case .element: isScaled ? scalar(own) : own
                case .scalar: scalar(own)
                case .type(let type): type
                }
            }
            let definition = Definition(
                name: name, functionalName: function, group: group, availability: [:],
                inputs: inputs.map { .init(name: $0.name, type: type($0.port), isUniform: $0.isUniform, defaultValue: value($0, type($0.port))) },
                outputs: outputs.map { .init(name: $0.0, type: type($0.1)) })
            let elements = inputs.filter { if case .element = $0.port { true } else { false } }.map(\.name)
            entries.append(Entry(definition: definition, code: code, elements: Set(elements), type: own))
        }

        private mutating func change(_ index: Int, _ port: String, _ change: (Definition.Input) -> Definition.Input) {
            let definition = entries[index].definition
            entries[index].definition = definition.with(inputs: definition.inputs.map { $0.name == port ? change($0) : $0 })
        }

        /// Gives a port another type, and its default in that.
        mutating func retype(_ index: Int, _ port: String, _ type: DataType) {
            change(index, port) { .init(name: $0.name, type: type, isUniform: $0.isUniform, defaultValue: $0.defaultValue?.numbers.flatMap { ShaderGraph.Value(type, $0) }) }
        }

        mutating func setDefault(_ names: Set<String>, _ port: String, _ numbers: [Float]) {
            for index in entries.indices where names.contains(entries[index].definition.name) {
                change(index, port) { .init(name: $0.name, type: $0.type, isUniform: $0.isUniform, defaultValue: .init($0.type, numbers)) }
            }
        }

        /// A node for each type, and, when it's scaled, one whose elements are numbers.
        mutating func each(_ function: String, _ group: String, _ types: [DataType], scaled: Bool = false, prefix: String = "ND_",
                           _ inputs: [Input], out: Port = .own, _ code: String) {
            for type in types {
                one(prefix + function + "_" + suffix(type), function, group, own: type, inputs, [("out", out)], ["out": code])
                if scaled, scalar(type) != type {
                    one(prefix + function + "_" + suffix(type) + "FA", function, group, own: type, isScaled: true, inputs, [("out", out)], ["out": code])
                }
            }
        }
    }

    static let entries: [Entry] = {
        var b = Builder()
        let x = [i("in", .own)], pair = [i("in1", .own), i("in2")], over = [i("in1", .own), i("in2", .element, 1)]

        // MARK: Math
        b.each("add", "math", numbers + matrices, scaled: true, pair, "{in1} + {in2}")
        b.each("subtract", "math", numbers + matrices, scaled: true, pair, "{in1} - {in2}")
        b.each("multiply", "math", numbers, scaled: true, over, "{in1} * {in2}")
        b.each("multiply", "math", matrices, [i("in1", .own, 1), i("in2", .own, 1)], "{in1} * {in2}")
        b.each("divide", "math", numbers, scaled: true, over, "{in1} / {in2}")
        b.each("modulo", "math", numbers, scaled: true, over, "mod({in1}, {in2})")
        b.each("power", "math", numbers, scaled: true, over, "pow({in1}, {in2})")
        b.each("safepower", "math", numbers, scaled: true, over, "sign({in1}) * pow(abs({in1}), {in2})")
        b.each("min", "math", numbers, scaled: true, pair, "min({in1}, {in2})")
        b.each("max", "math", numbers, scaled: true, pair, "max({in1}, {in2})")
        b.each("clamp", "math", numbers, scaled: true, [i("in", .own), i("low"), i("high", .element, 1)], "clamp({in}, {low}, {high})")
        b.each("invert", "math", numbers, scaled: true, [i("in", .own), i("amount", .element, 1)], "{amount} - {in}")
        for (function, code) in [("absval", "abs"), ("sign", "sign"), ("floor", "floor"), ("ceil", "ceil")] {
            b.each(function, "math", numbers, x, "\(code)({in})")
        }
        b.each("round", "math", numbers, x, "floor({in} + 0.5)")
        for function in ["sin", "cos", "tan", "asin", "acos", "exp", "sqrt"] {
            b.each(function, "math", floats + vectors, x, "\(function)({in})")
        }
        b.each("ln", "math", floats + vectors, [i("in", .own, 1)], "log({in})")
        b.each("atan2", "math", floats + vectors, [i("iny", .own, 1), i("inx", .own)], "atan({iny}, {inx})")
        b.each("normalize", "math", vectors, x, "({in} / max(length({in}), 1e-20))")
        for type in vectors {
            let name = suffix(type)
            b.one("ND_magnitude_\(name)", "magnitude", "math", own: type, x, [("out", .type(.float))], ["out": "length({in})"])
            b.one("ND_dotproduct_\(name)", "dotproduct", "math", own: type, [i("in1", .own), i("in2", .own)], [("out", .type(.float))],
                  ["out": "dot({in1}, {in2})"])
            let precise = suffix(scalar(type))
            if precise == "half" {
                b.one("ND_magnitude_\(name)_half", "magnitude", "math", own: type, x, [("out", .scalar)], ["out": "length({in})"])
                b.one("ND_dotproduct_\(name)_half", "dotproduct", "math", own: type, [i("in1", .own), i("in2", .own)], [("out", .scalar)],
                      ["out": "dot({in1}, {in2})"])
            }
            let two = [i("x", .own), i("y", .own, 1)]
            b.one("ND_MTL_distance_\(name)_\(precise)", "MTL_distance", "realitykit", own: type, two, [("out", .scalar)], ["out": "distance({x}, {y})"])
            b.one("ND_MTL_distance_squared_\(name)_\(precise)", "MTL_distance_squared", "realitykit", own: type, two, [("out", .scalar)],
                  ["out": "dot({x} - {y}, {x} - {y})"])
            b.one("ND_MTL_length_squared_\(name)_\(precise)", "MTL_length_squared", "realitykit", own: type, [i("x", .own)], [("out", .scalar)],
                  ["out": "dot({x}, {x})"])
        }
        b.each("crossproduct", "math", [.float3, .half3], [i("in1", .own), i("in2", .own)], "cross({in1}, {in2})")
        b.each("transpose", "math", matrices, [i("in", .own, 1)], "transpose({in})")
        b.each("invertmatrix", "math", matrices, [i("in", .own, 1)], "inverse({in})")
        b.each("determinant", "math", matrices, [i("in", .own, 1)], out: .type(.float), "determinant({in})")
        for (name, own, matrix, code) in [("vector2", .float2, .float2x2, "{mat} * {in}"), ("vector3", .float3, .float3x3, "{mat} * {in}"),
                                          ("vector4", .float4, .float4x4, "{mat} * {in}"),
                                          ("vector2M3", .float2, .float3x3, "({mat} * vec3({in}, 1.0)).xy"),
                                          ("vector3M4", .float3, .float4x4, "({mat} * vec4({in}, 1.0)).xyz")] as [(String, DataType, DataType, String)] {
            b.one("ND_transformmatrix_\(name)", "transformmatrix", "math", own: own, [i("in", .own), i("mat", .type(matrix), 1)], [("out", .own)], ["out": code])
        }
        b.one("ND_rotate2d_vector2", "rotate2d", "math", own: .float2, [i("in", .own), i("amount", .scalar)], [("out", .own)],
              ["out": "sg_rotate2d({in}, {amount})"])
        b.one("ND_rotate3d_vector3", "rotate3d", "math", own: .float3, [i("in", .own), i("amount", .scalar), i("axis", .own, nil)], [("out", .own)],
              ["out": "sg_rotate3d({in}, {amount}, {axis})"])
        b.one("ND_place2d_vector2", "place2d", "math", own: .float2,
              [i("texcoord", .own, nil), i("pivot", .own), i("scale", .own, 1), i("rotate", .scalar), i("offset", .own)], [("out", .own)],
              ["out": "sg_rotate2d(({texcoord} - {pivot}) / {scale}, {rotate}) - {offset} + {pivot}"])
        b.one("ND_UsdTransform2d", "UsdTransform2d", "math", own: .float2,
              [i("in", .own, nil), i("rotation", .scalar), i("scale", .own, 1), i("translation", .own)], [("out", .own)],
              ["out": "sg_rotate2d({in} * {scale}, -{rotation}) - {translation}"])

        // MARK: Metal's and RealityKit's
        for (function, code) in [("acosh", "acosh({x})"), ("asinh", "asinh({x})"), ("atanh", "atanh({x})"), ("cosh", "cosh({x})"),
                                 ("sinh", "sinh({x})"), ("tanh", "tanh({x})"), ("exp2", "exp2({x})"), ("log2", "log2({x})"),
                                 ("trunc", "trunc({x})"), ("rsqrt", "inversesqrt({x})"), ("rint", "floor({x} + 0.5)"),
                                 ("exp10", "pow({T}(10.0), {x})"), ("log10", "log({x}) / 2.302585093"), ("sinpi", "sin({x} * 3.14159265)"),
                                 ("cospi", "cos({x} * 3.14159265)"), ("tanpi", "tan({x} * 3.14159265)")] {
            b.each("MTL_" + function, "realitykit", floats + vectors, [i("x", .own)], code)
        }
        b.each("MTL_atan", "realitykit", floats + vectors, [i("y_over_x", .own)], "atan({y_over_x})")
        for (function, code) in [("dfdx", "dFdx"), ("dfdy", "dFdy"), ("fwidth", "fwidth")] {
            b.each("MTL_" + function, "realitykit", floats + vectors, [i("p", .own)], "\(code)({p})")
        }
        let xy = [i("x", .own), i("y", .own)], xyz = xy + [i("z", .own)]
        b.each("MTL_copysign", "realitykit", floats + vectors, xy, "abs({x}) * (step({T}(0.0), {y}) * 2.0 - {T}(1.0))")
        b.each("MTL_fdim", "realitykit", floats + vectors, xy, "max({x} - {y}, {T}(0.0))")
        b.each("MTL_fmod", "realitykit", floats + vectors, xy, "{x} - {y} * trunc({x} / {y})")
        b.each("MTL_powr", "realitykit", floats + vectors, xy, "pow({x}, {y})")
        b.each("MTL_fma", "realitykit", floats + vectors, [i("a", .own), i("b", .own), i("c", .own)], "{a} * {b} + {c}")
        b.each("MTL_max3", "realitykit", floats + vectors, xyz, "max({x}, max({y}, {z}))")
        b.each("MTL_min3", "realitykit", floats + vectors, xyz, "min({x}, min({y}, {z}))")
        b.each("MTL_median3", "realitykit", floats + vectors, xyz, "max(min({x}, {y}), min(max({x}, {y}), {z}))")
        b.each("MTL_abs", "realitykit", [.int], [i("x", .own)], "abs({x})")
        b.each("MTL_max", "realitykit", [.int], xy, "max({x}, {y})")
        b.each("MTL_min", "realitykit", [.int], xy, "min({x}, {y})")
        b.each("MTL_mul24", "realitykit", [.int], xy, "{x} * {y}")
        b.each("MTL_mad24", "realitykit", [.int], xyz, "{x} * {y} + {z}")
        b.each("MTL_isnan", "realitykit", floats, [i("x", .own)], out: .type(.bool), "isnan({x})")
        b.each("MTL_isinf", "realitykit", floats, [i("x", .own)], out: .type(.bool), "isinf({x})")
        b.each("MTL_isfinite", "realitykit", floats, [i("x", .own)], out: .type(.bool), "!(isnan({x}) || isinf({x}))")
        b.each("MTL_signbit", "realitykit", floats, [i("x", .own)], out: .type(.bool), "({x} < 0.0)")
        b.each("MTL_select", "realitykit", floats, [i("a", .own), i("b", .own), i("c", .type(.bool))], "{c} ? {b} : {a}")
        b.each("fractional", "realitykit", numbers, prefix: "ND_realitykit_", x, "fract({in})")
        b.each("oneminus", "realitykit", numbers, prefix: "ND_realitykit_", x, "{T}(1.0) - {in}")
        b.each("step", "realitykit", numbers, prefix: "ND_realitykit_", [i("in", .own), i("edge", .own)], "step({edge}, {in})")
        for (function, code) in [("and", "{in1} && {in2}"), ("or", "{in1} || {in2}"), ("xor", "{in1} != {in2}")] {
            b.one("ND_realitykit_logical_\(function)", function, "realitykit", own: .bool, [i("in1", .own), i("in2", .own)], [("out", .own)], ["out": code])
        }
        b.one("ND_realitykit_logical_not", "not", "realitykit", own: .bool, x, [("out", .own)], ["out": "!{in}"])
        for type in [DataType.float3, .half3] {
            b.one("ND_realitykit_reflect_\(suffix(type))", "realitykit_reflect", "realitykit", own: type, [i("in", .own), i("normal", .own, nil)],
                  [("out", .own)], ["out": "reflect({in}, {normal})"])
            b.one("ND_realitykit_refract_\(suffix(type))", "realitykit_refract", "realitykit", own: type,
                  [i("in", .own), i("normal", .own, nil), i("eta", .scalar, 1)], [("out", .own)], ["out": "refract({in}, {normal}, {eta})"])
        }

        // MARK: Adjustment
        b.each("contrast", "adjustment", numbers, scaled: true, [i("in", .own), i("amount", .element, 1), i("pivot", .element, 0.5)],
               "({in} - {pivot}) * {amount} + {pivot}")
        let span = [i("in", .own), i("inlow"), i("inhigh", .element, 1)], outspan = [i("outlow"), i("outhigh", .element, 1)]
        b.each("remap", "adjustment", numbers, scaled: true, span + outspan,
               "{outlow} + ({in} - {inlow}) * ({outhigh} - {outlow}) / ({inhigh} - {inlow})")
        let plain = numbers.filter { scalar($0) != .half }
        b.each("range", "adjustment", plain, scaled: true, span + [i("gamma", .element, 1)] + outspan + [i("doclamp", .type(.bool))],
               "sg_range({in}, {inlow}, {inhigh}, {gamma}, {outlow}, {outhigh}, {doclamp})")
        b.each("smoothstep", "adjustment", numbers, scaled: true, [i("in", .own), i("low"), i("high", .element, 1)], "smoothstep({low}, {high}, {in})")
        for (type, rgb, whole) in [(DataType.cgColor3, "{in}", "%"), (.cgColor4, "{in}.rgb", "vec4(%, {in}.a)")] {
            func put(_ function: String, _ inputs: [Input], _ code: String) {
                b.each(function, "adjustment", [type], x + inputs, whole.replacing("%", with: code))
            }
            let weights = i("lumacoeffs", .type(.cgColor3))
            put("luminance", [weights], "vec3(dot(\(rgb), {lumacoeffs}))")
            put("saturate", [i("amount", .scalar, 1), weights], "mix(vec3(dot(\(rgb), {lumacoeffs})), \(rgb), {amount})")
            b.setDefault(["luminance", "saturate"].reduce(into: []) { $0.insert("ND_\($1)_\(suffix(type))") }, "lumacoeffs", [0.2722287, 0.6740818, 0.0536895])
            put("rgbtohsv", [], "sg_rgb_to_hsv(\(rgb))")
            put("hsvtorgb", [], "sg_hsv_to_rgb(\(rgb))")
            put("hsvadjust", [i("amount", .type(.float3), nil)], "sg_hsv_adjust(\(rgb), {amount})")
        }
        b.each("premult", "compositing", [.cgColor4], x, "vec4({in}.rgb * {in}.a, {in}.a)")
        b.each("unpremult", "compositing", [.cgColor4], x, "vec4({in}.rgb / max({in}.a, 1e-6), {in}.a)")

        // MARK: Compositing
        b.each("mix", "compositing", numbers, [i("fg", .own), i("bg", .own), i("mix", .scalar)], "mix({bg}, {fg}, {mix})")
        let blended = [i("fg", .own), i("bg", .own), i("mix", .scalar, 1)]
        for (function, code) in [("plus", "{bg} + {fg}"), ("minus", "{bg} - {fg}"), ("difference", "abs({bg} - {fg})"),
                                 ("screen", "{T}(1.0) - ({T}(1.0) - {fg}) * ({T}(1.0) - {bg})"),
                                 ("burn", "sg_burn({fg}, {bg})"),
                                 ("dodge", "sg_dodge({fg}, {bg})"),
                                 ("overlay", "mix(2.0 * {fg} * {bg}, {T}(1.0) - ({T}(1.0) - {fg}) * ({T}(1.0) - {bg}), step({T}(0.5), {fg}))")] {
            b.each(function, "compositing", [.cgColor3, .cgColor4, .float, .half], blended, "mix({bg}, \(code), {mix})")
        }
        for (function, code) in [("over", "{fg} + {bg} * (1.0 - {fg}.a)"), ("in", "{fg} * {bg}.a"), ("out", "{fg} * (1.0 - {bg}.a)"),
                                 ("mask", "{bg} * {fg}.a"), ("matte", "vec4({fg}.rgb * {fg}.a + {bg}.rgb * (1.0 - {fg}.a), {fg}.a + {bg}.a * (1.0 - {fg}.a))"),
                                 ("disjointover", "{fg} + {bg} * min(1.0, (1.0 - {fg}.a) / max({bg}.a, 1e-6))")] {
            b.each(function, "compositing", [.cgColor4], blended, "mix({bg}, \(code), {mix})")
        }
        for (function, code) in [("inside", "{in} * {mask}"), ("outside", "{in} * (1.0 - {mask})")] {
            b.each(function, "compositing", [.cgColor3, .cgColor4, .float, .half], [i("in", .own), i("mask", .scalar, 1)], code)
        }

        // MARK: Conditional
        for (function, comparison) in [("ifgreater", ">"), ("ifgreatereq", ">="), ("ifequal", "==")] {
            for type in numbers {
                var kinds: [(String, DataType)] = [("", scalar(type)), ("I", .int)]
                if function == "ifequal" { kinds.append(("B", .bool)) }
                for (mark, compared) in kinds {
                    b.one("ND_\(function)_\(suffix(type))\(mark)", function, "conditional", own: type,
                          [i("value1", .type(compared), function == "ifequal" ? 0 : 1), i("value2", .type(compared)), i("in1", .own), i("in2", .own)],
                          [("out", .own)], ["out": "({value1} \(comparison) {value2}) ? {in1} : {in2}"])
                }
            }
        }
        for type in numbers {
            for (mark, which) in [("", scalar(type)), ("I", .int)] as [(String, DataType)] {
                let picks = (1...9).map { "({which} < \(which == .int ? "\($0)" : "\($0).0")) ? {in\($0)} : " }.joined()
                b.one("ND_switch_\(suffix(type))\(mark)", "switch", "conditional", own: type,
                      (1...10).map { i("in\($0)", .own) } + [i("which", .type(which))], [("out", .own)], ["out": picks + "{in10}"])
            }
        }

        // MARK: Channels
        for (to, count) in [(DataType.float2, 2), (.half2, 2), (.int2, 2), (.float3, 3), (.half3, 3), (.int3, 3), (.cgColor3, 3), (.float4, 4),
                            (.half4, 4), (.int4, 4), (.cgColor4, 4)] {
            let names = (1...count).map { "in\($0)" }
            let code = "{T}(" + names.map { "{\($0)}" }.joined(separator: ", ") + ")"
            b.one("ND_combine\(count)_\(suffix(to))", "combine\(count)", "channel", own: to, names.map { i($0, .scalar) }, [("out", .own)], ["out": code])
            let isColor = colors.contains(to)
            let parts = Array((isColor ? "rgba" : "xyzw").prefix(count)).map(String.init)
            b.one("ND_separate\(count)_\(suffix(to))", "separate\(count)", "channel", own: to, x, parts.map { ("out" + $0, .scalar) },
                  Dictionary(uniqueKeysWithValues: parts.map { ("out" + $0, "{in}.\($0)") }))
            if isColor {
                b.one("ND_combine\(count)_\(suffix(to))H", "combine\(count)", "channel", own: to, names.map { i($0, .type(.half)) }, [("out", .own)], ["out": code])
                b.one("ND_separate\(count)_\(suffix(to))H", "separate\(count)", "channel", own: to, x, parts.map { ("out" + $0, .type(.half)) },
                      Dictionary(uniqueKeysWithValues: parts.map { ("out" + $0, "{in}.\($0)") }))
            }
            if !integers.contains(to) {
                var index = i("index", .type(.int))
                index.isUniform = true
                b.one("ND_extract_\(suffix(to))", "extract", "channel", own: to, [i("in", .own), index], [("out", .scalar)], ["out": "({index} < 0 || {index} >= \(count) ? 0.0 : {in}[clamp({index}, 0, \(count) - 1)])"])
            }
        }
        b.one("ND_combine2_color4CF", "combine2", "channel", own: .cgColor4, [i("in1", .type(.cgColor3)), i("in2", .scalar)], [("out", .own)], ["out": "vec4({in1}, {in2})"])
        b.one("ND_combine2_vector4VF", "combine2", "channel", own: .float4, [i("in1", .type(.float3)), i("in2", .scalar)], [("out", .own)], ["out": "vec4({in1}, {in2})"])
        b.one("ND_combine2_vector4VV", "combine2", "channel", own: .float4, [i("in1", .type(.float2)), i("in2", .type(.float2))], [("out", .own)], ["out": "vec4({in1}, {in2})"])
        b.one("ND_separate4_color4CF", "separate4", "channel", own: .cgColor4, x, [("outrgb", .type(.cgColor3)), ("outa", .scalar)], ["outrgb": "{in}.rgb", "outa": "{in}.a"])
        for (count, column, own) in [(2, DataType.float2, DataType.float2x2), (3, .float3, .float3x3), (4, .float4, .float4x4)] {
            let names = (1...count).map { "in\($0)" }
            b.one("ND_realitykit_combine\(count)_\(suffix(own))", "combine\(count)", "channel", own: own, names.map { i($0, .type(column)) }, [("out", .own)],
                  ["out": "{T}(" + names.map { "{\($0)}" }.joined(separator: ", ") + ")"])
        }
        for from in numbers {
            for to in numbers where to != from || !floats.contains(to) {
                // The compiler writes the channels out.
                b.one("ND_swizzle_\(suffix(from))_\(suffix(to))", "swizzle", "channel", own: from, [i("in", .own), s("channels", "r")], [("out", .type(to))], [:])
            }
        }
        for from in numbers + integers + [.int, .bool] {
            for to in numbers + [.int] where to != from {
                // As it would be read by an input of the other type.
                b.one("ND_convert_\(suffix(from))_\(suffix(to))", "convert", "channel", own: from, x, [("out", .type(to))], ["out": "{in}"])
            }
        }

        // MARK: Constants and procedures
        for type in numbers + integers + matrices + [.bool, .int, .string] {
            b.one("ND_constant_\(suffix(type))", "constant", "procedural", own: type, [type == .string ? s("value") : i("value", .own)], [("out", .own)], ["out": "{value}"])
            b.one("ND_dot_\(suffix(type))", "dot", "organization", own: type, [type == .string ? s("in") : i("in", .own), s("note")], [("out", .own)], ["out": "{in}"])
        }
        let uv = i("texcoord", .type(.float2), nil), position = i("position", .type(.float3), nil)
        b.each("ramplr", "procedural2d", numbers, [i("valuel", .own), i("valuer", .own), uv], "mix({valuel}, {valuer}, clamp({texcoord}.x, 0.0, 1.0))")
        b.each("ramptb", "procedural2d", numbers, [i("valuet", .own), i("valueb", .own), uv], "mix({valueb}, {valuet}, clamp({texcoord}.y, 0.0, 1.0))")
        b.each("ramp4", "procedural2d", numbers, [i("valuetl", .own), i("valuetr", .own), i("valuebl", .own), i("valuebr", .own), uv],
               "mix(mix({valuebl}, {valuebr}, clamp({texcoord}.x, 0.0, 1.0)), mix({valuetl}, {valuetr}, clamp({texcoord}.x, 0.0, 1.0)), clamp({texcoord}.y, 0.0, 1.0))")
        b.each("splitlr", "procedural2d", numbers, [i("valuel", .own), i("valuer", .own), i("center", .scalar, 0.5), uv],
               "mix({valuel}, {valuer}, step({center}, {texcoord}.x))")
        b.each("splittb", "procedural2d", numbers, [i("valuet", .own), i("valueb", .own), i("center", .scalar, 0.5), uv],
               "mix({valueb}, {valuet}, step({center}, {texcoord}.y))")
        for type in plain {
            let count = type.componentCount ?? 1
            // MaterialX's: a number, three from one hash, or those and a number from elsewhere.
            func various(_ place: String, _ function: String, _ away: String, _ tail: String = "") -> String {
                switch count {
                case 1: "\(function)(\(place)\(tail))"
                case 2 where function == "sg_fractal3": "vec2(\(function)(\(place)\(tail)), \(function)(\(place) + \(away)\(tail)))"
                case 2: "\(function)v(\(place)\(tail)).xy"
                case 3: "\(function)v(\(place)\(tail))"
                default: "vec4(\(function)v(\(place)\(tail)), \(function)(\(place) + \(away)\(tail)))"
                }
            }
            // Of colours, by numbers.
            let strength: Port = type == .cgColor3 ? .type(.float3) : type == .cgColor4 ? .type(.float4) : .own
            for scaled in count == 1 ? [false] : [false, true] {
                // Scaled by one number, it's one number's noise.
                func noises(_ place: String, _ function: String, _ away: String, _ tail: String = "") -> String {
                    scaled ? "{T}(\(function)(\(place)\(tail)))" : various(place, function, away, tail)
                }
                // Four numbers' pivot in space moves with their amplitude too, but for the last.
                let moved = count == 4 && !scaled ? " + vec4(({amplitude} * {pivot}).xyz, 0.0)" : ""
                let name = suffix(type) + (scaled ? "FA" : ""), amplitude = i("amplitude", scaled ? .type(.float) : strength, 1)
                b.one("ND_noise2d_\(name)", "noise2d", "procedural2d", own: type, [amplitude, i("pivot", .scalar), uv], [("out", .own)],
                      ["out": "\(noises("{texcoord}", "sg_noise2", "vec2(19.0, 73.0)")) * {amplitude} + {pivot}"])
                b.one("ND_noise3d_\(name)", "noise3d", "procedural3d", own: type, [amplitude, i("pivot", .scalar), position], [("out", .own)],
                      ["out": "\(noises("{position}", "sg_noise3", "vec3(19.0, 73.0, 29.0)")) * {amplitude} + {pivot}\(moved)"])
                b.one("ND_fractal3d_\(name)", "fractal3d", "procedural3d", own: type,
                      [amplitude, i("octaves", .type(.int), 3), i("lacunarity", .type(.float), 2), i("diminish", .type(.float), 0.5), position], [("out", .own)],
                      ["out": "\(noises("{position}", "sg_fractal3", "vec3(19.0, 193.0, 17.0)", ", {octaves}, {lacunarity}, {diminish}")) * {amplitude}"])
            }
        }
        b.one("ND_cellnoise2d_float", "cellnoise2d", "procedural2d", own: .float, [uv], [("out", .own)], ["out": "sg_cell(sg_hash(ivec2(floor({texcoord}))))"])
        b.one("ND_cellnoise3d_float", "cellnoise3d", "procedural3d", own: .float, [position], [("out", .own)], ["out": "sg_cell(sg_hash(ivec3(floor({position}))))"])
        b.one("ND_worleynoise2d_float", "worleynoise2d", "procedural2d", own: .float, [uv, i("jitter", .own, 1)], [("out", .own)],
              ["out": "sg_worley2({texcoord}, {jitter}).x"])
        b.one("ND_worleynoise3d_float", "worleynoise3d", "procedural3d", own: .float, [position, i("jitter", .own, 1)], [("out", .own)],
              ["out": "sg_worley3({position}, {jitter}).x"])

        // MARK: What the compiler writes, from where it's drawing
        let space = s("space", "object")
        for function in ["position", "normal", "tangent", "bitangent"] {
            var inputs = [space]
            if function.hasSuffix("tangent") { inputs.append(Input(name: "index", port: .type(.int), value: 0, isUniform: true)) }
            b.one("ND_\(function)_vector3", function, "geometric", own: .float3, inputs, [("out", .own)], [:])
        }
        b.one("ND_realitykit_viewdirection_vector3", "realitykit_viewdirection", "realitykit", own: .float3, [s("space", "world")], [("out", .own)], [:])
        b.one("ND_realitykit_cameraposition_vector3", "realitykit_cameraposition", "realitykit", own: .float3, [s("space", "world")], [("out", .own)], [:])
        b.one("ND_updirection_vector3", "updirection", "global", own: .float3, [s("space", "world")], [("out", .own)], [:])
        var index = i("index", .type(.int))
        index.isUniform = true
        for type in [DataType.float2, .float3, .float4] {
            b.one("ND_texcoord_\(suffix(type))", "texcoord", "geometric", own: type, [index], [("out", .own)], [:])
        }
        for type in [DataType.cgColor3, .cgColor4, .float] {
            b.one("ND_geomcolor_\(suffix(type))", "geomcolor", "geometric", own: type, [index], [("out", .own)], [:])
        }
        for type in [DataType.bool, .int, .string] + numbers where type != .string {
            b.one("ND_geompropvalue_\(suffix(type))", "geompropvalue", "geometric", own: type, [s("geomprop"), i("default", .own)], [("out", .own)], [:])
            if !colors.contains(type) {
                b.one("ND_UsdPrimvarReader_\(suffix(type))", "UsdPrimvarReader", "geometric", own: type, [s("varname"), i("fallback", .own)], [("out", .own)], [:])
            }
        }
        b.one("ND_time_float", "time", "application", own: .float, [i("fps", .own, 24)], [("out", .own)], ["out": "scn_frame.time"])
        b.one("ND_frame_float", "frame", "application", own: .float, [], [("out", .own)], ["out": "floor(scn_frame.time * 24.0)"])
        for function in ["transformpoint", "transformvector", "transformnormal"] {
            b.one("ND_\(function)_vector3", function, "math", own: .float3, [i("in", .own), s("fromspace"), s("tospace")], [("out", .own)], [:])
        }
        b.one("ND_normalmap", "normalmap", "math", own: .float3, [i("in", .own, nil), s("space", "tangent"), i("scale", .scalar, 1), i("normal", .own, nil), i("tangent", .own, nil)],
              [("out", .own)], ["out": "sg_normalmap({in}, vec2({scale}), {normal}, {tangent})"])
        b.one("ND_normalmap_vector2", "normalmap", "math", own: .float3,
              [i("in", .own, nil), s("space", "tangent"), i("scale", .type(.float2), 1), i("normal", .own, nil), i("tangent", .own, nil)], [("out", .own)],
              ["out": "sg_normalmap({in}, {scale}, {normal}, {tangent})"])
        b.one("ND_normal_map_decode", "normal_map_decode", "math", own: .float3, [i("in", .own, nil)], [("out", .own)], ["out": "{in} * 2.0 - 1.0"])

        // Images. The compiler reads them by how their inputs say they're wrapped and filtered.
        let file = Input(name: "file", port: .type(.texture), value: nil)
        let ends = [s("framerange"), Input(name: "frameoffset", port: .type(.int), value: 0, isUniform: true), s("frameendaction", "constant")]
        for type in plain + [.half, .half2, .half3, .half4] {
            let modes = [s("uaddressmode", "periodic"), s("vaddressmode", "periodic"), s("filtertype", "linear")]
            b.one("ND_image_\(suffix(type))", "image", "texture2d", own: type, [file, s("layer"), i("default", .own), uv] + modes + ends, [("out", .own)], [:])
            b.one("ND_tiledimage_\(suffix(type))", "tiledimage", "texture2d", own: type,
                  [file, i("default", .own), uv, i("uvtiling", .type(.float2), 1), i("uvoffset", .type(.float2)), i("realworldimagesize", .type(.float2), 1),
                   i("realworldtilesize", .type(.float2), 1), s("filtertype", "linear")] + ends, [("out", .own)], [:])
        }
        b.one("ND_UsdUVTexture", "UsdUVTexture", "texture2d", own: .cgColor4,
              [file, i("st", .type(.float2), nil), s("wrapS", "periodic"), s("wrapT", "periodic"), i("fallback", .own), i("scale", .own, 1), i("bias", .own),
               // Not in Apple's library: files say it.
               s("sourceColorSpace", "auto")],
              [("r", .scalar), ("g", .scalar), ("b", .scalar), ("a", .scalar), ("rgb", .type(.cgColor3)), ("rgba", .own)], [:])

        // MARK: RealityKit's surface and geometry
        for (name, type, code) in [
            ("surface_model_position", DataType.float3, "position:object"), ("surface_world_position", .float3, "position:world"),
            ("surface_geometry_normal", .float3, "normal:world"), ("surface_geometry_tangent", .float3, "tangent:world"),
            ("surface_geometry_bitangent", .float3, "bitangent:world"), ("surface_view_direction", .float3, "view:world"),
            ("surface_uv0", .float2, "uv0"), ("surface_uv1", .float2, "uv1"), ("surface_color", .cgColor4, "color"), ("surface_time", .float, "time"),
            ("surface_model_to_world", .float4x4, "model_to_world"), ("surface_model_to_view", .float4x4, "model_to_view"),
            ("surface_world_to_view", .float4x4, "world_to_view"), ("surface_view_to_projection", .float4x4, "view_to_projection"),
            ("surface_projection_to_view", .float4x4, "projection_to_view"),
            ("geometry_modifier_position", .float3, "position:object"), ("geometry_modifier_normal", .float3, "normal:object"),
            ("geometry_modifier_bitangent", .float3, "bitangent:object"), ("geometry_modifier_color", .cgColor4, "color"),
            ("geometry_modifier_uv0", .float2, "uv0"), ("geometry_modifier_uv1", .float2, "uv1"), ("geometry_modifier_time", .float, "time"),
            ("geometry_modifier_model_to_world", .float4x4, "model_to_world"), ("geometry_modifier_world_to_model", .float4x4, "world_to_model"),
            ("geometry_modifier_model_to_view", .float4x4, "model_to_view"), ("geometry_modifier_view_to_projection", .float4x4, "view_to_projection"),
            ("geometry_modifier_projection_to_view", .float4x4, "projection_to_view"),
        ] {
            let words = name.split(separator: "_").dropFirst(name.hasPrefix("geometry") ? 2 : 1)
            let output = words.enumerated().map { $0 == 0 ? String($1) : $1.prefix(1).uppercased() + $1.dropFirst() }.joined()
            b.one("ND_realitykit_\(name)", "realitykit_\(name)", "realitykit", own: type, [], [(output, .own)], [output: "@" + code])
        }
        b.one("ND_realitykit_is_front_facing", "realitykit_is_front_facing", "realitykit", own: .bool, [], [("out", .own)], ["out": "gl_FrontFacing"])
        for type in numbers + [.int] {
            // One eye: what a single camera sees.
            b.each("realitykit_geometry_switch_cameraindex", "realitykit", [type], [i("mono", .own), i("left", .own), i("right", .own)], "{mono}")
        }

        addNumbers(to: &b)
        addPlaces(to: &b)
        addImages(to: &b)
        addUndrawn(to: &b)
        retypeHalves(&b)

        // MARK: Shaders
        func shader(_ name: String, _ function: String, _ inputs: [(String, DataType, [Float]?)], _ out: DataType = .surfaceShader, uniforms: Set<String> = []) {
            let definition = Definition(name: name, functionalName: function, group: "pbr", availability: [:], inputs: inputs.map { name, type, value in
                .init(name: name, type: type, isUniform: uniforms.contains(name), defaultValue: value.flatMap { .init(type, $0) })
            }, outputs: [.init(name: "out", type: out)])
            b.entries.append(Entry(definition: definition, code: [:], elements: [], type: out))
        }
        let white: [Float] = [1, 1, 1], black: [Float] = [0, 0, 0]
        let pbr: [(String, DataType, [Float]?)] = [
            ("baseColor", .cgColor3, [0.18, 0.18, 0.18]), ("emissiveColor", .cgColor3, black), ("normal", .float3, [0, 0, 1]), ("roughness", .float, [0.5]),
            ("metallic", .float, [0]), ("ambientOcclusion", .float, [1]), ("specular", .float, [0.5]), ("opacity", .float, [1]),
            ("opacityThreshold", .float, [0]), ("clearcoat", .float, [0]), ("clearcoatRoughness", .float, [0]), ("clearcoatNormal", .float3, [0, 0, 1]),
            ("hasPremultipliedAlpha", .bool, [0])]
        shader("ND_realitykit_pbr_surfaceshader", "realitykit_pbr_surfaceshader", pbr)
        shader("ND_realitykit_pbr_surfaceshader_2_0", "realitykit_pbr_surfaceshader", [
            ("baseColor", .cgColor3, [0.18, 0.18, 0.18]), ("emissiveColor", .cgColor3, black), ("normal", .float3, [0, 0, 1]), ("roughness", .float, [0.5]),
            ("metallic", .float, [0]), ("ambientOcclusion", .float, [1]), ("specular", .float, [0.5]), ("opacity", .float, [1]),
            ("opacityThreshold", .float, [0]), ("clearcoat", .float, [0]), ("clearcoatRoughness", .float, [0.01]), ("clearcoatNormal", .float3, [0, 0, 1]),
            ("subsurfaceWeight", .float, [0]), ("subsurfaceColor", .cgColor3, [0.8, 0.8, 0.8]), ("subsurfaceRadius", .float, [1]),
            ("subsurfaceRadiusScale", .cgColor3, [1, 0.5, 0.25]), ("subsurfaceScatterAnisotropy", .float, [0]), ("bentNormal", .float3, [0, 0, 1]),
            ("sheenColor", .cgColor3, black), ("bakedIndirectIrradiance", .cgColor3, [-1, -1, -1]), ("hasPremultipliedAlpha", .bool, [0]),
            ("baseDiffuseRoughness", .half, [0]), ("clearcoatIOR", .float, [1.6]), ("clearcoatAnisotropyLevel", .float, [0]), ("clearcoatAnisotropyAngle", .float, [0]),
            ("specularIOR", .float, [1.5]), ("specularAnisotropyLevel", .float, [0]), ("specularAnisotropyAngle", .float, [0]), ("specularColor", .cgColor3, white),
            ("specularWeight", .half, [1])], uniforms: ["hasPremultipliedAlpha"])
        shader("ND_realitykit_hair_surfaceshader", "realitykit_hair_surfaceshader", [
            ("baseColor", .cgColor3, black), ("opacity", .float, [1]), ("opacityThreshold", .float, [0]), ("ambientOcclusion", .float, [1]), ("normal", .float3, [0, 0, 1]),
            ("tangent", .float3, [0, 1, 0]), ("primarySpecularColor", .cgColor3, white), ("primarySpecular", .float, [0.5]), ("primaryRoughness", .float, [0.3]),
            ("primaryShift", .float, [0]), ("secondarySpecularColor", .cgColor3, black), ("secondarySpecular", .float, [0]), ("secondaryRoughness", .float, [0]),
            ("secondaryShift", .float, [0]), ("backlitColor", .cgColor3, black), ("backlitPower", .float, [10]), ("backlitScale", .float, [0]),
            ("shadowDensity", .float, [1]), ("hasPremultipliedAlpha", .bool, [0])], uniforms: ["hasPremultipliedAlpha"])
        shader("ND_realitykit_unlit_surfaceshader", "realitykit_unlit_surfaceshader",
               [("color", .cgColor3, white), ("opacity", .float, [1]), ("opacityThreshold", .float, [0]), ("applyPostProcessToneMap", .bool, [1]),
                ("hasPremultipliedAlpha", .bool, [0])])
        shader("ND_realitykit_occlusion_surfaceshader", "realitykit_occlusion", [])
        shader("ND_realitykit_portal_surface_shader", "realitykit_portal_surface_shader", [("opacity", .float, [1])])
        shader("ND_UsdPreviewSurface_surfaceshader", "UsdPreviewSurface",
               [("diffuseColor", .cgColor3, [0.18, 0.18, 0.18]), ("emissiveColor", .cgColor3, black), ("useSpecularWorkflow", .int, [0]),
                ("specularColor", .cgColor3, black), ("metallic", .float, [0]), ("roughness", .float, [0.5]), ("clearcoat", .float, [0]),
                ("clearcoatRoughness", .float, [0.01]), ("opacity", .float, [1]), ("opacityThreshold", .float, [0]), ("ior", .float, [1.5]),
                ("normal", .float3, [0, 0, 1]), ("displacement", .float, [0]), ("occlusion", .float, [1])])
        shader("ND_surface_unlit", "surface_unlit", [("emission", .float, [1]), ("emission_color", .cgColor3, white), ("transmission", .float, [0]),
                                                     ("transmission_color", .cgColor3, white), ("opacity", .float, [1])])
        for name in ["ND_standard_surface_surfaceshader", "ND_standard_surface_surfaceshader_100"] {
            shader(name, "standard_surface", [
                ("base", .float, [1]), ("base_color", .cgColor3, [0.8, 0.8, 0.8]), ("diffuse_roughness", .float, [0]), ("metalness", .float, [0]), ("specular", .float, [1]),
                ("specular_color", .cgColor3, white), ("specular_roughness", .float, [0.2]), ("specular_IOR", .float, [1.5]), ("specular_anisotropy", .float, [0]),
                ("specular_rotation", .float, [0]), ("transmission", .float, [0]), ("transmission_color", .cgColor3, white), ("transmission_depth", .float, [0]),
                ("transmission_scatter", .cgColor3, black), ("transmission_scatter_anisotropy", .float, [0]), ("transmission_dispersion", .float, [0]),
                ("transmission_extra_roughness", .float, [0]), ("subsurface", .float, [0]), ("subsurface_color", .cgColor3, white), ("subsurface_radius", .cgColor3, white),
                ("subsurface_scale", .float, [1]), ("subsurface_anisotropy", .float, [0]), ("sheen", .float, [0]), ("sheen_color", .cgColor3, white),
                ("sheen_roughness", .float, [0.3]), ("coat", .float, [0]), ("coat_color", .cgColor3, white), ("coat_roughness", .float, [0.1]), ("coat_anisotropy", .float, [0]),
                ("coat_rotation", .float, [0]), ("coat_IOR", .float, [1.5]), ("coat_normal", .float3, nil), ("coat_affect_color", .float, [0]),
                ("coat_affect_roughness", .float, [0]), ("thin_film_thickness", .float, [0]), ("thin_film_IOR", .float, [1.5]), ("emission", .float, [0]),
                ("emission_color", .cgColor3, white), ("opacity", .cgColor3, white), ("thin_walled", .bool, [0]), ("normal", .float3, nil), ("tangent", .float3, nil)])
        }
        let openPBR: [(String, DataType, [Float]?)] = [
            ("base_weight", .float, [1]), ("base_color", .cgColor3, [0.8, 0.8, 0.8]), ("base_diffuse_roughness", .float, [0]), ("base_metalness", .float, [0]),
            ("specular_weight", .float, [1]), ("specular_color", .cgColor3, white), ("specular_roughness", .float, [0.3]), ("specular_ior", .float, [1.5]),
            ("specular_roughness_anisotropy", .float, [0]), ("transmission_weight", .float, [0]), ("transmission_color", .cgColor3, white), ("transmission_depth", .float, [0]),
            ("transmission_scatter", .cgColor3, black), ("transmission_scatter_anisotropy", .float, [0]), ("transmission_dispersion_scale", .float, [0]),
            ("transmission_dispersion_abbe_number", .float, [20]), ("subsurface_weight", .float, [0]), ("subsurface_color", .cgColor3, [0.8, 0.8, 0.8]),
            ("subsurface_radius", .float, [1]), ("subsurface_radius_scale", .cgColor3, [1, 0.5, 0.25]), ("subsurface_scatter_anisotropy", .float, [0]),
            ("fuzz_weight", .float, [0]), ("fuzz_color", .cgColor3, white), ("fuzz_roughness", .float, [0.5]), ("coat_weight", .float, [0]), ("coat_color", .cgColor3, white),
            ("coat_roughness", .float, [0]), ("coat_roughness_anisotropy", .float, [0]), ("coat_ior", .float, [1.6]), ("coat_darkening", .float, [1]),
            ("thin_film_weight", .float, [0]), ("thin_film_thickness", .float, [0.5]), ("thin_film_ior", .float, [1.4]), ("emission_luminance", .float, [0]),
            ("emission_color", .cgColor3, white), ("geometry_opacity", .float, [1]), ("geometry_thin_walled", .bool, [0])]
        shader("ND_open_pbr_surface_surfaceshader", "open_pbr_surface",
               openPBR + [("geometry_normal", .float3, nil), ("geometry_coat_normal", .float3, nil), ("geometry_tangent", .float3, nil), ("geometry_coat_tangent", .float3, nil)])
        addTranslations(to: &b, openPBR: openPBR.filter { $0.0 != "transmission_dispersion_abbe_number" })
        let modifier: [(String, DataType, [Float]?)] = [
            ("modelPositionOffset", .float3, [0, 0, 0]), ("color", .cgColor4, nil), ("normal", .float3, nil), ("bitangent", .float3, nil),
            ("uv0", .float2, nil), ("uv1", .float2, nil)]
        let attributes: [(String, DataType, [Float]?)] = [("userAttribute", .float4, [0, 0, 0, 0])]
            + (0..<4).map { ("userAttributeHalf4_\($0)", .half4, [0, 0, 0, 0]) } + (0..<2).map { ("userAttributeHalf2_\($0)", .half2, [0, 0]) }
        let more: [(String, DataType, [Float]?)] = (2...7).map { ("uv\($0)", .float4, nil) }
        shader("ND_realitykit_geometrymodifier_vertexshader", "realitykit_geometrymodifier_vertexshader", modifier + attributes, .geometryModifier)
        shader("ND_realitykit_geometrymodifier_2_0_vertexshader", "realitykit_geometrymodifier_vertexshader", modifier + more, .geometryModifier)
        shader("ND_realitykit_portal_geometry_modifier", "realitykit_portal_geometry_modifier", modifier + more, .geometryModifier)
        matchPorts(&b)
        return b.entries
    }()

    static let definitions = entries.map(\.definition)

    private static let byName = Dictionary(entries.map { ($0.definition.name, $0) }, uniquingKeysWith: { first, _ in first })

    static subscript(name: String) -> Entry? { byName[name] }

    /// The functions the nodes' expressions call.
    static let functions = """
    vec2 sg_rotate2d(vec2 p, float degrees) {
        float a = radians(degrees), s = sin(a), c = cos(a);
        return vec2(c * p.x + s * p.y, c * p.y - s * p.x);
    }
    vec3 sg_rotate3d(vec3 p, float degrees, vec3 axis) {
        float a = radians(degrees), s = sin(a), c = cos(a);
        vec3 k = normalize(axis);
        return p * c + cross(k, p) * s + k * dot(k, p) * (1.0 - c);
    }
    // The level an image is read at, by how far apart pixels' places in it are.
    float sg_level(vec2 dx, vec2 dy) { return 0.5 * log2(max(max(dot(dx, dx), dot(dy, dy)), 1e-20)); }
    vec4 sg_range4(vec4 x, vec4 low, vec4 high, vec4 gamma, vec4 outLow, vec4 outHigh, bool clamps) {
        vec4 t = (x - low) / (high - low);
        t = sign(t) * pow(abs(t), 1.0 / gamma);
        vec4 y = outLow + t * (outHigh - outLow);
        return clamps ? min(max(y, outLow), outHigh) : y;
    }
    float sg_range(float x, float l, float h, float g, float a, float b, bool c) { return sg_range4(vec4(x), vec4(l), vec4(h), vec4(g), vec4(a), vec4(b), c).x; }
    vec2 sg_range(vec2 x, vec2 l, vec2 h, vec2 g, vec2 a, vec2 b, bool c) { return sg_range4(x.xyxy, l.xyxy, h.xyxy, g.xyxy, a.xyxy, b.xyxy, c).xy; }
    vec3 sg_range(vec3 x, vec3 l, vec3 h, vec3 g, vec3 a, vec3 b, bool c) { return sg_range4(x.xyzz, l.xyzz, h.xyzz, g.xyzz, a.xyzz, b.xyzz, c).xyz; }
    vec4 sg_range(vec4 x, vec4 l, vec4 h, vec4 g, vec4 a, vec4 b, bool c) { return sg_range4(x, l, h, g, a, b, c); }
    float sg_burn(float f, float b) { return abs(f) < 1e-8 ? 0.0 : 1.0 - (1.0 - b) / f; }
    vec3 sg_burn(vec3 f, vec3 b) { return vec3(sg_burn(f.x, b.x), sg_burn(f.y, b.y), sg_burn(f.z, b.z)); }
    vec4 sg_burn(vec4 f, vec4 b) { return vec4(sg_burn(f.xyz, b.xyz), sg_burn(f.w, b.w)); }
    float sg_dodge(float f, float b) { return abs(1.0 - f) < 1e-8 ? 0.0 : b / (1.0 - f); }
    vec3 sg_dodge(vec3 f, vec3 b) { return vec3(sg_dodge(f.x, b.x), sg_dodge(f.y, b.y), sg_dodge(f.z, b.z)); }
    vec4 sg_dodge(vec4 f, vec4 b) { return vec4(sg_dodge(f.xyz, b.xyz), sg_dodge(f.w, b.w)); }
    vec3 sg_normalmap(vec3 value, vec2 scale, vec3 normal, vec3 tangent) {
        vec3 v = (value * 2.0 - 1.0) * vec3(scale, 1.0);
        return normalize(tangent * v.x + normalize(cross(normal, tangent)) * v.y + normal * v.z);
    }
    vec3 sg_coat_darkening(vec3 albedo, float ior, float weight) {
        float f = (ior - 1.0) / (ior + 1.0), k = 1.0 - (1.0 - f * f) / (ior * ior);
        return mix(vec3(1.0), (1.0 - k) / (1.0 - albedo * k), weight);
    }
    vec3 sg_rgb_to_hsv(vec3 c) {
        vec4 p = mix(vec4(c.bg, -1.0, 2.0 / 3.0), vec4(c.gb, 0.0, -1.0 / 3.0), step(c.b, c.g));
        vec4 q = mix(vec4(p.xyw, c.r), vec4(c.r, p.yzx), step(p.x, c.r));
        float d = q.x - min(q.w, q.y);
        return vec3(abs(q.z + (q.w - q.y) / (6.0 * d + 1e-10)), d / (q.x + 1e-10), q.x);
    }
    vec3 sg_hsv_to_rgb(vec3 c) {
        vec3 p = abs(fract(c.xxx + vec3(1.0, 2.0 / 3.0, 1.0 / 3.0)) * 6.0 - 3.0);
        return c.z * mix(vec3(1.0), clamp(p - 1.0, 0.0, 1.0), c.y);
    }
    vec3 sg_hsv_adjust(vec3 c, vec3 amount) {
        vec3 hsv = sg_rgb_to_hsv(c);
        return sg_hsv_to_rgb(vec3(hsv.x + amount.x, hsv.yz * amount.yz));
    }
    """

    /// Slices of arrays, volumes and cubes, which materials' images hold one below another. Wraps: 0 repeats, 1 clamps, 2 mirrors, 3 is clear.
    static let slices = """
    int sg_wrapped(int i, int n, int wrap) {
        if (wrap == 0) return ((i % n) + n) % n;
        if (wrap == 1) return clamp(i, 0, n - 1);
        if (wrap == 2) { int m = ((i % (2 * n)) + 2 * n) % (2 * n); return m < n ? m : 2 * n - 1 - m; }
        return i < 0 || i >= n ? -1 : i;
    }
    vec4 sg_texel(sampler2D image, ivec3 at, ivec3 size, ivec3 wraps) {
        at = ivec3(sg_wrapped(at.x, size.x, wraps.x), sg_wrapped(at.y, size.y, wraps.y), sg_wrapped(at.z, size.z, wraps.z));
        if (min(at.x, min(at.y, at.z)) < 0) return vec4(0.0);
        return texelFetch(image, ivec2(at.x, at.y + at.z * size.y), 0);
    }
    vec4 sg_plane(sampler2D image, vec2 at, int slice, ivec3 size, ivec3 wraps, bool blends) {
        if (!blends) return sg_texel(image, ivec3(ivec2(floor(at)), slice), size, wraps);
        ivec2 i = ivec2(floor(at - 0.5));
        vec2 f = fract(at - 0.5);
        return mix(mix(sg_texel(image, ivec3(i, slice), size, wraps), sg_texel(image, ivec3(i + ivec2(1, 0), slice), size, wraps), f.x),
                   mix(sg_texel(image, ivec3(i + ivec2(0, 1), slice), size, wraps), sg_texel(image, ivec3(i + ivec2(1, 1), slice), size, wraps), f.x), f.y);
    }
    ivec3 sg_size(sampler2D image, int count) { ivec2 whole = textureSize(image, 0); return ivec3(whole.x, whole.y / max(count, 1), max(count, 1)); }
    vec4 sg_slice(sampler2D image, vec2 at, int slice, int count, ivec3 wraps, bool blends) {
        ivec3 size = sg_size(image, count);
        return sg_plane(image, at, clamp(slice, 0, size.z - 1), size, ivec3(wraps.xy, 1), blends);
    }
    vec4 sg_volume(sampler2D image, vec3 at, int count, ivec3 wraps, bool blends) {
        ivec3 size = sg_size(image, count);
        if (!blends) return sg_plane(image, at.xy, int(floor(at.z)), size, wraps, false);
        int k = int(floor(at.z - 0.5));
        return mix(sg_plane(image, at.xy, k, size, wraps, true), sg_plane(image, at.xy, k + 1, size, wraps, true), fract(at.z - 0.5));
    }
    // By Metal's faces: +x, -x, +y, -y, +z and -z.
    int sg_face(vec3 d, out vec3 f) {
        vec3 a = abs(d);
        int face;
        if (a.x >= a.y && a.x >= a.z) { face = d.x > 0.0 ? 0 : 1; f = vec3(d.x > 0.0 ? -d.z : d.z, -d.y, a.x); }
        else if (a.y >= a.z) { face = d.y > 0.0 ? 2 : 3; f = vec3(d.x, d.y > 0.0 ? d.z : -d.z, a.y); }
        else { face = d.z > 0.0 ? 4 : 5; f = vec3(d.z > 0.0 ? d.x : -d.x, -d.y, a.z); }
        return face;
    }
    // A face's texel, or, past its edge, the face's beside it.
    vec4 sg_beside(sampler2D image, ivec2 at, int face, ivec3 size) {
        if (at.x < 0 || at.y < 0 || at.x >= size.x || at.y >= size.y) {
            vec2 p = (vec2(at) + 0.5) / vec2(size.xy) * 2.0 - 1.0;
            vec3 f, d = face == 0 ? vec3(1.0, -p.y, -p.x) : face == 1 ? vec3(-1.0, -p.y, p.x) : face == 2 ? vec3(p.x, 1.0, p.y)
                : face == 3 ? vec3(p.x, -1.0, -p.y) : face == 4 ? vec3(p.x, -p.y, 1.0) : vec3(-p.x, -p.y, -1.0);
            face = sg_face(d, f);
            at = ivec2((f.xy / f.z * 0.5 + 0.5) * vec2(size.xy));
        }
        return sg_texel(image, ivec3(at, face), size, ivec3(1));
    }
    vec4 sg_cube(sampler2D image, vec3 d, int count, bool blends) {
        vec3 f;
        int face = sg_face(d, f);
        ivec3 size = sg_size(image, count);
        vec2 at = (f.xy / max(f.z, 1e-20) * 0.5 + 0.5) * vec2(size.xy);
        if (!blends) return sg_texel(image, ivec3(ivec2(at), face), size, ivec3(1));
        ivec2 i = ivec2(floor(at - 0.5));
        vec2 w = fract(at - 0.5);
        return mix(mix(sg_beside(image, i, face, size), sg_beside(image, i + ivec2(1, 0), face, size), w.x),
                   mix(sg_beside(image, i + ivec2(0, 1), face, size), sg_beside(image, i + ivec2(1, 1), face, size), w.x), w.y);
    }
    """

    /// MaterialX's noise, whose values its files expect: Bob Jenkins' hash of a cell, and Perlin's gradients, cells and Worley's
    /// distances from it. Kept apart, as few graphs read it.
    static let noise = """
    uint sg_rotated(uint x, int k) { return (x << uint(k)) | (x >> uint(32 - k)); }
    uint sg_finished(uint a, uint b, uint c) {
        c ^= b; c -= sg_rotated(b, 14);
        a ^= c; a -= sg_rotated(c, 11);
        b ^= a; b -= sg_rotated(a, 25);
        c ^= b; c -= sg_rotated(b, 16);
        a ^= c; a -= sg_rotated(c, 4);
        b ^= a; b -= sg_rotated(a, 14);
        c ^= b; c -= sg_rotated(b, 24);
        return c;
    }
    uint sg_hash(ivec2 p) { uint s = 0xdeadbeefu + 8u + 13u; return sg_finished(s + uint(p.x), s + uint(p.y), s); }
    uint sg_hash(ivec3 p) { uint s = 0xdeadbeefu + 12u + 13u; return sg_finished(s + uint(p.x), s + uint(p.y), s + uint(p.z)); }
    uint sg_hash(ivec4 p) {
        uint s = 0xdeadbeefu + 16u + 13u;
        uint a = s + uint(p.x), b = s + uint(p.y), c = s + uint(p.z);
        a -= c; a ^= sg_rotated(c, 4); c += b;
        b -= a; b ^= sg_rotated(a, 6); a += c;
        c -= b; c ^= sg_rotated(b, 8); b += a;
        a -= c; a ^= sg_rotated(c, 16); c += b;
        b -= a; b ^= sg_rotated(a, 19); a += c;
        c -= b; c ^= sg_rotated(b, 4); b += a;
        return sg_finished(a + uint(p.w), b, c);
    }
    float sg_cell(uint hash) { return float(hash) / 4294967295.0; }
    float sg_signed(float v, uint isNegative) { return isNegative != 0u ? -v : v; }
    float sg_slope(uint hash, vec2 p) {
        uint h = hash & 7u;
        vec2 q = h < 4u ? p : p.yx;
        return sg_signed(q.x, h & 1u) + sg_signed(2.0 * q.y, h & 2u);
    }
    float sg_slope(uint hash, vec3 p) {
        uint h = hash & 15u;
        float u = h < 8u ? p.x : p.y, v = h < 4u ? p.y : (h == 12u || h == 14u) ? p.x : p.z;
        return sg_signed(u, h & 1u) + sg_signed(v, h & 2u);
    }
    vec3 sg_slopes(uint h, vec2 p) { return vec3(sg_slope(h & 255u, p), sg_slope((h >> 8u) & 255u, p), sg_slope((h >> 16u) & 255u, p)); }
    vec3 sg_slopes(uint h, vec3 p) { return vec3(sg_slope(h & 255u, p), sg_slope((h >> 8u) & 255u, p), sg_slope((h >> 16u) & 255u, p)); }
    float sg_noise2(vec2 p) {
        ivec2 i = ivec2(floor(p));
        vec2 f = fract(p), w = f * f * f * (f * (f * 6.0 - 15.0) + 10.0);
        float low = mix(sg_slope(sg_hash(i), f), sg_slope(sg_hash(i + ivec2(1, 0)), f - vec2(1.0, 0.0)), w.x);
        float high = mix(sg_slope(sg_hash(i + ivec2(0, 1)), f - vec2(0.0, 1.0)), sg_slope(sg_hash(i + ivec2(1, 1)), f - vec2(1.0, 1.0)), w.x);
        return 0.6616 * mix(low, high, w.y);
    }
    vec3 sg_noise2v(vec2 p) {
        ivec2 i = ivec2(floor(p));
        vec2 f = fract(p), w = f * f * f * (f * (f * 6.0 - 15.0) + 10.0);
        vec3 low = mix(sg_slopes(sg_hash(i), f), sg_slopes(sg_hash(i + ivec2(1, 0)), f - vec2(1.0, 0.0)), w.x);
        vec3 high = mix(sg_slopes(sg_hash(i + ivec2(0, 1)), f - vec2(0.0, 1.0)), sg_slopes(sg_hash(i + ivec2(1, 1)), f - vec2(1.0, 1.0)), w.x);
        return 0.6616 * mix(low, high, w.y);
    }
    float sg_noise3(vec3 p) {
        ivec3 i = ivec3(floor(p));
        vec3 f = fract(p), w = f * f * f * (f * (f * 6.0 - 15.0) + 10.0);
        float sum = 0.0;
        for (int k = 0; k < 8; k++) {
            ivec3 o = ivec3(k & 1, (k >> 1) & 1, (k >> 2) & 1);
            vec3 d = vec3(o), s = mix(1.0 - w, w, d);
            sum += s.x * s.y * s.z * sg_slope(sg_hash(i + o), f - d);
        }
        return 0.9820 * sum;
    }
    vec3 sg_noise3v(vec3 p) {
        ivec3 i = ivec3(floor(p));
        vec3 f = fract(p), w = f * f * f * (f * (f * 6.0 - 15.0) + 10.0), sum = vec3(0.0);
        for (int k = 0; k < 8; k++) {
            ivec3 o = ivec3(k & 1, (k >> 1) & 1, (k >> 2) & 1);
            vec3 d = vec3(o), s = mix(1.0 - w, w, d);
            sum += s.x * s.y * s.z * sg_slopes(sg_hash(i + o), f - d);
        }
        return 0.9820 * sum;
    }
    float sg_fractal3(vec3 p, int octaves, float lacunarity, float diminish) {
        float sum = 0.0, amplitude = 1.0;
        for (int i = 0; i < octaves && i < 16; i++) {
            sum += amplitude * sg_noise3(p);
            amplitude *= diminish;
            p *= lacunarity;
        }
        return sum;
    }
    vec3 sg_fractal3v(vec3 p, int octaves, float lacunarity, float diminish) {
        vec3 sum = vec3(0.0);
        float amplitude = 1.0;
        for (int i = 0; i < octaves && i < 16; i++) {
            sum += amplitude * sg_noise3v(p);
            amplitude *= diminish;
            p *= lacunarity;
        }
        return sum;
    }
    vec3 sg_nearest(vec3 found, float d) {
        if (d < found.x) return vec3(d, found.xy);
        if (d < found.y) return vec3(found.x, d, found.y);
        return vec3(found.xy, min(found.z, d));
    }
    // The distances to the nearest three cells' points.
    vec3 sg_worley2(vec2 p, float jitter) {
        ivec2 i = ivec2(floor(p));
        vec2 f = fract(p);
        vec3 found = vec3(1e6);
        for (int k = 0; k < 9; k++) {
            ivec2 o = ivec2(k % 3, k / 3) - 1;
            vec2 at = vec2(sg_cell(sg_hash(ivec3(i + o, 0))), sg_cell(sg_hash(ivec3(i + o, 1))));
            vec2 d = vec2(o) + (at - 0.5) * jitter + 0.5 - f;
            found = sg_nearest(found, dot(d, d));
        }
        return sqrt(found);
    }
    vec3 sg_worley3(vec3 p, float jitter) {
        ivec3 i = ivec3(floor(p));
        vec3 f = fract(p), found = vec3(1e6);
        for (int k = 0; k < 27; k++) {
            ivec3 o = ivec3(k % 3, (k / 3) % 3, k / 9) - 1;
            vec3 at = vec3(sg_cell(sg_hash(ivec4(i + o, 0))), sg_cell(sg_hash(ivec4(i + o, 1))), sg_cell(sg_hash(ivec4(i + o, 2))));
            vec3 d = vec3(o) + (at - 0.5) * jitter + 0.5 - f;
            found = sg_nearest(found, dot(d, d));
        }
        return sqrt(found);
    }
    """
}

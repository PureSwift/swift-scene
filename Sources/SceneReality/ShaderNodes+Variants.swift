import SceneCore

/// The nodes and ports that don't follow from a function and a type, as Apple's node library lists them.
extension ShaderNodes {

    /// Nodes that take and give nothing but numbers.
    static func addNumbers(to b: inout Builder) {
        let halves: [DataType] = [.half, .half2, .half3, .half4]
        for type in halves {
            b.one("ND_absval_\(suffix(type))_v2", "absval", "math", own: type, [i("in", .own)], [("out", .own)], ["out": "abs({in})"])
        }
        for type in halves.dropFirst() {
            b.one("ND_mix_half_\(suffix(type))", "mix", "compositing", own: type, [i("fg", .own), i("bg", .own), i("mix", .scalar)], [("out", .own)],
                  ["out": "mix({bg}, {fg}, {mix})"])
        }
        b.one("ND_multiply_matrix44_vector4", "multiply", "math", own: .float4, [i("in1", .type(.float4x4), 1), i("in2", .own, 1)], [("out", .own)],
              ["out": "{in1} * {in2}"])
        for type in matrices {
            b.one("ND_divide_\(suffix(type))", "divide", "math", own: type, [i("in1", .own, 1), i("in2", .own, 1)], [("out", .own)], ["out": "{in1} * inverse({in2})"])
        }
        for type in floats {
            let name = suffix(type), xy = [i("x", .own), i("y", .own, 1)]
            b.one("ND_MTL_isnormal_\(name)", "MTL_isnormal", "realitykit", own: type, [i("x", .own)], [("out", .type(.bool))],
                  ["out": "(abs({x}) >= 1.17549435e-38 && !isinf({x}) && !isnan({x}))"])
            b.one("ND_MTL_isordered_\(name)", "MTL_isordered", "realitykit", own: type, xy, [("out", .type(.bool))], ["out": "!(isnan({x}) || isnan({y}))"])
            b.one("ND_MTL_isunordered_\(name)", "MTL_isunordered", "realitykit", own: type, xy, [("out", .type(.bool))], ["out": "(isnan({x}) || isnan({y}))"])
        }
        b.one("ND_MTL_median3_integer", "MTL_median3", "math", own: .int, [i("x", .own), i("y", .own), i("z", .own)], [("out", .own)],
              ["out": "max(min({x}, {y}), min(max({x}, {y}), {z}))"])
        b.one("ND_MTL_select_integer", "MTL_select", "conditional", own: .int, [i("a", .own), i("b", .own, 1), i("c", .type(.bool))], [("out", .own)],
              ["out": "{c} ? {b} : {a}"])
        let picks = (1...9).map { "({which} < \($0).0) ? {in\($0)} : " }.joined()
        b.one("ND_switch_halfH", "switch", "conditional", own: .half, (1...10).map { i("in\($0)", .own) } + [i("which", .own)], [("out", .own)], ["out": picks + "{in10}"])
        b.one("ND_separate2_color4CF", "separate4", "channel", own: .cgColor4, [i("in", .own)], [("outrgb", .type(.cgColor3)), ("outa", .scalar)],
              ["outrgb": "{in}.rgb", "outa": "{in}.a"])
        b.one("ND_open_pbr_anisotropy", "open_pbr_anisotropy", "pbr", own: .float, [i("roughness", .own), i("anisotropy", .own)], [("out", .type(.float2))],
              ["out": "{roughness} * {roughness} * sqrt(2.0 / (1.0 + (1.0 - {anisotropy}) * (1.0 - {anisotropy}))) * vec2(1.0, 1.0 - {anisotropy})"])
        let place = i("texcoord", .type(.float2), nil)
        b.one("ND_tile_value_matrix22_color3", "tile", "realitykit_test", own: .cgColor3, [i("in", .type(.float2x2)), place], [("out", .own)],
              ["out": "vec3({in}[fract({texcoord}.x) >= 0.5 ? 1 : 0][fract({texcoord}.y) >= 0.5 ? 0 : 1])"])
        for (type, part) in [(DataType.float2, "vec2(%.xy)"), (.float3, "%")] {
            b.one("ND_worleynoise2d_\(suffix(type))", "worleynoise2d", "procedural2d", own: type, [place, i("jitter", .type(.float), 1)], [("out", .own)],
                  ["out": part.replacing("%", with: "sg_worley2({texcoord}, {jitter})")])
            b.one("ND_worleynoise3d_\(suffix(type))", "worleynoise3d", "procedural3d", own: type, [i("position", .type(.float3), nil), i("jitter", .type(.float), 1)],
                  [("out", .own)], ["out": part.replacing("%", with: "sg_worley3({position}, {jitter})")])
        }
        // What Apple's Mac renderer gives, whatever they take.
        b.one("ND_ambientocclusion_float", "ambientocclusion", "global", own: .float, [i("coneangle", .own, 90), i("maxdistance", .own, 1e38)], [("out", .own)], ["out": "1.0"])
        b.one("ND_heighttonormal_vector3", "heighttonormal", "convolution2d", own: .float3, [i("in", .scalar), i("scale", .scalar, 1)], [("out", .own)],
              ["out": "vec3(0.0, 1.0, 0.0)"])
    }

    /// Nodes that read what's being drawn.
    static func addPlaces(to b: inout Builder) {
        func give(_ name: String, _ outputs: [(String, DataType, String)], _ inputs: [Input] = [], function: String? = nil) {
            b.one("ND_realitykit_" + name, function ?? "realitykit_" + name, "realitykit", own: outputs[0].1, inputs, outputs.map { ($0.0, .type($0.1)) },
                  Dictionary(uniqueKeysWithValues: outputs.compactMap { $0.2.isEmpty ? nil : ($0.0, $0.2) }))
        }
        give("background_blur_color3", [("out", .cgColor3, "vec3(0.1)")], function: "realitykit_surface_background_blur_color3")
        give("background_blur_color4", [("out", .cgColor4, "vec4(0.1, 0.1, 0.1, 1.0)")], function: "realitykit_surface_background_blur_color4")
        // Nothing's looked at on a Mac.
        give("hover_state", [("intensity", .float, "0.0"), ("position", .float3, "vec3(-1e38)"), ("timeSinceHoverStart", .float, "0.0"), ("isActive", .bool, "false")])
        // Light spills from a docked video, in a headset.
        for (name, inputs) in [
            ("diffuse", [i("emitterUV", .type(.float2), nil), i("attenuationUV", .type(.float2), nil), Input(name: "attenuationMap", port: .type(.texture))]),
            ("diffuse_for_pfrm_content", [i("emitterUV", .type(.float2), nil), i("attenuationUV", .type(.float2), nil),
                                          i("attenuationUVStart", .type(.float2)), i("attenuationUVEnd", .type(.float2)), Input(name: "attenuationMap", port: .type(.texture))]),
            ("specular", [i("reflection_origin", .type(.float3), nil), i("unreflected_direction", .type(.float3)), i("normal", .type(.float3), nil),
                          i("antialiasingStrength", .type(.float2), 0.01)]),
            ("specular_ggx", [i("reflection_origin", .type(.float3), nil), i("unreflected_direction", .type(.float3)), i("normal", .type(.float3), nil),
                              i("antialiasingStrength", .type(.float2), 0.01), i("roughness", .type(.float)), i("samples", .type(.int), 8)]),
        ] {
            give("light_spill_" + name, [("out", .cgColor4, "vec4(0.0)")], inputs)
        }
        b.setDefault(["ND_realitykit_light_spill_specular", "ND_realitykit_light_spill_specular_ggx"], "unreflected_direction", [0, 0, 1])
        b.setDefault(["ND_realitykit_light_spill_diffuse_for_pfrm_content"], "attenuationUVStart", [0, 1])
        b.setDefault(["ND_realitykit_light_spill_diffuse_for_pfrm_content"], "attenuationUVEnd", [1, 0])
        give("instance_id", [("out", .int, "@instance")])
        give("barycentric_vector3", [("out", .float3, "")], function: "realitykit_barycentric")
        give("surface_screen_position", [("screenPosition", .float4, "@screen")])
        give("surface_tangent_space_normal", [("tangentSpaceNormal", .float3, "vec3(0.0, 0.0, 1.0)")])
        give("environment_radiance", [("diffuseRadiance", .cgColor3, ""), ("specularRadiance", .cgColor3, "")],
             [i("baseColor", .type(.cgColor3), 1), i("roughness", .type(.half)), i("specular", .type(.half)), i("metallic", .type(.half)), i("normal", .type(.float3), nil)])
        give("geometry_modifier_vertex_id", [("vertexId", .int, "gl_VertexID")])
        give("geometry_modifier_normal_to_world", [("normalToWorld", .float3x3, "transpose(mat3(scn_node.inverseModelTransform))")])

        // A mesh's or a geometry modifier's own values, which Apple's refuses to build with outside a `CustomMaterial`, except where
        // a surface reads what its geometry gave.
        let attributes: [(String, DataType)] = [("", .float4), ("_half4_0", .half4), ("_half4_1", .half4), ("_half4_2", .half4), ("_half4_3", .half4),
                                                ("_half2_0", .half2), ("_half2_1", .half2)]
        for (name, type) in attributes {
            give("surface_custom_attribute" + name, [("customAttribute", type, "")])
            give("geometry_modifier_custom_attribute" + name, [("customAttribute", type, "")])
        }
        for (name, output, type) in [("model_position_offset", "modelPositionOffset", DataType.float3), ("uv0_offset", "uv0Offset", .float2),
                                     ("uv1_offset", "uv1Offset", .float2), ("uv0_transform", "uv0Transform", .float2x2), ("uv1_transform", "uv1Transform", .float2x2),
                                     ("custom_parameter", "customParameter", .float4)] {
            give("geometry_modifier_" + name, [(output, type, "")])
        }
        for (name, output, type) in [("ambient_occlusion", "ambientOcclusion", DataType.float), ("base_color", "baseColor", .cgColor3), ("clearcoat", "clearcoat", .float),
                                     ("clearcoat_roughness", "clearcoatRoughness", .float), ("custom_parameter", "customParameter", .float4),
                                     ("emissive_color", "emissiveColor", .cgColor3), ("metallic", "metallic", .float), ("opacity", "opacity", .float),
                                     ("roughness", "roughness", .float), ("specular", "specular", .float)] {
            give("surface_" + name, [(output, type, "")])
        }
        for (name, output, type) in [("base_color_tint", "baseColorTint", DataType.cgColor3), ("clearcoat_roughness_scale", "clearcoatRoughnessScale", .float),
                                     ("clearcoat_scale", "clearcoatScale", .float), ("emissive_color", "emissiveColor", .cgColor3),
                                     ("metallic_scale", "metallicScale", .float), ("opacity_scale", "opacityScale", .float),
                                     ("opacity_threshold", "opacityThreshold", .float), ("roughness_scale", "roughnessScale", .float),
                                     ("specular_scale", "specularScale", .float)] {
            give("material_parameters_" + name, [(output, type, "")])
        }
    }

    /// Nodes that read images.
    static func addImages(to b: inout Builder) {
        let file = Input(name: "file", port: .type(.texture)), uv = i("texcoord", .type(.float2), nil), direction = i("texcoord", .type(.float3), nil)
        let colors4: [DataType] = [.cgColor4, .float4], allColors: [DataType] = [.cgColor3] + colors4
        func u(_ name: String, _ type: DataType, _ value: Float?) -> Input {
            var input = i(name, .type(type), value)
            input.isUniform = true
            return input
        }
        let filters = [s("mag_filter", "linear"), s("min_filter", "linear"), s("mip_filter", "linear")]
        let level = i("dynamic_min_lod_clamp", .type(.float)), limits = [u("max_anisotropy", .int, 1), u("max_lod_clamp", .float, 65504), u("min_lod_clamp", .float, 0)]
        func wraps(_ names: [String]) -> [Input] { names.map { s($0 + "_wrap_mode", "clamp_to_edge") } + [s("border_color", "transparent_black")] }

        for type in numbers {
            let address = [s("coord", "normalized"), s("s_address", "repeat"), s("t_address", "repeat"), s("border_color", "transparent_black")] + filters
                + [u("max_anisotropy", .int, nil), u("lod_min", .float, nil), u("lod_max", .float, nil)]
            let bias = i("bias", .type(.float)), least = i("min_lod_clamp", .type(.float))
            let gradients = [i("gradient2d_x", .type(.float2)), i("gradient2d_y", .type(.float2))]
            for (name, extra) in [("", []), ("lod_", [i("level", .type(.float))]), ("bias_", [bias]), ("bias_min_lod_clamp_", [bias, least]), ("gradient2d_", gradients),
                                  ("gradient2d_min_lod_clamp_", gradients + [least]), ("min_lod_clamp_", [least])] as [(String, [Input])] {
                b.one("ND_realitykit_image_\(name)\(suffix(type))", "realitykit_image", "realitykit", own: type, [file, i("default", .own), uv] + extra + address,
                      [("out", .own)], [:])
            }
        }
        // In two dimensions, a slice of an array's, and three.
        for (kind, letters, place, shift) in [("2D", ["u", "v"], uv, DataType.int2), ("2DArray", ["u", "v"], uv, .int2), ("3D", ["u", "v", "w"], direction, .int3)] {
            let is3D = kind == "3D", isArray = kind == "2DArray"
            let vector: DataType = is3D ? .float3 : .float2, gradient = is3D ? "gradient3d" : "gradient"
            let gradients = [i(gradient + "_dPdx", .type(vector)), i(gradient + "_dPdy", .type(vector))]
            let slice = isArray ? [i("index", .type(.int))] : [], offset = i("offset", .type(shift))
            for type in allColors {
                for (name, more) in [("", [i("bias", .type(.float)), level]), ("LOD", [i("lod", .type(.float))]), ("Gradient", [level] + gradients)] as [(String, [Input])] {
                    let flip = is3D ? [] : [u("no_flip_v", .bool, 0)]
                    b.one("ND_RealityKitTexture\(kind)\(name)_\(suffix(type))", "RealityKitTexture\(kind)\(name)", "realitykit", own: type,
                          [file] + wraps(letters) + filters + limits + [i("default", .own), place] + slice + flip + more + [offset], [("out", .own)], [:])
                    b.one("ND_RealityKitTexture\(kind)Pixel\(name)_\(suffix(type))", "RealityKitTexture\(kind)Pixel\(name)", "realitykit", own: type,
                          [file] + wraps(letters) + [s("filter", "linear")] + limits + [i("default", .own), place] + slice + more + [offset], [("out", .own)], [:])
                }
            }
        }
        let gradients = [i("gradientcube_dPdx", .type(.float3)), i("gradientcube_dPdy", .type(.float3))]
        for type in colors4 {
            for (name, more) in [("", [i("bias", .type(.float)), level]), ("LOD", [i("lod", .type(.float))]), ("Gradient", [level] + gradients)] as [(String, [Input])] {
                b.one("ND_RealityKitTextureCube\(name)_\(suffix(type))", "RealityKitTextureCube\(name)", "realitykit", own: type,
                      [file] + wraps(["u", "v"]) + filters + limits + [i("default", .own), direction] + more, [("out", .own)], [:])
            }
            let x = i("x", .type(.int)), y = i("y", .type(.int)), lod = i("lod", .type(.int))
            for (name, places) in [("", [x, y]), ("2DArray", [i("index", .type(.int)), x, y]), ("3D", [x, y, i("z", .type(.int))])] {
                b.one("ND_RealityKitTexture\(name)Read_\(suffix(type))", "RealityKitTexture\(name)Read", "realitykit", own: type, [file, i("default", .own)] + places + [lod],
                      [("out", .own)], [:])
            }
        }
        for shape in ["2d", "3d", "cube"] {
            for precision in ["float", "half"] {
                b.one("ND_RealityKitImageInfo_texture\(shape)\(precision)", "RealityKitImageInfo", "realitykit", own: .int, [file],
                      [("width", .own), ("height", .own), ("num_mip_levels", .own)], [:])
            }
        }
        let ends = [s("framerange"), u("frameoffset", .int, 0), s("frameendaction", "constant")]
        for type in numbers where scalar(type) != .half {
            b.one("ND_realitykit_cubeimage_\(suffix(type))", "realitykit_cubeimage", "realitykit", own: type, [file, i("default", .own), direction, s("filtertype", "closest")],
                  [("out", .own)], [:])
            b.one("ND_triplanarprojection_\(suffix(type))", "triplanarprojection", "texture3d", own: type,
                  ["x", "y", "z"].map { Input(name: "file" + $0, port: .type(.texture)) } + ["x", "y", "z"].map { s("layer" + $0) }
                    + [i("default", .own), i("position", .type(.float3), nil), i("normal", .type(.float3), nil), s("filtertype", "linear")] + ends, [("out", .own)], [:])
        }
        b.one("ND_constant_filename", "constant", "procedural", own: .texture, [Input(name: "value", port: .own)], [("out", .own)], ["out": "{value}"])
        b.one("ND_dot_filename", "dot", "organization", own: .texture, [Input(name: "in", port: .own), s("note")], [("out", .own)], ["out": "{in}"])
    }

    /// Nodes that Apple's lists and builds no material with: they're listed, and not drawn.
    static func addUndrawn(to b: inout Builder) {
        for type in numbers {
            if type == .half || scalar(type) != .half {
                b.one("ND_blur_\(suffix(type))", "blur", "convolution2d", own: type, [i("in", .own), i("size", .type(.float)), s("filtertype", "box")], [("out", .own)], [:])
            }
            guard scalar(type) != .half else { continue }
            b.one("ND_curveadjust_\(suffix(type))", "curveadjust", "adjustment", own: type, [i("in", .own), text("knots")], [("out", .own)], [:])
            b.one("ND_curvelookup_\(suffix(type))", "curvelookup", "adjustment", own: type, [i("in", .type(.float)), text("knots"), text("knotvalues")], [("out", .own)], [:])
        }
        b.one("ND_UsdPrimvarReader_string", "UsdPrimvarReader", "", own: .string, [Input(name: "varname", port: .type(.string), isUniform: true), text("fallback")], [("out", .own)], [:])
        b.one("ND_geompropvalue_string", "geompropvalue", "geometric", own: .string, [s("geomprop"), s("default")], [("out", .own)], [:])
        for (name, type) in [("displacementshader", DataType.string), ("volumeshader", .string), ("surfaceshader", .surfaceShader)] {
            func port(_ name: String) -> Input { type == .string ? text(name) : Input(name: name, port: .own) }
            b.one("ND_add_\(name)", "add", "math", own: type, [port("in1"), port("in2")], [("out", .own)], [:])
            b.one("ND_mix_\(name)", "mix", "compositing", own: type, [port("fg"), port("bg"), i("mix", .type(.float))], [("out", .own)], [:])
            b.one("ND_dot_\(name)", "dot", "organization", own: type, [port("in"), s("note")], [("out", .own)], ["out": "{in}"])
            for (mark, by) in name == "displacementshader" ? [("F", DataType.float), ("V", .float3)] : [("F", .float), ("C", .cgColor3)] {
                b.one("ND_multiply_\(name)\(mark)", "multiply", "math", own: type, [port("in1"), i("in2", .type(by), 1)], [("out", .own)], [:])
            }
        }
        b.one("ND_dot_lightshader", "dot", "organization", own: .string, [text("in"), s("note")], [("out", .own)], ["out": "{in}"])
        b.one("ND_dot_realitykit_geometry_modifier", "dot", "organization", own: .geometryModifier, [Input(name: "in", port: .own), s("note")], [("out", .own)], ["out": "{in}"])
        b.one("ND_surfacematerial", "surfacematerial", "material", own: .string, [Input(name: "surfaceshader", port: .type(.surfaceShader)), text("displacementshader")],
              [("out", .own)], [:])
        b.one("ND_volumematerial", "volumematerial", "material", own: .string, [text("volumeshader")], [("out", .own)], [:])
        b.one("ND_realitykit_postlightingshader", "realitykit_postlightingshader", "realitykit", own: .postLightingShader, [i("color", .type(.cgColor4))], [("out", .own)], [:])
        b.one("ND_realitykit_postlightingshader_input_color", "realitykit_postlightingshader_input_color", "realitykit", own: .cgColor4, [], [("out", .own)], [:])
        b.one("ND_realitykit_shadowreceiver_surfaceshader", "realitykit_shadowreceiver", "realitykit", own: .surfaceShader, [], [("out", .own)], [:])
    }

    private static func text(_ name: String) -> Input {
        Input(name: name, port: .type(.string), text: "")
    }

    /// Ports of the half-precision nodes that Apple's takes at full precision.
    static func retypeHalves(_ b: inout Builder) {
        let types: Set<DataType> = [.half2, .half3, .half4]
        let ports = ["clamp": ["low", "high"], "smoothstep": ["low", "high"], "min": ["in2"], "max": ["in2"], "remap": ["inlow", "inhigh", "outlow", "outhigh"]]
        for index in b.entries.indices {
            let entry = b.entries[index], definition = entry.definition, function = definition.functionalName
            var names: [String] = []
            if types.contains(entry.type), definition.name.hasSuffix("FA") { names = ports[function] ?? [] }
            if types.contains(entry.type), function.hasPrefix("if"), !definition.name.hasSuffix("I"), !definition.name.hasSuffix("B") { names = ["value1", "value2"] }
            if types.contains(entry.type), function == "mix", !definition.name.hasPrefix("ND_mix_half_") { names = ["mix"] }
            if scalar(entry.type) == .half, function == "splitlr" || function == "splittb" { names = ["center"] }
            if definition.name == "ND_switch_half" { names = ["which"] }
            for port in names { b.retype(index, port, .float) }
            if definition.name == "ND_ramp4_half2" { b.entries[index].definition = definition.with(outputs: [.init(name: "out", type: .float2)]) }
            if definition.name == "ND_absval_half" || (function == "absval" && types.contains(entry.type) && !definition.name.hasSuffix("_v2")) {
                let ends = ["low", "high"].map { Definition.Input(name: $0, type: entry.type, defaultValue: b.value(i($0), entry.type)) }
                b.entries[index].definition = definition.with(inputs: definition.inputs + ends)
            }
        }
    }

    /// One surface's inputs worked out from another's, as MaterialX's translation graphs do.
    static func addTranslations(to b: inout Builder, openPBR: [(String, DataType, [Float]?)]) {
        func add(_ name: String, _ function: String, _ inputs: [(String, DataType, [Float]?)], _ outputs: [(String, DataType, String)]) {
            let definition = Definition(name: name, functionalName: function, group: "translation", availability: [:],
                                        inputs: inputs.map { name, type, value in .init(name: name, type: type, defaultValue: value.flatMap { .init(type, $0) }) },
                                        outputs: outputs.map { .init(name: $0.0 + "_out", type: $0.1) })
            b.entries.append(Entry(definition: definition, code: Dictionary(uniqueKeysWithValues: outputs.map { ($0.0 + "_out", $0.2) }), elements: [], type: .float))
        }
        // What a coat darkens beneath it by the light it keeps in.
        let reach = "mix(mix({base_color}, {subsurface_color}, {subsurface_weight}), {base_color}, {base_metalness})"
        let kept = "sg_coat_darkening(\(reach), {coat_ior}, {coat_weight} * {coat_darkening})"
        add("ND_open_pbr_surface_to_standard_surface", "open_pbr_surface_to_standard_surface", openPBR, [
            ("base", .float, "{base_weight}"), ("base_color", .cgColor3, "{base_color} * \(kept)"), ("diffuse_roughness", .float, "{base_diffuse_roughness}"),
            ("metalness", .float, "{base_metalness}"), ("specular", .float, "{specular_weight}"), ("specular_color", .cgColor3, "{specular_color}"),
            ("specular_roughness", .float, "mix({specular_roughness}, {coat_roughness}, {coat_weight})"), ("specular_IOR", .float, "{specular_ior}"),
            ("specular_anisotropy", .float, "{specular_roughness_anisotropy}"), ("transmission", .float, "{transmission_weight}"),
            ("transmission_color", .cgColor3, "{transmission_color}"), ("transmission_depth", .float, "{transmission_depth}"),
            ("transmission_scatter", .cgColor3, "{transmission_scatter}"), ("transmission_scatter_anisotropy", .float, "{transmission_scatter_anisotropy}"),
            ("transmission_dispersion", .float, "{transmission_dispersion_scale}"), ("subsurface", .float, "{subsurface_weight}"),
            ("subsurface_color", .cgColor3, "{subsurface_color} * \(kept)"), ("subsurface_radius", .cgColor3, "{subsurface_radius_scale}"),
            ("subsurface_scale", .float, "{subsurface_radius}"), ("subsurface_anisotropy", .float, "{subsurface_scatter_anisotropy}"), ("sheen", .float, "{fuzz_weight}"),
            ("sheen_color", .cgColor3, "{fuzz_color}"), ("sheen_roughness", .float, "pow({fuzz_roughness}, 2.5)"), ("coat", .float, "{coat_weight}"),
            ("coat_color", .cgColor3, "{coat_color}"), ("coat_roughness", .float, "{coat_roughness}"), ("coat_anisotropy", .float, "{coat_roughness_anisotropy}"),
            ("coat_IOR", .float, "{coat_ior}"), ("coat_affect_roughness", .float, "1.0"), ("thin_film_thickness", .float, "({thin_film_weight} > 0.0 ? {thin_film_thickness} * 1000.0 : 0.0)"),
            ("thin_film_IOR", .float, "{thin_film_ior}"), ("emission", .float, "{emission_luminance}"), ("emission_color", .cgColor3, "{emission_color}"),
            ("opacity", .cgColor3, "vec3({geometry_opacity})"), ("thin_walled", .bool, "{geometry_thin_walled}")])
        let white: [Float] = [1, 1, 1]
        add("ND_standard_surface_to_UsdPreviewSurface", "standard_surface_to_UsdPreviewSurface", [
            ("metalness", .float, [0]), ("base", .float, [1]), ("base_color", .cgColor3, [0.8, 0.8, 0.8]), ("specular", .float, [1]), ("specular_color", .cgColor3, white),
            ("specular_IOR", .float, [1.5]), ("specular_roughness", .float, [0.2]), ("coat", .float, [0]), ("coat_color", .cgColor3, white), ("coat_roughness", .float, [0.1]),
            ("emission", .float, [0]), ("emission_color", .cgColor3, white), ("opacity", .cgColor3, white), ("normal", .float3, [0.5, 0.5, 1])], [
            ("diffuseColor", .cgColor3, "{base_color} * {base} * mix(vec3(1.0), {coat_color}, {coat})"), ("emissiveColor", .cgColor3, "{emission_color} * {emission}"), ("metallic", .float, "{metalness}"),
            ("roughness", .float, "{specular_roughness}"), ("clearcoat", .float, "{coat} * dot({coat_color}, vec3(1.0 / 3.0))"), ("clearcoatRoughness", .float, "{coat_roughness}"),
            ("opacity", .float, "dot({opacity}, vec3(1.0 / 3.0))"), ("ior", .float, "{specular_IOR}"), ("normal", .float3, "{normal} * 2.0 - 1.0")])
    }

    /// The groups, defaults and ports that differ from what the rest of a node's kind has.
    static func matchPorts(_ b: inout Builder) {
        let groups: [String: Set<String>] = [
            "math": ["MTL_abs", "MTL_acosh", "MTL_asinh", "MTL_atan", "MTL_atanh", "MTL_copysign", "MTL_cosh", "MTL_cospi", "MTL_distance", "MTL_distance_squared",
                     "MTL_exp10", "MTL_exp2", "MTL_fma", "MTL_fmod", "MTL_length_squared", "MTL_log10", "MTL_log2", "MTL_max3", "MTL_max", "MTL_median3", "MTL_min3",
                     "MTL_min", "MTL_rsqrt", "MTL_sinh", "MTL_sinpi", "MTL_tanh", "MTL_tanpi", "MTL_trunc", "fractional", "oneminus"],
            "conditional": ["MTL_select", "and", "not", "or", "xor"],
            "realitykit": ["realitykit_geometrymodifier_vertexshader", "realitykit_hair_surfaceshader", "realitykit_occlusion", "realitykit_pbr_surfaceshader",
                           "realitykit_portal_geometry_modifier", "realitykit_portal_surface_shader", "realitykit_unlit_surfaceshader"],
            "geometric": ["realitykit_reflect", "realitykit_refract"], "adjustment": ["step"], "shader": ["surface_unlit"], "application": ["updirection"]]
        let ungrouped: Set<String> = ["UsdPrimvarReader", "UsdTransform2d", "UsdUVTexture"]
        for index in b.entries.indices {
            let definition = b.entries[index].definition, function = definition.functionalName
            let group = ungrouped.contains(function) ? nil : groups.first { $0.value.contains(function) }?.key ?? definition.group
            var inputs = definition.inputs
            func change(_ port: String, to value: ShaderGraph.Value?, isUniform: Bool? = nil) {
                guard let at = inputs.firstIndex(where: { $0.name == port }) else { return }
                inputs[at] = .init(name: port, type: inputs[at].type, isUniform: isUniform ?? inputs[at].isUniform, defaultValue: value)
            }
            func setUniform(_ port: String, _ isUniform: Bool = true) {
                guard let input = inputs.first(where: { $0.name == port }) else { return }
                change(port, to: input.defaultValue, isUniform: isUniform)
            }
            switch function {
            case "swizzle":
                // As many of the first channel as there are to fill.
                let channel = definition.name.hasPrefix("ND_swizzle_color") || ["ND_swizzle_float_color", "ND_swizzle_half_color"].contains { definition.name.hasPrefix($0) } ? "r" : "x"
                change("channels", to: .string(String(repeating: channel, count: definition.outputs[0].type.componentCount ?? 1)))
            case "UsdPrimvarReader": change("varname", to: nil)
            case "UsdUVTexture":
                setUniform("scale")
                setUniform("bias")
            case "geompropvalue" where definition.name == "ND_geompropvalue_integer": setUniform("default")
            case "realitykit_pbr_surfaceshader", "realitykit_unlit_surfaceshader":
                setUniform("hasPremultipliedAlpha")
                setUniform("applyPostProcessToneMap")
            case "updirection": setUniform("space", false)
            case "dot" where definition.name == "ND_dot_string": setUniform("in", false)
            case _ where function.hasPrefix("RealityKitTexture") && definition.name.hasSuffix("_color4"):
                change("default", to: .init(.cgColor4, [0, 0, 0, 1]))
            default: break
            }
            b.entries[index].definition = Definition(name: definition.name, functionalName: function, group: group, availability: definition.availability,
                                                     inputs: inputs, outputs: definition.outputs)
        }
        for name in ["half2", "half3", "half4", "vector2", "vector3", "vector4"] {
            let count = Int(name.suffix(1))!
            b.setDefault(["ND_MTL_length_squared_\(name)_\(name.hasPrefix("half") ? "half" : "float")"], "x", Array(repeating: 1, count: count))
        }
        for (count, name) in [(1, "half"), (2, "half2"), (3, "half3"), (4, "half4")] { b.setDefault(["ND_absval_\(name)"], "high", Array(repeating: 1, count: count)) }
        for size in 2...4 {
            let unit = (0..<(size * size)).map { $0 % (size + 1) == 0 ? Float(1) : 0 }, name = "matrix\(size)\(size)"
            b.setDefault(["ND_add_\(name)", "ND_add_\(name)FA", "ND_subtract_\(name)", "ND_subtract_\(name)FA"], "in1", unit)
            b.setDefault(["ND_constant_\(name)"], "value", unit)
            b.setDefault(["ND_dot_\(name)"], "in", unit)
            for column in 0..<size { b.setDefault(["ND_realitykit_combine\(size)_\(name)"], "in\(column + 1)", Array(unit[(column * size)..<((column + 1) * size)])) }
        }
        b.setDefault(["ND_MTL_select_float", "ND_MTL_select_half"], "b", [1])
        b.setDefault(["ND_UsdUVTexture"], "fallback", [0, 0, 0, 1])
        b.setDefault(["ND_atan2_float", "ND_atan2_half"], "iny", [0])
        b.setDefault(["ND_atan2_float", "ND_atan2_half"], "inx", [1])
        b.setDefault(["ND_hsvadjust_color3", "ND_hsvadjust_color4"], "amount", [0, 1, 1])
        b.setDefault(["ND_normal_map_decode", "ND_normalmap", "ND_normalmap_vector2"], "in", [0.5, 0.5, 1])
        b.setDefault(["ND_outside_color3", "ND_outside_color4", "ND_outside_float", "ND_outside_half"], "mask", [0])
        b.setDefault(["ND_place2d_vector2"], "texcoord", [0, 0])
        b.setDefault(["ND_premult_color4", "ND_unpremult_color4"], "in", [0, 0, 0, 1])
        b.setDefault(["ND_realitykit_pbr_surfaceshader"], "clearcoatRoughness", [0.01])
        b.setDefault(["ND_rotate3d_vector3"], "axis", [0, 1, 0])
        b.setDefault(["ND_standard_surface_surfaceshader_100"], "base", [0.8])
        b.setDefault(["ND_standard_surface_surfaceshader_100"], "base_color", [1, 1, 1])
        b.setDefault(["ND_transformnormal_vector3"], "in", [0, 0, 1])
        for index in b.entries.indices where b.entries[index].definition.name == "ND_blur_half" { b.retype(index, "size", .half) }
    }
}

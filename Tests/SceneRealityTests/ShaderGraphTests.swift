import Foundation
import Testing
@testable import SceneReality
import SceneCore
import SceneSDL
import SDL3Swift

private let file = """
#usda 1.0
(
    defaultPrim = "Root"
    metersPerUnit = 1
    upAxis = "Y"
)
def Xform "Root"
{
    def Material "Mat"
    {
        color3f inputs:Tint = (0.2, 0.4, 0.6)
        float inputs:Rough = 0.3
        token outputs:mtlx:surface.connect = </Root/Mat/PBR.outputs:out>

        def Shader "PBR"
        {
            uniform token info:id = "ND_realitykit_pbr_surfaceshader"
            color3f inputs:baseColor.connect = </Root/Mat/Half.outputs:out>
            float inputs:roughness.connect = </Root/Mat.inputs:Rough>
            float inputs:metallic = 0.75
            token outputs:out
        }
        def NodeGraph "Half"
        {
            color3f outputs:out.connect = </Root/Mat/Half/Mul.outputs:out>
            def Shader "Mul"
            {
                uniform token info:id = "ND_multiply_color3"
                color3f inputs:in1.connect = </Root/Mat.inputs:Tint>
                color3f inputs:in2 = (0.5, 0.5, 0.5)
                color3f outputs:out
            }
        }
    }
    def Material "Glow"
    {
        color3f inputs:Tint = (0, 1, 0)
        asset inputs:Picture
        token outputs:mtlx:surface.connect = </Root/Glow/Unlit.outputs:out>
        token outputs:realitykit:vertex.connect = </Root/Glow/Move.outputs:out>
        def Shader "Unlit"
        {
            uniform token info:id = "ND_realitykit_unlit_surfaceshader"
            color3f inputs:color.connect = </Root/Glow/Add.outputs:out>
            token outputs:out
        }
        def Shader "Add"
        {
            uniform token info:id = "ND_add_color3"
            color3f inputs:in1.connect = </Root/Glow.inputs:Tint>
            color3f inputs:in2.connect = </Root/Glow/Image.outputs:out>
            color3f outputs:out
        }
        def Shader "Image"
        {
            uniform token info:id = "ND_image_color3"
            asset inputs:file.connect = </Root/Glow.inputs:Picture>
            color3f outputs:out
        }
        def Shader "Move"
        {
            uniform token info:id = "ND_realitykit_geometrymodifier_vertexshader"
            float3 inputs:modelPositionOffset = (0.5, 0, 0)
            token outputs:out
        }
    }
}
"""

private func saved(_ text: String, as name: String = "graph.usda") throws -> URL {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let url = folder.appendingPathComponent(name)
    try Data(text.utf8).write(to: url)
    return url
}

/// A graph with one surface.
private func surface(_ name: String, inputs: [ShaderGraph.NodeDefinition.Input] = []) throws -> ShaderGraph {
    let graph = try ShaderGraph(named: "Test", inputs: inputs, outputs: [.init(name: "surface", type: .surfaceShader)])
    let definition = try #require(ShaderGraph.NodeLibrary.shared.definition(named: name))
    try graph.addNode(.init(name: "Surface", data: .definition(definition)))
    try graph.connect("Surface", to: "Result", inputPort: "surface")
    return graph
}

@Suite("Shader graphs")
@MainActor
struct ShaderGraphTests {

    private func number(_ material: ShaderGraphMaterial) -> Float? {
        guard case .float(let value)? = material.getParameter(name: "Rough") else { return nil }
        return value
    }

    @Test("A file's material has its inputs as parameters, as RealityKit reads them")
    func parameters() async throws {
        var material = try await ShaderGraphMaterial(named: "/Root/Mat", from: saved(file))
        #expect(material.name == "Mat" && material.parameterNames == ["Rough", "Tint"] && material.undrawnNodes.isEmpty)
        #expect(material.faceCulling == .back && material.readsDepth && material.writesDepth)
        #expect(number(material) == 0.3)
        guard case .color(let tint)? = material.getParameter(name: "Tint") else { throw RealityKitError.unreadable("no colour") }
        #expect((tint.linearComponents - SIMD4(0.2, 0.4, 0.6, 1)).max() < 0.01)
        #expect(material.getParameter(name: "Nothing") == nil)
        #expect(throws: ShaderGraphMaterial.Error.parameterNameNotFound) { try material.setParameter(name: "Nothing", value: .float(1)) }
        #expect(throws: ShaderGraphMaterial.Error.incorrectTypeForParameterName) { try material.setParameter(name: "Tint", value: .simd3Float([1, 0, 0])) }
        try material.setParameter(handle: ShaderGraphMaterial.parameterHandle(name: "Rough"), value: .float(0.9))
        #expect(number(material) == 0.9)
        #expect(material.descriptor.shaderUniforms.values.contains(.float(0.9)))
        #expect(material.program.descriptor.lightingModel == .lit())
    }

    @Test("A file or a material that isn't there throws what RealityKit throws")
    func missing() async throws {
        let url = try saved(file)
        await #expect(throws: ShaderGraphMaterial.LoadError.invalidTypeFound) { try await ShaderGraphMaterial(named: "Mat", from: url) }
        let data = try Data(contentsOf: url)
        let held = try await ShaderGraphMaterial(named: "/Root/Mat", from: data), filed = try await ShaderGraphMaterial(named: "/Root/Mat", from: url)
        #expect(held.parameterNames == filed.parameterNames)
        await #expect(throws: ShaderGraphMaterial.LoadError.invalidTypeFound) { try await ShaderGraphMaterial(named: "Mat", from: data) }
        await #expect(throws: ShaderGraphMaterial.LoadError.invalidURL) {
            try await ShaderGraphMaterial(named: "/Root/Mat", from: url.deletingLastPathComponent().appendingPathComponent("no.usda"))
        }
    }

    @Test("A graph's edited, refuses what doesn't fit, and reads back from its data")
    func editing() throws {
        let graph = try surface("ND_realitykit_unlit_surfaceshader", inputs: [.init(name: "Tint", type: .cgColor3)])
        #expect(try graph.addConstant(.float(0.5)) == "float")
        #expect(throws: ShaderGraphError.nodeExists("float")) { try graph.addConstant(.float(1), named: "float") }
        #expect(throws: ShaderGraphError.self) { try graph.connect("float", to: "Surface", inputPort: "color") }
        try graph.connect("float", to: "Surface", inputPort: "opacity")
        try graph.connect("Arguments", outputPort: "Tint", to: "Surface", inputPort: "color")
        let copy = try ShaderGraph(from: graph.encode())
        #expect(copy == graph && copy.edges.count == 3)
        try copy.removeNode("float")
        #expect(copy.edges.count == 2 && copy != graph)
    }

    @Test("A program's lit as its surface is, and one that can't be drawn throws")
    func programs() async throws {
        let graph = try surface("ND_realitykit_unlit_surfaceshader")
        let descriptor = try ShaderGraphMaterial.Program.Descriptor(inferredFrom: graph)
        #expect(descriptor.lightingModel == .unlit())
        _ = try await ShaderGraphMaterial.Program(descriptor: descriptor)
        let unknown = ShaderGraph.NodeDefinition(name: "ND_unknown", functionalName: "unknown", group: nil, availability: [:], inputs: [],
                                                 outputs: [.init(name: "out", type: .cgColor3)])
        try graph.addNode(.init(name: "Unknown", data: .definition(unknown)))
        try graph.connect("Unknown", to: "Surface", inputPort: "color")
        await #expect(throws: ShaderGraphError.unsupported(["ND_unknown"])) {
            try await ShaderGraphMaterial.Program(descriptor: .init(inferredFrom: graph))
        }
    }

    @Test("A MaterialX document's material is read by its name")
    func materialX() async throws {
        let text = """
        <?xml version="1.0"?>
        <materialx version="1.38">
          <nodegraph name="NG"><constant name="c" type="color3"><input name="value" type="color3" value="1, 0.5, 0" /></constant>
            <output name="out" type="color3" nodename="c" /></nodegraph>
          <surface_unlit name="S" type="surfaceshader"><input name="emission_color" type="color3" nodegraph="NG" output="out" /></surface_unlit>
          <surfacematerial name="M" type="material"><input name="surfaceshader" type="surfaceshader" nodename="S" /></surfacematerial>
          <surfacematerial name="N" type="material"><input name="surfaceshader" type="surfaceshader" nodename="S" /></surfacematerial>
        </materialx>
        """
        let material = try await ShaderGraphMaterial(materialXLabel: "M", data: Data(text.utf8))
        #expect(material.program.descriptor.lightingModel == .unlit() && material.undrawnNodes.isEmpty)
        #expect(material.descriptor.shaderModifiers[.surface]?.contains("vec3(1.0, 0.5, 0.0)") == true)
        await #expect(throws: ShaderGraphMaterial.LoadError.materialNameNotFound) {
            try await ShaderGraphMaterial(materialXLabel: "Z", data: Data(text.utf8))
        }
    }
}

@MainActor
private func canOpenWindow() throws -> Bool {
    do {
        try SDL.initialize(subSystems: [.video])
        return true
    } catch {
        if ProcessInfo.processInfo.environment["SCENE_REQUIRE_RENDER_TESTS"] == "1" { throw error }
        return false
    }
}

@Suite("Drawing shader graphs with OpenGL", .serialized, .enabled("Needs a display") { try await canOpenWindow() })
@MainActor
struct ShaderGraphRenderTests {

    /// A one metre plane three metres off over blue, and where it's looked for.
    private func render(_ material: any Material, at points: [SIMD2<Int>] = [[32, 32]]) throws -> [SIMD3<Int>] {
        try render(ModelEntity(mesh: .generatePlane(width: 1, height: 1), materials: [material]), at: points)
    }

    private func render(_ entity: Entity, at points: [SIMD2<Int>]) throws -> [SIMD3<Int>] {
        let backend = try SDLOffscreenRenderBackend(profile: .core)
        let view = ARView(frame: CGRect(x: 0, y: 0, width: 64, height: 64), backend: backend)
        view.mapsTones = false
        view.environment.background = .color(.blue)
        view.environment.lighting.resource = darkness
        let anchor = AnchorEntity(), camera = Entity()
        var lens = OrthographicCameraComponent()
        lens.scale = 1
        camera.components.set(lens)
        camera.position = [0, 0, 4]
        anchor.addChild(camera)
        anchor.addChild(entity)
        view.scene.addAnchor(anchor)
        let image = try #require(view.renderFrame(atTime: 0))
        for (_, error) in backend.renderer.shaderModifierErrors { Issue.record("\(error)") }
        return points.map { point in
            let p = point.y * image.bytesPerRow + point.x * 4
            return SIMD3(Int(image.pixels[p]), Int(image.pixels[p + 1]), Int(image.pixels[p + 2]))
        }
    }

    /// As measured of Apple's `ARView`: by the model's space alone, unlit, at any opacity, for each index without a material.
    @Test("Parts without a material draw stripes")
    func missingMaterials() throws {
        func isBright(_ color: SIMD3<Int>) -> Bool? {
            func near(_ wanted: SIMD3<Int>) -> Bool { (0..<3).allSatisfy { abs(color[$0] - wanted[$0]) <= 3 } }
            return near([233, 0, 220]) ? true : near([180, 0, 170]) ? false : nil
        }
        // Middles of stripes along x, then along y, by the 64 pixels that are two metres.
        let steps = [-4, -2, 0, 2]
        let points = steps.map { SIMD2(32 + $0, 32) } + steps.map { SIMD2(32, 32 + $0) }
        let plane = ModelEntity(mesh: .generatePlane(width: 1, height: 1), materials: [])
        plane.components.set(OpacityComponent(opacity: 0.5))
        let colors = try render(plane, at: points), drawn = colors.map(isBright)
        #expect(drawn == [true, false, true, false, true, false, true, false], "\(colors)")
        // The second of a split box's sides has no material of its own.
        let box = ModelEntity(mesh: .generateBox(width: 1, height: 1, depth: 1, splitFaces: true), materials: [UnlitMaterial(color: .green)])
        #expect(RealityFrameEncoder.material(box.model!.materials, 1) == RealityFrameEncoder.missingMaterial)
        #expect(RealityFrameEncoder.material(box.model!.materials, 0) != RealityFrameEncoder.missingMaterial)
    }

    @Test("A file's graph draws its colours, its image the right way up, and moves its mesh")
    func drawing() async throws {
        var material = try await ShaderGraphMaterial(named: "/Root/Glow", from: saved(file))
        // The plane's right half of a metre right of the middle.
        #expect(try render(material, at: [[40, 32], [24, 32]]) == [[0, 255, 0], [0, 0, 255]])
        // Red above, black below.
        let image = ImageBuffer(width: 1, height: 2, format: .rgba8, bytesPerRow: 4, pixels: [255, 0, 0, 255, 0, 0, 0, 255])
        try material.setParameter(name: "Tint", value: .color(.black))
        try material.setParameter(name: "Picture", value: .textureResource(TextureResource(image: image, semantic: .color)))
        let colors = try render(material, at: [[48, 18], [48, 46]])
        #expect(colors[0].x > colors[1].x + 40 && colors[0].y == 0)
    }

    @Test("Opacity past a threshold cuts, and without one blends")
    func opacity() throws {
        for (threshold, expected) in [(Float(0.6), SIMD3(0, 0, 255)), (0.4, SIMD3(255, 255, 255))] {
            let graph = try surface("ND_realitykit_unlit_surfaceshader")
            try graph.connect(graph.addConstant(.float(0.5), named: "a"), to: "Surface", inputPort: "opacity")
            try graph.connect(graph.addConstant(.float(threshold), named: "b"), to: "Surface", inputPort: "opacityThreshold")
            #expect(try render(ShaderGraphMaterial(program: .init(drawing: .init(inferredFrom: graph)))) == [expected])
        }
        let graph = try surface("ND_realitykit_unlit_surfaceshader")
        try graph.connect(graph.addConstant(.float(0.5), named: "a"), to: "Surface", inputPort: "opacity")
        let color = try render(ShaderGraphMaterial(program: .init(drawing: .init(inferredFrom: graph))))[0]
        #expect(color.x > 100 && color.x < 210 && color.z > 240)
    }

    /// What an expression of numbers gives, drawn.
    @Test("Nodes give what they say", arguments: [
        ("ND_add_float", [0.25, 0.5], 0.75), ("ND_subtract_float", [0.75, 0.25], 0.5), ("ND_multiply_float", [0.5, 0.5], 0.25),
        ("ND_divide_float", [0.25, 0.5], 0.5), ("ND_modulo_float", [1.25, 1], 0.25), ("ND_realitykit_oneminus_float", [0.25], 0.75),
        ("ND_realitykit_step_float", [0.5, 0.75], 0), ("ND_realitykit_fractional_float", [3.25], 0.25), ("ND_mix_float", [1, 0, 0.75], 0.75),
        ("ND_ifgreater_float", [2, 1, 0.75, 0.25], 0.75), ("ND_remap_float", [5, 0, 10, 0, 1], 0.5), ("ND_smoothstep_float", [0.5, 0, 1], 0.5),
        ("ND_splitlr_float", [0.25, 0.75, 0.9], 0.25), ("ND_MTL_median3_float", [0.25, 1, 0.5], 0.5), ("ND_MTL_copysign_float", [-0.5, 1], 0.5),
        ("ND_switch_float", [0.1, 0.5, 0.9, 0, 0, 0, 0, 0, 0, 0, 1], 0.5),
    ] as [(String, [Float], Float)])
    func values(_ name: String, _ inputs: [Float], _ expected: Float) throws {
        let graph = try surface("ND_realitykit_unlit_surfaceshader")
        let definition = try #require(graph.library.definition(named: name))
        try graph.addNode(.init(name: "Node", data: .definition(definition)))
        for (port, value) in zip(definition.inputs, inputs) {
            try graph.connect(graph.addConstant(.float(value), named: "in " + port.name), to: "Node", inputPort: port.name)
        }
        try graph.addNode(.init(name: "Color", data: .definition(#require(graph.library.definition(named: "ND_convert_float_color3")))))
        try graph.connect("Node", to: "Color", inputPort: "in")
        try graph.connect("Color", to: "Surface", inputPort: "color")
        let drawn = try render(ShaderGraphMaterial(program: .init(drawing: .init(inferredFrom: graph))))[0]
        let encoded = expected <= 0 ? 0 : expected >= 1 ? 1 : powf(expected, 1 / 2.2)
        let wanted = Int((encoded * 255).rounded())
        #expect(abs(drawn.x - wanted) <= 3, "\(drawn) for \(wanted)")
    }

    /// With a surface's own textures, its environment's and its shadows', that's all a shader has room for.
    @Test("A lit graph reads six images, each from its own")
    func sixImages() throws {
        let graph = try ShaderGraph(named: "Six", inputs: (0..<6).map { .init(name: "file\($0)", type: .texture) }, outputs: [.init(name: "surface", type: .surfaceShader)])
        try graph.addNode(.init(name: "Surface", data: .definition(#require(graph.library.definition(named: "ND_realitykit_pbr_surfaceshader")))))
        try graph.connect("Surface", to: "Result", inputPort: "surface")
        // Each adds its own light to what the one before it gives.
        for index in 0..<6 {
            try graph.addNode(.init(name: "Image \(index)", data: .definition(#require(graph.library.definition(named: "ND_image_color3")))))
            try graph.connect("Arguments", outputPort: "file\(index)", to: "Image \(index)", inputPort: "file")
            guard index > 0 else { continue }
            try graph.addNode(.init(name: "Sum \(index)", data: .definition(#require(graph.library.definition(named: "ND_add_color3")))))
            try graph.connect(index == 1 ? "Image 0" : "Sum \(index - 1)", to: "Sum \(index)", inputPort: "in1")
            try graph.connect("Image \(index)", to: "Sum \(index)", inputPort: "in2")
        }
        try graph.connect("Sum 5", to: "Surface", inputPort: "emissiveColor")
        try graph.connect(graph.addConstant(#require(ShaderGraph.Value(.cgColor3, [0, 0, 0])), named: "black"), to: "Surface", inputPort: "baseColor")
        try graph.connect(graph.addConstant(.float(0), named: "dull"), to: "Surface", inputPort: "specular")
        var material = ShaderGraphMaterial(program: .init(drawing: .init(graph: graph, lightingModel: .lit())))
        // Floats are light as they are: 0.3 of red, 0.4 of green and 0.5 of blue, each from two.
        for index in 0..<6 {
            var light = SIMD4<Float>(0, 0, 0, 1)
            light[index / 2] = [0.1, 0.2, 0.1, 0.3, 0.1, 0.4][index]
            let image = ImageBuffer(width: 1, height: 1, format: .rgba32Float, pixels: withUnsafeBytes(of: light) { Array($0) })
            try material.setParameter(name: "file\(index)", value: .textureResource(TextureResource(image: image, semantic: nil)))
        }
        #expect(material.undrawnNodes.isEmpty)
        let drawn = try render(material)[0]
        func shown(_ light: Float) -> Int { Int((powf(light, 1 / 2.2) * 255).rounded()) }
        #expect(abs(drawn.x - shown(0.3)) <= 5 && abs(drawn.y - shown(0.4)) <= 5 && abs(drawn.z - shown(0.5)) <= 5, "\(drawn)")
    }

    /// Every node compiles in every stage it's for: several to a shader, as there are more than a thousand. Nothing's drawn
    /// with them: Apple's software renderer takes many seconds to make each ready to draw, all on the main thread.
    @Test("Every node's GLSL compiles")
    func everyNode() throws {
        let ports = ["baseColor", "emissiveColor", "normal", "roughness", "metallic", "ambientOcclusion", "opacity", "clearcoat"]
        let nodes = ShaderNodes.entries.filter { entry in
            !entry.definition.functionalName.contains("surface_shader")
                && ![.surfaceShader, .geometryModifier, .postLightingShader, .texture, .string].contains(entry.definition.outputs[0].type)
        }
        #expect(nodes.count > 900)
        // Apple's renderer builds no surface with these but the last two, which it draws and this doesn't.
        let refused = ["blur_", "curveadjust_", "curvelookup_", "realitykit_geometry_modifier_", "realitykit_material_parameters_"]
            + ["ambient_occlusion", "base_color", "clearcoat", "custom_parameter", "emissive_color", "metallic", "opacity", "roughness", "specular"]
                .map { "realitykit_surface_" + $0 } + ["realitykit_barycentric_", "realitykit_postlightingshader_"]
        // Its context is current from here on.
        let backend = try SDLRenderBackend(title: "Nodes", width: 16, height: 16, isHidden: true)
        let image = TextureResource(image: ImageBuffer(width: 1, height: 1, format: .rgba8, bytesPerRow: 4, pixels: [255, 255, 255, 255]), semantic: nil)
        // Every output of every node, read as each port's type.
        let outputs = nodes.flatMap { node in node.definition.outputs.map { (node.definition, $0) } }
        for start in stride(from: 0, to: outputs.count, by: ports.count) {
            let some = outputs[start..<min(start + ports.count, outputs.count)]
            let graph = try ShaderGraph(named: "All", inputs: [.init(name: "file", type: .texture)], outputs: [.init(name: "surface", type: .surfaceShader)])
            let shader = ShaderGraph.NodeDefinition(name: "Any", functionalName: "realitykit_pbr_surfaceshader", group: nil, availability: [:],
                                                    inputs: zip(ports, some).map { .init(name: $0, type: $1.1.type) },
                                                    outputs: [.init(name: "out", type: .surfaceShader)])
            try graph.addNode(.init(name: "Surface", data: .definition(shader)))
            try graph.connect("Surface", to: "Result", inputPort: "surface")
            for (port, (definition, output)) in zip(ports, some) {
                try graph.addNode(.init(name: port, data: .definition(definition)))
                for input in definition.inputs where input.type == .texture {
                    try graph.connect("Arguments", outputPort: "file", to: port, inputPort: input.name)
                }
                if definition.functionalName == "swizzle" {
                    let letters = String(repeating: "x", count: output.type.componentCount ?? 1)
                    try graph.connect(graph.addConstant(.string(letters), named: port + " letters"), to: port, inputPort: "channels")
                }
                try graph.connect(port, outputPort: output.name, to: "Surface", inputPort: port)
            }
            var material = ShaderGraphMaterial(program: .init(drawing: .init(graph: graph, lightingModel: .lit())))
            try material.setParameter(name: "file", value: .textureResource(image))
            let names = some.map { $0.0.name }
            let undrawn = material.undrawnNodes.filter { name in !refused.contains { name.hasPrefix("ND_" + $0) } }
            #expect(undrawn.isEmpty, "\(undrawn)")
            let modifiers = material.descriptor.shaderModifiers
            #expect(modifiers[.surface] != nil, "\(names)")
            do {
                try backend.renderer.prepareShaderModifiers(modifiers)
            } catch {
                Issue.record("\(names): \("\(error)".prefix(500))")
            }
        }
    }
}

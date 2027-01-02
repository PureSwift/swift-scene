import Foundation
import Testing
import SceneCore
import SceneSDL
import SDL3Swift
@testable import SceneReality

private func fixture(_ name: String) throws -> Data {
    try Data(contentsOf: #require(Bundle.module.url(forResource: name, withExtension: nil, subdirectory: "Fixtures/oracle")))
}

@Suite("RealityKit's shader graph nodes")
struct ShaderNodeListTests {
    /// Each line is a node of RealityKit's own library on macOS 27: its name, its function, its inputs with their types,
    /// `!` for those that take only constants, and defaults, and its outputs.
    @Test("Every node of RealityKit's is here, with its ports, types and defaults")
    func definitions() throws {
        let lines = String(decoding: try fixture("shader-nodes.txt"), as: UTF8.self).split(separator: "\n")
        #expect(lines.count == 1517)
        for line in lines {
            let parts = line.split(separator: "|", omittingEmptySubsequences: false).map(String.init), name = parts[0]
            guard let node = ShaderGraph.NodeLibrary.shared.definition(named: name) else {
                Issue.record("\(name) is missing")
                continue
            }
            #expect(node.functionalName == parts[1], "\(name)")
            #expect(node.outputs.map { "\($0.name):\($0.type)" }.joined(separator: ";") == parts[3], "\(name)")
            let wanted = parts[2].isEmpty ? [] : split(parts[2])
            // A file's reader also takes the colour space a file may give, which RealityKit's node leaves out.
            let inputs = node.inputs.filter { name != "ND_UsdUVTexture" || $0.name != "sourceColorSpace" }
            guard inputs.count == wanted.count else {
                Issue.record("\(name) has \(inputs.map(\.name)), not \(wanted)")
                continue
            }
            for (input, text) in zip(inputs, wanted) {
                let halves = text.split(separator: "=", maxSplits: 1).map(String.init)
                #expect("\(input.name):\(input.type)\(input.isUniform ? "!" : "")" == halves[0], "\(name)")
                guard halves.count == 2 else {
                    #expect(input.defaultValue == nil, "\(name).\(input.name)")
                    continue
                }
                let value = try JSONSerialization.jsonObject(with: Data(halves[1].utf8), options: .fragmentsAllowed)
                if case .string(let string)? = input.defaultValue {
                    #expect(string == value as? String, "\(name).\(input.name)")
                } else {
                    let ours = (input.defaultValue?.numbers ?? []).map(Double.init), theirs = (value as? [NSNumber] ?? []).map(\.doubleValue)
                    // A matrix's are its first and the one after it on the diagonal.
                    let shown = theirs.count == 2 && ours.count >= 4 && "\(input.type)".contains("x") ? [ours[0], ours[ours.count == 4 ? 2 : ours.count == 9 ? 3 : 4]] : ours
                    #expect(shown.count == theirs.count && zip(shown, theirs).allSatisfy { abs($0 - $1) <= 1e-3 * max(1, abs($1)) || min(abs($0), abs($1)) > 1e30 },
                            "\(name).\(input.name) is \(ours), not \(theirs)")
                }
            }
        }
    }

    /// Splits at semicolons outside of quotes and brackets.
    private func split(_ text: String) -> [String] {
        var parts = [""], isQuoted = false
        for character in text {
            if character == "\"" { isQuoted.toggle() }
            if character == ";", !isQuoted { parts.append("") } else { parts[parts.count - 1].append(character) }
        }
        return parts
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

/// Materials measured in RealityKit's `RealityRenderer` on macOS 27, each on a plane of a grid of 8 × 8.
@Suite("Shader graph nodes against RealityKit's", .serialized, .enabled("Needs a display") { try await canOpenWindow() })
@MainActor
struct ShaderNodeValueTests {
    private typealias Cell = [String: Any]

    private func cells(_ name: String) throws -> [Cell] {
        let file = try #require(JSONSerialization.jsonObject(with: fixture("shader-node-values.json")) as? [String: Any])
        return try #require(file[name] as? [Cell])
    }

    /// Red and green rise by a quarter along x and down, and blue from slice to slice.
    private func image(_ slice: Int) -> ImageBuffer {
        var bytes: [UInt8] = []
        for texel in 0..<16 { bytes += [texel % 4, texel / 4, slice].map { UInt8($0 * 64 + 32) } + [255] }
        return ImageBuffer(width: 4, height: 4, format: .rgba8, bytesPerRow: 16, pixels: bytes)
    }

    private func makeTextures() -> [String: TextureResource] {
        func make(_ images: [ImageBuffer], _ type: MTLTextureType, _ mipmaps: TextureResource.MipmapsMode = .none) -> TextureResource {
            TextureResource(.init(images, type: type, options: .init(semantic: .raw, mipmapsMode: mipmaps)), semantic: .raw)
        }
        let faces = (1...6).map { face -> ImageBuffer in
            let color: [UInt8] = [UInt8((Double(face) * 255 / 8).rounded()), 128, 64, 255]
            return ImageBuffer(width: 4, height: 4, format: .rgba8, bytesPerRow: 16, pixels: Array(repeatElement(color, count: 16).joined()))
        }
        return ["2d": make([image(1)], .type2D), "mips": make([image(1)], .type2D, .allocateAndGenerateAll),
                "array": make((0..<3).map(image), .type2DArray), "3d": make((0..<4).map(image), .type3D), "cube": make(faces, .typeCube)]
    }

    private func makeMaterial(_ cell: Cell, _ textures: [String: TextureResource]) throws -> ShaderGraphMaterial {
        let nodes = try #require(cell["nodes"] as? [String: Cell]).sorted { $0.key < $1.key }
        let files = Set(nodes.flatMap { ($0.value["in"] as? Cell ?? [:]).values.compactMap { ($0 as? [String: String])?["tex"] } }).sorted()
        let graph = try ShaderGraph(named: "Cell", inputs: files.map { .init(name: "t" + $0, type: .texture) },
                                    outputs: [.init(name: "surface", type: .surfaceShader)])
        func add(_ name: String, _ definition: String) throws {
            try graph.addNode(.init(name: name, data: .definition(#require(ShaderGraph.NodeLibrary.shared.definition(named: definition), "\(definition)"))))
        }
        func connect(_ from: String, to node: String, _ port: String) throws {
            let parts = from.split(separator: ".").map(String.init)
            try graph.connect(parts[0], outputPort: parts[1], to: node, inputPort: port)
        }
        for (name, node) in nodes { try add(name, #require(node["def"] as? String)) }
        try add("Surface", cell["surface"] as? String ?? "ND_realitykit_unlit_surfaceshader")
        for (name, node) in nodes {
            for (port, given) in (node["in"] as? Cell ?? [:]).sorted(by: { $0.key < $1.key }) {
                if let link = given as? [String: String] {
                    if let file = link["tex"] {
                        try graph.connect("Arguments", outputPort: "t" + file, to: name, inputPort: port)
                    } else {
                        try connect(#require(link["from"]), to: name, port)
                    }
                    continue
                }
                let value: ShaderGraph.Value
                if let string = given as? String {
                    value = .string(string)
                } else {
                    let pair = try #require(given as? [Any]), type = try #require(pair[0] as? String)
                    let numbers = try #require(pair[1] as? [NSNumber]).map(\.floatValue)
                    value = try #require(ShaderGraph.DataType.allCases.first { "\($0)" == type }.flatMap { ShaderGraph.Value($0, numbers) }, "\(type)")
                }
                try graph.connect(graph.addConstant(value, named: "\(name) \(port)"), to: name, inputPort: port)
            }
        }
        for (port, from) in try #require(cell["out"] as? [String: String]) { try connect(from, to: "Surface", port) }
        if cell["surface"] == nil {
            try graph.connect(graph.addConstant(.bool(false), named: "tone"), to: "Surface", inputPort: "applyPostProcessToneMap")
        }
        try graph.connect("Surface", to: "Result", inputPort: "surface")
        var material = ShaderGraphMaterial(program: .init(drawing: try .init(inferredFrom: graph)))
        for file in files { try material.setParameter(name: "t" + file, value: .textureResource(#require(textures[file]))) }
        return material
    }

    /// What's drawn of each cell, 0 to 1 in linear light, at its quarters and middle, and which cells were drawn.
    private func draw(_ cells: [Cell], lamp: Bool? = nil) throws -> [(Cell, [Double])] {
        let backend = try SDLOffscreenRenderBackend(profile: .core), side = 8, textures = makeTextures()
        let view = ARView(frame: CGRect(x: 0, y: 0, width: 512, height: 512), backend: backend)
        view.environment.background = .color(.black)
        view.mapsTones = false
        let anchor = AnchorEntity(world: .zero), camera = Entity()
        var lens = OrthographicCameraComponent()
        lens.scale = 4
        camera.components.set(lens)
        camera.position = [0, 0, 5]
        anchor.addChild(camera)
        view.scene.addAnchor(anchor)
        if let lamp {
            let grey = [Float](repeating: 0.5, count: 64 * 32 * 4).withUnsafeBytes { Array($0) }
            view.environment.lighting.resource = try EnvironmentResource.generate(fromEquirectangular: ImageBuffer(width: 64, height: 32, format: .rgba32Float, pixels: grey))
            view.environment.lighting.intensityExponent = lamp ? -20 : 0
            if lamp {
                let light = DirectionalLight()
                light.light.intensity = 1000
                light.look(at: .zero, from: [0.5, 0.7, 1], relativeTo: nil)
                anchor.addChild(light)
            }
        }
        // A software renderer takes seconds to make each shader ready, so it draws a few.
        let isSoftware = ["software", "llvmpipe", "softpipe"].contains { backend.renderer.renderer.lowercased().contains($0) }
        // Each is drawn where RealityKit's was, as what reads the surroundings changes a little by its place.
        var some = cells.enumerated().filter { !isSoftware || $0.offset % 48 == 0 }.map { (cell: $0.element, place: $0.element["at"] as? Int ?? $0.offset % (side * side)) }
        // GLSL leaves acosh of less than 1 undefined, and ANGLE works a constant's out as 0, not as no number.
        if backend.renderer.renderer.contains("ANGLE") { some.removeAll { $0.cell["id"] as? String == "ND_MTL_acosh_float.out#1" } }
        let mesh = MeshResource.generatePlane(width: 1, height: 1)
        // A virtual machine's GPU gives up on a frame that takes ten seconds, as one with 64 new shaders can.
        let perFrame = 16
        var drawn: [(Cell, [Double])] = []
        for start in stride(from: 0, to: some.count, by: perFrame) {
            let part = some[start..<min(start + perFrame, some.count)]
            let planes = try part.map { cell, place in
                let material = try makeMaterial(cell, textures)
                #expect(material.undrawnNodes.isEmpty, "\(cell["id"] ?? "")")
                let plane = ModelEntity(mesh: mesh, materials: [material])
                plane.position = [Float(place % side) - 3.5, 3.5 - Float(place / side), 0]
                return plane
            }
            // Two may be measured at one place, so each has it to itself.
            var rounds: [[Int]] = []
            for (index, plane) in planes.enumerated() {
                if let round = rounds.firstIndex(where: { !$0.contains { planes[$0].position == plane.position } }) { rounds[round].append(index) } else { rounds.append([index]) }
            }
            for round in rounds {
                for index in round { anchor.addChild(planes[index]) }
                let picture = try #require(view.renderFrame(atTime: 0))
                for index in round {
                    let position = planes[index].position
                    let values = [(0.25, 0.25), (0.75, 0.25), (0.25, 0.75), (0.75, 0.75), (0.5, 0.5)].map { x, y -> Double in
                        let column = Int((Double(position.x) + 3.5 + x) * 64), row = Int((3.5 - Double(position.y) + y) * 64)
                        let value = Double(picture.pixels[row * picture.bytesPerRow + column * 4 + 1]) / 255
                        return value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
                    }
                    drawn.append((part[part.startIndex + index].cell, values))
                    planes[index].removeFromParent()
                }
            }
        }
        for (_, error) in backend.renderer.shaderModifierErrors { Issue.record("\(error)") }
        return drawn
    }

    @Test("Nodes work out what RealityKit's do")
    func values() throws {
        for (cell, ours) in try draw(cells("nodes")) {
            let theirs = try #require(cell["is"] as? [NSNumber]).map(\.doubleValue)
            #expect(zip(ours, theirs).allSatisfy { abs($0 - $1) <= 0.015 }, "\(cell["id"] ?? "") is \(ours), not \(theirs)")
        }
    }

    /// By an environment that's grey all round, and by a lamp alone.
    @Test("Surfaces' layers take light as RealityKit's do", arguments: [false, true])
    func surfaces(lamp: Bool) throws {
        let key = lamp ? "lamp" : "room"
        for (cell, ours) in try draw(cells("surfaces").filter { $0[key] != nil }, lamp: lamp) {
            let theirs = try #require(cell[key] as? NSNumber).doubleValue
            #expect(abs(ours[4] - min(theirs, 1)) <= (lamp ? 0.05 : 0.018), "\(cell["id"] ?? "") is \(ours[4]), not \(theirs)")
        }
    }
}

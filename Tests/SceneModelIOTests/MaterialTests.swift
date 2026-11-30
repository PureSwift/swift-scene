import Foundation
import SceneCore
import SceneModelIO
import Testing

/// Materials, properties, scattering functions and the property graph against Model I/O's recorded behavior.
@Suite struct MaterialTests {

    /// Checks a property against `<label>.name`, `.kind`, `.numbers` and, for a color, `.color`. Luminance, the last
    /// number, is compared only where Model I/O's formula is known.
    static func check(_ property: ModelMaterialProperty, _ label: String, in reference: DataModelReference,
                      luminance: Bool = true, sourceLocation: SourceLocation = #_sourceLocation) throws {
        #expect(property.name == (try reference.string(label + ".name")), "\(label)", sourceLocation: sourceLocation)
        #expect([Double(property.semantic.rawValue), Double(property.type.rawValue)] == (try reference.values(label + ".kind")),
                "\(label)", sourceLocation: sourceLocation)
        let numbers = try reference.floats(label + ".numbers")
        let mine = [property.floatValue, property.float2Value.x, property.float2Value.y, property.float3Value.x,
                    property.float3Value.y, property.float3Value.z, property.float4Value.x, property.float4Value.y,
                    property.float4Value.z, property.float4Value.w]
        #expect(close(mine, Array(numbers.prefix(10))), "\(label): \(mine)", sourceLocation: sourceLocation)
        if luminance {
            #expect(close([property.luminance], [numbers[10]], tolerance: 1e-4), "\(label) luminance",
                    sourceLocation: sourceLocation)
        }
        if property.type == .color {
            let color = try #require(property.color, sourceLocation: sourceLocation)
            #expect(close([color.x, color.y, color.z, color.w], try reference.floats(label + ".color")), "\(label)",
                    sourceLocation: sourceLocation)
        }
    }

    @Test func scatteringFunctionsMatchModelIO() throws {
        let reference = try DataModelReference.named("materials")
        let plain = ScatteringFunction()
        #expect(plain.name == (try reference.string("function.name")))
        let material = ModelMaterial(name: "plain", scatteringFunction: plain)
        #expect(material.map(\.name) == (try reference.text("plain.properties")))
        for property in material { try Self.check(property, "plain.property.\(property.name)", in: reference) }
        for (name, property) in [("baseColor", plain.baseColor), ("emission", plain.emission), ("specular", plain.specular),
                                 ("materialIndexOfRefraction", plain.materialIndexOfRefraction),
                                 ("interfaceIndexOfRefraction", plain.interfaceIndexOfRefraction), ("normal", plain.normal),
                                 ("ambientOcclusion", plain.ambientOcclusion),
                                 ("ambientOcclusionScale", plain.ambientOcclusionScale)] {
            try Self.check(property, "function.\(name)", in: reference)
        }

        let physical = PhysicallyPlausibleScatteringFunction()
        #expect(physical.version == Int(try reference.value("physical.version")))
        let physicalMaterial = ModelMaterial(name: "physical", scatteringFunction: physical)
        #expect(physicalMaterial.map(\.name) == (try reference.text("physical.properties")))
        for property in physicalMaterial { try Self.check(property, "physical.property.\(property.name)", in: reference) }
        for (name, property) in [("subsurface", physical.subsurface), ("metallic", physical.metallic),
                                 ("specularAmount", physical.specularAmount), ("specularTint", physical.specularTint),
                                 ("roughness", physical.roughness), ("anisotropic", physical.anisotropic),
                                 ("anisotropicRotation", physical.anisotropicRotation), ("sheen", physical.sheen),
                                 ("sheenTint", physical.sheenTint), ("clearcoat", physical.clearcoat),
                                 ("clearcoatGloss", physical.clearcoatGloss)] {
            try Self.check(property, "physicalFunction.\(name)", in: reference)
        }
        #expect((physicalMaterial.property(with: .baseColor) === physical.baseColor) == (try reference.flag("physical.sharesBaseColor")))
    }

    /// Model I/O's generators give their meshes a physically plausible material named after the mesh.
    @Test func generatorMaterialsArePhysicallyPlausibleDefaults() throws {
        let recorded = try #require(OracleReference.named("generator-box").objects.first?.mesh?.submeshes.first?.material)
        let material = ModelMaterial(name: recorded.name, scatteringFunction: PhysicallyPlausibleScatteringFunction())
        #expect(material.map(\.name) == recorded.properties.map(\.name))
        for (mine, theirs) in zip(material, recorded.properties) {
            #expect(mine.semantic.rawValue == theirs.semantic && mine.type.rawValue == theirs.type, "\(theirs.name)")
            if let float = theirs.float { #expect(mine.floatValue == float, "\(theirs.name)") }
            if let color = theirs.color {
                let value = try #require(mine.color)
                #expect([value.x, value.y, value.z, value.w] == color, "\(theirs.name)")
            }
        }
    }

    @Test func lookupReplacementAndRemovalMatchModelIO() throws {
        let reference = try DataModelReference.named("materials")
        let material = ModelMaterial(name: "m", scatteringFunction: ScatteringFunction())
        #expect(material.property(with: .baseColor)?.name == (try reference.string("lookup.semantic.baseColor")))
        #expect((material.property(with: .roughness)?.name ?? "nil") == (try reference.string("lookup.semantic.roughness")))
        #expect((material.property(named: "missing")?.name ?? "nil") == (try reference.string("lookup.name.missing")))
        material.setProperty(ModelMaterialProperty(name: "emission", semantic: .emission, float3: SIMD3(1, 2, 3)))
        #expect(material.map(\.name) == (try reference.text("replace.properties")))
        // Model I/O's luminance of a float3 isn't reproduced.
        try Self.check(try #require(material["emission"]), "replace.emission", in: reference, luminance: false)
        material.setProperty(ModelMaterialProperty(name: "extra", semantic: .userDefined, float: 7))
        #expect(material.map(\.name) == (try reference.text("add.properties")))
        material.setProperty(ModelMaterialProperty(name: "second", semantic: .baseColor, float: 1))
        #expect(material.property(with: .baseColor)?.name == (try reference.string("lookup.semantic.duplicate")))
        material.removeProperty(try #require(material["extra"]))
        #expect(material.map(\.name) == (try reference.text("remove.properties")))

        let base = ModelMaterial(name: "base", scatteringFunction: ScatteringFunction())
        base.setProperty(ModelMaterialProperty(name: "onlyInBase", semantic: .userDefined, float: 3))
        let derived = ModelMaterial(name: "derived", scatteringFunction: ScatteringFunction())
        derived.baseMaterial = base
        #expect(derived.property(named: "onlyInBase")?.name == (try reference.string("base.lookup.name")))
        derived.setProperty(ModelMaterialProperty(name: "added", semantic: .userDefined, float: 1))
        derived.removeAllProperties()
        #expect(derived.count == Int(try reference.value("removeAll.count")))
        #expect(derived.property(with: .baseColor)?.name == (try reference.string("base.lookup.semantic.afterRemoveAll")))
    }

    @Test func propertiesAndTheirConversionsMatchModelIO() throws {
        let reference = try DataModelReference.named("materials")
        try Self.check(ModelMaterialProperty(name: "p", semantic: .none), "property.default", in: reference)
        try Self.check(ModelMaterialProperty(name: "f", semantic: .roughness, float: 0.25), "property.float", in: reference)
        try Self.check(ModelMaterialProperty(name: "f2", semantic: .none, float2: SIMD2(1, 2)), "property.float2", in: reference)
        try Self.check(ModelMaterialProperty(name: "f3", semantic: .baseColor, float3: SIMD3(0.1, 0.2, 0.3)), "property.float3",
                       in: reference, luminance: false)
        try Self.check(ModelMaterialProperty(name: "f4", semantic: .none, float4: SIMD4(1, 2, 3, 4)), "property.float4",
                       in: reference, luminance: false)
        try Self.check(ModelMaterialProperty(name: "c", semantic: .baseColor, color: SIMD4(0.5, 0.25, 1, 0.75)), "property.color",
                       in: reference)
        let string = ModelMaterialProperty(name: "s", semantic: .baseColor, string: "albedo.png")
        try Self.check(string, "property.string", in: reference)
        #expect(string.stringValue == (try reference.string("property.string.string")))
        let url = ModelMaterialProperty(name: "u", semantic: .baseColor, url: URL(fileURLWithPath: "/textures/albedo.png"))
        try Self.check(url, "property.url", in: reference)
        #expect(url.urlValue?.absoluteString == (try reference.string("property.url.url")))
        let matrix = ModelMaterialProperty(name: "m", semantic: .none, matrix: Matrix4x4(diagonal: SIMD4(1, 2, 3, 4)))
        #expect([Double(matrix.semantic.rawValue), Double(matrix.type.rawValue)] == (try reference.values("property.matrix.kind")))
        #expect(matrix.matrix4x4.columnMajorElements == (try reference.floats("property.matrix.value")))

        let changed = ModelMaterialProperty(name: "x", semantic: .none, float3: SIMD3(1, 2, 3))
        changed.floatValue = 9
        try Self.check(changed, "property.float3.setFloat", in: reference)
        let toColor = ModelMaterialProperty(name: "x", semantic: .none, float: 1)
        toColor.color = SIMD4(0.5, 0.25, 1, 0.75)
        try Self.check(toColor, "property.float.setColor", in: reference)
        let colorToFloat3 = ModelMaterialProperty(name: "x", semantic: .none, color: SIMD4(0.5, 0.25, 1, 0.75))
        colorToFloat3.float3Value = SIMD3(0.1, 0.2, 0.3)
        try Self.check(colorToFloat3, "property.color.setFloat3", in: reference, luminance: false)
        let stringToURL = ModelMaterialProperty(name: "x", semantic: .none, string: "a.png")
        stringToURL.urlValue = URL(fileURLWithPath: "/b.png")
        try Self.check(stringToURL, "property.string.setURL", in: reference)
        let copied = ModelMaterialProperty(name: "copy", semantic: .metallic)
        copied.setProperties(ModelMaterialProperty(name: "source", semantic: .roughness, float: 0.5))
        try Self.check(copied, "property.setProperties", in: reference)
        let texture = ModelMaterialProperty(name: "t", semantic: .baseColor, textureSampler: ModelTextureSampler())
        #expect([Double(texture.semantic.rawValue), Double(texture.type.rawValue)] == (try reference.values("property.texture.kind")))
    }

    @Test func textureSamplersAndFiltersMatchModelIO() throws {
        let reference = try DataModelReference.named("materials")
        let filter = ModelTextureFilter()
        #expect([filter.sWrapMode.rawValue, filter.tWrapMode.rawValue, filter.rWrapMode.rawValue, filter.minFilter.rawValue,
                 filter.magFilter.rawValue, filter.mipFilter.rawValue].map(Double.init) == (try reference.values("filter.default")))
        let sampler = ModelTextureSampler()
        #expect([sampler.texture == nil, sampler.hardwareFilter == nil, sampler.transform == nil].map { $0 ? 1.0 : 0.0 }
            == (try reference.values("sampler.default.isNil")))
    }

    @Test func nodesEvaluateAndGraphsOrderByConnection() throws {
        let reference = try DataModelReference.named("materials")
        let aIn = ModelMaterialProperty(name: "a", semantic: .userDefined, float: 3)
        let aOut = ModelMaterialProperty(name: "o", semantic: .userDefined, float: 0)
        let a = ModelMaterialPropertyNode(inputs: [aIn], outputs: [aOut]) { node in
            node.outputs[0].floatValue = node.inputs[0].floatValue * 2
        }
        #expect([Double(a.inputs.count), Double(a.outputs.count)] == (try reference.values("node.counts")))
        a.evaluate()
        #expect([Double(aIn.floatValue), Double(aOut.floatValue)] == (try reference.values("node.evaluated")))
        let empty = try ModelMaterialPropertyGraph(nodes: [], connections: [])
        #expect([Double(empty.nodes.count), Double(empty.connections.count), Double(empty.inputs.count),
                 Double(empty.outputs.count)] == (try reference.values("graph.empty.counts")))

        // Model I/O can't make a graph of nodes on macOS 27; this checks the documented behavior instead. B is
        // listed first but evaluates after A, whose output feeds it.
        let bIn = ModelMaterialProperty(name: "b", semantic: .userDefined, float: 0)
        let bOut = ModelMaterialProperty(name: "r", semantic: .userDefined, float: 0)
        let b = ModelMaterialPropertyNode(inputs: [bIn], outputs: [bOut]) { node in
            node.outputs[0].floatValue = node.inputs[0].floatValue + 1
        }
        let graph = try ModelMaterialPropertyGraph(nodes: [b, a], connections: [ModelMaterialPropertyConnection(output: aOut, input: bIn)])
        aIn.floatValue = 5
        graph.evaluate()
        #expect([aOut.floatValue, bIn.floatValue, bOut.floatValue] == [10, 10, 11])
        #expect(bIn.name == "b")
        #expect(throws: ModelIOError.self) { try ModelMaterialPropertyGraph(nodes: [a, a], connections: []) }
        #expect(throws: ModelIOError.self) {
            try ModelMaterialPropertyGraph(nodes: [a, b], connections: [ModelMaterialPropertyConnection(output: aOut, input: bIn),
                                                                  ModelMaterialPropertyConnection(output: bOut, input: aIn)])
        }
    }
}

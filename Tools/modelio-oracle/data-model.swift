// Records how Apple's Model I/O data model behaves, as reference data for SceneModel's Phase 1 tests: vertex
// formats and descriptors, submeshes, materials, transforms, animated values, the object graph, cameras and lights.
// macOS only; never part of a build or test. It produces data only.
//
//   xcrun swift Tools/modelio-oracle/data-model.swift Tests/SceneModelTests/Fixtures
//
// Writes one JSON file per family to <fixtures>/oracle/model-<family>.json. Each holds labelled records of numbers
// and text; the labels are what the tests look up. The schema is in Tests/SceneModelTests/Fixtures/README.md.
import CoreGraphics
import Foundation
import ModelIO
import simd

let schemaVersion = 2

struct Record: Encodable {
    var label: String
    var values: [Double]?
    var text: [String]?
}

struct Family: Encodable {
    struct Source: Encodable {
        var tool = "modelio-oracle"
        var schemaVersion: Int
        var operatingSystem: String
    }
    var source: Source
    var name: String
    var operation: String
    var records: [Record]
}

final class Recorder {
    var records: [Record] = []
    func values(_ label: String, _ values: [Double]) { records.append(Record(label: label, values: values)) }
    func values(_ label: String, _ values: [Float]) { self.values(label, values.map(Double.init)) }
    func value(_ label: String, _ value: Double) { values(label, [value] as [Double]) }
    func value(_ label: String, _ value: Float) { values(label, [Double(value)]) }
    func value(_ label: String, _ value: Int) { values(label, [Double(value)] as [Double]) }
    func value(_ label: String, _ value: UInt) { values(label, [Double(value)] as [Double]) }
    func flag(_ label: String, _ value: Bool) { values(label, [value ? 1 : 0] as [Double]) }
    func text(_ label: String, _ text: [String]) { records.append(Record(label: label, text: text)) }
    func text(_ label: String, _ text: String) { self.text(label, [text]) }
    func vector(_ label: String, _ v: SIMD2<Float>) { values(label, [v.x, v.y]) }
    func vector(_ label: String, _ v: SIMD3<Float>) { values(label, [v.x, v.y, v.z]) }
    func vector(_ label: String, _ v: SIMD4<Float>) { values(label, [v.x, v.y, v.z, v.w]) }
    func vector(_ label: String, _ v: SIMD3<Double>) { values(label, [v.x, v.y, v.z]) }
    /// Column-major.
    func matrix(_ label: String, _ m: simd_float4x4) {
        values(label, [m.columns.0, m.columns.1, m.columns.2, m.columns.3].flatMap { [$0.x, $0.y, $0.z, $0.w] })
    }
    func color(_ label: String, _ color: CGColor?) {
        guard let color else { return text(label, "nil") }
        let srgb = color.converted(to: CGColorSpace(name: CGColorSpace.sRGB)!, intent: .defaultIntent, options: nil) ?? color
        values(label, (srgb.components ?? []).map(Double.init))
        text(label + ".colorSpace", (color.colorSpace?.name as String?) ?? "unknown")
    }
}

let fixtures = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "Tests/SceneModelTests/Fixtures")
let output = fixtures.appendingPathComponent("oracle")
try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)

func write(_ family: String, _ operation: String, _ body: (Recorder) -> Void) throws {
    let recorder = Recorder()
    body(recorder)
    let name = "model-" + family
    let result = Family(source: .init(schemaVersion: schemaVersion,
                                      operatingSystem: ProcessInfo.processInfo.operatingSystemVersionString),
                        name: name, operation: operation, records: recorder.records)
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys, .prettyPrinted, .withoutEscapingSlashes]
    encoder.nonConformingFloatEncodingStrategy = .convertToString(positiveInfinity: "inf", negativeInfinity: "-inf", nan: "nan")
    try encoder.encode(result).write(to: output.appendingPathComponent(name + ".json"))
    print("wrote \(name) (\(recorder.records.count) records)")
}

// MARK: Vertex formats

let formats: [(String, MDLVertexFormat)] = [
    ("invalid", .invalid),
    ("uChar", .uChar), ("uChar2", .uChar2), ("uChar3", .uChar3), ("uChar4", .uChar4),
    ("char", .char), ("char2", .char2), ("char3", .char3), ("char4", .char4),
    ("uCharNormalized", .uCharNormalized), ("uChar2Normalized", .uChar2Normalized),
    ("uChar3Normalized", .uChar3Normalized), ("uChar4Normalized", .uChar4Normalized),
    ("charNormalized", .charNormalized), ("char2Normalized", .char2Normalized),
    ("char3Normalized", .char3Normalized), ("char4Normalized", .char4Normalized),
    ("uShort", .uShort), ("uShort2", .uShort2), ("uShort3", .uShort3), ("uShort4", .uShort4),
    ("short", .short), ("short2", .short2), ("short3", .short3), ("short4", .short4),
    ("uShortNormalized", .uShortNormalized), ("uShort2Normalized", .uShort2Normalized),
    ("uShort3Normalized", .uShort3Normalized), ("uShort4Normalized", .uShort4Normalized),
    ("shortNormalized", .shortNormalized), ("short2Normalized", .short2Normalized),
    ("short3Normalized", .short3Normalized), ("short4Normalized", .short4Normalized),
    ("uInt", .uInt), ("uInt2", .uInt2), ("uInt3", .uInt3), ("uInt4", .uInt4),
    ("int", .int), ("int2", .int2), ("int3", .int3), ("int4", .int4),
    ("half", .half), ("half2", .half2), ("half3", .half3), ("half4", .half4),
    ("float", .float), ("float2", .float2), ("float3", .float3), ("float4", .float4),
    ("int1010102Normalized", .int1010102Normalized), ("uInt1010102Normalized", .uInt1010102Normalized),
]

try write("vertex-formats", "MDLVertexFormat raw values; sizes from setPackedOffsets and setPackedStrides") { r in
    for (name, format) in formats {
        // The size Model I/O packs a format to: the offset of a float that follows it, and the stride of the two.
        let descriptor = MDLVertexDescriptor()
        descriptor.attributes[0] = MDLVertexAttribute(name: "a", format: format, offset: 0, bufferIndex: 0)
        descriptor.attributes[1] = MDLVertexAttribute(name: "b", format: .float, offset: 0, bufferIndex: 0)
        descriptor.setPackedOffsets()
        descriptor.setPackedStrides()
        let next = (descriptor.attributes[1] as! MDLVertexAttribute).offset
        let stride = (descriptor.layouts[0] as! MDLVertexBufferLayout).stride
        r.values("format." + name, [Double(format.rawValue), Double(next), Double(stride)])
    }
}

// MARK: Vertex descriptors

func describe(_ attribute: MDLVertexAttribute) -> [Double] {
    [Double(attribute.format.rawValue), Double(attribute.offset), Double(attribute.bufferIndex), attribute.time]
        + [attribute.initializationValue.x, attribute.initializationValue.y, attribute.initializationValue.z,
           attribute.initializationValue.w].map(Double.init)
}

func names(_ descriptor: MDLVertexDescriptor) -> [String] {
    descriptor.attributes.map { ($0 as! MDLVertexAttribute).name }
}

try write("vertex-descriptor", "MDLVertexDescriptor and MDLVertexAttribute") { r in
    let fresh = MDLVertexDescriptor()
    r.value("default.attributeCount", fresh.attributes.count)
    r.value("default.layoutCount", fresh.layouts.count)
    r.values("default.attribute0", describe(fresh.attributes[0] as! MDLVertexAttribute))
    r.text("default.attribute0.name", (fresh.attributes[0] as! MDLVertexAttribute).name)
    r.value("default.layout0.stride", (fresh.layouts[0] as! MDLVertexBufferLayout).stride)

    let attribute = MDLVertexAttribute()
    r.values("attribute.default", describe(attribute))
    r.text("attribute.default.name", attribute.name)
    let named = MDLVertexAttribute(name: "position", format: .float3, offset: 4, bufferIndex: 1)
    r.values("attribute.named", describe(named))

    let added = MDLVertexDescriptor()
    added.addOrReplaceAttribute(MDLVertexAttribute(name: "position", format: .float3, offset: 0, bufferIndex: 0))
    r.value("addOrReplace.first.count", added.attributes.count)
    r.text("addOrReplace.first.names", names(added))
    added.addOrReplaceAttribute(MDLVertexAttribute(name: "normal", format: .float3, offset: 12, bufferIndex: 0))
    added.addOrReplaceAttribute(MDLVertexAttribute(name: "position", format: .half4, offset: 0, bufferIndex: 0))
    r.value("addOrReplace.replace.count", added.attributes.count)
    r.text("addOrReplace.replace.names", names(added))
    r.values("addOrReplace.replace.position", describe(added.attributeNamed("position")!))
    let timed = MDLVertexAttribute(name: "position", format: .float2, offset: 0, bufferIndex: 0)
    timed.time = 1
    added.addOrReplaceAttribute(timed)
    r.value("addOrReplace.timed.count", added.attributes.count)
    r.text("addOrReplace.timed.names", names(added))
    r.values("addOrReplace.timed.position", describe(added.attributeNamed("position")!))

    added.removeAttributeNamed("normal")
    r.value("remove.count", added.attributes.count)
    r.text("remove.names", names(added))
    r.flag("remove.lookup.isNil", added.attributeNamed("normal") == nil)
    r.flag("lookup.missing.isNil", added.attributeNamed("missing") == nil)

    // Packing across two buffers, with the attributes out of buffer order.
    let packed = MDLVertexDescriptor()
    packed.attributes[0] = MDLVertexAttribute(name: "position", format: .float3, offset: 99, bufferIndex: 0)
    packed.attributes[1] = MDLVertexAttribute(name: "color", format: .uChar4Normalized, offset: 99, bufferIndex: 1)
    packed.attributes[2] = MDLVertexAttribute(name: "normal", format: .half3, offset: 99, bufferIndex: 0)
    packed.attributes[3] = MDLVertexAttribute(name: "textureCoordinate", format: .float2, offset: 99, bufferIndex: 1)
    packed.attributes[4] = MDLVertexAttribute(name: "unused", format: .invalid, offset: 99, bufferIndex: 0)
    packed.setPackedOffsets()
    r.values("packed.offsets", (0..<5).map { Double((packed.attributes[$0] as! MDLVertexAttribute).offset) })
    packed.setPackedStrides()
    r.values("packed.strides", (0..<3).map { Double((packed.layouts[$0] as! MDLVertexBufferLayout).stride) })

    // Strides from offsets the app set, not packed ones.
    let manual = MDLVertexDescriptor()
    manual.attributes[0] = MDLVertexAttribute(name: "position", format: .float3, offset: 16, bufferIndex: 0)
    manual.attributes[1] = MDLVertexAttribute(name: "normal", format: .float3, offset: 0, bufferIndex: 0)
    manual.setPackedStrides()
    r.value("manual.stride", (manual.layouts[0] as! MDLVertexBufferLayout).stride)

    let copy = MDLVertexDescriptor(vertexDescriptor: packed)
    r.value("copy.attributeCount", copy.attributes.count)
    r.text("copy.names", names(copy))
    r.flag("copy.distinctAttributes", copy.attributes[0] as AnyObject !== packed.attributes[0] as AnyObject)

    packed.reset()
    r.value("reset.attributeCount", packed.attributes.count)
    r.value("reset.layoutCount", packed.layouts.count)
    r.text("reset.names", names(packed))
}

// MARK: Meshes and submeshes

func indices(_ submesh: MDLSubmesh) -> [Double] {
    let map = submesh.indexBuffer.map()
    return (0..<submesh.indexCount).map { index in
        switch submesh.indexType {
        case .uInt8: Double(map.bytes.load(fromByteOffset: index, as: UInt8.self))
        case .uInt16: Double(map.bytes.load(fromByteOffset: index * 2, as: UInt16.self))
        default: Double(map.bytes.load(fromByteOffset: index * 4, as: UInt32.self))
        }
    }
}

func bytes(_ buffer: MDLMeshBuffer?) -> [Double] {
    guard let buffer else { return [] }
    let map = buffer.map()
    return (0..<buffer.length).map { Double(map.bytes.load(fromByteOffset: $0, as: UInt8.self)) }
}

func record(topology: MDLSubmeshTopology?, as label: String, in r: Recorder) {
    guard let topology else { return r.text(label, "nil") }
    r.values(label + ".counts", [topology.faceCount, topology.vertexCreaseCount, topology.edgeCreaseCount,
                                 topology.holeCount].map(Double.init))
    r.values(label + ".faceTopology", bytes(topology.faceTopology))
}

try write("mesh", "MDLMesh, MDLSubmesh and MDLSubmeshTopology") { r in
    let cube = fixtures.appendingPathComponent("assets/cube.obj")
    let asset = MDLAsset(url: cube, vertexDescriptor: nil, bufferAllocator: nil, preserveTopology: true, error: nil)
    let mesh = asset.object(at: 0) as! MDLMesh
    let quads = mesh.submeshes![0] as! MDLSubmesh
    r.value("quads.geometryType", quads.geometryType.rawValue)
    record(topology: quads.topology, as: "quads.topology", in: r)

    let triangles = MDLSubmesh(mdlSubmesh: quads, indexType: .uInt16, geometryType: .triangles)
    r.flag("quadsToTriangles.isNil", triangles == nil)
    if let triangles {
        r.values("quadsToTriangles.indices", indices(triangles))
        r.values("quadsToTriangles.types", [Double(triangles.indexType.rawValue), Double(triangles.geometryType.rawValue)])
        r.text("quadsToTriangles.name", triangles.name)
        r.text("quadsToTriangles.material", triangles.material?.name ?? "nil")
        record(topology: triangles.topology, as: "quadsToTriangles.topology", in: r)
    }
    r.values("quads.indices", indices(quads))
    let toLines = MDLSubmesh(mdlSubmesh: quads, indexType: .uInt32, geometryType: .lines)
    r.flag("quadsToLines.isNil", toLines == nil)
    if let toLines { r.values("quadsToLines.indices", indices(toLines)) }

    let flat = MDLAsset(url: cube, vertexDescriptor: nil, bufferAllocator: nil, preserveTopology: false, error: nil)
    let flatMesh = flat.object(at: 0) as! MDLMesh
    let flatSubmesh = flatMesh.submeshes![0] as! MDLSubmesh
    record(topology: flatSubmesh.topology, as: "triangles.topology", in: r)
    record(topology: MDLSubmeshTopology(submesh: flatSubmesh), as: "triangles.madeTopology", in: r)
    record(topology: MDLSubmeshTopology(submesh: quads), as: "quads.madeTopology", in: r)

    let as8 = flatSubmesh.indexBuffer(asIndexType: .uInt8)
    r.values("indexBufferAs8", [Double(as8.length)] + bytes(as8).prefix(6))
    let as32 = flatSubmesh.indexBuffer(asIndexType: .uInt32)
    r.value("indexBufferAs32.length", as32.length)
    r.value("indexBufferAs16.length", flatSubmesh.indexBuffer(asIndexType: .uInt16).length)
    let narrow = MDLSubmesh(indexBuffer: MDLMeshBufferDataAllocator().newBuffer(with: Data(count: 12), type: .index), indexCount: 6,
                            indexType: .uInt16, geometryType: .triangles, material: nil)
    r.values("indexBufferAs.fromUInt16.lengths", [MDLIndexBitDepth.uInt8, .uInt32].map { Double(narrow.indexBuffer(asIndexType: $0).length) })
    r.value("triangles.indexType", flatSubmesh.indexType.rawValue)

    // A mesh made from buffers: its bounding box, vertex count and allocator.
    var positions: [Float] = [0, 0, 0, 1, 0, 0, 0, 2, 0, 9, 9, 9]
    let data = Data(bytes: &positions, count: positions.count * 4)
    let allocator = MDLMeshBufferDataAllocator()
    let vertexBuffer = allocator.newBuffer(with: data, type: .vertex)
    var triangle: [UInt16] = [0, 1, 2]
    let indexBuffer = allocator.newBuffer(with: Data(bytes: &triangle, count: 6), type: .index)
    let descriptor = MDLVertexDescriptor()
    descriptor.attributes[0] = MDLVertexAttribute(name: MDLVertexAttributePosition, format: .float3, offset: 0, bufferIndex: 0)
    descriptor.layouts[0] = MDLVertexBufferLayout(stride: 12)
    let submesh = MDLSubmesh(indexBuffer: indexBuffer, indexCount: 3, indexType: .uInt16, geometryType: .triangles, material: nil)
    let made = MDLMesh(vertexBuffer: vertexBuffer, vertexCount: 4, descriptor: descriptor, submeshes: [submesh])
    r.vector("made.boundingBox.min", made.boundingBox.minBounds)
    r.vector("made.boundingBox.max", made.boundingBox.maxBounds)
    r.text("made.submeshName", submesh.name)
    r.value("made.descriptorAttributeCount", made.vertexDescriptor.attributes.count)
    r.value("made.vertexBufferCount", made.vertexBuffers.count)
    let empty = MDLMesh(vertexBuffer: vertexBuffer, vertexCount: 4, descriptor: descriptor, submeshes: [])
    r.vector("noSubmeshes.boundingBox.min", empty.boundingBox.minBounds)
    r.vector("noSubmeshes.boundingBox.max", empty.boundingBox.maxBounds)
    let empty2 = MDLMesh()
    r.vector("empty.boundingBox.min", empty2.boundingBox.minBounds)
    r.vector("empty.boundingBox.max", empty2.boundingBox.maxBounds)
    r.value("empty.vertexCount", empty2.vertexCount)
    r.value("empty.vertexBufferCount", empty2.vertexBuffers.count)
    r.value("empty.descriptorAttributeCount", empty2.vertexDescriptor.attributes.count)

    // Attribute data in the stored format and converted.
    let box = MDLMesh(boxWithExtent: [1, 2, 3], segments: [1, 1, 1], inwardNormals: false, geometryType: .triangles, allocator: nil)
    for name in [MDLVertexAttributePosition, MDLVertexAttributeTextureCoordinate] {
        if let data = box.vertexAttributeData(forAttributeNamed: name) {
            r.values("attributeData.\(name)", [Double(data.format.rawValue), Double(data.stride), Double(data.bufferSize)])
        }
        for (formatName, format) in [("float4", MDLVertexFormat.float4), ("half2", .half2), ("float", .float)] {
            guard let data = box.vertexAttributeData(forAttributeNamed: name, as: format) else {
                r.text("attributeData.\(name).as.\(formatName)", "nil")
                continue
            }
            let count = min(data.bufferSize, 3 * data.stride)
            r.values("attributeData.\(name).as.\(formatName)",
                     [Double(data.format.rawValue), Double(data.stride), Double(data.bufferSize)]
                        + (0..<count).map { Double(data.dataStart.load(fromByteOffset: $0, as: UInt8.self)) })
        }
    }
    r.flag("attributeData.missing.isNil", box.vertexAttributeData(forAttributeNamed: "missing") == nil)
}

// MARK: Materials

func record(_ property: MDLMaterialProperty, as label: String, in r: Recorder) {
    r.text(label + ".name", property.name)
    r.values(label + ".kind", [Double(property.semantic.rawValue), Double(property.type.rawValue)])
    r.values(label + ".numbers", [property.floatValue] + [property.float2Value.x, property.float2Value.y]
                + [property.float3Value.x, property.float3Value.y, property.float3Value.z]
                + [property.float4Value.x, property.float4Value.y, property.float4Value.z, property.float4Value.w]
                + [property.luminance])
    if property.type == .color { r.color(label + ".color", property.color) }
    if property.type == .string { r.text(label + ".string", property.stringValue ?? "nil") }
    if property.type == .URL { r.text(label + ".url", property.urlValue?.absoluteString ?? "nil") }
}

func record(_ material: MDLMaterial, as label: String, in r: Recorder) {
    r.text(label + ".name", material.name)
    r.text(label + ".properties", (0..<material.count).map { material[$0]!.name })
    for index in 0..<material.count { record(material[index]!, as: "\(label).property.\(material[index]!.name)", in: r) }
}

try write("materials", "MDLMaterial, MDLMaterialProperty, MDLScatteringFunction and the property graph") { r in
    let plain = MDLScatteringFunction()
    r.text("function.name", plain.name)
    record(MDLMaterial(name: "plain", scatteringFunction: plain), as: "plain", in: r)
    for (name, property) in [("baseColor", plain.baseColor), ("emission", plain.emission), ("specular", plain.specular),
                             ("materialIndexOfRefraction", plain.materialIndexOfRefraction),
                             ("interfaceIndexOfRefraction", plain.interfaceIndexOfRefraction), ("normal", plain.normal),
                             ("ambientOcclusion", plain.ambientOcclusion),
                             ("ambientOcclusionScale", plain.ambientOcclusionScale)] {
        record(property, as: "function.\(name)", in: r)
    }
    let physical = MDLPhysicallyPlausibleScatteringFunction()
    r.value("physical.version", physical.version)
    let physicalMaterial = MDLMaterial(name: "physical", scatteringFunction: physical)
    record(physicalMaterial, as: "physical", in: r)
    for (name, property) in [("subsurface", physical.subsurface), ("metallic", physical.metallic),
                             ("specularAmount", physical.specularAmount), ("specularTint", physical.specularTint),
                             ("roughness", physical.roughness), ("anisotropic", physical.anisotropic),
                             ("anisotropicRotation", physical.anisotropicRotation), ("sheen", physical.sheen),
                             ("sheenTint", physical.sheenTint), ("clearcoat", physical.clearcoat),
                             ("clearcoatGloss", physical.clearcoatGloss)] {
        record(property, as: "physicalFunction.\(name)", in: r)
    }
    // Whether the material lists the function's own property objects.
    r.flag("physical.sharesBaseColor", physicalMaterial.property(with: .baseColor) === physical.baseColor)

    // Lookup, replacement and removal.
    let material = MDLMaterial(name: "m", scatteringFunction: MDLScatteringFunction())
    r.text("lookup.semantic.baseColor", material.property(with: .baseColor)?.name ?? "nil")
    r.text("lookup.semantic.roughness", material.property(with: .roughness)?.name ?? "nil")
    r.text("lookup.name.missing", material.propertyNamed("missing")?.name ?? "nil")
    material.setProperty(MDLMaterialProperty(name: "emission", semantic: .emission, float3: [1, 2, 3]))
    r.text("replace.properties", (0..<material.count).map { material[$0]!.name })
    record(material.propertyNamed("emission")!, as: "replace.emission", in: r)
    material.setProperty(MDLMaterialProperty(name: "extra", semantic: .userDefined, float: 7))
    r.text("add.properties", (0..<material.count).map { material[$0]!.name })
    material.setProperty(MDLMaterialProperty(name: "second", semantic: .baseColor, float: 1))
    r.text("lookup.semantic.duplicate", material.property(with: .baseColor)?.name ?? "nil")
    material.remove(material.propertyNamed("extra")!)
    r.text("remove.properties", (0..<material.count).map { material[$0]!.name })

    let base = MDLMaterial(name: "base", scatteringFunction: MDLScatteringFunction())
    base.setProperty(MDLMaterialProperty(name: "onlyInBase", semantic: .userDefined, float: 3))
    let derived = MDLMaterial(name: "derived", scatteringFunction: MDLScatteringFunction())
    derived.base = base
    r.text("base.lookup.name", derived.propertyNamed("onlyInBase")?.name ?? "nil")
    derived.removeAllProperties()
    r.value("removeAll.count", derived.count)
    r.text("base.lookup.semantic.afterRemoveAll", derived.property(with: .baseColor)?.name ?? "nil")
    r.text("base.lookup.name.afterRemoveAll", derived.propertyNamed("baseColor")?.name ?? "nil")

    // Properties and their conversions.
    record(MDLMaterialProperty(name: "p", semantic: .none), as: "property.default", in: r)
    record(MDLMaterialProperty(name: "f", semantic: .roughness, float: 0.25), as: "property.float", in: r)
    record(MDLMaterialProperty(name: "f2", semantic: .none, float2: [1, 2]), as: "property.float2", in: r)
    record(MDLMaterialProperty(name: "f3", semantic: .baseColor, float3: [0.1, 0.2, 0.3]), as: "property.float3", in: r)
    record(MDLMaterialProperty(name: "f4", semantic: .none, float4: [1, 2, 3, 4]), as: "property.float4", in: r)
    let srgb = CGColor(srgbRed: 0.5, green: 0.25, blue: 1, alpha: 0.75)
    record(MDLMaterialProperty(name: "c", semantic: .baseColor, color: srgb), as: "property.color", in: r)
    record(MDLMaterialProperty(name: "s", semantic: .baseColor, string: "albedo.png"), as: "property.string", in: r)
    record(MDLMaterialProperty(name: "u", semantic: .baseColor, url: URL(fileURLWithPath: "/textures/albedo.png")),
           as: "property.url", in: r)
    let matrix = MDLMaterialProperty(name: "m", semantic: .none, matrix4x4: matrix_float4x4(diagonal: [1, 2, 3, 4]))
    r.values("property.matrix.kind", [Double(matrix.semantic.rawValue), Double(matrix.type.rawValue)])
    r.matrix("property.matrix.value", matrix.matrix4x4)

    let changed = MDLMaterialProperty(name: "x", semantic: .none, float3: [1, 2, 3])
    changed.floatValue = 9
    record(changed, as: "property.float3.setFloat", in: r)
    let toColor = MDLMaterialProperty(name: "x", semantic: .none, float: 1)
    toColor.color = srgb
    record(toColor, as: "property.float.setColor", in: r)
    let colorToFloat3 = MDLMaterialProperty(name: "x", semantic: .none, color: srgb)
    colorToFloat3.float3Value = [0.1, 0.2, 0.3]
    record(colorToFloat3, as: "property.color.setFloat3", in: r)
    let stringToURL = MDLMaterialProperty(name: "x", semantic: .none, string: "a.png")
    stringToURL.urlValue = URL(fileURLWithPath: "/b.png")
    record(stringToURL, as: "property.string.setURL", in: r)
    let copied = MDLMaterialProperty(name: "copy", semantic: .metallic)
    copied.setProperties(MDLMaterialProperty(name: "source", semantic: .roughness, float: 0.5))
    record(copied, as: "property.setProperties", in: r)

    // Texture sampler and filter defaults.
    let filter = MDLTextureFilter()
    r.values("filter.default", [filter.sWrapMode.rawValue, filter.tWrapMode.rawValue, filter.rWrapMode.rawValue,
                                filter.minFilter.rawValue, filter.magFilter.rawValue, filter.mipFilter.rawValue].map(Double.init))
    let sampler = MDLTextureSampler()
    r.values("sampler.default.isNil", [sampler.texture == nil, sampler.hardwareFilter == nil, sampler.transform == nil].map { $0 ? 1.0 : 0.0 })
    let texture = MDLMaterialProperty(name: "t", semantic: .baseColor, textureSampler: sampler)
    r.values("property.texture.kind", [Double(texture.semantic.rawValue), Double(texture.type.rawValue)])

    // The property graph. A node evaluates its function; a graph of nodes can't be made on macOS 27:
    // MDLMaterialPropertyGraph(nodes:connections:) raises "input cannot be assigned to multiple nodes" for any node,
    // so only the empty graph and a node on its own are recorded.
    let aIn = MDLMaterialProperty(name: "a", semantic: .userDefined, float: 3)
    let aOut = MDLMaterialProperty(name: "o", semantic: .userDefined, float: 0)
    let a = MDLMaterialPropertyNode(inputs: [aIn], outputs: [aOut]) { node in
        node.outputs[0].floatValue = node.inputs[0].floatValue * 2
    }
    r.values("node.counts", [Double(a.inputs.count), Double(a.outputs.count)])
    r.flag("node.sharesInput", a.inputs[0] === aIn)
    a.evaluationFunction(a)
    r.values("node.evaluated", [aIn.floatValue, aOut.floatValue].map(Double.init))
    let connection = MDLMaterialPropertyConnection(output: aOut, input: aIn)
    r.flag("connection.keepsProperties", connection.output === aOut && connection.input === aIn)
    let empty = MDLMaterialPropertyGraph(nodes: [], connections: [])
    r.values("graph.empty.counts", [Double(empty.nodes.count), Double(empty.connections.count),
                                    Double(empty.inputs.count), Double(empty.outputs.count)])
    empty.evaluate()
}

// MARK: Transforms

func record(_ transform: MDLTransform, as label: String, in r: Recorder) {
    r.vector(label + ".translation", transform.translation)
    r.vector(label + ".rotation", transform.rotation)
    r.vector(label + ".shear", transform.shear)
    r.vector(label + ".scale", transform.scale)
    r.matrix(label + ".matrix", transform.matrix)
}

try write("transform", "MDLTransform") { r in
    let identity = MDLTransform()
    record(identity, as: "default", in: r)
    r.values("default.times", [identity.minimumTime, identity.maximumTime])
    r.values("default.keyTimes", identity.keyTimes.map { $0.doubleValue })
    r.flag("default.resetsTransform", identity.resetsTransform)

    for (name, set) in [
        ("translation", { (t: MDLTransform) in t.translation = [1, 2, 3] }),
        ("rotation", { $0.rotation = [0.1, 0.2, 0.3] }),
        ("rotationX", { $0.rotation = [0.5, 0, 0] }),
        ("shear", { $0.shear = [0.1, 0.2, 0.3] }),
        ("scale", { $0.scale = [2, 3, 4] }),
        ("all", { $0.translation = [1, 2, 3]; $0.rotation = [0.1, 0.2, 0.3]; $0.shear = [0.1, 0.2, 0.3]; $0.scale = [2, 3, 4] }),
    ] as [(String, (MDLTransform) -> Void)] {
        let transform = MDLTransform()
        set(transform)
        record(transform, as: "set.\(name)", in: r)
        r.matrix("set.\(name).rotationMatrix", transform.rotationMatrix(atTime: 0))
    }

    // Decomposition of a matrix with rotation, shear and a mirroring scale.
    let source = MDLTransform()
    source.translation = [4, -5, 6]
    source.rotation = [0.3, -0.7, 1.1]
    source.shear = [0.2, -0.1, 0.4]
    source.scale = [1.5, -2, 0.5]
    let decomposed = MDLTransform(matrix: source.matrix)
    record(decomposed, as: "decomposed", in: r)
    let pure = MDLTransform(matrix: matrix_float4x4(simd_quatf(angle: 2.5, axis: simd_normalize(SIMD3<Float>(1, 2, 3)))))
    record(pure, as: "decomposed.largeRotation", in: r)
    let set = MDLTransform()
    set.matrix = source.matrix
    record(set, as: "setMatrix", in: r)

    // Keyed values and sampling between, before and after the keys.
    let keyed = MDLTransform()
    keyed.setTranslation([0, 0, 0], forTime: 0)
    keyed.setTranslation([10, 20, 0], forTime: 2)
    keyed.setRotation([0, 0, 0], forTime: 0)
    keyed.setRotation([0, 3, 0], forTime: 2)
    keyed.setScale([1, 1, 1], forTime: 1)
    r.values("keyed.keyTimes", keyed.keyTimes.map { $0.doubleValue })
    r.values("keyed.times", [keyed.minimumTime, keyed.maximumTime])
    for time in [-1.0, 0, 0.5, 1, 2, 3] {
        r.vector("keyed.translation.\(time)", keyed.translation(atTime: time))
        r.vector("keyed.rotation.\(time)", keyed.rotation(atTime: time))
        r.matrix("keyed.localTransform.\(time)", keyed.localTransform(atTime: time))
    }
    r.vector("keyed.translation", keyed.translation)
    r.matrix("keyed.matrix", keyed.matrix)

    let local = MDLTransform()
    local.setLocalTransform(matrix_float4x4(diagonal: [2, 2, 2, 1]), forTime: 1)
    local.setLocalTransform(matrix_float4x4(diagonal: [4, 4, 4, 1]), forTime: 3)
    r.values("setLocalTransform.keyTimes", local.keyTimes.map { $0.doubleValue })
    r.matrix("setLocalTransform.at2", local.localTransform(atTime: 2))
    local.setLocalTransform(matrix_float4x4(diagonal: [3, 3, 3, 1]))
    r.values("setLocalTransform.untimed.keyTimes", local.keyTimes.map { $0.doubleValue })
    r.matrix("setLocalTransform.untimed.at2", local.localTransform(atTime: 2))

    let modified = MDLTransform()
    modified.setTranslation([1, 0, 0], forTime: 1)
    modified.translation = [5, 0, 0]
    r.values("setUntimedAfterKey.keyTimes", modified.keyTimes.map { $0.doubleValue })
    r.vector("setUntimedAfterKey.at1", modified.translation(atTime: 1))

    let identityAgain = MDLTransform()
    identityAgain.translation = [1, 2, 3]
    identityAgain.setTranslation([7, 0, 0], forTime: 4)
    identityAgain.setIdentity()
    record(identityAgain, as: "setIdentity", in: r)
    r.values("setIdentity.keyTimes", identityAgain.keyTimes.map { $0.doubleValue })

    // Global transforms through a hierarchy.
    let parent = MDLObject()
    parent.name = "parent"
    let parentTransform = MDLTransform()
    parentTransform.translation = [10, 0, 0]
    parentTransform.scale = [2, 2, 2]
    parent.transform = parentTransform
    let child = MDLObject()
    child.name = "child"
    let childTransform = MDLTransform()
    childTransform.translation = [0, 1, 0]
    child.transform = childTransform
    parent.addChild(child)
    r.matrix("global.child", MDLTransform.globalTransform(with: child, atTime: 0))
    childTransform.resetsTransform = true
    r.matrix("global.child.resets", MDLTransform.globalTransform(with: child, atTime: 0))
    let bare = MDLObject()
    parent.addChild(bare)
    r.matrix("global.noTransform", MDLTransform.globalTransform(with: bare, atTime: 0))
}

// MARK: Animated values

try write("animated-values", "MDLAnimatedValue and its subclasses") { r in
    let scalar = MDLAnimatedScalar()
    r.values("scalar.empty", [Double(scalar.timeSampleCount), scalar.minimumTime, scalar.maximumTime,
                              scalar.isAnimated() ? 1 : 0, Double(scalar.interpolation.rawValue),
                              Double(scalar.precision.rawValue), Double(scalar.floatValue(atTime: 1))])
    scalar.setFloat(0, atTime: 0)
    r.values("scalar.one", [Double(scalar.timeSampleCount), scalar.isAnimated() ? 1 : 0, Double(scalar.precision.rawValue)])
    scalar.setFloat(10, atTime: 2)
    scalar.setFloat(4, atTime: 1)
    scalar.setFloat(6, atTime: 1)
    r.values("scalar.keyTimes", scalar.keyTimes.map { $0.doubleValue })
    r.values("scalar.counts", [Double(scalar.timeSampleCount), scalar.minimumTime, scalar.maximumTime, scalar.isAnimated() ? 1 : 0])
    r.values("scalar.linear", [-1, 0, 0.5, 1, 1.5, 2, 3].map { Double(scalar.floatValue(atTime: $0)) })
    scalar.interpolation = .constant
    r.values("scalar.constant", [-1, 0, 0.5, 1, 1.5, 1.999, 2, 3].map { Double(scalar.floatValue(atTime: $0)) })
    var floats = [Float](repeating: 0, count: 5)
    let gotten = scalar.__getFloatArray(&floats, maxCount: 5)
    r.values("scalar.getFloatArray", [Double(gotten)] + floats.map(Double.init))
    var times = [Double](repeating: 0, count: 5)
    let gottenTimes = scalar.__getTimes(&times, maxCount: 5)
    r.values("scalar.getTimes", [Double(gottenTimes)] + times)
    scalar.clear()
    r.value("scalar.cleared", scalar.timeSampleCount)

    let double = MDLAnimatedScalar()
    double.setDouble(1, atTime: 0)
    r.value("scalar.double.precision", double.precision.rawValue)
    double.setFloat(2, atTime: 1)
    r.value("scalar.mixed.precision", double.precision.rawValue)

    let reset = MDLAnimatedScalar()
    let resetValues: [Float] = [5, 1, 3]
    let resetTimes: [Double] = [2, 0, 1]
    reset.reset(floatArray: resetValues, atTimes: resetTimes)
    r.values("scalar.reset.keyTimes", reset.keyTimes.map { $0.doubleValue })
    r.values("scalar.reset.at", [0, 0.5, 1, 2].map { Double(reset.floatValue(atTime: $0)) })

    let vector = MDLAnimatedVector3()
    vector.setFloat3([0, 0, 0], atTime: 0)
    vector.setFloat3([2, 4, 8], atTime: 1)
    r.vector("vector3.at.0.25", vector.float3Value(atTime: 0.25))
    r.value("vector3.precision", vector.precision.rawValue)

    let quaternion = MDLAnimatedQuaternion()
    quaternion.setFloatQuaternion(simd_quatf(angle: 0, axis: [0, 1, 0]), atTime: 0)
    quaternion.setFloatQuaternion(simd_quatf(angle: 3, axis: [0, 1, 0]), atTime: 1)
    for time in [0.25, 0.5] {
        let q = quaternion.floatQuaternionValue(atTime: time)
        r.vector("quaternion.at.\(time)", q.vector)
    }
    let flipped = MDLAnimatedQuaternion()
    flipped.setFloatQuaternion(simd_quatf(vector: [0, 0, 0, 1]), atTime: 0)
    flipped.setFloatQuaternion(simd_quatf(vector: [0, -0.7071068, 0, -0.7071068]), atTime: 1)
    r.vector("quaternion.flipped.at.0.5", flipped.floatQuaternionValue(atTime: 0.5).vector)

    let matrix = MDLAnimatedMatrix4x4()
    matrix.setFloat4x4(matrix_identity_float4x4, atTime: 0)
    var target = matrix_float4x4(simd_quatf(angle: 3, axis: [0, 0, 1]))
    target.columns.3 = [10, 0, 0, 1]
    matrix.setFloat4x4(target, atTime: 1)
    r.matrix("matrix.at.0.5", matrix.float4x4Value(atTime: 0.5))

    let array = MDLAnimatedScalarArray(elementCount: 3)
    array.set(floatArray: [0, 1, 2], atTime: 0)
    array.set(floatArray: [10, 11, 12], atTime: 1)
    r.value("array.elementCount", array.elementCount)
    r.values("array.at.0.5", array.floatArray(atTime: 0.5).map(Double.init))
    let short = MDLAnimatedScalarArray(elementCount: 3)
    short.set(floatArray: [1, 2], atTime: 0)
    r.values("array.short.at.0", short.floatArray(atTime: 0).map(Double.init))

    let vectorArray = MDLAnimatedVector3Array(elementCount: 2)
    vectorArray.set(float3Array: [[0, 0, 0], [1, 1, 1]], atTime: 0)
    vectorArray.set(float3Array: [[2, 2, 2], [3, 3, 3]], atTime: 1)
    r.values("vector3Array.at.0.5", vectorArray.float3Array(atTime: 0.5).flatMap { [Double($0.x), Double($0.y), Double($0.z)] })

    let quaternionArray = MDLAnimatedQuaternionArray(elementCount: 1)
    quaternionArray.set(floatQuaternionArray: [simd_quatf(angle: 0, axis: [1, 0, 0])], atTime: 0)
    quaternionArray.set(floatQuaternionArray: [simd_quatf(angle: 2, axis: [1, 0, 0])], atTime: 1)
    r.vector("quaternionArray.at.0.5", quaternionArray.floatQuaternionArray(atTime: 0.5)[0].vector)
}

// MARK: Objects and assets

try write("objects", "MDLObject, MDLObjectContainer and MDLAsset as containers") { r in
    let a = MDLObject()
    a.name = "a"
    let b = MDLObject()
    b.name = "b"
    let c = MDLObject()
    c.name = "c"
    a.addChild(b)
    b.addChild(c)
    r.text("paths", [a.path, b.path, c.path])
    r.text("objectAtPath.b/c", a.atPath("b/c").name)
    r.text("objectAtPath./a/b", (a.atPath("/a/b") as MDLObject?)?.name ?? "nil")
    r.text("objectAtPath.b", (a.atPath("b") as MDLObject?)?.name ?? "nil")
    r.text("objectAtPath./b", (a.atPath("/b") as MDLObject?)?.name ?? "nil")
    r.flag("parent.isB", c.parent === b)
    r.value("default.components", MDLObject().components.count)
    r.flag("default.hidden", MDLObject().hidden)
    r.text("default.name", MDLObject().name)
    r.text("default.path", MDLObject().path)
    r.value("a.components", a.components.count)
    r.value("a.children.count", a.children.count)

    let unnamed = MDLObject()
    let child = MDLObject()
    child.name = "child"
    unnamed.addChild(child)
    r.text("unnamed.paths", [unnamed.path, child.path])

    // A mesh's bounds, and its parent's, through their transforms.
    let mesh = MDLMesh(boxWithExtent: [2, 2, 2], segments: [1, 1, 1], inwardNormals: false, geometryType: .triangles, allocator: nil)
    let meshTransform = MDLTransform()
    meshTransform.scale = [2, 1, 1]
    mesh.transform = meshTransform
    let group = MDLObject()
    group.name = "group"
    let groupTransform = MDLTransform()
    groupTransform.translation = [10, 0, 0]
    group.transform = groupTransform
    group.addChild(mesh)
    let meshBox = mesh.boundingBox(atTime: 0)
    r.values("bounds.mesh", [meshBox.minBounds.x, meshBox.minBounds.y, meshBox.minBounds.z,
                             meshBox.maxBounds.x, meshBox.maxBounds.y, meshBox.maxBounds.z].map(Double.init))
    let groupBox = group.boundingBox(atTime: 0)
    r.values("bounds.group", [groupBox.minBounds.x, groupBox.minBounds.y, groupBox.minBounds.z,
                              groupBox.maxBounds.x, groupBox.maxBounds.y, groupBox.maxBounds.z].map(Double.init))
    let emptyBox = MDLObject().boundingBox(atTime: 0)
    r.values("bounds.empty", [emptyBox.minBounds.x, emptyBox.minBounds.y, emptyBox.minBounds.z,
                              emptyBox.maxBounds.x, emptyBox.maxBounds.y, emptyBox.maxBounds.z].map(Double.init))

    var visited: [String] = []
    let root = MDLObject()
    root.name = "root"
    let m1 = MDLMesh(); m1.name = "m1"
    let o1 = MDLObject(); o1.name = "o1"
    let m2 = MDLMesh(); m2.name = "m2"
    root.addChild(m1)
    root.addChild(o1)
    o1.addChild(m2)
    root.enumerateChildObjects(of: MDLMesh.self, root: root, using: { object, _ in visited.append(object.name) },
                               stopPointer: UnsafeMutablePointer<ObjCBool>.allocate(capacity: 1))
    r.text("enumerate.meshes", visited)
    var all: [String] = []
    root.enumerateChildObjects(of: MDLObject.self, root: root, using: { object, _ in all.append(object.name) },
                               stopPointer: UnsafeMutablePointer<ObjCBool>.allocate(capacity: 1))
    r.text("enumerate.objects", all)

    let container = MDLObjectContainer()
    container.add(m1)
    container.add(m1)
    r.value("container.duplicateAdd.count", container.count)
    container.remove(m1)
    r.value("container.remove.count", container.count)

    let asset = MDLAsset()
    r.values("asset.default", [asset.startTime, asset.endTime, asset.frameInterval, Double(asset.count)])
    r.vector("asset.default.upAxis", asset.upAxis)
    asset.add(root)
    asset.add(group)
    r.text("asset.childObjects.meshes", asset.childObjects(of: MDLMesh.self).map(\.name))
    r.text("asset.childObjects.objects", asset.childObjects(of: MDLObject.self).map(\.name))
    let assetBox = asset.boundingBox
    r.values("asset.boundingBox", [assetBox.minBounds.x, assetBox.minBounds.y, assetBox.minBounds.z,
                                   assetBox.maxBounds.x, assetBox.maxBounds.y, assetBox.maxBounds.z].map(Double.init))
    r.text("asset.objectAtPath./group", (asset.object(atPath: "/group") as MDLObject?)?.name ?? "nil")
    r.text("asset.objectAtPath./root/o1/m2", (asset.object(atPath: "/root/o1/m2") as MDLObject?)?.name ?? "nil")
    for path in ["root/o1/m2", "group", "//group", "/group/", "/root//o1", "o1", ""] {
        r.text("asset.objectAtPath.\(path)", (asset.object(atPath: path) as MDLObject?)?.name ?? "nil")
    }
}

// MARK: Cameras and lights

func record(_ camera: MDLCamera, as label: String, in r: Recorder) {
    r.values(label + ".values", [
        camera.projection.rawValue == 0 ? 0 : 1, camera.nearVisibilityDistance, camera.farVisibilityDistance,
        camera.worldToMetersConversionScale, camera.barrelDistortion, camera.fisheyeDistortion,
        camera.opticalVignetting, camera.chromaticAberration, camera.focalLength, camera.focusDistance,
        camera.fieldOfView, camera.fStop, Float(camera.apertureBladeCount), camera.maximumCircleOfConfusion,
        Float(camera.shutterOpenInterval), camera.sensorVerticalAperture, camera.sensorAspect,
    ].map(Double.init))
    r.vector(label + ".sensorEnlargement", camera.sensorEnlargement)
    r.vector(label + ".sensorShift", camera.sensorShift)
    r.vector(label + ".flash", camera.flash)
    r.vector(label + ".exposureCompression", camera.exposureCompression)
    r.vector(label + ".exposure", camera.exposure)
    r.matrix(label + ".projectionMatrix", camera.projectionMatrix)
}

try write("camera-light", "MDLCamera, MDLStereoscopicCamera and the light family") { r in
    let camera = MDLCamera()
    record(camera, as: "camera.default", in: r)
    let focal = MDLCamera()
    focal.focalLength = 35
    record(focal, as: "camera.focalLength35", in: r)
    let fov = MDLCamera()
    fov.fieldOfView = 60
    record(fov, as: "camera.fieldOfView60", in: r)
    let aperture = MDLCamera()
    aperture.sensorVerticalAperture = 12
    record(aperture, as: "camera.aperture12", in: r)
    let aspect = MDLCamera()
    aspect.sensorAspect = 2
    aspect.nearVisibilityDistance = 0.5
    aspect.farVisibilityDistance = 50
    record(aspect, as: "camera.aspect2", in: r)
    let ortho = MDLCamera()
    ortho.projection = .orthographic
    record(ortho, as: "camera.orthographic", in: r)

    let looking = MDLCamera()
    looking.look(at: [0, 0, 0], from: [0, 5, 10])
    r.matrix("camera.lookAt.transform", looking.transform?.matrix ?? matrix_identity_float4x4)
    let pointed = MDLCamera()
    pointed.look(at: [1, 2, 3])
    r.matrix("camera.lookAtTarget.transform", pointed.transform?.matrix ?? matrix_identity_float4x4)
    for pixel in [SIMD2<Int32>(0, 0), SIMD2<Int32>(320, 240), SIMD2<Int32>(640, 480)] {
        r.vector("camera.ray.\(pixel.x).\(pixel.y)", camera.ray(to: pixel, forViewPort: [640, 480]))
    }
    let framing = MDLCamera()
    framing.frameBoundingBox(MDLAxisAlignedBoundingBox(maxBounds: [1, 1, 1], minBounds: [-1, -1, -1]), setNearAndFar: true)
    record(framing, as: "camera.framed", in: r)
    r.matrix("camera.framed.transform", framing.transform?.matrix ?? matrix_identity_float4x4)

    let stereo = MDLStereoscopicCamera()
    r.values("stereo.default", [stereo.interPupillaryDistance, stereo.leftVergence, stereo.rightVergence, stereo.overlap].map(Double.init))
    r.matrix("stereo.leftViewMatrix", stereo.leftViewMatrix)
    r.matrix("stereo.rightViewMatrix", stereo.rightViewMatrix)
    r.matrix("stereo.leftProjectionMatrix", stereo.leftProjectionMatrix)
    r.matrix("stereo.rightProjectionMatrix", stereo.rightProjectionMatrix)
    stereo.leftVergence = 0.1
    stereo.rightVergence = 0.2
    stereo.overlap = 0.3
    stereo.interPupillaryDistance = 70
    r.matrix("stereo.changed.leftViewMatrix", stereo.leftViewMatrix)
    r.matrix("stereo.changed.rightViewMatrix", stereo.rightViewMatrix)
    r.matrix("stereo.changed.leftProjectionMatrix", stereo.leftProjectionMatrix)
    r.matrix("stereo.changed.rightProjectionMatrix", stereo.rightProjectionMatrix)

    let light = MDLLight()
    r.value("light.default.lightType", light.lightType.rawValue)
    r.text("light.default.colorSpace", light.colorSpace)
    r.color("light.default.irradiance", light.irradiance(atPoint: [0, 0, 0]).takeUnretainedValue())

    let physical = MDLPhysicallyPlausibleLight()
    r.values("physical.default", [Double(physical.lightType.rawValue), Double(physical.lumens), Double(physical.innerConeAngle),
                                  Double(physical.outerConeAngle), Double(physical.attenuationStartDistance),
                                  Double(physical.attenuationEndDistance)])
    r.color("physical.default.color", physical.color)
    for kelvin in [1000, 2000, 3000, 4000, 5000, 6500, 10000, 40000] as [Float] {
        let warmed = MDLPhysicallyPlausibleLight()
        warmed.setColorByTemperature(kelvin)
        r.color("physical.temperature.\(Int(kelvin))", warmed.color)
    }

    let area = MDLAreaLight()
    r.values("area.default", [Double(area.lightType.rawValue), Double(area.areaRadius), Double(area.superEllipticPower.x),
                              Double(area.superEllipticPower.y), Double(area.aspect)])
    r.color("area.default.color", area.color)
}

// MARK: Import and export

try write("io", "MDLAsset.canImportFileExtension, canExportFileExtension and export(to:)") { r in
    let extensions = ["obj", "OBJ", "ply", "stl", "usd", "usda", "usdc", "usdz", "abc", "fbx", "dae", "gltf", "glb",
                      "3mf", "scn", "dxf", "x3d", ""]
    r.values("canImport", extensions.map { MDLAsset.canImportFileExtension($0) ? 1.0 : 0.0 })
    r.values("canExport", extensions.map { MDLAsset.canExportFileExtension($0) ? 1.0 : 0.0 })
    r.text("extensions", extensions)

    let directory = FileManager.default.temporaryDirectory.appendingPathComponent("modelio-oracle-export")
    try? FileManager.default.removeItem(at: directory)
    try! FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    func exported(_ asset: MDLAsset, _ name: String, _ label: String) {
        let url = directory.appendingPathComponent(name)
        do {
            try asset.export(to: url)
            for file in (try FileManager.default.contentsOfDirectory(atPath: directory.path)).sorted() {
                let data = try Data(contentsOf: directory.appendingPathComponent(file))
                if let text = String(data: data, encoding: .utf8) {
                    r.text("export.\(label).\(file)", text.components(separatedBy: "\n"))
                } else {
                    r.values("export.\(label).\(file).bytes", data.map(Double.init))
                }
                try FileManager.default.removeItem(at: directory.appendingPathComponent(file))
            }
        } catch {
            r.text("export.\(label).error", "\(error)")
        }
    }
    let box = MDLAsset()
    box.add(MDLMesh(boxWithExtent: [1, 2, 3], segments: [1, 1, 1], inwardNormals: false, geometryType: .triangles, allocator: nil))
    for name in ["box.obj", "box.ply", "box.stl", "box.usda"] { exported(box, name, name) }
    let cube = MDLAsset(url: fixtures.appendingPathComponent("assets/cube.obj"), vertexDescriptor: nil, bufferAllocator: nil,
                        preserveTopology: false, error: nil)
    for name in ["cube.obj", "cube.ply", "cube.stl"] { exported(cube, name, name) }
    let quads = MDLAsset(url: fixtures.appendingPathComponent("assets/cube.obj"), vertexDescriptor: nil, bufferAllocator: nil,
                         preserveTopology: true, error: nil)
    exported(quads, "quads.obj", "quads.obj")
    let pyramid = MDLAsset(url: fixtures.appendingPathComponent("assets/pyramid-ascii.ply"), vertexDescriptor: nil,
                           bufferAllocator: nil, preserveTopology: false, error: nil)
    for name in ["pyramid.ply", "pyramid.obj"] { exported(pyramid, name, name) }
    let moved = MDLAsset()
    let mesh = MDLMesh(boxWithExtent: [1, 1, 1], segments: [1, 1, 1], inwardNormals: false, geometryType: .triangles, allocator: nil)
    let transform = MDLTransform()
    transform.translation = [5, 0, 0]
    mesh.transform = transform
    moved.add(mesh)
    for name in ["moved.obj", "moved.stl"] { exported(moved, name, name) }
}

// MARK: USD

func allObjects(_ asset: MDLAsset) -> [MDLObject] {
    var result: [MDLObject] = []
    func visit(_ object: MDLObject) {
        result.append(object)
        for case let child as MDLObject in object.children.objects { visit(child) }
    }
    for index in 0..<asset.count { if let object = asset.object(at: index) as MDLObject? { visit(object) } }
    return result
}

try write("usd", "USD assets' objects, transforms over time, cameras and lights; USD export and USDZ conversion") { r in
    for file in ["hierarchy.usda", "hierarchy.usdc", "hierarchy.usdz", "zup.usda"] {
        let asset = MDLAsset(url: fixtures.appendingPathComponent("assets/" + file))
        r.values("\(file).asset", [asset.startTime, asset.endTime, asset.frameInterval, Double(asset.count)])
        r.vector("\(file).asset.upAxis", asset.upAxis)
        let objects = allObjects(asset)
        r.text("\(file).objects", objects.map { "\($0.path) \(String(describing: type(of: $0)))" })
        for object in objects {
            let label = "\(file).\(object.path)"
            r.text(label + ".name", object.name)
            if let transform = object.transform {
                r.values(label + ".keyTimes", transform.keyTimes.map { $0.doubleValue })
                r.values(label + ".times", [transform.minimumTime, transform.maximumTime])
                for time: TimeInterval in [0, 1, 2] { r.matrix(label + ".local.\(time)", transform.localTransform?(atTime: time) ?? matrix_identity_float4x4) }
                r.flag(label + ".resetsTransform", transform.resetsTransform)
                r.text(label + ".transformClass", String(describing: type(of: transform)))
            }
            r.matrix(label + ".global.0", MDLTransform.globalTransform(with: object, atTime: 0))
            r.matrix(label + ".global.1", MDLTransform.globalTransform(with: object, atTime: 1))
            if let camera = object as? MDLCamera {
                r.values(label + ".camera", [
                    Double(camera.projection.rawValue), Double(camera.nearVisibilityDistance), Double(camera.farVisibilityDistance),
                    Double(camera.focalLength), Double(camera.focusDistance), Double(camera.fieldOfView), Double(camera.fStop),
                    Double(camera.sensorVerticalAperture), Double(camera.sensorAspect), Double(camera.worldToMetersConversionScale),
                ])
            }
            if let light = object as? MDLLight {
                r.values(label + ".light.type", [Double(light.lightType.rawValue)])
                r.text(label + ".light.colorSpace", light.colorSpace)
                if let physical = light as? MDLPhysicallyPlausibleLight {
                    r.values(label + ".light.physical", [Double(physical.lumens), Double(physical.innerConeAngle),
                                                         Double(physical.outerConeAngle), Double(physical.attenuationStartDistance),
                                                         Double(physical.attenuationEndDistance)])
                    r.color(label + ".light.color", physical.color)
                }
                if let area = light as? MDLAreaLight {
                    r.values(label + ".light.area", [Double(area.areaRadius), Double(area.aspect)])
                }
            }
        }
    }

    let directory = FileManager.default.temporaryDirectory.appendingPathComponent("modelio-oracle-usd")
    try? FileManager.default.removeItem(at: directory)
    try! FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    func exported(_ asset: MDLAsset, _ name: String) {
        let url = directory.appendingPathComponent(name)
        do {
            try asset.export(to: url)
            for file in (try FileManager.default.contentsOfDirectory(atPath: directory.path)).sorted() {
                let data = try Data(contentsOf: directory.appendingPathComponent(file))
                if file.hasSuffix(".usda"), let text = String(data: data, encoding: .utf8) {
                    r.text("export.\(name).\(file)", text.components(separatedBy: "\n"))
                } else {
                    r.values("export.\(name).\(file).bytes", data.map(Double.init))
                }
                try FileManager.default.removeItem(at: directory.appendingPathComponent(file))
            }
        } catch {
            r.text("export.\(name).error", "\(error)")
        }
    }
    let hierarchy = MDLAsset(url: fixtures.appendingPathComponent("assets/hierarchy.usda"))
    exported(hierarchy, "hierarchy.usda")
    exported(hierarchy, "hierarchy.usdc")
    exported(hierarchy, "hierarchy.usd")
    let cube = MDLAsset(url: fixtures.appendingPathComponent("assets/cube.obj"))
    exported(cube, "cube.usda")
    let quads = MDLAsset(url: fixtures.appendingPathComponent("assets/cube.obj"), vertexDescriptor: nil, bufferAllocator: nil,
                         preserveTopology: true, error: nil)
    exported(quads, "quads.usda")
    let shapes = MDLAsset(url: fixtures.appendingPathComponent("assets/shapes.obj"))
    exported(shapes, "shapes.usda")

    let zipped = directory.appendingPathComponent("converted.usdz")
    MDLUtility.convert(toUSDZ: fixtures.appendingPathComponent("assets/hierarchy.usda"), writeTo: zipped)
    if let data = try? Data(contentsOf: zipped) { r.values("convertToUSDZ.hierarchy.usda.bytes", data.map(Double.init)) }
}

// MARK: Textures

func texels(_ data: Data?) -> [Double] { data.map { $0.map(Double.init) } ?? [] }
func texelBytes(_ data: Data?) -> [Double] { texels(data) }

/// A texture's description, then its texels from the top-left (read first: a generated texture whose first read is
/// from the bottom left comes back unflipped) and from the bottom left.
func record(_ texture: MDLTexture, as label: String, in r: Recorder, texels: Bool = true) {
    r.values(label, [Double(texture.dimensions.x), Double(texture.dimensions.y), Double(texture.rowStride),
                     Double(texture.channelCount), Double(texture.channelEncoding.rawValue), Double(texture.mipLevelCount)])
    r.flag(label + ".isCube", texture.isCube)
    r.flag(label + ".hasAlphaValues", texture.hasAlphaValues)
    r.text(label + ".name", texture.name)
    r.text(label + ".class", String(describing: type(of: texture)))
    guard texels else { return }
    r.values(label + ".topLeft", texelBytes(texture.texelDataWithTopLeftOrigin()))
    r.values(label + ".bottomLeft", texelBytes(texture.texelDataWithBottomLeftOrigin()))
}


func record(sampler: MDLTextureSampler?, as label: String, in r: Recorder) {
    guard let sampler else { return r.text(label, "nil") }
    if let filter = sampler.hardwareFilter {
        r.values(label + ".filter", [filter.sWrapMode, filter.tWrapMode, filter.rWrapMode].map { Double($0.rawValue) }
                 + [Double(filter.minFilter.rawValue), Double(filter.magFilter.rawValue), Double(filter.mipFilter.rawValue)])
    } else {
        r.text(label + ".filter", "nil")
    }
    if let transform = sampler.transform { r.matrix(label + ".transform", transform.matrix) } else { r.text(label + ".transform", "nil") }
    if let texture = sampler.texture { record(texture, as: label + ".texture", in: r) } else { r.text(label + ".texture", "nil") }
}

try write("textures", "MDLTexture, MDLURLTexture and the procedural textures; textures from MTL and USD materials") { r in
    let encodings: [MDLTextureChannelEncoding] = [.uInt8, .uInt16, .uInt24, .uInt32, .float16, .float16SR, .float32]
    r.values("encodings", encodings.map { Double($0.rawValue) })
    record(MDLTexture(), as: "empty", in: r)

    // Texels given as data, from either origin.
    let raw = Data((0..<24).map { UInt8($0 * 10) })
    for top in [true, false] {
        let texture = MDLTexture(data: raw, topLeftOrigin: top, name: "raw", dimensions: SIMD2(3, 2), rowStride: 12,
                                 channelCount: 4, channelEncoding: .uInt8, isCube: false)
        record(texture, as: "data.\(top ? "topLeft" : "bottomLeft")", in: r)
    }
    let opaque = MDLTexture(data: Data(repeating: 255, count: 16), topLeftOrigin: true, name: "opaque", dimensions: SIMD2(2, 2),
                            rowStride: 8, channelCount: 4, channelEncoding: .uInt8, isCube: false)
    record(opaque, as: "data.opaque", in: r)
    let rgb = MDLTexture(data: Data((0..<12).map { UInt8($0 * 20) }), topLeftOrigin: true, name: "rgb", dimensions: SIMD2(2, 2),
                         rowStride: 6, channelCount: 3, channelEncoding: .uInt8, isCube: false)
    record(rgb, as: "data.rgb", in: r)

    // Mip levels, made on request. Each texel holds its own index, in red and green. Textures with a bottom-left
    // origin are left out: making their mip levels crashes Model I/O.
    for (width, height) in [(8, 8), (5, 4), (7, 3), (3, 7), (6, 5), (16, 4)] {
        var bytes: [UInt8] = []
        for index in 0..<(width * height) { bytes += [UInt8(index & 255), UInt8(index >> 8), 0, 255] }
        let texture = MDLTexture(data: Data(bytes), topLeftOrigin: true, name: "mips", dimensions: SIMD2(Int32(width), Int32(height)),
                                 rowStride: width * 4, channelCount: 4, channelEncoding: .uInt8, isCube: false)
        let label = "mips.\(width)x\(height)"
        r.value(label + ".before", texture.mipLevelCount)
        for level in 1...4 {
            r.values(label + ".\(level)", texels(texture.texelDataWithTopLeftOrigin(atMipLevel: level, create: true)))
            r.value(label + ".\(level).count", texture.mipLevelCount)
        }
        r.text(label + ".uncreated", texture.texelDataWithTopLeftOrigin(atMipLevel: 6, create: false) == nil ? "nil" : "data")
    }
    let gray = MDLTexture(data: Data((0..<16).map { UInt8($0 * 10) }), topLeftOrigin: true, name: "gray", dimensions: SIMD2(4, 4),
                          rowStride: 4, channelCount: 1, channelEncoding: .uInt8, isCube: false)
    r.values("mips.gray.1", texels(gray.texelDataWithTopLeftOrigin(atMipLevel: 1, create: true)))
    let cube = MDLTexture(data: Data((0..<24).flatMap { [UInt8($0), 0, 0, 255] }), topLeftOrigin: true, name: "cube",
                          dimensions: SIMD2(2, 12), rowStride: 8, channelCount: 4, channelEncoding: .uInt8, isCube: true)
    record(cube, as: "cube", in: r)
    r.values("cube.1", texels(cube.texelDataWithTopLeftOrigin(atMipLevel: 1, create: true)))

    // Image files.
    for file in ["rgba.png", "rgb.png", "gray.png", "height.png", "photo.jpg"] {
        let texture = MDLURLTexture(url: fixtures.appendingPathComponent("assets/" + file), name: "image")
        record(texture, as: "url.\(file)", in: r)
        r.values("url.\(file).1", texels(texture.texelDataWithTopLeftOrigin(atMipLevel: 1, create: true)))
    }
    r.text("named", MDLTexture(named: "missing-texture") == nil ? "nil" : "texture")

    // A texture written as a PNG file and read back. Model I/O takes eight-bit texels as premultiplied, so the file
    // holds colors divided by alpha.
    var translucent: [UInt8] = []
    for index in 0..<16 { translucent += [UInt8(index * 16), UInt8(255 - index * 8), UInt8(index * 5), [255, 128, 64, 0][index % 4]] }
    let written = MDLTexture(data: Data(translucent), topLeftOrigin: true, name: "written", dimensions: SIMD2(4, 4), rowStride: 16,
                             channelCount: 4, channelEncoding: .uInt8, isCube: false)
    let file = FileManager.default.temporaryDirectory.appendingPathComponent("modelio-oracle-written.png")
    r.flag("written.ok", written.write(to: file))
    record(MDLURLTexture(url: file, name: "written"), as: "written", in: r)

    // Procedural textures. Colors are sRGB; the checkerboard makes only four-channel, eight-bit texels.
    let red = CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 1), blue = CGColor(srgbRed: 0, green: 0, blue: 1, alpha: 0.5)
    let dark = CGColor(srgbRed: 0.25, green: 0.25, blue: 0.25, alpha: 1), sky = CGColor(srgbRed: 0.2, green: 0.6, blue: 0.9, alpha: 1)
    let brown = CGColor(srgbRed: 0.5, green: 0.25, blue: 0.1, alpha: 1), clear = CGColor(srgbRed: 0.2, green: 0.4, blue: 0.9, alpha: 0.5)
    withExtendedLifetime((red, blue, dark, sky, brown, clear)) {
        record(MDLCheckerboardTexture(divisions: 2, name: "checker", dimensions: SIMD2(4, 4), channelCount: 4, channelEncoding: .uInt8,
                                      color1: red, color2: blue), as: "checkerboard.4x4", in: r)
        record(MDLCheckerboardTexture(divisions: 3, name: "checker", dimensions: SIMD2(7, 5), channelCount: 4, channelEncoding: .uInt8,
                                      color1: dark, color2: sky), as: "checkerboard.7x5", in: r)
        for (from, to, width, height) in [(2000, 9000, 2, 8), (9000, 2000, 1, 4), (1000, 16000, 3, 3), (4000, 4000, 1, 1)] {
            record(MDLColorSwatchTexture(colorTemperatureGradientFrom: Float(from), toColorTemperature: Float(to), name: "swatch",
                                         textureDimensions: SIMD2(Int32(width), Int32(height))),
                   as: "temperature.\(from).\(to).\(width)x\(height)", in: r)
        }
        var temperatures: [Double] = []
        for kelvin in stride(from: 500, through: 20000, by: 250) {
            let swatch = MDLColorSwatchTexture(colorTemperatureGradientFrom: Float(kelvin), toColorTemperature: Float(kelvin), name: nil,
                                               textureDimensions: SIMD2(1, 1))
            temperatures += [Double(kelvin)] + texels(swatch.texelDataWithTopLeftOrigin())
        }
        r.values("temperatures", temperatures)
        record(MDLColorSwatchTexture(colorGradientFrom: red, to: blue, name: "swatch", textureDimensions: SIMD2(2, 5)),
               as: "gradient.red.blue.2x5", in: r)
        record(MDLColorSwatchTexture(colorGradientFrom: brown, to: clear, name: "swatch", textureDimensions: SIMD2(1, 6)),
               as: "gradient.brown.clear.1x6", in: r)
        record(MDLColorSwatchTexture(colorGradientFrom: blue, to: red, name: "swatch", textureDimensions: SIMD2(1, 4)),
               as: "gradient.blue.red.1x4", in: r)
    }

    // Noise, which Model I/O makes the same way each time.
    for smoothness: Float in [0, 0.5, 1] {
        record(MDLNoiseTexture(scalarNoiseWithSmoothness: smoothness, name: "noise", textureDimensions: SIMD2(16, 16), channelCount: 1,
                               channelEncoding: .uInt8, grayscale: true), as: "noise.scalar.\(smoothness)", in: r)
    }
    record(MDLNoiseTexture(scalarNoiseWithSmoothness: 0.5, name: "noise", textureDimensions: SIMD2(16, 16), channelCount: 4,
                           channelEncoding: .uInt8, grayscale: false), as: "noise.scalar.color", in: r)
    record(MDLNoiseTexture(vectorNoiseWithSmoothness: 0.5, name: "noise", textureDimensions: SIMD2(16, 16), channelEncoding: .uInt8),
           as: "noise.vector", in: r)
    for frequency: Float in [0.1, 0.3] {
        record(MDLNoiseTexture(cellularNoiseWithFrequency: frequency, name: "noise", textureDimensions: SIMD2(16, 16), channelEncoding: .uInt8),
               as: "noise.cellular.\(frequency)", in: r)
    }

    // Normal maps from a height field.
    let height = MDLURLTexture(url: fixtures.appendingPathComponent("assets/height.png"), name: "height")
    for smoothness: Float in [0, 0.1, 0.25, 0.5, 1] {
        for contrast: Float in [0.5, 1, 2] {
            record(MDLNormalMapTexture(byGeneratingNormalMapWith: height, name: "normals", smoothness: smoothness, contrast: contrast),
                   as: "normalMap.\(smoothness).\(contrast)", in: r)
        }
    }
    let colors = MDLURLTexture(url: fixtures.appendingPathComponent("assets/rgb.png"), name: "colors")
    record(MDLNormalMapTexture(byGeneratingNormalMapWith: colors, name: "normals", smoothness: 0, contrast: 1), as: "normalMap.rgb", in: r)

    // Sky cubes.
    for (label, turbidity, elevation, scattering, albedo) in [("clear", Float(0.5), Float(0.6), Float(0.3), Float(0.2)),
                                                              ("hazy", 1, 0.2, 0.8, 0.5)] {
        let sky = MDLSkyCubeTexture(name: "sky", channelEncoding: .uInt8, textureDimensions: SIMD2(16, 16), turbidity: turbidity,
                                    sunElevation: elevation, upperAtmosphereScattering: scattering, groundAlbedo: albedo)
        record(sky, as: "sky.\(label)", in: r)
        r.values("sky.\(label).properties", [sky.turbidity, sky.sunElevation, sky.sunAzimuth, sky.upperAtmosphereScattering,
                                             sky.groundAlbedo, sky.horizonElevation, sky.gamma, sky.exposure, sky.brightness,
                                             sky.contrast, sky.saturation, sky.highDynamicRangeCompression.x,
                                             sky.highDynamicRangeCompression.y].map(Double.init))
    }

    // Materials that name textures, before and after loadTextures.
    for file in ["textured.obj", "textured.usda", "textured.usdz"] {
        for load in [false, true] {
            let asset = MDLAsset(url: fixtures.appendingPathComponent("assets/" + file))
            if load { asset.loadTextures() }
            var materials: [MDLMaterial] = []
            for object in allObjects(asset) {
                guard let mesh = object as? MDLMesh else { continue }
                for case let submesh as MDLSubmesh in mesh.submeshes ?? [] { if let material = submesh.material { materials.append(material) } }
            }
            for material in materials {
                let label = "\(file).\(load ? "loaded" : "named").\(material.name)"
                r.text(label + ".properties", (0..<material.count).map { material[$0]!.name })
                for index in 0..<material.count {
                    let property = material[index]!
                    let name = "\(label).\(property.name)"
                    r.values(name, [Double(property.semantic.rawValue), Double(property.type.rawValue)])
                    // Paths made absolute are kept relative to the fixtures, which the tests resolve.
                    if property.type == .string {
                        r.text(name + ".string", (property.stringValue ?? "nil").replacingOccurrences(of: fixtures.path + "/", with: "<fixtures>/"))
                    }
                    if property.type == .URL { r.text(name + ".url", property.urlValue?.lastPathComponent ?? "nil") }
                    record(sampler: property.textureSamplerValue, as: name + ".sampler", in: r)
                }
            }
        }
    }
}

// MARK: Skeletons, joint animation and transform stacks

extension SIMD where Scalar == Float {
    func map(_ transform: (Float) -> Double) -> [Double] { indices.map { transform(self[$0]) } }
}

func matrices(_ array: [simd_float4x4]) -> [Double] {
    array.flatMap { m in [m.columns.0, m.columns.1, m.columns.2, m.columns.3].flatMap { [$0.x, $0.y, $0.z, $0.w].map(Double.init) } }
}

func doubleMatrix(_ m: simd_double4x4) -> [Double] {
    [m.columns.0, m.columns.1, m.columns.2, m.columns.3].flatMap { [$0.x, $0.y, $0.z, $0.w] }
}

func record(_ array: MDLMatrix4x4Array, as label: String, in r: Recorder) {
    r.values(label + ".count", [Double(array.elementCount), Double(array.precision.rawValue)])
    r.values(label, matrices(array.float4x4Array))
}

func record(_ op: MDLTransformOp, as label: String, in r: Recorder) {
    r.text(label + ".op", [String(describing: type(of: op)), op.name])
    r.flag(label + ".inverse", op.isInverseOp())
    var keyTimes: [Double] = []
    var value: [Double] = []
    switch op {
    case let op as MDLTransformTranslateOp: keyTimes = op.animatedValue.keyTimes.map(\.doubleValue); value = op.animatedValue.keyTimes.isEmpty ? [] : op.animatedValue.float3Value(atTime: 0).map(Double.init)
    case let op as MDLTransformScaleOp: keyTimes = op.animatedValue.keyTimes.map(\.doubleValue); value = op.animatedValue.float3Value(atTime: 0).map(Double.init)
    case let op as MDLTransformRotateOp: keyTimes = op.animatedValue.keyTimes.map(\.doubleValue); value = op.animatedValue.float3Value(atTime: 0).map(Double.init)
    case let op as MDLTransformRotateXOp: keyTimes = op.animatedValue.keyTimes.map(\.doubleValue); value = [Double(op.animatedValue.floatValue(atTime: 0))]
    case let op as MDLTransformRotateYOp: keyTimes = op.animatedValue.keyTimes.map(\.doubleValue); value = [Double(op.animatedValue.floatValue(atTime: 0))]
    case let op as MDLTransformRotateZOp: keyTimes = op.animatedValue.keyTimes.map(\.doubleValue); value = [Double(op.animatedValue.floatValue(atTime: 0))]
    case let op as MDLTransformOrientOp: keyTimes = op.animatedValue.keyTimes.map(\.doubleValue); value = op.animatedValue.floatQuaternionValue(atTime: 0).vector.map(Double.init)
    case let op as MDLTransformMatrixOp: keyTimes = op.animatedValue.keyTimes.map(\.doubleValue); value = matrices([op.animatedValue.float4x4Value(atTime: 0)])
    default: break
    }
    r.values(label + ".keyTimes", keyTimes)
    r.values(label + ".value", value)
    for time: TimeInterval in [0, 1, 2] { r.matrix(label + ".matrix.\(time)", op.float4x4(atTime: time)) }
}

func record(_ stack: MDLTransformStack, as label: String, in r: Recorder) {
    r.values(label + ".stack", [Double(stack.count()), stack.minimumTime, stack.maximumTime, stack.resetsTransform ? 1 : 0])
    r.values(label + ".keyTimes", stack.keyTimes.map(\.doubleValue))
    for (index, op) in stack.transformOps.enumerated() { record(op, as: "\(label).op.\(index)", in: r) }
    for time: TimeInterval in [0, 1.0 / 24, 1.0 / 16, 2.0 / 24] { r.matrix("\(label).local.\(time)", stack.float4x4(atTime: time)) }
    r.matrix(label + ".matrix", stack.matrix)
}

try write("skeletons", "MDLMatrix4x4Array, MDLSkeleton, MDLPackedJointAnimation, MDLAnimationBindComponent, MDLTransformStack; USD skeletons") { r in
    let array = MDLMatrix4x4Array(elementCount: 2)
    record(array, as: "matrixArray.new", in: r)
    var a = matrix_identity_float4x4
    a.columns.3 = [1, 2, 3, 1]
    let b = simd_float4x4(diagonal: [2, 3, 4, 1])
    array.float4x4Array = [a, b]
    record(array, as: "matrixArray.float", in: r)
    array.float4x4Array = [a]
    record(array, as: "matrixArray.short", in: r)
    var d = matrix_identity_double4x4
    d.columns.3 = [0.1, 0.2, 0.3, 1]
    array.double4x4Array = [d, matrix_identity_double4x4]
    record(array, as: "matrixArray.double", in: r)
    r.values("matrixArray.double.read", array.double4x4Array.flatMap(doubleMatrix))
    array.clear()
    record(array, as: "matrixArray.cleared", in: r)

    let skeleton = MDLSkeleton(name: "skeleton", jointPaths: ["a", "a/b", "a/b/c"])
    r.text("skeleton.new.name", [skeleton.name, skeleton.path])
    r.text("skeleton.new.jointPaths", skeleton.jointPaths)
    r.value("skeleton.new.components", skeleton.components.count)
    record(skeleton.jointBindTransforms, as: "skeleton.new.bind", in: r)
    record(skeleton.jointRestTransforms, as: "skeleton.new.rest", in: r)

    let animation = MDLPackedJointAnimation(name: "walk", jointPaths: ["a", "a/b"])
    r.text("packed.new.name", [animation.name, animation.path])
    r.text("packed.new.jointPaths", animation.jointPaths)
    for (name, value) in [("translations", animation.translations as MDLAnimatedValue), ("rotations", animation.rotations), ("scales", animation.scales)] {
        r.values("packed.new.\(name)", [Double(value.timeSampleCount), Double(value.precision.rawValue), Double(value.interpolation.rawValue)])
    }
    r.values("packed.new.translations.at.0", animation.translations.float3Array(atTime: 0).flatMap { [$0.x, $0.y, $0.z] }.map(Double.init))
    r.values("packed.new.rotations.at.0", animation.rotations.floatQuaternionArray(atTime: 0).flatMap { $0.vector.map(Double.init) })
    r.values("packed.new.elementCounts", [animation.translations.elementCount, animation.rotations.elementCount, animation.scales.elementCount].map(Double.init))

    let bind = MDLAnimationBindComponent()
    r.text("bind.new", [bind.skeleton.map { $0.name } ?? "nil", (bind.jointAnimation as? MDLObject)?.name ?? "nil", bind.jointPaths.map { $0.joined(separator: ",") } ?? "nil"])
    r.values("bind.new.geometryBindTransform", doubleMatrix(bind.geometryBindTransform))
    bind.skeleton = skeleton
    r.text("bind.skeleton.jointPaths", bind.jointPaths.map { $0.joined(separator: ",") } ?? "nil")

    // Transform stacks built by hand.
    let empty = MDLTransformStack()
    record(empty, as: "stack.empty", in: r)
    let stack = MDLTransformStack()
    let translate = stack.addTranslateOp("move", inverse: false)
    translate.animatedValue.setFloat3([1, 2, 3], atTime: 0)
    translate.animatedValue.setFloat3([3, 2, 1], atTime: 2)
    stack.addRotateXOp("tilt", inverse: false).animatedValue.setFloat(30, atTime: 1)
    stack.addRotateYOp("turn", inverse: false).animatedValue.setFloat(45, atTime: 0)
    stack.addRotateZOp("roll", inverse: true).animatedValue.setFloat(60, atTime: 0)
    stack.addRotateOp("spin", order: .XYZ, inverse: false).animatedValue.setFloat3([10, 20, 30], atTime: 0)
    stack.addScaleOp("grow", inverse: true).animatedValue.setFloat3([2, 4, 8], atTime: 0)
    stack.addOrientOp("aim", inverse: false).animatedValue.setFloatQuaternion(simd_quatf(angle: 1, axis: simd_normalize([1, 1, 0])), atTime: 0)
    var shift = matrix_identity_float4x4
    shift.columns.3 = [0, 0, 5, 1]
    stack.addMatrixOp("shift", inverse: false).animatedValue.setFloat4x4(shift, atTime: 0)
    record(stack, as: "stack.built", in: r)
    r.flag("stack.built.animatedValue.move", stack.animatedValue(withName: "move") === translate.animatedValue)
    r.text("stack.built.animatedValue.classes", ["move", "tilt", "spin", "aim", "shift"].map { String(describing: type(of: stack.animatedValue(withName: $0))) })

    let orders: [(String, MDLTransformOpRotationOrder)] = [("XYZ", .XYZ), ("XZY", .XZY), ("YXZ", .YXZ), ("YZX", .YZX), ("ZXY", .ZXY), ("ZYX", .ZYX)]
    for (name, order) in orders {
        let single = MDLTransformStack()
        single.addRotateOp("r", order: order, inverse: false).animatedValue.setFloat3([30, 50, 70], atTime: 0)
        r.value("order.\(name).raw", order.rawValue)
        r.matrix("order.\(name)", single.float4x4(atTime: 0))
    }

    let replaced = MDLTransformStack()
    replaced.addTranslateOp("t", inverse: false).animatedValue.setFloat3([1, 0, 0], atTime: 1)
    var replacement = simd_float4x4(diagonal: [2, 2, 2, 1])
    replacement.columns.3 = [4, 5, 6, 1]
    replaced.setLocalTransform(replacement)
    record(replaced, as: "stack.setLocalTransform", in: r)

    // A stack as another object's transform.
    let parent = MDLObject()
    parent.name = "parent"
    let parentStack = MDLTransformStack()
    parentStack.addTranslateOp("t", inverse: false).animatedValue.setFloat3([0, 10, 0], atTime: 0)
    parent.transform = parentStack
    let child = MDLObject()
    child.name = "child"
    child.transform = stack
    parent.addChild(child)
    r.matrix("stack.global.0", MDLTransform.globalTransform(with: child, atTime: 0))

    // USD.
    for file in ["skinned.usda", "hierarchy.usda"] {
        let asset = MDLAsset(url: fixtures.appendingPathComponent("assets/" + file))
        r.values("\(file).asset", [asset.startTime, asset.endTime, asset.frameInterval, Double(asset.count)])
        let objects = allObjects(asset)
        r.text("\(file).objects", objects.map { "\($0.path) \(String(describing: type(of: $0)))" })
        for object in objects {
            let label = "\(file).\(object.path)"
            r.text(label + ".components", object.components.map { String(describing: type(of: $0)) })
            if let stack = object.transform as? MDLTransformStack { record(stack, as: label, in: r) }
            if let skeleton = object as? MDLSkeleton {
                r.text(label + ".jointPaths", skeleton.jointPaths)
                record(skeleton.jointBindTransforms, as: label + ".bind", in: r)
                record(skeleton.jointRestTransforms, as: label + ".rest", in: r)
            }
            for case let bind as MDLAnimationBindComponent in object.components {
                r.text(label + ".bindComponent", [bind.skeleton?.path ?? "nil", (bind.jointAnimation as? MDLObject)?.path ?? "nil",
                                                  bind.jointPaths.map { $0.joined(separator: ",") } ?? "nil"])
                r.values(label + ".bindComponent.geometryBindTransform", doubleMatrix(bind.geometryBindTransform))
            }
            if let mesh = object as? MDLMesh {
                r.value(label + ".vertexCount", mesh.vertexCount)
                r.text(label + ".attributes", names(mesh.vertexDescriptor))
                for case let attribute as MDLVertexAttribute in mesh.vertexDescriptor.attributes where attribute.format != .invalid {
                    r.values("\(label).attribute.\(attribute.name)", describe(attribute))
                    if let data = mesh.vertexAttributeData(forAttributeNamed: attribute.name) {
                        r.value("\(label).attribute.\(attribute.name).stride", data.stride)
                        r.values("\(label).attribute.\(attribute.name).bytes",
                                 Data(bytes: data.dataStart, count: data.stride * mesh.vertexCount).map(Double.init))
                    }
                }
            }
        }
        r.text("\(file).animations", asset.animations.objects.map { "\($0.path) \(String(describing: type(of: $0)))" })
        for case let animation as MDLPackedJointAnimation in asset.animations.objects {
            let label = "\(file).animation.\(animation.path)"
            r.text(label + ".name", animation.name)
            r.flag(label + ".hasParent", animation.parent != nil)
            r.value(label + ".components", animation.components.count)
            r.text(label + ".jointPaths", animation.jointPaths)
            for (name, value) in [("translations", animation.translations as MDLAnimatedValue), ("rotations", animation.rotations), ("scales", animation.scales)] {
                r.values("\(label).\(name)", [Double(value.precision.rawValue), Double(value.interpolation.rawValue)] + value.keyTimes.map(\.doubleValue))
            }
            for time: TimeInterval in [0, 1.0 / 48, 1.0 / 24, 1.0 / 16, 2.0 / 24, 1] {
                r.values("\(label).translations.at.\(time)", animation.translations.float3Array(atTime: time).flatMap { [$0.x, $0.y, $0.z] }.map(Double.init))
                r.values("\(label).rotations.at.\(time)", animation.rotations.floatQuaternionArray(atTime: time).flatMap { $0.vector.map(Double.init) })
                r.values("\(label).scales.at.\(time)", animation.scales.float3Array(atTime: time).flatMap { [$0.x, $0.y, $0.z] }.map(Double.init))
            }
        }
    }

    // Export: skeletons are written as Xforms, and joint attributes aren't written.
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent("modelio-oracle-skeletons")
    try? FileManager.default.removeItem(at: directory)
    try! FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let url = directory.appendingPathComponent("skinned.usda")
    do {
        try MDLAsset(url: fixtures.appendingPathComponent("assets/skinned.usda")).export(to: url)
        r.text("export.skinned.usda", try String(contentsOf: url, encoding: .utf8).components(separatedBy: "\n"))
    } catch {
        r.text("export.skinned.usda.error", "\(error)")
    }
}

// MARK: Voxels

func voxelBox(_ extent: SIMD3<Float> = [1, 1, 1], at position: SIMD3<Float> = .zero) -> MDLAsset {
    let mesh = MDLMesh(boxWithExtent: extent, segments: [1, 1, 1], inwardNormals: false, geometryType: .triangles, allocator: nil)
    var matrix = matrix_identity_float4x4
    matrix.columns.3 = SIMD4(position, 1)
    mesh.transform = MDLTransform(matrix: matrix)
    let asset = MDLAsset()
    asset.add(mesh)
    return asset
}

func indices(_ voxels: MDLVoxelArray) -> [SIMD4<Int32>] {
    (voxels.voxelIndices() ?? Data()).withUnsafeBytes { Array($0.bindMemory(to: SIMD4<Int32>.self)) }
        .sorted { ($0.z, $0.y, $0.x, $0.w) < ($1.z, $1.y, $1.x, $1.w) }
}

func record(_ voxels: MDLVoxelArray, as label: String, in r: Recorder, listing: Bool = true) {
    r.value(label + ".count", voxels.count)
    let extent = voxels.voxelIndexExtent
    r.values(label + ".extent", [extent.minimumExtent, extent.maximumExtent].flatMap { [$0.x, $0.y, $0.z, $0.w] }.map(Double.init))
    r.values(label + ".boundingBox", [voxels.boundingBox.minBounds, voxels.boundingBox.maxBounds].flatMap { [$0.x, $0.y, $0.z] }.map(Double.init))
    let first = voxels.voxelBoundingBox(atIndex: [0, 0, 0, 0])
    r.values(label + ".grid", [Double(first.minBounds.x), Double(first.maxBounds.x - first.minBounds.x)])
    r.flag(label + ".isValidSignedShellField", voxels.isValidSignedShellField)
    var shells: [Int32: Int] = [:]
    for index in indices(voxels) { shells[index.w, default: 0] += 1 }
    r.values(label + ".shells", shells.sorted { $0.key < $1.key }.flatMap { [Double($0.key), Double($0.value)] })
    if listing { r.values(label + ".indices", indices(voxels).flatMap { [$0.x, $0.y, $0.z, $0.w] }.map(Double.init)) }
}

func record(_ mesh: MDLMesh?, as label: String, in r: Recorder, vertices: Bool) {
    guard let mesh else { return r.flag(label + ".exists", false) }
    r.flag(label + ".exists", true)
    r.value(label + ".vertexCount", mesh.vertexCount)
    r.text(label + ".attributes", mesh.vertexDescriptor.attributes.compactMap { $0 as? MDLVertexAttribute }.filter { !$0.name.isEmpty }
        .map { "\($0.name) \($0.format.rawValue) \($0.offset) \($0.bufferIndex)" })
    r.values(label + ".strides", mesh.vertexDescriptor.layouts.compactMap { ($0 as? MDLVertexBufferLayout)?.stride }.filter { $0 > 0 }.map(Double.init))
    r.values(label + ".boundingBox", [mesh.boundingBox.minBounds, mesh.boundingBox.maxBounds].flatMap { [$0.x, $0.y, $0.z] }.map(Double.init))
    let submeshes = mesh.submeshes?.compactMap { $0 as? MDLSubmesh } ?? []
    r.values(label + ".submeshes", submeshes.flatMap { [Double($0.indexCount), Double($0.indexType.rawValue), Double($0.geometryType.rawValue)] })
    r.text(label + ".submeshNames", submeshes.map(\.name))
    r.text(label + ".materials", submeshes.map { $0.material?.name ?? "-" })
    guard vertices else { return }
    for name in [MDLVertexAttributePosition, MDLVertexAttributeNormal] {
        guard let data = mesh.vertexAttributeData(forAttributeNamed: name, as: .float3) else { continue }
        r.values("\(label).\(name)", (0..<mesh.vertexCount).flatMap { i -> [Double] in
            let v = data.dataStart.advanced(by: i * data.stride).assumingMemoryBound(to: SIMD3<Float>.self).pointee
            return [Double(v.x), Double(v.y), Double(v.z)]
        })
    }
    if let submesh = submeshes.first { r.values(label + ".indices", indices(submesh)) }
}

try write("voxels", "MDLVoxelArray") { r in
    for (label, extent, position, divisions) in [("box4", SIMD3<Float>(1, 1, 1), SIMD3<Float>(0, 0, 0), Int32(4)),
                                                 ("box8", [1, 1, 1], [0, 0, 0], 8), ("box5", [1, 1, 1], [0, 0, 0], 5),
                                                 ("box3", [1, 1, 1], [0, 0, 0], 3), ("tall", [1, 4, 2], [0, 0, 0], 4),
                                                 ("wide", [4, 1, 2], [0, 0, 0], 4), ("moved", [1, 1, 1], [0.5, 0, 0], 4),
                                                 ("far", [1, 1, 1], [10, 0, 0], 5), ("offset", [1, 2, 4], [1, 2, 3], 6)] {
        record(MDLVoxelArray(asset: voxelBox(extent, at: position), divisions: divisions, patchRadius: 0), as: label, in: r)
    }
    record(MDLVoxelArray(asset: voxelBox(), divisions: 4, patchRadius: 0.1), as: "box4.patch", in: r, listing: false)
    record(MDLVoxelArray(asset: voxelBox(), divisions: 4, interiorShells: 1, exteriorShells: 1, patchRadius: 0), as: "shells4", in: r)
    record(MDLVoxelArray(asset: voxelBox(), divisions: 8, interiorShells: 2, exteriorShells: 3, patchRadius: 0), as: "shells8", in: r)
    for (inner, outer) in [(Float(0.1), Float(0.1)), (0.25, 0.25), (0.3, 0.3), (0.4, 0.2)] {
        record(MDLVoxelArray(asset: voxelBox(), divisions: 8, interiorNBWidth: inner, exteriorNBWidth: outer, patchRadius: 0),
               as: "width.\(inner).\(outer)", in: r, listing: false)
    }

    // Positions and indices.
    let box = MDLVoxelArray(asset: voxelBox(), divisions: 4, patchRadius: 0)
    for index: SIMD4<Int32> in [[0, 0, 0, 0], [1, 2, 3, 0], [1, 1, 1, -1], [-1, 20, 3, 2]] {
        let label = "box4.index.\(index.x).\(index.y).\(index.z).\(index.w)"
        r.vector(label + ".spatialLocation", box.spatialLocation(ofIndex: index))
        let bounds = box.voxelBoundingBox(atIndex: index)
        r.values(label + ".voxelBoundingBox", [bounds.minBounds, bounds.maxBounds].flatMap { [$0.x, $0.y, $0.z] }.map(Double.init))
        r.values(label + ".exists", [(false, false, false, false), (false, false, false, true), (true, false, false, false),
                                      (false, true, true, false), (true, true, true, true)].map {
            box.voxelExists(atIndex: index, allowAnyX: $0.0, allowAnyY: $0.1, allowAnyZ: $0.2, allowAnyShell: $0.3) ? 1.0 : 0.0 as Double
        })
    }
    for location: SIMD3<Float> in [[0, 0, 0], [-0.5, -0.5, -0.5], [0.49, 0.49, 0.49], [2, 2, 2], [-0.9, -0.85, -0.75], [-5, 5, 0]] {
        let index = box.index(ofSpatialLocation: location)
        r.values("box4.location.\(location.x).\(location.y).\(location.z)", [index.x, index.y, index.z, index.w].map(Double.init))
    }
    let within = (box.voxels(within: MDLVoxelIndexExtent(minimumExtent: [0, 0, 0, 0], maximumExtent: [2, 2, 5, 0])) ?? Data())
        .withUnsafeBytes { Array($0.bindMemory(to: SIMD4<Int32>.self)) }.sorted { ($0.z, $0.y, $0.x) < ($1.z, $1.y, $1.x) }
    r.values("box4.within", within.flatMap { [$0.x, $0.y, $0.z, $0.w] }.map(Double.init))

    // Arrays from index data.
    let shells = MDLVoxelArray(asset: voxelBox(), divisions: 4, interiorShells: 1, exteriorShells: 1, patchRadius: 0)
    for (minimum, side) in [(SIMD3<Float>(-3, -3, -3), Float(0.5)), ([2, 2, 2], 0.25), ([-1, 5, 0], 1)] {
        let label = "data.\(minimum.x).\(minimum.y).\(minimum.z).\(side)"
        let data = MDLVoxelArray(data: shells.voxelIndices()!, boundingBox: MDLAxisAlignedBoundingBox(maxBounds: minimum + 10, minBounds: minimum),
                                 voxelExtent: side)
        record(data, as: label, in: r, listing: false)
        r.vector(label + ".spatialLocation.0", data.spatialLocation(ofIndex: [0, 0, 0, 0]))
        for location in [minimum, SIMD3<Float>(0, 0, 0), [0.6, 0.6, 0.6], [-0.5, -1, -1.25]] {
            let index = data.index(ofSpatialLocation: location)
            r.values("\(label).location.\(location.x).\(location.y).\(location.z)", [index.x, index.y, index.z, index.w].map(Double.init))
        }
    }

    // Set operations: by position, leaving shell 0.
    func fresh() -> MDLVoxelArray { MDLVoxelArray(asset: voxelBox(), divisions: 4, patchRadius: 0) }
    func shelled() -> MDLVoxelArray { MDLVoxelArray(asset: voxelBox(), divisions: 4, interiorShells: 1, exteriorShells: 1, patchRadius: 0) }
    let nudged = MDLVoxelArray(asset: voxelBox(at: [0.25, 0, 0]), divisions: 4, patchRadius: 0)
    let fine = MDLVoxelArray(asset: voxelBox(), divisions: 8, patchRadius: 0)
    for (label, make, other, operation) in [("union.nudged", fresh, nudged, 0), ("intersect.nudged", fresh, nudged, 1),
                                            ("difference.nudged", fresh, nudged, 2), ("union.shells", shelled, fresh(), 0),
                                            ("intersect.shells", shelled, fresh(), 1), ("difference.shells", shelled, fresh(), 2),
                                            ("difference.plain", fresh, shelled(), 2), ("intersect.fine", fresh, fine, 1)] {
        let voxels = make()
        switch operation {
        case 0: voxels.union(with: other)
        case 1: voxels.intersect(with: other)
        default: voxels.difference(with: other)
        }
        record(voxels, as: label, in: r)
    }
    let added = fresh()
    added.setVoxelAtIndex([10, 10, 10, 2])
    added.setVoxelAtIndex([1, 1, 1, 0])
    record(added, as: "setVoxel", in: r)
    // Setting a voxel where one is keeps the shell it has.
    let first: [SIMD4<Int32>] = [[0, 0, 0, 2]]
    let unit = MDLAxisAlignedBoundingBox(maxBounds: [1, 1, 1], minBounds: [0, 0, 0])
    let kept = MDLVoxelArray(data: first.withUnsafeBytes { Data($0) }, boundingBox: unit, voxelExtent: 1)
    for index: SIMD4<Int32> in [[0, 0, 0, 0], [0, 0, 0, -1], [4, 0, 0, 3], [4, 0, 0, 1]] { kept.setVoxelAtIndex(index) }
    record(kept, as: "setVoxel.kept", in: r)
    // Arrays with no voxels: never given any, from index data or an asset of no meshes, and emptied.
    record(MDLVoxelArray(data: Data(), boundingBox: MDLAxisAlignedBoundingBox(maxBounds: [5, 6, 7], minBounds: [2, 3, 4]), voxelExtent: 0.5),
           as: "empty.data", in: r)
    record(MDLVoxelArray(asset: MDLAsset(), divisions: 4, patchRadius: 0), as: "empty.asset", in: r)
    let emptied = fresh()
    emptied.difference(with: fresh())
    record(emptied, as: "empty.emptied", in: r)
    let forMesh = fresh()
    let moved = MDLMesh(boxWithExtent: [1, 1, 1], segments: [1, 1, 1], inwardNormals: false, geometryType: .triangles, allocator: nil)
    var matrix = matrix_identity_float4x4
    matrix.columns.3 = [0.5, 0, 0, 1]
    moved.transform = MDLTransform(matrix: matrix)
    forMesh.setVoxelsFor(moved, divisions: 4, patchRadius: 0)
    record(forMesh, as: "setVoxelsForMesh", in: r)

    // Signed shell fields.
    let field = MDLVoxelArray(asset: voxelBox(), divisions: 8, interiorShells: 2, exteriorShells: 3, patchRadius: 0)
    field.convertToSignedShellField()
    record(field, as: "converted", in: r, listing: false)
    r.values("converted.thickness", [field.shellFieldInteriorThickness, field.shellFieldExteriorThickness].map(Double.init))

    // Meshes.
    record(fresh().mesh(using: nil), as: "box4.mesh", in: r, vertices: true)
    record(MDLVoxelArray(asset: voxelBox(at: [0.5, 0, 0]), divisions: 4, patchRadius: 0).mesh(using: nil), as: "moved.mesh", in: r, vertices: false)
    record(fresh().coarseMesh(), as: "box4.coarseMesh", in: r, vertices: false)
    let surface = fresh()
    surface.convertToSignedShellField()
    record(surface.mesh(using: nil), as: "box4.converted.mesh", in: r, vertices: false)
    record(shelled().mesh(using: nil), as: "shells4.mesh", in: r, vertices: false)
    record(MDLVoxelArray(data: Data(), boundingBox: MDLAxisAlignedBoundingBox(maxBounds: [1, 1, 1], minBounds: [0, 0, 0]), voxelExtent: 1).mesh(using: nil),
           as: "empty.mesh", in: r, vertices: false)
}

// MARK: Light probes and photometric lights

func cubeTexture(_ side: Int, _ texel: (Int, Int, Int) -> [UInt8]) -> MDLTexture {
    var data = [UInt8]()
    for face in 0..<6 { for y in 0..<side { for x in 0..<side { data += texel(face, x, y) } } }
    return MDLTexture(data: Data(data), topLeftOrigin: true, name: "cube", dimensions: [Int32(side), Int32(side * 6)],
                      rowStride: side * 4, channelCount: 4, channelEncoding: .uInt8, isCube: true)
}

func coefficients(_ data: Data?) -> [Double] {
    (data ?? Data()).withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }.map(Double.init)
}

final class ProbeSource: NSObject, MDLLightProbeIrradianceDataSource {
    var boundingBox = MDLAxisAlignedBoundingBox(maxBounds: [1, 1, 1], minBounds: [-1, -1, -1])
    var sphericalHarmonicsLevel: Int = 2
    func sphericalHarmonicsCoefficients(atPosition position: SIMD3<Float>) -> Data {
        [Float](repeating: position.x, count: 27).withUnsafeBytes { Data($0) }
    }
}

try write("probes", "MDLLightProbe, MDLLightProbeIrradianceDataSource placement and MDLPhotometricLight") { r in
    // Spherical harmonics of irradiance cube maps: the face order and directions, and the coefficients' layout.
    let constant = cubeTexture(8) { _, _, _ in [255, 128, 64, 255] }
    for level in 0...3 {
        let probe = MDLLightProbe(reflectiveTexture: nil, irradianceTexture: constant)
        probe.generateSphericalHarmonics(fromIrradiance: level)
        r.value("constant.\(level).level", probe.sphericalHarmonicsLevel)
        r.values("constant.\(level).coefficients", coefficients(probe.sphericalHarmonicsCoefficients))
    }
    for face in 0..<6 {
        let probe = MDLLightProbe(reflectiveTexture: nil, irradianceTexture: cubeTexture(8) { f, _, _ in f == face ? [255, 255, 255, 255] : [0, 0, 0, 255] })
        probe.generateSphericalHarmonics(fromIrradiance: 3)
        r.values("face.\(face).coefficients", coefficients(probe.sphericalHarmonicsCoefficients))
    }
    let gradient = MDLLightProbe(reflectiveTexture: nil, irradianceTexture: cubeTexture(8) { face, x, y in
        face == 2 ? [UInt8(x * 32), UInt8(y * 32), 0, 255] : face == 4 ? [UInt8(y * 32), 0, UInt8(x * 32), 255] : [0, 0, 0, 255]
    })
    gradient.generateSphericalHarmonics(fromIrradiance: 3)
    r.values("gradient.coefficients", coefficients(gradient.sphericalHarmonicsCoefficients))
    let bare = MDLLightProbe(reflectiveTexture: nil, irradianceTexture: nil)
    r.values("bare", [Double(bare.lightType.rawValue), Double(bare.sphericalHarmonicsLevel), Double(bare.sphericalHarmonicsCoefficients?.count ?? -1)])
    bare.generateSphericalHarmonics(fromIrradiance: 2)
    r.value("bare.generated.level", bare.sphericalHarmonicsLevel)
    r.values("bare.generated.coefficients", coefficients(bare.sphericalHarmonicsCoefficients))

    // A probe made from a reflective cube map.
    let reflective = cubeTexture(8) { _, _, _ in [255, 128, 64, 255] }
    if let made = MDLLightProbe(textureSize: 8, forLocation: MDLTransform(), lightsToConsider: [], objectsToConsider: [],
                                reflectiveCubemap: reflective, irradianceCubemap: cubeTexture(4) { _, _, _ in [9, 9, 9, 9] }) {
        r.value("made.lightType", made.lightType.rawValue)
        r.value("made.level", made.sphericalHarmonicsLevel)
        r.values("made.coefficients", coefficients(made.sphericalHarmonicsCoefficients))
        if let irradiance = made.irradianceTexture {
            record(irradiance, as: "made.irradiance", in: r, texels: false)
        }
    }

    // Placement.
    for density: Float in [0.25, 0.5, 1, 2, 3] {
        for heuristic in [MDLProbePlacement.uniformGrid, .irradianceDistribution] {
            let probes = MDLAsset.placeLightProbes(withDensity: density, heuristic: heuristic, using: ProbeSource())
            let label = "place.\(density).\(heuristic.rawValue)"
            r.value(label + ".count", probes.count)
            r.values(label + ".levels", probes.map { Double($0.sphericalHarmonicsLevel) })
            if heuristic == .uniformGrid {
                r.values(label + ".positions", probes.flatMap { probe -> [Double] in
                    let t = probe.transform?.matrix.columns.3 ?? .zero
                    return [Double(t.x), Double(t.y), Double(t.z)]
                })
            }
        }
    }

    // Photometric lights.
    for file in ["spot", "narrow", "doubled", "uniform", "dark"] {
        guard let light = MDLPhotometricLight(iesProfile: fixtures.appendingPathComponent("assets/\(file).ies")) else {
            r.flag("\(file).exists", false)
            continue
        }
        r.flag("\(file).exists", true)
        r.value("\(file).lightType", light.lightType.rawValue)
        r.color("\(file).color", light.color)
        r.values("\(file).properties", [light.lumens, light.innerConeAngle, light.outerConeAngle,
                                        light.attenuationStartDistance, light.attenuationEndDistance].map(Double.init))
        for point: SIMD3<Float> in [[0, 0, -3], [0, -3, 0], [0, 0, 3], [1, 0, -3], [0, 1, -3], [1, 1, -2]] {
            r.color("\(file).irradiance.\(point.x).\(point.y).\(point.z)", light.irradiance(atPoint: point).takeUnretainedValue())
        }
        light.generateCubemap(fromLight: 8)
        if let cube = light.lightCubeMap { record(cube, as: "\(file).cube", in: r) }
        light.generateSphericalHarmonics(fromLight: 2)
        r.values("\(file).harmonics", [Double(light.sphericalHarmonicsLevel)] + coefficients(light.sphericalHarmonicsCoefficients))
        record(light.generateTexture(16), as: "\(file).texture", in: r)
    }
    // A file that isn't a profile never returns: Model I/O spins reading it.
}

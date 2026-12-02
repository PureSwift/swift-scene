import Foundation
import SceneCore
import SceneModel
import Testing

/// Vertex formats, descriptors, buffers, submeshes and meshes against Model I/O's recorded behavior.
@Suite struct VertexDataTests {

    static let formats: [String: VertexFormat] = [
        "invalid": .invalid,
        "uChar": .uChar, "uChar2": .uChar2, "uChar3": .uChar3, "uChar4": .uChar4,
        "char": .char, "char2": .char2, "char3": .char3, "char4": .char4,
        "uCharNormalized": .uCharNormalized, "uChar2Normalized": .uChar2Normalized,
        "uChar3Normalized": .uChar3Normalized, "uChar4Normalized": .uChar4Normalized,
        "charNormalized": .charNormalized, "char2Normalized": .char2Normalized,
        "char3Normalized": .char3Normalized, "char4Normalized": .char4Normalized,
        "uShort": .uShort, "uShort2": .uShort2, "uShort3": .uShort3, "uShort4": .uShort4,
        "short": .short, "short2": .short2, "short3": .short3, "short4": .short4,
        "uShortNormalized": .uShortNormalized, "uShort2Normalized": .uShort2Normalized,
        "uShort3Normalized": .uShort3Normalized, "uShort4Normalized": .uShort4Normalized,
        "shortNormalized": .shortNormalized, "short2Normalized": .short2Normalized,
        "short3Normalized": .short3Normalized, "short4Normalized": .short4Normalized,
        "uInt": .uInt, "uInt2": .uInt2, "uInt3": .uInt3, "uInt4": .uInt4,
        "int": .int, "int2": .int2, "int3": .int3, "int4": .int4,
        "half": .half, "half2": .half2, "half3": .half3, "half4": .half4,
        "float": .float, "float2": .float2, "float3": .float3, "float4": .float4,
        "int1010102Normalized": .int1010102Normalized, "uInt1010102Normalized": .uInt1010102Normalized,
    ]

    // MARK: Formats

    @Test func formatRawValuesAndPackedSizesMatchModelIO() throws {
        let reference = try DataModelReference.named("vertex-formats")
        let recorded = reference.records.filter { $0.label.hasPrefix("format.") }
        #expect(recorded.count == Self.formats.count)
        for record in recorded {
            let name = String(record.label.dropFirst("format.".count))
            let format = try #require(Self.formats[name], "\(name)")
            let values = try #require(record.values)
            // Raw value, then the offset and stride Model I/O packs a float after it to.
            #expect(format.rawValue == UInt(values[0]), "\(name)")
            #expect(format.packedByteCount == Int(values[1]), "\(name)")
            var descriptor = VertexDescriptor()
            descriptor.attributes[0] = VertexAttribute(name: "a", format: format, offset: 0, bufferIndex: 0)
            descriptor.attributes[1] = VertexAttribute(name: "b", format: .float, offset: 0, bufferIndex: 0)
            descriptor.setPackedOffsets()
            descriptor.setPackedStrides()
            #expect(descriptor.attributes[1].offset == Int(values[1]), "\(name)")
            #expect(descriptor.layouts[0].stride == Int(values[2]), "\(name)")
        }
    }

    @Test func formatsDescribeTheirComponents() {
        #expect(VertexFormat.float3.byteCount == 12 && VertexFormat.float3.componentCount == 3)
        #expect(VertexFormat.half2.byteCount == 4 && VertexFormat.uChar4Normalized.byteCount == 4)
        #expect(VertexFormat.int1010102Normalized.byteCount == 4 && VertexFormat.int1010102Normalized.isPacked)
        #expect(VertexFormat.int1010102Normalized.elementType == .int)
        #expect(!VertexFormat.invalid.isValid && VertexFormat.invalid.elementType == nil)
        #expect(VertexFormat.shortNormalized.isNormalized && !VertexFormat.short.isNormalized)
        // Five components aren't named, but Model I/O makes them for five joint influences.
        #expect(VertexFormat(rawValue: 0xC0005).byteCount == 20)
        #expect(!VertexFormat(rawValue: 0xC0000).isValid && !VertexFormat(rawValue: 0xC0011).isValid)
    }

    static let roundTripCases: [(VertexFormat, SIMD4<Float>)] = [
        (VertexFormat.float4, SIMD4<Float>(1.5, -2, 3.25, 4)),
        (VertexFormat.half4, SIMD4<Float>(1.5, -2, 3.25, 4)),
        (VertexFormat.uChar4Normalized, SIMD4<Float>(0, 1, Float(128) / 255, 1)),
        (VertexFormat.char4Normalized, SIMD4<Float>(-1, 1, Float(64) / 127, 0)),
        (VertexFormat.uShort4Normalized, SIMD4<Float>(0, 1, Float(1000) / 65535, 1)),
        (VertexFormat.short4Normalized, SIMD4<Float>(-1, 1, Float(-1000) / 32767, 0)),
        (VertexFormat.int4, SIMD4<Float>(-7, 8, 9, -10)),
        (VertexFormat.uInt1010102Normalized, SIMD4<Float>(0, 1, Float(512) / 1023, Float(2) / 3)),
        (VertexFormat.int1010102Normalized, SIMD4<Float>(-1, 1, Float(100) / 511, 1)),
    ]

    @Test(arguments: roundTripCases)
    func valuesRoundTripThroughEveryElementType(format: VertexFormat, value: SIMD4<Float>) {
        var bytes = [UInt8](repeating: 0, count: 16)
        bytes.withUnsafeMutableBytes { format.write(value, to: $0.baseAddress!) }
        let read = bytes.withUnsafeBytes { format.read(from: $0.baseAddress!) }
        #expect(close([read.x, read.y, read.z, read.w], [value.x, value.y, value.z, value.w], tolerance: 1e-6))
    }

    @Test func missingComponentsComeFromTheFill() {
        let bytes: [Float] = [1, 2]
        let read = bytes.withUnsafeBytes { VertexFormat.float2.read(from: $0.baseAddress!, fill: SIMD4(9, 9, 7, 8)) }
        #expect(read == SIMD4(1, 2, 7, 8))
    }

    // MARK: Descriptors

    @Test func descriptorsMatchModelIO() throws {
        let reference = try DataModelReference.named("vertex-descriptor")
        let fresh = VertexDescriptor()
        #expect(fresh.attributes.count == Int(try reference.value("default.attributeCount")))
        #expect(fresh.layouts.count == Int(try reference.value("default.layoutCount")))
        #expect(Self.describe(fresh.attributes[0]) == (try reference.values("default.attribute0")))
        #expect(Self.describe(VertexAttribute()) == (try reference.values("attribute.default")))
        #expect(Self.describe(VertexAttribute(name: "position", format: .float3, offset: 4, bufferIndex: 1))
            == (try reference.values("attribute.named")))

        var added = VertexDescriptor()
        added.addOrReplaceAttribute(VertexAttribute(name: "position", format: .float3, offset: 0, bufferIndex: 0))
        #expect(added.attributes.count == Int(try reference.value("addOrReplace.first.count")))
        #expect(added.attributes.map(\.name) == (try reference.text("addOrReplace.first.names")))
        added.addOrReplaceAttribute(VertexAttribute(name: "normal", format: .float3, offset: 12, bufferIndex: 0))
        added.addOrReplaceAttribute(VertexAttribute(name: "position", format: .half4, offset: 0, bufferIndex: 0))
        #expect(added.attributes.map(\.name) == (try reference.text("addOrReplace.replace.names")))
        #expect(Self.describe(try #require(added.attribute(named: "position")))
            == (try reference.values("addOrReplace.replace.position")))
        var timed = VertexAttribute(name: "position", format: .float2, offset: 0, bufferIndex: 0)
        timed.time = 1
        added.addOrReplaceAttribute(timed)
        #expect(added.attributes.map(\.name) == (try reference.text("addOrReplace.timed.names")))
        #expect(Self.describe(try #require(added.attribute(named: "position")))
            == (try reference.values("addOrReplace.timed.position")))

        added.removeAttribute(named: "normal")
        #expect(added.attributes.count == Int(try reference.value("remove.count")))
        #expect(added.attributes.map(\.name) == (try reference.text("remove.names")))
        #expect(added.attribute(named: "normal") == nil)

        var packed = VertexDescriptor()
        packed.attributes[0] = VertexAttribute(name: "position", format: .float3, offset: 99, bufferIndex: 0)
        packed.attributes[1] = VertexAttribute(name: "color", format: .uChar4Normalized, offset: 99, bufferIndex: 1)
        packed.attributes[2] = VertexAttribute(name: "normal", format: .half3, offset: 99, bufferIndex: 0)
        packed.attributes[3] = VertexAttribute(name: "textureCoordinate", format: .float2, offset: 99, bufferIndex: 1)
        packed.attributes[4] = VertexAttribute(name: "unused", format: .invalid, offset: 99, bufferIndex: 0)
        packed.setPackedOffsets()
        #expect((0..<5).map { Double(packed.attributes[$0].offset) } == (try reference.values("packed.offsets")))
        packed.setPackedStrides()
        #expect((0..<3).map { Double(packed.layouts[$0].stride) } == (try reference.values("packed.strides")))

        var manual = VertexDescriptor()
        manual.attributes[0] = VertexAttribute(name: "position", format: .float3, offset: 16, bufferIndex: 0)
        manual.attributes[1] = VertexAttribute(name: "normal", format: .float3, offset: 0, bufferIndex: 0)
        manual.setPackedStrides()
        #expect(manual.layouts[0].stride == Int(try reference.value("manual.stride")))

        packed.reset()
        #expect(packed.attributes.count == Int(try reference.value("reset.attributeCount")))
        #expect(packed.attributes.map(\.name) == (try reference.text("reset.names")))
    }

    static func describe(_ attribute: VertexAttribute) -> [Double] {
        [Double(attribute.format.rawValue), Double(attribute.offset), Double(attribute.bufferIndex), attribute.time]
            + [attribute.initializationValue.x, attribute.initializationValue.y, attribute.initializationValue.z,
               attribute.initializationValue.w].map(Double.init)
    }

    // MARK: Buffers

    @Test func dataBuffersFillAndAllocate() {
        let allocator = ModelDataAllocator()
        let buffer = allocator.makeBuffer(length: 4, type: .vertex)
        buffer.fill([1, 2, 3, 4, 5, 6], offset: 1)
        #expect(buffer.bytes == [0, 1, 2, 3])
        #expect(buffer.allocator === allocator && buffer.type == .vertex)
        let zone = allocator.makeZone(sizes: [8, 16], types: [.vertex, .index])
        #expect(zone.capacity == 24)
        #expect(allocator.makeBuffer(zone: zone, length: 8, type: .index)?.zone === zone)
    }

    // MARK: Submeshes

    static func cubeQuads() throws -> (ModelSubmesh, OracleReference.Mesh.Submesh) {
        let recorded = try #require(OracleReference.named("asset-cube-obj-topology").objects.compactMap(\.mesh).first)
        let submesh = try #require(recorded.submeshes.first)
        let material = ModelMaterial(name: try #require(submesh.material?.name), scatteringFunction: ScatteringFunction())
        let made = ModelSubmesh(name: submesh.name, indices: submesh.indices, indexType: .uInt32,
                                geometryType: try #require(GeometryType(rawValue: submesh.geometryType)),
                                material: material)
        return (made, submesh)
    }

    @Test func submeshConversionAndTopologyMatchModelIO() throws {
        let reference = try DataModelReference.named("mesh")
        let (quads, recorded) = try Self.cubeQuads()
        #expect(quads.geometryType.rawValue == Int(try reference.value("quads.geometryType")))
        #expect(quads.indices.map(Double.init) == (try reference.values("quads.indices")))
        // The loader's own topology for the quads, and the one made from the submesh, agree with Model I/O's.
        let topology = try #require(recorded.topology)
        #expect([Double(topology.faceCount), 0, 0, 0] == (try reference.values("quads.topology.counts")))
        let madeQuads = ModelSubmeshTopology(submesh: quads)
        #expect(madeQuads.faceCorners.map(Double.init) == (try reference.values("quads.madeTopology.faceTopology")))
        quads.topology = madeQuads

        let triangles = ModelSubmesh(converting: quads, indexType: .uInt16, geometryType: .triangles)
        #expect(triangles.indices.map(Double.init) == (try reference.values("quadsToTriangles.indices")))
        #expect([Double(triangles.indexType.rawValue), Double(triangles.geometryType.rawValue)]
            == (try reference.values("quadsToTriangles.types")))
        #expect(triangles.name == (try reference.string("quadsToTriangles.name")))
        #expect(triangles.material?.name == (try reference.string("quadsToTriangles.material")))
        #expect(triangles.topology?.faceCorners.map(Double.init)
            == (try reference.values("quadsToTriangles.topology.faceTopology")))
        // Model I/O has no conversion from quads to lines: the submesh has no indices.
        let lines = ModelSubmesh(converting: quads, indexType: .uInt32, geometryType: .lines)
        #expect(lines.indices.map(Double.init) == (try reference.values("quadsToLines.indices")))

        let flat = try #require(OracleReference.named("asset-cube-obj").objects.compactMap(\.mesh).first?.submeshes.first)
        #expect(flat.topology == nil)
        let flatSubmesh = ModelSubmesh(indices: flat.indices, indexType: .uInt32, geometryType: .triangles)
        let made = ModelSubmeshTopology(submesh: flatSubmesh)
        #expect([Double(made.faceCount), 0, 0, 0] == (try reference.values("triangles.madeTopology.counts")))
        #expect(made.faceCorners.map(Double.init) == (try reference.values("triangles.madeTopology.faceTopology")))

        // Model I/O sizes a converted index buffer by the bit depth as bytes.
        let as8 = flatSubmesh.indexBuffer(as: .uInt8)
        let expected8 = try reference.values("indexBufferAs8")
        #expect(Double(as8.length) == expected8[0])
        #expect(as8.bytes.prefix(6).map(Double.init) == Array(expected8.dropFirst()))
        #expect(Double(flatSubmesh.indexBuffer(as: .uInt32).length) == (try reference.value("indexBufferAs32.length")))
        #expect(flatSubmesh.indexBuffer(as: .uInt32) === flatSubmesh.indexBuffer)
        #expect(Double(flatSubmesh.indexBuffer(as: .uInt16).length) == (try reference.value("indexBufferAs16.length")))
        let narrow = ModelSubmesh(indices: [0, 1, 2, 0, 2, 3], indexType: .uInt16, geometryType: .triangles)
        #expect([IndexBitDepth.uInt8, .uInt32].map { Double(narrow.indexBuffer(as: $0).length) }
            == (try reference.values("indexBufferAs.fromUInt16.lengths")))
    }

    // MARK: Meshes

    @Test func meshBoundsCoverReferencedVerticesAsInModelIO() throws {
        let reference = try DataModelReference.named("mesh")
        let positions: [Float] = [0, 0, 0, 1, 0, 0, 0, 2, 0, 9, 9, 9]
        let allocator = ModelDataAllocator()
        let buffer = positions.withUnsafeBytes { allocator.makeBuffer(bytes: $0, type: .vertex) }
        var descriptor = VertexDescriptor()
        descriptor.attributes[0] = VertexAttribute(name: VertexAttributeName.position, format: .float3, offset: 0, bufferIndex: 0)
        descriptor.layouts[0] = VertexBufferLayout(stride: 12)
        let submesh = ModelSubmesh(indices: [0, 1, 2], indexType: .uInt16, geometryType: .triangles, allocator: allocator)
        let mesh = ModelMesh(vertexBuffer: buffer, vertexCount: 4, descriptor: descriptor, submeshes: [submesh])
        #expect(Self.floats(mesh.boundingBox.min) == (try reference.floats("made.boundingBox.min")))
        #expect(Self.floats(mesh.boundingBox.max) == (try reference.floats("made.boundingBox.max")))
        #expect(submesh.name == (try reference.string("made.submeshName")))
        #expect(mesh.vertexDescriptor.attributes.count == Int(try reference.value("made.descriptorAttributeCount")))
        #expect(mesh.allocator === allocator)

        let bare = ModelMesh(vertexBuffer: buffer, vertexCount: 4, descriptor: descriptor, submeshes: [])
        #expect(Self.floats(bare.boundingBox.min) == (try reference.floats("noSubmeshes.boundingBox.min")))
        #expect(Self.floats(bare.boundingBox.max) == (try reference.floats("noSubmeshes.boundingBox.max")))
        let empty = ModelMesh()
        #expect(Self.floats(empty.boundingBox.max) == (try reference.floats("empty.boundingBox.max")))
        #expect(empty.vertexCount == 0 && empty.vertexBuffers.isEmpty)
        #expect(empty.vertexDescriptor.attributes.count == Int(try reference.value("empty.descriptorAttributeCount")))
    }

    /// Rebuilds a recorded mesh from its values: the buffers must hash as Model I/O's did, and the bounds agree. The
    /// attribute operations are left out: some leave a vertex count the buffers don't hold, or empty buffers.
    @Test(arguments: OracleReferenceTests.expectedCases.filter { $0 != "operation-attributes" }.sorted())
    func recordedMeshesRebuildToTheSameBytes(_ name: String) throws {
        for recorded in try OracleReference.named(name).objects.compactMap(\.mesh) {
            let mesh = try Self.rebuild(recorded)
            for (index, buffer) in mesh.vertexBuffers.enumerated() {
                #expect(Self.fnv1a64(buffer.bytes) == recorded.vertexBuffers[index].fnv1a64, "\(name) buffer \(index)")
            }
            #expect(Self.floats(mesh.boundingBox.min) == recorded.boundingBoxMin, "\(name)")
            #expect(Self.floats(mesh.boundingBox.max) == recorded.boundingBoxMax, "\(name)")
        }
    }

    static func rebuild(_ recorded: OracleReference.Mesh) throws -> ModelMesh {
        var descriptor = VertexDescriptor()
        for (index, attribute) in recorded.attributes.enumerated() {
            descriptor.attributes[index] = VertexAttribute(name: attribute.name, format: VertexFormat(rawValue: attribute.format),
                                                           offset: attribute.offset, bufferIndex: attribute.bufferIndex)
        }
        for (index, layout) in recorded.layouts.enumerated() { descriptor.layouts[index] = VertexBufferLayout(stride: layout.stride) }
        let buffers: [any ModelMeshBuffer] = recorded.vertexBuffers.enumerated().map { index, buffer in
            let data = ModelDataBuffer(type: .vertex, length: buffer.length)
            data.withUnsafeMutableBytes { bytes in
                for attribute in recorded.attributes where attribute.bufferIndex == index {
                    let format = VertexFormat(rawValue: attribute.format)
                    for vertex in 0..<recorded.vertexCount {
                        var value = SIMD4<Float>(0, 0, 0, 1)
                        for component in 0..<attribute.componentCount {
                            value[component] = attribute.values[vertex * attribute.componentCount + component]
                        }
                        format.write(value, to: bytes.baseAddress! + vertex * recorded.layouts[index].stride + attribute.offset)
                    }
                }
            }
            return data
        }
        let submeshes = try recorded.submeshes.map { submesh in
            ModelSubmesh(name: submesh.name, indices: submesh.indices,
                         indexType: try #require(IndexBitDepth(rawValue: submesh.indexType)),
                         geometryType: try #require(GeometryType(rawValue: submesh.geometryType)))
        }
        return ModelMesh(vertexBuffers: buffers, vertexCount: recorded.vertexCount, descriptor: descriptor,
                         submeshes: submeshes)
    }

    @Test func attributeDataConvertsAsModelIODoes() throws {
        let reference = try DataModelReference.named("mesh")
        let recorded = try #require(OracleReference.named("generator-box").objects.compactMap(\.mesh).first)
        let box = try Self.rebuild(recorded)
        for name in [VertexAttributeName.position, VertexAttributeName.textureCoordinate] {
            let stored = try #require(box.vertexAttributeData(named: name))
            #expect([Double(stored.format.rawValue), Double(stored.stride), Double(stored.bufferSize)]
                == (try reference.values("attributeData.\(name)")))
            for (formatName, format) in [("float4", VertexFormat.float4), ("half2", .half2), ("float", .float)] {
                let expected = try reference.values("attributeData.\(name).as.\(formatName)")
                let converted = try #require(box.vertexAttributeData(named: name, as: format))
                #expect([Double(converted.format.rawValue), Double(converted.stride), Double(converted.bufferSize)]
                    == Array(expected.prefix(3)), "\(name) as \(formatName)")
                // The first three strides of bytes, exactly.
                let bytes = converted.buffer.bytes.prefix(expected.count - 3).map(Double.init)
                #expect(bytes == Array(expected.dropFirst(3)), "\(name) as \(formatName)")
            }
        }
        #expect(box.vertexAttributeData(named: "missing") == nil)
        #expect(close(try #require(box.attributeValues(named: VertexAttributeName.position)).prefix(2).flatMap { [$0.x, $0.y, $0.z] },
                      Array(try #require(recorded.attribute("position")).values.prefix(6))))
    }

    static func floats(_ v: SIMD3<Float>) -> [Float] { [v.x, v.y, v.z] }

    static func fnv1a64(_ bytes: [UInt8]) -> String {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in bytes { hash = (hash ^ UInt64(byte)) &* 0x100_0000_01b3 }
        let digits = String(hash, radix: 16)
        return String(repeating: "0", count: 16 - digits.count) + digits
    }
}

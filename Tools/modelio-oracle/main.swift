// Records Apple's Model I/O as reference data for SceneModel's tests. macOS only; never part of a build or test.
// It produces data only: no Apple code or binaries are copied, and the tests compare against its JSON.
//
//   xcrun swift Tools/modelio-oracle/main.swift Tests/SceneModelTests/Fixtures
//
// Reads assets from <fixtures>/assets and writes one JSON file per case to <fixtures>/oracle. The schema is
// described in Tests/SceneModelTests/Fixtures/README.md; bump `schemaVersion` when it changes.
import CoreGraphics
import Foundation
import ModelIO
import simd

let schemaVersion = 2

struct Oracle: Encodable {
    struct Source: Encodable {
        var tool = "modelio-oracle"
        var schemaVersion: Int
        var operatingSystem: String
    }
    var source: Source
    var name: String
    /// The Model I/O call the case records, as Swift source.
    var operation: String
    var objects: [Object]
}

struct Object: Encodable {
    /// Which variant of the case this is, in files that record several.
    var label: String?
    var path: String
    var className: String
    var name: String
    /// Column-major local transform, when the object has a transform component.
    var transform: [Float]?
    var mesh: Mesh?
}

struct Mesh: Encodable {
    struct Attribute: Encodable {
        var name: String
        var format: UInt
        var offset: Int
        var bufferIndex: Int
        /// Components per vertex, from the format.
        var componentCount: Int
        /// The attribute's values as floats, vertex by vertex, for as many vertices as the buffer holds.
        var values: [Float]
    }
    struct Layout: Encodable { var stride: Int }
    struct Buffer: Encodable {
        var length: Int
        /// FNV-1a 64-bit hash of the buffer's bytes, as 16 hex digits.
        var fnv1a64: String
    }
    struct Submesh: Encodable {
        var name: String
        var geometryType: Int
        var indexType: UInt
        var indexCount: Int
        var indices: [UInt32]
        var material: Material?
        var topology: Topology?
    }
    struct Topology: Encodable {
        var faceCount: Int
        /// Corners per face.
        var faceTopology: [UInt8]
        var vertexCreaseCount: Int
        var edgeCreaseCount: Int
        var holeCount: Int
    }
    var vertexCount: Int
    var attributes: [Attribute]
    var layouts: [Layout]
    var vertexBuffers: [Buffer]
    var submeshes: [Submesh]
    var boundingBoxMin: [Float]
    var boundingBoxMax: [Float]
}

struct Material: Encodable {
    struct Property: Encodable {
        var name: String
        var semantic: UInt
        var type: UInt
        var float: Float?
        var float2: [Float]?
        var float3: [Float]?
        var float4: [Float]?
        var string: String?
        var url: String?
        /// A color's components in sRGB, red, green, blue and alpha.
        var color: [Float]?
    }
    var name: String
    var properties: [Property]
}

func fnv1a64(_ bytes: UnsafeRawBufferPointer) -> String {
    var hash: UInt64 = 0xcbf29ce484222325
    for byte in bytes { hash = (hash ^ UInt64(byte)) &* 0x100000001b3 }
    return String(format: "%016llx", hash)
}

/// The bytes one value of `format` takes.
func format(_ format: MDLVertexFormat) -> Int {
    if format.rawValue & 0x1000 != 0 { return 4 }
    let size: Int
    switch format.rawValue >> 16 {
    case 0x1, 0x2, 0x3, 0x4: size = 1
    case 0x5, 0x6, 0x7, 0x8, 0xB: size = 2
    default: size = 4
    }
    return size * Int(format.rawValue & 0xFFF)
}

func componentCount(_ format: MDLVertexFormat) -> Int {
    // Packed formats hold four components in one word.
    if format.rawValue & 0x1000 != 0 { return 4 }
    return Int(format.rawValue & 0xFFF)
}

/// One component of a vertex attribute, as a float. Normalized integers map to [0, 1] or [-1, 1].
func scalar(_ base: UnsafeMutableRawPointer, component: Int, format: MDLVertexFormat) -> Float {
    switch format.rawValue >> 16 {
    case 0x1: return Float(base.load(fromByteOffset: component, as: UInt8.self))
    case 0x2: return Float(base.load(fromByteOffset: component, as: Int8.self))
    case 0x3: return Float(base.load(fromByteOffset: component, as: UInt8.self)) / 255
    case 0x4: return max(Float(base.load(fromByteOffset: component, as: Int8.self)) / 127, -1)
    case 0x5: return Float(base.loadUnaligned(fromByteOffset: component * 2, as: UInt16.self))
    case 0x6: return Float(base.loadUnaligned(fromByteOffset: component * 2, as: Int16.self))
    case 0x7: return Float(base.loadUnaligned(fromByteOffset: component * 2, as: UInt16.self)) / 65535
    case 0x8: return max(Float(base.loadUnaligned(fromByteOffset: component * 2, as: Int16.self)) / 32767, -1)
    case 0x9: return Float(base.loadUnaligned(fromByteOffset: component * 4, as: UInt32.self))
    case 0xA: return Float(base.loadUnaligned(fromByteOffset: component * 4, as: Int32.self))
    case 0xB: return Float(base.loadUnaligned(fromByteOffset: component * 2, as: Float16.self))
    case 0xC: return base.loadUnaligned(fromByteOffset: component * 4, as: Float.self)
    default: fatalError("Unhandled vertex format \(String(format.rawValue, radix: 16))")
    }
}

func record(_ mesh: MDLMesh) -> Mesh {
    let descriptor = mesh.vertexDescriptor
    var attributes: [Mesh.Attribute] = []
    let layoutList = descriptor.layouts.compactMap { $0 as? MDLVertexBufferLayout }
    for case let attribute as MDLVertexAttribute in descriptor.attributes where attribute.format != .invalid {
        let count = componentCount(attribute.format)
        // Read the buffer directly: vertexAttributeData(forAttributeNamed:as:) doesn't convert formats reliably.
        let buffer = mesh.vertexBuffers[attribute.bufferIndex].map().bytes
        let stride = layoutList[attribute.bufferIndex].stride
        var values: [Float] = []
        // Setting vertexCount doesn't resize the buffers: read only the vertices the buffer holds.
        let length = mesh.vertexBuffers[attribute.bufferIndex].length
        let held = stride > 0 && length >= attribute.offset + format(attribute.format) ? (length - attribute.offset - format(attribute.format)) / stride + 1 : 0
        for vertex in 0..<min(mesh.vertexCount, held) {
            let base = buffer.advanced(by: vertex * stride + attribute.offset)
            for component in 0..<count {
                values.append(scalar(base, component: component, format: attribute.format))
            }
        }
        attributes.append(.init(name: attribute.name, format: attribute.format.rawValue, offset: attribute.offset,
                                bufferIndex: attribute.bufferIndex, componentCount: count, values: values))
    }
    var layouts: [Mesh.Layout] = []
    for case let layout as MDLVertexBufferLayout in descriptor.layouts {
        layouts.append(.init(stride: layout.stride))
    }
    // Trailing zero-stride layouts are unused slots.
    while layouts.last?.stride == 0 { layouts.removeLast() }
    let buffers = mesh.vertexBuffers.map { buffer -> Mesh.Buffer in
        let map = buffer.map()
        return .init(length: buffer.length, fnv1a64: fnv1a64(UnsafeRawBufferPointer(start: map.bytes, count: buffer.length)))
    }
    var submeshes: [Mesh.Submesh] = []
    for case let submesh as MDLSubmesh in mesh.submeshes ?? [] {
        let map = submesh.indexBuffer.map()
        var indices: [UInt32] = []
        for index in 0..<submesh.indexCount {
            switch submesh.indexType {
            case .uInt8: indices.append(UInt32(map.bytes.load(fromByteOffset: index, as: UInt8.self)))
            case .uInt16: indices.append(UInt32(map.bytes.load(fromByteOffset: index * 2, as: UInt16.self)))
            default: indices.append(map.bytes.load(fromByteOffset: index * 4, as: UInt32.self))
            }
        }
        let topology = submesh.topology.map { topology in
            Mesh.Topology(faceCount: topology.faceCount,
                          faceTopology: topology.faceTopology.map { buffer in
                              let map = buffer.map()
                              return (0..<topology.faceCount).map { map.bytes.load(fromByteOffset: $0, as: UInt8.self) }
                          } ?? [],
                          vertexCreaseCount: topology.vertexCreaseCount, edgeCreaseCount: topology.edgeCreaseCount,
                          holeCount: topology.holeCount)
        }
        submeshes.append(.init(name: submesh.name, geometryType: submesh.geometryType.rawValue,
                               indexType: submesh.indexType.rawValue, indexCount: submesh.indexCount,
                               indices: indices, material: submesh.material.map(record), topology: topology))
    }
    let box = mesh.boundingBox
    return Mesh(vertexCount: mesh.vertexCount, attributes: attributes, layouts: layouts, vertexBuffers: buffers,
                submeshes: submeshes, boundingBoxMin: [box.minBounds.x, box.minBounds.y, box.minBounds.z],
                boundingBoxMax: [box.maxBounds.x, box.maxBounds.y, box.maxBounds.z])
}

func record(_ material: MDLMaterial) -> Material {
    var properties: [Material.Property] = []
    for index in 0..<material.count {
        guard let property = material[index] else { continue }
        var entry = Material.Property(name: property.name, semantic: property.semantic.rawValue, type: property.type.rawValue)
        switch property.type {
        case .float: entry.float = property.floatValue
        case .float2: entry.float2 = [property.float2Value.x, property.float2Value.y]
        case .float3:
            let value = property.float3Value
            entry.float3 = [value.x, value.y, value.z]
        case .color:
            // float3Value is zero for a color; its value is the CGColor.
            if let color = property.color {
                let srgb = color.converted(to: CGColorSpace(name: CGColorSpace.sRGB)!, intent: .defaultIntent, options: nil) ?? color
                entry.color = (srgb.components ?? []).map(Float.init)
            }
        case .float4:
            let value = property.float4Value
            entry.float4 = [value.x, value.y, value.z, value.w]
        case .string: entry.string = property.stringValue
        case .URL: entry.url = property.urlValue?.lastPathComponent
        default: break
        }
        properties.append(entry)
    }
    return Material(name: material.name, properties: properties)
}

func record(_ object: MDLObject) -> Object {
    var transform: [Float]?
    if let component = object.transform {
        let matrix = component.matrix
        transform = [matrix.columns.0, matrix.columns.1, matrix.columns.2, matrix.columns.3].flatMap { [$0.x, $0.y, $0.z, $0.w] }
    }
    return Object(label: nil, path: object.path, className: String(describing: type(of: object)), name: object.name,
                  transform: transform, mesh: (object as? MDLMesh).map(record))
}

func write(_ name: String, operation: String, objects: [MDLObject], to directory: URL) throws {
    let oracle = Oracle(source: .init(schemaVersion: schemaVersion,
                                      operatingSystem: ProcessInfo.processInfo.operatingSystemVersionString),
                        name: name, operation: operation, objects: objects.map(record))
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys, .prettyPrinted, .withoutEscapingSlashes]
    try encoder.encode(oracle).write(to: directory.appendingPathComponent(name + ".json"))
    print("wrote \(name)")
}

/// Writes a case of several labelled meshes, each made by its closure.
func write(_ name: String, operation: String, variants: [(String, () -> MDLMesh)], to directory: URL) throws {
    let objects = variants.map { label, make in
        var object = record(make() as MDLObject)
        object.label = label
        return object
    }
    let oracle = Oracle(source: .init(schemaVersion: schemaVersion,
                                      operatingSystem: ProcessInfo.processInfo.operatingSystemVersionString),
                        name: name, operation: operation, objects: objects)
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys, .prettyPrinted, .withoutEscapingSlashes]
    try encoder.encode(oracle).write(to: directory.appendingPathComponent(name + ".json"))
    print("wrote \(name) (\(objects.count) variants)")
}

// MARK: Cases

let fixtures = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "Tests/SceneModelTests/Fixtures")
let output = fixtures.appendingPathComponent("oracle")
try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)

let generators: [(String, String, () -> MDLMesh)] = [
    ("box", "MDLMesh(boxWithExtent: [1, 2, 3], segments: [1, 1, 1], inwardNormals: false, geometryType: .triangles, allocator: nil)",
     { MDLMesh(boxWithExtent: [1, 2, 3], segments: [1, 1, 1], inwardNormals: false, geometryType: .triangles, allocator: nil) }),
    ("box-segments", "MDLMesh(boxWithExtent: [1, 1, 1], segments: [2, 3, 1], inwardNormals: false, geometryType: .triangles, allocator: nil)",
     { MDLMesh(boxWithExtent: [1, 1, 1], segments: [2, 3, 1], inwardNormals: false, geometryType: .triangles, allocator: nil) }),
    ("box-inward", "MDLMesh(boxWithExtent: [1, 1, 1], segments: [1, 1, 1], inwardNormals: true, geometryType: .triangles, allocator: nil)",
     { MDLMesh(boxWithExtent: [1, 1, 1], segments: [1, 1, 1], inwardNormals: true, geometryType: .triangles, allocator: nil) }),
    ("sphere", "MDLMesh(sphereWithExtent: [1, 1, 1], segments: [8, 6], inwardNormals: false, geometryType: .triangles, allocator: nil)",
     { MDLMesh(sphereWithExtent: [1, 1, 1], segments: [8, 6], inwardNormals: false, geometryType: .triangles, allocator: nil) }),
    ("hemisphere", "MDLMesh(hemisphereWithExtent: [1, 1, 1], segments: [8, 4], inwardNormals: false, cap: true, geometryType: .triangles, allocator: nil)",
     { MDLMesh(hemisphereWithExtent: [1, 1, 1], segments: [8, 4], inwardNormals: false, cap: true, geometryType: .triangles, allocator: nil) }),
    ("cylinder", "MDLMesh(cylinderWithExtent: [1, 2, 1], segments: [8, 2], inwardNormals: false, topCap: true, bottomCap: true, geometryType: .triangles, allocator: nil)",
     { MDLMesh(cylinderWithExtent: [1, 2, 1], segments: [8, 2], inwardNormals: false, topCap: true, bottomCap: true, geometryType: .triangles, allocator: nil) }),
    ("capsule", "MDLMesh(capsuleWithExtent: [1, 2, 1], cylinderSegments: [8, 2], hemisphereSegments: 3, inwardNormals: false, geometryType: .triangles, allocator: nil)",
     { MDLMesh(capsuleWithExtent: [1, 2, 1], cylinderSegments: [8, 2], hemisphereSegments: 3, inwardNormals: false, geometryType: .triangles, allocator: nil) }),
    ("cone", "MDLMesh(coneWithExtent: [1, 2, 1], segments: [8, 2], inwardNormals: false, cap: true, geometryType: .triangles, allocator: nil)",
     { MDLMesh(coneWithExtent: [1, 2, 1], segments: [8, 2], inwardNormals: false, cap: true, geometryType: .triangles, allocator: nil) }),
    ("plane", "MDLMesh(planeWithExtent: [2, 0, 1], segments: [2, 3], geometryType: .triangles, allocator: nil)",
     { MDLMesh(planeWithExtent: [2, 0, 1], segments: [2, 3], geometryType: .triangles, allocator: nil) }),
    ("icosahedron", "MDLMesh(icosahedronWithExtent: [1, 1, 1], inwardNormals: false, geometryType: .triangles, allocator: nil)",
     { MDLMesh(icosahedronWithExtent: [1, 1, 1], inwardNormals: false, geometryType: .triangles, allocator: nil) }),
]
for (name, operation, make) in generators {
    try write("generator-" + name, operation: operation, objects: [make()], to: output)
}

func objects(in asset: MDLAsset) -> [MDLObject] {
    var result: [MDLObject] = []
    func visit(_ object: MDLObject) {
        result.append(object)
        for case let child as MDLObject in object.children.objects { visit(child) }
    }
    for index in 0..<asset.count { if let object = asset.object(at: index) as MDLObject? { visit(object) } }
    return result
}

let cube = fixtures.appendingPathComponent("assets/cube.obj")
let asset = MDLAsset(url: cube, vertexDescriptor: nil, bufferAllocator: nil, preserveTopology: false, error: nil)
try write("asset-cube-obj", operation: "MDLAsset(url: cube.obj, vertexDescriptor: nil, bufferAllocator: nil, preserveTopology: false, error: nil)",
          objects: objects(in: asset), to: output)
let topology = MDLAsset(url: cube, vertexDescriptor: nil, bufferAllocator: nil, preserveTopology: true, error: nil)
try write("asset-cube-obj-topology", operation: "MDLAsset(url: cube.obj, vertexDescriptor: nil, bufferAllocator: nil, preserveTopology: true, error: nil)",
          objects: objects(in: topology), to: output)

// MARK: Phase 2: generator variants and the class-method generators

try write("generators-box", operation: "MDLMesh(boxWithExtent:segments:inwardNormals:geometryType:allocator:), by label", variants: [
    ("lines", { MDLMesh(boxWithExtent: [1, 2, 3], segments: [1, 1, 1], inwardNormals: false, geometryType: .lines, allocator: nil) }),
    ("quads", { MDLMesh(boxWithExtent: [1, 2, 3], segments: [2, 1, 1], inwardNormals: false, geometryType: .quads, allocator: nil) }),
    ("quads-inward", { MDLMesh(boxWithExtent: [1, 1, 1], segments: [1, 1, 1], inwardNormals: true, geometryType: .quads, allocator: nil) }),
    ("segments-3-1-2", { MDLMesh(boxWithExtent: [2, 1, 3], segments: [3, 1, 2], inwardNormals: false, geometryType: .triangles, allocator: nil) }),
], to: output)

try write("generators-sphere", operation: "MDLMesh(sphereWithExtent:...) and MDLMesh(hemisphereWithExtent:...), by label", variants: [
    ("sphere-5-3-elliptical", { MDLMesh(sphereWithExtent: [1, 2, 3], segments: [5, 3], inwardNormals: false, geometryType: .triangles, allocator: nil) }),
    ("sphere-inward", { MDLMesh(sphereWithExtent: [1, 1, 1], segments: [6, 4], inwardNormals: true, geometryType: .triangles, allocator: nil) }),
    ("sphere-lines", { MDLMesh(sphereWithExtent: [1, 1, 1], segments: [4, 3], inwardNormals: false, geometryType: .lines, allocator: nil) }),
    ("hemisphere-6-3-cap", { MDLMesh(hemisphereWithExtent: [1, 1, 1], segments: [6, 3], inwardNormals: false, cap: true, geometryType: .triangles, allocator: nil) }),
    ("hemisphere-6-3-open", { MDLMesh(hemisphereWithExtent: [1, 1, 1], segments: [6, 3], inwardNormals: false, cap: false, geometryType: .triangles, allocator: nil) }),
    ("hemisphere-8-4-open", { MDLMesh(hemisphereWithExtent: [1, 1, 1], segments: [8, 4], inwardNormals: false, cap: false, geometryType: .triangles, allocator: nil) }),
    ("hemisphere-5-4-elliptical", { MDLMesh(hemisphereWithExtent: [2, 1, 1], segments: [5, 4], inwardNormals: false, cap: true, geometryType: .triangles, allocator: nil) }),
    ("hemisphere-inward", { MDLMesh(hemisphereWithExtent: [1, 1, 1], segments: [6, 4], inwardNormals: true, cap: true, geometryType: .triangles, allocator: nil) }),
], to: output)

try write("generators-cylinder", operation: "MDLMesh(cylinderWithExtent:segments:inwardNormals:topCap:bottomCap:geometryType:allocator:), by label", variants: [
    ("open", { MDLMesh(cylinderWithExtent: [1, 2, 1], segments: [6, 1], inwardNormals: false, topCap: false, bottomCap: false, geometryType: .triangles, allocator: nil) }),
    ("top", { MDLMesh(cylinderWithExtent: [1, 2, 1], segments: [6, 1], inwardNormals: false, topCap: true, bottomCap: false, geometryType: .triangles, allocator: nil) }),
    ("bottom", { MDLMesh(cylinderWithExtent: [1, 2, 1], segments: [6, 1], inwardNormals: false, topCap: false, bottomCap: true, geometryType: .triangles, allocator: nil) }),
    ("elliptical-6-3", { MDLMesh(cylinderWithExtent: [1, 3, 2], segments: [6, 3], inwardNormals: false, topCap: true, bottomCap: true, geometryType: .triangles, allocator: nil) }),
    ("inward", { MDLMesh(cylinderWithExtent: [1, 2, 1], segments: [5, 2], inwardNormals: true, topCap: true, bottomCap: true, geometryType: .triangles, allocator: nil) }),
    ("lines", { MDLMesh(cylinderWithExtent: [1, 2, 1], segments: [4, 1], inwardNormals: false, topCap: true, bottomCap: true, geometryType: .lines, allocator: nil) }),
], to: output)

try write("generators-capsule", operation: "MDLMesh(capsuleWithExtent:cylinderSegments:hemisphereSegments:inwardNormals:geometryType:allocator:), by label", variants: [
    ("tall-8-2-3", { MDLMesh(capsuleWithExtent: [1, 4, 1], cylinderSegments: [8, 2], hemisphereSegments: 3, inwardNormals: false, geometryType: .triangles, allocator: nil) }),
    ("elliptical-6-3-2", { MDLMesh(capsuleWithExtent: [2, 5, 1], cylinderSegments: [6, 3], hemisphereSegments: 2, inwardNormals: false, geometryType: .triangles, allocator: nil) }),
    ("short-8-1-1", { MDLMesh(capsuleWithExtent: [1, 2, 1], cylinderSegments: [8, 1], hemisphereSegments: 1, inwardNormals: false, geometryType: .triangles, allocator: nil) }),
    ("squat", { MDLMesh(capsuleWithExtent: [1, 1, 1], cylinderSegments: [4, 1], hemisphereSegments: 2, inwardNormals: false, geometryType: .triangles, allocator: nil) }),
    ("squat-4-3-3", { MDLMesh(capsuleWithExtent: [1, 1, 1], cylinderSegments: [4, 3], hemisphereSegments: 3, inwardNormals: false, geometryType: .triangles, allocator: nil) }),
    ("squat-ellipsoid-elliptical", { MDLMesh(capsuleWithExtent: [2, 0.5, 1], cylinderSegments: [5, 2], hemisphereSegments: 2, inwardNormals: false, geometryType: .triangles, allocator: nil) }),
    ("squat-elliptical-6-2-4", { MDLMesh(capsuleWithExtent: [2, 1.5, 1], cylinderSegments: [6, 2], hemisphereSegments: 4, inwardNormals: false, geometryType: .triangles, allocator: nil) }),
    ("inward", { MDLMesh(capsuleWithExtent: [1, 3, 1], cylinderSegments: [5, 2], hemisphereSegments: 2, inwardNormals: true, geometryType: .triangles, allocator: nil) }),
], to: output)

try write("generators-cone", operation: "MDLMesh(coneWithExtent:segments:inwardNormals:cap:geometryType:allocator:), by label", variants: [
    ("8-3", { MDLMesh(coneWithExtent: [1, 2, 1], segments: [8, 3], inwardNormals: false, cap: true, geometryType: .triangles, allocator: nil) }),
    ("wide-6-1", { MDLMesh(coneWithExtent: [2, 1, 2], segments: [6, 1], inwardNormals: false, cap: true, geometryType: .triangles, allocator: nil) }),
    ("elliptical-4-2", { MDLMesh(coneWithExtent: [1, 3, 2], segments: [4, 2], inwardNormals: false, cap: true, geometryType: .triangles, allocator: nil) }),
    ("tall-4-1", { MDLMesh(coneWithExtent: [1, 4, 1], segments: [4, 1], inwardNormals: false, cap: true, geometryType: .triangles, allocator: nil) }),
    ("open", { MDLMesh(coneWithExtent: [1, 2, 1], segments: [6, 2], inwardNormals: false, cap: false, geometryType: .triangles, allocator: nil) }),
    ("inward", { MDLMesh(coneWithExtent: [1, 2, 1], segments: [6, 2], inwardNormals: true, cap: true, geometryType: .triangles, allocator: nil) }),
], to: output)

try write("generators-plane", operation: "MDLMesh(planeWithExtent:segments:geometryType:allocator:), by label", variants: [
    ("yz", { MDLMesh(planeWithExtent: [0, 1, 2], segments: [3, 2], geometryType: .triangles, allocator: nil) }),
    ("xy", { MDLMesh(planeWithExtent: [3, 2, 0], segments: [1, 2], geometryType: .triangles, allocator: nil) }),
    ("cube", { MDLMesh(planeWithExtent: [2, 2, 2], segments: [1, 1], geometryType: .triangles, allocator: nil) }),
    ("quads", { MDLMesh(planeWithExtent: [2, 0, 1], segments: [2, 2], geometryType: .quads, allocator: nil) }),
    ("lines", { MDLMesh(planeWithExtent: [2, 0, 1], segments: [2, 1], geometryType: .lines, allocator: nil) }),
], to: output)

try write("generators-icosahedron", operation: "MDLMesh(icosahedronWithExtent:inwardNormals:geometryType:allocator:), by label", variants: [
    ("elliptical", { MDLMesh(icosahedronWithExtent: [1, 2, 3], inwardNormals: false, geometryType: .triangles, allocator: nil) }),
    ("inward", { MDLMesh(icosahedronWithExtent: [1, 1, 1], inwardNormals: true, geometryType: .triangles, allocator: nil) }),
    ("lines", { MDLMesh(icosahedronWithExtent: [1, 1, 1], inwardNormals: false, geometryType: .lines, allocator: nil) }),
], to: output)

try write("generators-class-methods", operation: "The MDLMesh new... class methods, by label", variants: [
    ("newBox", { MDLMesh.newBox(withDimensions: [1, 2, 3], segments: [1, 2, 1], geometryType: .triangles, inwardNormals: false, allocator: nil) }),
    ("newEllipsoid", { MDLMesh.newEllipsoid(withRadii: [1, 2, 1], radialSegments: 6, verticalSegments: 4, geometryType: .triangles, inwardNormals: false, hemisphere: false, allocator: nil) }),
    ("newEllipsoid-hemisphere", { MDLMesh.newEllipsoid(withRadii: [1, 1, 1], radialSegments: 6, verticalSegments: 4, geometryType: .triangles, inwardNormals: false, hemisphere: true, allocator: nil) }),
    ("newCylinder", { MDLMesh.newCylinder(withHeight: 2, radii: [1, 0.5], radialSegments: 6, verticalSegments: 2, geometryType: .triangles, inwardNormals: false, allocator: nil) }),
    ("newCapsule", { MDLMesh.newCapsule(withHeight: 4, radii: [1, 1], radialSegments: 6, verticalSegments: 2, hemisphereSegments: 2, geometryType: .triangles, inwardNormals: false, allocator: nil) }),
    ("newEllipticalCone", { MDLMesh.newEllipticalCone(withHeight: 2, radii: [1, 0.5], radialSegments: 6, verticalSegments: 2, geometryType: .triangles, inwardNormals: false, allocator: nil) }),
    ("newPlane", { MDLMesh.newPlane(withDimensions: [2, 1], segments: [2, 1], geometryType: .triangles, allocator: nil) }),
    ("newIcosahedron", { MDLMesh.newIcosahedron(withRadius: 2, inwardNormals: false, geometryType: .triangles, allocator: nil) }),
    ("newIcosahedron-default", { MDLMesh.newIcosahedron(withRadius: 1, inwardNormals: false, allocator: nil) }),
], to: output)

// MARK: Phase 2: mesh operations

func box() -> MDLMesh { MDLMesh(boxWithExtent: [1, 2, 3], segments: [1, 1, 1], inwardNormals: false, geometryType: .triangles, allocator: nil) }
func sphere() -> MDLMesh { MDLMesh(sphereWithExtent: [1, 1, 1], segments: [6, 4], inwardNormals: false, geometryType: .triangles, allocator: nil) }
func objCube(topology: Bool) -> MDLMesh {
    MDLAsset(url: cube, vertexDescriptor: nil, bufferAllocator: nil, preserveTopology: topology, error: nil).object(at: 0) as! MDLMesh
}

try write("operation-normals", operation: "addNormals(withAttributeNamed:creaseThreshold:), by label", variants: [
    ("sphere-0", { () -> MDLMesh in let m = sphere(); m.addNormals(withAttributeNamed: MDLVertexAttributeNormal, creaseThreshold: 0); return m }),
    ("sphere-1", { () -> MDLMesh in let m = sphere(); m.addNormals(withAttributeNamed: MDLVertexAttributeNormal, creaseThreshold: 1); return m }),
    ("box-new-0.5", { () -> MDLMesh in let m = box(); m.addNormals(withAttributeNamed: "smooth", creaseThreshold: 0.5); return m }),
    ("box-0", { () -> MDLMesh in let m = box(); m.addNormals(withAttributeNamed: MDLVertexAttributeNormal, creaseThreshold: 0); return m }),
    ("obj-0", { () -> MDLMesh in let m = objCube(topology: false); m.addNormals(withAttributeNamed: MDLVertexAttributeNormal, creaseThreshold: 0); return m }),
    ("obj-0.9", { () -> MDLMesh in let m = objCube(topology: false); m.addNormals(withAttributeNamed: MDLVertexAttributeNormal, creaseThreshold: 0.9); return m }),
    ("obj-topology-0", { () -> MDLMesh in let m = objCube(topology: true); m.addNormals(withAttributeNamed: MDLVertexAttributeNormal, creaseThreshold: 0); return m }),
    ("icosahedron-1", { () -> MDLMesh in let m = MDLMesh(icosahedronWithExtent: [1, 1, 1], inwardNormals: false, geometryType: .triangles, allocator: nil); m.addNormals(withAttributeNamed: MDLVertexAttributeNormal, creaseThreshold: 1); return m }),
], to: output)

try write("operation-tangents", operation: "addTangentBasis and addOrthTanBasis, by label", variants: [
    ("box-tangent-bitangent", { () -> MDLMesh in let m = box(); m.addTangentBasis(forTextureCoordinateAttributeNamed: MDLVertexAttributeTextureCoordinate, tangentAttributeNamed: MDLVertexAttributeTangent, bitangentAttributeNamed: MDLVertexAttributeBitangent); return m }),
    ("box-normal-tangent", { () -> MDLMesh in let m = box(); m.addTangentBasis(forTextureCoordinateAttributeNamed: MDLVertexAttributeTextureCoordinate, normalAttributeNamed: MDLVertexAttributeNormal, tangentAttributeNamed: MDLVertexAttributeTangent); return m }),
    ("box-orthogonal", { () -> MDLMesh in let m = box(); m.addOrthTanBasis(forTextureCoordinateAttributeNamed: MDLVertexAttributeTextureCoordinate, normalAttributeNamed: MDLVertexAttributeNormal, tangentAttributeNamed: MDLVertexAttributeTangent); return m }),
    ("sphere-tangent-bitangent", { () -> MDLMesh in let m = sphere(); m.addTangentBasis(forTextureCoordinateAttributeNamed: MDLVertexAttributeTextureCoordinate, tangentAttributeNamed: MDLVertexAttributeTangent, bitangentAttributeNamed: MDLVertexAttributeBitangent); return m }),
    ("sphere-normal-tangent", { () -> MDLMesh in let m = sphere(); m.addTangentBasis(forTextureCoordinateAttributeNamed: MDLVertexAttributeTextureCoordinate, normalAttributeNamed: MDLVertexAttributeNormal, tangentAttributeNamed: MDLVertexAttributeTangent); return m }),
    ("sphere-orthogonal", { () -> MDLMesh in let m = sphere(); m.addOrthTanBasis(forTextureCoordinateAttributeNamed: MDLVertexAttributeTextureCoordinate, normalAttributeNamed: MDLVertexAttributeNormal, tangentAttributeNamed: MDLVertexAttributeTangent); return m }),
], to: output)

try write("operation-unique", operation: "makeVerticesUniqueAndReturnError(), by label", variants: [
    ("box", { () -> MDLMesh in let m = box(); try? m.makeVerticesUniqueAndReturnError(); return m }),
    ("sphere", { () -> MDLMesh in let m = sphere(); try? m.makeVerticesUniqueAndReturnError(); return m }),
    ("obj", { () -> MDLMesh in let m = objCube(topology: false); try? m.makeVerticesUniqueAndReturnError(); return m }),
    ("obj-topology", { () -> MDLMesh in let m = objCube(topology: true); try? m.makeVerticesUniqueAndReturnError(); return m }),
    ("box-lines", { () -> MDLMesh in let m = MDLMesh(boxWithExtent: [1, 1, 1], segments: [1, 1, 1], inwardNormals: false, geometryType: .lines, allocator: nil); try? m.makeVerticesUniqueAndReturnError(); return m }),
], to: output)

try write("operation-attributes", operation: "Flipping, adding, removing, replacing and updating attributes, and setting the descriptor and count, by label", variants: [
    ("flip", { () -> MDLMesh in let m = box(); m.flipTextureCoordinates(inAttributeNamed: MDLVertexAttributeTextureCoordinate); return m }),
    ("add-color", { () -> MDLMesh in let m = box(); m.addAttribute(withName: MDLVertexAttributeColor, format: .uChar4Normalized); return m }),
    ("add-float", { () -> MDLMesh in let m = box(); m.addAttribute(withName: "weight", format: .float); return m }),
    ("add-color-float4", { () -> MDLMesh in let m = box(); m.addAttribute(withName: MDLVertexAttributeColor, format: .float4); return m }),
    ("add-data", { () -> MDLMesh in let m = box()
        var values: [Float] = (0..<m.vertexCount).map { Float($0) }
        m.addAttribute(withName: "index", format: .float, type: MDLVertexAttributeColor, data: Data(bytes: &values, count: values.count * 4), stride: 4)
        return m }),
    ("add-data-timed", { () -> MDLMesh in let m = box()
        var values: [Float] = (0..<m.vertexCount).map { Float($0) * 2 }
        m.addAttribute(withName: "index", format: .float, type: MDLVertexAttributeColor, data: Data(bytes: &values, count: values.count * 4), stride: 4, time: 1)
        return m }),
    ("remove-normal", { () -> MDLMesh in let m = box(); m.removeAttributeNamed(MDLVertexAttributeNormal); return m }),
    ("replace-position", { () -> MDLMesh in let m = box()
        let data = m.vertexAttributeData(forAttributeNamed: MDLVertexAttributePosition)!
        for v in 0..<m.vertexCount { data.dataStart.advanced(by: v * data.stride).storeBytes(of: Float(v), as: Float.self) }
        m.replaceAttributeNamed(MDLVertexAttributePosition, with: data)
        return m }),
    ("update-position", { () -> MDLMesh in let m = box()
        var values: [Float] = (0..<m.vertexCount * 3).map { Float($0) }
        let buffer = MDLMeshBufferData(type: .vertex, data: Data(bytes: &values, count: values.count * 4))
        let map = buffer.map()
        let data = MDLVertexAttributeData()
        data.map = map
        data.dataStart = map.bytes
        data.stride = 12
        data.format = .float3
        data.bufferSize = values.count * 4
        m.updateAttributeNamed(MDLVertexAttributePosition, with: data)
        return m }),
    ("descriptor-separate", { () -> MDLMesh in let m = box()
        let d = MDLVertexDescriptor()
        d.attributes[0] = MDLVertexAttribute(name: MDLVertexAttributePosition, format: .float3, offset: 0, bufferIndex: 0)
        d.attributes[1] = MDLVertexAttribute(name: MDLVertexAttributeNormal, format: .half4, offset: 0, bufferIndex: 1)
        d.attributes[2] = MDLVertexAttribute(name: MDLVertexAttributeColor, format: .float4, offset: 8, bufferIndex: 1)
        d.layouts[0] = MDLVertexBufferLayout(stride: 12)
        d.layouts[1] = MDLVertexBufferLayout(stride: 24)
        m.vertexDescriptor = d
        return m }),
    ("count-30", { () -> MDLMesh in let m = box(); m.vertexCount = 30; return m }),
    ("count-10", { () -> MDLMesh in let m = box(); m.vertexCount = 10; return m }),
], to: output)

func quadBox() -> MDLMesh { MDLMesh(boxWithExtent: [1, 1, 1], segments: [1, 1, 1], inwardNormals: false, geometryType: .quads, allocator: nil) }
func subdivided(_ mesh: MDLMesh, _ submesh: Int, _ levels: Int) -> MDLMesh {
    MDLMesh(meshBySubdividingMesh: mesh, submeshIndex: Int32(submesh), subdivisionLevels: UInt32(levels), allocator: nil)
}
let subdivisionVariants: [(String, () -> MDLMesh)] = [
    ("box-quads-1", { subdivided(quadBox(), 0, 1) }),
    ("box-quads-2", { subdivided(quadBox(), 0, 2) }),
    ("box-triangles-1", { subdivided(box(), 0, 1) }),
    ("obj-topology-1", { subdivided(objCube(topology: true), 0, 1) }),
    ("obj-topology-caps-1", { subdivided(objCube(topology: true), 1, 1) }),
    ("plane-quads-1", { subdivided(MDLMesh(planeWithExtent: [2, 0, 2], segments: [2, 2], geometryType: .quads, allocator: nil), 0, 1) }),
    ("icosahedron-1", { subdivided(MDLMesh(icosahedronWithExtent: [1, 1, 1], inwardNormals: false, geometryType: .triangles, allocator: nil), 0, 1) }),
    ("newSubdividedMesh-box-1", { MDLMesh.newSubdividedMesh(quadBox(), submeshIndex: 0, subdivisionLevels: 1)! }),
]
try write("operation-subdivide", operation: "MDLMesh(meshBySubdividingMesh:submeshIndex:subdivisionLevels:allocator:) and newSubdividedMesh, by label",
          variants: subdivisionVariants, to: output)

try write("operation-unwrap", operation: "addUnwrappedTextureCoordinates(forAttributeNamed:), by label", variants: [
    ("box", { () -> MDLMesh in let m = box(); m.addUnwrappedTextureCoordinates(forAttributeNamed: "unwrapped"); return m }),
    ("sphere", { () -> MDLMesh in let m = sphere(); m.addUnwrappedTextureCoordinates(forAttributeNamed: "unwrapped"); return m }),
    ("box-replace", { () -> MDLMesh in let m = box(); m.addUnwrappedTextureCoordinates(forAttributeNamed: MDLVertexAttributeTextureCoordinate); return m }),
    ("obj", { () -> MDLMesh in let m = objCube(topology: false); m.addUnwrappedTextureCoordinates(forAttributeNamed: "unwrapped"); return m }),
], to: output)

// MARK: Phase 6: baking

/// A transform at `(x, y, z)`, turned by `angle` radians about the x axis.
func placed(_ x: Float, _ y: Float, _ z: Float, turningX angle: Float = 0) -> MDLTransform {
    var matrix = matrix_identity_float4x4
    matrix.columns.1 = [0, cos(angle), sin(angle), 0]
    matrix.columns.2 = [0, -sin(angle), cos(angle), 0]
    matrix.columns.3 = [x, y, z, 1]
    return MDLTransform(matrix: matrix)
}
/// A unit box resting on the origin, and a 4 × 4 plane under it.
func bakeBox(at position: SIMD3<Float> = [0, 0.5, 0]) -> MDLMesh {
    let box = MDLMesh(boxWithExtent: [1, 1, 1], segments: [1, 1, 1], inwardNormals: false, geometryType: .triangles, allocator: nil)
    box.transform = placed(position.x, position.y, position.z)
    return box
}
func bakePlane(segments: SIMD2<UInt32> = [4, 4]) -> MDLMesh {
    MDLMesh(planeWithExtent: [4, 0, 4], segments: segments, geometryType: .triangles, allocator: nil)
}
func light(_ type: MDLLightType, _ transform: MDLTransform = placed(0, 3, 0)) -> MDLPhysicallyPlausibleLight {
    let light = MDLPhysicallyPlausibleLight()
    light.lightType = type
    light.color = CGColor(red: 1, green: 0.5, blue: 0.25, alpha: 1)
    light.transform = transform
    return light
}
func occlusion(rays: Int, attenuation: Float = 0) -> () -> MDLMesh {
    { let m = bakePlane(); _ = m.generateAmbientOcclusionVertexColors(withRaysPerSample: rays, attenuationFactor: attenuation, objectsToConsider: [bakeBox()], vertexAttributeNamed: "ao"); return m }
}
func lightMap(_ lights: [MDLLight], _ objects: [MDLObject] = []) -> () -> MDLMesh {
    { let m = bakePlane(segments: [2, 2]); _ = m.generateLightMapVertexColorsWithLights(toConsider: lights, objectsToConsider: objects, vertexAttributeNamed: "lm"); return m }
}
let plainLight = MDLLight()
plainLight.lightType = .point
plainLight.transform = placed(0, 3, 0)
try write("operation-bake", operation: "Ambient occlusion and light maps baked onto a 4 × 4 plane (segments [4, 4] for occlusion, [2, 2] for light maps) with a unit box at (0, 0.5, 0) and lights colored (1, 0.5, 0.25) at (0, 3, 0), by label", variants: [
    ("ao-rays-16", occlusion(rays: 16)),
    ("ao-rays-64", occlusion(rays: 64)),
    ("ao-rays-81", occlusion(rays: 81)),
    ("ao-rays-256", occlusion(rays: 256)),
    ("ao-attenuation-0.5", occlusion(rays: 64, attenuation: 0.5)),
    ("ao-attenuation-1", occlusion(rays: 64, attenuation: 1)),
    ("ao-quality-0.5", { let m = bakePlane(); _ = m.generateAmbientOcclusionVertexColors(withQuality: 0.5, attenuationFactor: 0, objectsToConsider: [bakeBox()], vertexAttributeNamed: "ao"); return m }),
    ("ao-texture", { let m = bakePlane(segments: [2, 2]); _ = m.generateAmbientOcclusionTexture(withSize: [16, 16], raysPerSample: 16, attenuationFactor: 0, objectsToConsider: [bakeBox()], vertexAttributeNamed: "aoUV", materialPropertyNamed: "aoMap"); return m }),
    ("lm-point", lightMap([light(.point)])),
    ("lm-spot-down", lightMap([light(.spot, placed(0, 3, 0, turningX: -.pi / 2))])),
    ("lm-spot-sideways", lightMap([light(.spot)])),
    ("lm-directional-down", lightMap([light(.directional, placed(0, 3, 0, turningX: -.pi / 2))])),
    ("lm-ambient", lightMap([light(.ambient)])),
    ("lm-plain", lightMap([plainLight])),
    ("lm-two", lightMap([light(.point), light(.point)])),
    ("lm-none", lightMap([])),
    ("lm-occluded", lightMap([light(.point)], [bakeBox(at: [1, 1.5, 1])])),
    ("lm-texture", { let m = bakePlane(segments: [2, 2]); _ = m.generateLightMapTexture(withTextureSize: [16, 16], lightsToConsider: [light(.point)], objectsToConsider: [], vertexAttributeNamed: "lmUV", materialPropertyNamed: "lightMap"); return m }),
], to: output)

// MARK: Phase 3: importing

for (file, name) in [("shapes.obj", "import-shapes-obj"), ("bare.obj", "import-bare-obj"),
                     ("pyramid-ascii.ply", "import-pyramid-ascii-ply"),
                     ("pyramid-binary-little.ply", "import-pyramid-binary-little-ply"),
                     ("pyramid-binary-big.ply", "import-pyramid-binary-big-ply"),
                     ("tetrahedron-ascii.stl", "import-tetrahedron-ascii-stl"),
                     ("tetrahedron-binary.stl", "import-tetrahedron-binary-stl")] {
    let url = fixtures.appendingPathComponent("assets/" + file)
    for topology in [false, true] {
        let asset = MDLAsset(url: url, vertexDescriptor: nil, bufferAllocator: nil, preserveTopology: topology, error: nil)
        try write(name + (topology ? "-topology" : ""),
                  operation: "MDLAsset(url: \(file), vertexDescriptor: nil, bufferAllocator: nil, preserveTopology: \(topology), error: nil)",
                  objects: objects(in: asset), to: output)
    }
}

// A vertex descriptor given to the loader: separate buffers and other formats.
let loadDescriptor = MDLVertexDescriptor()
loadDescriptor.attributes[0] = MDLVertexAttribute(name: MDLVertexAttributePosition, format: .float3, offset: 0, bufferIndex: 0)
loadDescriptor.attributes[1] = MDLVertexAttribute(name: MDLVertexAttributeNormal, format: .half4, offset: 0, bufferIndex: 1)
loadDescriptor.attributes[2] = MDLVertexAttribute(name: MDLVertexAttributeTextureCoordinate, format: .float2, offset: 8, bufferIndex: 1)
loadDescriptor.layouts[0] = MDLVertexBufferLayout(stride: 12)
loadDescriptor.layouts[1] = MDLVertexBufferLayout(stride: 16)
let described = MDLAsset(url: cube, vertexDescriptor: loadDescriptor, bufferAllocator: nil, preserveTopology: false, error: nil)
try write("import-cube-obj-descriptor", operation: "MDLAsset(url: cube.obj, vertexDescriptor: <position float3 buffer 0; normal half4 and texture coordinate float2 buffer 1>, bufferAllocator: nil, preserveTopology: false, error: nil)",
          objects: objects(in: described), to: output)

// MARK: Phase 3: importing USD

for (file, name) in [("hierarchy.usda", "import-hierarchy-usda"), ("hierarchy.usdc", "import-hierarchy-usdc"),
                     ("hierarchy.usdz", "import-hierarchy-usdz"), ("zup.usda", "import-zup-usda")] {
    let url = fixtures.appendingPathComponent("assets/" + file)
    for topology in [false, true] {
        let asset = MDLAsset(url: url, vertexDescriptor: nil, bufferAllocator: nil, preserveTopology: topology, error: nil)
        try write(name + (topology ? "-topology" : ""),
                  operation: "MDLAsset(url: \(file), vertexDescriptor: nil, bufferAllocator: nil, preserveTopology: \(topology), error: nil)",
                  objects: objects(in: asset), to: output)
    }
}

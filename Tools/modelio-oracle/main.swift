// Records Apple's Model I/O as reference data for SceneModelIO's tests. macOS only; never part of a build or test.
// It produces data only: no Apple code or binaries are copied, and the tests compare against its JSON.
//
//   xcrun swift Tools/modelio-oracle/main.swift Tests/SceneModelIOTests/Fixtures
//
// Reads assets from <fixtures>/assets and writes one JSON file per case to <fixtures>/oracle. The schema is
// described in Tests/SceneModelIOTests/Fixtures/README.md; bump `schemaVersion` when it changes.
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
        /// The attribute's values as floats, vertex by vertex.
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
        for vertex in 0..<mesh.vertexCount {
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
    return Object(path: object.path, className: String(describing: type(of: object)), name: object.name,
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

// MARK: Cases

let fixtures = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "Tests/SceneModelIOTests/Fixtures")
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

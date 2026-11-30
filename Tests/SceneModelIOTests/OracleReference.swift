import Foundation
import Testing

/// A case Tools/modelio-oracle recorded from Apple's Model I/O; the schema is in Fixtures/README.md.
struct OracleReference: Decodable {
    struct Source: Decodable {
        var tool: String
        var schemaVersion: Int
        var operatingSystem: String
    }
    struct Object: Decodable {
        /// Which variant of the case this is, in files that record several.
        var label: String?
        var path: String
        var className: String
        var name: String
        var transform: [Float]?
        var mesh: Mesh?
    }
    struct Mesh: Decodable {
        struct Attribute: Decodable {
            var name: String
            var format: UInt
            var offset: Int
            var bufferIndex: Int
            var componentCount: Int
            var values: [Float]
        }
        struct Layout: Decodable { var stride: Int }
        struct Buffer: Decodable {
            var length: Int
            var fnv1a64: String
        }
        struct Submesh: Decodable {
            var name: String
            var geometryType: Int
            var indexType: UInt
            var indexCount: Int
            var indices: [UInt32]
            var material: Material?
            var topology: Topology?
        }
        struct Topology: Decodable {
            var faceCount: Int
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

        func attribute(_ name: String) -> Attribute? { attributes.first { $0.name == name } }
    }
    struct Material: Decodable {
        struct Property: Decodable {
            var name: String
            var semantic: UInt
            var type: UInt
            var float: Float?
            var float2: [Float]?
            var float3: [Float]?
            var float4: [Float]?
            var string: String?
            var url: String?
            var color: [Float]?
        }
        var name: String
        var properties: [Property]
    }

    static let schemaVersion = 2

    var source: Source
    var name: String
    var operation: String
    var objects: [Object]

    /// Every recorded case, by name.
    static func all() throws -> [String: OracleReference] {
        let directory = try #require(Bundle.module.url(forResource: "oracle", withExtension: nil, subdirectory: "Fixtures"))
        var result: [String: OracleReference] = [:]
        for url in try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
            where url.pathExtension == "json" && !url.lastPathComponent.hasPrefix("model-") {
            let reference = try JSONDecoder().decode(OracleReference.self, from: Data(contentsOf: url))
            result[reference.name] = reference
        }
        return result
    }

    /// One recorded case.
    static func named(_ name: String) throws -> OracleReference {
        let url = try #require(Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "Fixtures/oracle"))
        return try JSONDecoder().decode(OracleReference.self, from: Data(contentsOf: url))
    }
}

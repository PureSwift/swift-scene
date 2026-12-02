import Foundation
import Testing

/// A family of labelled records Tools/modelio-oracle/data-model.swift recorded from Apple's Model I/O; the schema
/// is in Fixtures/README.md.
struct DataModelReference: Decodable {
    struct Source: Decodable {
        var tool: String
        var schemaVersion: Int
        var operatingSystem: String
    }
    struct Record: Decodable {
        var label: String
        var values: [Double]?
        var text: [String]?
    }

    static let families = ["vertex-formats", "vertex-descriptor", "mesh", "materials", "transform", "animated-values",
                           "objects", "camera-light", "usd", "textures", "skeletons", "voxels", "probes"]

    var source: Source
    var name: String
    var operation: String
    var records: [Record]

    static func named(_ family: String) throws -> DataModelReference {
        let url = try #require(Bundle.module.url(forResource: "model-" + family, withExtension: "json",
                                                 subdirectory: "Fixtures/oracle"))
        let decoder = JSONDecoder()
        decoder.nonConformingFloatDecodingStrategy = .convertFromString(positiveInfinity: "inf", negativeInfinity: "-inf",
                                                                        nan: "nan")
        return try decoder.decode(DataModelReference.self, from: Data(contentsOf: url))
    }

    func record(_ label: String, sourceLocation: SourceLocation = #_sourceLocation) throws -> Record {
        try #require(records.first { $0.label == label }, "No record \(label) in \(name)", sourceLocation: sourceLocation)
    }

    /// A record's numbers.
    func values(_ label: String, sourceLocation: SourceLocation = #_sourceLocation) throws -> [Double] {
        try #require(try record(label, sourceLocation: sourceLocation).values, "\(label) has no values",
                     sourceLocation: sourceLocation)
    }

    func floats(_ label: String, sourceLocation: SourceLocation = #_sourceLocation) throws -> [Float] {
        try values(label, sourceLocation: sourceLocation).map(Float.init)
    }

    func value(_ label: String, sourceLocation: SourceLocation = #_sourceLocation) throws -> Double {
        let values = try values(label, sourceLocation: sourceLocation)
        try #require(values.count == 1, "\(label) has \(values.count) values", sourceLocation: sourceLocation)
        return values[0]
    }

    func flag(_ label: String, sourceLocation: SourceLocation = #_sourceLocation) throws -> Bool {
        try value(label, sourceLocation: sourceLocation) != 0
    }

    /// A record's text.
    func text(_ label: String, sourceLocation: SourceLocation = #_sourceLocation) throws -> [String] {
        try #require(try record(label, sourceLocation: sourceLocation).text, "\(label) has no text",
                     sourceLocation: sourceLocation)
    }

    func string(_ label: String, sourceLocation: SourceLocation = #_sourceLocation) throws -> String {
        let text = try text(label, sourceLocation: sourceLocation)
        try #require(text.count == 1, "\(label) has \(text.count) strings", sourceLocation: sourceLocation)
        return text[0]
    }
}

/// Whether two lists of numbers match within `tolerance`.
func close(_ a: [Float], _ b: [Float], tolerance: Float = 1e-5) -> Bool {
    a.count == b.count && zip(a, b).allSatisfy { x, y in
        x == y || abs(x - y) <= tolerance * max(1, abs(y))
    }
}

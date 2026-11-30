import SceneFormats

/// Decoded Crate field records and field-set indices. Value references remain encoded;
/// this is structural inspection, not USD property or scene decoding.
public struct USDCFieldTables: Sendable {
    public struct Field: Equatable, Sendable {
        public let name: String
        public let valueRepresentation: UInt64
    }

    public let fields: [Field]
    /// Flat field-index stream. UInt32.max terminates each field set; spec records
    /// refer to positions in this stream, not to ordinal group numbers.
    public let fieldSets: [UInt32]

    public init(_ bytes: [UInt8], maximumFieldCount: Int = 1_000_000,
                maximumFieldSetIndices: Int = 16_000_000) throws(SceneFormatError) {
        let file = try USDCFile(bytes)
        func section(_ name: String) throws(SceneFormatError) -> USDCBinaryReader {
            guard let section = file.sections.first(where: { $0.name == name }) else {
                throw .malformed("Missing USDC \(name) section", offset: nil)
            }
            return USDCBinaryReader(bytes: bytes[section.range])
        }
        var reader = try section("FIELDS")
        let count = try reader.count64()
        guard count <= maximumFieldCount, count <= Int.max / 8 else {
            throw .malformed("USDC field count exceeds limit", offset: reader.offset)
        }
        let indexSize = try reader.count64()
        let names = try USDCIntegerCoding.decode32(try reader.read(indexSize), count: count, maximumCount: maximumFieldCount)
        let valuesSize = try reader.count64()
        let valueBytes = try USDCCompression.decode(try reader.read(valuesSize), size: count * 8)
        try reader.finish()
        var values = USDCBinaryReader(bytes: valueBytes[...])
        var fields: [Field] = []
        for name in names {
            guard Int(name) < file.tokens.count else {
                throw .malformed("USDC field token index", offset: nil)
            }
            fields.append(Field(name: file.tokens[Int(name)], valueRepresentation: try values.uint64()))
        }
        self.fields = fields
        reader = try section("FIELDSETS")
        let indicesCount = try reader.count64()
        let compressedSize = try reader.count64()
        let indices = try USDCIntegerCoding.decode32(try reader.read(compressedSize), count: indicesCount,
                                                    maximumCount: maximumFieldSetIndices)
        try reader.finish()
        guard indices.isEmpty || indices.last == UInt32.max,
              indices.allSatisfy({ $0 == UInt32.max || Int($0) < fields.count }) else {
            throw .malformed("Invalid USDC field-set index or terminator", offset: nil)
        }
        fieldSets = indices
    }
}

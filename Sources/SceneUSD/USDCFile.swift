import SceneFormats
import BinaryParsing

/// Structural inspection of USDC Crate 0.4–0.8 files, without scene composition.
/// Layout reference: OpenUSD v26.11, pxr/usd/sdf/crateFile.{h,cpp}.
/// Decodes the bootstrap, section directory, tokens and strings. Values, paths and specs
/// remain opaque; successfully inspecting a file does not imply it can be imported as a scene.
public struct USDCFile: Sendable {
    public struct Version: Equatable, Sendable {
        public let major: UInt8
        public let minor: UInt8
        public let patch: UInt8
    }

    public struct Section: Equatable, Sendable {
        public let name: String
        public let range: Range<Int>
    }

    public let version: Version
    public let sections: [Section]
    public let tokens: [String]
    public let strings: [String]

    /// The token-byte limit bounds decompression of untrusted input before allocating memory.
    public init(_ bytes: [UInt8], maximumTokenBytes: Int = 64 * 1024 * 1024) throws(SceneFormatError) {
        var reader = USDCBinaryReader(bytes: bytes[...])
        guard bytes.count >= 88, try reader.read(8).elementsEqual("PXR-USDC".utf8) else {
            throw .invalidHeader("Truncated or invalid USDC bootstrap")
        }
        let versionBytes = try reader.read(8)
        version = Version(major: versionBytes[8], minor: versionBytes[9], patch: versionBytes[10])
        guard version.major == 0, (4...8).contains(version.minor) else {
            throw .unsupported("USDC version \(version.major).\(version.minor).\(version.patch)")
        }
        let directory = try reader.count64()
        guard directory >= 88, directory <= bytes.count - 8 else {
            throw .malformed("USDC table of contents offset", offset: 16)
        }
        reader = USDCBinaryReader(bytes: bytes[directory...])
        let count = try reader.count64()
        guard count <= reader.remaining / 32 else {
            throw .malformed("Truncated USDC section directory", offset: directory)
        }
        let directoryEnd = reader.offset + count * 32
        var sections: [Section] = []
        var names: Set<String> = []
        for _ in 0..<count {
            let nameBytes = try reader.read(16)
            guard let terminator = nameBytes.firstIndex(of: 0), terminator > nameBytes.startIndex,
                  let name = String(validating: nameBytes[..<terminator], as: UTF8.self),
                  names.insert(name).inserted else {
                throw .malformed("Invalid or duplicate USDC section name", offset: nameBytes.startIndex)
            }
            let start = try reader.count64(), size = try reader.count64()
            guard start >= 88, start <= bytes.count, size <= bytes.count - start else {
                throw .malformed("USDC section outside file", offset: start)
            }
            let range = start..<start + size
            guard !range.overlaps(directory..<directoryEnd) else {
                throw .malformed("USDC section overlaps directory", offset: start)
            }
            sections.append(Section(name: name, range: range))
        }
        let ordered = sections.sorted { $0.range.lowerBound < $1.range.lowerBound }
        for pair in zip(ordered, ordered.dropFirst()) where pair.0.range.overlaps(pair.1.range) {
            throw .malformed("Overlapping USDC sections", offset: pair.1.range.lowerBound)
        }
        self.sections = sections
        func section(_ name: String) throws(SceneFormatError) -> USDCBinaryReader {
            guard let section = sections.first(where: { $0.name == name }) else {
                throw .malformed("Missing USDC \(name) section", offset: nil)
            }
            return USDCBinaryReader(bytes: bytes[section.range])
        }
        var tokenReader = try section("TOKENS")
        let tokenCount = try tokenReader.count64()
        let uncompressedSize = try tokenReader.count64()
        let compressedSize = try tokenReader.count64()
        guard maximumTokenBytes >= 0, uncompressedSize <= maximumTokenBytes, tokenCount <= uncompressedSize else {
            throw .malformed("USDC token table exceeds limit or has invalid count", offset: tokenReader.offset)
        }
        let decoded = try USDCCompression.decode(try tokenReader.read(compressedSize), size: uncompressedSize)
        try tokenReader.finish()
        var tokens: [String] = []
        var start = 0
        for end in decoded.indices where decoded[end] == 0 {
            guard tokens.count < tokenCount, let token = String(validating: decoded[start..<end], as: UTF8.self) else {
                throw .malformed("Invalid USDC token table", offset: nil)
            }
            tokens.append(token)
            start = end + 1
        }
        guard start == decoded.count, tokens.count == tokenCount else {
            throw .malformed("USDC token count or terminator mismatch", offset: nil)
        }
        self.tokens = tokens
        var stringReader = try section("STRINGS")
        let stringCount = try stringReader.count64()
        guard stringCount <= stringReader.remaining / 4 else {
            throw .malformed("Truncated USDC string table", offset: stringReader.offset)
        }
        var strings: [String] = []
        for _ in 0..<stringCount {
            let index = Int(try stringReader.uint32())
            guard tokens.indices.contains(index) else {
                throw .malformed("USDC string token index", offset: stringReader.offset - 4)
            }
            strings.append(tokens[index])
        }
        try stringReader.finish()
        self.strings = strings
    }
}

/// A bounded slice adapter around swift-binary-parsing. All reads consume a
/// ParserSpan; slices retain the original file indices for useful error offsets.
struct USDCBinaryReader {
    let bytes: ArraySlice<UInt8>
    private(set) var offset: Int
    var remaining: Int { bytes.endIndex - offset }

    init(bytes: ArraySlice<UInt8>) {
        self.bytes = bytes
        offset = bytes.startIndex
    }

    private mutating func parse<T>(_ body: (inout ParserSpan) throws(ParsingError) -> T) throws(SceneFormatError) -> T {
        let start = offset
        let count = remaining
        do {
            let (value, consumed) = try bytes[start...].withParserSpan { span throws(ParsingError) in
                let value = try body(&span)
                return (value, count - span.count)
            }
            offset += consumed
            return value
        } catch {
            throw .malformed("Invalid USDC binary data: \(error)", offset: start)
        }
    }

    mutating func read(_ count: Int) throws(SceneFormatError) -> ArraySlice<UInt8> {
        let start = offset
        try parse { span throws(ParsingError) in
            _ = try span.sliceRange(byteCount: count)
        }
        return bytes[start..<offset]
    }

    mutating func uint8() throws(SceneFormatError) -> UInt8 {
        try parse { span throws(ParsingError) in try UInt8(parsing: &span) }
    }

    mutating func uint16() throws(SceneFormatError) -> UInt16 {
        try parse { span throws(ParsingError) in try UInt16(parsingLittleEndian: &span) }
    }

    mutating func uint32() throws(SceneFormatError) -> UInt32 {
        try parse { span throws(ParsingError) in try UInt32(parsingLittleEndian: &span) }
    }

    mutating func uint64() throws(SceneFormatError) -> UInt64 {
        try parse { span throws(ParsingError) in try UInt64(parsingLittleEndian: &span) }
    }

    mutating func count64() throws(SceneFormatError) -> Int {
        try parse { span throws(ParsingError) in
            try Int(parsing: &span, storedAsLittleEndian: UInt64.self)
        }
    }

    func finish() throws(SceneFormatError) {
        guard remaining == 0 else { throw .malformed("Trailing USDC section bytes", offset: offset) }
    }
}

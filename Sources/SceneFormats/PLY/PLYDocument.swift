/// A PLY (Stanford polygon) file as read, ASCII or binary: its elements and their typed properties, values kept as
/// written so vertex colors and custom properties survive. `PLYDecoder` maps it to a `Scene`, and SceneModel to a
/// `ModelAsset`; both write it back out through `serialized()`.
public struct PLYDocument: Sendable {

    public enum Format: String, Hashable, Sendable {
        case ascii
        case binaryLittleEndian = "binary_little_endian"
        case binaryBigEndian = "binary_big_endian"
    }

    /// A property's scalar type. The long names (`int8`, `float32`, …) read as the short ones.
    public enum ScalarType: String, Hashable, Sendable {
        case char, uchar, short, ushort, int, uint, float, double

        init?(name: String) {
            switch name {
            case "char", "int8": self = .char
            case "uchar", "uint8": self = .uchar
            case "short", "int16": self = .short
            case "ushort", "uint16": self = .ushort
            case "int", "int32": self = .int
            case "uint", "uint32": self = .uint
            case "float", "float32": self = .float
            case "double", "float64": self = .double
            default: return nil
            }
        }

        public var byteCount: Int {
            switch self {
            case .char, .uchar: 1
            case .short, .ushort: 2
            case .int, .uint, .float: 4
            case .double: 8
            }
        }
    }

    public struct Property: Hashable, Sendable {
        public var name: String
        public var type: ScalarType
        /// The type of a list's count, for a list property.
        public var countType: ScalarType?

        public init(name: String, type: ScalarType, countType: ScalarType? = nil) {
            self.name = name
            self.type = type
            self.countType = countType
        }
    }

    /// An element's values, one column per property.
    public enum Column: Hashable, Sendable {
        case scalars([Double])
        case lists([[Double]])
    }

    public struct Element: Hashable, Sendable {
        public var name: String
        public var count: Int
        public var properties: [Property]
        public var columns: [Column]

        public init(name: String, count: Int, properties: [Property], columns: [Column]) {
            self.name = name
            self.count = count
            self.properties = properties
            self.columns = columns
        }

        /// A scalar property's values.
        public func scalars(_ name: String) -> [Double]? {
            guard let index = properties.firstIndex(where: { $0.name == name }), case .scalars(let values) = columns[index] else {
                return nil
            }
            return values
        }

        /// A list property's values.
        public func lists(_ name: String) -> [[Double]]? {
            guard let index = properties.firstIndex(where: { $0.name == name }), case .lists(let values) = columns[index] else {
                return nil
            }
            return values
        }
    }

    public var format: Format
    public var comments: [String]
    public var elements: [Element]

    public init(format: Format = .ascii, comments: [String] = [], elements: [Element] = []) {
        self.format = format
        self.comments = comments
        self.elements = elements
    }

    public func element(named name: String) -> Element? {
        elements.first { $0.name == name }
    }

    // MARK: Reading

    public init(_ data: [UInt8]) throws(SceneFormatError) {
        // The header is ASCII lines up to `end_header`.
        guard let headerEnd = Self.headerEnd(data) else { throw .malformed("A PLY file starts with a header ending end_header", offset: 0) }
        let lines = String(decoding: data[..<headerEnd.lineStart], as: UTF8.self)
            .split(whereSeparator: { $0 == "\n" || $0 == "\r" }).map { $0.split(separator: " ").map(String.init) }
        guard lines.first == ["ply"] else { throw .malformed("A PLY file starts with ply", offset: 0) }
        var format: Format?
        var comments: [String] = []
        var declared: [(name: String, count: Int, properties: [Property])] = []
        for words in lines.dropFirst() where !words.isEmpty {
            switch words[0] {
            case "format":
                guard words.count >= 2, let value = Format(rawValue: words[1]) else { throw .unsupported("PLY format \(words.dropFirst())") }
                format = value
            case "comment", "obj_info":
                comments.append(words.dropFirst().joined(separator: " "))
            case "element":
                guard words.count == 3, let count = Int(words[2]), count >= 0 else { throw .malformed("A bad PLY element", offset: nil) }
                declared.append((words[1], count, []))
            case "property":
                guard !declared.isEmpty else { throw .malformed("A PLY property before any element", offset: nil) }
                if words.count == 5, words[1] == "list", let count = ScalarType(name: words[2]), let type = ScalarType(name: words[3]) {
                    declared[declared.count - 1].properties.append(Property(name: words[4], type: type, countType: count))
                } else if words.count == 3, let type = ScalarType(name: words[1]) {
                    declared[declared.count - 1].properties.append(Property(name: words[2], type: type))
                } else {
                    throw .malformed("A bad PLY property: \(words.joined(separator: " "))", offset: nil)
                }
            default:
                break
            }
        }
        guard let format else { throw .malformed("A PLY header without a format", offset: nil) }
        self.format = format
        self.comments = comments
        var body = PLYBody(data: data, position: headerEnd.bodyStart, format: format)
        elements = try declared.map { element throws(SceneFormatError) in
            var columns: [Column] = element.properties.map { $0.countType == nil ? .scalars([]) : .lists([]) }
            var scalars = Array(repeating: [Double](), count: element.properties.count)
            var lists = Array(repeating: [[Double]](), count: element.properties.count)
            for _ in 0..<element.count {
                for (index, property) in element.properties.enumerated() {
                    if let countType = property.countType {
                        let count = try body.next(countType)
                        guard count >= 0, count < 1_048_576 else { throw .malformed("A PLY list too long", offset: nil) }
                        var list: [Double] = []
                        list.reserveCapacity(Int(count))
                        for _ in 0..<Int(count) { list.append(try body.next(property.type)) }
                        lists[index].append(list)
                    } else {
                        scalars[index].append(try body.next(property.type))
                    }
                }
                body.endRow()
            }
            for index in columns.indices {
                columns[index] = element.properties[index].countType == nil ? .scalars(scalars[index]) : .lists(lists[index])
            }
            return Element(name: element.name, count: element.count, properties: element.properties, columns: columns)
        }
    }

    static func headerEnd(_ data: [UInt8]) -> (lineStart: Int, bodyStart: Int)? {
        let marker = Array("end_header".utf8)
        var index = 0
        while index + marker.count <= min(data.count, 1 << 16) {
            if data[index] == marker[0], Array(data[index..<index + marker.count]) == marker,
               index == 0 || data[index - 1] == 0x0A || data[index - 1] == 0x0D {
                var end = index + marker.count
                while end < data.count, data[end] == 0x20 || data[end] == 0x0D { end += 1 }
                if end < data.count, data[end] == 0x0A { end += 1 }
                return (index, end)
            }
            index += 1
        }
        return nil
    }

    // MARK: Writing

    /// The file, in `format`. Model I/O's exporter writes `ply ` with a trailing space as its first line; `magic` is
    /// that line.
    public func serialized(magic: String = "ply") -> [UInt8] {
        var header = magic + "\nformat \(format.rawValue) 1.0\n"
        for comment in comments { header += "comment \(comment)\n" }
        for element in elements {
            header += "element \(element.name) \(element.count)\n"
            for property in element.properties {
                if let countType = property.countType {
                    header += "property list \(countType.rawValue) \(property.type.rawValue) \(property.name)\n"
                } else {
                    header += "property \(property.type.rawValue) \(property.name)\n"
                }
            }
        }
        header += "end_header\n"
        var bytes = Array(header.utf8)
        for element in elements {
            for row in 0..<element.count {
                var words: [String] = []
                for (index, property) in element.properties.enumerated() {
                    switch element.columns[index] {
                    case .scalars(let values):
                        let value = row < values.count ? values[row] : 0
                        if format == .ascii { words.append(Self.text(value, property.type)) } else { Self.append(value, property.type, format, &bytes) }
                    case .lists(let values):
                        let list = row < values.count ? values[row] : []
                        if format == .ascii {
                            words.append(String(list.count))
                            words += list.map { Self.text($0, property.type) }
                        } else {
                            Self.append(Double(list.count), property.countType ?? .uchar, format, &bytes)
                            for value in list { Self.append(value, property.type, format, &bytes) }
                        }
                    }
                }
                if format == .ascii { bytes += Array((words.joined(separator: " ") + "\n").utf8) }
            }
        }
        return bytes
    }

    static func text(_ value: Double, _ type: ScalarType) -> String {
        switch type {
        case .float, .double: Float(value).gText
        default: String(Int(value))
        }
    }

    static func append(_ value: Double, _ type: ScalarType, _ format: Format, _ bytes: inout [UInt8]) {
        let big = format == .binaryBigEndian
        func put<T: FixedWidthInteger>(_ v: T) {
            let ordered = big ? v.bigEndian : v.littleEndian
            withUnsafeBytes(of: ordered) { bytes += $0 }
        }
        switch type {
        case .char: put(Int8(clamping: Int(value)))
        case .uchar: put(UInt8(clamping: Int(value)))
        case .short: put(Int16(clamping: Int(value)))
        case .ushort: put(UInt16(clamping: Int(value)))
        case .int: put(Int32(clamping: Int(value)))
        case .uint: put(UInt32(clamping: Int(value)))
        case .float: put(Float(value).bitPattern)
        case .double: put(value.bitPattern)
        }
    }
}

/// Reads a PLY body's values in order, as ASCII words or binary of either byte order.
struct PLYBody {
    let data: [UInt8]
    var position: Int
    let format: PLYDocument.Format
    private var words: [Substring] = []
    private var word = 0

    init(data: [UInt8], position: Int, format: PLYDocument.Format) {
        self.data = data
        self.position = position
        self.format = format
    }

    mutating func next(_ type: PLYDocument.ScalarType) throws(SceneFormatError) -> Double {
        if format == .ascii {
            while word >= words.count {
                guard position < data.count else { throw .malformed("A PLY file ends early", offset: position) }
                var end = position
                while end < data.count, data[end] != 0x0A { end += 1 }
                words = String(decoding: data[position..<end], as: UTF8.self).split(whereSeparator: { $0 == " " || $0 == "\t" || $0 == "\r" })
                word = 0
                position = end + 1
            }
            defer { word += 1 }
            guard let value = Double(words[word]) else { throw .malformed("A bad PLY number: \(words[word])", offset: nil) }
            return value
        }
        let size = type.byteCount
        guard position + size <= data.count else { throw .malformed("A PLY file ends early", offset: position) }
        let big = format == .binaryBigEndian
        func load<T: FixedWidthInteger>(_: T.Type) -> T {
            var value: T = 0
            for i in 0..<size { value |= T(truncatingIfNeeded: data[position + (big ? i : size - 1 - i)]) << (8 * (size - 1 - i)) }
            return value
        }
        defer { position += size }
        switch type {
        case .char: return Double(Int8(bitPattern: data[position]))
        case .uchar: return Double(data[position])
        case .short: return Double(Int16(bitPattern: load(UInt16.self)))
        case .ushort: return Double(load(UInt16.self))
        case .int: return Double(Int32(bitPattern: load(UInt32.self)))
        case .uint: return Double(load(UInt32.self))
        case .float: return Double(Float(bitPattern: load(UInt32.self)))
        case .double: return Double(bitPattern: load(UInt64.self))
        }
    }

    /// An ASCII row ends its line.
    mutating func endRow() {
        if format == .ascii {
            words = []
            word = 0
        }
    }
}

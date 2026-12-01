/// An STL (stereolithography) file as read, ASCII or binary: its name and facets. `STLDecoder` maps it to a `Scene`,
/// and SceneModel to a `ModelAsset`; both write it back out through `serialized`.
public struct STLDocument: Sendable {

    public struct Facet: Hashable, Sendable {
        public var normal: SIMD3<Float>
        public var vertices: (SIMD3<Float>, SIMD3<Float>, SIMD3<Float>)
        /// The binary format's attribute word.
        public var attribute: UInt16

        public init(normal: SIMD3<Float>, vertices: (SIMD3<Float>, SIMD3<Float>, SIMD3<Float>), attribute: UInt16 = 0) {
            self.normal = normal
            self.vertices = vertices
            self.attribute = attribute
        }

        public static func == (a: Facet, b: Facet) -> Bool {
            a.normal == b.normal && a.vertices.0 == b.vertices.0 && a.vertices.1 == b.vertices.1
                && a.vertices.2 == b.vertices.2 && a.attribute == b.attribute
        }

        public func hash(into hasher: inout Hasher) {
            hasher.combine(normal)
            hasher.combine(vertices.0)
            hasher.combine(vertices.1)
            hasher.combine(vertices.2)
            hasher.combine(attribute)
        }
    }

    /// An ASCII file's solid name, or a binary file's header, without trailing spaces and NULs.
    public var name: String
    public var facets: [Facet]
    public var isBinary: Bool

    public init(name: String = "", facets: [Facet] = [], isBinary: Bool = true) {
        self.name = name
        self.facets = facets
        self.isBinary = isBinary
    }

    /// Reads either form. A file is binary when its size matches the facet count after the 80-byte header, even if
    /// its header starts with `solid`, as many binary writers' do.
    public init(_ data: [UInt8]) throws(SceneFormatError) {
        if data.count >= 84 {
            let count = Int(data[80]) | Int(data[81]) << 8 | Int(data[82]) << 16 | Int(data[83]) << 24
            if data.count == 84 + count * 50 {
                try self.init(binary: data, count: count)
                return
            }
        }
        guard data.starts(with: Array("solid".utf8)) else { throw .malformed("Not an STL file", offset: 0) }
        try self.init(ascii: data)
    }

    init(binary data: [UInt8], count: Int) throws(SceneFormatError) {
        var header = Array(data[0..<80])
        while let last = header.last, last == 0 || last == 0x20 { header.removeLast() }
        name = String(decoding: header, as: UTF8.self)
        isBinary = true
        func float(_ offset: Int) -> Float {
            Float(bitPattern: UInt32(data[offset]) | UInt32(data[offset + 1]) << 8 | UInt32(data[offset + 2]) << 16
                | UInt32(data[offset + 3]) << 24)
        }
        func vector(_ offset: Int) -> SIMD3<Float> { SIMD3(float(offset), float(offset + 4), float(offset + 8)) }
        facets = (0..<count).map { index in
            let start = 84 + index * 50
            return Facet(normal: vector(start), vertices: (vector(start + 12), vector(start + 24), vector(start + 36)),
                         attribute: UInt16(data[start + 48]) | UInt16(data[start + 49]) << 8)
        }
    }

    init(ascii data: [UInt8]) throws(SceneFormatError) {
        isBinary = false
        name = ""
        facets = []
        var reader = OBJLineReader(data)
        var normal = SIMD3<Float>.zero
        var corners: [SIMD3<Float>] = []
        while reader.nextLine() {
            guard let keyword = reader.keyword() else { continue }
            switch keyword {
            case "solid":
                name = reader.rest()
            case "facet":
                _ = reader.token() // normal
                let values = reader.numbers(upTo: 3)
                normal = values.count == 3 ? SIMD3(values[0], values[1], values[2]) : .zero
                corners = []
            case "vertex":
                let values = reader.numbers(upTo: 3)
                guard values.count == 3 else { throw .malformed("An STL vertex needs three coordinates", offset: reader.lineNumber) }
                corners.append(SIMD3(values[0], values[1], values[2]))
            case "endfacet":
                guard corners.count == 3 else { throw .malformed("An STL facet needs three vertices", offset: reader.lineNumber) }
                facets.append(Facet(normal: normal, vertices: (corners[0], corners[1], corners[2])))
            default:
                break
            }
        }
    }

    /// The file: binary with the name as its header, padded with `padding`, or ASCII.
    public func serialized(binary: Bool? = nil, padding: UInt8 = 0x20) -> [UInt8] {
        if binary ?? isBinary {
            var bytes = Array(name.utf8.prefix(80))
            bytes += Array(repeating: padding, count: 80 - bytes.count)
            func put(_ value: UInt32) { bytes += [UInt8(value & 0xFF), UInt8(value >> 8 & 0xFF), UInt8(value >> 16 & 0xFF), UInt8(value >> 24)] }
            func put(_ vector: SIMD3<Float>) { for i in 0..<3 { put(vector[i].bitPattern) } }
            put(UInt32(facets.count))
            for facet in facets {
                put(facet.normal)
                put(facet.vertices.0)
                put(facet.vertices.1)
                put(facet.vertices.2)
                bytes += [UInt8(facet.attribute & 0xFF), UInt8(facet.attribute >> 8)]
            }
            return bytes
        }
        func words(_ v: SIMD3<Float>) -> String { "\(v.x.gText) \(v.y.gText) \(v.z.gText)" }
        var text = "solid \(name)\n"
        for facet in facets {
            text += "  facet normal \(words(facet.normal))\n    outer loop\n"
            for vertex in [facet.vertices.0, facet.vertices.1, facet.vertices.2] { text += "      vertex \(words(vertex))\n" }
            text += "    endloop\n  endfacet\n"
        }
        text += "endsolid \(name)\n"
        return Array(text.utf8)
    }
}

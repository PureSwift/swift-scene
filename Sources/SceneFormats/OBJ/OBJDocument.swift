/// A Wavefront OBJ file as read, before it becomes a scene or a Model I/O asset: the vertex data, and the faces in
/// order with the group and material each was given under. `WavefrontOBJDecoder` maps it to a `Scene`, and
/// SceneModel to a `ModelAsset`, so both read OBJ the same way.
///
/// Lines, points, curves, surfaces and smoothing groups aren't kept.
public struct OBJDocument: Sendable {

    public var positions: [SIMD3<Float>] = []
    /// A position's color, when its line has exactly six values (`v x y z r g b`), as many writers add.
    public var colors: [SIMD3<Float>?] = []
    /// As written: OBJ's v runs up from the bottom.
    public var textureCoordinates: [SIMD2<Float>] = []
    public var normals: [SIMD3<Float>] = []
    /// Comment lines at the top, without the `#`, as written out by `serialized`.
    public var comments: [String] = []
    /// The material libraries named by `mtllib`, in order, as written.
    public var materialLibraries: [String] = []
    /// Objects (`o`) and groups (`g`), in order. A group started while the last has no faces renames that one.
    public var groups: [Group] = [Group(name: nil)]
    public var faces: [Face] = []

    /// An object or group: its name as written, nil before the first `o` or `g`, or for a `g` with no name.
    public struct Group: Hashable, Sendable {
        public var name: String?
        /// Whether `o` started it, rather than `g`.
        public var isObject: Bool

        public init(name: String?, isObject: Bool = false) {
            self.name = name
            self.isObject = isObject
        }
    }

    /// A face's corner: indices into the positions, texture coordinates and normals, from 0; -1 for none.
    public struct Corner: Hashable, Sendable {
        public var position: Int
        public var textureCoordinate: Int
        public var normal: Int

        public init(position: Int, textureCoordinate: Int, normal: Int) {
            self.position = position
            self.textureCoordinate = textureCoordinate
            self.normal = normal
        }
    }

    public struct Face: Hashable, Sendable {
        public var corners: [Corner]
        /// Its group's index in `groups`.
        public var group: Int
        /// The material `usemtl` last named, if any.
        public var material: String?

        public init(corners: [Corner], group: Int, material: String?) {
            self.corners = corners
            self.group = group
            self.material = material
        }
    }

    public init() {}

    /// Reads OBJ text. A bad face or index fails with `isStrict`; otherwise it's skipped.
    public init(_ data: [UInt8], isStrict: Bool = false) throws(SceneFormatError) {
        var reader = OBJLineReader(data)
        var material: String?

        func fail(_ message: String) throws(SceneFormatError) {
            if isStrict { throw .malformed(message, offset: reader.lineNumber) }
        }

        func startGroup(_ name: String?, isObject: Bool) {
            if !faces.contains(where: { $0.group == groups.count - 1 }) {
                groups[groups.count - 1] = Group(name: name, isObject: isObject)
            } else {
                groups.append(Group(name: name, isObject: isObject))
            }
        }

        while reader.nextLine() {
            guard let keyword = reader.token() else { continue }
            switch String(decoding: keyword, as: UTF8.self) {
            case "v":
                let values = reader.numbers(upTo: 7)
                guard values.count >= 3 else {
                    try fail("A vertex needs three coordinates")
                    positions.append(.zero)
                    colors.append(nil)
                    continue
                }
                positions.append(SIMD3(values[0], values[1], values[2]))
                // Seven values are a position, w and nothing else by the standard; writers put colors in six.
                colors.append(values.count == 6 ? SIMD3(values[3], values[4], values[5]) : nil)
            case "vt":
                let values = reader.numbers(upTo: 3)
                textureCoordinates.append(SIMD2(values.first ?? 0, values.count > 1 ? values[1] : 0))
            case "vn":
                let values = reader.numbers(upTo: 3)
                normals.append(values.count == 3 ? SIMD3(values[0], values[1], values[2]) : SIMD3(0, 0, 1))
            case "f", "fo":
                var corners: [Corner] = []
                var valid = true
                while let token = reader.token() {
                    guard let corner = Corner(token, positions: positions.count, textureCoordinates: textureCoordinates.count,
                                              normals: normals.count) else {
                        valid = false
                        break
                    }
                    corners.append(corner)
                }
                guard valid, corners.count >= 3 else {
                    try fail("A face with a bad vertex, or fewer than three")
                    continue
                }
                faces.append(Face(corners: corners, group: groups.count - 1, material: material))
            case "o":
                startGroup(reader.rest(), isObject: true)
            case "g":
                let name = reader.rest()
                startGroup(name.isEmpty ? nil : name, isObject: false)
            case "usemtl":
                material = reader.rest()
            case "mtllib":
                materialLibraries += reader.rest().split(separator: " ").map(String.init)
            default:
                break
            }
        }
    }

    // MARK: Writing

    /// The file. Each group is written as `g` (or `o`) and its name, then the vertex data its faces first use, then
    /// `usemtl` wherever the material changes, then its faces; with `smoothingOff`, `s off` follows each group's faces,
    /// as Model I/O writes it. Colors follow positions on their `v` lines.
    public func serialized(smoothingOff: Bool = false) -> [UInt8] {
        var text = comments.map { "# \($0)\n" }.joined()
        for library in materialLibraries { text += "mtllib \(library)\n" }
        var written = (positions: 0, textureCoordinates: 0, normals: 0)
        for (group, faces) in facesByGroup {
            let header = groups[group]
            text += (header.isObject ? "o " : "g ") + (header.name ?? "") + "\n"
            let used = (positions: faces.flatMap(\.corners).map(\.position).max().map { $0 + 1 } ?? 0,
                        textureCoordinates: faces.flatMap(\.corners).map(\.textureCoordinate).max().map { $0 + 1 } ?? 0,
                        normals: faces.flatMap(\.corners).map(\.normal).max().map { $0 + 1 } ?? 0)
            for index in written.positions..<max(used.positions, written.positions) {
                let p = positions[index]
                text += "v \(p.x.gText) \(p.y.gText) \(p.z.gText)"
                if index < colors.count, let c = colors[index] { text += " \(c.x.gText) \(c.y.gText) \(c.z.gText)" }
                text += "\n"
            }
            for index in written.normals..<max(used.normals, written.normals) {
                let n = normals[index]
                text += "vn \(n.x.gText) \(n.y.gText) \(n.z.gText)\n"
            }
            for index in written.textureCoordinates..<max(used.textureCoordinates, written.textureCoordinates) {
                let t = textureCoordinates[index]
                text += "vt \(t.x.gText) \(t.y.gText)\n"
            }
            written = (max(used.positions, written.positions), max(used.textureCoordinates, written.textureCoordinates),
                       max(used.normals, written.normals))
            var material: String??
            for face in faces {
                if material != .some(face.material) {
                    if let name = face.material { text += "usemtl \(name)\n" }
                    material = .some(face.material)
                }
                text += "f " + face.corners.map { corner in
                    let p = String(corner.position + 1)
                    switch (corner.textureCoordinate >= 0, corner.normal >= 0) {
                    case (true, true): return "\(p)/\(corner.textureCoordinate + 1)/\(corner.normal + 1)"
                    case (false, true): return "\(p)//\(corner.normal + 1)"
                    case (true, false): return "\(p)/\(corner.textureCoordinate + 1)"
                    case (false, false): return p
                    }
                }.joined(separator: " ") + "\n"
            }
            if smoothingOff { text += "s off\n" }
        }
        return Array(text.utf8)
    }

    /// The faces of each group, in group order, leaving out groups without any.
    public var facesByGroup: [(group: Int, faces: [Face])] {
        var byGroup: [Int: [Face]] = [:]
        for face in faces { byGroup[face.group, default: []].append(face) }
        return groups.indices.compactMap { index in byGroup[index].map { (index, $0) } }
    }
}

extension OBJDocument.Corner {
    /// `v`, `v/vt`, `v//vn` or `v/vt/vn`, counting from 1, or back from the latest with negative numbers.
    init?(_ token: ArraySlice<UInt8>, positions: Int, textureCoordinates: Int, normals: Int) {
        let parts = token.split(separator: UInt8(ascii: "/"), omittingEmptySubsequences: false)
        func index(_ part: Int, count: Int) -> Int?? {
            guard part < parts.count, !parts[part].isEmpty else { return .some(nil) }
            guard let value = OBJLineReader.parseInteger(parts[part]), value != 0 else { return nil }
            let index = value > 0 ? value - 1 : count + value
            return index >= 0 && index < count ? .some(index) : nil
        }
        guard parts.count <= 3, let p = index(0, count: positions), let p,
              let t = index(1, count: textureCoordinates), let n = index(2, count: normals) else { return nil }
        position = p
        textureCoordinate = t ?? -1
        normal = n ?? -1
    }
}

/// A Wavefront material library as read: each material's statements in order, keyword and the rest of the line.
/// `MTLDecoder` maps it to material descriptors, and SceneModel to Model I/O materials.
public struct MTLDocument: Sendable {

    public struct Statement: Hashable, Sendable {
        public var keyword: String
        /// The rest of the line, after the keyword.
        public var arguments: String

        public init(keyword: String, arguments: String) {
            self.keyword = keyword
            self.arguments = arguments
        }

        /// A reader over the arguments, for the decoders' number and texture parsing.
        var reader: OBJLineReader {
            var reader = OBJLineReader(Array(arguments.utf8))
            _ = reader.nextLine()
            return reader
        }

        /// The arguments as numbers, as many as parse, up to `count`.
        public func numbers(upTo count: Int) -> [Float] {
            var reader = reader
            return reader.numbers(upTo: count)
        }
    }

    public struct Material: Hashable, Sendable {
        public var name: String
        public var statements: [Statement]

        public init(name: String, statements: [Statement]) {
            self.name = name
            self.statements = statements
        }

        /// The last statement with `keyword`.
        public func statement(_ keyword: String) -> Statement? {
            statements.last { $0.keyword == keyword }
        }
    }

    /// The materials in the order defined.
    public var materials: [Material] = []

    public init(_ bytes: [UInt8]) {
        var reader = OBJLineReader(bytes)
        while reader.nextLine() {
            guard let keyword = reader.keyword() else { continue }
            let arguments = reader.rest()
            if keyword == "newmtl" {
                materials.append(Material(name: arguments, statements: []))
            } else if !materials.isEmpty {
                materials[materials.count - 1].statements.append(Statement(keyword: keyword, arguments: arguments))
            }
        }
    }

    public init(materials: [Material] = [], comments: [String] = []) {
        self.materials = materials
        self.comments = comments
    }

    /// Comment lines at the top, without the `#`.
    public var comments: [String] = []

    /// The library: each material's `newmtl` line, its statements each indented by a tab, and a blank line after it,
    /// as Model I/O writes it.
    public func serialized() -> [UInt8] {
        var text = comments.map { "# \($0)\n" }.joined()
        if !comments.isEmpty { text += "\n" }
        for material in materials {
            text += "newmtl \(material.name)\n"
            for statement in material.statements { text += "\t\(statement.keyword) \(statement.arguments)\n" }
            text += "\n"
        }
        return Array(text.utf8)
    }

    /// The material named `name`; the last of that name.
    public func material(named name: String) -> Material? {
        materials.last { $0.name == name }
    }
}

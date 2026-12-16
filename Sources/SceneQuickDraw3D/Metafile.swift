// 3DMF layouts follow Quesa's readers and writers (E3FFR_3DMF_Geometry.cpp, E3FFW_3DMFBin_Geometry.cpp).
// Copyright (c) 1999-2021, Quesa Developers. All rights reserved.
// Licensed under the BSD 3-Clause License; see LICENSE-Quesa.

import SceneFormats

/// `Q3File`'s reading and writing of 3DMF, through SceneFormats' `Metafile3D` codec.
///
/// Reading makes a QuickDraw 3D object of each object of the file it knows, with its attribute sets, shaders and
/// children; the caller holds the one reference to each object returned. Objects it doesn't know are left out here;
/// `Q3File` reads them as unknown objects, as Quesa does, and writing puts unknown objects back. Writing makes the
/// file's objects from the objects given, in binary or text.
///
/// Not carried: surface tangents, custom elements and classes not registered, mipmaps past the first level (Quesa
/// reads only that one), and view hints' renderer and mask (Quesa carries neither). A polyhedron, which Quesa
/// doesn't read or write, is its data's fields in order, with its vertices', triangles' and edges' attribute sets as
/// vertex, face and geometry attribute set lists.
///
/// A number that isn't finite is read as 1, and posts `Q3Warning.readInfiniteFloatingPointNumber`, as in Quesa.
public enum Q3Metafile {

    /// `Q3File_ReadObject` for each object of a file's bytes.
    public static func read(_ bytes: [UInt8]) throws(SceneFormatError) -> [Q3SharedObject] {
        try read(Metafile3D(bytes))
    }

    /// The objects of a parsed metafile.
    public static func read(_ metafile: Metafile3D) throws(SceneFormatError) -> [Q3SharedObject] {
        try reading { () throws(SceneFormatError) in
            var objects: [Q3SharedObject] = []
            for object in metafile.objects {
                if let read = try Reader.object(object) { objects.append(read) }
            }
            return objects
        }
    }

    /// Reads with numbers that aren't finite posting their warning.
    private static func reading<T>(_ body: () throws(SceneFormatError) -> T) throws(SceneFormatError) -> T {
        let warn: @Sendable () -> Void = { Q3ErrorManager.post(.readInfiniteFloatingPointNumber) }
        return try MetafileDataReader.$onInfiniteNumber.withValue(warn) { Result(catching: body) }.get()
    }

    /// The object a file object reads for one of the file's: as `read` makes it, or an unknown object for one it
    /// doesn't make. A group comes without its contents unless `withContents`.
    static func fileObject(_ object: MetafileObject, withContents: Bool) throws(SceneFormatError) -> Q3SharedObject {
        var object = object
        if !withContents, groupMembers(object) != nil {
            object.children = object.children.filter { !Reader.isGroupMember($0) }
        }
        let read = try reading { () throws(SceneFormatError) in try Reader.object(object) }
        return read ?? Reader.unknown(object)
    }

    /// A group's contents, or nil for an object that isn't a group.
    static func groupMembers(_ object: MetafileObject) -> [MetafileObject]? {
        guard let type = object.type.quickDraw3D, Reader.groupTypes.contains(type) else { return nil }
        return object.children.filter(Reader.isGroupMember)
    }

    /// `Q3Object_Submit` in a writing loop: a metafile of the objects.
    public static func metafile(_ objects: [Q3SharedObject], encoding: Metafile3D.Encoding = .binary(.bigEndian)) throws(SceneFormatError) -> Metafile3D {
        let writer = Writer(encoding: encoding)
        var written: [MetafileObject] = []
        for object in objects {
            if let file = try writer.object(object) { written.append(file) }
        }
        return Metafile3D(encoding: encoding, objects: written)
    }

    /// The objects as a file's bytes.
    public static func write(_ objects: [Q3SharedObject], encoding: Metafile3D.Encoding = .binary(.bigEndian)) throws(SceneFormatError) -> [UInt8] {
        try metafile(objects, encoding: encoding).encoded()
    }

    /// `Q3Object_IsWritable`: whether a metafile can hold the object, as one of QuickDraw 3D's own classes or a
    /// custom class that writes itself.
    public static func isWritable(_ object: Q3Object) -> Bool {
        guard let object = object as? Q3SharedObject else { return false }
        return ((try? Writer(encoding: .binary(.bigEndian)).object(object)) ?? nil) != nil
    }
}

// MARK: - Types

extension MetafileObjectType {
    init(_ type: Q3ObjectType) {
        self = .code(UInt32(bitPattern: type.rawValue))
    }

    var quickDraw3D: Q3ObjectType? {
        guard let code else { return nil }
        return Q3ObjectType(rawValue: Int32(bitPattern: code))
    }
}

private extension Q3AttributeType {
    /// The type of an attribute's element in a set.
    var metafileType: MetafileObjectType? {
        switch self {
        case .surfaceUV: .surfaceUV
        case .shadingUV: .shadingUV
        case .normal: .normal
        case .ambientCoefficient: .ambientCoefficient
        case .diffuseColor: .diffuseColor
        case .specularColor: .specularColor
        case .specularControl: .specularControl
        case .transparencyColor: .transparencyColor
        case .highlightState: .highlightState
        case .surfaceShader: .surfaceShaderAttribute
        case .emissiveColor: .emissiveColor
        case .metallic: .metallic
        case .solidGeometryID: .solidGeometryID
        case .surfaceTangent: nil
        }
    }
}

/// Text names of enumerated values, by the names Quesa's text reader and writer give them.
private enum Names {
    static let axis: [String: UInt32] = ["x": 0, "y": 1, "z": 2]
    static let backfacing: [String: UInt32] = ["both": 0, "culled": 1, "remove": 1, "flipped": 2, "flip": 2, "cullfront": 3, "removefront": 3]
    static let interpolation: [String: UInt32] = ["none": 0, "vertex": 1, "pixel": 2]
    static let fill: [String: UInt32] = ["filled": 0, "edges": 1, "points": 2]
    static let orientation: [String: UInt32] = ["counterclockwise": 0, "clockwise": 1]
    static let subdivision: [String: UInt32] = ["constant": 0, "worldspace": 1, "screenspace": 2]
    static let attenuation: [String: UInt32] = ["none": 0, "inverse": 1, "inversesquare": 2]
    static let fallOff: [String: UInt32] = ["none": 0, "linear": 1, "exponential": 2, "cosine": 3, "smoothcubic": 4]
    static let caps: [String: UInt32] = ["none": 0, "top": 1, "bottom": 2, "interior": 4]
    static let inclusion: [String: UInt32] = ["include": 0, "exclude": 1]
    static let pixelType: [String: UInt32] = ["rgb32": 0, "argb32": 1, "rgb16": 2, "argb16": 3, "rgb16_565": 4, "rgb24": 5]
    static let endian: [String: UInt32] = ["bigendian": 0, "littleendian": 1]
    static let boundary: [String: UInt32] = ["wrap": 0, "clamp": 1, "mirror": 2]
    static let shapeHint: [String: UInt32] = ["complex": 0, "concave": 1, "convex": 2]
    static let groupState: [String: UInt32] = [
        "none": 0, "isinline": 1, "inline": 1, "donotdraw": 2, "noboundingbox": 4, "noboundingsphere": 8, "donotpick": 16, "donotbound": 32,
    ]

    /// A value's name, for text.
    static func name(_ value: UInt32, in names: [String: UInt32], spelled spellings: [String]) -> String? {
        spellings.first { names[$0.lowercased()] == value }
    }
}

// MARK: - Payloads

/// An object's data as it is written: values in order, which become bytes or text tokens.
struct Payload {

    enum Value {
        case uint32(UInt32)
        case uint16(UInt16)
        case uint8(UInt8)
        case float(Float)
        case uint64(UInt64)
        case float64(Double)
        /// A number in binary, a name in text.
        case constant(UInt32, String?)
        case string(String)
        case raw([UInt8])
    }

    var values: [Value] = []

    mutating func uint32(_ value: UInt32) { values.append(.uint32(value)) }
    mutating func int32(_ value: Int32) { values.append(.uint32(UInt32(bitPattern: value))) }
    mutating func count(_ value: Int) { values.append(.uint32(UInt32(truncatingIfNeeded: value))) }
    mutating func float(_ value: Float) { values.append(.float(value)) }
    mutating func floats(_ values: [Float]) { for value in values { float(value) } }
    mutating func vector(_ value: SIMD3<Float>) { floats([value.x, value.y, value.z]) }
    mutating func vector(_ value: SIMD2<Float>) { floats([value.x, value.y]) }
    mutating func vector(_ value: SIMD4<Float>) { floats([value.x, value.y, value.z, value.w]) }
    mutating func boolean(_ value: Bool) { values.append(.constant(value ? 1 : 0, value ? "True" : "False")) }
    mutating func string(_ value: String) { values.append(.string(value)) }
    mutating func raw(_ value: [UInt8]) { values.append(.raw(value)) }

    mutating func constant(_ value: UInt32, _ names: [String: UInt32], _ spellings: [String]) {
        values.append(.constant(value, Names.name(value, in: names, spelled: spellings)))
    }

    /// An index as wide as a count of what it indexes needs, as a TriMesh's are.
    mutating func index(_ value: Int, below count: Int) {
        if count >= 0x10000 { values.append(.uint32(UInt32(truncatingIfNeeded: value))) }
        else if count >= 0x100 { values.append(.uint16(UInt16(truncatingIfNeeded: value))) }
        else { values.append(.uint8(UInt8(truncatingIfNeeded: value))) }
    }

    func data(_ encoding: Metafile3D.Encoding) -> MetafileObjectData {
        switch encoding {
        case .binary(let order): .binary(BinaryMetafileData(bytes: bytes(order), byteOrder: order))
        case .text: .text(tokens)
        }
    }

    private func bytes(_ order: Metafile3D.ByteOrder) -> [UInt8] {
        var bytes: [UInt8] = []
        func put<T: FixedWidthInteger>(_ value: T) {
            let ordered = order == .bigEndian ? value.bigEndian : value.littleEndian
            withUnsafeBytes(of: ordered) { bytes += $0 }
        }
        func pad() { while bytes.count % 4 != 0 { bytes.append(0) } }
        for value in values {
            switch value {
            case .uint32(let v), .constant(let v, _): put(v)
            case .uint16(let v): put(v)
            case .uint8(let v): bytes.append(v)
            case .float(let v): put(v.bitPattern)
            case .uint64(let v): put(v)
            case .float64(let v): put(v.bitPattern)
            case .string(let s):
                bytes += Array(s.utf8) + [0]
                pad()
            case .raw(let raw):
                bytes += raw
                pad()
            }
        }
        return bytes
    }

    private var tokens: [String] {
        var tokens: [String] = []
        for value in values {
            switch value {
            case .uint32(let v): tokens.append(String(v))
            case .uint16(let v): tokens.append(String(v))
            case .uint8(let v): tokens.append(String(v))
            case .float(let v): tokens.append(String(describing: v))
            case .uint64(let v): tokens.append(String(v))
            case .float64(let v): tokens.append(String(describing: v))
            case .constant(let v, let name): tokens.append(name ?? String(v))
            case .string(let s):
                var quoted = "\""
                for character in s {
                    switch character {
                    case "\"": quoted += "\\\""
                    case "\\": quoted += "\\\\"
                    case "\n": quoted += "\\n"
                    case "\t": quoted += "\\t"
                    case "\r": quoted += "\\r"
                    default: quoted.append(character)
                    }
                }
                tokens.append(quoted + "\"")
            case .raw(let raw):
                // Hexadecimal runs of up to 32 bytes.
                let digits = Array("0123456789ABCDEF")
                var start = 0
                repeat {
                    let run = raw[start ..< min(start + 32, raw.count)]
                    tokens.append("0x" + String(run.flatMap { [digits[Int($0 >> 4)], digits[Int($0 & 15)]] }))
                    start += 32
                } while start < raw.count
            }
        }
        return tokens
    }
}

// MARK: - Reading

extension Q3MetafileReader {

    /// `Q3File_GetNextObjectType` inside an object's reading: the type of the next object inside it, or `invalid`
    /// when every one has been read. A custom class's is the type its name is registered under.
    public var nextSubObjectType: Q3ObjectType {
        guard subObjectIndex < subObjects.count else { return .invalid }
        let next = subObjects[subObjectIndex].type
        if case .custom(let name) = next { return Q3ObjectHierarchy.type(named: name) ?? .invalid }
        return next.quickDraw3D ?? .invalid
    }

    /// Whether every object inside this one has been read.
    public var isAtEndOfSubObjects: Bool { subObjectIndex >= subObjects.count }

    /// `Q3File_ReadObject` inside an object's reading: the next object inside it, with a reference for the caller,
    /// or nil for one that isn't made. Throws when there's none left.
    public mutating func readSubObject() throws(Q3Error) -> Q3SharedObject? {
        guard subObjectIndex < subObjects.count else { throw .endOfContainer }
        let next = subObjects[subObjectIndex]
        subObjectIndex += 1
        do {
            return try Reader.object(next)
        } catch {
            throw .invalidMetafileObject
        }
    }

    /// `Q3File_SkipObject` inside an object's reading.
    public mutating func skipSubObject() throws(Q3Error) {
        guard subObjectIndex < subObjects.count else { throw .endOfContainer }
        subObjectIndex += 1
    }
}

private enum Reader {

    typealias Error = SceneFormatError

    static let groupTypes: Set<Q3ObjectType> = [.group, .displayGroup, .orderedDisplayGroup, .ioProxyDisplayGroup, .lightGroup, .infoGroup]

    /// Whether a group's child is one of its contents rather than its state or name.
    static func isGroupMember(_ child: MetafileObject) -> Bool {
        guard ![.displayGroupState, .displayGroupBoundingBox, .cString, .nameElement].contains(child.type) else { return false }
        // A custom element belongs to the group's set.
        guard case .custom(let name) = child.type, let type = Q3ObjectHierarchy.type(named: name) else { return true }
        return !(Q3ObjectHierarchy.classInfo(of: type)?.isElement ?? false)
    }

    /// An object of the file, or nil for one this doesn't make.
    static func object(_ object: MetafileObject) throws(Error) -> Q3SharedObject? {
        if let custom = try customObject(object) {
            try finish(custom, object)
            return custom
        }
        guard let type = object.type.quickDraw3D else { return nil }
        let shared: Q3SharedObject?
        switch type {
        case _ where groupTypes.contains(type):
            shared = try group(object, type: type)
        case .attributeSet:
            shared = try attributeSet(object)
        case .textureShader:
            shared = try textureShader(object)
        case .phongIllumination: shared = Q3IlluminationShader(.phong)
        case .lambertIllumination: shared = Q3IlluminationShader(.lambert)
        case .nullIllumination: shared = Q3IlluminationShader(.null)
        case .nondirectionalIllumination: shared = Q3IlluminationShader(.nondirectional)
        case .pixmapTexture, .mipmapTexture, .compressedPixmapTexture:
            shared = try texture(object)
        case .viewHints:
            shared = try viewHints(object)
        case .cString:
            var r = object.reader()
            shared = Q3CString(try r.string())
        case .ambientLight, .directionalLight, .pointLight, .spotLight:
            shared = try light(object, type: type)
        case .orthographicCamera, .viewPlaneCamera, .viewAngleAspectCamera:
            shared = try camera(object, type: type)
        case .matrixTransform, .scaleTransform, .translateTransform, .rotateTransform, .rotateAboutPointTransform,
             .rotateAboutAxisTransform, .quaternionTransform, .resetTransform:
            shared = Q3Transform(try transform(object, type: type))
        case .backfacingStyle, .interpolationStyle, .fillStyle, .highlightStyle, .subdivisionStyle, .orientationStyle,
             .castShadowsStyle, .receiveShadowsStyle, .pickIDStyle, .pickPartsStyle, .antiAliasStyle, .fogStyle:
            shared = try style(object, type: type)
        default:
            shared = try geometry(object, type: type)
        }
        if let shared { try finish(shared, object) }
        return shared
    }

    /// A shape's name, and the custom elements of its set.
    static func finish(_ shared: Q3SharedObject, _ object: MetafileObject) throws(Error) {
        guard let shape = shared as? Q3Shape else { return }
        if shape.name == nil { shape.name = name(in: object.children) }
        // A shape's name element is its name.
        for child in object.children where child.type != .nameElement {
            if let (type, element) = try customElement(child) { shape.shapeSet().set(element, ofType: type) }
        }
    }

    // MARK: Custom classes

    /// An object of a custom class registered as `Q3MetafileCodable`, read by its name.
    static func customObject(_ object: MetafileObject) throws(Error) -> Q3SharedObject? {
        guard case .custom(let name) = object.type, let type = Q3ObjectHierarchy.type(named: name),
              let info = Q3ObjectHierarchy.classInfo(of: type) else { return nil }
        let read: (inout Q3MetafileReader) throws(Q3Error) -> Q3SharedObject
        if let codable = info.codable {
            read = { reader throws(Q3Error) in try codable.read(from: &reader) }
        } else if let readObject = info.readObject {
            read = readObject
        } else {
            return nil
        }
        var reader = Q3MetafileReader(base: object.reader(), subObjects: object.children)
        do {
            return try read(&reader)
        } catch {
            throw .malformed("\(name): \(error)", offset: nil)
        }
    }

    /// An element of a registered custom element type, read by its name.
    static func customElement(_ object: MetafileObject) throws(Error) -> (Q3ObjectType, any Q3CustomElement)? {
        guard case .custom(let name) = object.type, let type = Q3ObjectHierarchy.type(named: name),
              let read = Q3ObjectHierarchy.classInfo(of: type)?.readElement else { return nil }
        var reader = Q3MetafileReader(base: object.reader(), subObjects: object.children)
        do {
            return (type, try read(&reader))
        } catch {
            throw .malformed("\(name): \(error)", offset: nil)
        }
    }

    // MARK: Names and sets

    static func name(in children: [MetafileObject]) -> String? {
        for child in children {
            if child.type == .nameElement {
                var r = child.reader()
                if !r.isAtEnd, let name = try? r.string() { return name }
                if let string = child.children.first(where: { $0.type == .cString }) {
                    var s = string.reader()
                    if let name = try? s.string() { return name }
                }
            } else if child.type == .attributeSet, let name = name(in: child.children) {
                return name
            }
        }
        return nil
    }

    /// An attribute set: its elements are its children.
    static func attributeSet(_ object: MetafileObject) throws(Error) -> Q3AttributeSet {
        let set = Q3AttributeSet()
        for element in object.children {
            var r = element.reader()
            switch element.type {
            case .surfaceUV: set.add(.surfaceUV(SIMD2(try r.float32(), try r.float32())))
            case .shadingUV: set.add(.shadingUV(SIMD2(try r.float32(), try r.float32())))
            case .normal: set.add(.normal(try r.vector3()))
            case .ambientCoefficient: set.add(.ambientCoefficient(try r.float32()))
            case .diffuseColor: set.add(.diffuseColor(try r.vector3()))
            case .specularColor: set.add(.specularColor(try r.vector3()))
            case .specularControl: set.add(.specularControl(try r.float32()))
            case .transparencyColor: set.add(.transparencyColor(try r.vector3()))
            case .emissiveColor: set.add(.emissiveColor(try r.vector3()))
            case .metallic: set.add(.metallic(try r.float32()))
            case .solidGeometryID: set.add(.solidGeometryID(Q3SolidGeometryID(rawValue: try r.int32())))
            case .highlightState: set.add(.highlightState(try r.boolean()))
            case .surfaceShaderAttribute:
                if let shader = try element.children.first(where: { $0.type == .textureShader }).map(textureShader) {
                    set.add(.surfaceShader(shader))
                    shader.dispose()
                }
            case .textureShader:
                let shader = try textureShader(element)
                set.add(.surfaceShader(shader))
                shader.dispose()
            default:
                if let (type, custom) = try customElement(element) { set.set(custom, ofType: type) }
            }
        }
        return set
    }

    /// The first set among the children of a type, or the first attribute set among a child's children.
    static func childSet(_ object: MetafileObject, _ type: MetafileObjectType = .attributeSet) throws(Error) -> Q3AttributeSet? {
        guard let child = object.children.first(where: { $0.type == type }) else { return nil }
        if type == .attributeSet { return try attributeSet(child) }
        return try child.children.first(where: { $0.type == .attributeSet }).map(attributeSet)
    }

    /// An attribute set list's sets, `count` of them; an index list says which slots its sets fill.
    static func attributeSetList(_ type: MetafileObjectType, in object: MetafileObject, count expected: Int) throws(Error) -> [Q3AttributeSet?] {
        guard let list = object.children.first(where: { $0.type == type }) else { return [] }
        var r = list.reader()
        let count = Int(try r.uint32())
        guard count > 0, count < 1 << 24 else { return [] }
        let exclude = try r.enumerated(Names.inclusion) == 1
        let indexCount = Int(try r.uint32())
        guard indexCount <= count else { throw .malformed("\(indexCount) indices for \(count) attribute sets", offset: nil) }
        var indices: [Int] = []
        for _ in 0..<indexCount { indices.append(Int(try r.uint32())) }
        let slots: [Int]
        if (exclude && indexCount == 0) || (!exclude && indexCount == count) {
            slots = Array(0..<count)
        } else if exclude {
            let skipped = Set(indices)
            slots = (0..<count).filter { !skipped.contains($0) }
        } else {
            slots = indices
        }
        var sets = [Q3AttributeSet?](repeating: nil, count: max(count, expected))
        for (slot, set) in zip(slots, list.children.filter { $0.type == .attributeSet }) where slot < sets.count {
            sets[slot] = try attributeSet(set)
        }
        return Array(sets.prefix(expected))
    }

    // MARK: Groups

    static func group(_ object: MetafileObject, type: Q3ObjectType) throws(Error) -> Q3Group {
        let group: Q3Group
        switch type {
        case .displayGroup: group = Q3DisplayGroup()
        case .ioProxyDisplayGroup: group = Q3IOProxyDisplayGroup()
        case .orderedDisplayGroup: group = Q3OrderedDisplayGroup()
        case .lightGroup: group = Q3LightGroup()
        case .infoGroup: group = Q3InfoGroup()
        default: group = Q3Group()
        }
        for child in object.children {
            switch child.type {
            case .displayGroupState:
                var r = child.reader()
                let mask = try r.enumerated(Names.groupState)
                (group as? Q3DisplayGroup)?.state = Writer.groupState(mask: mask)
            case .displayGroupBoundingBox:
                var r = child.reader()
                (group as? Q3DisplayGroup)?.boundingBox = try boundingBox(&r)
            case .cString:
                var r = child.reader()
                (group as? Q3InfoGroup)?.add(try r.string())
            case .nameElement:
                break
            default:
                guard let member = try Self.object(child) else { continue }
                _ = try? group.add(member)
                member.dispose()
            }
        }
        return group
    }

    /// View hints, as Quesa reads them: a camera, lights in a group or loose, an attribute set, a clear colour
    /// (which sets clearing with it) and dimensions. A renderer isn't read, as Quesa doesn't, so the interactive one
    /// stays.
    static func viewHints(_ object: MetafileObject) throws(Error) -> Q3ViewHints {
        let hints = Q3ViewHints()
        for child in object.children {
            var r = child.reader()
            switch child.type {
            case .imageClearColor:
                let argb = try r.floats(4)
                hints.clearImageMethod = .withColor
                hints.clearImageColor = Q3ColorARGB(a: argb[0], r: argb[1], g: argb[2], b: argb[3])
            case .imageDimensions:
                hints.isDimensionsValid = true
                hints.width = try r.uint32()
                hints.height = try r.uint32()
            default:
                guard let read = try Self.object(child) else { continue }
                defer { read.dispose() }
                switch read {
                case let camera as Q3Camera: hints.camera = camera
                case let group as Q3LightGroup: hints.lightGroup = group
                case let light as Q3Light:
                    if hints.lightGroup == nil {
                        let group = Q3LightGroup()
                        hints.lightGroup = group
                        group.dispose()
                    }
                    _ = try? hints.lightGroup?.add(light)
                case let set as Q3AttributeSet: hints.attributeSet = set
                default: break
                }
            }
        }
        return hints
    }

    /// An object this doesn't make, as Quesa's readers keep one: a binary object's type and data, or a text
    /// object's class name and values.
    static func unknown(_ object: MetafileObject) -> Q3Unknown {
        switch object.data {
        case .binary(let data):
            let code = object.type.code.map { Q3ObjectType(rawValue: Int32(bitPattern: $0)) } ?? .invalid
            let typeString: String? = if case .custom(let name) = object.type { name } else { nil }
            return Q3UnknownBinary(objectType: code, typeString: typeString, contents: Array(data.bytes),
                                   byteOrder: data.byteOrder == .bigEndian ? .big : .little)
        case .text(let tokens):
            return Q3UnknownText(objectName: object.type.className ?? object.type.description,
                                 contents: tokens.joined(separator: " "))
        }
    }

    static func boundingBox(_ r: inout MetafileDataReader) throws(Error) -> Q3BoundingBox {
        let min = try r.vector3(), max = try r.vector3()
        let isEmpty = r.isAtEnd ? false : try r.boolean()
        return Q3BoundingBox(min: min, max: max, isEmpty: isEmpty)
    }

    // MARK: Shaders and textures

    static func textureShader(_ object: MetafileObject) throws(Error) -> Q3TextureShader {
        let types: [MetafileObjectType] = [.pixmapTexture, .mipmapTexture, .compressedPixmapTexture]
        let texture = try object.children.first { types.contains($0.type) }.map(Self.texture)
            ?? Q3PixmapTexture(Q3StoragePixmap(image: [255, 255, 255, 255], width: 1, height: 1, rowBytes: 4, pixelType: .argb32))
        let shader = Q3TextureShader(texture: texture)
        texture.dispose()
        if let boundaries = object.children.first(where: { $0.type == .shader }) {
            var b = boundaries.reader()
            if !b.isAtEnd { shader.uBoundary = Q3ShaderUVBoundary(rawValue: try b.enumerated(Names.boundary)) ?? .wrap }
            if !b.isAtEnd { shader.vBoundary = Q3ShaderUVBoundary(rawValue: try b.enumerated(Names.boundary)) ?? .wrap }
        }
        if let transform = object.children.first(where: { $0.type == .shaderUVTransform }) {
            var t = transform.reader()
            let m = try t.floats(9)
            shader.uvTransform = Q3Matrix3x3(rows: [SIMD3(m[0], m[1], m[2]), SIMD3(m[3], m[4], m[5]), SIMD3(m[6], m[7], m[8])])
        }
        return shader
    }

    static func texture(_ object: MetafileObject) throws(Error) -> Q3Texture {
        var r = object.reader()
        if object.type == .mipmapTexture {
            // The first level only, as Quesa reads it.
            let useMipmapping = try r.boolean()
            let pixelType = try Self.pixelType(&r)
            let bitOrder = Q3Endian(rawValue: try r.enumerated(Names.endian)) ?? .big
            let byteOrder = Q3Endian(rawValue: try r.enumerated(Names.endian)) ?? .big
            let width = Int(try r.uint32()), height = Int(try r.uint32()), rowBytes = Int(try r.uint32())
            _ = try r.uint32() // Offset.
            try checkImage(width: width, height: height, rowBytes: rowBytes, bytesPerPixel: pixelType.bytesPerPixel)
            let image = try r.rawBytes(rowBytes * height)
            return Q3MipmapTexture(image: image, useMipmapping: useMipmapping, pixelType: pixelType, bitOrder: bitOrder,
                                   byteOrder: byteOrder, mipmaps: [.init(width: width, height: height, rowBytes: rowBytes, offset: 0)])
        }
        if object.type == .compressedPixmapTexture { return try compressedTexture(&r) }
        return Q3PixmapTexture(try pixmap(&r))
    }

    /// A compressed pixmap: the sizes and layout, then the image description and the compressed image.
    static func compressedTexture(_ r: inout MetafileDataReader) throws(Error) -> Q3CompressedPixmapTexture {
        let descriptionSize = Int(try r.uint32())
        let byteOrder = Q3Endian(rawValue: try r.enumerated(Names.endian)) ?? .big
        let imageSize = Int(try r.uint32())
        let makesMipmaps = try r.boolean()
        let width = Int(try r.uint32()), height = Int(try r.uint32())
        _ = try r.uint32() // Pixel size, which the type implies.
        let type = try pixelType(&r)
        guard descriptionSize < 1 << 20, imageSize < 1 << 28 else {
            throw .malformed("A compressed image of \(imageSize) bytes", offset: nil)
        }
        let description = Q3MemoryStorage(try r.rawBytes(descriptionSize))
        let image = Q3MemoryStorage(try r.rawBytes(imageSize))
        defer {
            description.dispose()
            image.dispose()
        }
        return Q3CompressedPixmapTexture(Q3CompressedPixmap(width: width, height: height, pixelType: type,
                                                            makesMipmaps: makesMipmaps, imageDescriptionByteOrder: byteOrder),
                                         image: image, imageDescription: description)
    }

    static func pixelType(_ r: inout MetafileDataReader) throws(Error) -> Q3PixelType {
        let value = try r.enumerated(Names.pixelType)
        guard let type = Q3PixelType(rawValue: value) else { throw .unsupported("Pixel type \(value)") }
        return type
    }

    static func checkImage(width: Int, height: Int, rowBytes: Int, bytesPerPixel: Int) throws(Error) {
        guard width > 0, height > 0, rowBytes >= (width * bytesPerPixel), rowBytes * height < 1 << 28 else {
            throw .malformed("A \(width)×\(height) image with \(rowBytes) bytes a row", offset: nil)
        }
    }

    /// A pixmap: width, height, row bytes, pixel size, pixel type, bit order, byte order, then its rows.
    static func pixmap(_ r: inout MetafileDataReader) throws(Error) -> Q3StoragePixmap {
        let width = Int(try r.uint32()), height = Int(try r.uint32()), rowBytes = Int(try r.uint32())
        _ = try r.uint32() // Pixel size, which the type implies.
        let type = try pixelType(&r)
        let bitOrder = Q3Endian(rawValue: try r.enumerated(Names.endian)) ?? .big
        let byteOrder = Q3Endian(rawValue: try r.enumerated(Names.endian)) ?? .big
        try checkImage(width: width, height: height, rowBytes: rowBytes, bytesPerPixel: type.bytesPerPixel)
        return Q3StoragePixmap(image: try r.rawBytes(rowBytes * height), width: width, height: height, rowBytes: rowBytes,
                               pixelType: type, bitOrder: bitOrder, byteOrder: byteOrder)
    }

    // MARK: Lights and cameras

    static func light(_ object: MetafileObject, type: Q3ObjectType) throws(Error) -> Q3Light {
        var r = object.reader()
        var location = Q3Point3D.zero, direction = Q3Vector3D(0, 0, -1), castsShadows = true
        var attenuation = Q3AttenuationType.none, fallOff = Q3FallOffType.none
        var hot: Float = 0, outer: Float = .pi / 4
        func readAttenuation() throws(Error) {
            if !r.isAtEnd { attenuation = Q3AttenuationType(rawValue: try r.enumerated(Names.attenuation)) ?? .none }
        }
        func readShadows() throws(Error) { if !r.isAtEnd { castsShadows = try r.boolean() } }
        let kind: Q3Light.Kind
        switch type {
        case .directionalLight:
            if !r.isAtEnd { direction = try r.vector3() }
            try readShadows()
            kind = .directional(direction: direction, castsShadows: castsShadows)
        case .pointLight:
            if !r.isAtEnd { location = try r.vector3() }
            try readAttenuation()
            try readShadows()
            kind = .point(location: location, attenuation: attenuation, castsShadows: castsShadows)
        case .spotLight:
            if !r.isAtEnd { location = try r.vector3() }
            if !r.isAtEnd { direction = try r.vector3() }
            try readShadows()
            try readAttenuation()
            if !r.isAtEnd { hot = try r.float32() }
            if !r.isAtEnd { outer = try r.float32() }
            if !r.isAtEnd { fallOff = Q3FallOffType(rawValue: try r.enumerated(Names.fallOff)) ?? .none }
            kind = .spot(location: location, direction: direction, hotAngle: hot, outerAngle: outer, fallOff: fallOff,
                         attenuation: attenuation, castsShadows: castsShadows)
        default:
            kind = .ambient
        }
        var data = Q3LightData()
        if let lightData = object.children.first(where: { $0.type == .lightData }) {
            var d = lightData.reader()
            data.isOn = try d.boolean()
            if !d.isAtEnd { data.brightness = try d.float32() }
            if !d.isAtEnd { data.color = try d.vector3() }
        }
        return Q3Light(kind, data: data)
    }

    static func camera(_ object: MetafileObject, type: Q3ObjectType) throws(Error) -> Q3Camera {
        var r = object.reader()
        let projection: Q3Camera.Projection
        switch type {
        case .orthographicCamera:
            projection = .orthographic(left: try r.float32(), top: try r.float32(), right: try r.float32(), bottom: try r.float32())
        case .viewPlaneCamera:
            projection = .viewPlane(viewPlane: try r.float32(), halfWidthAtViewPlane: try r.float32(), halfHeightAtViewPlane: try r.float32(),
                                    centerXOnViewPlane: try r.float32(), centerYOnViewPlane: try r.float32())
        default:
            let fov = try r.float32()
            projection = .viewAngleAspect(fov: fov, aspectRatioXToY: r.isAtEnd ? 1 : try r.float32())
        }
        var data = Q3CameraData(placement: Q3CameraPlacement(cameraLocation: Q3Point3D(0, 0, 10)), range: Q3CameraRange(hither: 0.1, yon: 100))
        for child in object.children {
            var c = child.reader()
            switch child.type {
            case .cameraPlacement:
                data.placement = Q3CameraPlacement(cameraLocation: try c.vector3(), pointOfInterest: try c.vector3(), upVector: try c.vector3())
            case .cameraRange:
                data.range = Q3CameraRange(hither: try c.float32(), yon: try c.float32())
            case .cameraViewPort:
                data.viewPort = Q3CameraViewPort(origin: SIMD2(try c.float32(), try c.float32()), width: try c.float32(), height: try c.float32())
            default:
                break
            }
        }
        return Q3Camera(data: data, projection: projection)
    }

    // MARK: Transforms and styles

    static func axis(_ r: inout MetafileDataReader) throws(Error) -> Q3Axis {
        switch try r.enumerated(Names.axis) {
        case 0: .x
        case 1: .y
        default: .z
        }
    }

    static func transform(_ object: MetafileObject, type: Q3ObjectType) throws(Error) -> Q3Transform.Value {
        var r = object.reader()
        switch type {
        case .matrixTransform:
            return .matrix(Q3Matrix4x4(elements: try r.floats(16)))
        case .scaleTransform:
            return .scale(try r.vector3())
        case .translateTransform:
            return .translate(try r.vector3())
        case .rotateTransform:
            let axis = try axis(&r)
            return .rotate(axis: axis, radians: try r.float32())
        case .rotateAboutPointTransform:
            let axis = try axis(&r)
            let radians = try r.float32()
            return .rotateAboutPoint(axis: axis, radians: radians, about: try r.vector3())
        case .rotateAboutAxisTransform:
            let origin = try r.vector3(), orientation = try r.vector3()
            return .rotateAboutAxis(origin: origin, orientation: orientation, radians: try r.float32())
        case .quaternionTransform:
            return .quaternion(Q3Quaternion(w: try r.float32(), x: try r.float32(), y: try r.float32(), z: try r.float32()))
        default:
            return .reset
        }
    }

    static func style(_ object: MetafileObject, type: Q3ObjectType) throws(Error) -> Q3Style {
        var r = object.reader()
        let value: Q3Style.Value
        switch type {
        case .backfacingStyle:
            value = .backfacing(Q3BackfacingStyle(rawValue: try r.enumerated(Names.backfacing)) ?? .both)
        case .interpolationStyle:
            value = .interpolation(Q3InterpolationStyle(rawValue: try r.enumerated(Names.interpolation)) ?? .vertex)
        case .fillStyle:
            value = .fill(Q3FillStyle(rawValue: try r.enumerated(Names.fill)) ?? .filled)
        case .orientationStyle:
            value = .orientation(Q3OrientationStyle(rawValue: try r.enumerated(Names.orientation)) ?? .counterClockwise)
        case .subdivisionStyle:
            let method = Q3SubdivisionStyle.Method(rawValue: try r.enumerated(Names.subdivision)) ?? .screenSpace
            let c1 = try r.float32()
            value = .subdivision(Q3SubdivisionStyle(method: method, c1: c1, c2: r.isAtEnd ? c1 : try r.float32()))
        case .castShadowsStyle:
            value = .castShadows(try r.boolean())
        case .receiveShadowsStyle:
            value = .receiveShadows(try r.boolean())
        case .pickIDStyle:
            value = .pickID(try r.uint32())
        case .pickPartsStyle:
            value = .pickParts(try r.uint32())
        case .antiAliasStyle:
            let isOn = try r.boolean()
            value = .antiAlias(Q3AntiAliasStyle(isOn: isOn, mode: try r.uint32(), quality: try r.float32()))
        case .fogStyle:
            let isOn = try r.boolean()
            let mode = Q3FogStyle.Mode(rawValue: try r.uint32()) ?? .linear
            let start = try r.float32(), end = try r.float32(), density = try r.float32()
            let color = Q3ColorARGB(a: try r.float32(), r: try r.float32(), g: try r.float32(), b: try r.float32())
            value = .fog(Q3FogStyle(isOn: isOn, mode: mode, fogStart: start, fogEnd: end, density: density, color: color))
        default:
            // A highlight style's set is its child.
            let set = try childSet(object)
            let style = Q3Style(.highlight(set))
            set?.dispose()
            return style
        }
        return Q3Style(value)
    }

    // MARK: Geometry

    /// Makes a geometry of the data and its own attribute set, then lets go of the read sets, which it holds.
    static func make<Data: Q3GeometryData>(_ data: Data, _ object: MetafileObject) throws(Error) -> Q3Geometry {
        let set = try childSet(object)
        let geometry = Q3GeometryObject(data, attributeSet: set)
        set?.dispose()
        for object in data.heldObjects { object.dispose() }
        return geometry
    }

    static func vertices(_ points: [Q3Point3D], _ object: MetafileObject) throws(Error) -> [Q3Vertex3D] {
        let sets = try attributeSetList(.vertexAttributeSetList, in: object, count: points.count)
        return points.enumerated().map { i, point in Q3Vertex3D(point, attributeSet: i < sets.count ? sets[i] : nil) }
    }

    static func points(_ count: Int, _ r: inout MetafileDataReader) throws(Error) -> [Q3Point3D] {
        guard count < 1 << 24 else { throw .malformed("\(count) points", offset: nil) }
        var points: [Q3Point3D] = []
        points.reserveCapacity(count)
        for _ in 0..<count { points.append(try r.vector3()) }
        return points
    }

    static func rationalPoints(_ count: Int, _ r: inout MetafileDataReader) throws(Error) -> [Q3RationalPoint4D] {
        guard count < 1 << 20 else { throw .malformed("\(count) control points", offset: nil) }
        var points: [Q3RationalPoint4D] = []
        for _ in 0..<count { points.append(SIMD4(try r.float32(), try r.float32(), try r.float32(), try r.float32())) }
        return points
    }

    /// A NURB patch's TrimLoop children, each of NURBCurve2D curves: order, count, the points (u, v, w), then the knots.
    static func trimLoops(_ object: MetafileObject) throws(Error) -> [[Q3NURBPatchTrimCurve]] {
        var loops: [[Q3NURBPatchTrimCurve]] = []
        for loop in object.children where loop.type == .trimLoop {
            var curves: [Q3NURBPatchTrimCurve] = []
            for child in loop.children where child.type == .nurbCurve2D {
                var r = child.reader()
                let order = Int(try r.uint32()), count = Int(try r.uint32())
                guard order < 64, count < 1 << 20 else { throw .malformed("A trim curve of \(count) points", offset: nil) }
                var points: [Q3RationalPoint3D] = []
                for _ in 0..<count { points.append(try r.vector3()) }
                curves.append(Q3NURBPatchTrimCurve(order: order, controlPoints: points, knots: try r.floats(count + order)))
            }
            if !curves.isEmpty { loops.append(curves) }
        }
        return loops
    }

    static func capSet(_ object: MetafileObject, _ type: MetafileObjectType) throws(Error) -> Q3AttributeSet? {
        try childSet(object, type)
    }

    static func caps(_ object: MetafileObject) throws(Error) -> Q3EndCaps {
        guard let caps = object.children.first(where: { $0.type == .caps }) else { return [] }
        var r = caps.reader()
        return Q3EndCaps(rawValue: try r.enumerated(Names.caps))
    }

    /// A quadric's orientation (but a disk's), radii and origin, a torus's ratio, then the parameter ranges, which a
    /// writer may leave out.
    static func quadric(_ r: inout MetafileDataReader, orientation: Bool, ratio: Bool = false)
        throws(Error) -> (origin: Q3Point3D, orientation: Q3Vector3D, major: Q3Vector3D, minor: Q3Vector3D, ratio: Float, ranges: [Float])? {
        guard !r.isAtEnd else { return nil }
        let axis = orientation ? try r.vector3() : .zero
        let major = try r.vector3(), minor = try r.vector3(), origin = try r.vector3()
        let torusRatio: Float = ratio && !r.isAtEnd ? try r.float32() : 1
        var ranges: [Float] = [0, 1, 0, 1]
        for i in 0..<4 where !r.isAtEnd { ranges[i] = try r.float32() }
        return (origin, axis, major, minor, torusRatio, ranges)
    }

    static func geometry(_ object: MetafileObject, type: Q3ObjectType) throws(Error) -> Q3SharedObject? {
        var r = object.reader()
        switch type {
        case .point:
            return try make(Q3PointData(point: try r.vector3()), object)
        case .line:
            let v = try vertices(try points(2, &r), object)
            return try make(Q3LineData(v[0], v[1]), object)
        case .polyLine:
            let count = Int(try r.uint32())
            let v = try vertices(try points(count, &r), object)
            let segments = try attributeSetList(.geometryAttributeSetList, in: object, count: max(count - 1, 0))
            return try make(Q3PolyLineData(vertices: v, segmentAttributeSets: segments), object)
        case .triangle:
            let v = try vertices(try points(3, &r), object)
            return try make(Q3TriangleData(v[0], v[1], v[2]), object)
        case .polygon:
            let count = Int(try r.uint32())
            return try make(Q3PolygonData(vertices: try vertices(try points(count, &r), object)), object)
        case .generalPolygon:
            let contourCount = Int(try r.uint32())
            guard contourCount < 1 << 16 else { throw .malformed("A polygon of \(contourCount) contours", offset: nil) }
            var counts: [Int] = [], all: [Q3Point3D] = []
            for _ in 0..<contourCount {
                let count = Int(try r.uint32())
                counts.append(count)
                all += try points(count, &r)
            }
            let flat = try vertices(all, object)
            var contours: [[Q3Vertex3D]] = [], start = 0
            for count in counts {
                contours.append(Array(flat[start ..< start + count]))
                start += count
            }
            var hint = Q3GeneralPolygonShapeHint.complex
            if let hintObject = object.children.first(where: { $0.type == .generalPolygonHint }) {
                var h = hintObject.reader()
                hint = Q3GeneralPolygonShapeHint(rawValue: try h.enumerated(Names.shapeHint)) ?? .complex
            }
            return try make(Q3GeneralPolygonData(contours: contours, shapeHint: hint), object)
        case .box:
            var data = Q3BoxData()
            if !r.isAtEnd {
                data.orientation = try r.vector3()
                data.majorAxis = try r.vector3()
                data.minorAxis = try r.vector3()
                data.origin = try r.vector3()
            }
            let faces = try attributeSetList(.faceAttributeSetList, in: object, count: 6)
            data.faceAttributeSets = faces.contains { $0 != nil } ? faces : []
            return try make(data, object)
        case .triGrid:
            let rows = Int(try r.uint32()), columns = Int(try r.uint32())
            guard rows * columns < 1 << 24 else { throw .malformed("A \(rows)×\(columns) TriGrid", offset: nil) }
            let v = try vertices(try points(rows * columns, &r), object)
            let facets = try attributeSetList(.faceAttributeSetList, in: object, count: 2 * max(rows - 1, 0) * max(columns - 1, 0))
            return try make(Q3TriGridData(numRows: rows, numColumns: columns, vertices: v,
                                          facetAttributeSets: facets.contains { $0 != nil } ? facets : []), object)
        case .triMesh:
            return try make(try triMesh(object), object)
        case .mesh:
            return try make(try mesh(object), object)
        case .polyhedron:
            return try make(try polyhedron(object), object)
        case .ellipse:
            var data = Q3EllipseData()
            if !r.isAtEnd {
                data.majorRadius = try r.vector3()
                data.minorRadius = try r.vector3()
                data.origin = try r.vector3()
                if !r.isAtEnd { data.uMin = try r.float32() }
                if !r.isAtEnd { data.uMax = try r.float32() }
            }
            return try make(data, object)
        case .disk:
            var data = Q3DiskData()
            if let q = try quadric(&r, orientation: false) {
                (data.origin, data.majorRadius, data.minorRadius) = (q.origin, q.major, q.minor)
                (data.uMin, data.uMax, data.vMin, data.vMax) = (q.ranges[0], q.ranges[1], q.ranges[2], q.ranges[3])
            }
            return try make(data, object)
        case .ellipsoid:
            var data = Q3EllipsoidData()
            if let q = try quadric(&r, orientation: true) {
                (data.origin, data.orientation, data.majorRadius, data.minorRadius) = (q.origin, q.orientation, q.major, q.minor)
                (data.uMin, data.uMax, data.vMin, data.vMax) = (q.ranges[0], q.ranges[1], q.ranges[2], q.ranges[3])
            }
            data.caps = try caps(object)
            data.interiorAttributeSet = try capSet(object, .interiorCapAttributeSet)
            return try make(data, object)
        case .cone:
            var data = Q3ConeData()
            if let q = try quadric(&r, orientation: true) {
                (data.origin, data.orientation, data.majorRadius, data.minorRadius) = (q.origin, q.orientation, q.major, q.minor)
                (data.uMin, data.uMax, data.vMin, data.vMax) = (q.ranges[0], q.ranges[1], q.ranges[2], q.ranges[3])
            }
            data.caps = try caps(object)
            data.interiorAttributeSet = try capSet(object, .interiorCapAttributeSet)
            data.faceAttributeSet = try capSet(object, .faceCapAttributeSet)
            data.bottomAttributeSet = try capSet(object, .bottomCapAttributeSet)
            return try make(data, object)
        case .cylinder:
            var data = Q3CylinderData()
            if let q = try quadric(&r, orientation: true) {
                (data.origin, data.orientation, data.majorRadius, data.minorRadius) = (q.origin, q.orientation, q.major, q.minor)
                (data.uMin, data.uMax, data.vMin, data.vMax) = (q.ranges[0], q.ranges[1], q.ranges[2], q.ranges[3])
            }
            data.caps = try caps(object)
            data.interiorAttributeSet = try capSet(object, .interiorCapAttributeSet)
            data.topAttributeSet = try capSet(object, .topCapAttributeSet)
            data.faceAttributeSet = try capSet(object, .faceCapAttributeSet)
            data.bottomAttributeSet = try capSet(object, .bottomCapAttributeSet)
            return try make(data, object)
        case .torus:
            var data = Q3TorusData()
            if let q = try quadric(&r, orientation: true, ratio: true) {
                (data.origin, data.orientation, data.majorRadius, data.minorRadius, data.ratio) = (q.origin, q.orientation, q.major, q.minor, q.ratio)
                (data.uMin, data.uMax, data.vMin, data.vMax) = (q.ranges[0], q.ranges[1], q.ranges[2], q.ranges[3])
            }
            data.caps = try caps(object)
            data.interiorAttributeSet = try capSet(object, .interiorCapAttributeSet)
            return try make(data, object)
        case .nurbCurve:
            let order = Int(try r.uint32()), count = Int(try r.uint32())
            guard order < 64 else { throw .malformed("A NURB curve of order \(order)", offset: nil) }
            let points = try rationalPoints(count, &r)
            return try make(Q3NURBCurveData(order: order, controlPoints: points, knots: try r.floats(count + order)), object)
        case .nurbPatch:
            let uOrder = Int(try r.uint32()), vOrder = Int(try r.uint32())
            let rows = Int(try r.uint32()), columns = Int(try r.uint32())
            guard uOrder < 64, vOrder < 64 else { throw .malformed("A NURB patch of order \(uOrder), \(vOrder)", offset: nil) }
            let points = try rationalPoints(rows * columns, &r)
            let uKnots = try r.floats(columns + uOrder), vKnots = try r.floats(rows + vOrder)
            return try make(Q3NURBPatchData(uOrder: uOrder, vOrder: vOrder, numRows: rows, numColumns: columns,
                                            controlPoints: points, uKnots: uKnots, vKnots: vKnots,
                                            trimLoops: try trimLoops(object)), object)
        case .marker:
            let location = try r.vector3()
            let x = Int(try r.int32()), y = Int(try r.int32())
            let width = Int(try r.uint32()), height = Int(try r.uint32()), rowBytes = Int(try r.uint32())
            let bitOrder = Q3Endian(rawValue: try r.enumerated(Names.endian)) ?? .big
            guard width > 0, height > 0, rowBytes * 8 >= width, rowBytes * height < 1 << 28 else {
                throw .malformed("A \(width)×\(height) bitmap", offset: nil)
            }
            let bitmap = Q3Bitmap(image: try r.rawBytes(rowBytes * height), width: width, height: height, rowBytes: rowBytes, bitOrder: bitOrder)
            return try make(Q3MarkerData(location: location, xOffset: x, yOffset: y, bitmap: bitmap), object)
        case .pixmapMarker:
            let position = try r.vector3()
            let x = Int(try r.int32()), y = Int(try r.int32())
            return try make(Q3PixmapMarkerData(position: position, xOffset: x, yOffset: y, pixmap: try pixmap(&r)), object)
        default:
            return nil
        }
    }

    /// A TriMesh: counts, triangles, edges, points and bounds, then its attribute arrays as children.
    static func triMesh(_ object: MetafileObject) throws(Error) -> Q3TriMeshData {
        var r = object.reader()
        let triangleCount = Int(try r.uint32())
        _ = try r.uint32() // Triangle attribute types, which the arrays say.
        let edgeCount = Int(try r.uint32())
        _ = try r.uint32()
        let pointCount = Int(try r.uint32())
        _ = try r.uint32()
        guard triangleCount < 1 << 26, pointCount < 1 << 26, edgeCount < 1 << 26 else {
            throw .malformed("A TriMesh of \(triangleCount) triangles and \(pointCount) points", offset: nil)
        }
        // An index as stored, in as many bytes as the count needs; a UInt32, which on 32-bit machines an Int
        // can't hold every value of.
        func storedIndex(below count: Int) throws(Error) -> UInt32 {
            if count >= 0x10000 { return try r.uint32() }
            if count >= 0x100 { return UInt32(try r.uint16()) }
            return UInt32(try r.uint8())
        }
        func index(below count: Int) throws(Error) -> Int {
            Int(truncatingIfNeeded: try storedIndex(below: count))
        }
        var triangles: [SIMD3<Int>] = []
        for _ in 0..<triangleCount {
            triangles.append(SIMD3(try index(below: pointCount), try index(below: pointCount), try index(below: pointCount)))
        }
        var edges: [Q3TriMeshEdge] = []
        // kQ3ArrayIndexNULL, every bit of the index set, for an edge without a triangle on that side.
        let none: UInt32 = triangleCount >= 0x10000 ? 0xFFFF_FFFF : triangleCount >= 0x100 ? 0xFFFF : 0xFF
        func triangle() throws(Error) -> Int {
            let i = try storedIndex(below: triangleCount)
            return i == none ? -1 : Int(truncatingIfNeeded: i)
        }
        for _ in 0..<edgeCount {
            let points = SIMD2(try index(below: pointCount), try index(below: pointCount))
            let a = try triangle(), b = try triangle()
            edges.append(Q3TriMeshEdge(pointIndices: points, triangleIndices: SIMD2(a, b)))
        }
        let points = try Self.points(pointCount, &r)
        let bBox = r.isAtEnd ? nil : try boundingBox(&r)
        var arrays: [[Q3TriMeshAttributeData]] = [[], [], []]
        for child in object.children where child.type == .attributeArray {
            var a = child.reader()
            let typeValue = try a.int32()
            _ = try a.uint32()
            let which = Int(try a.uint32())
            _ = try a.uint32() // Its position among the arrays.
            let hasUseArray = try a.uint32() != 0
            let counts = [triangleCount, edgeCount, pointCount]
            guard which < 3 else { throw .malformed("Attribute array for \(which)", offset: nil) }
            let count = counts[which]
            var used: [Bool]?
            if hasUseArray {
                var flags: [Bool] = []
                for _ in 0..<count { flags.append(try a.int8() != 0) }
                used = flags
            }
            guard let type = Q3AttributeType(rawValue: typeValue), let values = try attributeValues(type, count: count, &a) else { continue }
            arrays[which].append(Q3TriMeshAttributeData(attributeType: type, values: values, isUsed: used))
        }
        let data = Q3TriMeshData(triangles: triangles, triangleAttributeTypes: arrays[0], edges: edges, edgeAttributeTypes: arrays[1],
                                 points: points, vertexAttributeTypes: arrays[2], bBox: bBox)
        do {
            return try data.validated()
        } catch {
            throw .malformed("A TriMesh's triangle or edge past its \(pointCount) points", offset: nil)
        }
    }

    /// A TriMesh array's values, or nil for a type it can't hold.
    static func attributeValues(_ type: Q3AttributeType, count: Int, _ r: inout MetafileDataReader) throws(Error) -> [Q3Attribute]? {
        var values: [Q3Attribute] = []
        values.reserveCapacity(count)
        for _ in 0..<count {
            switch type {
            case .surfaceUV: values.append(.surfaceUV(SIMD2(try r.float32(), try r.float32())))
            case .shadingUV: values.append(.shadingUV(SIMD2(try r.float32(), try r.float32())))
            case .normal: values.append(.normal(try r.vector3()))
            case .ambientCoefficient: values.append(.ambientCoefficient(try r.float32()))
            case .diffuseColor: values.append(.diffuseColor(try r.vector3()))
            case .specularColor: values.append(.specularColor(try r.vector3()))
            case .specularControl: values.append(.specularControl(try r.float32()))
            case .transparencyColor: values.append(.transparencyColor(try r.vector3()))
            case .surfaceTangent: values.append(.surfaceTangent(Q3Tangent2D(uTangent: try r.vector3(), vTangent: try r.vector3())))
            case .highlightState: values.append(.highlightState(try r.uint32() != 0))
            case .emissiveColor: values.append(.emissiveColor(try r.vector3()))
            case .metallic: values.append(.metallic(try r.float32()))
            case .solidGeometryID: values.append(.solidGeometryID(Q3SolidGeometryID(rawValue: try r.int32())))
            case .surfaceShader: return nil
            }
        }
        return values
    }

    /// A Mesh: its vertices; counts of faces and of contours; each face's indices, a negative count marking a hole
    /// of the face before it; then vertex and face attribute set lists, corners and edges as children. Edges list
    /// pairs of vertices, each with an attribute set following as a child, as corners have theirs; a list of
    /// attribute sets in their place is read too.
    static func mesh(_ object: MetafileObject) throws(Error) -> Q3MeshData {
        var r = object.reader()
        let vertexCount = Int(try r.uint32())
        let points = try points(vertexCount, &r)
        let faceCount = Int(try r.uint32()), contourCount = Int(try r.uint32())
        guard faceCount + contourCount < 1 << 24 else { throw .malformed("A mesh of \(faceCount) faces", offset: nil) }
        var loops: [[[Int]]] = []
        for _ in 0 ..< faceCount + contourCount {
            let signed = Int(try r.int32())
            var loop: [Int] = []
            for _ in 0 ..< min(abs(signed), 1 << 20) {
                let index = Int(try r.uint32())
                guard index < vertexCount else { throw .malformed("Vertex \(index) of \(vertexCount)", offset: nil) }
                loop.append(index)
            }
            if signed < 0, !loops.isEmpty { loops[loops.count - 1].append(loop) } else { loops.append([loop]) }
        }
        let faceSets = try attributeSetList(.faceAttributeSetList, in: object, count: loops.count)
        let faces = loops.enumerated().map { f, contours in
            Q3MeshData.Face(contours: contours, attributeSet: f < faceSets.count ? faceSets[f] : nil)
        }
        var corners: [Q3MeshData.Corner] = []
        for list in object.children where list.type == .meshCorners {
            var c = list.reader()
            let count = Int(try c.uint32())
            let sets = list.children.filter { $0.type == .attributeSet }
            for k in 0 ..< min(count, 1 << 20) {
                let vertex = Int(try c.uint32())
                let faceTotal = Int(try c.uint32())
                var cornerFaces: [Int] = []
                for _ in 0 ..< min(faceTotal, 1 << 20) { cornerFaces.append(Int(try c.uint32())) }
                guard k < sets.count else { continue }
                corners.append(Q3MeshData.Corner(vertex: vertex, faces: cornerFaces, attributeSet: try attributeSet(sets[k])))
            }
        }
        var edgeSets: [SIMD2<Int>: Q3AttributeSet] = [:]
        for list in object.children where list.type == .meshEdges {
            var e = list.reader()
            let count = Int(try e.uint32())
            let sets = list.children.filter { $0.type == .attributeSet }
            let listed = try attributeSetList(.geometryAttributeSetList, in: list, count: count)
            for k in 0 ..< min(count, 1 << 20) {
                let a = Int(try e.uint32()), b = Int(try e.uint32())
                guard a < vertexCount, b < vertexCount else { throw .malformed("Edge \(a)-\(b) of \(vertexCount) vertices", offset: nil) }
                let set = k < sets.count ? try attributeSet(sets[k]) : k < listed.count ? listed[k] : nil
                if let set { edgeSets[Q3MeshData.edgeKey(SIMD2(a, b))] = set }
            }
        }
        return Q3MeshData(vertices: try vertices(points, object), faces: faces, corners: corners, edgeAttributeSets: edgeSets)
    }

    /// A Polyhedron: its vertices, its edges (two vertices, two triangles), then its triangles (three vertices and
    /// which of their edges are drawn), as `TQ3PolyhedronData` lists them.
    static func polyhedron(_ object: MetafileObject) throws(Error) -> Q3PolyhedronData {
        var r = object.reader()
        let points = try points(Int(try r.uint32()), &r)
        let edgeCount = Int(try r.uint32())
        guard edgeCount < 1 << 24 else { throw .malformed("A polyhedron of \(edgeCount) edges", offset: nil) }
        var edgeIndices: [(SIMD2<Int>, SIMD2<Int>)] = []
        for _ in 0..<edgeCount {
            let vertices = SIMD2(Int(try r.uint32()), Int(try r.uint32()))
            let triangles = SIMD2(Int(try r.int32()), Int(try r.int32()))
            edgeIndices.append((vertices, triangles))
        }
        let triangleCount = Int(try r.uint32())
        guard triangleCount < 1 << 24 else { throw .malformed("A polyhedron of \(triangleCount) triangles", offset: nil) }
        var triangleIndices: [(SIMD3<Int>, UInt32)] = []
        for _ in 0..<triangleCount {
            let vertices = SIMD3(Int(try r.uint32()), Int(try r.uint32()), Int(try r.uint32()))
            guard vertices.x < points.count, vertices.y < points.count, vertices.z < points.count else {
                throw .malformed("A triangle past \(points.count) points", offset: nil)
            }
            triangleIndices.append((vertices, try r.uint32()))
        }
        let triangleSets = try attributeSetList(.faceAttributeSetList, in: object, count: triangleCount)
        let edgeSets = try attributeSetList(.geometryAttributeSetList, in: object, count: edgeCount)
        let edges = edgeIndices.enumerated().map { i, edge in
            Q3PolyhedronData.Edge(vertexIndices: edge.0, triangleIndices: edge.1, attributeSet: i < edgeSets.count ? edgeSets[i] : nil)
        }
        let triangles = triangleIndices.enumerated().map { i, triangle in
            Q3PolyhedronData.Triangle(vertexIndices: triangle.0, edgeFlag: triangle.1, attributeSet: i < triangleSets.count ? triangleSets[i] : nil)
        }
        return Q3PolyhedronData(vertices: try vertices(points, object), edges: edges, triangles: triangles)
    }
}

// MARK: - Writing

private struct Writer {

    typealias Error = SceneFormatError

    let encoding: Metafile3D.Encoding

    func make(_ type: MetafileObjectType, _ payload: Payload = Payload(), children: [MetafileObject] = []) -> MetafileObject {
        MetafileObject(type: type, data: payload.data(encoding), children: children)
    }

    func make(leaf type: Q3ObjectType, _ payload: Payload = Payload(), children: [MetafileObject] = []) -> MetafileObject {
        make(MetafileObjectType(type), payload, children: children)
    }

    /// A display group's state from a file's mask, whose bits say what it doesn't do.
    static func groupState(mask: UInt32) -> Q3DisplayGroupState {
        var state = Q3DisplayGroupState.default
        if mask & 1 != 0 { state.insert(.isInline) }
        if mask & 2 != 0 { state.remove(.isDrawn) }
        if mask & 4 != 0 { state.remove(.useBoundingBox) }
        if mask & 8 != 0 { state.remove(.useBoundingSphere) }
        if mask & 16 != 0 { state.remove(.isPicked) }
        if mask & 32 != 0 { state.remove(.isWritten) }
        return state
    }

    static func groupMask(_ state: Q3DisplayGroupState) -> UInt32 {
        var mask: UInt32 = 0
        if state.contains(.isInline) { mask |= 1 }
        if !state.contains(.isDrawn) { mask |= 2 }
        if !state.contains(.useBoundingBox) { mask |= 4 }
        if !state.contains(.useBoundingSphere) { mask |= 8 }
        if !state.contains(.isPicked) { mask |= 16 }
        if !state.contains(.isWritten) { mask |= 32 }
        return mask
    }

    func object(_ object: Q3SharedObject) throws(Error) -> MetafileObject? {
        var written: MetafileObject?
        if let custom = try customObject(object) {
            written = custom
        } else {
            written = try builtIn(object)
        }
        if let shape = object as? Q3Shape, written != nil {
            if let name = shape.name {
                var payload = Payload()
                payload.string(name)
                written?.children.append(make(MetafileObjectType.nameElement, payload))
            }
            for (type, element) in shape.set?.customElements ?? [] {
                if let child = try customElement(element, ofType: type) { written?.children.append(child) }
            }
        }
        return written
    }

    func builtIn(_ object: Q3SharedObject) throws(Error) -> MetafileObject? {
        var written: MetafileObject?
        switch object {
        case let group as Q3Group: written = try self.group(group)
        case let set as Q3AttributeSet: written = try attributeSet(set)
        case let shader as Q3TextureShader: written = try textureShader(shader)
        case let shader as Q3IlluminationShader: written = make(leaf: shader.leafType)
        case let texture as Q3Texture: written = self.texture(texture)
        case let light as Q3Light: written = self.light(light)
        case let camera as Q3Camera: written = self.camera(camera)
        case let transform as Q3Transform: written = self.transform(transform)
        case let style as Q3Style: written = try self.style(style)
        case let geometry as Q3Geometry: written = try self.geometry(geometry)
        case let hints as Q3ViewHints: written = try viewHints(hints)
        case let unknown as Q3UnknownBinary: written = self.unknown(unknown)
        case let unknown as Q3UnknownText: written = self.unknown(unknown)
        case let string as Q3CString:
            var p = Payload()
            p.string(string.string)
            written = make(.cString, p)
        default: written = nil
        }
        return written
    }

    // MARK: Custom classes

    /// An object of a custom class registered as `Q3MetafileCodable`, by its name and the data it writes.
    func customObject(_ object: Q3SharedObject) throws(Error) -> MetafileObject? {
        guard let codable = object as? any Q3MetafileCodable, let info = Q3ObjectHierarchy.classInfo(of: object.leafType),
              info.isCustom else { return nil }
        var writer = Q3MetafileWriter()
        do {
            try codable.write(to: &writer)
        } catch {
            throw .unsupported("\(info.name): \(error)")
        }
        return writer.object(.custom(info.name), encoding)
    }

    /// A custom element, by its name and the data it writes.
    func customElement(_ element: any Q3CustomElement, ofType type: Q3ObjectType) throws(Error) -> MetafileObject? {
        guard element.isWritten, let name = Q3ObjectHierarchy.name(of: type) else { return nil }
        var writer = Q3MetafileWriter()
        do {
            try element.write(to: &writer)
        } catch {
            throw .unsupported("\(name): \(error)")
        }
        return writer.object(.custom(name), encoding)
    }

    // MARK: View hints

    /// View hints as Quesa writes them: the camera, each light loose, the attribute set, then the clear colour
    /// when clearing with it and the dimensions when they're given. The renderer and mask aren't written.
    func viewHints(_ hints: Q3ViewHints) throws(Error) -> MetafileObject {
        var children: [MetafileObject] = []
        if let camera = hints.camera { children.append(self.camera(camera)) }
        for light in hints.lightGroup?.lights ?? [] { children.append(self.light(light)) }
        if let set = hints.attributeSet { children.append(try attributeSet(set)) }
        if hints.clearImageMethod == .withColor {
            var p = Payload()
            let c = hints.clearImageColor
            p.floats([c.a, c.r, c.g, c.b])
            children.append(make(.imageClearColor, p))
        }
        if hints.isDimensionsValid {
            var p = Payload()
            p.uint32(hints.width)
            p.uint32(hints.height)
            children.append(make(.imageDimensions, p))
        }
        return make(leaf: .viewHints, children: children)
    }

    // MARK: Unknown objects

    /// An unknown binary object's type and data as they were read, in a binary file of its byte order; other files
    /// leave it out.
    func unknown(_ object: Q3UnknownBinary) -> MetafileObject? {
        let order: Metafile3D.ByteOrder = object.byteOrder == .big ? .bigEndian : .littleEndian
        guard encoding == .binary(order) else { return nil }
        let type: MetafileObjectType = object.typeString.map { .custom($0) } ?? .code(UInt32(bitPattern: object.objectType.rawValue))
        return MetafileObject(type: type, data: .binary(BinaryMetafileData(bytes: object.contents, byteOrder: order)))
    }

    /// An unknown text object's class and values, in a text file; binary files leave it out.
    func unknown(_ object: Q3UnknownText) -> MetafileObject? {
        guard encoding == .text else { return nil }
        return MetafileObject(type: MetafileObjectType(className: object.objectName),
                              data: .text(TextMetafileParser.tokenize(Array(object.contents.utf8))))
    }

    // MARK: Sets

    func attributeSet(_ set: Q3AttributeSet) throws(Error) -> MetafileObject {
        var elements: [MetafileObject] = []
        for attribute in set.attributes {
            guard let type = attribute.type.metafileType else { continue }
            var p = Payload()
            switch attribute {
            case .surfaceUV(let uv), .shadingUV(let uv): p.vector(uv)
            case .normal(let v), .diffuseColor(let v), .specularColor(let v), .transparencyColor(let v), .emissiveColor(let v): p.vector(v)
            case .ambientCoefficient(let f), .specularControl(let f), .metallic(let f): p.float(f)
            case .highlightState(let on): p.boolean(on)
            case .solidGeometryID(let id): p.int32(id.rawValue)
            case .surfaceShader(let shader):
                guard let texture = shader as? Q3TextureShader else { continue }
                elements.append(make(type, children: [try textureShader(texture)]))
                continue
            case .surfaceTangent: continue
            }
            elements.append(make(type, p))
        }
        for (type, element) in set.customElements {
            if let child = try customElement(element, ofType: type) { elements.append(child) }
        }
        return make(.attributeSet, children: elements)
    }

    func optionalSet(_ set: Q3AttributeSet?) throws(Error) -> [MetafileObject] {
        guard let set else { return [] }
        return [try attributeSet(set)]
    }

    /// An attribute set list, or nothing when no slot has a set: the count, then the slots without sets excluded.
    func attributeSetList(_ type: MetafileObjectType, _ sets: [Q3AttributeSet?]) throws(Error) -> [MetafileObject] {
        guard sets.contains(where: { $0 != nil }) else { return [] }
        var p = Payload()
        p.count(sets.count)
        p.constant(1, Names.inclusion, ["Include", "Exclude"])
        let empty = sets.indices.filter { sets[$0] == nil }
        p.count(empty.count)
        for index in empty { p.count(index) }
        var children: [MetafileObject] = []
        for set in sets { if let set { children.append(try attributeSet(set)) } }
        return [make(type, p, children: children)]
    }

    // MARK: Groups

    func group(_ group: Q3Group) throws(Error) -> MetafileObject {
        var children: [MetafileObject] = []
        if let display = group as? Q3DisplayGroup {
            if display.state != .default {
                var p = Payload()
                p.uint32(Self.groupMask(display.state))
                children.append(make(.displayGroupState, p))
            }
            if let box = display.boundingBox {
                var p = Payload()
                p.vector(box.min)
                p.vector(box.max)
                p.boolean(box.isEmpty)
                children.append(make(.displayGroupBoundingBox, p))
            }
        }
        for member in group.objects {
            if let written = try object(member) { children.append(written) }
        }
        return make(leaf: group.leafType, children: children)
    }

    // MARK: Shaders and textures

    func textureShader(_ shader: Q3TextureShader) throws(Error) -> MetafileObject {
        var children = [texture(shader.texture)]
        if shader.uBoundary != .wrap || shader.vBoundary != .wrap {
            var p = Payload()
            let spellings = ["Wrap", "Clamp", "Mirror"]
            p.constant(shader.uBoundary.rawValue, Names.boundary, spellings)
            p.constant(shader.vBoundary.rawValue, Names.boundary, spellings)
            children.append(make(.shader, p))
        }
        if shader.uvTransform != .identity {
            var p = Payload()
            for row in shader.uvTransform.rows { p.vector(row) }
            children.append(make(.shaderUVTransform, p))
        }
        return make(.textureShader, children: children)
    }

    static let pixelTypeNames = ["RGB32", "ARGB32", "RGB16", "ARGB16", "RGB16_565", "RGB24"]
    static let endianNames = ["BigEndian", "LittleEndian"]

    func pixmap(_ pixmap: Q3StoragePixmap, into p: inout Payload) {
        p.count(pixmap.width)
        p.count(pixmap.height)
        p.count(pixmap.rowBytes)
        p.count(pixmap.pixelSize)
        p.constant(pixmap.pixelType.rawValue, Names.pixelType, Self.pixelTypeNames)
        p.constant(pixmap.bitOrder.rawValue, Names.endian, Self.endianNames)
        p.constant(pixmap.byteOrder.rawValue, Names.endian, Self.endianNames)
        p.raw(Array(pixmap.image.prefix(pixmap.rowBytes * pixmap.height)))
    }

    func texture(_ texture: Q3Texture) -> MetafileObject {
        var p = Payload()
        if let mipmap = texture as? Q3MipmapTexture, let level = mipmap.mipmaps.first {
            // The first level, which is what Quesa reads; it reads no more when mipmapping is on.
            p.boolean(false)
            p.constant(mipmap.pixelType.rawValue, Names.pixelType, Self.pixelTypeNames)
            p.constant(mipmap.bitOrder.rawValue, Names.endian, Self.endianNames)
            p.constant(mipmap.byteOrder.rawValue, Names.endian, Self.endianNames)
            p.count(level.width)
            p.count(level.height)
            p.count(level.rowBytes)
            p.count(0)
            let start = min(level.offset, mipmap.image.count)
            p.raw(Array(mipmap.image[start ..< min(start + level.rowBytes * level.height, mipmap.image.count)]))
            return make(.mipmapTexture, p)
        }
        if let compressed = texture as? Q3CompressedPixmapTexture {
            let description = (try? compressed.imageDescription.contents()) ?? [], image = (try? compressed.image.contents()) ?? []
            p.count(description.count)
            p.constant(compressed.pixmap.imageDescriptionByteOrder.rawValue, Names.endian, Self.endianNames)
            p.count(image.count)
            p.boolean(compressed.pixmap.makesMipmaps)
            p.count(compressed.pixmap.width)
            p.count(compressed.pixmap.height)
            p.count(compressed.pixmap.pixelSize)
            p.constant(compressed.pixmap.pixelType.rawValue, Names.pixelType, Self.pixelTypeNames)
            p.raw(description)
            p.raw(image)
            return make(.compressedPixmapTexture, p)
        }
        if let pixmapTexture = texture as? Q3PixmapTexture {
            pixmap(pixmapTexture.pixmap, into: &p)
        }
        return make(.pixmapTexture, p)
    }

    // MARK: Lights and cameras

    func light(_ light: Q3Light) -> MetafileObject {
        var p = Payload()
        let attenuations = ["None", "Inverse", "InverseSquare"]
        switch light.kind {
        case .ambient:
            break
        case .directional(let direction, let castsShadows):
            p.vector(direction)
            p.boolean(castsShadows)
        case .point(let location, let attenuation, let castsShadows):
            p.vector(location)
            p.constant(attenuation.rawValue, Names.attenuation, attenuations)
            p.boolean(castsShadows)
        case .spot(let location, let direction, let hot, let outer, let fallOff, let attenuation, let castsShadows):
            p.vector(location)
            p.vector(direction)
            p.boolean(castsShadows)
            p.constant(attenuation.rawValue, Names.attenuation, attenuations)
            p.float(hot)
            p.float(outer)
            p.constant(fallOff.rawValue, Names.fallOff, ["None", "Linear", "Exponential", "Cosine", "SmoothCubic"])
        }
        var data = Payload()
        data.boolean(light.data.isOn)
        data.float(light.data.brightness)
        data.vector(light.data.color)
        return make(leaf: light.leafType, p, children: [make(.lightData, data)])
    }

    func camera(_ camera: Q3Camera) -> MetafileObject {
        var p = Payload()
        switch camera.projection {
        case .orthographic(let left, let top, let right, let bottom):
            p.floats([left, top, right, bottom])
        case .viewPlane(let distance, let halfWidth, let halfHeight, let centerX, let centerY):
            p.floats([distance, halfWidth, halfHeight, centerX, centerY])
        case .viewAngleAspect(let fov, let aspect):
            p.floats([fov, aspect])
        }
        let data = camera.data
        var placement = Payload(), range = Payload(), viewPort = Payload()
        placement.vector(data.placement.cameraLocation)
        placement.vector(data.placement.pointOfInterest)
        placement.vector(data.placement.upVector)
        range.floats([data.range.hither, data.range.yon])
        viewPort.vector(data.viewPort.origin)
        viewPort.floats([data.viewPort.width, data.viewPort.height])
        return make(leaf: camera.leafType, p, children: [make(.cameraPlacement, placement), make(.cameraRange, range), make(.cameraViewPort, viewPort)])
    }

    // MARK: Transforms and styles

    func transform(_ transform: Q3Transform) -> MetafileObject {
        var p = Payload()
        let axes = ["X", "Y", "Z"]
        func axis(_ axis: Q3Axis) {
            let value: UInt32 = switch axis {
            case .x: 0
            case .y: 1
            case .z: 2
            }
            p.constant(value, Names.axis, axes)
        }
        switch transform.value {
        case .matrix(let matrix): p.floats(matrix.elements)
        case .scale(let v), .translate(let v): p.vector(v)
        case .rotate(let a, let radians):
            axis(a)
            p.float(radians)
        case .rotateAboutPoint(let a, let radians, let about):
            axis(a)
            p.float(radians)
            p.vector(about)
        case .rotateAboutAxis(let origin, let orientation, let radians):
            p.vector(origin)
            p.vector(orientation)
            p.float(radians)
        case .quaternion(let q): p.floats([q.w, q.x, q.y, q.z])
        case .reset: break
        }
        return make(leaf: transform.leafType, p)
    }

    func style(_ style: Q3Style) throws(Error) -> MetafileObject {
        var p = Payload()
        switch style.value {
        case .backfacing(let value): p.constant(value.rawValue, Names.backfacing, ["Both", "Culled", "Flipped", "CullFront"])
        case .interpolation(let value): p.constant(value.rawValue, Names.interpolation, ["None", "Vertex", "Pixel"])
        case .fill(let value): p.constant(value.rawValue, Names.fill, ["Filled", "Edges", "Points"])
        case .orientation(let value): p.constant(value.rawValue, Names.orientation, ["CounterClockwise", "Clockwise"])
        case .subdivision(let value):
            p.constant(value.method.rawValue, Names.subdivision, ["Constant", "WorldSpace", "ScreenSpace"])
            p.float(value.c1)
            p.float(value.c2)
        case .castShadows(let on), .receiveShadows(let on): p.boolean(on)
        case .pickID(let value), .pickParts(let value): p.uint32(value)
        case .antiAlias(let value):
            p.boolean(value.isOn)
            p.uint32(value.mode)
            p.float(value.quality)
        case .fog(let value):
            p.boolean(value.isOn)
            p.uint32(value.mode.rawValue)
            p.floats([value.fogStart, value.fogEnd, value.density, value.color.a, value.color.r, value.color.g, value.color.b])
        case .highlight(let set):
            return make(leaf: style.leafType, children: try optionalSet(set))
        }
        return make(leaf: style.leafType, p)
    }

    // MARK: Geometry

    func vertexList(_ vertices: [Q3Vertex3D]) throws(Error) -> [MetafileObject] {
        try attributeSetList(.vertexAttributeSetList, vertices.map(\.attributeSet))
    }

    func capSet(_ type: MetafileObjectType, _ set: Q3AttributeSet?) throws(Error) -> [MetafileObject] {
        guard let set else { return [] }
        return [make(type, children: [try attributeSet(set)])]
    }

    func caps(_ caps: Q3EndCaps) -> [MetafileObject] {
        guard !caps.isEmpty else { return [] }
        var p = Payload()
        p.uint32(caps.rawValue)
        return [make(.caps, p)]
    }

    func quadric(_ p: inout Payload, orientation: Q3Vector3D?, major: Q3Vector3D, minor: Q3Vector3D, origin: Q3Point3D,
                 ratio: Float? = nil, ranges: [Float]) {
        if let orientation { p.vector(orientation) }
        p.vector(major)
        p.vector(minor)
        p.vector(origin)
        if let ratio { p.float(ratio) }
        p.floats(ranges)
    }

    func geometry(_ geometry: Q3Geometry) throws(Error) -> MetafileObject? {
        var p = Payload()
        var children: [MetafileObject] = []
        switch geometry {
        case let g as Q3Point:
            p.vector(g.data.point)
        case let g as Q3Line:
            for v in g.data.vertices { p.vector(v.point) }
            children += try vertexList(g.data.vertices)
        case let g as Q3PolyLine:
            p.count(g.data.vertices.count)
            for v in g.data.vertices { p.vector(v.point) }
            children += try vertexList(g.data.vertices)
            children += try attributeSetList(.geometryAttributeSetList, g.data.segmentAttributeSets)
        case let g as Q3Triangle:
            for v in g.data.vertices { p.vector(v.point) }
            children += try vertexList(g.data.vertices)
        case let g as Q3Polygon:
            p.count(g.data.vertices.count)
            for v in g.data.vertices { p.vector(v.point) }
            children += try vertexList(g.data.vertices)
        case let g as Q3GeneralPolygon:
            p.count(g.data.contours.count)
            for contour in g.data.contours {
                p.count(contour.count)
                for v in contour { p.vector(v.point) }
            }
            children += try vertexList(Array(g.data.contours.joined()))
            if g.data.shapeHint != .complex {
                var hint = Payload()
                hint.constant(g.data.shapeHint.rawValue, Names.shapeHint, ["Complex", "Concave", "Convex"])
                children.append(make(.generalPolygonHint, hint))
            }
        case let g as Q3Box:
            p.vector(g.data.orientation)
            p.vector(g.data.majorAxis)
            p.vector(g.data.minorAxis)
            p.vector(g.data.origin)
            children += try attributeSetList(.faceAttributeSetList, g.data.faceAttributeSets)
        case let g as Q3TriGrid:
            p.count(g.data.numRows)
            p.count(g.data.numColumns)
            for v in g.data.vertices { p.vector(v.point) }
            children += try vertexList(g.data.vertices)
            children += try attributeSetList(.faceAttributeSetList, g.data.facetAttributeSets)
        case let g as Q3TriMesh:
            children += try triMesh(g.data, into: &p)
        case let g as Q3Mesh:
            children += try mesh(g.data, into: &p)
        case let g as Q3Polyhedron:
            let data = g.data
            p.count(data.vertices.count)
            for v in data.vertices { p.vector(v.point) }
            p.count(data.edges.count)
            for edge in data.edges {
                p.count(edge.vertexIndices.x)
                p.count(edge.vertexIndices.y)
                p.int32(Int32(truncatingIfNeeded: edge.triangleIndices.x))
                p.int32(Int32(truncatingIfNeeded: edge.triangleIndices.y))
            }
            p.count(data.triangles.count)
            for triangle in data.triangles {
                p.count(triangle.vertexIndices.x)
                p.count(triangle.vertexIndices.y)
                p.count(triangle.vertexIndices.z)
                p.uint32(triangle.edgeFlag)
            }
            children += try vertexList(data.vertices)
            children += try attributeSetList(.faceAttributeSetList, data.triangles.map(\.attributeSet))
            children += try attributeSetList(.geometryAttributeSetList, data.edges.map(\.attributeSet))
        case let g as Q3Ellipse:
            p.vector(g.data.majorRadius)
            p.vector(g.data.minorRadius)
            p.vector(g.data.origin)
            p.floats([g.data.uMin, g.data.uMax])
        case let g as Q3Disk:
            let d = g.data
            quadric(&p, orientation: nil, major: d.majorRadius, minor: d.minorRadius, origin: d.origin, ranges: [d.uMin, d.uMax, d.vMin, d.vMax])
        case let g as Q3Ellipsoid:
            let d = g.data
            quadric(&p, orientation: d.orientation, major: d.majorRadius, minor: d.minorRadius, origin: d.origin, ranges: [d.uMin, d.uMax, d.vMin, d.vMax])
            children += caps(d.caps) + (try capSet(.interiorCapAttributeSet, d.interiorAttributeSet))
        case let g as Q3Cone:
            let d = g.data
            quadric(&p, orientation: d.orientation, major: d.majorRadius, minor: d.minorRadius, origin: d.origin, ranges: [d.uMin, d.uMax, d.vMin, d.vMax])
            children += caps(d.caps)
            children += try capSet(.interiorCapAttributeSet, d.interiorAttributeSet)
            children += try capSet(.faceCapAttributeSet, d.faceAttributeSet)
            children += try capSet(.bottomCapAttributeSet, d.bottomAttributeSet)
        case let g as Q3Cylinder:
            let d = g.data
            quadric(&p, orientation: d.orientation, major: d.majorRadius, minor: d.minorRadius, origin: d.origin, ranges: [d.uMin, d.uMax, d.vMin, d.vMax])
            children += caps(d.caps)
            children += try capSet(.interiorCapAttributeSet, d.interiorAttributeSet)
            children += try capSet(.topCapAttributeSet, d.topAttributeSet)
            children += try capSet(.faceCapAttributeSet, d.faceAttributeSet)
            children += try capSet(.bottomCapAttributeSet, d.bottomAttributeSet)
        case let g as Q3Torus:
            let d = g.data
            quadric(&p, orientation: d.orientation, major: d.majorRadius, minor: d.minorRadius, origin: d.origin, ratio: d.ratio,
                    ranges: [d.uMin, d.uMax, d.vMin, d.vMax])
            children += caps(d.caps) + (try capSet(.interiorCapAttributeSet, d.interiorAttributeSet))
        case let g as Q3NURBCurve:
            p.count(g.data.order)
            p.count(g.data.controlPoints.count)
            for point in g.data.controlPoints { p.vector(point) }
            p.floats(g.data.knots)
        case let g as Q3NURBPatch:
            let d = g.data
            p.count(d.uOrder)
            p.count(d.vOrder)
            p.count(d.numRows)
            p.count(d.numColumns)
            for point in d.controlPoints { p.vector(point) }
            p.floats(d.uKnots)
            p.floats(d.vKnots)
            children += d.trimLoops.map { loop in
                make(.trimLoop, children: loop.map { curve in
                    var q = Payload()
                    q.count(curve.order)
                    q.count(curve.controlPoints.count)
                    for point in curve.controlPoints { q.vector(point) }
                    q.floats(curve.knots)
                    return make(.nurbCurve2D, q)
                })
            }
        case let g as Q3Marker:
            let d = g.data
            p.vector(d.location)
            p.int32(Int32(truncatingIfNeeded: d.xOffset))
            p.int32(Int32(truncatingIfNeeded: d.yOffset))
            p.count(d.bitmap.width)
            p.count(d.bitmap.height)
            p.count(d.bitmap.rowBytes)
            p.constant(d.bitmap.bitOrder.rawValue, Names.endian, Self.endianNames)
            p.raw(Array(d.bitmap.image.prefix(d.bitmap.rowBytes * d.bitmap.height)))
        case let g as Q3PixmapMarker:
            let d = g.data
            p.vector(d.position)
            p.int32(Int32(truncatingIfNeeded: d.xOffset))
            p.int32(Int32(truncatingIfNeeded: d.yOffset))
            pixmap(d.pixmap, into: &p)
        default:
            return nil
        }
        // The geometry's own set comes first among its children, as Quesa writes it.
        children = try optionalSet(geometry.attributeSet) + children
        return make(leaf: geometry.leafType, p, children: children)
    }

    /// A TriMesh's counts, triangles, edges, points and bounds, and its attribute arrays.
    func triMesh(_ data: Q3TriMeshData, into p: inout Payload) throws(Error) -> [MetafileObject] {
        let arrays = [data.triangleAttributeTypes, data.edgeAttributeTypes, data.vertexAttributeTypes].map { arrays in
            arrays.filter { $0.attributeType != .surfaceShader }
        }
        let triangleCount = data.triangles.count, pointCount = data.points.count
        p.count(triangleCount)
        p.count(arrays[0].count)
        p.count(data.edges.count)
        p.count(arrays[1].count)
        p.count(pointCount)
        p.count(arrays[2].count)
        for t in data.triangles {
            p.index(t.x, below: pointCount)
            p.index(t.y, below: pointCount)
            p.index(t.z, below: pointCount)
        }
        for edge in data.edges {
            p.index(edge.pointIndices.x, below: pointCount)
            p.index(edge.pointIndices.y, below: pointCount)
            p.index(edge.triangleIndices.x, below: triangleCount)
            p.index(edge.triangleIndices.y, below: triangleCount)
        }
        for point in data.points { p.vector(point) }
        p.vector(data.bBox.min)
        p.vector(data.bBox.max)
        p.boolean(data.bBox.isEmpty)
        var children: [MetafileObject] = []
        for (which, list) in arrays.enumerated() {
            for (position, array) in list.enumerated() {
                var a = Payload()
                a.int32(array.attributeType.rawValue)
                a.uint32(0)
                a.count(which)
                a.count(position)
                // Unused values are written all the same, so no use array is needed to read them.
                a.uint32(0)
                for value in array.values {
                    switch value {
                    case .surfaceUV(let uv), .shadingUV(let uv): a.vector(uv)
                    case .normal(let v), .diffuseColor(let v), .specularColor(let v), .transparencyColor(let v), .emissiveColor(let v): a.vector(v)
                    case .ambientCoefficient(let f), .specularControl(let f), .metallic(let f): a.float(f)
                    case .surfaceTangent(let t):
                        a.vector(t.uTangent)
                        a.vector(t.vTangent)
                    case .highlightState(let on): a.uint32(on ? 1 : 0)
                    case .solidGeometryID(let id): a.int32(id.rawValue)
                    case .surfaceShader: break
                    }
                }
                children.append(make(.attributeArray, a))
            }
        }
        return children
    }

    /// A Mesh's vertices, faces and their holes, and its vertex, face, corner and edge sets.
    func mesh(_ data: Q3MeshData, into p: inout Payload) throws(Error) -> [MetafileObject] {
        p.count(data.vertices.count)
        for v in data.vertices { p.vector(v.point) }
        p.count(data.faces.count)
        p.count(data.faces.reduce(0) { $0 + max($1.contours.count - 1, 0) })
        for face in data.faces {
            for (i, contour) in face.contours.enumerated() {
                p.int32(Int32(truncatingIfNeeded: i == 0 ? contour.count : -contour.count))
                for index in contour { p.count(index) }
            }
        }
        var children = try vertexList(data.vertices)
        children += try attributeSetList(.faceAttributeSetList, data.faces.map(\.attributeSet))
        let corners = data.corners.filter { $0.attributeSet != nil }
        if !corners.isEmpty {
            var c = Payload()
            c.count(corners.count)
            var sets: [MetafileObject] = []
            for corner in corners {
                c.count(corner.vertex)
                c.count(corner.faces.count)
                for face in corner.faces { c.count(face) }
                if let set = corner.attributeSet { sets.append(try attributeSet(set)) }
            }
            children.append(make(.meshCorners, c, children: sets))
        }
        if !data.edgeAttributeSets.isEmpty {
            // In a steady order, so a mesh writes the same way each time.
            let edges = data.edgeAttributeSets.sorted { ($0.key.x, $0.key.y) < ($1.key.x, $1.key.y) }
            var e = Payload()
            var sets: [MetafileObject] = []
            e.count(edges.count)
            for (edge, set) in edges {
                e.count(edge.x)
                e.count(edge.y)
                sets.append(try attributeSet(set))
            }
            children.append(make(.meshEdges, e, children: sets))
        }
        return children
    }
}

// QuickDraw 3D's own custom elements, from Apple's custom element library, following Quesa's E3CustomElements.cpp.
// Copyright (c) 1999-2021, Quesa Developers. All rights reserved.
// Licensed under the BSD 3-Clause License; see LICENSE-Quesa.

/// Apple's name element, for a set. A shape's is its `name`.
public struct Q3NameElement: Q3CustomElement, Hashable {

    public static let elementName = "Apple Computer, Inc.:NameElement"

    public var name: String

    public init(_ name: String) {
        self.name = name
    }

    public func write(to writer: inout Q3MetafileWriter) throws(Q3Error) {
        writer.string(name)
    }

    /// The name is the element's data, or a C string inside it.
    public init(from reader: inout Q3MetafileReader) throws(Q3Error) {
        if !reader.isAtEnd {
            name = try reader.string()
        } else if !reader.isAtEndOfSubObjects, let object = try reader.readSubObject() {
            name = (object as? Q3CString)?.string ?? ""
            object.dispose()
        } else {
            name = ""
        }
    }
}

/// Apple's URL element: a link for a shape or a set, to follow when a user clicks it.
public struct Q3URLElement: Q3CustomElement, Hashable {

    /// `TCEUrlOptions`.
    public enum Options: UInt32, Hashable, Sendable {
        case none = 0
        /// The place clicked is added to the URL, as an image map's is.
        case useMap = 1
    }

    public static let elementName = "Apple Computer, Inc.:URLElement"

    public var url: String
    public var description: String?
    public var options: Options

    public init(url: String, description: String? = nil, options: Options = .none) {
        self.url = url
        self.description = description
        self.options = options
    }

    /// The URL and options, with the description as a C string inside.
    public func write(to writer: inout Q3MetafileWriter) throws(Q3Error) {
        writer.string(url)
        writer.uint32(options.rawValue)
        if let description {
            try writer.subObject(.cString) { (inner: inout Q3MetafileWriter) throws(Q3Error) in inner.string(description) }
        }
    }

    public init(from reader: inout Q3MetafileReader) throws(Q3Error) {
        url = try reader.string()
        options = reader.isAtEnd ? .none : Options(rawValue: try reader.uint32()) ?? .none
        description = nil
        if !reader.isAtEndOfSubObjects, let object = try reader.readSubObject() {
            description = (object as? Q3CString)?.string
            object.dispose()
        }
    }
}

/// Apple's wire element: QuickTime atoms that say what a shape or a set does in a wired movie.
///
/// Apple doesn't document how a metafile holds it. It's written as a count of bytes and the atoms as they are.
public struct Q3WireElement: Q3CustomElement, Hashable {

    public static let elementName = "Apple Computer, Inc.:WireElement"

    /// The atom container's bytes.
    public var atoms: [UInt8]

    public init(atoms: [UInt8]) {
        self.atoms = atoms
    }

    public func write(to writer: inout Q3MetafileWriter) throws(Q3Error) {
        writer.uint32(UInt32(atoms.count))
        writer.bytes(atoms)
    }

    public init(from reader: inout Q3MetafileReader) throws(Q3Error) {
        atoms = try reader.bytes(Int(try reader.uint32()))
    }
}

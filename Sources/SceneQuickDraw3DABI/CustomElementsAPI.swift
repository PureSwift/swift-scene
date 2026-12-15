// QD3DCustomElements.h: the name, URL and wire elements, which Apple's own library added to shapes and sets.

import CQuickDraw3D
import SceneQuickDraw3D

/// What holds custom elements: a shape, whose set is made when it's needed, or a set.
private enum Holder {
    case shape(Q3Shape)
    case set(Q3Set)

    init(_ handle: TQ3Object) throws(Q3Error) {
        switch object(handle) {
        case let shape as Q3Shape: self = .shape(shape)
        case let set as Q3Set: self = .set(set)
        default: throw .invalidObjectType
        }
    }

    func element<E: Q3CustomElement>(_ type: E.Type) -> E? {
        switch self {
        case .shape(let shape): shape.element(type)
        case .set(let set): set.element(type)
        }
    }

    /// Sets the element, or with nil, clears it.
    func set<E: Q3CustomElement>(_ element: E?) throws(Q3Error) {
        switch (self, element) {
        case (.shape(let shape), let element?): try shape.add(element: element)
        case (.shape(let shape), nil): shape.clear(element: E.self)
        case (.set(let set), let element?): try set.add(element)
        case (.set(let set), nil): set.clear(E.self)
        }
    }
}

// MARK: - Name

/// Names the object, or with NULL, takes its name away.
@c @implementation
public func CENameElement_SetData(_ object: TQ3Object, _ name: UnsafePointer<CChar>?) -> TQ3Status {
    attempt { () throws(Q3Error) in
        let name = name.map { String(cString: $0) }
        switch try Holder(object) {
        case .shape(let shape): shape.name = name
        case let holder: try holder.set(name.map { Q3NameElement($0) })
        }
    }
}

/// A copy of the object's name, or NULL when it has none.
@c @implementation
public func CENameElement_GetData(_ object: TQ3Object, _ name: UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>) -> TQ3Status {
    name.pointee = nil
    return attempt { () throws(Q3Error) in
        switch try Holder(object) {
        case .shape(let shape): name.pointee = shape.name.map(cString)
        case let holder: name.pointee = holder.element(Q3NameElement.self).map { cString($0.name) }
        }
    }
}

/// Frees the name and sets it to NULL.
@c @implementation
public func CENameElement_EmptyData(_ name: UnsafeMutablePointer<UnsafeMutablePointer<CChar>>) -> TQ3Status {
    Q3ErrorManager.bottleneck()
    free(name.pointee)
    zero(name)
    return kQ3Success
}

// MARK: - URL

@c @implementation
public func CEUrlElement_SetData(_ object: TQ3Object, _ urlData: UnsafeMutablePointer<TCEUrlData>) -> TQ3Status {
    attempt { () throws(Q3Error) in
        let data = urlData.pointee
        try Holder(object).set(Q3URLElement(url: String(cString: data.url),
                                            description: data.description.map { String(cString: $0) },
                                            options: try enumValue(data.options.rawValue)))
    }
}

/// A copy of the object's URL element, or NULL when it has none.
@c @implementation
public func CEUrlElement_GetData(_ object: TQ3Object, _ urlData: UnsafeMutablePointer<UnsafeMutablePointer<TCEUrlData>?>) -> TQ3Status {
    urlData.pointee = nil
    return attempt { () throws(Q3Error) in
        guard let element = try Holder(object).element(Q3URLElement.self) else { return }
        urlData.pointee = allocate([TCEUrlData(url: cString(element.url), description: element.description.map(cString),
                                               options: TCEUrlOptions(rawValue: element.options.rawValue))])
    }
}

/// Frees the element's data and sets it to NULL.
@c @implementation
public func CEUrlElement_EmptyData(_ urlData: UnsafeMutablePointer<UnsafeMutablePointer<TCEUrlData>?>) -> TQ3Status {
    Q3ErrorManager.bottleneck()
    if let data = urlData.pointee {
        free(data.pointee.url)
        data.pointee.description?.deallocate()
        data.deallocate()
    }
    urlData.pointee = nil
    return kQ3Success
}

// MARK: - Wire

/// The atoms in a QuickTime atom container, whose handle doesn't say its size away from the Mac OS: a 12-byte header,
/// then the root atom, whose first four bytes are its size.
private func atoms(_ container: QTAtomContainer) throws(Q3Error) -> [UInt8] {
    let headerSize = 12
    guard let block = container.pointee.map({ UnsafeRawPointer($0) }) else { throw .invalidData }
    let size = Int(TQ3Uns32(bigEndian: block.loadUnaligned(fromByteOffset: headerSize, as: TQ3Uns32.self)))
    guard size >= 8, size < 1 << 28 else { throw .invalidData }
    return Array(UnsafeRawBufferPointer(start: block, count: headerSize + size))
}

/// Gives the object a copy of the atoms, or with NULL, takes its wire element away.
@c @implementation
public func CEWireElement_SetData(_ object: TQ3Object, _ wireData: QTAtomContainer?) -> TQ3Status {
    attempt { () throws(Q3Error) in
        let element = try wireData.map { (container) throws(Q3Error) in Q3WireElement(atoms: try atoms(container)) }
        try Holder(object).set(element)
    }
}

/// A new container of the object's atoms, or NULL when it has none. It's a master pointer and its block, which
/// `CEWireElement_EmptyData` frees.
@c @implementation
public func CEWireElement_GetData(_ object: TQ3Object, _ wireData: UnsafeMutablePointer<QTAtomContainer?>) -> TQ3Status {
    wireData.pointee = nil
    return attempt { () throws(Q3Error) in
        guard let element = try Holder(object).element(Q3WireElement.self) else { return }
        wireData.pointee = allocate([Optional(allocate(element.atoms.map { CChar(bitPattern: $0) }))])
    }
}

/// Frees the container and sets it to NULL.
@c @implementation
public func CEWireElement_EmptyData(_ wireData: UnsafeMutablePointer<QTAtomContainer?>) -> TQ3Status {
    Q3ErrorManager.bottleneck()
    if let container = wireData.pointee {
        container.pointee?.deallocate()
        container.deallocate()
    }
    wireData.pointee = nil
    return kQ3Success
}

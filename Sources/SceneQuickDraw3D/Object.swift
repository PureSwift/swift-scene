// QuickDraw 3D's object system, following Quesa's E3Main.cpp and Apple's "Object Concepts".
// Copyright (c) 1999-2021, Quesa Developers. All rights reserved.
// Licensed under the BSD 3-Clause License; see LICENSE-Quesa.

/// `TQ3ObjectType`: a four-character code.
public struct Q3ObjectType: RawRepresentable, Hashable, Sendable, CustomStringConvertible {

    public var rawValue: Int32

    public init(rawValue: Int32) {
        self.rawValue = rawValue
    }

    public init(_ code: StaticString) {
        precondition(code.utf8CodeUnitCount == 4, "A type code has four characters")
        let bytes = UnsafeBufferPointer(start: code.utf8Start, count: 4)
        rawValue = Int32(bitPattern: bytes.reduce(0) { $0 << 8 | UInt32($1) })
    }

    public var description: String {
        let code = UInt32(bitPattern: rawValue)
        let bytes = (0..<4).map { UInt8(truncatingIfNeeded: code >> (24 - 8 * $0)) }
        if bytes.allSatisfy({ $0 >= 0x20 && $0 < 0x7F }) { return "'" + String(decoding: bytes, as: UTF8.self) + "'" }
        return String(rawValue)
    }

    public static let invalid = Q3ObjectType(rawValue: 0)

    // Roots
    public static let object = Q3ObjectType(rawValue: 0)
    public static let view = Q3ObjectType("view")
    public static let element = Q3ObjectType("elmn")
    /// `kQ3ElementTypeAttribute`: the class custom attributes derive from.
    public static let attribute = Q3ObjectType("eatt")
    public static let shared = Q3ObjectType("shrd")

    // Shared
    public static let renderer = Q3ObjectType("rddr")
    public static let shape = Q3ObjectType("shap")
    public static let set = Q3ObjectType("set ")
    public static let drawContext = Q3ObjectType("dctx")
    public static let texture = Q3ObjectType("txtr")
    public static let storage = Q3ObjectType("strg")
    public static let file = Q3ObjectType("file")
    public static let endGroup = Q3ObjectType("endg")
    public static let viewHints = Q3ObjectType("vwhn")
    public static let string = Q3ObjectType("strn")
    public static let controllerState = Q3ObjectType("ctst")
    public static let tracker = Q3ObjectType("trkr")

    // Strings
    public static let cString = Q3ObjectType("strc")

    // Storage
    public static let memoryStorage = Q3ObjectType("mems")
    public static let pathStorage = Q3ObjectType("Qstp")
    public static let handleStorage = Q3ObjectType("hndl")
    public static let macintoshStorage = Q3ObjectType("macn")
    public static let fsSpecStorage = Q3ObjectType("macp")
    public static let unixStorage = Q3ObjectType("uxst")
    public static let unixPathStorage = Q3ObjectType("unix")

    // Renderers
    public static let genericRenderer = Q3ObjectType("gnrr")
    public static let interactiveRenderer = Q3ObjectType("ctwn")
    public static let wireFrameRenderer = Q3ObjectType("wrfr")
    public static let openGLRenderer = Q3ObjectType("oglr")

    // Sets, draw contexts, textures
    public static let attributeSet = Q3ObjectType("attr")
    public static let pixmapDrawContext = Q3ObjectType("dpxp")
    public static let macintoshDrawContext = Q3ObjectType("dmac")
    public static let genericDrawContext = Q3ObjectType("dc__")
    public static let pixmapTexture = Q3ObjectType("txpm")
    public static let mipmapTexture = Q3ObjectType("txmm")
    public static let compressedPixmapTexture = Q3ObjectType("txcp")

    // Shapes
    public static let geometry = Q3ObjectType("gmtr")
    public static let shader = Q3ObjectType("shdr")
    public static let style = Q3ObjectType("styl")
    public static let transform = Q3ObjectType("xfrm")
    public static let light = Q3ObjectType("lght")
    public static let camera = Q3ObjectType("cmra")
    public static let stateOperator = Q3ObjectType("stop")
    public static let group = Q3ObjectType("grup")
    public static let unknown = Q3ObjectType("unkn")

    // Unknown objects
    public static let unknownText = Q3ObjectType("uktx")
    public static let unknownBinary = Q3ObjectType("ukbn")

    // Geometry
    public static let box = Q3ObjectType("box ")
    public static let generalPolygon = Q3ObjectType("gpgn")
    public static let line = Q3ObjectType("line")
    public static let marker = Q3ObjectType("mrkr")
    public static let pixmapMarker = Q3ObjectType("mrkp")
    public static let mesh = Q3ObjectType("mesh")
    public static let nurbCurve = Q3ObjectType("nrbc")
    public static let nurbPatch = Q3ObjectType("nrbp")
    public static let point = Q3ObjectType("pnt ")
    public static let polygon = Q3ObjectType("plyg")
    public static let polyLine = Q3ObjectType("plyl")
    public static let triangle = Q3ObjectType("trng")
    public static let triGrid = Q3ObjectType("trig")
    public static let cone = Q3ObjectType("cone")
    public static let cylinder = Q3ObjectType("cyln")
    public static let disk = Q3ObjectType("disk")
    public static let ellipse = Q3ObjectType("elps")
    public static let ellipsoid = Q3ObjectType("elpd")
    public static let polyhedron = Q3ObjectType("plhd")
    public static let torus = Q3ObjectType("tors")
    public static let triMesh = Q3ObjectType("tmsh")

    // Shaders
    public static let surfaceShader = Q3ObjectType("sush")
    public static let textureShader = Q3ObjectType("txsu")
    public static let illuminationShader = Q3ObjectType("ilsh")
    public static let phongIllumination = Q3ObjectType("phil")
    public static let lambertIllumination = Q3ObjectType("lmil")
    public static let nullIllumination = Q3ObjectType("nuil")
    public static let nondirectionalIllumination = Q3ObjectType("ndil")

    // Styles
    public static let backfacingStyle = Q3ObjectType("bckf")
    public static let interpolationStyle = Q3ObjectType("intp")
    public static let fillStyle = Q3ObjectType("fist")
    public static let pickIDStyle = Q3ObjectType("pkid")
    public static let castShadowsStyle = Q3ObjectType("cash")
    public static let receiveShadowsStyle = Q3ObjectType("rcsh")
    public static let highlightStyle = Q3ObjectType("high")
    public static let subdivisionStyle = Q3ObjectType("sbdv")
    public static let orientationStyle = Q3ObjectType("ofdr")
    public static let pickPartsStyle = Q3ObjectType("pkpt")
    public static let antiAliasStyle = Q3ObjectType("anti")
    public static let fogStyle = Q3ObjectType("fogg")

    // Transforms
    public static let matrixTransform = Q3ObjectType("mtrx")
    public static let scaleTransform = Q3ObjectType("scal")
    public static let translateTransform = Q3ObjectType("trns")
    public static let rotateTransform = Q3ObjectType("rott")
    public static let rotateAboutPointTransform = Q3ObjectType("rtap")
    public static let rotateAboutAxisTransform = Q3ObjectType("rtaa")
    public static let quaternionTransform = Q3ObjectType("qtrn")
    public static let resetTransform = Q3ObjectType("rset")

    // Lights and cameras
    public static let ambientLight = Q3ObjectType("ambn")
    public static let directionalLight = Q3ObjectType("drct")
    public static let pointLight = Q3ObjectType("pntl")
    public static let spotLight = Q3ObjectType("spot")
    public static let orthographicCamera = Q3ObjectType("orth")
    public static let viewPlaneCamera = Q3ObjectType("vwpl")
    public static let viewAngleAspectCamera = Q3ObjectType("vana")

    // State operators and groups
    public static let push = Q3ObjectType("push")
    public static let pop = Q3ObjectType("pop ")
    public static let displayGroup = Q3ObjectType("dspg")
    public static let orderedDisplayGroup = Q3ObjectType("ordg")
    public static let ioProxyDisplayGroup = Q3ObjectType("iopx")
    public static let lightGroup = Q3ObjectType("lghg")
    public static let infoGroup = Q3ObjectType("info")
}

// MARK: - Objects

/// `TQ3Object`: the root of QuickDraw 3D's class tree.
///
/// Every class answers its leaf type and the chain of types above it, as `Q3Object_GetType` walks it.
open class Q3Object {

    public init() {}

    /// The types from the root down to this object's own: `[shared, shape, geometry, triMesh]` for a TriMesh.
    open class var typeHierarchy: [Q3ObjectType] { [] }

    /// `Q3Object_GetLeafType`. A class whose objects differ in type overrides it.
    open var leafType: Q3ObjectType { Self.typeHierarchy.last ?? .invalid }

    /// `Q3Object_GetType`: the type one level below the root, as QuickDraw 3D answers it.
    public var type: Q3ObjectType { Self.typeHierarchy.first ?? .invalid }

    /// `Q3Object_IsType`.
    open func isType(_ type: Q3ObjectType) -> Bool { Self.typeHierarchy.contains(type) }

    /// `Q3Object_IsDrawable`: whether a view draws it when submitted.
    open var isDrawable: Bool { false }

    /// `Q3Object_Duplicate`: a deep copy, with a reference count of one. Views and draw contexts can't be copied.
    open func duplicate() throws(Q3Error) -> Q3Object {
        throw .invalidObjectClass
    }

    /// Hands the object to a view inside a submit loop: what each class does when submitted.
    open func submit(to view: Q3View) throws(Q3Error) {}
}

/// `TQ3SharedObject`: an object with a reference count and an edit index.
///
/// Swift's ARC owns the memory. The reference count is QuickDraw 3D's own, as `Q3Shared_GetReferenceCount` reports
/// it: a new object starts at one, getters that return a shared object and containers that hold one add a
/// reference, and `dispose()` takes one away. The C provider keeps an object alive while its count is above zero.
open class Q3SharedObject: Q3Object {

    public private(set) var referenceCount = 1

    /// `Q3Shared_GetEditIndex`: changes whenever the object does, for caches to compare against.
    public private(set) var editIndex: UInt32 = 1

    public override init() {}

    override open class var typeHierarchy: [Q3ObjectType] { [.shared] }

    /// `Q3Shared_GetReference`: adds a reference and returns the object.
    @discardableResult
    public func addReference() -> Self {
        referenceCount += 1
        return self
    }

    /// `Q3Object_Dispose`: removes a reference. Returns whether that was the last one.
    @discardableResult
    public func dispose() -> Bool {
        precondition(referenceCount > 0, "Disposed more often than referenced")
        referenceCount -= 1
        if referenceCount == 0 { disposeContents() }
        return referenceCount == 0
    }

    /// `Q3Shared_IsReferenced`: whether something besides the caller holds a reference.
    public var isReferenced: Bool { referenceCount > 1 }

    /// `Q3Shared_GetEditTrackingState`: whether the object has changed since `clearEditTracking()`, or since it
    /// was made.
    public private(set) var isEditTracked = false

    /// `Q3Shared_Edited`.
    public func edited() {
        editIndex &+= 1
        isEditTracked = true
    }

    /// `Q3Shared_ClearEditTracking`.
    public func clearEditTracking() {
        isEditTracked = false
    }

    /// Releases the references this object holds, when its own count reaches zero.
    open func disposeContents() {}
}

/// `TQ3ShapeObject`: a shared object that can be drawn or affects drawing, with a set of its own.
open class Q3Shape: Q3SharedObject {

    /// `Q3Shape_GetSet`: elements and attributes attached to the shape.
    public var set: Q3Set? {
        didSet {
            if oldValue !== set {
                set?.addReference()
                oldValue?.dispose()
                edited()
            }
        }
    }

    /// The name QuickDraw 3D's name element gives the shape.
    public var name: String? {
        didSet { edited() }
    }

    public override init() {}

    override open class var typeHierarchy: [Q3ObjectType] { [.shared, .shape] }

    override open func disposeContents() {
        set?.dispose()
    }

    /// `Q3Shape_AddElement`: adds a custom element to the shape's set, making a set if it has none.
    public func add<E: Q3CustomElement>(element: E) throws(Q3Error) {
        try shapeSet().add(element)
    }

    func shapeSet() -> Q3Set {
        if let set { return set }
        let made = Q3Set()
        set = made
        made.dispose()
        return made
    }

    /// `Q3Shape_GetElement`.
    public func element<E: Q3CustomElement>(_ type: E.Type) -> E? { set?.element(type) }

    /// `Q3Shape_ContainsElement`.
    public func contains<E: Q3CustomElement>(element type: E.Type) -> Bool { element(type) != nil }

    /// `Q3Shape_ClearElement`.
    public func clear<E: Q3CustomElement>(element type: E.Type) { set?.clear(type) }

    /// Copies what every shape has to a duplicate.
    func copyShape(to copy: Q3Shape) throws(Q3Error) {
        let set = try self.set?.duplicate() as? Q3Set
        copy.set = set
        set?.dispose()
        copy.name = name
    }
}

/// `Q3Push_New`, `Q3Pop_New`: state operators, saving and restoring a view's state.
public final class Q3StateOperator: Q3Shape {

    public enum Kind: Hashable, Sendable {
        case push, pop
    }

    public let kind: Kind

    public init(_ kind: Kind) {
        self.kind = kind
    }

    override public class var typeHierarchy: [Q3ObjectType] { [.shared, .shape, .stateOperator] }

    override public var leafType: Q3ObjectType { kind == .push ? .push : .pop }

    override public func isType(_ type: Q3ObjectType) -> Bool { super.isType(type) || type == leafType }

    override public func duplicate() throws(Q3Error) -> Q3Object { Q3StateOperator(kind) }

    override public func submit(to view: Q3View) throws(Q3Error) {
        switch kind {
        case .push: try view.push()
        case .pop: try view.pop()
        }
    }
}

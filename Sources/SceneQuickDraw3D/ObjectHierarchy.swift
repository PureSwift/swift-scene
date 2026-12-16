// QuickDraw 3D's class tree, following Quesa's E3ClassTree.cpp and Apple's "QuickDraw 3D Objects" and
// "Custom Elements and Attributes".
// Copyright (c) 1999-2021, Quesa Developers. All rights reserved.
// Licensed under the BSD 3-Clause License; see LICENSE-Quesa.

import Synchronization

/// The class tree: every class's type, name and parent, as `Q3ObjectHierarchy_…` and `Q3XObjectHierarchy_…` answer
/// them, and the custom classes and element types an application adds.
///
/// QuickDraw 3D's own classes are in it from the start, named as Quesa names them. A custom class is a Swift
/// subclass that declares its own type in its `typeHierarchy`, registered with a name and a way to make one; a
/// class that also conforms to `Q3MetafileCodable` is read from and written to 3DMF by that name. A custom element
/// is a value type conforming to `Q3CustomElement`, given a type of its own when it's registered, as
/// `Q3XElementClass_Register` gives one.
///
/// The tree is the process's, behind a mutex.
public enum Q3ObjectHierarchy {

    /// A class in the tree.
    public struct ClassInfo: Sendable {
        public let type: Q3ObjectType
        public let name: String
        /// The class it derives from; nil for a root.
        public let parent: Q3ObjectType?
        /// Whether an application registered it.
        public let isCustom: Bool
        let make: (@Sendable () -> Q3SharedObject)?
        let codable: (any Q3MetafileCodable.Type)?
        let element: (any Q3CustomElement.Type)?
        /// Whether it's an element type, of a Swift type or registered by name.
        var isElement = false
        /// Makes an object of a class registered by name alone from its data in a metafile.
        var readObject: (@Sendable (inout Q3MetafileReader) throws(Q3Error) -> Q3SharedObject)? = nil
        /// Makes an element of the type from its data in a metafile; nil for one that can't be read.
        var readElement: (@Sendable (inout Q3MetafileReader) throws(Q3Error) -> any Q3CustomElement)? = nil
    }

    struct Tree: Sendable {
        var classes: [Q3ObjectType: ClassInfo] = [:]
        var typesByName: [String: Q3ObjectType] = [:]
        var nextCustomType: Int32 = -1

        /// A type for a class that's given one: the next that no class chose for itself.
        mutating func newCustomType() -> Q3ObjectType {
            while classes[Q3ObjectType(rawValue: nextCustomType)] != nil { nextCustomType -= 1 }
            defer { nextCustomType -= 1 }
            return Q3ObjectType(rawValue: nextCustomType)
        }

        mutating func insert(_ info: ClassInfo) {
            classes[info.type] = info
            typesByName[info.name] = info.type
        }
    }

    static let tree = Mutex(builtInTree())

    // MARK: Questions

    /// `Q3ObjectHierarchy_GetStringFromType`.
    public static func name(of type: Q3ObjectType) -> String? {
        tree.withLock { $0.classes[type]?.name }
    }

    /// `Q3ObjectHierarchy_GetTypeFromString`.
    public static func type(named name: String) -> Q3ObjectType? {
        tree.withLock { $0.typesByName[name] }
    }

    /// `Q3ObjectHierarchy_IsTypeRegistered`.
    public static func isRegistered(_ type: Q3ObjectType) -> Bool {
        tree.withLock { $0.classes[type] != nil }
    }

    /// `Q3ObjectHierarchy_IsNameRegistered`.
    public static func isRegistered(name: String) -> Bool {
        tree.withLock { $0.typesByName[name] != nil }
    }

    /// `Q3XObjectHierarchy_FindClassByType`.
    public static func classInfo(of type: Q3ObjectType) -> ClassInfo? {
        tree.withLock { $0.classes[type] }
    }

    /// The types from the root down to the type's own, as a class's `typeHierarchy` lists them.
    public static func hierarchy(of type: Q3ObjectType) -> [Q3ObjectType] {
        tree.withLock { tree in
            var types: [Q3ObjectType] = []
            var next: Q3ObjectType? = type
            while let current = next, let info = tree.classes[current] {
                types.insert(current, at: 0)
                next = info.parent
            }
            return types
        }
    }

    /// `Q3ObjectHierarchy_GetSubClassData`: the classes derived directly from the type, by type number.
    public static func subclasses(of type: Q3ObjectType) -> [Q3ObjectType] {
        tree.withLock { $0.classes.values.filter { $0.parent == type }.map(\.type) }
            .sorted { $0.rawValue < $1.rawValue }
    }

    /// `Q3XObjectHierarchy_NewObject`: a new object of a class registered with a way to make one.
    public static func newObject(ofType type: Q3ObjectType) throws(Q3Error) -> Q3SharedObject {
        guard let info = classInfo(of: type) else { throw .invalidObjectType }
        guard let make = info.make else { throw .invalidObjectClass }
        return make()
    }

    // MARK: Registering

    /// `Q3XObjectHierarchy_RegisterClass`, for a Swift class: its type is the last of its `typeHierarchy`, and its
    /// parent the one before, which must be in the tree. A class conforming to `Q3MetafileCodable` is read and
    /// written by its name.
    public static func register<T: Q3SharedObject>(_ type: T.Type, name: String,
                                                   make: @escaping @Sendable () -> T) throws(Q3Error) {
        let hierarchy = T.typeHierarchy
        guard let leaf = hierarchy.last, hierarchy.count >= 2 else { throw .noSubClassType }
        try register(ClassInfo(type: leaf, name: name, parent: hierarchy[hierarchy.count - 2], isCustom: true,
                               make: make, codable: T.self as? any Q3MetafileCodable.Type, element: nil))
    }

    /// Registers a custom element type, giving it a type of its own, as `Q3XElementClass_Register` does, below
    /// `Element`; a custom attribute, as `Q3XAttributeClass_Register` does, below `Attribute`. Returns that type;
    /// registering the same type again returns the one it has.
    @discardableResult
    public static func register<E: Q3CustomElement>(element: E.Type) throws(Q3Error) -> Q3ObjectType {
        try tree.withLock { (tree: inout Tree) throws(Q3Error) -> Q3ObjectType in
            if let type = tree.typesByName[E.elementName] {
                guard let existing = tree.classes[type]?.element, existing == E.self else { throw .invalidObjectName }
                return type
            }
            let type = tree.newCustomType()
            let parent: Q3ObjectType = E.self is any Q3CustomAttribute.Type ? .attribute : .element
            tree.insert(ClassInfo(type: type, name: E.elementName, parent: parent, isCustom: true,
                                  make: nil, codable: nil, element: E.self, isElement: true,
                                  readElement: { reader throws(Q3Error) in try E(from: &reader) }))
            return type
        }
    }

    /// Registers an element type by its name alone, for elements whose kind is known only when the program runs,
    /// as `Q3XElementClass_Register` and `Q3XAttributeClass_Register` register them: below `Attribute` when
    /// `isAttribute`, else below `Element`. `read` makes one from its data in a metafile; without it, a metafile's
    /// element of the type is passed over. Returns the type given it, which is `type` when the caller chooses its
    /// own, as QuickDraw 3D 1.5's `Q3ElementClass_Register` does; a name or type already taken is an error.
    public static func register(elementNamed name: String, isAttribute: Bool, type ownType: Q3ObjectType? = nil,
                                read: (@Sendable (inout Q3MetafileReader) throws(Q3Error) -> any Q3CustomElement)?)
        throws(Q3Error) -> Q3ObjectType {
        try tree.withLock { (tree: inout Tree) throws(Q3Error) -> Q3ObjectType in
            guard !name.isEmpty, tree.typesByName[name] == nil else { throw .invalidObjectName }
            let type = try ownType.map { (type: Q3ObjectType) throws(Q3Error) -> Q3ObjectType in
                guard type != .invalid, tree.classes[type] == nil else { throw .invalidObjectType }
                return type
            } ?? tree.newCustomType()
            tree.insert(ClassInfo(type: type, name: name, parent: isAttribute ? .attribute : .element, isCustom: true,
                                  make: nil, codable: nil, element: nil, isElement: true, readElement: read))
            return type
        }
    }

    /// Registers a class by its name alone, for classes known only when the program runs, as
    /// `Q3XObjectHierarchy_RegisterClass` registers a C program's: below `parent`, which must be in the tree, and
    /// given a type of its own, which it returns. Its objects are Swift objects of a class that answers the type as
    /// its leaf type. `read` makes one from its data in a metafile; without it, the metafile's object is passed
    /// over.
    public static func register(className name: String, parent: Q3ObjectType,
                                read: (@Sendable (inout Q3MetafileReader) throws(Q3Error) -> Q3SharedObject)?)
        throws(Q3Error) -> Q3ObjectType {
        try tree.withLock { (tree: inout Tree) throws(Q3Error) -> Q3ObjectType in
            guard !name.isEmpty, tree.typesByName[name] == nil else { throw .invalidObjectName }
            guard tree.classes[parent] != nil else { throw .invalidObjectClass }
            let type = tree.newCustomType()
            tree.insert(ClassInfo(type: type, name: name, parent: parent, isCustom: true, make: nil, codable: nil,
                                  element: nil, readObject: read))
            return type
        }
    }

    /// Whether the type is an element type an application registered.
    public static func isCustomElement(_ type: Q3ObjectType) -> Bool {
        tree.withLock { $0.classes[type]?.isElement ?? false }
    }

    static func register(_ info: ClassInfo) throws(Q3Error) {
        try tree.withLock { (tree: inout Tree) throws(Q3Error) in
            guard info.type != .invalid, tree.classes[info.type] == nil else { throw .invalidObjectType }
            guard !info.name.isEmpty, tree.typesByName[info.name] == nil else { throw .invalidObjectName }
            guard let parent = info.parent, tree.classes[parent] != nil else { throw .invalidObjectClass }
            tree.insert(info)
        }
    }

    /// `Q3XObjectHierarchy_UnregisterClass`: only a custom class, and only one no other class derives from.
    public static func unregister(_ type: Q3ObjectType) throws(Q3Error) {
        try tree.withLock { (tree: inout Tree) throws(Q3Error) in
            guard let info = tree.classes[type] else { throw .invalidObjectType }
            guard info.isCustom else { throw .invalidObjectClass }
            guard !tree.classes.values.contains(where: { $0.parent == type }) else { throw .objectClassInUse }
            tree.classes[type] = nil
            tree.typesByName[info.name] = nil
        }
    }

    /// The type a custom element is registered under.
    static func elementType<E: Q3CustomElement>(_ element: E.Type) -> Q3ObjectType? {
        tree.withLock { tree in
            tree.typesByName[E.elementName].flatMap { type in tree.classes[type]?.element == E.self ? type : nil }
        }
    }

    // MARK: QuickDraw 3D's classes

    private static func builtInTree() -> Tree {
        var tree = Tree()
        func add(_ type: Q3ObjectType, _ name: String, _ parent: Q3ObjectType?) {
            tree.insert(ClassInfo(type: type, name: name, parent: parent, isCustom: false, make: nil, codable: nil, element: nil))
        }
        // Roots
        add(.view, "View", nil)
        add(.element, "Element", nil)
        add(.attribute, "Attribute", .element)
        add(Q3ObjectType("csgi"), "InteractiveCSGId", .attribute)
        add(.pick, "Pick", nil)
        add(.shared, "SharedObject", nil)
        // Picks
        add(.windowPointPick, "WindowPointPick", .pick)
        add(.windowRectPick, "WindowRectPick", .pick)
        add(.worldRayPick, "WorldRayPick", .pick)
        // Shared
        for (type, name) in [(Q3ObjectType.renderer, "Renderer"), (.shape, "Shape"), (.set, "Set"), (.drawContext, "DrawContext"),
                             (.texture, "Texture"), (.storage, "Storage"), (.file, "File"), (.endGroup, "EndGroup"),
                             (.viewHints, "ViewHints"), (.shapePart, "ShapePart"), (.string, "String"),
                             (.controllerState, "ControllerState"), (.tracker, "Tracker")] {
            add(type, name, .shared)
        }
        add(.cString, "CString", .string)
        add(.genericRenderer, "GenericRenderer", .renderer)
        add(.interactiveRenderer, "InteractiveRenderer", .renderer)
        add(.wireFrameRenderer, "WireFrame", .renderer)
        add(.openGLRenderer, "OpenGLRenderer", .renderer)
        add(.attributeSet, "AttributeSet", .set)
        add(.pixmapDrawContext, "PixmapDrawContext", .drawContext)
        add(.macintoshDrawContext, "MacDrawContext", .drawContext)
        add(.genericDrawContext, "GenericDrawContext", .drawContext)
        add(.pixmapTexture, "PixmapTexture", .texture)
        add(.mipmapTexture, "MipmapTexture", .texture)
        add(.compressedPixmapTexture, "CompressedPixmapTexture", .texture)
        add(.memoryStorage, "Memory", .storage)
        add(.pathStorage, "Quesa:Storage:Path", .storage)
        add(.handleStorage, "Handle", .memoryStorage)
        add(.macintoshStorage, "Macintosh", .storage)
        add(.fsSpecStorage, "FSSpec", .macintoshStorage)
        add(.unixStorage, "Unix", .storage)
        add(.unixPathStorage, "UnixPath", .unixStorage)
        add(.meshPart, "MeshShapePart", .shapePart)
        add(.meshFacePart, "MeshFacePart", .meshPart)
        add(.meshEdgePart, "MeshEdgePart", .meshPart)
        add(.meshVertexPart, "MeshVertexPart", .meshPart)
        // Shapes
        for (type, name) in [(Q3ObjectType.geometry, "Geometry"), (.shader, "Shader"), (.style, "Style"), (.transform, "Transform"),
                             (.light, "Light"), (.camera, "Camera"), (.stateOperator, "StateOperator"), (.group, "Group"),
                             (.unknown, "Unknown")] {
            add(type, name, .shape)
        }
        add(.unknownText, "UnknownText", .unknown)
        add(.unknownBinary, "UnknownBinary", .unknown)
        for (type, name) in [(Q3ObjectType.box, "Box"), (.generalPolygon, "GeneralPolygon"), (.line, "Line"), (.marker, "Marker"),
                             (.pixmapMarker, "PixmapMarker"), (.mesh, "Mesh"), (.nurbCurve, "NURBCurve"), (.nurbPatch, "NURBPatch"),
                             (.point, "Point"), (.polygon, "Polygon"), (.polyLine, "PolyLine"), (.triangle, "Triangle"),
                             (.triGrid, "TriGrid"), (.cone, "Cone"), (.cylinder, "Cylinder"), (.disk, "Disk"), (.ellipse, "Ellipse"),
                             (.ellipsoid, "Ellipsoid"), (.polyhedron, "Polyhedron"), (.torus, "Torus"), (.triMesh, "TriMesh")] {
            add(type, name, .geometry)
        }
        add(.surfaceShader, "SurfaceShader", .shader)
        add(.illuminationShader, "IlluminationShader", .shader)
        add(.textureShader, "TextureShader", .surfaceShader)
        for (type, name) in [(Q3ObjectType.phongIllumination, "PhongIllumination"), (.lambertIllumination, "LambertIllumination"),
                             (.nullIllumination, "NULLIllumination"), (.nondirectionalIllumination, "NondirectionalIllumination")] {
            add(type, name, .illuminationShader)
        }
        for (type, name) in [(Q3ObjectType.backfacingStyle, "BackfacingStyle"), (.interpolationStyle, "InterpolationStyle"),
                             (.fillStyle, "FillStyle"), (.pickIDStyle, "PickIDStyle"), (.castShadowsStyle, "CastShadowsStyle"),
                             (.receiveShadowsStyle, "ReceiveShadowsStyle"), (.highlightStyle, "HighlightStyle"),
                             (.subdivisionStyle, "SubdivisionStyle"), (.orientationStyle, "OrientationStyle"),
                             (.pickPartsStyle, "PickPartsStyle"), (.antiAliasStyle, "AntiAliasStyle"), (.fogStyle, "FogStyle")] {
            add(type, name, .style)
        }
        for (type, name) in [(Q3ObjectType.matrixTransform, "Matrix"), (.scaleTransform, "Scale"), (.translateTransform, "Translate"),
                             (.rotateTransform, "Rotate"), (.rotateAboutPointTransform, "RotateAboutPoint"),
                             (.rotateAboutAxisTransform, "RotateAboutAxis"), (.quaternionTransform, "Quaternion"),
                             (.resetTransform, "Reset")] {
            add(type, name, .transform)
        }
        for (type, name) in [(Q3ObjectType.ambientLight, "AmbientLight"), (.directionalLight, "DirectionalLight"),
                             (.pointLight, "PointLight"), (.spotLight, "SpotLight")] {
            add(type, name, .light)
        }
        add(.orthographicCamera, "OrthographicCamera", .camera)
        add(.viewPlaneCamera, "ViewPlaneCamera", .camera)
        add(.viewAngleAspectCamera, "ViewAngleCamera", .camera)
        add(.push, "Push", .stateOperator)
        add(.pop, "Pop", .stateOperator)
        add(.displayGroup, "DisplayGroup", .group)
        add(.lightGroup, "LightGroup", .group)
        add(.infoGroup, "InfoGroup", .group)
        add(.orderedDisplayGroup, "OrderedDisplayGroup", .displayGroup)
        add(.ioProxyDisplayGroup, "IOProxyDisplayGroup", .displayGroup)
        // Apple's custom elements, with types of their own outside those programs use.
        func add<E: Q3CustomElement>(_ element: E.Type, _ type: UInt32) {
            tree.insert(ClassInfo(type: Q3ObjectType(rawValue: Int32(bitPattern: type)), name: E.elementName, parent: .element,
                                  isCustom: false, make: nil, codable: nil, element: E.self, isElement: true,
                                  readElement: { reader throws(Q3Error) in try E(from: &reader) }))
        }
        add(Q3NameElement.self, 0xF065_6E61)
        add(Q3URLElement.self, 0xF065_7572)
        add(Q3WireElement.self, 0xF065_7769)
        return tree
    }
}

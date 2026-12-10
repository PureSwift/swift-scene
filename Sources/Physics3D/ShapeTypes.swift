//
//  ShapeTypes.swift
//  Physics3D
//
//  The shape types of Box3D's types.h (filters, surface materials and shape
//  types) and shape.h (the shape itself), laid out as C lays them out.
//  SPDX-FileCopyrightText: 2025 Erin Catto
//  SPDX-License-Identifier: MIT
//
//  A C union is `b3ShapeUnion`: bytes the size and alignment of C's union,
//  read and written through typed properties. Writing one member leaves the
//  rest of the bytes as they were, as in C.
//

/// This is used to filter collision on shapes. It affects shape-vs-shape collision
/// and shape-versus-query collision (such as b3World_CastRay).
public struct b3Filter: Sendable {
    /// The collision category bits. Normally you would just set one bit.
    public var categoryBits: UInt64
    /// The collision mask bits. This states the categories that this
    /// shape would accept for collision.
    public var maskBits: UInt64
    /// Collision groups allow a certain group of objects to never collide (negative)
    /// or always collide (positive). A group index of zero has no effect.
    public var groupIndex: Int32

    @inline(__always)
    public init(categoryBits: UInt64 = 0, maskBits: UInt64 = 0, groupIndex: Int32 = 0) {
        self.categoryBits = categoryBits
        self.maskBits = maskBits
        self.groupIndex = groupIndex
    }
}

public let B3_DEFAULT_CATEGORY_BITS: UInt64 = UInt64.max
public let B3_DEFAULT_MASK_BITS: UInt64 = UInt64.max

/// Use this to initialize your filter
public func b3DefaultFilter() -> b3Filter {
    b3Filter(categoryBits: B3_DEFAULT_CATEGORY_BITS, maskBits: B3_DEFAULT_MASK_BITS, groupIndex: 0)
}

/// Surface materials allow chain shapes to have per segment surface properties.
public struct b3SurfaceMaterial: Sendable {
    /// The Coulomb (dry) friction coefficient, usually in the range [0,1].
    public var friction: Float
    /// The coefficient of restitution (bounce) usually in the range [0,1].
    public var restitution: Float
    /// The rolling resistance usually in the range [0,1]. This is only used for spheres and
    /// capsules.
    public var rollingResistance: Float
    /// The tangent velocity for conveyor belts. This is local to the shape and will be projected
    /// onto the contact surface.
    public var tangentVelocity: b3Vec3
    /// User material identifier. This is passed with query results and to friction and restitution
    /// combining functions. It is not used internally.
    public var userMaterialId: UInt64
    /// Custom debug draw color. Ignored if 0. The low 24 bits are RGB. The high byte may
    /// carry a b3DebugMaterial preset, see b3MakeDebugColor.
    public var customColor: UInt32
    /// Explicit padding. Must be zero.
    public var padding: UInt32

    @inline(__always)
    public init(
        friction: Float = 0, restitution: Float = 0, rollingResistance: Float = 0, tangentVelocity: b3Vec3 = b3Vec3(),
        userMaterialId: UInt64 = 0, customColor: UInt32 = 0, padding: UInt32 = 0
    ) {
        self.friction = friction
        self.restitution = restitution
        self.rollingResistance = rollingResistance
        self.tangentVelocity = tangentVelocity
        self.userMaterialId = userMaterialId
        self.customColor = customColor
        self.padding = padding
    }
}

/// Use this to initialize your surface material
public func b3DefaultSurfaceMaterial() -> b3SurfaceMaterial {
    b3SurfaceMaterial(friction: 0.6)
}

/// Shape type
public struct b3ShapeType: Equatable, Sendable {
    public var rawValue: UInt32

    @inline(__always)
    public init(rawValue: UInt32) {
        self.rawValue = rawValue
    }
}

/// A capsule is an extruded sphere
public let b3_capsuleShape = b3ShapeType(rawValue: 0)
/// A baked compound shape composed of spheres, capsules, hulls, and meshes
public let b3_compoundShape = b3ShapeType(rawValue: 1)
/// A height field useful for terrain
public let b3_heightShape = b3ShapeType(rawValue: 2)
/// A convex hull
public let b3_hullShape = b3ShapeType(rawValue: 3)
/// A triangle soup
public let b3_meshShape = b3ShapeType(rawValue: 4)
/// A sphere with an offset
public let b3_sphereShape = b3ShapeType(rawValue: 5)
/// The number of shape types
public let b3_shapeTypeCount = b3ShapeType(rawValue: 6)

/// The bytes of a C union of shapes: 32 bytes, aligned to 8, the size of the
/// largest member (a capsule) rounded up to the alignment of the pointers.
public struct b3ShapeUnion {
    var storage: (UInt64, UInt64, UInt64, UInt64)

    @inline(__always)
    public init() {
        storage = (0, 0, 0, 0)
    }

    @inline(__always)
    func load<T>(_ type: T.Type) -> T {
        withUnsafeBytes(of: storage) { $0.load(as: T.self) }
    }

    @inline(__always)
    mutating func store<T>(_ value: T) {
        withUnsafeMutableBytes(of: &storage) { $0.storeBytes(of: value, as: T.self) }
    }

    var capsule: b3Capsule {
        get { load(b3Capsule.self) }
        set { store(newValue) }
    }

    var sphere: b3Sphere {
        get { load(b3Sphere.self) }
        set { store(newValue) }
    }

    var hull: UnsafePointer<b3HullData>? {
        get { load(UnsafePointer<b3HullData>?.self) }
        set { store(newValue) }
    }

    var mesh: b3Mesh {
        get { load(b3Mesh.self) }
        set { store(newValue) }
    }

    var heightField: UnsafePointer<b3HeightFieldData>? {
        get { load(UnsafePointer<b3HeightFieldData>?.self) }
        set { store(newValue) }
    }

    var compound: UnsafePointer<b3CompoundData>? {
        get { load(UnsafePointer<b3CompoundData>?.self) }
        set { store(newValue) }
    }
}

/// shape.h's flags, kept in `b3Shape.flags`.
struct b3ShapeFlags: Equatable, Sendable {
    var rawValue: UInt32

    @inline(__always)
    init(rawValue: UInt32) {
        self.rawValue = rawValue
    }
}

let b3_enableSensorEvents = b3ShapeFlags(rawValue: 0x01)
let b3_enableContactEvents = b3ShapeFlags(rawValue: 0x02)
let b3_enableCustomFiltering = b3ShapeFlags(rawValue: 0x04)
let b3_enableHitEvents = b3ShapeFlags(rawValue: 0x08)
let b3_enablePreSolveEvents = b3ShapeFlags(rawValue: 0x10)
// 0x20 is free, it was the enlarged AABB flag before the broad-phase marked the tree
let b3_enableSpeculative = b3ShapeFlags(rawValue: 0x40)

/// shape.h's shape. The union's members are properties over `shapeUnion`.
struct b3Shape {
    var id: Int32 = 0
    var bodyId: Int32 = 0
    var prevShapeId: Int32 = 0
    var nextShapeId: Int32 = 0
    var sensorIndex: Int32 = 0
    var proxyKey: Int32 = 0
    var type: b3ShapeType = b3_capsuleShape
    var density: Float = 0
    var explosionScale: Float = 0
    var aabbMargin: Float = 0

    var aabb: b3AABB = b3AABB()
    var localCentroid: b3Vec3 = b3Vec3()

    var materialCount: Int32 = 0
    var material: b3SurfaceMaterial = b3SurfaceMaterial()
    var materials: UnsafeMutablePointer<b3SurfaceMaterial>? = nil

    var filter: b3Filter = b3Filter()
    var userData: UnsafeMutableRawPointer? = nil
    var userShape: UnsafeMutableRawPointer? = nil

    var nameId: UInt32 = 0
    var generation: UInt16 = 0

    // b3ShapeFlags
    var flags: UInt8 = 0

    var shapeUnion: b3ShapeUnion = b3ShapeUnion()

    init() {}

    var capsule: b3Capsule {
        get { shapeUnion.capsule }
        set { shapeUnion.capsule = newValue }
    }

    var sphere: b3Sphere {
        get { shapeUnion.sphere }
        set { shapeUnion.sphere = newValue }
    }

    var hull: UnsafePointer<b3HullData>? {
        get { shapeUnion.hull }
        set { shapeUnion.hull = newValue }
    }

    var mesh: b3Mesh {
        get { shapeUnion.mesh }
        set { shapeUnion.mesh = newValue }
    }

    var heightField: UnsafePointer<b3HeightFieldData>? {
        get { shapeUnion.heightField }
        set { shapeUnion.heightField = newValue }
    }

    var compound: UnsafePointer<b3CompoundData>? {
        get { shapeUnion.compound }
        set { shapeUnion.compound = newValue }
    }
}

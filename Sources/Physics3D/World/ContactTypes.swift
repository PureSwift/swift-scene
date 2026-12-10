//
//  ContactTypes.swift
//  Physics3D
//
//  The types of Box3D's contact.h, laid out as C lays them out, and
//  contact.c's register entry. The caches (`b3ContactCache`,
//  `b3TriangleCache`) are in ContactCache.swift; the functions of contact.c
//  come with it. SPDX-FileCopyrightText: 2025 Erin Catto
//  SPDX-License-Identifier: MIT
//
//  C's `enum b3ContactFlags` is a set of `uint32_t` bits, kept in
//  `b3Contact.flags`: its values are `UInt32` constants. contact.c's
//  `b3ManifoldFcn` is commented out in Box3D (the registers keep only
//  whether a pair is supported and which shape is primary), so it isn't
//  here either.
//

// MARK: b3ContactFlags

/// Set when the solid shapes are touching.
let b3_contactTouchingFlag: UInt32 = 0x0000_0001

/// Contact has a hit event
let b3_contactHitEventFlag: UInt32 = 0x0000_0002

/// This contact wants contact events
let b3_contactEnableContactEvents: UInt32 = 0x0000_0004

/// This is contact is between a dynamic and static body
let b3_contactStaticFlag: UInt32 = 0x0000_0008

let b3_contactRecycleFlag: UInt32 = 0x0000_0010

/// Set when the shapes are touching
let b3_simTouchingFlag: UInt32 = 0x0001_0000

/// This contact no longer has overlapping AABBs
let b3_simDisjoint: UInt32 = 0x0002_0000

/// This contact started touching
let b3_simStartedTouching: UInt32 = 0x0004_0000

/// This contact stopped touching
let b3_simStoppedTouching: UInt32 = 0x0008_0000

/// This contact has a hit event
let b3_simEnableHitEvent: UInt32 = 0x0010_0000

/// This contact wants pre-solve events
let b3_simEnablePreSolveEvents: UInt32 = 0x0020_0000

/// This is a mesh contact
let b3_simMeshContact: UInt32 = 0x0040_0000

/// Relative transform is cached for contact recycling
let b3_relativeTransformValid: UInt32 = 0x0080_0000

/// Enable speculative contact points
let b3_enableSpeculativePoints: UInt32 = 0x0100_0000

// MARK: Types

/// A contact edge is used to connect bodies and contacts together
/// in a contact graph where each body is a node and each contact
/// is an edge. A contact edge belongs to a doubly linked list
/// maintained in each attached body. Each contact has two contact
/// edges, one for each attached body.
struct b3ContactEdge {
    var bodyId: Int32 = 0
    var prevKey: Int32 = 0
    var nextKey: Int32 = 0
}

struct b3MeshContact {
    var triangleCache = b3Array<b3TriangleCache>()
    var queryBounds = b3AABB()
}

struct b3ConvexContact {
    var cache = b3ContactCache()
}

/// C's anonymous union of `b3Contact`: a convex contact or a mesh contact,
/// 40 bytes aligned to 8 (the mesh contact). Writing one member leaves the
/// rest of the bytes as they were, as in C.
struct b3ContactUnion {
    var storage: (UInt64, UInt64, UInt64, UInt64, UInt64)

    @inline(__always)
    init() {
        storage = (0, 0, 0, 0, 0)
    }

    @inline(__always)
    func load<T>(_ type: T.Type) -> T {
        withUnsafeBytes(of: storage) { $0.load(as: T.self) }
    }

    @inline(__always)
    mutating func store<T>(_ value: T) {
        withUnsafeMutableBytes(of: &storage) { $0.storeBytes(of: value, as: T.self) }
    }

    var convexContact: b3ConvexContact {
        @inline(__always) get { load(b3ConvexContact.self) }
        @inline(__always) set { store(newValue) }
    }

    var meshContact: b3MeshContact {
        @inline(__always) get { load(b3MeshContact.self) }
        @inline(__always) set { store(newValue) }
    }
}

/// Represents the persistent interaction between two shapes
struct b3Contact {
    /// index of simulation set stored in b3World
    /// B3_NULL_INDEX when slot is free
    var setIndex: Int32 = 0

    /// index into the constraint graph color array
    /// B3_NULL_INDEX for non-touching or sleeping contacts
    /// B3_NULL_INDEX when slot is free
    var colorIndex: Int32 = 0

    /// contact index within set or graph color
    /// B3_NULL_INDEX when slot is free
    var localIndex: Int32 = 0

    var edges = FixedArray2(repeating: b3ContactEdge())
    var shapeIdA: Int32 = 0
    var shapeIdB: Int32 = 0
    var childIndex: Int32 = 0

    /// A contact only belongs to an island if touching, otherwise B3_NULL_INDEX.
    var islandId: Int32 = 0

    /// Index into the island's contacts array for O(1) swap-removal.
    /// B3_NULL_INDEX when not in an island.
    var islandIndex: Int32 = 0

    /// Back index into b3World::contacts
    var contactId: Int32 = 0

    /// Encoded body sim indices to avoid a cache miss accessing the body in the narrow phase.
    var encodedBodySimA: Int32 = 0
    var encodedBodySimB: Int32 = 0

    /// b3ContactFlags
    var flags: UInt32 = 0

    /// todo embed single manifold with ability to allocate overfloat, use union.
    var manifolds: UnsafeMutablePointer<b3Manifold>? = nil
    var manifoldCount: Int32 = 0

    /// Cache for contact recycling.
    var cachedRotationA = b3Quat()
    var cachedRotationB = b3Quat()
    var cachedRelativePose = b3Transform()

    /// Mixed friction and restitution
    var friction: Float = 0

    /// Usage determined by b3_simMeshContact in simFlags. The union's
    /// members are properties over it.
    var contactUnion = b3ContactUnion()

    var restitution: Float = 0
    var rollingResistance: Float = 0
    var tangentVelocity = b3Vec3()

    /// This is monotonically advanced when a contact is allocated in this slot
    /// Used to check for invalid b3ContactId
    var generation: UInt32 = 0

    var convexContact: b3ConvexContact {
        @inline(__always) get { contactUnion.convexContact }
        @inline(__always) set { contactUnion.convexContact = newValue }
    }

    var meshContact: b3MeshContact {
        @inline(__always) get { contactUnion.meshContact }
        @inline(__always) set { contactUnion.meshContact = newValue }
    }
}

extension UnsafeMutablePointer where Pointee == b3Contact {
    // C's `&contact->convexContact` and `&contact->meshContact`: a union member in place.

    @inline(__always)
    var convexContact: UnsafeMutablePointer<b3ConvexContact> {
        UnsafeMutableRawPointer(b3Address(of: &pointee.contactUnion)).assumingMemoryBound(to: b3ConvexContact.self)
    }

    @inline(__always)
    var meshContact: UnsafeMutablePointer<b3MeshContact> {
        UnsafeMutableRawPointer(b3Address(of: &pointee.contactUnion)).assumingMemoryBound(to: b3MeshContact.self)
    }
}

struct b3ContactSpec {
    var contactId: Int32 = 0

    /// Start of the global manifold constraint array
    var manifoldStart: Int32 = 0
    var manifoldCount: UInt16 = 0

    /// C's tail padding, so the size is C's.
    private var tailPadding: UInt16 = 0

    @inline(__always)
    init(contactId: Int32 = 0, manifoldStart: Int32 = 0, manifoldCount: UInt16 = 0) {
        self.contactId = contactId
        self.manifoldStart = manifoldStart
        self.manifoldCount = manifoldCount
    }
}

/// contact.c's `struct b3ContactRegister`, an entry of its `s_registers`
/// table.
struct b3ContactRegister {
    // b3ManifoldFcn* fcn;
    var supported: Bool = false
    var primary: Bool = false
}

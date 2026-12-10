//
//  BodyTypes.swift
//  Physics3D
//
//  The types of Box3D's body.h, laid out as C lays them out, and its static
//  inline functions. The functions of body.c come with it.
//  SPDX-FileCopyrightText: 2025 Erin Catto
//  SPDX-License-Identifier: MIT
//
//  C's `enum b3BodyFlags` is a set of `uint32_t` bits, kept in the `flags`
//  fields: its values are `UInt32` constants, as Physics2D has them.
//

// MARK: b3BodyFlags

let b3_fixedRotation: UInt32 = 0x0000_0001

/// This flag is used for debug draw and contact recycling. Only lives on b3BodySim.
let b3_isFast: UInt32 = 0x0000_0002

/// This dynamic body does a final CCD pass against all body types, but not other bullets
let b3_isBullet: UInt32 = 0x0000_0004

/// This body was speed capped in the current time step
let b3_isSpeedCapped: UInt32 = 0x0000_0008

/// This body had a time of impact event in the current time step (body sim only)
let b3_hadTimeOfImpact: UInt32 = 0x0000_0010

/// This body has no limit on angular velocity
let b3_allowFastRotation: UInt32 = 0x0000_0020

/// This bullet body needs to have its AABB increased. Needed because bullets don't follow
/// the standard broad-phase update.
let b3_enlargeBulletBounds: UInt32 = 0x0000_0040

/// This body is dynamic so the solver should write to it.
/// This prevents writing to kinematic bodies that causes a multithreaded sharing
/// cache coherence problem even when the values are not changing.
/// Used for b3BodyState flags.
let b3_dynamicFlag: UInt32 = 0x0000_0080

let b3_enableSleep: UInt32 = 0x0000_0100

let b3_enableContactRecycling: UInt32 = 0x0000_0200

/// The user deferred mass computation via the updateBodyMass shape option and mass
/// data still hasn't been set.
let b3_dirtyMass: UInt32 = 0x0000_0400

let b3_enableGyroscopicTorque: UInt32 = 0x0000_0800

/// These flags are transient per time step. These may be different across b3Body, b3BodySim, and b3BodyState.
let b3_bodyTransientFlags: UInt32 = b3_isSpeedCapped | b3_hadTimeOfImpact

// MARK: Types

/// Body organizational details that are not used in the solver.
struct b3Body {
    var userData: UnsafeMutableRawPointer? = nil

    /// index of solver set stored in b3World
    /// may be B3_NULL_INDEX
    var setIndex: Int32 = 0

    /// body sim and state index within set
    /// may be B3_NULL_INDEX
    var localIndex: Int32 = 0

    /// [31 : contactId | 1 : edgeIndex]
    var headContactKey: Int32 = 0
    var contactCount: Int32 = 0

    /// todo maybe move this to the body sim
    var headShapeId: Int32 = 0
    var shapeCount: Int32 = 0

    var headChainId: Int32 = 0

    /// [31 : jointId | 1 : edgeIndex]
    var headJointKey: Int32 = 0
    var jointCount: Int32 = 0

    /// All enabled dynamic and kinematic bodies are in an island.
    var islandId: Int32 = 0

    /// Index into the island's bodies array for O(1) swap-removal.
    /// B3_NULL_INDEX when not in an island.
    var islandIndex: Int32 = 0

    var sleepThreshold: Float = 0
    var sleepTime: Float = 0
    var sleepVelocity: Float = 0
    var safetyFactor: Float = 0
    var mass: Float = 0

    /// this is used to adjust the fellAsleep flag in the body move array
    var bodyMoveIndex: Int32 = 0

    var id: Int32 = 0

    /// b3BodyFlags
    var flags: UInt32 = 0
    var nameId: UInt32 = 0

    var type: b3BodyType = b3_staticBody

    /// This is monotonically advanced when a body is allocated in this slot
    /// Used to check for invalid b3BodyId
    var generation: UInt16 = 0

    /// C's tail padding, so the size is C's.
    private var tailPadding: UInt16 = 0
}

/// Body State
/// The body state is designed for fast conversion to and from SIMD via scatter-gather.
/// Only awake dynamic and kinematic bodies have a body state.
/// This is used in the performance critical constraint solver
///
/// See body.h for the design notes on delta rotations.
///
/// 64 bytes
struct b3BodyState {
    var linearVelocity: b3Vec3 // 12
    var padding1: Float

    var angularVelocity: b3Vec3 // 12
    var padding2: Float

    /// Using delta position reduces round-off error far from the origin
    var deltaPosition: b3Vec3 // 12

    /// b3BodyFlags
    /// Important flags: locking, dynamic
    var flags: UInt32 // 4

    /// Using delta rotation because I cannot access the full rotation on static bodies in
    /// the solver and must use zero delta rotation for static bodies (c,s) = (1,0)
    var deltaRotation: b3Quat // 16

    @inline(__always)
    init(
        linearVelocity: b3Vec3 = b3Vec3(), padding1: Float = 0, angularVelocity: b3Vec3 = b3Vec3(), padding2: Float = 0,
        deltaPosition: b3Vec3 = b3Vec3(), flags: UInt32 = 0, deltaRotation: b3Quat = b3Quat()
    ) {
        self.linearVelocity = linearVelocity
        self.padding1 = padding1
        self.angularVelocity = angularVelocity
        self.padding2 = padding2
        self.deltaPosition = deltaPosition
        self.flags = flags
        self.deltaRotation = deltaRotation
    }
}

/// Identity body state, notice the deltaRotation is identity
let b3_identityBodyState = b3BodyState(
    linearVelocity: b3Vec3(x: 0.0, y: 0.0, z: 0.0), padding1: 0.0, angularVelocity: b3Vec3(x: 0.0, y: 0.0, z: 0.0), padding2: 0.0,
    deltaPosition: b3Vec3(x: 0.0, y: 0.0, z: 0.0), flags: 0, deltaRotation: b3Quat(v: b3Vec3(x: 0.0, y: 0.0, z: 0.0), s: 1.0)
)

/// Body simulation data used for integration of position and velocity
/// Transform data used for collision and solver preparation.
struct b3BodySim {
    /// transform for body origin, double translation in large world mode
    var transform = b3WorldTransform()

    /// center of mass position in world space
    var center = b3Pos()

    /// b3BodyFlags
    var flags: UInt32 = 0

    var minExtent: Float = 0
    var maxExtent = b3Vec3()

    /// previous rotation and COM for TOI
    var rotation0 = b3Quat()
    var center0 = b3Pos()

    /// location of center of mass relative to the body origin
    var localCenter = b3Vec3()

    var force = b3Vec3()
    var torque = b3Vec3()

    var invMass: Float = 0

    /// Local space inertia
    var inertia = b3Matrix3()

    /// Rotational inertia about the center of mass. The world space inverse inertia tensor
    /// must be updated whenever the body rotation is modified.
    var invInertiaLocal = b3Matrix3()
    var invInertiaWorld = b3Matrix3()

    var linearDamping: Float = 0
    var angularDamping: Float = 0
    var gravityScale: Float = 0

    /// Index of b3Body
    var bodyId: Int32 = 0
}

// MARK: Inline functions

/// Encode the body sim index for storage in the contact.
@inline(__always)
func b3EncodeBodySimIndex(_ body: UnsafePointer<b3Body>) -> Int32 {
    if body.pointee.setIndex == b3_awakeSet {
        return body.pointee.localIndex
    }

    if body.pointee.setIndex == b3_staticSet {
        return -(body.pointee.localIndex + 2)
    }

    return B3_NULL_INDEX
}

@inline(__always)
func b3IsStaticSimIndex(_ encodedBodySimIndex: Int32) -> Bool {
    encodedBodySimIndex < B3_NULL_INDEX
}

@inline(__always)
func b3DecodeAwakeIndex(_ encodedBodySimIndex: Int32) -> Int32 {
    encodedBodySimIndex >= 0 ? encodedBodySimIndex : B3_NULL_INDEX
}

@inline(__always)
func b3SleepBodySimIndex(_ encodedBodySimIndex: Int32) -> Int32 {
    encodedBodySimIndex >= 0 ? B3_NULL_INDEX : encodedBodySimIndex
}

/// Make a sweep relative to a base position to keep TOI in float precision far from the origin.
@inline(__always)
func b3MakeRelativeSweep(_ bodySim: UnsafePointer<b3BodySim>, _ base: b3Pos) -> b3Sweep {
    var s = b3Sweep()
    s.c1 = b3SubPos(bodySim.pointee.center0, base)
    s.c2 = b3SubPos(bodySim.pointee.center, base)
    s.q1 = bodySim.pointee.rotation0
    s.q2 = bodySim.pointee.transform.q
    s.localCenter = bodySim.pointee.localCenter
    return s
}

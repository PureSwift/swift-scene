//
//  MathTypes.swift
//  Physics3D
//
//  The types and constants of Box3D's math_functions.h.
//  SPDX-FileCopyrightText: 2025 Erin Catto
//  SPDX-License-Identifier: MIT
//

/// https://en.wikipedia.org/wiki/Pi
public let B3_PI: Float = 3.14159265359

/// Convenience macro to convert from degrees to radians.
public let B3_DEG_TO_RAD: Float = 0.01745329251

/// Convenience macro to convert from radians to degrees.
public let B3_RAD_TO_DEG: Float = 57.2957795131

/// Minimum scale used for scaling collision meshes, etc.
public let B3_MIN_SCALE: Float = 0.01

/// A 2D vector.
public struct b3Vec2: Equatable, Sendable {
    public var x: Float
    public var y: Float

    @inline(__always)
    public init(x: Float = 0, y: Float = 0) {
        self.x = x
        self.y = y
    }
}

/// A 3D vector.
public struct b3Vec3: Equatable, Sendable {
    public var x: Float
    public var y: Float
    public var z: Float

    @inline(__always)
    public init(x: Float = 0, y: Float = 0, z: Float = 0) {
        self.x = x
        self.y = y
        self.z = z
    }
}

/// Cosine and sine pair.
/// This uses a custom implementation designed for cross-platform determinism.
public struct b3CosSin: Equatable, Sendable {
    /// cosine and sine
    public var cosine: Float
    public var sine: Float

    @inline(__always)
    public init(cosine: Float = 0, sine: Float = 0) {
        self.cosine = cosine
        self.sine = sine
    }
}

/// A quaternion.
public struct b3Quat: Equatable, Sendable {
    public var v: b3Vec3
    public var s: Float

    @inline(__always)
    public init(v: b3Vec3 = b3Vec3(), s: Float = 0) {
        self.v = v
        self.s = s
    }
}

/// A rigid transform.
public struct b3Transform: Equatable, Sendable {
    public var p: b3Vec3
    public var q: b3Quat

    @inline(__always)
    public init(p: b3Vec3 = b3Vec3(), q: b3Quat = b3Quat()) {
        self.p = p
        self.q = q
    }
}

/// A world position: a `b3Vec3`, as in Box3D's single precision build.
public typealias b3Pos = b3Vec3

/// A world transform: a `b3Transform`, as in Box3D's single precision build.
public typealias b3WorldTransform = b3Transform

/// A 3x3 matrix.
public struct b3Matrix3: Equatable, Sendable {
    public var cx: b3Vec3
    public var cy: b3Vec3
    public var cz: b3Vec3

    @inline(__always)
    public init(cx: b3Vec3 = b3Vec3(), cy: b3Vec3 = b3Vec3(), cz: b3Vec3 = b3Vec3()) {
        self.cx = cx
        self.cy = cy
        self.cz = cz
    }
}

/// Axis aligned bounding box.
public struct b3AABB: Equatable, Sendable {
    public var lowerBound: b3Vec3
    public var upperBound: b3Vec3

    @inline(__always)
    public init(lowerBound: b3Vec3 = b3Vec3(), upperBound: b3Vec3 = b3Vec3()) {
        self.lowerBound = lowerBound
        self.upperBound = upperBound
    }
}

/// A plane.
/// separation = dot(normal, point) - offset
public struct b3Plane: Equatable, Sendable {
    public var normal: b3Vec3
    public var offset: Float

    @inline(__always)
    public init(normal: b3Vec3 = b3Vec3(), offset: Float = 0) {
        self.normal = normal
        self.offset = offset
    }
}

/// The closest points between to segments or infinite lines.
public struct b3SegmentDistanceResult: Equatable, Sendable {
    public var point1: b3Vec3
    public var fraction1: Float
    public var point2: b3Vec3
    public var fraction2: Float

    @inline(__always)
    public init(point1: b3Vec3 = b3Vec3(), fraction1: Float = 0, point2: b3Vec3 = b3Vec3(), fraction2: Float = 0) {
        self.point1 = point1
        self.fraction1 = fraction1
        self.point2 = point2
        self.fraction2 = fraction2
    }
}

public let b3Vec3_zero = b3Vec3(x: 0, y: 0, z: 0)
public let b3Vec3_one = b3Vec3(x: 1, y: 1, z: 1)
public let b3Vec3_axisX = b3Vec3(x: 1, y: 0, z: 0)
public let b3Vec3_axisY = b3Vec3(x: 0, y: 1, z: 0)
public let b3Vec3_axisZ = b3Vec3(x: 0, y: 0, z: 1)
public let b3Quat_identity = b3Quat(v: b3Vec3(x: 0, y: 0, z: 0), s: 1)
public let b3Transform_identity = b3Transform(p: b3Vec3(x: 0, y: 0, z: 0), q: b3Quat(v: b3Vec3(x: 0, y: 0, z: 0), s: 1))
public let b3Mat3_zero = b3Matrix3(cx: b3Vec3(x: 0, y: 0, z: 0), cy: b3Vec3(x: 0, y: 0, z: 0), cz: b3Vec3(x: 0, y: 0, z: 0))
public let b3Mat3_identity = b3Matrix3(cx: b3Vec3(x: 1, y: 0, z: 0), cy: b3Vec3(x: 0, y: 1, z: 0), cz: b3Vec3(x: 0, y: 0, z: 1))
public let b3Pos_zero = b3Pos(x: 0, y: 0, z: 0)
public let b3WorldTransform_identity = b3WorldTransform(p: b3Vec3(x: 0, y: 0, z: 0), q: b3Quat(v: b3Vec3(x: 0, y: 0, z: 0), s: 1))

/// `FLT_EPSILON`
let FLT_EPSILON: Float = .ulpOfOne

/// `FLT_MAX`
let FLT_MAX: Float = .greatestFiniteMagnitude

/// `FLT_MIN`: the least positive normal `Float`.
let FLT_MIN: Float = .leastNormalMagnitude

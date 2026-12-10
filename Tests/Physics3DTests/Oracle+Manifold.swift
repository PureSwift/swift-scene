//
//  Oracle+Manifold.swift
//  Physics3DTests
//
//  Box3D's manifold.h types against Physics3D's, random inputs for
//  manifold.c and mover.c, and Box3D's hulls to find incident faces on.
//

import CBox3D
import CBox3DInternal
@testable import Physics3D

extension C {

    /// manifold.h's types, as `layouts` has them.
    static let manifoldLayouts: [(String, Int, Int, Int, Int, Int)] = [
        manifoldRow(Physics3D.b3SeparatingAxis.self, CBox3DInternal.b3SeparatingAxis.self),
        manifoldRow(Physics3D.b3AxisQuery.self, CBox3DInternal.b3AxisQuery.self),
        manifoldRow(Physics3D.b3ClipVertex.self, CBox3DInternal.b3ClipVertex.self),
        manifoldRow(Physics3D.b3FeatureOwner.self, CBox3DInternal.b3FeatureOwner.self),
    ]

    /// manifold.h's field offsets, as `offsets` has them.
    static let manifoldOffsets: [(String, Int?, Int?)] = [
        ("b3SeparatingAxis.separation", MemoryLayout<Physics3D.b3SeparatingAxis>.offset(of: \.separation), MemoryLayout<CBox3DInternal.b3SeparatingAxis>.offset(of: \.separation)),
        ("b3SeparatingAxis.indexA", MemoryLayout<Physics3D.b3SeparatingAxis>.offset(of: \.indexA), MemoryLayout<CBox3DInternal.b3SeparatingAxis>.offset(of: \.indexA)),
        ("b3SeparatingAxis.indexB", MemoryLayout<Physics3D.b3SeparatingAxis>.offset(of: \.indexB), MemoryLayout<CBox3DInternal.b3SeparatingAxis>.offset(of: \.indexB)),
        ("b3SeparatingAxis.type", MemoryLayout<Physics3D.b3SeparatingAxis>.offset(of: \.type), MemoryLayout<CBox3DInternal.b3SeparatingAxis>.offset(of: \.type)),
        ("b3AxisQuery.faceB", MemoryLayout<Physics3D.b3AxisQuery>.offset(of: \.faceB), MemoryLayout<CBox3DInternal.b3AxisQuery>.offset(of: \.faceB)),
        ("b3AxisQuery.edge", MemoryLayout<Physics3D.b3AxisQuery>.offset(of: \.edge), MemoryLayout<CBox3DInternal.b3AxisQuery>.offset(of: \.edge)),
        ("b3AxisQuery.separatedFeature", MemoryLayout<Physics3D.b3AxisQuery>.offset(of: \.separatedFeature), MemoryLayout<CBox3DInternal.b3AxisQuery>.offset(of: \.separatedFeature)),
        ("b3ClipVertex.separation", MemoryLayout<Physics3D.b3ClipVertex>.offset(of: \.separation), MemoryLayout<CBox3DInternal.b3ClipVertex>.offset(of: \.separation)),
        ("b3ClipVertex.pair", MemoryLayout<Physics3D.b3ClipVertex>.offset(of: \.pair), MemoryLayout<CBox3DInternal.b3ClipVertex>.offset(of: \.pair)),
    ]

    private static func manifoldRow<S, T>(_ s: S.Type, _ c: T.Type) -> (String, Int, Int, Int, Int, Int) {
        ("\(S.self)", MemoryLayout<S>.size, MemoryLayout<S>.stride, MemoryLayout<T>.stride, MemoryLayout<S>.alignment, MemoryLayout<T>.alignment)
    }

    /// Box3D's hulls, made by its C library, each with a name: boxes,
    /// cylinders, cones, rocks, the complex hull and hulls of random points.
    /// Each is read by Physics3D through the same bytes.
    static func withHulls(seed: UInt64, _ body: (UnsafePointer<Physics3D.b3HullData>, String) -> Void) {
        var r = Random(seed: seed)
        for i in 0 ..< 8 {
            var box = CBox3D.b3MakeBoxHull(r.float(0.05 ... 3), r.float(0.05 ... 3), r.float(0.05 ... 3))
            withUnsafePointer(to: &box) { pointer in
                body(UnsafeRawPointer(pointer).assumingMemoryBound(to: Physics3D.b3HullData.self), "box \(i)")
            }
        }

        var hulls: [(UnsafeMutablePointer<CBox3D.b3HullData>, String)] = []
        for sides in [3, 4, 5, 8, 12, 16, 32] {
            if let hull = CBox3D.b3CreateCylinder(r.float(0.2 ... 3), r.float(0.2 ... 2), r.float(-1 ... 1), Int32(sides)) {
                hulls.append((hull, "cylinder \(sides)"))
            }
            if let hull = CBox3D.b3CreateCone(r.float(0.2 ... 3), r.float(0.2 ... 2), r.float(0 ... 1), Int32(sides)) {
                hulls.append((hull, "cone \(sides)"))
            }
        }
        for i in 0 ..< 4 {
            if let hull = CBox3D.b3CreateRock(r.float(0.2 ... 3)) {
                hulls.append((hull, "rock \(i)"))
            }
        }
        if let hull = CBox3D.b3CreateComplexHull(1.5) {
            hulls.append((hull, "complex"))
        }
        for i in 0 ..< 40 {
            let count = r.int(4 ... 64)
            let points = (0 ..< count).map { _ in reinterpret(r.vec3(-2 ... 2), as: CBox3D.b3Vec3.self) }
            if let hull = CBox3D.b3CreateHull(points, Int32(count), Int32(r.int(4 ... 64))) {
                hulls.append((hull, "points \(i)"))
            }
        }

        for (hull, name) in hulls {
            body(UnsafeRawPointer(hull).assumingMemoryBound(to: Physics3D.b3HullData.self), name)
            CBox3D.b3DestroyHull(hull)
        }
    }
}

extension Random {

    /// A feature pair with each owner shape A or B.
    mutating func featurePair() -> Physics3D.b3FeaturePair {
        Physics3D.b3FeaturePair(owner1: UInt8(int(0 ... 1)), index1: UInt8(int(0 ... 255)), owner2: UInt8(int(0 ... 1)), index2: UInt8(int(0 ... 255)))
    }

    /// A feature pair of any bytes.
    mutating func anyFeaturePair() -> Physics3D.b3FeaturePair {
        Physics3D.b3FeaturePair(owner1: UInt8(int(0 ... 255)), index1: UInt8(int(0 ... 255)), owner2: UInt8(int(0 ... 255)), index2: UInt8(int(0 ... 255)))
    }

    /// A separation from few values, so that the axes tie, or any.
    mutating func separation() -> Float {
        if bool() {
            return [-1.0, -0.5, 0.0, -0.0, 0.5, 1.0, .nan][int(0 ... 6)]
        }
        return float(-2 ... 2, special: true)
    }

    mutating func separatingAxis(_ type: Physics3D.b3SeparatingFeature) -> Physics3D.b3SeparatingAxis {
        Physics3D.b3SeparatingAxis(normal: vec3(-1 ... 1), separation: separation(), indexA: int32(-1 ... 100), indexB: int32(-1 ... 100), type: type)
    }

    mutating func axisQuery() -> Physics3D.b3AxisQuery {
        Physics3D.b3AxisQuery(
            faceA: separatingAxis(Physics3D.b3_faceAxisA),
            faceB: separatingAxis(Physics3D.b3_faceAxisB),
            edge: separatingAxis(Physics3D.b3_edgePairAxis),
            separatedFeature: Physics3D.b3SeparatingFeature(rawValue: UInt32(int(0 ... 8)))
        )
    }

    /// A polygon of `count` clip vertices: random points, points on a small
    /// grid (with `grid`), so that they lie on an axis plane, or special values.
    mutating func clipPolygon(_ count: Int, grid: Bool, special: Bool) -> [Physics3D.b3ClipVertex] {
        (0 ..< count).map { _ in
            let position: Physics3D.b3Vec3
            if grid {
                position = Physics3D.b3Vec3(x: Float(int(-2 ... 2)), y: Float(int(-2 ... 2)), z: Float(int(-2 ... 2)))
            } else {
                position = vec3(-4 ... 4, special: special)
            }
            return Physics3D.b3ClipVertex(position: position, separation: float(-1 ... 1), pair: featurePair())
        }
    }

    /// A plane along an axis at a whole offset, for points on a grid.
    mutating func axisPlane() -> Physics3D.b3Plane {
        var normal = Physics3D.b3Vec3()
        let sign: Float = bool() ? 1 : -1
        switch int(0 ... 2) {
        case 0: normal.x = sign
        case 1: normal.y = sign
        default: normal.z = sign
        }
        return Physics3D.b3Plane(normal: normal, offset: Float(int(-2 ... 2)))
    }

    /// A collision plane, rigid, soft or with no push.
    mutating func collisionPlane() -> Physics3D.b3CollisionPlane {
        let pushLimit: Float
        switch int(0 ... 3) {
        case 0: pushLimit = .greatestFiniteMagnitude
        case 1: pushLimit = 0
        default: pushLimit = float(0 ... 2)
        }
        return Physics3D.b3CollisionPlane(plane: plane(-1 ... 1), pushLimit: pushLimit, push: float(-1 ... 1), clipVelocity: bool())
    }
}

/// Whether two collision planes are the same, field for field.
func samePlane(_ a: Physics3D.b3CollisionPlane, _ b: CBox3D.b3CollisionPlane) -> Bool {
    sameWords(a.plane, b.plane) && same(a.pushLimit, b.pushLimit) && same(a.push, b.push) && a.clipVelocity == b.clipVelocity
}

/// Whether two clip vertices are the same, field for field: the position
/// and separation word by word, the feature pair byte for byte.
func sameClipVertex(_ a: Physics3D.b3ClipVertex, _ b: CBox3DInternal.b3ClipVertex) -> Bool {
    sameWords(a.position, b.position) && same(a.separation, b.separation) && bytes(a.pair) == bytes(b.pair)
}

/// Whether two separating axes are the same, field for field.
func sameAxis(_ a: Physics3D.b3SeparatingAxis, _ b: CBox3DInternal.b3SeparatingAxis) -> Bool {
    sameWords(a.normal, b.normal) && same(a.separation, b.separation) && a.indexA == b.indexA && a.indexB == b.indexB && a.type.rawValue == b.type.rawValue
}

/// A collision plane as Box3D's, field for field: its Swift size is short of
/// C's padded stride, so it isn't reinterpreted.
func toC(_ a: Physics3D.b3CollisionPlane) -> CBox3D.b3CollisionPlane {
    CBox3D.b3CollisionPlane(plane: reinterpret(a.plane), pushLimit: a.pushLimit, push: a.push, clipVelocity: a.clipVelocity)
}

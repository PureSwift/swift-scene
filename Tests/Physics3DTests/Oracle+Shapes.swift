//
//  Oracle+Shapes.swift
//  Physics3DTests
//
//  Box3D's sphere.c and capsule.c functions, from its C library: the ones
//  collision.h declares from CBox3D, the ones its internal shape.h declares
//  from CBox3DInternal's shapes_internal.h. Neither file has a static
//  function. Each takes and returns Physics3D's types.
//

import CBox3D
import CBox3DInternal
@testable import Physics3D

extension C {

    // MARK: Sphere

    static func b3ComputeSphereMass(_ shape: Physics3D.b3Sphere, _ density: Float) -> Physics3D.b3MassData {
        bitcast(withCPointer(shape, CBox3D.b3Sphere.self) { CBox3D.b3ComputeSphereMass($0, density) })
    }

    static func b3ComputeSphereAABB(_ shape: Physics3D.b3Sphere, _ transform: Physics3D.b3Transform) -> Physics3D.b3AABB {
        bitcast(withCPointer(shape, CBox3D.b3Sphere.self) { CBox3D.b3ComputeSphereAABB($0, bitcast(transform)) })
    }

    static func b3ComputeSweptSphereAABB(_ shape: Physics3D.b3Sphere, _ xf1: Physics3D.b3Transform, _ xf2: Physics3D.b3Transform) -> Physics3D.b3AABB {
        bitcast(withCPointer(shape, CBox3D.b3Sphere.self) { CBox3DInternal.b3ComputeSweptSphereAABB($0, bitcast(xf1), bitcast(xf2)) })
    }

    static func b3OverlapSphere(_ shape: Physics3D.b3Sphere, _ shapeTransform: Physics3D.b3Transform, _ proxy: Physics3D.b3ShapeProxy) -> Bool {
        withCPointer(shape, CBox3D.b3Sphere.self) { cShape in
            withCPointer(proxy, CBox3D.b3ShapeProxy.self) { CBox3D.b3OverlapSphere(cShape, bitcast(shapeTransform), $0) }
        }
    }

    static func b3RayCastSphere(_ shape: Physics3D.b3Sphere, _ input: Physics3D.b3RayCastInput) -> Physics3D.b3CastOutput {
        withCPointer(shape, CBox3D.b3Sphere.self) { cShape in
            bitcast(withCPointer(input, CBox3D.b3RayCastInput.self) { CBox3D.b3RayCastSphere(cShape, $0) })
        }
    }

    static func b3RayCastHollowSphere(_ shape: Physics3D.b3Sphere, _ input: Physics3D.b3RayCastInput) -> Physics3D.b3CastOutput {
        withCPointer(shape, CBox3D.b3Sphere.self) { cShape in
            bitcast(withCPointer(input, CBox3D.b3RayCastInput.self) { CBox3D.b3RayCastHollowSphere(cShape, $0) })
        }
    }

    static func b3ShapeCastSphere(_ shape: Physics3D.b3Sphere, _ input: Physics3D.b3ShapeCastInput) -> Physics3D.b3CastOutput {
        withCPointer(shape, CBox3D.b3Sphere.self) { cShape in
            bitcast(withCPointer(input, CBox3D.b3ShapeCastInput.self) { CBox3D.b3ShapeCastSphere(cShape, $0) })
        }
    }

    static func b3CollideMoverAndSphere(
        _ result: inout Physics3D.b3PlaneResult, _ shape: Physics3D.b3Sphere, _ mover: Physics3D.b3Capsule
    ) -> Int32 {
        var cResult: CBox3D.b3PlaneResult = bitcast(result)
        let count = withCPointer(shape, CBox3D.b3Sphere.self) { cShape in
            withCPointer(mover, CBox3D.b3Capsule.self) { CBox3DInternal.b3CollideMoverAndSphere(&cResult, cShape, $0) }
        }
        result = bitcast(cResult)
        return count
    }

    // MARK: Capsule

    static func b3ComputeCapsuleMass(_ shape: Physics3D.b3Capsule, _ density: Float) -> Physics3D.b3MassData {
        bitcast(withCPointer(shape, CBox3D.b3Capsule.self) { CBox3D.b3ComputeCapsuleMass($0, density) })
    }

    static func b3ComputeCapsuleAABB(_ shape: Physics3D.b3Capsule, _ transform: Physics3D.b3Transform) -> Physics3D.b3AABB {
        bitcast(withCPointer(shape, CBox3D.b3Capsule.self) { CBox3D.b3ComputeCapsuleAABB($0, bitcast(transform)) })
    }

    static func b3ComputeSweptCapsuleAABB(_ shape: Physics3D.b3Capsule, _ xf1: Physics3D.b3Transform, _ xf2: Physics3D.b3Transform) -> Physics3D.b3AABB {
        bitcast(withCPointer(shape, CBox3D.b3Capsule.self) { CBox3DInternal.b3ComputeSweptCapsuleAABB($0, bitcast(xf1), bitcast(xf2)) })
    }

    static func b3OverlapCapsule(_ shape: Physics3D.b3Capsule, _ shapeTransform: Physics3D.b3Transform, _ proxy: Physics3D.b3ShapeProxy) -> Bool {
        withCPointer(shape, CBox3D.b3Capsule.self) { cShape in
            withCPointer(proxy, CBox3D.b3ShapeProxy.self) { CBox3D.b3OverlapCapsule(cShape, bitcast(shapeTransform), $0) }
        }
    }

    static func b3RayCastCapsule(_ shape: Physics3D.b3Capsule, _ input: Physics3D.b3RayCastInput) -> Physics3D.b3CastOutput {
        withCPointer(shape, CBox3D.b3Capsule.self) { cShape in
            bitcast(withCPointer(input, CBox3D.b3RayCastInput.self) { CBox3D.b3RayCastCapsule(cShape, $0) })
        }
    }

    static func b3ShapeCastCapsule(_ shape: Physics3D.b3Capsule, _ input: Physics3D.b3ShapeCastInput) -> Physics3D.b3CastOutput {
        withCPointer(shape, CBox3D.b3Capsule.self) { cShape in
            bitcast(withCPointer(input, CBox3D.b3ShapeCastInput.self) { CBox3D.b3ShapeCastCapsule(cShape, $0) })
        }
    }

    static func b3CollideMoverAndCapsule(
        _ result: inout Physics3D.b3PlaneResult, _ shape: Physics3D.b3Capsule, _ mover: Physics3D.b3Capsule
    ) -> Int32 {
        var cResult: CBox3D.b3PlaneResult = bitcast(result)
        let count = withCPointer(shape, CBox3D.b3Capsule.self) { cShape in
            withCPointer(mover, CBox3D.b3Capsule.self) { CBox3DInternal.b3CollideMoverAndCapsule(&cResult, cShape, $0) }
        }
        result = bitcast(cResult)
        return count
    }
}

// MARK: Inputs

extension Random {

    /// A sphere around the origin, sometimes tiny or large.
    mutating func sphere() -> Physics3D.b3Sphere {
        let radius: Float
        switch int(0 ... 7) {
        case 0: radius = float(0.001 ... 0.01)
        case 1: radius = float(2 ... 10)
        default: radius = float(0.05 ... 1.5)
        }
        return Physics3D.b3Sphere(center: vec3(-2 ... 2), radius: radius)
    }

    /// A capsule around the origin: usually of some length, sometimes too
    /// short for the ray cast's axis (under 0.01 linear slop), sometimes a
    /// point, sometimes along a coordinate axis.
    mutating func capsule() -> Physics3D.b3Capsule {
        let center1 = vec3(-2 ... 2)
        let axis: Physics3D.b3Vec3
        switch int(0 ... 9) {
        case 0: axis = Physics3D.b3Vec3_zero
        case 1: axis = b3MulSV(float(0 ... 4.0e-5), unitVec3())
        case 2: axis = b3MulSV(float(1.0e-4 ... 0.01), unitVec3())
        case 3:
            var v = Physics3D.b3Vec3_zero
            switch int(0 ... 2) {
            case 0: v.x = float(-3 ... 3)
            case 1: v.y = float(-3 ... 3)
            default: v.z = float(-3 ... 3)
            }
            axis = v
        default: axis = b3MulSV(float(0.1 ... 3), unitVec3())
        }
        let radius = int(0 ... 7) == 0 ? float(0.001 ... 0.02) : float(0.05 ... 1.2)
        return Physics3D.b3Capsule(center1: center1, center2: b3Add(center1, axis), radius: radius)
    }

    /// A max fraction: usually 1, sometimes 0, less, or more.
    mutating func maxFraction() -> Float {
        switch int(0 ... 7) {
        case 0: return 0
        case 1: return float(0 ... 1)
        case 2: return float(1 ... 3)
        default: return 1
        }
    }

    /// A ray against a shape whose points of interest are `targets`, of
    /// radius `radius`: one aimed at a target that hits or falls short,
    /// one starting inside, one of zero length, one aimed nearly along
    /// `axis`, one starting just outside the radius from `axis` and closing
    /// on it at a slant too small for the capsule's Cramer solve (its
    /// parallel case), or one at random.
    mutating func ray(targets: [Physics3D.b3Vec3], radius: Float, axis: Physics3D.b3Vec3) -> Physics3D.b3RayCastInput {
        let target = targets[int(0 ... targets.count - 1)]
        let span = radius + 3
        var origin: Physics3D.b3Vec3
        var translation: Physics3D.b3Vec3
        switch int(0 ... 11) {
        case 10, 11:
            // Grazing, nearly parallel to the axis
            var direction = b3Normalize(axis)
            if b3LengthSquared(direction) == 0 {
                direction = unitVec3()
            }
            if bool() {
                direction = b3Neg(direction)
            }
            let perp = Physics3D.b3Perp(direction)
            let gap = radius * float(1.0e-4 ... 1.0e-2)
            origin = b3Sub(b3MulAdd(target, radius + gap, perp), b3MulSV(float(0 ... 3), direction))
            let slant = float(0 ... 3.0e-4)
            translation = b3MulSV(float(0.5 ... 30), b3Normalize(b3MulSub(direction, slant, perp)))
        case 0:
            // Zero length, inside or out
            origin = b3Add(target, vec3(-span ... span))
            translation = Physics3D.b3Vec3_zero
        case 1, 2:
            // Starting inside
            origin = b3Add(target, b3MulSV(float(0 ... 0.99) * radius, unitVec3()))
            translation = vec3(-4 ... 4)
        case 3, 4:
            // Along or nearly along the axis
            origin = b3Add(target, vec3(-span ... span))
            var direction = b3Normalize(axis)
            if b3LengthSquared(direction) == 0 {
                direction = unitVec3()
            }
            if bool() {
                direction = b3Neg(direction)
            }
            switch int(0 ... 2) {
            case 0: break
            case 1: direction = b3Add(direction, vec3(-1.0e-4 ... 1.0e-4))
            default: direction = b3Add(direction, vec3(-0.01 ... 0.01))
            }
            translation = b3MulSV(float(0.1 ... 10), direction)
        case 5:
            // At random
            origin = b3Add(target, vec3(-span ... span))
            translation = vec3(-6 ... 6)
        default:
            // Aimed at a point near the target, from outside
            origin = b3Add(target, b3MulSV(float(radius ... span + 2), unitVec3()))
            let aim = b3Add(target, b3MulSV(float(0 ... 1.5) * radius, unitVec3()))
            translation = b3MulSV(float(0.3 ... 2.5), b3Sub(aim, origin))
        }
        if int(0 ... 15) == 0 {
            translation = b3MulSV(float(1.0e-6 ... 1.0e-3), translation)
        }
        return Physics3D.b3RayCastInput(origin: origin, translation: translation, maxFraction: maxFraction())
    }

    /// A mover capsule near `target`: overlapping it, touching, apart,
    /// passing its core through `target`, or with coincident centers.
    mutating func mover(near target: Physics3D.b3Vec3, reach: Float) -> Physics3D.b3Capsule {
        let radius = float(0.05 ... 1)
        switch int(0 ... 5) {
        case 0:
            // Core through the target
            let axis = b3MulSV(float(0.1 ... 2), unitVec3())
            let t = float(0 ... 1)
            let center1 = b3Sub(target, b3MulSV(t, axis))
            return Physics3D.b3Capsule(center1: center1, center2: b3Add(center1, axis), radius: radius)
        case 1:
            // A sphere mover
            let center = b3Add(target, int(0 ... 2) == 0 ? Physics3D.b3Vec3_zero : vec3(-reach ... reach))
            return Physics3D.b3Capsule(center1: center, center2: center, radius: radius)
        case 2:
            // Core within linear slop of the target
            let axis = b3MulSV(float(0.1 ... 2), unitVec3())
            let center1 = b3Add(b3Sub(target, b3MulSV(0.5, axis)), vec3(-0.004 ... 0.004))
            return Physics3D.b3Capsule(center1: center1, center2: b3Add(center1, axis), radius: radius)
        default:
            let center1 = b3Add(target, vec3(-reach ... reach))
            let axis = int(0 ... 7) == 0 ? b3MulSV(float(0 ... 0.004), unitVec3()) : vec3(-2 ... 2)
            return Physics3D.b3Capsule(center1: center1, center2: b3Add(center1, axis), radius: radius)
        }
    }

    /// A transform near the origin, sometimes the identity.
    mutating func shapeTransform() -> Physics3D.b3Transform {
        int(0 ... 7) == 0 ? Physics3D.b3Transform_identity : transform(-3 ... 3)
    }
}

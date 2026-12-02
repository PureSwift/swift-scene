// The conventions every QuickDraw 3D C function follows: its structs as SceneQuickDraw3D's values, results written
// through the caller's pointer and handed back, and arrays read with the caller's stride.

import CQuickDraw3D
import SceneQuickDraw3D

/// The stubs' report: a function the library doesn't implement yet posts `kQ3ErrorUnimplemented`.
@c @implementation
public func cquickdraw3d_unimplemented(_ name: UnsafePointer<CChar>!) {
    Q3ErrorManager.bottleneck()
    Q3ErrorManager.post(.unimplemented)
}

/// Writes a result through the caller's pointer and returns the pointer, as QuickDraw 3D's math functions do.
@inline(__always)
func store<T>(_ value: T, in result: UnsafeMutablePointer<T>) -> UnsafeMutablePointer<T> {
    result.pointee = value
    return result
}

/// The `count` values at `base`, `stride` bytes apart, as functions taking a struct size read their arrays.
func elements<T>(_ base: UnsafePointer<T>?, count: TQ3Uns32, stride: TQ3Uns32) -> [T] {
    guard let base, count > 0 else { return [] }
    let raw = UnsafeRawPointer(base)
    return (0..<Int(count)).map { raw.loadUnaligned(fromByteOffset: $0 * Int(stride), as: T.self) }
}

// MARK: - Booleans and statuses

extension TQ3Boolean {
    init(_ value: Bool) { self = value ? kQ3True : kQ3False }
    /// Any value but `kQ3False` is true, as QuickDraw 3D tests it.
    var isTrue: Bool { self != kQ3False }
}

extension TQ3Status {
    init(_ success: Bool) { self = success ? kQ3Success : kQ3Failure }
}

// MARK: - Points and vectors

extension TQ3Vector2D {
    init(_ v: Q3Point2D) { self.init(x: v.x, y: v.y) }
    var q3: Q3Point2D { Q3Point2D(x, y) }
}

extension TQ3Point2D {
    init(_ v: Q3Point2D) { self.init(x: v.x, y: v.y) }
    var q3: Q3Point2D { Q3Point2D(x, y) }
}

extension TQ3Param2D {
    init(_ v: Q3Param2D) { self.init(u: v.x, v: v.y) }
    var q3: Q3Param2D { Q3Param2D(u, v) }
}

extension TQ3Vector3D {
    init(_ v: Q3Vector3D) { self.init(x: v.x, y: v.y, z: v.z) }
    var q3: Q3Vector3D { Q3Vector3D(x, y, z) }
}

extension TQ3Point3D {
    init(_ v: Q3Point3D) { self.init(x: v.x, y: v.y, z: v.z) }
    var q3: Q3Point3D { Q3Point3D(x, y, z) }
}

extension TQ3RationalPoint3D {
    init(_ v: Q3RationalPoint3D) { self.init(x: v.x, y: v.y, w: v.z) }
    var q3: Q3RationalPoint3D { Q3RationalPoint3D(x, y, w) }
}

extension TQ3RationalPoint4D {
    init(_ v: Q3RationalPoint4D) { self.init(x: v.x, y: v.y, z: v.z, w: v.w) }
    var q3: Q3RationalPoint4D { Q3RationalPoint4D(x, y, z, w) }
}

extension TQ3PolarPoint {
    init(_ p: Q3PolarPoint) { self.init(r: p.r, theta: p.theta) }
    var q3: Q3PolarPoint { Q3PolarPoint(r: r, theta: theta) }
}

extension TQ3SphericalPoint {
    init(_ p: Q3SphericalPoint) { self.init(rho: p.rho, theta: p.theta, phi: p.phi) }
    var q3: Q3SphericalPoint { Q3SphericalPoint(rho: rho, theta: theta, phi: phi) }
}

extension TQ3Tangent2D {
    init(_ t: Q3Tangent2D) { self.init(uTangent: TQ3Vector3D(t.uTangent), vTangent: TQ3Vector3D(t.vTangent)) }
    var q3: Q3Tangent2D { Q3Tangent2D(uTangent: uTangent.q3, vTangent: vTangent.q3) }
}

// MARK: - Colours

extension TQ3ColorRGB {
    init(_ c: Q3ColorRGB) { self.init(r: c.x, g: c.y, b: c.z) }
    var q3: Q3ColorRGB { Q3ColorRGB(r, g, b) }
}

extension TQ3ColorARGB {
    init(_ c: Q3ColorARGB) { self.init(a: c.a, r: c.r, g: c.g, b: c.b) }
    var q3: Q3ColorARGB { Q3ColorARGB(a: a, r: r, g: g, b: b) }
}

// MARK: - Matrices and quaternions

extension TQ3Matrix3x3 {
    init(_ m: Q3Matrix3x3) {
        let r = m.rows
        self.init(value: ((r[0].x, r[0].y, r[0].z), (r[1].x, r[1].y, r[1].z), (r[2].x, r[2].y, r[2].z)))
    }

    var q3: Q3Matrix3x3 {
        let v = value
        return Q3Matrix3x3(rows: [SIMD3(v.0.0, v.0.1, v.0.2), SIMD3(v.1.0, v.1.1, v.1.2), SIMD3(v.2.0, v.2.1, v.2.2)])
    }
}

extension TQ3Matrix4x4 {
    init(_ m: Q3Matrix4x4) {
        self.init(value: ((m.r0.x, m.r0.y, m.r0.z, m.r0.w), (m.r1.x, m.r1.y, m.r1.z, m.r1.w),
                          (m.r2.x, m.r2.y, m.r2.z, m.r2.w), (m.r3.x, m.r3.y, m.r3.z, m.r3.w)))
    }

    var q3: Q3Matrix4x4 {
        let v = value
        return Q3Matrix4x4(SIMD4(v.0.0, v.0.1, v.0.2, v.0.3), SIMD4(v.1.0, v.1.1, v.1.2, v.1.3),
                           SIMD4(v.2.0, v.2.1, v.2.2, v.2.3), SIMD4(v.3.0, v.3.1, v.3.2, v.3.3))
    }
}

extension TQ3Quaternion {
    init(_ q: Q3Quaternion) { self.init(w: q.w, x: q.x, y: q.y, z: q.z) }
    var q3: Q3Quaternion { Q3Quaternion(w: w, x: x, y: y, z: z) }
}

// MARK: - Bounds

extension TQ3BoundingBox {
    init(_ box: Q3BoundingBox) {
        self.init(min: TQ3Point3D(box.min), max: TQ3Point3D(box.max), isEmpty: TQ3Boolean(box.isEmpty))
    }

    var q3: Q3BoundingBox { Q3BoundingBox(min: min.q3, max: max.q3, isEmpty: isEmpty.isTrue) }
}

extension TQ3BoundingSphere {
    init(_ sphere: Q3BoundingSphere) {
        self.init(origin: TQ3Point3D(sphere.origin), radius: sphere.radius, isEmpty: TQ3Boolean(sphere.isEmpty))
    }

    var q3: Q3BoundingSphere { Q3BoundingSphere(origin: origin.q3, radius: radius, isEmpty: isEmpty.isTrue) }
}

// MARK: - Objects

/// A C program's handle to an object holds one Swift reference for each QuickDraw 3D reference the program holds:
/// a function that hands an object out with a reference retains it, and `Q3Object_Dispose` releases it. The
/// engine's own reference count, which groups and sets also add to, decides when a shared object empties itself;
/// Swift's decides when its memory goes. A handle is the object's address, so the same object is the same handle.
func handle(_ object: Q3Object) -> OpaquePointer {
    OpaquePointer(Unmanaged.passRetained(object).toOpaque())
}

/// A handle to a shared object the engine holds, adding the reference the caller now owns.
func reference(_ object: Q3SharedObject) -> OpaquePointer {
    handle(object.addReference())
}

/// The object behind a handle, without taking the caller's reference.
func object(_ handle: OpaquePointer) -> Q3Object {
    Unmanaged<Q3Object>.fromOpaque(UnsafeRawPointer(handle)).takeUnretainedValue()
}

/// The object behind a handle, as the class a function takes: `kQ3ErrorInvalidObjectType` when it's another.
func object<T: Q3Object>(_ handle: OpaquePointer, as type: T.Type) throws(Q3Error) -> T {
    guard let object = object(handle) as? T else { throw .invalidObjectType }
    return object
}

/// The object behind a handle, as a class whose objects differ by their leaf type, as styles and transforms do.
func object<T: Q3Object>(_ handle: OpaquePointer, as type: T.Type, leaf: Q3ObjectType) throws(Q3Error) -> T {
    let object = try object(handle, as: type)
    guard object.leafType == leaf else { throw .invalidObjectType }
    return object
}

/// An immediate-mode submit: the object is made for the one call, submitted, and disposed of.
func submit(to view: TQ3ViewObject, _ make: () throws(Q3Error) -> Q3SharedObject) -> TQ3Status {
    attempt { () throws(Q3Error) in
        let immediate = try make()
        defer { immediate.dispose() }
        try object(view, as: Q3View.self).submit(immediate)
    }
}

/// Gives up a reference a function handed out inside a struct, as the `EmptyData` functions do: what
/// `Q3Object_Dispose` does, without starting a call of its own.
func dispose(_ handle: OpaquePointer?) {
    guard let handle else { return }
    (object(handle) as? Q3SharedObject)?.dispose()
    release(handle)
}

/// Releases the Swift reference a handle holds, as `Q3Object_Dispose` gives up the caller's.
func release(_ handle: OpaquePointer) {
    Unmanaged<Q3Object>.fromOpaque(UnsafeRawPointer(handle)).release()
}

/// Runs a C function's body after the error bottleneck. An error it throws is posted, and the function returns
/// what it returns on failure: `kQ3Failure`, nil, or zero.
func attempt<R>(failing failure: R, _ body: () throws(Q3Error) -> R) -> R {
    Q3ErrorManager.bottleneck()
    do {
        return try body()
    } catch {
        Q3ErrorManager.post(error)
        return failure
    }
}

/// A body that only succeeds or fails.
func attempt(_ body: () throws(Q3Error) -> Void) -> TQ3Status {
    attempt(failing: kQ3Failure) { () throws(Q3Error) -> TQ3Status in
        try body()
        return kQ3Success
    }
}

extension Q3ObjectType {
    init(_ type: TQ3ObjectType) { self.init(rawValue: type) }
}

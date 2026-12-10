//
//  Oracle+Distance.swift
//  Physics3DTests
//
//  Box3D's distance.c functions, from its C library: the exported ones from
//  CBox3D and CBox3DInternal, the static ones through the `b3x_` wrappers
//  of wrapper_distance.c, which copies them unchanged.
//

import CBox3D
import CBox3DInternal
@testable import Physics3D

/// `reinterpret` for types whose sizes differ by tail padding only: Swift
/// leaves a struct's tail padding out of its size, Clang's import of a C
/// struct keeps it (b3SimplexCache is 14 bytes in Swift, 16 in C). The
/// strides and alignments must match; the shorter size's bytes are copied,
/// the rest zeroed.
func bitcast<A, B>(_ value: A, as _: B.Type = B.self) -> B {
    precondition(MemoryLayout<A>.stride == MemoryLayout<B>.stride, "\(A.self) and \(B.self) differ in stride")
    precondition(MemoryLayout<A>.alignment == MemoryLayout<B>.alignment, "\(A.self) and \(B.self) differ in alignment")
    return withUnsafeTemporaryAllocation(byteCount: MemoryLayout<B>.stride, alignment: MemoryLayout<B>.alignment) { raw in
        raw.initializeMemory(as: UInt8.self, repeating: 0)
        withUnsafeBytes(of: value) { raw.copyMemory(from: UnsafeRawBufferPointer(rebasing: $0.prefix(min(MemoryLayout<A>.size, MemoryLayout<B>.size)))) }
        return raw.load(as: B.self)
    }
}

/// A value as a pointer to Box3D's C type of the same layout.
func withCPointer<A, B, R>(_ value: A, _: B.Type, _ body: (UnsafePointer<B>) -> R) -> R {
    var c: B = bitcast(value)
    return withUnsafePointer(to: &c) { body($0) }
}

extension C {

    // MARK: Exported

    static func b3GetProxySupport(_ proxy: Physics3D.b3ShapeProxy, _ axis: Physics3D.b3Vec3) -> Int32 {
        withCPointer(proxy, CBox3D.b3ShapeProxy.self) { CBox3DInternal.b3GetProxySupport($0, bitcast(axis)) }
    }

    static func b3GetPointSupport(_ points: UnsafePointer<Physics3D.b3Vec3>, _ count: Int32, _ axis: Physics3D.b3Vec3) -> Int32 {
        points.withMemoryRebound(to: CBox3D.b3Vec3.self, capacity: Int(count)) {
            CBox3DInternal.b3GetPointSupport($0, count, bitcast(axis))
        }
    }

    static func b3ShapeDistance(
        _ input: Physics3D.b3DistanceInput,
        _ cache: inout Physics3D.b3SimplexCache,
        _ simplexes: UnsafeMutablePointer<Physics3D.b3Simplex>?,
        _ simplexCapacity: Int32
    ) -> Physics3D.b3DistanceOutput {
        var cCache: CBox3D.b3SimplexCache = bitcast(cache)
        let output: CBox3D.b3DistanceOutput = withCPointer(input, CBox3D.b3DistanceInput.self) { cInput in
            if let simplexes {
                return simplexes.withMemoryRebound(to: CBox3D.b3Simplex.self, capacity: max(Int(simplexCapacity), 1)) {
                    CBox3D.b3ShapeDistance(cInput, &cCache, $0, simplexCapacity)
                }
            }
            return CBox3D.b3ShapeDistance(cInput, &cCache, nil, simplexCapacity)
        }
        cache = bitcast(cCache)
        return bitcast(output)
    }

    static func b3ShapeCast(_ input: Physics3D.b3ShapeCastPairInput) -> Physics3D.b3CastOutput {
        bitcast(withCPointer(input, CBox3D.b3ShapeCastPairInput.self) { CBox3D.b3ShapeCast($0) })
    }

    static func b3GetSweepTransform(_ sweep: Physics3D.b3Sweep, _ time: Float) -> Physics3D.b3Transform {
        bitcast(withCPointer(sweep, CBox3D.b3Sweep.self) { CBox3D.b3GetSweepTransform($0, time) })
    }

    static func b3TimeOfImpact(_ input: Physics3D.b3TOIInput) -> Physics3D.b3TOIOutput {
        bitcast(withCPointer(input, CBox3D.b3TOIInput.self) { CBox3D.b3TimeOfImpact($0) })
    }

    // MARK: Static

    static func b3BarycentricCoordsEdge(_ a: Physics3D.b3Vec3, _ b: Physics3D.b3Vec3) -> (Float, Float, Float) {
        var out: (Float, Float, Float) = (0, 0, 0)
        withUnsafeMutableBytes(of: &out) { b3x_BarycentricCoordsEdge($0.baseAddress!.assumingMemoryBound(to: Float.self), bitcast(a), bitcast(b)) }
        return out
    }

    static func b3BarycentricCoordsTri(_ a: Physics3D.b3Vec3, _ b: Physics3D.b3Vec3, _ c: Physics3D.b3Vec3) -> (Float, Float, Float, Float) {
        var out: (Float, Float, Float, Float) = (0, 0, 0, 0)
        withUnsafeMutableBytes(of: &out) {
            b3x_BarycentricCoordsTri($0.baseAddress!.assumingMemoryBound(to: Float.self), bitcast(a), bitcast(b), bitcast(c))
        }
        return out
    }

    static func b3BarycentricCoordsTet(
        _ a: Physics3D.b3Vec3, _ b: Physics3D.b3Vec3, _ c: Physics3D.b3Vec3, _ d: Physics3D.b3Vec3
    ) -> (Float, Float, Float, Float, Float) {
        var out: (Float, Float, Float, Float, Float) = (0, 0, 0, 0, 0)
        withUnsafeMutableBytes(of: &out) {
            b3x_BarycentricCoordsTet($0.baseAddress!.assumingMemoryBound(to: Float.self), bitcast(a), bitcast(b), bitcast(c), bitcast(d))
        }
        return out
    }

    static func b3GetMetric(_ simplex: Physics3D.b3Simplex) -> Float {
        withCPointer(simplex, CBox3D.b3Simplex.self) { b3x_GetMetric($0) }
    }

    static func b3WriteCache(_ cache: inout Physics3D.b3SimplexCache, _ simplex: Physics3D.b3Simplex) {
        var cCache: CBox3D.b3SimplexCache = bitcast(cache)
        withCPointer(simplex, CBox3D.b3Simplex.self) { b3x_WriteCache(&cCache, $0) }
        cache = bitcast(cCache)
    }

    static func b3SolveSimplex(_ simplex: inout Physics3D.b3Simplex) -> Bool {
        var cSimplex: CBox3D.b3Simplex = bitcast(simplex)
        let solved: Bool
        switch simplex.count {
        case 2: solved = b3x_SolveSimplex2(&cSimplex)
        case 3: solved = b3x_SolveSimplex3(&cSimplex)
        default: solved = b3x_SolveSimplex4(&cSimplex)
        }
        simplex = bitcast(cSimplex)
        return solved
    }

    static func b3ComputeWitnessPoints(_ simplex: Physics3D.b3Simplex, _ vertexA: inout Physics3D.b3Vec3, _ vertexB: inout Physics3D.b3Vec3) {
        var a: CBox3D.b3Vec3 = bitcast(vertexA)
        var b: CBox3D.b3Vec3 = bitcast(vertexB)
        withCPointer(simplex, CBox3D.b3Simplex.self) { b3x_ComputeWitnessPoints($0, &a, &b) }
        vertexA = bitcast(a)
        vertexB = bitcast(b)
    }

    static func b3GetFinalSweepTransform(_ sweep: Physics3D.b3Sweep) -> Physics3D.b3Transform {
        bitcast(withCPointer(sweep, CBox3D.b3Sweep.self) { b3x_GetFinalSweepTransform($0) })
    }

    static func b3UniqueCount(_ vertexCount: Int32, _ vertices: FixedArray3<Int32>) -> Int32 {
        var copy = vertices
        return copy.withUnsafeMutableBufferPointer { b3x_UniqueCount(vertexCount, $0.baseAddress!) }
    }

    static func b3CheckFastEdges(
        _ xfA: Physics3D.b3Transform, _ localEdgeA: Physics3D.b3Vec3, _ xfB: Physics3D.b3Transform, _ localEdgeB: Physics3D.b3Vec3,
        _ axis0: Physics3D.b3Vec3
    ) -> Bool {
        b3x_CheckFastEdges(bitcast(xfA), bitcast(localEdgeA), bitcast(xfB), bitcast(localEdgeB), bitcast(axis0))
    }

    static func b3MakeSeparationFunction(
        _ cache: Physics3D.b3SimplexCache, _ proxyA: UnsafePointer<Physics3D.b3ShapeProxy>, _ sweepA: Physics3D.b3Sweep,
        _ proxyB: UnsafePointer<Physics3D.b3ShapeProxy>, _ sweepB: Physics3D.b3Sweep, _ worldNormal: Physics3D.b3Vec3, _ t1: Float
    ) -> Physics3D.b3SeparationFunction {
        proxyA.withMemoryRebound(to: CBox3D.b3ShapeProxy.self, capacity: 1) { cProxyA in
            proxyB.withMemoryRebound(to: CBox3D.b3ShapeProxy.self, capacity: 1) { cProxyB in
                withCPointer(cache, CBox3D.b3SimplexCache.self) { cCache in
                    withCPointer(sweepA, CBox3D.b3Sweep.self) { cSweepA in
                        withCPointer(sweepB, CBox3D.b3Sweep.self) { cSweepB in
                            bitcast(b3x_MakeSeparationFunction(cCache, cProxyA, cSweepA, cProxyB, cSweepB, bitcast(worldNormal), t1))
                        }
                    }
                }
            }
        }
    }

    static func b3FindMinSeparation(_ fcn: Physics3D.b3SeparationFunction, _ indexA: inout Int32, _ indexB: inout Int32, _ t: Float) -> Float {
        var cFcn: CBox3DInternal.b3SeparationFunction = bitcast(fcn)
        return b3x_FindMinSeparation(&cFcn, &indexA, &indexB, t)
    }

    static func b3EvaluateSeparation(_ fcn: Physics3D.b3SeparationFunction, _ index1: Int32, _ index2: Int32, _ beta: Float) -> Float {
        var cFcn: CBox3DInternal.b3SeparationFunction = bitcast(fcn)
        return b3x_EvaluateSeparation(&cFcn, index1, index2, beta)
    }

    static func b3ForceFixedAxis(_ fcn: inout Physics3D.b3SeparationFunction, _ beta: Float) {
        var cFcn: CBox3DInternal.b3SeparationFunction = bitcast(fcn)
        b3x_ForceFixedAxis(&cFcn, beta)
        fcn = bitcast(cFcn)
    }
}

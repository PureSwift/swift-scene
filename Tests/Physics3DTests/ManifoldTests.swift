//
//  ManifoldTests.swift
//  Physics3DTests
//
//  Box3D's manifold.h and manifold.c against Physics3D's, over seeded random
//  inputs, bit for bit.
//

import CBox3D
import CBox3DInternal
@testable import Physics3D
import Testing

@Suite struct ManifoldTests {

    @Test func layoutsAreBox3DsLayouts() {
        for (name, size, stride, cStride, alignment, cAlignment) in C.manifoldLayouts {
            #expect(stride == cStride, "\(name): stride \(stride), C's \(cStride)")
            #expect(size <= cStride, "\(name): size \(size), C's stride \(cStride)")
            #expect(alignment == cAlignment, "\(name): alignment \(alignment), C's \(cAlignment)")
        }
        for (name, offset, cOffset) in C.manifoldOffsets {
            #expect(offset != nil && offset == cOffset, "\(name): offset \(String(describing: offset)), C's \(String(describing: cOffset))")
        }
        #expect(Physics3D.B3_MAX_CLIP_POINTS == 64)
        #expect(Physics3D.b3_featureShapeA.rawValue == CBox3DInternal.b3_featureShapeA.rawValue)
        #expect(Physics3D.b3_featureShapeB.rawValue == CBox3DInternal.b3_featureShapeB.rawValue)
        #expect(bytes(Physics3D.b3FeaturePair_single) == bytes(CBox3DInternal.b3FeaturePair_single))
    }

    @Test func makeFeatureIdIsBox3Ds() {
        var r = Random(seed: 101)
        for _ in 0 ..< 10_000 {
            let pair = r.anyFeaturePair()
            #expect(Physics3D.b3MakeFeatureId(pair) == CBox3DInternal.b3x_MakeFeatureId(reinterpret(pair)))
        }
    }

    @Test func getBestAxisIsBox3Ds() {
        var r = Random(seed: 102)
        for _ in 0 ..< 10_000 {
            let query = r.axisQuery()
            var cQuery: CBox3DInternal.b3AxisQuery = reinterpret(query)
            let ours = Physics3D.b3GetBestAxis(query)
            let theirs = CBox3DInternal.b3x_GetBestAxis(&cQuery)
            #expect(sameAxis(ours, theirs))
        }
    }

    @Test func makeFeaturePairIsBox3Ds() {
        var r = Random(seed: 103)
        for _ in 0 ..< 10_000 {
            let owner1 = UInt32(r.int(0 ... 1)), owner2 = UInt32(r.int(0 ... 1))
            let index1 = r.int32(0 ... 255), index2 = r.int32(0 ... 255)
            let ours = Physics3D.b3MakeFeaturePair(Physics3D.b3FeatureOwner(rawValue: owner1), index1, Physics3D.b3FeatureOwner(rawValue: owner2), index2)
            let theirs = CBox3DInternal.b3MakeFeaturePair(CBox3DInternal.b3FeatureOwner(rawValue: owner1), index1, CBox3DInternal.b3FeatureOwner(rawValue: owner2), index2)
            #expect(bytes(ours) == bytes(theirs))
        }
    }

    @Test func flipPairIsBox3Ds() {
        var r = Random(seed: 104)
        for _ in 0 ..< 10_000 {
            let pair = r.featurePair()
            let ours = Physics3D.b3FlipPair(pair)
            let theirs = CBox3DInternal.b3FlipPair(reinterpret(pair))
            #expect(bytes(ours) == bytes(theirs))
            // Flipping twice is the pair again.
            #expect(bytes(Physics3D.b3FlipPair(ours)) == bytes(pair))
        }
    }

    @Test func validatePolygonIsBox3Ds() {
        var r = Random(seed: 105)
        var valid = 0
        for _ in 0 ..< 10_000 {
            let count = r.int(0 ... 8)
            var polygon = r.clipPolygon(count, grid: false, special: false)
            // Chain the pairs, so that most polygons are valid, then break some.
            for i in 0 ..< count {
                let j = (i + 1) % count
                polygon[j].pair.owner1 = polygon[i].pair.owner2
                polygon[j].pair.index1 = polygon[i].pair.index2
            }
            if count > 0 && r.int(0 ... 3) == 0 {
                let i = r.int(0 ... count - 1)
                if r.bool() {
                    polygon[i].pair.owner1 ^= 1
                } else {
                    polygon[i].pair.index1 &+= 1
                }
            }
            var cPolygon = polygon.map { reinterpret($0, as: CBox3DInternal.b3ClipVertex.self) }
            let ours = Physics3D.b3ValidatePolygon(polygon, Int32(count))
            let theirs = CBox3DInternal.b3x_ValidatePolygon(&cPolygon, Int32(count))
            #expect(ours == theirs)
            valid += ours ? 1 : 0
        }
        #expect(valid > 1_000 && valid < 9_000)
    }

    /// Clips random polygons by a plane, then clips the result by more
    /// planes, as a manifold clips an incident face by the reference face's
    /// side planes.
    @Test func clipPolygonIsBox3Ds() {
        var r = Random(seed: 106)
        var counts = Set<Int32>()
        for _ in 0 ..< 20_000 {
            let mode = r.int(0 ... 3)
            let grid = mode == 1
            var polygon = r.clipPolygon(r.int(3 ... 16), grid: grid, special: mode == 2)
            let refPlane = r.plane(-1 ... 1)

            for _ in 0 ..< r.int(1 ... 5) {
                let count = polygon.count
                guard count >= 3 else {
                    break
                }
                let clipPlane = grid ? r.axisPlane() : r.plane(-2 ... 2)
                let edge = r.int32(0 ... 255)

                var ours = [Physics3D.b3ClipVertex](repeating: Physics3D.b3ClipVertex(), count: 2 * count)
                var theirs = [CBox3DInternal.b3ClipVertex](repeating: CBox3DInternal.b3ClipVertex(), count: 2 * count)
                var cPolygon = polygon.map { reinterpret($0, as: CBox3DInternal.b3ClipVertex.self) }

                let ourCount = Physics3D.b3ClipPolygon(&ours, polygon, Int32(count), clipPlane, edge, refPlane)
                let theirCount = CBox3DInternal.b3ClipPolygon(&theirs, &cPolygon, Int32(count), reinterpret(clipPlane), edge, reinterpret(refPlane))
                #expect(ourCount == theirCount)
                guard ourCount == theirCount else {
                    break
                }
                counts.insert(ourCount)
                for i in 0 ..< Int(ourCount) {
                    #expect(sameClipVertex(ours[i], theirs[i]), "vertex \(i) of \(ourCount)")
                }
                polygon = Array(ours[0 ..< Int(ourCount)])
            }
        }
        // Every vertex clipped away, every one kept, and more out than in.
        #expect(counts.contains(0) && counts.contains(3) && counts.contains(17))
    }

    @Test func findIncidentFaceIsBox3Ds() {
        var r = Random(seed: 107)
        var hullCount = 0
        C.withHulls(seed: 108) { hull, name in
            hullCount += 1
            let cHull = UnsafeRawPointer(hull).assumingMemoryBound(to: CBox3D.b3HullData.self)
            let planes = Physics3D.b3GetHullPlanes(hull)!
            let vertexCount = Int(hull.pointee.vertexCount)
            let faceCount = Int(hull.pointee.faceCount)
            for _ in 0 ..< 200 {
                let vertexIndex = Int32(r.int(0 ... vertexCount - 1))
                var refNormal: Physics3D.b3Vec3
                switch r.int(0 ... 3) {
                case 0:
                    // Anti-parallel to a face, as a reference face's normal is.
                    refNormal = Physics3D.b3Neg(planes[r.int(0 ... faceCount - 1)].normal)
                case 1:
                    refNormal = planes[r.int(0 ... faceCount - 1)].normal
                default:
                    refNormal = r.unitVec3()
                }
                let ours = Physics3D.b3FindIncidentFace(hull, refNormal, vertexIndex)
                let theirs = CBox3DInternal.b3FindIncidentFace(cHull, reinterpret(refNormal), vertexIndex)
                #expect(ours == theirs, "\(name), vertex \(vertexIndex)")
            }
        }
        #expect(hullCount > 50)
    }
}

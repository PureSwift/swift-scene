//
//  CompoundTests.swift
//  Physics3DTests
//
//  Box3D's compound.c against Physics3D's: the compound types' layouts;
//  whole blobs baked from seeded random definitions (capsules, spheres,
//  hulls and meshes, shared, duplicated in content and reused, under
//  non-uniform and reflecting mesh scales, with shared materials) compared
//  byte for byte; validation of good and damaged bytes; the accessors and
//  children; and bounds, ray casts, shape casts, overlaps, query sequences,
//  child sweeps, mover planes and the compound time of impact bit for bit.
//

import CBox3D
import CBox3DInternal
@testable import Physics3D
import Testing

private typealias b3Vec3 = Physics3D.b3Vec3
private typealias Tally = DistanceTests.Tally

@Suite struct CompoundTests {

    // MARK: Layouts

    private static func row<S, T>(_ s: S.Type, _ c: T.Type) -> (String, Int, Int, Int, Int, Int) {
        ("\(S.self)", MemoryLayout<S>.size, MemoryLayout<S>.stride, MemoryLayout<T>.stride, MemoryLayout<S>.alignment, MemoryLayout<T>.alignment)
    }

    @Test func compoundAndShapeTypesHaveBox3DsLayouts() {
        let layouts = [
            Self.row(Physics3D.b3Filter.self, CBox3D.b3Filter.self),
            Self.row(Physics3D.b3SurfaceMaterial.self, CBox3D.b3SurfaceMaterial.self),
            Self.row(Physics3D.b3ShapeType.self, CBox3D.b3ShapeType.self),
            Self.row(Physics3D.b3Mesh.self, CBox3D.b3Mesh.self),
            Self.row(Physics3D.b3CompoundCapsuleDef.self, CBox3D.b3CompoundCapsuleDef.self),
            Self.row(Physics3D.b3CompoundHullDef.self, CBox3D.b3CompoundHullDef.self),
            Self.row(Physics3D.b3CompoundMeshDef.self, CBox3D.b3CompoundMeshDef.self),
            Self.row(Physics3D.b3CompoundSphereDef.self, CBox3D.b3CompoundSphereDef.self),
            Self.row(Physics3D.b3CompoundDef.self, CBox3D.b3CompoundDef.self),
            Self.row(Physics3D.b3CompoundData.self, CBox3D.b3CompoundData.self),
            Self.row(Physics3D.b3CompoundCapsule.self, CBox3D.b3CompoundCapsule.self),
            Self.row(Physics3D.b3CompoundHull.self, CBox3D.b3CompoundHull.self),
            Self.row(Physics3D.b3CompoundMesh.self, CBox3D.b3CompoundMesh.self),
            Self.row(Physics3D.b3CompoundSphere.self, CBox3D.b3CompoundSphere.self),
            Self.row(Physics3D.b3ChildShape.self, CBox3D.b3ChildShape.self),
            Self.row(Physics3D.b3HullInstance.self, CBox3DInternal.b3x_HullInstance.self),
            Self.row(Physics3D.b3MeshInstance.self, CBox3DInternal.b3x_MeshInstance.self),
            Self.row(Physics3D.b3Shape.self, CBox3DInternal.b3x_Shape.self),
        ]
        for (name, size, stride, cStride, alignment, cAlignment) in layouts {
            #expect(stride == cStride, "\(name): stride \(stride), C's \(cStride)")
            #expect(size <= cStride, "\(name): size \(size), C's stride \(cStride)")
            #expect(alignment == cAlignment, "\(name): alignment \(alignment), C's \(cAlignment)")
        }
    }

    @Test func compoundAndShapeTypesKeepFieldOffsets() {
        typealias S = Physics3D.b3Shape
        typealias X = CBox3DInternal.b3x_Shape
        let offsets: [(String, Int?, Int?)] = [
            ("b3Filter.groupIndex", MemoryLayout<Physics3D.b3Filter>.offset(of: \.groupIndex), MemoryLayout<CBox3D.b3Filter>.offset(of: \.groupIndex)),
            ("b3SurfaceMaterial.tangentVelocity", MemoryLayout<Physics3D.b3SurfaceMaterial>.offset(of: \.tangentVelocity), MemoryLayout<CBox3D.b3SurfaceMaterial>.offset(of: \.tangentVelocity)),
            ("b3SurfaceMaterial.userMaterialId", MemoryLayout<Physics3D.b3SurfaceMaterial>.offset(of: \.userMaterialId), MemoryLayout<CBox3D.b3SurfaceMaterial>.offset(of: \.userMaterialId)),
            ("b3SurfaceMaterial.customColor", MemoryLayout<Physics3D.b3SurfaceMaterial>.offset(of: \.customColor), MemoryLayout<CBox3D.b3SurfaceMaterial>.offset(of: \.customColor)),
            ("b3SurfaceMaterial.padding", MemoryLayout<Physics3D.b3SurfaceMaterial>.offset(of: \.padding), MemoryLayout<CBox3D.b3SurfaceMaterial>.offset(of: \.padding)),
            ("b3CompoundCapsuleDef.material", MemoryLayout<Physics3D.b3CompoundCapsuleDef>.offset(of: \.material), MemoryLayout<CBox3D.b3CompoundCapsuleDef>.offset(of: \.material)),
            ("b3CompoundHullDef.transform", MemoryLayout<Physics3D.b3CompoundHullDef>.offset(of: \.transform), MemoryLayout<CBox3D.b3CompoundHullDef>.offset(of: \.transform)),
            ("b3CompoundHullDef.material", MemoryLayout<Physics3D.b3CompoundHullDef>.offset(of: \.material), MemoryLayout<CBox3D.b3CompoundHullDef>.offset(of: \.material)),
            ("b3CompoundMeshDef.transform", MemoryLayout<Physics3D.b3CompoundMeshDef>.offset(of: \.transform), MemoryLayout<CBox3D.b3CompoundMeshDef>.offset(of: \.transform)),
            ("b3CompoundMeshDef.scale", MemoryLayout<Physics3D.b3CompoundMeshDef>.offset(of: \.scale), MemoryLayout<CBox3D.b3CompoundMeshDef>.offset(of: \.scale)),
            ("b3CompoundMeshDef.materials", MemoryLayout<Physics3D.b3CompoundMeshDef>.offset(of: \.materials), MemoryLayout<CBox3D.b3CompoundMeshDef>.offset(of: \.materials)),
            ("b3CompoundMeshDef.materialCount", MemoryLayout<Physics3D.b3CompoundMeshDef>.offset(of: \.materialCount), MemoryLayout<CBox3D.b3CompoundMeshDef>.offset(of: \.materialCount)),
            ("b3CompoundSphereDef.material", MemoryLayout<Physics3D.b3CompoundSphereDef>.offset(of: \.material), MemoryLayout<CBox3D.b3CompoundSphereDef>.offset(of: \.material)),
            ("b3CompoundDef.capsuleCount", MemoryLayout<Physics3D.b3CompoundDef>.offset(of: \.capsuleCount), MemoryLayout<CBox3D.b3CompoundDef>.offset(of: \.capsuleCount)),
            ("b3CompoundDef.hulls", MemoryLayout<Physics3D.b3CompoundDef>.offset(of: \.hulls), MemoryLayout<CBox3D.b3CompoundDef>.offset(of: \.hulls)),
            ("b3CompoundDef.hullCount", MemoryLayout<Physics3D.b3CompoundDef>.offset(of: \.hullCount), MemoryLayout<CBox3D.b3CompoundDef>.offset(of: \.hullCount)),
            ("b3CompoundDef.meshes", MemoryLayout<Physics3D.b3CompoundDef>.offset(of: \.meshes), MemoryLayout<CBox3D.b3CompoundDef>.offset(of: \.meshes)),
            ("b3CompoundDef.meshCount", MemoryLayout<Physics3D.b3CompoundDef>.offset(of: \.meshCount), MemoryLayout<CBox3D.b3CompoundDef>.offset(of: \.meshCount)),
            ("b3CompoundDef.spheres", MemoryLayout<Physics3D.b3CompoundDef>.offset(of: \.spheres), MemoryLayout<CBox3D.b3CompoundDef>.offset(of: \.spheres)),
            ("b3CompoundDef.sphereCount", MemoryLayout<Physics3D.b3CompoundDef>.offset(of: \.sphereCount), MemoryLayout<CBox3D.b3CompoundDef>.offset(of: \.sphereCount)),
            ("b3CompoundData.byteCount", MemoryLayout<Physics3D.b3CompoundData>.offset(of: \.byteCount), MemoryLayout<CBox3D.b3CompoundData>.offset(of: \.byteCount)),
            ("b3CompoundData.bounds", MemoryLayout<Physics3D.b3CompoundData>.offset(of: \.bounds), MemoryLayout<CBox3D.b3CompoundData>.offset(of: \.bounds)),
            ("b3CompoundData.treeHeight", MemoryLayout<Physics3D.b3CompoundData>.offset(of: \.treeHeight), MemoryLayout<CBox3D.b3CompoundData>.offset(of: \.treeHeight)),
            ("b3CompoundData.nodeOffset", MemoryLayout<Physics3D.b3CompoundData>.offset(of: \.nodeOffset), MemoryLayout<CBox3D.b3CompoundData>.offset(of: \.nodeOffset)),
            ("b3CompoundData.nodeCount", MemoryLayout<Physics3D.b3CompoundData>.offset(of: \.nodeCount), MemoryLayout<CBox3D.b3CompoundData>.offset(of: \.nodeCount)),
            ("b3CompoundData.materialOffset", MemoryLayout<Physics3D.b3CompoundData>.offset(of: \.materialOffset), MemoryLayout<CBox3D.b3CompoundData>.offset(of: \.materialOffset)),
            ("b3CompoundData.materialCount", MemoryLayout<Physics3D.b3CompoundData>.offset(of: \.materialCount), MemoryLayout<CBox3D.b3CompoundData>.offset(of: \.materialCount)),
            ("b3CompoundData.capsuleOffset", MemoryLayout<Physics3D.b3CompoundData>.offset(of: \.capsuleOffset), MemoryLayout<CBox3D.b3CompoundData>.offset(of: \.capsuleOffset)),
            ("b3CompoundData.capsuleCount", MemoryLayout<Physics3D.b3CompoundData>.offset(of: \.capsuleCount), MemoryLayout<CBox3D.b3CompoundData>.offset(of: \.capsuleCount)),
            ("b3CompoundData.hullOffset", MemoryLayout<Physics3D.b3CompoundData>.offset(of: \.hullOffset), MemoryLayout<CBox3D.b3CompoundData>.offset(of: \.hullOffset)),
            ("b3CompoundData.hullCount", MemoryLayout<Physics3D.b3CompoundData>.offset(of: \.hullCount), MemoryLayout<CBox3D.b3CompoundData>.offset(of: \.hullCount)),
            ("b3CompoundData.sharedHullCount", MemoryLayout<Physics3D.b3CompoundData>.offset(of: \.sharedHullCount), MemoryLayout<CBox3D.b3CompoundData>.offset(of: \.sharedHullCount)),
            ("b3CompoundData.meshOffset", MemoryLayout<Physics3D.b3CompoundData>.offset(of: \.meshOffset), MemoryLayout<CBox3D.b3CompoundData>.offset(of: \.meshOffset)),
            ("b3CompoundData.meshCount", MemoryLayout<Physics3D.b3CompoundData>.offset(of: \.meshCount), MemoryLayout<CBox3D.b3CompoundData>.offset(of: \.meshCount)),
            ("b3CompoundData.sharedMeshCount", MemoryLayout<Physics3D.b3CompoundData>.offset(of: \.sharedMeshCount), MemoryLayout<CBox3D.b3CompoundData>.offset(of: \.sharedMeshCount)),
            ("b3CompoundData.sphereOffset", MemoryLayout<Physics3D.b3CompoundData>.offset(of: \.sphereOffset), MemoryLayout<CBox3D.b3CompoundData>.offset(of: \.sphereOffset)),
            ("b3CompoundData.sphereCount", MemoryLayout<Physics3D.b3CompoundData>.offset(of: \.sphereCount), MemoryLayout<CBox3D.b3CompoundData>.offset(of: \.sphereCount)),
            ("b3CompoundCapsule.materialIndex", MemoryLayout<Physics3D.b3CompoundCapsule>.offset(of: \.materialIndex), MemoryLayout<CBox3D.b3CompoundCapsule>.offset(of: \.materialIndex)),
            ("b3CompoundCapsule.padding", MemoryLayout<Physics3D.b3CompoundCapsule>.offset(of: \.padding), MemoryLayout<CBox3D.b3CompoundCapsule>.offset(of: \.padding)),
            ("b3CompoundHull.transform", MemoryLayout<Physics3D.b3CompoundHull>.offset(of: \.transform), MemoryLayout<CBox3D.b3CompoundHull>.offset(of: \.transform)),
            ("b3CompoundHull.materialIndex", MemoryLayout<Physics3D.b3CompoundHull>.offset(of: \.materialIndex), MemoryLayout<CBox3D.b3CompoundHull>.offset(of: \.materialIndex)),
            ("b3CompoundHull.padding", MemoryLayout<Physics3D.b3CompoundHull>.offset(of: \.padding), MemoryLayout<CBox3D.b3CompoundHull>.offset(of: \.padding)),
            ("b3CompoundMesh.transform", MemoryLayout<Physics3D.b3CompoundMesh>.offset(of: \.transform), MemoryLayout<CBox3D.b3CompoundMesh>.offset(of: \.transform)),
            ("b3CompoundMesh.scale", MemoryLayout<Physics3D.b3CompoundMesh>.offset(of: \.scale), MemoryLayout<CBox3D.b3CompoundMesh>.offset(of: \.scale)),
            ("b3CompoundMesh.materialIndices", MemoryLayout<Physics3D.b3CompoundMesh>.offset(of: \.materialIndices), MemoryLayout<CBox3D.b3CompoundMesh>.offset(of: \.materialIndices)),
            ("b3CompoundMesh.materialCount", MemoryLayout<Physics3D.b3CompoundMesh>.offset(of: \.materialCount), MemoryLayout<CBox3D.b3CompoundMesh>.offset(of: \.materialCount)),
            ("b3CompoundSphere.materialIndex", MemoryLayout<Physics3D.b3CompoundSphere>.offset(of: \.materialIndex), MemoryLayout<CBox3D.b3CompoundSphere>.offset(of: \.materialIndex)),
            ("b3CompoundSphere.padding", MemoryLayout<Physics3D.b3CompoundSphere>.offset(of: \.padding), MemoryLayout<CBox3D.b3CompoundSphere>.offset(of: \.padding)),
            ("b3ChildShape.transform", MemoryLayout<Physics3D.b3ChildShape>.offset(of: \.transform), MemoryLayout<CBox3D.b3ChildShape>.offset(of: \.transform)),
            ("b3ChildShape.materialIndices", MemoryLayout<Physics3D.b3ChildShape>.offset(of: \.materialIndices), MemoryLayout<CBox3D.b3ChildShape>.offset(of: \.materialIndices)),
            ("b3ChildShape.materialCount", MemoryLayout<Physics3D.b3ChildShape>.offset(of: \.materialCount), MemoryLayout<CBox3D.b3ChildShape>.offset(of: \.materialCount)),
            ("b3ChildShape.type", MemoryLayout<Physics3D.b3ChildShape>.offset(of: \.type), MemoryLayout<CBox3D.b3ChildShape>.offset(of: \.type)),
            ("b3HullInstance.hullOffset", MemoryLayout<Physics3D.b3HullInstance>.offset(of: \.hullOffset), MemoryLayout<CBox3DInternal.b3x_HullInstance>.offset(of: \.hullOffset)),
            ("b3HullInstance.materialIndex", MemoryLayout<Physics3D.b3HullInstance>.offset(of: \.materialIndex), MemoryLayout<CBox3DInternal.b3x_HullInstance>.offset(of: \.materialIndex)),
            ("b3MeshInstance.scale", MemoryLayout<Physics3D.b3MeshInstance>.offset(of: \.scale), MemoryLayout<CBox3DInternal.b3x_MeshInstance>.offset(of: \.scale)),
            ("b3MeshInstance.meshOffset", MemoryLayout<Physics3D.b3MeshInstance>.offset(of: \.meshOffset), MemoryLayout<CBox3DInternal.b3x_MeshInstance>.offset(of: \.meshOffset)),
            ("b3MeshInstance.materialOffset", MemoryLayout<Physics3D.b3MeshInstance>.offset(of: \.materialOffset), MemoryLayout<CBox3DInternal.b3x_MeshInstance>.offset(of: \.materialOffset)),
            ("b3MeshInstance.materialCount", MemoryLayout<Physics3D.b3MeshInstance>.offset(of: \.materialCount), MemoryLayout<CBox3DInternal.b3x_MeshInstance>.offset(of: \.materialCount)),
            ("b3Shape.type", MemoryLayout<S>.offset(of: \.type), MemoryLayout<X>.offset(of: \.type)),
            ("b3Shape.aabb", MemoryLayout<S>.offset(of: \.aabb), MemoryLayout<X>.offset(of: \.aabb)),
            ("b3Shape.localCentroid", MemoryLayout<S>.offset(of: \.localCentroid), MemoryLayout<X>.offset(of: \.localCentroid)),
            ("b3Shape.materialCount", MemoryLayout<S>.offset(of: \.materialCount), MemoryLayout<X>.offset(of: \.materialCount)),
            ("b3Shape.material", MemoryLayout<S>.offset(of: \.material), MemoryLayout<X>.offset(of: \.material)),
            ("b3Shape.materials", MemoryLayout<S>.offset(of: \.materials), MemoryLayout<X>.offset(of: \.materials)),
            ("b3Shape.filter", MemoryLayout<S>.offset(of: \.filter), MemoryLayout<X>.offset(of: \.filter)),
            ("b3Shape.userData", MemoryLayout<S>.offset(of: \.userData), MemoryLayout<X>.offset(of: \.userData)),
            ("b3Shape.userShape", MemoryLayout<S>.offset(of: \.userShape), MemoryLayout<X>.offset(of: \.userShape)),
            ("b3Shape.nameId", MemoryLayout<S>.offset(of: \.nameId), MemoryLayout<X>.offset(of: \.nameId)),
            ("b3Shape.generation", MemoryLayout<S>.offset(of: \.generation), MemoryLayout<X>.offset(of: \.generation)),
            ("b3Shape.flags", MemoryLayout<S>.offset(of: \.flags), MemoryLayout<X>.offset(of: \.flags)),
            ("b3Shape union", MemoryLayout<S>.offset(of: \.shapeUnion), Int(CBox3DInternal.b3x_ShapeUnionOffset())),
            ("b3Shape union, as Shape.swift finds it", MemoryLayout<S>.size - MemoryLayout<Physics3D.b3ShapeUnion>.size, Int(CBox3DInternal.b3x_ShapeUnionOffset())),
            ("b3ShapeUnion size", MemoryLayout<Physics3D.b3ShapeUnion>.stride, MemoryLayout<X>.stride - Int(CBox3DInternal.b3x_ShapeUnionOffset())),
        ]
        for (name, offset, cOffset) in offsets {
            #expect(offset != nil && offset == cOffset, "\(name): offset \(String(describing: offset)), C's \(String(describing: cOffset))")
        }
        // types.h's b3ShapeType order.
        let types = [
            Physics3D.b3_capsuleShape, Physics3D.b3_compoundShape, Physics3D.b3_heightShape, Physics3D.b3_hullShape, Physics3D.b3_meshShape,
            Physics3D.b3_sphereShape, Physics3D.b3_shapeTypeCount,
        ]
        #expect(types.map(\.rawValue) == Array(0 ... 6))
        let filter = Physics3D.b3DefaultFilter()
        let cFilter = CBox3D.b3DefaultFilter()
        #expect(filter.categoryBits == cFilter.categoryBits && filter.maskBits == cFilter.maskBits && filter.groupIndex == cFilter.groupIndex)
        #expect(bytes(Physics3D.b3DefaultSurfaceMaterial()) == bytes(CBox3D.b3DefaultSurfaceMaterial()))
    }

    // MARK: Fixtures

    /// Runs `body` on `count` seeded fixtures whose blobs and pools agree.
    static func forEachFixture(seed: UInt64, count: Int, _ body: (CompoundFixture, inout Random, Int) -> Void) {
        var r = Random(seed: seed)
        for index in 0 ..< count {
            let fixture = CompoundFixture(&r)
            guard let ours = fixture.ours, let theirs = fixture.theirs, fixture.poolsAgree, blobBytes(ours) == blobBytes(theirs) else {
                Issue.record("fixture \(seed)/\(index): blobs differ or failed")
                continue
            }
            // The shape tests draw hulls and meshes from the pools.
            if fixture.swiftHulls.isEmpty || fixture.swiftMeshes.isEmpty {
                continue
            }
            body(fixture, &r, index)
        }
    }

    // MARK: Baking

    @Test(arguments: 0 ..< 8)
    func compoundsAreBox3Ds(batch: Int) {
        var r = Random(seed: 9100 + UInt64(batch))
        var tally = Tally()
        var shared = 0
        var sharedMeshes = 0
        for index in 0 ..< 150 {
            let fixture = CompoundFixture(&r)
            #expect(fixture.poolsAgree, "case \(index): hull or mesh blobs differ")
            guard let ours = fixture.ours, let theirs = fixture.theirs else {
                tally.check(fixture.ours == nil && fixture.theirs == nil, "case \(index): one is nil")
                continue
            }
            let a = blobBytes(ours)
            let b = blobBytes(theirs)
            var detail = ""
            if a != b {
                let first = (0 ..< min(a.count, b.count)).first { a[$0] != b[$0] } ?? min(a.count, b.count)
                detail = "sizes \(a.count) \(b.count), first difference at \(first)"
            }
            tally.check(a == b, "case \(index): \(detail)")
            if ours.pointee.sharedHullCount < ours.pointee.hullCount {
                shared += 1
            }
            if ours.pointee.sharedMeshCount < ours.pointee.meshCount {
                sharedMeshes += 1
            }
        }
        tally.expectAllMatched("b3CreateCompound", atLeast: 150)
        #expect(shared > 10 && sharedMeshes > 3, "only \(shared) compounds share hulls, \(sharedMeshes) meshes")
    }

    @Test func validationIsBox3Ds() {
        var tally = Tally()
        Self.forEachFixture(seed: 9200, count: 120) { fixture, r, index in
            let blob = blobBytes(fixture.ours!)
            let headerSize = MemoryLayout<Physics3D.b3CompoundData>.stride
            for trial in 0 ..< 30 {
                let buffer = UnsafeMutableRawPointer.allocate(byteCount: blob.count + 64, alignment: 16)
                defer { buffer.deallocate() }
                buffer.initializeMemory(as: UInt8.self, repeating: 0, count: blob.count + 64)
                buffer.copyMemory(from: blob, byteCount: blob.count)
                var byteCount = Int32(blob.count)
                var passNil = false
                switch trial % 10 {
                case 0:
                    break
                case 1:
                    byteCount += Int32(r.int(-16 ... 16))
                case 2:
                    // A random header byte.
                    buffer.storeBytes(of: UInt8(truncatingIfNeeded: r.next()), toByteOffset: r.int(0 ... headerSize - 1), as: UInt8.self)
                case 3:
                    buffer.storeBytes(of: Int32(r.int(-8 ... 200)), toByteOffset: MemoryLayout<Physics3D.b3CompoundData>.offset(of: \.nodeOffset)!, as: Int32.self)
                case 4:
                    buffer.storeBytes(of: Int32(r.int(-2 ... 3)), toByteOffset: MemoryLayout<Physics3D.b3CompoundData>.offset(of: \.nodeCount)!, as: Int32.self)
                case 5:
                    buffer.storeBytes(of: Int32(r.int(0 ... 1 << 26)), toByteOffset: MemoryLayout<Physics3D.b3CompoundData>.offset(of: \.nodeCount)!, as: Int32.self)
                case 6:
                    byteCount = Int32(r.int(0 ... headerSize))
                case 7:
                    passNil = true
                case 8:
                    buffer.storeBytes(of: r.next(), toByteOffset: 0, as: UInt64.self)
                default:
                    // A random byte past the header.
                    if blob.count > headerSize {
                        buffer.storeBytes(of: UInt8(truncatingIfNeeded: r.next()), toByteOffset: r.int(headerSize ... blob.count - 1), as: UInt8.self)
                    }
                }
                let bytes = passNil ? nil : buffer.assumingMemoryBound(to: UInt8.self)
                let ours = Physics3D.b3ValidateCompound(UnsafePointer(bytes), byteCount)
                let theirs = CBox3D.b3ValidateCompound(UnsafePointer(bytes), byteCount)
                tally.check(
                    UnsafeRawPointer(ours) == UnsafeRawPointer(theirs) && (trial % 10 != 0 || ours != nil),
                    "case \(index) trial \(trial): \(String(describing: ours)) \(String(describing: theirs))"
                )
            }
        }
        tally.expectAllMatched("b3ValidateCompound", atLeast: 3_000)
    }

    @Test func childrenAreBox3Ds() {
        var tally = Tally()
        Self.forEachFixture(seed: 9300, count: 200) { fixture, _, index in
            let ours = UnsafePointer(fixture.ours!)
            let theirs = UnsafePointer(fixture.theirs!)
            let base = UnsafeRawPointer(ours)
            let cBase = UnsafeRawPointer(theirs)

            tally.check(
                blobOffset(Physics3D.b3GetCompoundMaterials(ours), base) == blobOffset(CBox3D.b3GetCompoundMaterials(theirs), cBase),
                "case \(index): materials"
            )

            for i in 0 ..< ours.pointee.capsuleCount {
                tally.check(bytes(Physics3D.b3GetCompoundCapsule(ours, i)) == bytes(CBox3D.b3GetCompoundCapsule(theirs, i)), "case \(index): capsule \(i)")
            }
            for i in 0 ..< ours.pointee.sphereCount {
                tally.check(bytes(Physics3D.b3GetCompoundSphere(ours, i)) == bytes(CBox3D.b3GetCompoundSphere(theirs, i)), "case \(index): sphere \(i)")
            }
            for i in 0 ..< ours.pointee.hullCount {
                let a = Physics3D.b3GetCompoundHull(ours, i)
                let b = CBox3D.b3GetCompoundHull(theirs, i)
                tally.check(
                    blobOffset(a.hull, base) == blobOffset(b.hull, cBase) && bytes(a.transform) == bytes(b.transform) && a.materialIndex == b.materialIndex
                        && a.padding == b.padding,
                    "case \(index): hull \(i)"
                )
            }
            for i in 0 ..< ours.pointee.meshCount {
                let a = Physics3D.b3GetCompoundMesh(ours, i)
                let b = CBox3D.b3GetCompoundMesh(theirs, i)
                tally.check(
                    blobOffset(a.meshData, base) == blobOffset(b.meshData, cBase) && bytes(a.transform) == bytes(b.transform)
                        && bytes(a.scale) == bytes(b.scale) && blobOffset(a.materialIndices, base) == blobOffset(b.materialIndices, cBase)
                        && a.materialCount == b.materialCount,
                    "case \(index): mesh \(i)"
                )
            }
            for i in 0 ..< fixture.childCount {
                let a = Physics3D.b3GetCompoundChild(ours, i)
                let b = CBox3D.b3GetCompoundChild(theirs, i)
                var same = a.type.rawValue == b.type.rawValue && bytes(a.transform) == bytes(b.transform) && a.materialCount == b.materialCount
                    && blobOffset(a.materialIndices, base) == blobOffset(b.materialIndices, cBase)
                switch a.type {
                case Physics3D.b3_capsuleShape:
                    same = same && bytes(a.capsule) == bytes(b.capsule)
                case Physics3D.b3_sphereShape:
                    same = same && bytes(a.sphere) == bytes(b.sphere)
                case Physics3D.b3_hullShape:
                    same = same && blobOffset(a.hull, base) == blobOffset(b.hull, cBase)
                default:
                    same = same && blobOffset(a.mesh.data, base) == blobOffset(b.mesh.data, cBase) && bytes(a.mesh.scale) == bytes(b.mesh.scale)
                }
                tally.check(same, "case \(index): child \(i)")
            }
        }
        tally.expectAllMatched("compound accessors", atLeast: 2_000)
    }

    // MARK: Queries

    /// A point in or near the box.
    private static func point(_ r: inout Random, _ box: Physics3D.b3AABB, margin: Float = 1) -> b3Vec3 {
        b3Vec3(
            x: r.float(box.lowerBound.x - margin ... box.upperBound.x + margin),
            y: r.float(box.lowerBound.y - margin ... box.upperBound.y + margin),
            z: r.float(box.lowerBound.z - margin ... box.upperBound.z + margin)
        )
    }

    @Test(arguments: 0 ..< 4)
    func queriesAreBox3Ds(batch: Int) {
        var aabbTally = Tally()
        var rayTally = Tally()
        var castTally = Tally()
        var overlapTally = Tally()
        var queryTally = Tally()
        var moverTally = Tally()
        var sweepTally = Tally()
        var hits = 0
        var overlaps = 0
        var planeTotal = 0
        var meshHits = 0
        Self.forEachFixture(seed: 9400 + UInt64(batch), count: 60) { fixture, r, index in
            let ours = UnsafePointer(fixture.ours!)
            let theirs = UnsafePointer(fixture.theirs!)
            let bounds = ours.pointee.bounds

            for _ in 0 ..< 5 {
                let transform = r.shapeTransform()
                aabbTally.check(
                    bytes(Physics3D.b3ComputeCompoundAABB(ours, transform)) == bytes(bitcast(CBox3D.b3ComputeCompoundAABB(theirs, bitcast(transform))) as Physics3D.b3AABB),
                    "case \(index): aabb"
                )
            }

            for k in 0 ..< 40 {
                let targets = (0 ..< 3).map { _ in Self.point(&r, bounds, margin: 0) }
                var input = r.ray(targets: targets, radius: r.float(0.05 ... 1), axis: r.unitVec3())
                if k % 4 == 0 {
                    // Across the whole compound.
                    input.origin = Self.point(&r, bounds, margin: 3)
                    input.translation = b3MulSV(r.float(0.5 ... 2), b3Sub(Self.point(&r, bounds, margin: 3), input.origin))
                }
                let a = Physics3D.b3RayCastCompound(ours, input)
                let b = C.b3RayCastCompound(theirs, input)
                hits += a.hit ? 1 : 0
                if a.hit && Physics3D.b3GetCompoundChild(ours, a.childIndex).type == Physics3D.b3_meshShape {
                    meshHits += 1
                }
                rayTally.check(sameCast(a, b), "case \(index) ray \(k): \(a) vs \(b)")
            }

            for k in 0 ..< 15 {
                let count = r.int(1 ... 8)
                let center = Self.point(&r, bounds, margin: 2)
                let points = (0 ..< count).map { _ in b3Add(center, r.vec3(-0.5 ... 0.5)) }
                let radius = r.int(0 ... 2) == 0 ? 0 : r.float(0.01 ... 0.5)
                let translation = b3MulSV(r.float(0.2 ... 2), b3Sub(Self.point(&r, bounds, margin: 1), center))
                let maxFraction = r.maxFraction()
                let canEncroach = r.bool()
                var input = Physics3D.b3ShapeCastInput()
                input.translation = translation
                input.maxFraction = maxFraction
                input.canEncroach = canEncroach
                let a = points.withUnsafeBufferPointer { p in
                    input.proxy = Physics3D.b3ShapeProxy(points: p.baseAddress, count: Int32(count), radius: radius)
                    return Physics3D.b3ShapeCastCompound(ours, input)
                }
                let b = C.b3ShapeCastCompound(theirs, points, radius, translation, maxFraction, canEncroach)
                castTally.check(sameCast(a, b), "case \(index) cast \(k): \(a) vs \(b)")
            }

            for k in 0 ..< 15 {
                let transform = r.shapeTransform()
                let count = r.int(1 ... 8)
                let center = b3TransformPoint(transform, Self.point(&r, bounds, margin: 1))
                let points = (0 ..< count).map { _ in b3Add(center, r.vec3(-0.4 ... 0.4)) }
                let radius = r.int(0 ... 2) == 0 ? 0 : r.float(0.01 ... 0.5)
                let a = points.withUnsafeBufferPointer { p in
                    Physics3D.b3OverlapCompound(ours, transform, Physics3D.b3ShapeProxy(points: p.baseAddress, count: Int32(count), radius: radius))
                }
                let b = C.b3OverlapCompound(theirs, transform, points, radius)
                overlaps += a ? 1 : 0
                overlapTally.check(a == b, "case \(index) overlap \(k)")
            }

            for k in 0 ..< 10 {
                let p = Self.point(&r, bounds, margin: 1)
                let q = Self.point(&r, bounds, margin: 1)
                let box = Physics3D.b3AABB(lowerBound: b3Min(p, q), upperBound: b3Max(p, q))
                let stopAfter = r.int(0 ... 2) == 0 ? r.int(1 ... 4) : Int.max
                var children: [Int32] = []
                Physics3D.b3QueryCompound(ours, box) { compound, childIndex in
                    children.append(childIndex)
                    return compound == ours && children.count < stopAfter
                }
                let cChildren = C.b3QueryCompound(theirs, box, stopAfter: stopAfter)
                queryTally.check(children == cChildren, "case \(index) query \(k): \(children) vs \(cChildren)")
            }

            for k in 0 ..< 10 {
                let mover = r.mover(near: Self.point(&r, bounds, margin: 0), reach: 1.5)
                let capacity = Int32(r.int(1 ... 16))
                var planes = [Physics3D.b3PlaneResult](repeating: Physics3D.b3PlaneResult(), count: Int(capacity) + 64)
                let count = Physics3D.b3CollideMoverAndCompound(&planes, capacity, ours, mover)
                let theirPlanes = C.b3CollideMoverAndCompound(theirs, mover, capacity)
                let same = Int(count) == theirPlanes.count && zip(planes.prefix(Int(count)), theirPlanes).allSatisfy { sameWords($0, $1) }
                planeTotal += Int(count)
                moverTally.check(same, "case \(index) mover \(k): \(count) vs \(theirPlanes.count)")
            }

            for _ in 0 ..< 5 {
                let a = r.transform(-5 ... 5)
                let b = r.transform(-5 ... 5)
                sweepTally.check(sameWords(Physics3D.b3MakeCompoundChildSweep(a, b), C.b3MakeCompoundChildSweep(a, b)), "case \(index): sweep")
            }
        }
        aabbTally.expectAllMatched("b3ComputeCompoundAABB", atLeast: 300)
        rayTally.expectAllMatched("b3RayCastCompound", atLeast: 2_000)
        castTally.expectAllMatched("b3ShapeCastCompound", atLeast: 800)
        overlapTally.expectAllMatched("b3OverlapCompound", atLeast: 800)
        queryTally.expectAllMatched("b3QueryCompound", atLeast: 500)
        moverTally.expectAllMatched("b3CollideMoverAndCompound", atLeast: 500)
        sweepTally.expectAllMatched("b3MakeCompoundChildSweep", atLeast: 300)
        #expect(hits > 200 && overlaps > 50 && meshHits > 20 && planeTotal > 100, "only \(hits) hits (\(meshHits) on meshes), \(overlaps) overlaps, \(planeTotal) planes")
    }

    // MARK: Time of impact

    @Test(arguments: 0 ..< 4)
    func timeOfImpactIsBox3Ds(batch: Int) {
        var tally = Tally()
        var hits = 0
        var fallbacks = 0
        Self.forEachFixture(seed: 9500 + UInt64(batch), count: 100) { fixture, r, index in
            let ours = UnsafePointer(fixture.ours!)
            let theirs = UnsafePointer(fixture.theirs!)
            let bounds = ours.pointee.bounds

            var shapeA = Physics3D.b3Shape()
            shapeA.type = Physics3D.b3_compoundShape
            shapeA.compound = ours
            shapeA.sensorIndex = r.bool() ? Physics3D.B3_NULL_INDEX : 0
            let cShapeA = cShape(shapeA, theirs)

            for k in 0 ..< 50 {
                let (shapeB, cShapeB) = ShapeTests.convexShape(&r, fixture)
                let sweepA = ShapeTests.sweep(&r, near: b3Vec3_zero, moving: false)
                let start = b3Add(Self.point(&r, bounds, margin: 3), b3Vec3(x: 0, y: 0, z: 0))
                var sweepB = ShapeTests.sweep(&r, near: start, moving: true)
                // Aim B through the compound (in A's frame, A at c1, q1).
                let target = b3TransformPoint(Physics3D.b3Transform(p: sweepA.c1, q: sweepA.q1), Self.point(&r, bounds, margin: 0))
                sweepB.c1 = b3TransformPoint(Physics3D.b3Transform(p: sweepA.c1, q: sweepA.q1), start)
                sweepB.c2 = b3Add(target, b3MulSV(r.float(0 ... 2), b3Sub(target, sweepB.c1)))
                let maxFraction = r.int(0 ... 3) == 0 ? r.float(0 ... 1) : 1
                let a = withUnsafePointer(to: shapeA) { pa in
                    withUnsafePointer(to: shapeB) { pb in
                        Physics3D.b3ShapeTimeOfImpact(pa, pb, sweepA, sweepB, maxFraction)
                    }
                }
                let b = C.b3ShapeTimeOfImpact(cShapeA, cShapeB, sweepA, sweepB, maxFraction)
                hits += a.fraction > 0 && a.fraction < maxFraction ? 1 : 0
                fallbacks += a.usedFallback ? 1 : 0
                tally.check(sameWords(a, b), "case \(index) toi \(k): \(a) vs \(b)")
            }
        }
        tally.expectAllMatched("b3ShapeTimeOfImpact (compound)", atLeast: 5_000)
        #expect(hits > 300, "only \(hits) hits, \(fallbacks) fallbacks")
    }
}

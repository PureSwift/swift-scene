//
//  WorldShapeTests.swift
//  Physics3DTests
//
//  shape.c's world helpers that need no world, against copies of Box3D's
//  (wrapper_world_shape.c): the shape margin and the shape's bounds as the
//  broad-phase stores them, for every shape type; the material, sphere and
//  capsule checks, with special floats; and the user material id of a hit
//  on a mesh, height field, compound or convex shape, bit for bit.
//  Creating, changing and destroying shapes in worlds is in
//  ShapeTests+Integration.swift.
//

import CBox3D
import CBox3DInternal
@testable import Physics3D
import Testing

private typealias Tally = DistanceTests.Tally

@Suite struct WorldShapeTests {

    private static let types = [
        Physics3D.b3_capsuleShape, Physics3D.b3_sphereShape, Physics3D.b3_hullShape, Physics3D.b3_meshShape, Physics3D.b3_heightShape,
        Physics3D.b3_compoundShape,
    ]

    /// A shape of the type, as Physics3D's and Box3D's, with `materials` (count > 1) or none.
    static func shape(
        _ r: inout Random, _ type: Physics3D.b3ShapeType, _ fixture: CompoundFixture, _ heightFields: ShapeTests.HeightFields,
        materials: UnsafeMutablePointer<Physics3D.b3SurfaceMaterial>? = nil, materialCount: Int32 = 1
    ) -> (Physics3D.b3Shape, CBox3DInternal.b3x_Shape) {
        var shape = Physics3D.b3Shape()
        shape.type = type
        shape.id = r.int32(0 ... 100)
        shape.density = r.float(0.1 ... 10)
        shape.sensorIndex = Physics3D.B3_NULL_INDEX
        shape.proxyKey = Physics3D.B3_NULL_INDEX
        shape.materialCount = materialCount
        shape.material = r.material()
        shape.materials = materials
        shape.filter = Physics3D.b3DefaultFilter()
        switch type {
        case Physics3D.b3_capsuleShape:
            shape.capsule = r.capsule()
            return (shape, cShape(shape, nil))
        case Physics3D.b3_sphereShape:
            shape.sphere = r.sphere()
            return (shape, cShape(shape, nil))
        case Physics3D.b3_hullShape:
            let index = r.int(0 ... fixture.swiftHulls.count - 1)
            shape.hull = UnsafePointer(fixture.swiftHulls[index])
            return (shape, cShape(shape, fixture.cHulls[index]))
        case Physics3D.b3_meshShape:
            let index = r.int(0 ... fixture.swiftMeshes.count - 1)
            var scale = r.vec3(0.3 ... 2.5)
            if r.bool() {
                scale.y = -scale.y
            }
            shape.mesh = Physics3D.b3Mesh(data: UnsafePointer(fixture.swiftMeshes[index]), scale: scale)
            return (shape, cShape(shape, fixture.cMeshes[index]))
        case Physics3D.b3_heightShape:
            let index = r.int(0 ... heightFields.ours.count - 1)
            shape.heightField = UnsafePointer(heightFields.ours[index])
            return (shape, cShape(shape, heightFields.theirs[index]))
        default:
            shape.compound = UnsafePointer(fixture.ours!)
            return (shape, cShape(shape, fixture.theirs!))
        }
    }

    // MARK: Margin and bounds

    @Test(arguments: 0 ..< 2)
    func marginAndBoundsAreBox3Ds(batch: Int) {
        var r = Random(seed: 12_300 + UInt64(batch))
        let heightFields = ShapeTests.HeightFields(&r)
        var margins = Tally()
        var bounds = Tally()
        let proxyTypes = [Physics3D.b3_staticBody, Physics3D.b3_kinematicBody, Physics3D.b3_dynamicBody]

        CompoundTests.forEachFixture(seed: 12_400 + UInt64(batch), count: 20) { fixture, r, index in
            for type in Self.types {
                for k in 0 ..< 10 {
                    var (shape, c) = Self.shape(&r, type, fixture, heightFields)
                    let label = "case \(index) type \(type.rawValue) #\(k)"

                    let margin = withUnsafeMutablePointer(to: &shape) { Physics3D.b3ComputeShapeMargin($0) }
                    let cMargin = CBox3DInternal.b3x_ComputeShapeMargin(&c)
                    margins.check(same(margin, cMargin), "\(label): \(margin) vs \(cMargin)")

                    shape.aabbMargin = margin
                    c.aabbMargin = cMargin
                    let transform = r.shapeTransform()
                    let proxyType = proxyTypes[r.int(0 ... 2)]
                    var fat = Physics3D.b3AABB()
                    withUnsafeMutablePointer(to: &shape) { Physics3D.b3UpdateShapeAABBs($0, &fat, transform, proxyType) }
                    var cFat = CBox3D.b3AABB()
                    CBox3DInternal.b3x_UpdateShapeAABBs(&c, &cFat, bitcast(transform), Int32(proxyType.rawValue))
                    bounds.check(sameWords(fat, cFat), "\(label): fat \(fat) vs \(cFat)")
                    bounds.check(sameWords(shape.aabb, c.aabb), "\(label): aabb \(shape.aabb) vs \(c.aabb)")
                }
            }
        }

        margins.expectAllMatched("b3ComputeShapeMargin", atLeast: 500)
        bounds.expectAllMatched("b3UpdateShapeAABBs", atLeast: 1_000)
    }

    // MARK: Checks

    @Test func validityChecksAreBox3Ds() {
        var r = Random(seed: 12_500)
        var materials = Tally()
        var spheres = Tally()
        var capsules = Tally()
        var invalid = 0

        for _ in 0 ..< 4_000 {
            var material = r.material()
            material.friction = r.float(-0.2 ... 1, special: true)
            material.restitution = r.float(-0.2 ... 1, special: true)
            material.rollingResistance = r.float(-0.2 ... 1, special: true)
            material.tangentVelocity = r.vec3(-1 ... 1, special: true)
            let ok = Physics3D.b3IsValidMaterial(material)
            invalid += ok ? 0 : 1
            materials.check(ok == withCPointer(material, CBox3D.b3SurfaceMaterial.self) { CBox3DInternal.b3x_IsValidMaterial($0) }, "\(material)")

            let sphere = Physics3D.b3Sphere(center: r.vec3(-2 ... 2, special: true), radius: r.float(-0.5 ... 2, special: true))
            spheres.check(
                Physics3D.b3IsValidSphere(sphere) == withCPointer(sphere, CBox3D.b3Sphere.self) { CBox3DInternal.b3x_IsValidSphere($0) }, "\(sphere)"
            )

            let capsule = Physics3D.b3Capsule(
                center1: r.vec3(-2 ... 2, special: true), center2: r.vec3(-2 ... 2, special: true), radius: r.float(-0.5 ... 2, special: true)
            )
            capsules.check(
                Physics3D.b3IsValidCapsule(capsule) == withCPointer(capsule, CBox3D.b3Capsule.self) { CBox3DInternal.b3x_IsValidCapsule($0) },
                "\(capsule)"
            )
        }

        materials.expectAllMatched("b3IsValidMaterial")
        spheres.expectAllMatched("b3IsValidSphere")
        capsules.expectAllMatched("b3IsValidCapsule")
        #expect(invalid > 100 && invalid < 3_900, "too few valid or invalid materials: \(invalid)")
    }

    // MARK: User material ids

    @Test(arguments: 0 ..< 2)
    func userMaterialIdIsBox3Ds(batch: Int) {
        var r = Random(seed: 12_600 + UInt64(batch))
        let heightFields = ShapeTests.HeightFields(&r)
        var tally = Tally()
        let buffer = UnsafeMutablePointer<Physics3D.b3SurfaceMaterial>.allocate(capacity: 300)
        defer { buffer.deallocate() }

        CompoundTests.forEachFixture(seed: 12_700 + UInt64(batch), count: 20) { fixture, r, index in
            for type in Self.types {
                for k in 0 ..< 12 {
                    // One inline material, a heap array, or none (count zero returns zero).
                    let materialCount: Int32
                    var materials: UnsafeMutablePointer<Physics3D.b3SurfaceMaterial>?
                    switch r.int(0 ... 5) {
                    case 0:
                        materialCount = 1
                    case 1:
                        materialCount = 0
                    default:
                        materialCount = r.int32(2 ... 300)
                        for i in 0 ..< Int(materialCount) {
                            buffer[i] = r.material()
                        }
                        materials = buffer
                    }
                    var (shape, c) = Self.shape(&r, type, fixture, heightFields, materials: materials, materialCount: materialCount)
                    let label = "case \(index) type \(type.rawValue) #\(k) count \(materialCount)"

                    var childIndex: Int32 = 0
                    var triangleIndex: Int32 = 0
                    switch type {
                    case Physics3D.b3_meshShape:
                        triangleIndex = r.int32(0 ... Int(shape.mesh.data!.pointee.triangleCount) - 1)
                    case Physics3D.b3_heightShape:
                        triangleIndex = r.int32(0 ... Int(Physics3D.b3GetHeightFieldTriangleCount(shape.heightField!)) - 1)
                    case Physics3D.b3_compoundShape:
                        let compound = shape.compound!.pointee
                        let childCount = compound.capsuleCount + compound.hullCount + compound.meshCount + compound.sphereCount
                        childIndex = r.int32(0 ... Int(childCount) - 1)
                        let child = Physics3D.b3GetCompoundChild(shape.compound!, childIndex)
                        if child.type == Physics3D.b3_meshShape {
                            triangleIndex = r.int32(0 ... Int(child.shapeUnion.mesh.data!.pointee.triangleCount) - 1)
                        }
                    default:
                        triangleIndex = r.int32(0 ... 40)
                        childIndex = r.int32(0 ... 3)
                    }

                    let id = withUnsafeMutablePointer(to: &shape) { Physics3D.b3GetShapeUserMaterialId($0, childIndex, triangleIndex) }
                    let cId = CBox3DInternal.b3x_GetShapeUserMaterialId(&c, childIndex, triangleIndex)
                    tally.check(id == cId, "\(label): \(id) vs \(cId)")
                }
            }
        }

        tally.expectAllMatched("b3GetShapeUserMaterialId", atLeast: 1_000)
    }

    // MARK: Allocations

    /// `b3DestroyShapeAllocations` frees a shape's material array and leaves an inline material, and a
    /// convex shape without a debug shape needs nothing of the world.
    @Test func destroyShapeAllocationsFreesMaterials() {
        let world = UnsafeMutablePointer<Physics3D.b3World>.allocate(capacity: 1)
        world.initialize(to: Physics3D.b3World())
        defer { world.deallocate() }

        let count: Int32 = 7
        let materials = Physics3D.b3Alloc(Int(count) * MemoryLayout<Physics3D.b3SurfaceMaterial>.stride)!
            .bindMemory(to: Physics3D.b3SurfaceMaterial.self, capacity: Int(count))
        var shape = Physics3D.b3Shape()
        shape.type = Physics3D.b3_sphereShape
        shape.materials = materials
        shape.materialCount = count
        withUnsafeMutablePointer(to: &shape) { Physics3D.b3DestroyShapeAllocations(world, $0) }
        #expect(shape.materials == nil)
        #expect(shape.materialCount == 0)

        var single = Physics3D.b3Shape()
        single.type = Physics3D.b3_capsuleShape
        single.materialCount = 1
        withUnsafeMutablePointer(to: &single) { Physics3D.b3DestroyShapeAllocations(world, $0) }
        #expect(single.materialCount == 1)

        // A shape without a proxy has nothing to remove from the broad-phase.
        single.proxyKey = Physics3D.B3_NULL_INDEX
        withUnsafeMutablePointer(to: &single) { Physics3D.b3DestroyShapeProxy($0, &world.pointee.broadPhase) }
        #expect(single.proxyKey == Physics3D.B3_NULL_INDEX)
    }
}

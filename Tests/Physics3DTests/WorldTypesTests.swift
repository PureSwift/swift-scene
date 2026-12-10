//
//  WorldTypesTests.swift
//  Physics3DTests
//
//  Box3D's world types (types.h, id.h) against Physics3D's: their layouts
//  and field offsets; the default definitions of types.c and joint.c, field
//  for field, bit for bit; the enums' values; and id.h's inline helpers.
//  Tables are in WorldTypesTests+Generated.swift.
//

import CBox3D
import CBox3DInternal
import Testing
@testable import Physics3D

@Suite struct WorldTypesTests {

    /// A field: its name, Physics3D's offset, Box3D's offset and Box3D's size.
    typealias Field = (name: String, offset: Int?, cOffset: Int?, size: Int)

    static func row<S, T>(_ s: S.Type, _ c: T.Type) -> (String, Int, Int, Int, Int, Int) {
        ("\(S.self)", MemoryLayout<S>.size, MemoryLayout<S>.stride, MemoryLayout<T>.stride, MemoryLayout<S>.alignment, MemoryLayout<T>.alignment)
    }

    static func field<S, C, V, W>(_ name: String, _ s: KeyPath<S, V>, _ c: KeyPath<C, W>) -> Field {
        (name, MemoryLayout<S>.offset(of: s), MemoryLayout<C>.offset(of: c), MemoryLayout<W>.size)
    }

    // MARK: Layouts

    @Test func worldTypesHaveBox3DsLayouts() {
        for (name, size, stride, cStride, alignment, cAlignment) in Self.layoutRows {
            #expect(stride == cStride, "\(name): stride \(stride), C's \(cStride)")
            #expect(size <= cStride, "\(name): size \(size), C's stride \(cStride)")
            #expect(alignment == cAlignment, "\(name): alignment \(alignment), C's \(cAlignment)")
        }
    }

    @Test func worldTypesKeepFieldOffsets() {
        for (name, offset, cOffset, _) in Self.offsets {
            #expect(offset != nil && offset == cOffset, "\(name): offset \(String(describing: offset)), C's \(String(describing: cOffset))")
        }
    }

    /// C's anonymous union of shape pointers is `b3DebugShape.storage`: the
    /// pointer C stores is the one Physics3D reads, through any member.
    @Test func debugShapeUnionIsCsUnion() {
        let capsule = UnsafeMutablePointer<CBox3D.b3Capsule>.allocate(capacity: 1)
        defer { capsule.deallocate() }
        var c = CBox3D.b3DebugShape()
        c.shapeId = CBox3D.b3ShapeId(index1: 7, world0: 2, generation: 3)
        c.type = .init(rawValue: Physics3D.b3_capsuleShape.rawValue)
        c.capsule = UnsafePointer(capsule)
        let s: Physics3D.b3DebugShape = reinterpret(c)
        #expect(s.shapeId == Physics3D.b3ShapeId(index1: 7, world0: 2, generation: 3))
        #expect(s.type == Physics3D.b3_capsuleShape)
        #expect(UnsafeRawPointer(s.capsule) == UnsafeRawPointer(capsule))
        #expect(UnsafeRawPointer(s.mesh) == UnsafeRawPointer(capsule))

        var t = Physics3D.b3DebugShape()
        t.hull = UnsafePointer(OpaquePointer(capsule))
        let back: CBox3D.b3DebugShape = reinterpret(t)
        #expect(UnsafeRawPointer(back.hull) == UnsafeRawPointer(capsule))
        #expect(UnsafeRawPointer(back.sphere) == UnsafeRawPointer(capsule))
    }

    // MARK: Defaults

    /// The bytes of each field of a Physics3D value and Box3D's.
    private func expectSameFields<S, C>(_ s: S, _ c: C, _ fields: [Field], _ name: String) {
        withUnsafeBytes(of: s) { sb in
            withUnsafeBytes(of: c) { cb in
                for f in fields {
                    guard let offset = f.offset, let cOffset = f.cOffset else {
                        Issue.record("\(f.name): no offset")
                        continue
                    }
                    let swiftBytes = Array(sb[offset ..< offset + f.size])
                    let cBytes = Array(cb[cOffset ..< cOffset + f.size])
                    #expect(swiftBytes == cBytes, "\(name): \(f.name) is \(swiftBytes), C's \(cBytes)")
                }
            }
        }
    }

    @Test func worldBodyShapeAndQueryDefaultsAreCs() {
        expectSameFields(Physics3D.b3DefaultWorldDef(), CBox3D.b3DefaultWorldDef(), Self.fields_b3WorldDef, "b3DefaultWorldDef")
        expectSameFields(Physics3D.b3DefaultBodyDef(), CBox3D.b3DefaultBodyDef(), Self.fields_b3BodyDef, "b3DefaultBodyDef")
        expectSameFields(Physics3D.b3DefaultShapeDef(), CBox3D.b3DefaultShapeDef(), Self.fields_b3ShapeDef, "b3DefaultShapeDef")
        expectSameFields(Physics3D.b3DefaultQueryFilter(), CBox3D.b3DefaultQueryFilter(), Self.fields_b3QueryFilter, "b3DefaultQueryFilter")
        expectSameFields(Physics3D.b3DefaultExplosionDef(), CBox3D.b3DefaultExplosionDef(), Self.fields_b3ExplosionDef, "b3DefaultExplosionDef")

        // The world definition's callbacks are null, as C's.
        let def = Physics3D.b3DefaultWorldDef()
        #expect(def.frictionCallback == nil && def.restitutionCallback == nil)
        #expect(def.enqueueTask == nil && def.finishTask == nil)
        #expect(def.createDebugShape == nil && def.destroyDebugShape == nil)
    }

    @Test func jointDefaultsAreCs() {
        expectSameFields(Physics3D.b3DefaultDistanceJointDef(), CBox3D.b3DefaultDistanceJointDef(), Self.fields_b3DistanceJointDef, "b3DefaultDistanceJointDef")
        expectSameFields(Physics3D.b3DefaultMotorJointDef(), CBox3D.b3DefaultMotorJointDef(), Self.fields_b3MotorJointDef, "b3DefaultMotorJointDef")
        expectSameFields(Physics3D.b3DefaultMoverJointDef(), CBox3D.b3DefaultMoverJointDef(), Self.fields_b3MoverJointDef, "b3DefaultMoverJointDef")
        expectSameFields(Physics3D.b3DefaultPogoJointDef(), CBox3D.b3DefaultPogoJointDef(), Self.fields_b3PogoJointDef, "b3DefaultPogoJointDef")
        expectSameFields(Physics3D.b3DefaultFilterJointDef(), CBox3D.b3DefaultFilterJointDef(), Self.fields_b3FilterJointDef, "b3DefaultFilterJointDef")
        expectSameFields(Physics3D.b3DefaultParallelJointDef(), CBox3D.b3DefaultParallelJointDef(), Self.fields_b3ParallelJointDef, "b3DefaultParallelJointDef")
        expectSameFields(Physics3D.b3DefaultMotionLockJointDef(), CBox3D.b3DefaultMotionLockJointDef(), Self.fields_b3MotionLockJointDef, "b3DefaultMotionLockJointDef")
        expectSameFields(Physics3D.b3DefaultPrismaticJointDef(), CBox3D.b3DefaultPrismaticJointDef(), Self.fields_b3PrismaticJointDef, "b3DefaultPrismaticJointDef")
        expectSameFields(Physics3D.b3DefaultRevoluteJointDef(), CBox3D.b3DefaultRevoluteJointDef(), Self.fields_b3RevoluteJointDef, "b3DefaultRevoluteJointDef")
        expectSameFields(Physics3D.b3DefaultSphericalJointDef(), CBox3D.b3DefaultSphericalJointDef(), Self.fields_b3SphericalJointDef, "b3DefaultSphericalJointDef")
        expectSameFields(Physics3D.b3DefaultTireJointDef(), CBox3D.b3DefaultTireJointDef(), Self.fields_b3TireJointDef, "b3DefaultTireJointDef")
        expectSameFields(Physics3D.b3DefaultWeldJointDef(), CBox3D.b3DefaultWeldJointDef(), Self.fields_b3WeldJointDef, "b3DefaultWeldJointDef")
        expectSameFields(Physics3D.b3DefaultWheelJointDef(), CBox3D.b3DefaultWheelJointDef(), Self.fields_b3WheelJointDef, "b3DefaultWheelJointDef")
    }

    @Test func debugDrawDefaultIsCs() {
        let s = Physics3D.b3DefaultDebugDraw()
        let c = CBox3D.b3DefaultDebugDraw()
        expectSameFields(s, c, Self.fields_b3DebugDraw, "b3DefaultDebugDraw")

        // Every callback is set, as C's, to one that does nothing.
        #expect(c.DrawShapeFcn != nil && s.DrawShapeFcn != nil)
        #expect(c.DrawSegmentFcn != nil && s.DrawSegmentFcn != nil)
        #expect(c.DrawTransformFcn != nil && s.DrawTransformFcn != nil)
        #expect(c.DrawPointFcn != nil && s.DrawPointFcn != nil)
        #expect(c.DrawSphereFcn != nil && s.DrawSphereFcn != nil)
        #expect(c.DrawCapsuleFcn != nil && s.DrawCapsuleFcn != nil)
        #expect(c.DrawBoundsFcn != nil && s.DrawBoundsFcn != nil)
        #expect(c.DrawBoxFcn != nil && s.DrawBoxFcn != nil)
        #expect(c.DrawStringFcn != nil && s.DrawStringFcn != nil)

        var transform = Physics3D.b3WorldTransform_identity
        var aabb = Physics3D.b3AABB()
        let p = Physics3D.b3Vec3(x: 1, y: 2, z: 3)
        withUnsafePointer(to: &transform) { t in
            withUnsafePointer(to: &aabb) { a in
                s.DrawShapeFcn?(nil, t, Physics3D.b3_colorRed, nil)
                s.DrawSegmentFcn?(p, p, Physics3D.b3_colorRed, nil)
                s.DrawTransformFcn?(t, nil)
                s.DrawPointFcn?(p, 1, Physics3D.b3_colorRed, nil)
                s.DrawSphereFcn?(p, 1, Physics3D.b3_colorRed, 1, nil)
                s.DrawCapsuleFcn?(p, p, 1, Physics3D.b3_colorRed, 1, nil)
                s.DrawBoundsFcn?(a, Physics3D.b3_colorRed, nil)
                s.DrawBoxFcn?(p, t, Physics3D.b3_colorRed, nil)
                s.DrawStringFcn?(p, nil, Physics3D.b3_colorRed, nil)
            }
        }
    }

    // MARK: Enums and functions

    @Test func enumsAreCs() {
        let tasks: [(Physics3D.b3TaskType, CBox3D.b3TaskType)] = [
            (Physics3D.b3_taskPairs, CBox3D.b3_taskPairs), (Physics3D.b3_taskCollide, CBox3D.b3_taskCollide),
            (Physics3D.b3_taskTreeRebuild, CBox3D.b3_taskTreeRebuild), (Physics3D.b3_taskIslandSplit, CBox3D.b3_taskIslandSplit),
            (Physics3D.b3_taskSolver, CBox3D.b3_taskSolver), (Physics3D.b3_taskFinalize, CBox3D.b3_taskFinalize),
            (Physics3D.b3_taskContinuous, CBox3D.b3_taskContinuous), (Physics3D.b3_taskSensors, CBox3D.b3_taskSensors),
            (Physics3D.b3_taskTypeCount, CBox3D.b3_taskTypeCount),
        ]
        for (s, c) in tasks {
            #expect(s.rawValue == c.rawValue)
        }

        let bodies: [(Physics3D.b3BodyType, CBox3D.b3BodyType)] = [
            (Physics3D.b3_staticBody, CBox3D.b3_staticBody), (Physics3D.b3_kinematicBody, CBox3D.b3_kinematicBody),
            (Physics3D.b3_dynamicBody, CBox3D.b3_dynamicBody), (Physics3D.b3_bodyTypeCount, CBox3D.b3_bodyTypeCount),
        ]
        for (s, c) in bodies {
            #expect(s.rawValue == c.rawValue)
        }

        let joints: [(Physics3D.b3JointType, CBox3D.b3JointType)] = [
            (Physics3D.b3_parallelJoint, CBox3D.b3_parallelJoint), (Physics3D.b3_distanceJoint, CBox3D.b3_distanceJoint),
            (Physics3D.b3_filterJoint, CBox3D.b3_filterJoint), (Physics3D.b3_motorJoint, CBox3D.b3_motorJoint),
            (Physics3D.b3_prismaticJoint, CBox3D.b3_prismaticJoint), (Physics3D.b3_revoluteJoint, CBox3D.b3_revoluteJoint),
            (Physics3D.b3_sphericalJoint, CBox3D.b3_sphericalJoint), (Physics3D.b3_weldJoint, CBox3D.b3_weldJoint),
            (Physics3D.b3_wheelJoint, CBox3D.b3_wheelJoint), (Physics3D.b3_moverJoint, CBox3D.b3_moverJoint),
            (Physics3D.b3_pogoJoint, CBox3D.b3_pogoJoint), (Physics3D.b3_motionLockJoint, CBox3D.b3_motionLockJoint),
            (Physics3D.b3_tireJoint, CBox3D.b3_tireJoint),
        ]
        for (s, c) in joints {
            #expect(s.rawValue == c.rawValue)
        }

        let materials: [(Physics3D.b3DebugMaterial, CBox3D.b3DebugMaterial)] = [
            (Physics3D.b3_debugMaterialDefault, CBox3D.b3_debugMaterialDefault), (Physics3D.b3_debugMaterialMatte, CBox3D.b3_debugMaterialMatte),
            (Physics3D.b3_debugMaterialSoft, CBox3D.b3_debugMaterialSoft), (Physics3D.b3_debugMaterialDead, CBox3D.b3_debugMaterialDead),
            (Physics3D.b3_debugMaterialGlossy, CBox3D.b3_debugMaterialGlossy), (Physics3D.b3_debugMaterialMetallic, CBox3D.b3_debugMaterialMetallic),
        ]
        for (s, c) in materials {
            #expect(s.rawValue == c.rawValue)
        }

        #expect(Self.hexColors.count == 145)
        for (name, s, c) in Self.hexColors {
            #expect(s == c, "\(name): \(s), C's \(c)")
        }
    }

    @Test func debugColorsAreCs() {
        for (_, rgb, _) in Self.hexColors {
            for material in UInt32(0) ... 5 {
                let s = Physics3D.b3MakeDebugColor(Physics3D.b3HexColor(rawValue: rgb), Physics3D.b3DebugMaterial(rawValue: material))
                let c = CBox3D.b3MakeDebugColor(CBox3D.b3HexColor(rawValue: rgb), CBox3D.b3DebugMaterial(rawValue: material))
                #expect(s == c)
            }
        }
        // The high byte of a color is dropped, as C drops it.
        let high = Physics3D.b3MakeDebugColor(Physics3D.b3HexColor(rawValue: 0xAB12_3456), Physics3D.b3_debugMaterialGlossy)
        #expect(high == CBox3D.b3MakeDebugColor(CBox3D.b3HexColor(rawValue: 0xAB12_3456), CBox3D.b3_debugMaterialGlossy))

        for index in Int32(0) ..< Physics3D.B3_GRAPH_COLOR_COUNT {
            #expect(Physics3D.b3GetGraphColor(index).rawValue == CBox3D.b3GetGraphColor(index).rawValue)
        }
    }

    @Test func taskTypeNamesAreCs() {
        for raw in UInt32(0) ... 9 {
            let s = String(cString: Physics3D.b3GetTaskTypeName(Physics3D.b3TaskType(rawValue: raw)))
            let c = String(cString: CBox3D.b3GetTaskTypeName(CBox3D.b3TaskType(rawValue: raw)))
            #expect(s == c, "task \(raw): \(s), C's \(c)")
        }
    }

    // MARK: Ids

    /// C's null ids are `static const` zero initializers, which Swift can't
    /// link to, so they're the zero-initialized C ids here, as `B3_NULL_ID` is.
    @Test func nullIdsAreCs() {
        #expect(Physics3D.b3StoreWorldId(Physics3D.b3_nullWorldId) == CBox3D.b3StoreWorldId(CBox3D.b3WorldId()))
        #expect(Physics3D.b3StoreBodyId(Physics3D.b3_nullBodyId) == CBox3D.b3StoreBodyId(CBox3D.b3BodyId()))
        #expect(Physics3D.b3StoreShapeId(Physics3D.b3_nullShapeId) == CBox3D.b3StoreShapeId(CBox3D.b3ShapeId()))
        #expect(Physics3D.b3StoreJointId(Physics3D.b3_nullJointId) == CBox3D.b3StoreJointId(CBox3D.b3JointId()))
        let contact: Physics3D.b3ContactId = reinterpret(CBox3D.b3ContactId())
        #expect(contact == Physics3D.b3_nullContactId)

        #expect(B3_IS_NULL(Physics3D.b3_nullWorldId) && B3_IS_NULL(Physics3D.b3_nullBodyId))
        #expect(B3_IS_NULL(Physics3D.b3_nullShapeId) && B3_IS_NULL(Physics3D.b3_nullJointId) && B3_IS_NULL(Physics3D.b3_nullContactId))
        #expect(!B3_IS_NON_NULL(Physics3D.b3_nullWorldId) && !B3_IS_NON_NULL(Physics3D.b3_nullBodyId))
        #expect(B3_IS_NON_NULL(Physics3D.b3BodyId(index1: 1, world0: 0, generation: 0)))
        #expect(B3_IS_NON_NULL(Physics3D.b3WorldId(index1: 1, generation: 0)))
        #expect(B3_ID_EQUALS(Physics3D.b3ShapeId(index1: 3, world0: 1, generation: 2), Physics3D.b3ShapeId(index1: 3, world0: 1, generation: 2)))
        #expect(!B3_ID_EQUALS(Physics3D.b3ShapeId(index1: 3, world0: 1, generation: 2), Physics3D.b3ShapeId(index1: 3, world0: 1, generation: 4)))
        #expect(!B3_ID_EQUALS(Physics3D.b3ContactId(index1: 3, world0: 1, generation: 2), Physics3D.b3ContactId(index1: 3, world0: 2, generation: 2)))
    }

    @Test func idStorageIsCs() {
        var rng = SystemRandomNumberGenerator()
        for _ in 0 ..< 10_000 {
            let bits = UInt64.random(in: .min ... .max, using: &rng)
            let bits32 = UInt32(truncatingIfNeeded: bits)

            let world = Physics3D.b3LoadWorldId(bits32)
            let cWorld = CBox3D.b3LoadWorldId(bits32)
            #expect(world.index1 == cWorld.index1 && world.generation == cWorld.generation)
            #expect(Physics3D.b3StoreWorldId(world) == CBox3D.b3StoreWorldId(cWorld))

            let body = Physics3D.b3LoadBodyId(bits)
            let cBody = CBox3D.b3LoadBodyId(bits)
            #expect(body.index1 == cBody.index1 && body.world0 == cBody.world0 && body.generation == cBody.generation)
            #expect(Physics3D.b3StoreBodyId(body) == CBox3D.b3StoreBodyId(cBody))

            let shape = Physics3D.b3LoadShapeId(bits)
            let cShape = CBox3D.b3LoadShapeId(bits)
            #expect(shape.index1 == cShape.index1 && shape.world0 == cShape.world0 && shape.generation == cShape.generation)
            #expect(Physics3D.b3StoreShapeId(shape) == CBox3D.b3StoreShapeId(cShape))

            let joint = Physics3D.b3LoadJointId(bits)
            let cJoint = CBox3D.b3LoadJointId(bits)
            #expect(joint.index1 == cJoint.index1 && joint.world0 == cJoint.world0 && joint.generation == cJoint.generation)
            #expect(Physics3D.b3StoreJointId(joint) == CBox3D.b3StoreJointId(cJoint))

            var values = FixedArray3<UInt32>(repeating: 0)
            values[0] = UInt32(truncatingIfNeeded: bits)
            values[1] = UInt32(truncatingIfNeeded: bits >> 32)
            values[2] = UInt32(truncatingIfNeeded: bits &* 0x9E37_79B9_7F4A_7C15)
            var cValues = [values[0], values[1], values[2]]
            let contact = Physics3D.b3LoadContactId(values)
            let cContact = CBox3D.b3LoadContactId(&cValues)
            #expect(contact == reinterpret(cContact, as: Physics3D.b3ContactId.self))

            var stored = FixedArray3<UInt32>(repeating: 0)
            Physics3D.b3StoreContactId(contact, &stored)
            var cStored: [UInt32] = [0, 0, 0]
            CBox3D.b3StoreContactId(cContact, &cStored)
            #expect(stored[0] == cStored[0] && stored[1] == cStored[1] && stored[2] == cStored[2])

            // Ids with any fields, not only the loaded ones: the store
            // functions widen a negative index as C does.
            let anyBody = Physics3D.b3BodyId(index1: Int32(truncatingIfNeeded: bits), world0: UInt16(truncatingIfNeeded: bits >> 40), generation: UInt16(truncatingIfNeeded: bits >> 20))
            #expect(Physics3D.b3StoreBodyId(anyBody) == CBox3D.b3StoreBodyId(reinterpret(anyBody)))
        }
    }
}

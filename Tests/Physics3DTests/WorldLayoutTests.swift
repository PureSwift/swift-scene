//
//  WorldLayoutTests.swift
//  Physics3DTests
//
//  The world's internal types (physics_world.h, body.h, contact.h,
//  broad_phase.h, constraint_graph.h, island.h, solver_set.h, sensor.h,
//  joint.h, solver.h, contact_solver.h and the 4-wide types of
//  contact_solver_wide.inl) against Box3D's: layouts and field offsets
//  (generated, in WorldLayoutTests+Generated.swift), constants and enum
//  values, and the headers' static inline functions over seeded random
//  inputs, bit for bit. C's layouts come from wrapper_world_layout.c's
//  tables and the wrappers take the structs as void*: importing a
//  CBox3DInternal struct whose fields reach a types.h enum makes Swift
//  attribute that enum to CBox3DInternal, breaking `CBox3D.b3_...` elsewhere.
//

import CBox3D
import CBox3DInternal
@testable import Physics3D
import Testing

/// A C enum constant or a Physics3D one as an integer, whether it is
/// imported as an integer or as a struct over one.
private func value<T: BinaryInteger>(_ v: T) -> Int64 {
    Int64(v)
}

private func value<T: RawRepresentable>(_ v: T) -> Int64 where T.RawValue: BinaryInteger {
    Int64(v.rawValue)
}

@Suite struct WorldLayoutTests {

    static func swiftRow<S>(_ s: S.Type) -> (String, Int, Int, Int) {
        ("\(S.self)", MemoryLayout<S>.size, MemoryLayout<S>.stride, MemoryLayout<S>.alignment)
    }

    /// C's layouts, from wrapper_world_layout.c: (name, size, alignment).
    static func cTypes(wide: Bool) -> [(String, Int, Int)] {
        (0 ..< CBox3DInternal.b3x_WorldTypeCount(wide)).map {
            (String(cString: CBox3DInternal.b3x_WorldTypeName(wide, $0)), Int(CBox3DInternal.b3x_WorldTypeSize(wide, $0)),
             Int(CBox3DInternal.b3x_WorldTypeAlignment(wide, $0)))
        }
    }

    /// C's field offsets, from wrapper_world_layout.c.
    static func cFields(wide: Bool) -> [(String, Int)] {
        (0 ..< CBox3DInternal.b3x_WorldFieldCount(wide)).map {
            (String(cString: CBox3DInternal.b3x_WorldFieldName(wide, $0)), Int(CBox3DInternal.b3x_WorldFieldOffset(wide, $0)))
        }
    }

    // MARK: Layouts

    /// Every type has C's stride and alignment, and C's size: Swift lays a
    /// field after a nested struct at the nested struct's size, C at its
    /// stride, so a struct held by value must have C's size too. Those
    /// that end in C's tail padding have it as a field of their own.
    /// (The per-type joints, which only live in `b3JointUnion`'s bytes, may
    /// end early.)
    @Test func layoutsAreBox3DsLayouts() {
        let c = Self.cTypes(wide: false)
        #expect(c.count == Self.swiftTypes.count)
        let unionOnly: Set<String> = [
            "b3DistanceJoint", "b3MotorJoint", "b3MoverJoint", "b3PogoJoint", "b3TireJoint", "b3MotionLockJoint", "b3ParallelJoint",
            "b3PrismaticJoint", "b3RevoluteJoint", "b3SphericalJoint", "b3WeldJoint", "b3WheelJoint",
        ]
        for ((name, size, stride, alignment), (cName, cSize, cAlignment)) in zip(Self.swiftTypes, c) {
            #expect(name == cName)
            #expect(stride == cSize, "\(name): stride \(stride), C's \(cSize)")
            if unionOnly.contains(name) {
                #expect(size <= cSize, "\(name): size \(size), C's \(cSize)")
            } else {
                #expect(size == cSize, "\(name): size \(size), C's \(cSize)")
            }
            #expect(alignment == cAlignment, "\(name): alignment \(alignment), C's \(cAlignment)")
        }
        // The unions: the bytes of C's.
        #expect(MemoryLayout<Physics3D.b3ContactUnion>.size == MemoryLayout<Physics3D.b3MeshContact>.size)
        #expect(MemoryLayout<Physics3D.b3ContactUnion>.alignment == MemoryLayout<Physics3D.b3MeshContact>.alignment)
        #expect(MemoryLayout<Physics3D.b3JointUnion>.size == MemoryLayout<Physics3D.b3TireJoint>.stride)
        #expect(MemoryLayout<Physics3D.b3JointUnion>.alignment == MemoryLayout<Physics3D.b3TireJoint>.alignment)
    }

    @Test func layoutsKeepFieldOffsets() {
        let c = Self.cFields(wide: false)
        #expect(c.count == Self.swiftFields.count)
        for ((name, offset), (cName, cOffset)) in zip(Self.swiftFields, c) {
            #expect(name == cName)
            #expect(offset == cOffset, "\(name): offset \(String(describing: offset)), C's \(cOffset)")
        }
    }

#if arch(arm64)
    /// The 4-wide types have C's size and field offsets. Their alignment is
    /// `b3FloatW4`'s 4 (8 with a pointer), not NEON's 16.
    @Test func wideLayoutsAreBox3DsSizes() {
        let c = Self.cTypes(wide: true)
        #expect(c.count == Self.swiftWideTypes.count)
        for ((name, size, stride, alignment), (cName, cSize, cAlignment)) in zip(Self.swiftWideTypes, c) {
            #expect(name == cName)
            #expect(stride == cSize, "\(name): stride \(stride), C's \(cSize)")
            #expect(size == cSize, "\(name): size \(size), C's \(cSize)")
            #expect(alignment <= cAlignment && cAlignment % alignment == 0, "\(name): alignment \(alignment), C's \(cAlignment)")
        }
        let fields = Self.cFields(wide: true)
        #expect(fields.count == Self.swiftWideFields.count)
        for ((name, offset), (cName, cOffset)) in zip(Self.swiftWideFields, fields) {
            #expect(name == cName)
            #expect(offset == cOffset, "\(name): offset \(String(describing: offset)), C's \(cOffset)")
        }
        #expect(MemoryLayout<Physics3D.b3ConvexConstraintW4>.stride == Int(CBox3DInternal.b3GetWideContactConstraintByteCountW4()))
        #expect(MemoryLayout<Physics3D.b3ContactConstraintW4>.stride == Int(CBox3DInternal.b3GetWideMeshConstraintByteCountW4()))
        #expect(MemoryLayout<Physics3D.b3ContactManifoldW4>.stride == Int(CBox3DInternal.b3GetWideMeshManifoldByteCountW4()))
    }
#endif

    // MARK: Constants

    @Test func constantsAreBox3Ds() {
        #expect(Physics3D.B3_DEBUG_POINT_CAPACITY == CBox3DInternal.B3_DEBUG_POINT_CAPACITY)
        #expect(Physics3D.B3_DEBUG_LINE_CAPACITY == CBox3DInternal.B3_DEBUG_LINE_CAPACITY)
        #expect(Physics3D.B3_CROSS_SEED_COUNT == CBox3DInternal.B3_CROSS_SEED_COUNT)
        #expect(Physics3D.B3_STEP_TASK_CAPACITY == Physics3D.B3_MAX_WORKERS + 2)
        #expect(Physics3D.B3_OVERFLOW_INDEX == Physics3D.B3_GRAPH_COLOR_COUNT - 1)
        #expect(Physics3D.B3_DYNAMIC_COLOR_COUNT == Physics3D.B3_GRAPH_COLOR_COUNT - 4)
        #expect(same(Physics3D.B3_TOI_RIGID_SEPARATION, CBox3DInternal.b3x_TOIRigidSeparation()))
        #expect(same(Physics3D.B3_TOI_RIGID_SEPARATION_LIMIT, CBox3DInternal.b3x_TOIRigidSeparationLimit()))
    }

    @Test func enumsAreBox3Ds() {
        let pairs: [(String, Int64, Int64)] = [
            ("b3_staticSet", value(Physics3D.b3_staticSet), value(CBox3DInternal.b3_staticSet)),
            ("b3_disabledSet", value(Physics3D.b3_disabledSet), value(CBox3DInternal.b3_disabledSet)),
            ("b3_awakeSet", value(Physics3D.b3_awakeSet), value(CBox3DInternal.b3_awakeSet)),
            ("b3_firstSleepingSet", value(Physics3D.b3_firstSleepingSet), value(CBox3DInternal.b3_firstSleepingSet)),

            ("b3_fixedRotation", value(Physics3D.b3_fixedRotation), value(CBox3DInternal.b3_fixedRotation)),
            ("b3_isFast", value(Physics3D.b3_isFast), value(CBox3DInternal.b3_isFast)),
            ("b3_isBullet", value(Physics3D.b3_isBullet), value(CBox3DInternal.b3_isBullet)),
            ("b3_isSpeedCapped", value(Physics3D.b3_isSpeedCapped), value(CBox3DInternal.b3_isSpeedCapped)),
            ("b3_hadTimeOfImpact", value(Physics3D.b3_hadTimeOfImpact), value(CBox3DInternal.b3_hadTimeOfImpact)),
            ("b3_allowFastRotation", value(Physics3D.b3_allowFastRotation), value(CBox3DInternal.b3_allowFastRotation)),
            ("b3_enlargeBulletBounds", value(Physics3D.b3_enlargeBulletBounds), value(CBox3DInternal.b3_enlargeBulletBounds)),
            ("b3_dynamicFlag", value(Physics3D.b3_dynamicFlag), value(CBox3DInternal.b3_dynamicFlag)),
            ("b3_enableSleep", value(Physics3D.b3_enableSleep), value(CBox3DInternal.b3_enableSleep)),
            ("b3_enableContactRecycling", value(Physics3D.b3_enableContactRecycling), value(CBox3DInternal.b3_enableContactRecycling)),
            ("b3_dirtyMass", value(Physics3D.b3_dirtyMass), value(CBox3DInternal.b3_dirtyMass)),
            ("b3_enableGyroscopicTorque", value(Physics3D.b3_enableGyroscopicTorque), value(CBox3DInternal.b3_enableGyroscopicTorque)),
            ("b3_bodyTransientFlags", value(Physics3D.b3_bodyTransientFlags), value(CBox3DInternal.b3_bodyTransientFlags)),

            ("b3_contactTouchingFlag", value(Physics3D.b3_contactTouchingFlag), value(CBox3DInternal.b3_contactTouchingFlag)),
            ("b3_contactHitEventFlag", value(Physics3D.b3_contactHitEventFlag), value(CBox3DInternal.b3_contactHitEventFlag)),
            ("b3_contactEnableContactEvents", value(Physics3D.b3_contactEnableContactEvents), value(CBox3DInternal.b3_contactEnableContactEvents)),
            ("b3_contactStaticFlag", value(Physics3D.b3_contactStaticFlag), value(CBox3DInternal.b3_contactStaticFlag)),
            ("b3_contactRecycleFlag", value(Physics3D.b3_contactRecycleFlag), value(CBox3DInternal.b3_contactRecycleFlag)),
            ("b3_simTouchingFlag", value(Physics3D.b3_simTouchingFlag), value(CBox3DInternal.b3_simTouchingFlag)),
            ("b3_simDisjoint", value(Physics3D.b3_simDisjoint), value(CBox3DInternal.b3_simDisjoint)),
            ("b3_simStartedTouching", value(Physics3D.b3_simStartedTouching), value(CBox3DInternal.b3_simStartedTouching)),
            ("b3_simStoppedTouching", value(Physics3D.b3_simStoppedTouching), value(CBox3DInternal.b3_simStoppedTouching)),
            ("b3_simEnableHitEvent", value(Physics3D.b3_simEnableHitEvent), value(CBox3DInternal.b3_simEnableHitEvent)),
            ("b3_simEnablePreSolveEvents", value(Physics3D.b3_simEnablePreSolveEvents), value(CBox3DInternal.b3_simEnablePreSolveEvents)),
            ("b3_simMeshContact", value(Physics3D.b3_simMeshContact), value(CBox3DInternal.b3_simMeshContact)),
            ("b3_relativeTransformValid", value(Physics3D.b3_relativeTransformValid), value(CBox3DInternal.b3_relativeTransformValid)),
            ("b3_enableSpeculativePoints", value(Physics3D.b3_enableSpeculativePoints), value(CBox3DInternal.b3_enableSpeculativePoints)),

            ("b3_stepIdle", value(Physics3D.b3_stepIdle), value(CBox3DInternal.b3_stepIdle)),
            ("b3_stepBegin", value(Physics3D.b3_stepBegin), value(CBox3DInternal.b3_stepBegin)),
            ("b3_stepCrossPairs", value(Physics3D.b3_stepCrossPairs), value(CBox3DInternal.b3_stepCrossPairs)),
            ("b3_stepSelfPairs", value(Physics3D.b3_stepSelfPairs), value(CBox3DInternal.b3_stepSelfPairs)),
            ("b3_stepCollide", value(Physics3D.b3_stepCollide), value(CBox3DInternal.b3_stepCollide)),
            ("b3_stepSolve", value(Physics3D.b3_stepSolve), value(CBox3DInternal.b3_stepSolve)),
            ("b3_stepFinalize", value(Physics3D.b3_stepFinalize), value(CBox3DInternal.b3_stepFinalize)),
            ("b3_stepBullets", value(Physics3D.b3_stepBullets), value(CBox3DInternal.b3_stepBullets)),
            ("b3_stepSensors", value(Physics3D.b3_stepSensors), value(CBox3DInternal.b3_stepSensors)),

            ("b3_stagePrepareJoints", value(Physics3D.b3_stagePrepareJoints), value(CBox3DInternal.b3_stagePrepareJoints)),
            ("b3_stagePrepareWideContacts", value(Physics3D.b3_stagePrepareWideContacts), value(CBox3DInternal.b3_stagePrepareWideContacts)),
            ("b3_stagePrepareContacts", value(Physics3D.b3_stagePrepareContacts), value(CBox3DInternal.b3_stagePrepareContacts)),
            ("b3_stageIntegrateVelocities", value(Physics3D.b3_stageIntegrateVelocities), value(CBox3DInternal.b3_stageIntegrateVelocities)),
            ("b3_stageWarmStart", value(Physics3D.b3_stageWarmStart), value(CBox3DInternal.b3_stageWarmStart)),
            ("b3_stageSolve", value(Physics3D.b3_stageSolve), value(CBox3DInternal.b3_stageSolve)),
            ("b3_stageIntegratePositions", value(Physics3D.b3_stageIntegratePositions), value(CBox3DInternal.b3_stageIntegratePositions)),
            ("b3_stageRelax", value(Physics3D.b3_stageRelax), value(CBox3DInternal.b3_stageRelax)),
            ("b3_stageRestitution", value(Physics3D.b3_stageRestitution), value(CBox3DInternal.b3_stageRestitution)),
            ("b3_stageStoreWideImpulses", value(Physics3D.b3_stageStoreWideImpulses), value(CBox3DInternal.b3_stageStoreWideImpulses)),
            ("b3_stageStoreImpulses", value(Physics3D.b3_stageStoreImpulses), value(CBox3DInternal.b3_stageStoreImpulses)),

            ("b3_bodyBlock", value(Physics3D.b3_bodyBlock), value(CBox3DInternal.b3_bodyBlock)),
            ("b3_jointBlock", value(Physics3D.b3_jointBlock), value(CBox3DInternal.b3_jointBlock)),
            ("b3_wideContactBlock", value(Physics3D.b3_wideContactBlock), value(CBox3DInternal.b3_wideContactBlock)),
            ("b3_contactBlock", value(Physics3D.b3_contactBlock), value(CBox3DInternal.b3_contactBlock)),
            ("b3_graphJointBlock", value(Physics3D.b3_graphJointBlock), value(CBox3DInternal.b3_graphJointBlock)),
            ("b3_graphWideContactBlock", value(Physics3D.b3_graphWideContactBlock), value(CBox3DInternal.b3_graphWideContactBlock)),
            ("b3_graphContactBlock", value(Physics3D.b3_graphContactBlock), value(CBox3DInternal.b3_graphContactBlock)),
        ]
        for (name, s, c) in pairs {
            #expect(s == c, "\(name): \(s), C's \(c)")
        }
    }

    // MARK: Inline functions

    @Test func makeSoftIsCs() {
        var r = Random(seed: 0x50F7_0001)
        for i in 0 ..< 20000 {
            let hertz: Float = i % 17 == 0 ? 0 : r.float(0 ... 240, special: true)
            let zeta = r.float(0 ... 20, special: true)
            let h: Float = i % 3 == 0 ? 1.0 / 240.0 : r.float(0 ... 0.1, special: true)
            let s = Physics3D.b3MakeSoft(hertz, zeta, h)
            let c = CBox3DInternal.b3x_MakeSoft(hertz, zeta, h)
            #expect(sameWords(s, c), "b3MakeSoft(\(hertz), \(zeta), \(h)): \(s), C's \(c)")
        }
    }

    @Test func solvePointConstraintIsCs() {
        var r = Random(seed: 0x50F7_0002)
        for i in 0 ..< 20000 {
            let mA: Float = i % 5 == 0 ? 0 : r.float(0 ... 10)
            let mB: Float = i % 7 == 0 ? 0 : r.float(0 ... 10)
            let iA = i % 11 == 0 ? Physics3D.b3Matrix3() : r.mat3(-4 ... 4)
            let iB = i % 13 == 0 ? Physics3D.b3Matrix3() : r.mat3(-4 ... 4)
            let rA = r.vec3(-3 ... 3, special: i % 97 == 0)
            let rB = r.vec3(-3 ... 3)
            let rhs = r.vec3(-50 ... 50)
            let s = Physics3D.b3SolvePointConstraint(mA, mB, iA, iB, rA, rB, rhs)
            let c = CBox3DInternal.b3x_SolvePointConstraint(
                mA, mB, reinterpret(iA), reinterpret(iB), reinterpret(rA), reinterpret(rB), reinterpret(rhs)
            )
            #expect(sameWords(s, c), "b3SolvePointConstraint case \(i): \(s), C's \(c)")
        }
    }

    @Test func bodyInlinesAreCs() {
        var r = Random(seed: 0x50F7_0003)
        var body = Physics3D.b3Body()
        for _ in 0 ..< 5000 {
            body.setIndex = r.int32(-1 ... 6)
            body.localIndex = r.int32(-1 ... 100_000)
            let encoded = withUnsafePointer(to: body) { Physics3D.b3EncodeBodySimIndex($0) }
            let cEncoded = withUnsafePointer(to: body) { CBox3DInternal.b3x_EncodeBodySimIndex($0) }
            #expect(encoded == cEncoded)

            let index = r.int32(-100_000 ... 100_000)
            for e in [encoded, index, -1, -2, 0] {
                #expect(Physics3D.b3IsStaticSimIndex(e) == CBox3DInternal.b3x_IsStaticSimIndex(e))
                #expect(Physics3D.b3DecodeAwakeIndex(e) == CBox3DInternal.b3x_DecodeAwakeIndex(e))
                #expect(Physics3D.b3SleepBodySimIndex(e) == CBox3DInternal.b3x_SleepBodySimIndex(e))
            }
        }

        for _ in 0 ..< 5000 {
            var sim = Physics3D.b3BodySim()
            sim.transform = r.transform(-1000 ... 1000)
            sim.center = r.vec3(-1000 ... 1000, special: true)
            sim.center0 = r.vec3(-1000 ... 1000, special: true)
            sim.rotation0 = r.quat()
            sim.localCenter = r.vec3(-5 ... 5)
            let base = r.vec3(-1000 ... 1000)
            let s = withUnsafePointer(to: sim) { Physics3D.b3MakeRelativeSweep($0, base) }
            let c = withUnsafePointer(to: sim) { CBox3DInternal.b3x_MakeRelativeSweep($0, reinterpret(base)) }
            #expect(sameWords(s, c))
        }

        var identity = Physics3D.b3BodyState(flags: 0xFFFF_FFFF)
        CBox3DInternal.b3x_IdentityBodyState(&identity)
        #expect(bytes(Physics3D.b3_identityBodyState) == bytes(identity))
    }

    @Test func proxyKeysAreCs() {
        var r = Random(seed: 0x50F7_0004)
        for _ in 0 ..< 10000 {
            let key = r.int32(-(1 << 30) ... (1 << 30))
            #expect(value(Physics3D.B3_PROXY_TYPE(key)) == value(CBox3DInternal.b3x_ProxyType(key)))
            #expect(Physics3D.B3_PROXY_ID(key) == CBox3DInternal.b3x_ProxyId(key))
            let id = r.int32(0 ... (1 << 29))
            let type = r.int32(0 ... 2)
            #expect(
                Physics3D.B3_PROXY_KEY(id, Physics3D.b3BodyType(rawValue: UInt32(type)))
                    == CBox3DInternal.b3x_ProxyKey(id, type)
            )
        }
    }

    @Test func shapeInlinesAreCs() {
        var r = Random(seed: 0x50F7_0005)
        for _ in 0 ..< 10000 {
            let filter = Physics3D.b3Filter(categoryBits: r.next() & r.next(), maskBits: r.next() & r.next(), groupIndex: r.int32(-2 ... 2))
            var query = Physics3D.b3DefaultQueryFilter()
            query.categoryBits = r.next() & r.next()
            query.maskBits = r.next() & r.next()
            let s = Physics3D.b3ShouldQueryCollide(filter, query)
            var cFilter = CBox3D.b3Filter()
            cFilter.categoryBits = filter.categoryBits
            cFilter.maskBits = filter.maskBits
            cFilter.groupIndex = filter.groupIndex
            var cQuery = CBox3D.b3DefaultQueryFilter()
            cQuery.categoryBits = query.categoryBits
            cQuery.maskBits = query.maskBits
            let c = withUnsafePointer(to: cFilter) { f in withUnsafePointer(to: cQuery) { q in CBox3DInternal.b3x_ShouldQueryCollide(f, q) } }
            #expect(s == c)
        }

        // A shape's materials: its inline material, or its array. The same
        // address from both, over the same bytes.
        let shape = UnsafeMutablePointer<Physics3D.b3Shape>.allocate(capacity: 1)
        defer { shape.deallocate() }
        shape.initialize(to: Physics3D.b3Shape())
        let array = UnsafeMutablePointer<Physics3D.b3SurfaceMaterial>.allocate(capacity: 3)
        defer { array.deallocate() }
        for materials in [nil, array] {
            shape.pointee.materials = materials
            let s = UnsafeRawPointer(Physics3D.b3GetShapeMaterials(shape))
            let c = CBox3DInternal.b3x_GetShapeMaterials(shape)
            #expect(s == c)
            if materials == nil {
                #expect(s == UnsafeRawPointer(shape) + MemoryLayout<Physics3D.b3Shape>.offset(of: \.material)!)
            } else {
                #expect(s == UnsafeRawPointer(array))
            }
        }
    }

    /// The solver set lookups, over one world's bytes, and the manifold
    /// allocations.
    @Test func worldInlinesAreCs() {
        let world = UnsafeMutablePointer<Physics3D.b3World>.allocate(capacity: 1)
        defer { world.deallocate() }
        world.initialize(to: Physics3D.b3World())
        let cWorld = UnsafeMutableRawPointer(world)

        var sleeping = Physics3D.b3Array<Physics3D.b3SolverSet>()
        Physics3D.b3Array_Resize(&sleeping, 5)
        world.pointee.sleepingSets = sleeping
        defer { Physics3D.b3Array_Destroy(&world.pointee.sleepingSets) }

        #expect(Physics3D.b3GetSolverSetCount(world) == CBox3DInternal.b3x_GetSolverSetCount(cWorld))
        for setIndex: Int32 in 0 ..< 8 {
            let s = UnsafeRawPointer(Physics3D.b3GetSolverSet(world, setIndex))
            let c = UnsafeRawPointer(CBox3DInternal.b3x_GetSolverSet(cWorld, setIndex))
            #expect(s == c, "set \(setIndex)")
            if setIndex < Physics3D.b3_firstSleepingSet {
                #expect(UnsafeRawPointer(Physics3D.b3GetFixedSolverSet(world, setIndex)) == c)
            }
        }

        // The manifold allocators, as b3CreateWorld makes them.
        for i in 0 ..< Int(Physics3D.B3_MAX_MANIFOLDS) {
            world.pointee.manifoldAllocators[i] = Physics3D.b3CreateBlockAllocator(Int32((i + 1) * MemoryLayout<Physics3D.b3Manifold>.stride), 8)
        }
        defer {
            for i in 0 ..< Int(Physics3D.B3_MAX_MANIFOLDS) {
                Physics3D.b3DestroyBlockAllocator(&world.pointee.manifoldAllocators[i])
            }
        }
        #expect(Physics3D.b3AllocateManifolds(world, 0) == nil)
        var allocated: [(UnsafeMutablePointer<Physics3D.b3Manifold>, Int32)] = []
        for count in 1 ... Physics3D.B3_MAX_MANIFOLDS {
            let manifolds = Physics3D.b3AllocateManifolds(world, count)!
            let raw = UnsafeRawBufferPointer(start: manifolds, count: Int(count) * MemoryLayout<Physics3D.b3Manifold>.stride)
            #expect(raw.allSatisfy { $0 == 0 })
            #expect(world.pointee.manifoldAllocators[Int(count - 1)].allocationCount == 1)
            UnsafeMutableRawBufferPointer(mutating: raw).initializeMemory(as: UInt8.self, repeating: 0xA5)
            allocated.append((manifolds, count))
        }
        for (manifolds, count) in allocated {
            Physics3D.b3FreeManifolds(world, manifolds, count)
            #expect(world.pointee.manifoldAllocators[Int(count - 1)].allocationCount == 0)
        }
        Physics3D.b3FreeManifolds(world, nil, 0)
    }

    /// C's `b3_worlds`: `Physics3D.B3_MAX_WORLDS` zeroed worlds.
    @Test func worldArrayIsZeroed() {
        let raw = UnsafeRawBufferPointer(start: Physics3D.b3_worlds, count: Int(Physics3D.B3_MAX_WORLDS) * MemoryLayout<Physics3D.b3World>.stride)
        // Other suites may use worlds; the last one is never used by the tests.
        let last = raw[(Int(Physics3D.B3_MAX_WORLDS) - 1) * MemoryLayout<Physics3D.b3World>.stride ..< raw.count]
        #expect(last.allSatisfy { $0 == 0 })
        #expect(Physics3D.b3_worlds[Int(Physics3D.B3_MAX_WORLDS) - 1].inUse == false)
    }
}

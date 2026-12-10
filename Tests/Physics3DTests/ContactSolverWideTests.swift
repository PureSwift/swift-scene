//
//  ContactSolverWideTests.swift
//  Physics3DTests
//
//  contact_solver_wide.inl (ContactSolverWide.swift) against Box3D's wide4.c,
//  bit for bit, on the constraints of real worlds.
//
//  A seeded world (spheres, capsules, box and random hulls, some bullets and
//  kinematic bodies, on a static hull, mesh or height field, with friction,
//  restitution, rolling resistance, tangent speed and hit events mixed) is
//  stepped by Box3D through the pull API (`b3World_BeginStep` and
//  `b3World_ContinueStep`), so Box3D prepares every step context itself. In
//  place of the step's solver task the test runs b3SolverTask's stages, one
//  worker, in its order: for each stage of the wide contact solver it saves
//  everything those functions write (the body states, the wide convex and mesh
//  constraint buffers, the contacts' manifolds, the hit event bits and flags),
//  runs the stage's blocks with Box3D's W4 functions, saves the result,
//  restores, runs Physics3D's on the same memory (read with Physics3D's
//  layouts, which the layout tests check are C's), and compares the bytes. The
//  stages the wide solver doesn't own (integrating, the overflow contacts) run
//  once with Box3D's code. Then Box3D finishes the step.
//

import CBox3D
import CBox3DInternal
@testable import Physics3D
import Testing

extension WorldSuites {

    @Suite struct ContactSolverWideTests {

        init() {
            C.syncWorldGenerations()
        }

        @Test func byteCountsAreBox3Ds() {
            #expect(Physics3D.b3GetWideContactConstraintByteCountW4() == CBox3DInternal.b3GetWideContactConstraintByteCountW4())
            #expect(Physics3D.b3GetWideMeshConstraintByteCountW4() == CBox3DInternal.b3GetWideMeshConstraintByteCountW4())
            #expect(Physics3D.b3GetWideMeshManifoldByteCountW4() == CBox3DInternal.b3GetWideMeshManifoldByteCountW4())
        }

        @Test func zeroLanesAreZero() {
            #expect(bytes(Physics3D.b3_zeroContact.pointee) == [UInt8](repeating: 0, count: MemoryLayout<Physics3D.b3Contact>.size))
            #expect(bytes(Physics3D.b3_zeroManifold.pointee) == [UInt8](repeating: 0, count: MemoryLayout<Physics3D.b3Manifold>.size))
            #expect(bytes(Physics3D.b3_zeroBodySim.pointee) == [UInt8](repeating: 0, count: MemoryLayout<Physics3D.b3BodySim>.size))
        }

        @Test(arguments: 0 ..< UInt64(48))
        func stagesAreBox3Ds(seed: UInt64) {
            var r = Random(seed: 91_000 &+ seed)
            let scene = WideSolverScene(&r)
            defer { scene.destroy() }

            var tally = SolverTally()
            let steps = r.int(20 ... 60)
            for step in 0 ..< steps {
                if r.int(0 ... 9) == 0 {
                    CBox3D.b3World_EnableWarmStarting(scene.worldId, r.int(0 ... 3) != 0)
                }
                if r.int(0 ... 9) == 0 {
                    CBox3D.b3World_SetRestitutionThreshold(scene.worldId, r.float(0 ... 2))
                }
                let subStepCount = Int32(r.int(1 ... 6))
                let timeStep: Float = r.int(0 ... 4) == 0 ? 1.0 / 30.0 : 1.0 / 60.0
                // Sometimes the flat prepare and store stages run in blocks of one to three wide
                // constraints, so blocks start and end inside colors.
                let blockSizes = r.int(0 ... 2) == 0 ? (1 ... r.int(1 ... 3)) : nil
                let mismatch = stepWithEmulatedSolver(scene.worldId, timeStep, subStepCount, &tally, blockSizes: blockSizes, &r)
                if let mismatch {
                    Issue.record("seed \(seed) step \(step): \(mismatch)")
                    return
                }
            }
            #expect(tally.blocks[Physics3D.b3_stagePrepareWideContacts.rawValue, default: 0] > 0, "seed \(seed): no convex constraints")
        }

        /// Every entry point and branch ran, across seeds.
        @Test func stagesCoverTheSolver() {
            var tally = SolverTally()
            for seed in 0 ..< UInt64(24) {
                var r = Random(seed: 92_000 &+ seed)
                let scene = WideSolverScene(&r)
                defer { scene.destroy() }
                for _ in 0 ..< 40 {
                    if let mismatch = stepWithEmulatedSolver(scene.worldId, 1.0 / 60.0, Int32(r.int(1 ... 4)), &tally, blockSizes: nil, &r) {
                        Issue.record("seed \(seed): \(mismatch)")
                        return
                    }
                }
            }
            for name in ["convex prepare", "convex warm start", "convex push", "convex solve", "convex restitution", "convex store",
                         "mesh prepare", "mesh warm start", "mesh push", "mesh solve", "mesh restitution", "mesh store"] {
                #expect(tally.calls[name, default: 0] > 0, "\(name) never ran")
            }
            #expect(tally.restitutionSteps > 0)
            #expect(tally.hitEventSteps > 0)
        }
    }
}

// MARK: Scene

/// A seeded C world for the solver tests. The mesh and height field outlive it.
private final class WideSolverScene {
    let worldId: CBox3D.b3WorldId
    var mesh: UnsafeMutablePointer<CBox3D.b3MeshData>?
    var heightField: UnsafeMutablePointer<CBox3D.b3HeightFieldData>?

    init(_ r: inout Random) {
        var worldDef = CBox3D.b3DefaultWorldDef()
        worldDef.enableRestitutionPropagation = r.bool()
        worldDef.restitutionThreshold = r.float(0 ... 1.5)
        worldDef.hitEventThreshold = r.float(0 ... 1)
        worldDef.enableSleep = r.int(0 ... 3) != 0
        worldId = CBox3D.b3CreateWorld(&worldDef)

        var groundDef = CBox3D.b3DefaultBodyDef()
        var groundShape = CBox3D.b3DefaultShapeDef()
        groundShape.baseMaterial.friction = r.float(0.2 ... 1)
        groundShape.baseMaterial.restitution = r.bool() ? 0 : r.float(0 ... 0.6)
        groundShape.enableHitEvents = r.bool()
        if r.int(0 ... 4) == 0 {
            groundShape.baseMaterial.tangentVelocity = CBox3D.b3Vec3(x: r.float(-2 ... 2), y: 0, z: r.float(-2 ... 2))
        }
        switch r.int(0 ... 2) {
        case 0:
            groundDef.position = CBox3D.b3Vec3(x: 0, y: -1, z: 0)
            let ground = CBox3D.b3CreateBody(worldId, &groundDef)
            var box = CBox3D.b3MakeBoxHull(20, 1, 20)
            _ = CBox3D.b3CreateHullShape(ground, &groundShape, &box.base)
        case 1:
            let ground = CBox3D.b3CreateBody(worldId, &groundDef)
            mesh = r.bool() ? CBox3D.b3CreateGridMesh(16, 16, 1.0, 0, true) : CBox3D.b3CreateWaveMesh(16, 16, 1.0, 0.4, 0.15, 0.2)
            _ = CBox3D.b3CreateMeshShape(ground, &groundShape, mesh, CBox3D.b3Vec3(x: 1, y: 1, z: 1))
        default:
            groundDef.position = CBox3D.b3Vec3(x: -8, y: 0, z: -8)
            let ground = CBox3D.b3CreateBody(worldId, &groundDef)
            heightField = r.bool()
                ? CBox3D.b3CreateGrid(17, 17, CBox3D.b3Vec3(x: 1, y: 1, z: 1), false)
                : CBox3D.b3CreateWave(17, 17, CBox3D.b3Vec3(x: 1, y: 0.4, z: 1), 0.1, 0.15, false)
            _ = CBox3D.b3CreateHeightFieldShape(ground, &groundShape, heightField)
        }

        let bodyCount = r.int(6 ... 40)
        for _ in 0 ..< bodyCount {
            var bodyDef = CBox3D.b3DefaultBodyDef()
            let kind = r.int(0 ... 19)
            bodyDef.type = kind == 0 ? CBox3D.b3_kinematicBody : CBox3D.b3_dynamicBody
            bodyDef.position = CBox3D.b3Vec3(x: r.float(-4 ... 4), y: r.float(0.3 ... 6), z: r.float(-4 ... 4))
            let q = r.quat()
            bodyDef.rotation = CBox3D.b3Quat(v: CBox3D.b3Vec3(x: q.v.x, y: q.v.y, z: q.v.z), s: q.s)
            let v = r.vec3(-1 ... 1)
            bodyDef.linearVelocity = CBox3D.b3Vec3(x: v.x, y: v.y, z: v.z)
            let w = r.vec3(-2 ... 2)
            bodyDef.angularVelocity = CBox3D.b3Vec3(x: w.x, y: w.y, z: w.z)
            if kind == 1 || kind == 2 {
                // Fast bodies, so some contacts come from a time of impact.
                bodyDef.isBullet = kind == 1
                bodyDef.linearVelocity = CBox3D.b3Vec3(x: r.float(-5 ... 5), y: -r.float(20 ... 80), z: r.float(-5 ... 5))
            }
            bodyDef.allowFastRotation = r.int(0 ... 9) == 0
            let body = CBox3D.b3CreateBody(worldId, &bodyDef)

            for _ in 0 ..< (r.int(0 ... 5) == 0 ? 2 : 1) {
                var def = CBox3D.b3DefaultShapeDef()
                def.density = r.float(0.5 ... 3)
                def.baseMaterial.friction = r.int(0 ... 9) == 0 ? 0 : r.float(0 ... 1)
                def.baseMaterial.restitution = r.int(0 ... 2) == 0 ? r.float(0 ... 0.9) : 0
                def.baseMaterial.rollingResistance = r.int(0 ... 2) == 0 ? r.float(0 ... 0.3) : 0
                if r.int(0 ... 9) == 0 {
                    def.baseMaterial.tangentVelocity = CBox3D.b3Vec3(x: r.float(-1 ... 1), y: r.float(-1 ... 1), z: r.float(-1 ... 1))
                }
                def.enableHitEvents = r.bool()
                let offset = r.vec3(-0.3 ... 0.3)
                switch r.int(0 ... 3) {
                case 0:
                    var sphere = CBox3D.b3Sphere(center: CBox3D.b3Vec3(x: offset.x, y: offset.y, z: offset.z), radius: r.float(0.1 ... 0.6))
                    _ = CBox3D.b3CreateSphereShape(body, &def, &sphere)
                case 1:
                    let axis = r.vec3(-0.5 ... 0.5)
                    var capsule = CBox3D.b3Capsule(
                        center1: CBox3D.b3Vec3(x: offset.x - axis.x, y: offset.y - axis.y, z: offset.z - axis.z),
                        center2: CBox3D.b3Vec3(x: offset.x + axis.x, y: offset.y + axis.y, z: offset.z + axis.z),
                        radius: r.float(0.1 ... 0.4)
                    )
                    _ = CBox3D.b3CreateCapsuleShape(body, &def, &capsule)
                case 2:
                    var box = CBox3D.b3MakeBoxHull(r.float(0.1 ... 0.7), r.float(0.1 ... 0.7), r.float(0.1 ... 0.7))
                    _ = CBox3D.b3CreateHullShape(body, &def, &box.base)
                default:
                    var points = [CBox3D.b3Vec3]()
                    for _ in 0 ..< r.int(6 ... 16) {
                        let p = r.vec3(-0.6 ... 0.6)
                        points.append(CBox3D.b3Vec3(x: p.x, y: p.y, z: p.z))
                    }
                    if let hull = CBox3D.b3CreateHull(points, Int32(points.count), 32) {
                        _ = CBox3D.b3CreateHullShape(body, &def, hull)
                        CBox3D.b3DestroyHull(hull)
                    } else {
                        var sphere = CBox3D.b3Sphere(center: CBox3D.b3Vec3(x: 0, y: 0, z: 0), radius: 0.3)
                        _ = CBox3D.b3CreateSphereShape(body, &def, &sphere)
                    }
                }
            }
        }
    }

    func destroy() {
        CBox3D.b3DestroyWorld(worldId)
        if let mesh {
            CBox3D.b3DestroyMesh(mesh)
        }
        if let heightField {
            CBox3D.b3DestroyHeightField(heightField)
        }
    }
}

// MARK: Stepping

private struct SolverTally {
    /// Blocks run, by stage type.
    var blocks: [UInt32: Int] = [:]
    /// Entry point calls, by name.
    var calls: [String: Int] = [:]
    var restitutionSteps = 0
    var hitEventSteps = 0
}

/// Steps a C world with Box3D's pull API, running b3SolverTask's stages in
/// place of the solver task and checking each wide contact stage against
/// Physics3D's. Returns the first difference.
private func stepWithEmulatedSolver(
    _ worldId: CBox3D.b3WorldId, _ timeStep: Float, _ subStepCount: Int32, _ tally: inout SolverTally,
    blockSizes: ClosedRange<Int>?, _ r: inout Random
) -> String? {
    var mismatch: String?
    var batch = CBox3D.b3World_BeginStep(worldId, timeStep, subStepCount)
    while batch.count > 0 {
        for i in 0 ..< Int(batch.count) {
            let task = batch.tasks![i]
            if task.type == CBox3D.b3_taskSolver {
                if mismatch == nil {
                    let world = C.world(worldId)
                    mismatch = emulateSolverTask(world, world.pointee.stepContext!, &tally, blockSizes: blockSizes, &r)
                } else {
                    // Keep the step going on Box3D's results.
                    let world = C.world(worldId)
                    var ignored = SolverTally()
                    _ = emulateSolverTask(world, world.pointee.stepContext!, &ignored, blockSizes: nil, &r)
                }
            } else {
                task.fcn!(task.context)
            }
        }
        batch = CBox3D.b3World_ContinueStep(worldId)
    }
    return mismatch
}

/// A span of C memory the wide contact solver writes.
private struct Region {
    let name: String
    let base: UnsafeMutableRawPointer
    let count: Int
}

private func solverRegions(_ world: P3World, _ context: UnsafeMutablePointer<Physics3D.b3StepContext>) -> [Region] {
    var regions = [Region]()
    let awakeSet = Physics3D.b3GetSolverSet(world, Physics3D.b3_awakeSet)
    let states = awakeSet.pointee.bodyStates
    if states.count > 0 {
        regions.append(Region(name: "body states", base: UnsafeMutableRawPointer(states.data!), count: Int(states.count) * MemoryLayout<Physics3D.b3BodyState>.stride))
    }

    let wideCount = Int(context.pointee.wideContactCount) * Int(Physics3D.b3GetWideContactConstraintByteCountW4())
    if wideCount > 0 {
        regions.append(Region(name: "wide convex constraints", base: context.pointee.wideConstraints!, count: wideCount))
    }

    let groupCount = context.pointee.meshPrepareSpans[Int(context.pointee.activeColorCount)].start
    if groupCount > 0 {
        let slotCount = context.pointee.wideMeshManifoldStarts![Int(groupCount)]
        let meshCount = Int(groupCount) * Int(Physics3D.b3GetWideMeshConstraintByteCountW4()) + Int(slotCount) * Int(Physics3D.b3GetWideMeshManifoldByteCountW4())
        regions.append(Region(name: "wide mesh constraints", base: context.pointee.wideMeshConstraints!, count: meshCount))
    }

    let contacts = world.pointee.contacts
    for i in 0 ..< Int(contacts.count) {
        let contact = contacts.data! + i
        if contact.pointee.setIndex == Physics3D.b3_awakeSet && contact.pointee.colorIndex != Physics3D.B3_NULL_INDEX
            && contact.pointee.manifoldCount > 0, let manifolds = contact.pointee.manifolds {
            regions.append(Region(
                name: "contact \(i) manifolds", base: UnsafeMutableRawPointer(manifolds),
                count: Int(contact.pointee.manifoldCount) * MemoryLayout<Physics3D.b3Manifold>.stride
            ))
        }
    }

    let taskContext = world.pointee.taskContexts.data!
    if taskContext.pointee.hitEventBitSet.blockCount > 0 {
        regions.append(Region(name: "hit event bits", base: UnsafeMutableRawPointer(taskContext.pointee.hitEventBitSet.bits!), count: Int(taskContext.pointee.hitEventBitSet.blockCount) * 8))
    }
    regions.append(Region(name: "hasHitEvents", base: UnsafeMutableRawPointer(Physics3D.b3Address(of: &taskContext.pointee.hasHitEvents)), count: 1))
    regions.append(Region(name: "anyRestitution", base: UnsafeMutableRawPointer(Physics3D.b3Address(of: &context.pointee.anyRestitution)), count: 4))
    return regions
}

private func capture(_ regions: [Region]) -> [[UInt8]] {
    regions.map { Array(UnsafeRawBufferPointer(start: $0.base, count: $0.count)) }
}

private func restore(_ regions: [Region], _ saved: [[UInt8]]) {
    for (region, bytes) in zip(regions, saved) {
        bytes.withUnsafeBytes { region.base.copyMemory(from: $0.baseAddress!, byteCount: region.count) }
    }
}

/// Runs b3SolverTask's orchestrator with one worker.
private func emulateSolverTask(
    _ world: P3World, _ context: UnsafeMutablePointer<Physics3D.b3StepContext>, _ tally: inout SolverTally,
    blockSizes: ClosedRange<Int>?, _ r: inout Random
) -> String? {
    let raw = UnsafeMutableRawPointer(context)
    let stages = context.pointee.stages!
    let activeColorCount = context.pointee.activeColorCount
    let regions = solverRegions(world, context)
    var mismatch: String?

    func shared(_ stageIndex: Int32) {
        for b in 0 ..< stages[Int(stageIndex)].blockCount {
            b3x_B_ExecuteBlock(raw, stageIndex, b)
        }
    }

    func compare(_ stageIndex: Int32) {
        let stage = stages + Int(stageIndex)
        if stage.pointee.blockCount == 0 {
            return
        }

        // The flat stages, re-blocked: the stage's blocks swapped for finer ones over the same range.
        let originalBlocks = stage.pointee.blocks!
        let originalCount = stage.pointee.blockCount
        var fine: UnsafeMutablePointer<Physics3D.b3SyncBlock>?
        let type = stage.pointee.type
        let flat = type == Physics3D.b3_stagePrepareWideContacts || type == Physics3D.b3_stagePrepareContacts
            || type == Physics3D.b3_stageStoreWideImpulses || type == Physics3D.b3_stageStoreImpulses
        if let blockSizes, flat {
            let start = originalBlocks[0].block.startIndex
            let last = originalBlocks[Int(originalCount) - 1].block
            let end = last.startIndex + Int32(last.count)
            var sizes = [Int32]()
            var index = start
            while index < end {
                let size = min(Int32(r.int(blockSizes)), end - index)
                sizes.append(size)
                index += size
            }
            fine = .allocate(capacity: sizes.count)
            index = start
            for (k, size) in sizes.enumerated() {
                var block = originalBlocks[0]
                block.block.startIndex = index
                block.block.count = UInt16(size)
                fine![k] = block
                index += size
            }
            stage.pointee.blocks = fine
            stage.pointee.blockCount = Int32(sizes.count)
        }
        defer {
            if let fine {
                stage.pointee.blocks = originalBlocks
                stage.pointee.blockCount = originalCount
                fine.deallocate()
            }
        }

        let blockCount = stage.pointee.blockCount
        let saved = capture(regions)
        for b in 0 ..< blockCount {
            b3x_B_ExecuteBlock(raw, stageIndex, b)
        }
        let theirs = capture(regions)
        restore(regions, saved)
        for b in 0 ..< blockCount {
            runBlock(context, stage, stage.pointee.blocks![Int(b)].block, &tally)
        }
        let ours = capture(regions)
        tally.blocks[stage.pointee.type.rawValue, default: 0] += Int(blockCount)
        if mismatch == nil {
            for k in 0 ..< regions.count where ours[k] != theirs[k] {
                let offset = zip(ours[k], theirs[k]).enumerated().first { $0.element.0 != $0.element.1 }!.offset
                mismatch = "stage \(stageIndex) (type \(stage.pointee.type.rawValue)): \(regions[k].name) differ at byte \(offset) of \(regions[k].count)"
                break
            }
        }
        // Continue with Box3D's results.
        restore(regions, theirs)
    }

    var stageIndex: Int32 = 0

    // Prepare joints, prepare convex contacts, prepare mesh contacts
    shared(stageIndex)
    stageIndex += 1
    compare(stageIndex)
    stageIndex += 1
    compare(stageIndex)
    stageIndex += 1

    // Single-threaded overflow work. These constraints don't fit in the graph coloring.
    b3x_B_ContactsOverflow(raw, 0)

    for _ in 0 ..< context.pointee.subStepCount {
        var iterationStageIndex = stageIndex

        // Integrate velocities
        shared(iterationStageIndex)
        iterationStageIndex += 1

        // Warm start constraints
        b3x_B_ContactsOverflow(raw, 1)
        for _ in 0 ..< activeColorCount {
            compare(iterationStageIndex)
            iterationStageIndex += 1
        }

        // Solve constraints (one iteration)
        b3x_B_ContactsOverflow(raw, 2)
        for _ in 0 ..< activeColorCount {
            compare(iterationStageIndex)
            iterationStageIndex += 1
        }

        // Integrate positions
        shared(iterationStageIndex)
        iterationStageIndex += 1

        // Relax constraints (one iteration)
        b3x_B_ContactsOverflow(raw, 3)
        for _ in 0 ..< activeColorCount {
            compare(iterationStageIndex)
            iterationStageIndex += 1
        }
    }

    stageIndex += 1 + activeColorCount + activeColorCount + 1 + activeColorCount

    let restitutionIterations = world.pointee.restitutionIterations
    if restitutionIterations > 0 && context.pointee.anyRestitution.value != 0 {
        tally.restitutionSteps += 1
        for _ in 0 ..< restitutionIterations {
            b3x_B_ContactsOverflow(raw, 4)
            var iterationStageIndex = stageIndex
            for _ in 0 ..< activeColorCount {
                compare(iterationStageIndex)
                iterationStageIndex += 1
            }
        }
    }

    stageIndex += activeColorCount

    // Store impulses
    b3x_B_ContactsOverflow(raw, 5)
    compare(stageIndex)
    stageIndex += 1
    compare(stageIndex)
    stageIndex += 1

    if world.pointee.taskContexts.data!.pointee.hasHitEvents {
        tally.hitEventSteps += 1
    }

    if stageIndex != context.pointee.stageCount && mismatch == nil {
        mismatch = "ran \(stageIndex) stages of \(context.pointee.stageCount)"
    }
    return mismatch
}

/// b3ExecuteBlock's dispatch, with Physics3D's functions, for the wide contact stages.
private func runBlock(
    _ context: UnsafeMutablePointer<Physics3D.b3StepContext>, _ stage: UnsafeMutablePointer<Physics3D.b3SolverStage>,
    _ block: Physics3D.b3SolverBlock, _ tally: inout SolverTally
) {
    let blockType = Physics3D.b3SolverBlockType(rawValue: UInt32(block.blockType))
    let wide = blockType == Physics3D.b3_graphWideContactBlock
    let mesh = blockType == Physics3D.b3_graphContactBlock
    func count(_ name: String) {
        tally.calls[name, default: 0] += 1
    }

    switch stage.pointee.type {
    case Physics3D.b3_stagePrepareWideContacts:
        Physics3D.b3PrepareContacts_ConvexW4(block, context)
        count("convex prepare")
    case Physics3D.b3_stagePrepareContacts:
        Physics3D.b3PrepareContacts_MeshWideW4(block, context)
        count("mesh prepare")
    case Physics3D.b3_stageWarmStart:
        if wide {
            Physics3D.b3WarmStartContacts_ConvexW4(block, context)
            count("convex warm start")
        } else if mesh {
            Physics3D.b3WarmStartContacts_MeshWideW4(block, context)
            count("mesh warm start")
        }
    case Physics3D.b3_stageSolve:
        if wide {
            Physics3D.b3PushContacts_ConvexW4(block, context)
            count("convex push")
        } else if mesh {
            Physics3D.b3PushContacts_MeshWideW4(block, context)
            count("mesh push")
        }
    case Physics3D.b3_stageRelax:
        if wide {
            Physics3D.b3SolveContacts_ConvexW4(block, context)
            count("convex solve")
        } else if mesh {
            Physics3D.b3SolveContacts_MeshWideW4(block, context)
            count("mesh solve")
        }
    case Physics3D.b3_stageRestitution:
        if wide {
            Physics3D.b3ApplyRestitution_ConvexW4(block, context)
            count("convex restitution")
        } else if mesh {
            Physics3D.b3ApplyRestitution_MeshWideW4(block, context)
            count("mesh restitution")
        }
    case Physics3D.b3_stageStoreWideImpulses:
        Physics3D.b3StoreImpulses_ConvexW4(block, context, 0)
        count("convex store")
    case Physics3D.b3_stageStoreImpulses:
        Physics3D.b3StoreImpulses_MeshWideW4(block, context, 0)
        count("mesh store")
    default:
        break
    }
}

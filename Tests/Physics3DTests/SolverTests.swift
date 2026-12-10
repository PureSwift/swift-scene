//
//  SolverTests.swift
//  Physics3DTests
//
//  solver.c against Box3D's, bit for bit: the velocity and position
//  integrators on seeded random bodies, the block and stage set-up
//  (b3ComputeBlockCount, b3InitBlocks, b3InitColorStages,
//  GetWorkerStartIndex), the layouts of its local types, b3BeginSolve's
//  blocks, stages, spans and stack allocations on copies of worlds Box3D
//  stepped (with convex and mesh contacts and joints), and finalization
//  with continuous collision (fast bodies against static shapes, bullets
//  against dynamic and kinematic ones, sensor hits), b3BeginBullets and
//  b3EndBullets (bullet proxies, sensor hits, island sleep) on the same
//  scene built in both libraries. The solver task needs the contact solver:
//  Solver+Integration.swift runs it.
//

import CBox3D
import CBox3DInternal
@testable import Physics3D
import Testing

// MARK: Bodies

/// Random body sims and states for the integrators, the same in two copies.
private struct Bodies {
    let count: Int
    let sims: (UnsafeMutablePointer<Physics3D.b3BodySim>, UnsafeMutablePointer<Physics3D.b3BodySim>)
    let states: (UnsafeMutablePointer<Physics3D.b3BodyState>, UnsafeMutablePointer<Physics3D.b3BodyState>)

    init(_ r: inout Random) {
        count = r.int(1 ... 80)
        let sims = zeroed(Physics3D.b3BodySim.self, count)
        let states = zeroed(Physics3D.b3BodyState.self, count)
        for i in 0 ..< count {
            var sim = Physics3D.b3BodySim()
            sim.transform.p = r.vec3(-100 ... 100)
            sim.transform.q = r.quat()
            sim.center = sim.transform.p
            sim.invMass = r.int(0 ... 4) == 0 ? 0 : r.float(0.01 ... 10)
            // A symmetric inertia, anisotropic.
            let (a, b, c) = (r.float(0.1 ... 5), r.float(0.1 ... 5), r.float(0.1 ... 5))
            let (d, e, f) = (r.float(-0.1 ... 0.1), r.float(-0.1 ... 0.1), r.float(-0.1 ... 0.1))
            sim.inertia = Physics3D.b3Matrix3(
                cx: Physics3D.b3Vec3(x: a, y: d, z: e), cy: Physics3D.b3Vec3(x: d, y: b, z: f), cz: Physics3D.b3Vec3(x: e, y: f, z: c)
            )
            sim.invInertiaWorld = Physics3D.b3Matrix3(cx: r.vec3(-2 ... 2), cy: r.vec3(-2 ... 2), cz: r.vec3(-2 ... 2))
            sim.force = r.vec3(-50 ... 50)
            sim.torque = r.vec3(-50 ... 50)
            sim.linearDamping = r.bool() ? 0 : r.float(0 ... 2)
            sim.angularDamping = r.bool() ? 0 : r.float(0 ... 2)
            sim.gravityScale = r.float(-1 ... 2)
            sim.flags = r.bool() ? Physics3D.b3_enableGyroscopicTorque : 0
            sims[i] = sim

            var state = Physics3D.b3BodyState()
            state.linearVelocity = r.vec3(r.bool() ? -2 ... 2 : -400 ... 400)
            state.angularVelocity = r.vec3(r.bool() ? -2 ... 2 : -200 ... 200)
            state.deltaPosition = r.bool() ? Physics3D.b3Vec3() : r.vec3(-1 ... 1)
            state.deltaRotation = r.bool() ? Physics3D.b3Quat_identity : r.quat()
            state.flags = r.bool() ? Physics3D.b3_allowFastRotation : 0
            states[i] = state
        }
        let simCopy = zeroed(Physics3D.b3BodySim.self, count)
        simCopy.update(from: sims, count: count)
        let stateCopy = zeroed(Physics3D.b3BodyState.self, count)
        stateCopy.update(from: states, count: count)
        self.sims = (sims, simCopy)
        self.states = (states, stateCopy)
    }

    func free() {
        sims.0.deallocate()
        sims.1.deallocate()
        states.0.deallocate()
        states.1.deallocate()
    }

    /// The first difference of the two copies.
    func difference() -> String? {
        for i in 0 ..< count {
            if bytes(states.0[i]) != bytes(states.1[i]) {
                return "state \(i): \(states.0[i]), C's \(states.1[i])"
            }
            if bytes(sims.0[i]) != bytes(sims.1[i]) {
                return "sim \(i)"
            }
        }
        return nil
    }
}

// MARK: Locations

/// Where a pointer points, by region and byte offset, so that two worlds'
/// pointers compare: the stack, a graph color's arrays, the world, the step
/// context's worker contexts, or the heap.
private func locate(_ p: UnsafeRawPointer?, _ world: P3World, _ context: UnsafeMutablePointer<Physics3D.b3StepContext>) -> String {
    guard let p else {
        return "nil"
    }
    if let memory = world.pointee.stack.memory, p >= UnsafeRawPointer(memory), p < UnsafeRawPointer(memory) + Int(world.pointee.stack.capacity) {
        return "stack+\(p - UnsafeRawPointer(memory))"
    }
    if p == UnsafeRawPointer(world) {
        return "world"
    }
    let workers = UnsafeRawPointer(Physics3D.b3Address(of: &context.pointee.workerContexts.storage))
    if p >= workers && p < workers + MemoryLayout<Physics3D.b3WorkerContext>.stride * Int(Physics3D.B3_MAX_WORKERS) {
        return "worker+\(p - workers)"
    }
    let colors = graphColors(world)
    for i in 0 ..< Int(Physics3D.B3_GRAPH_COLOR_COUNT) {
        let color = colors[i]
        func within<T>(_ name: String, _ a: Physics3D.b3Array<T>) -> String? {
            guard let data = a.data else {
                return nil
            }
            let base = UnsafeRawPointer(data)
            if p >= base && p < base + Int(a.capacity) * MemoryLayout<T>.stride {
                return "color \(i) \(name)+\(p - base)"
            }
            return nil
        }
        if let s = within("convexContacts", color.convexContacts) ?? within("contacts", color.contacts) ?? within("jointSims", color.jointSims) {
            return s
        }
    }
    return "heap"
}

// MARK: Tests

@Suite struct SolverTests {

    @Test(arguments: 1 ... 64 as ClosedRange<UInt64>)
    func integratorsAreBox3Ds(seed: UInt64) {
        var r = Random(seed: seed &* 1009)
        let bodies = Bodies(&r)
        defer { bodies.free() }

        let world = zeroed(Physics3D.b3World.self)
        defer { world.deallocate() }
        world.pointee.gravity = r.vec3(-20 ... 20)

        let contexts = (zeroed(Physics3D.b3StepContext.self), zeroed(Physics3D.b3StepContext.self))
        defer {
            contexts.0.deallocate()
            contexts.1.deallocate()
        }
        let subStepCount = r.int(1 ... 8)
        let dt: Float = r.bool() ? 1.0 / 60.0 : r.float(0.001 ... 0.1)
        for (context, sims, states) in [(contexts.0, bodies.sims.0, bodies.states.0), (contexts.1, bodies.sims.1, bodies.states.1)] {
            context.pointee.world = world
            context.pointee.sims = sims
            context.pointee.states = states
            context.pointee.dt = dt
            context.pointee.inv_dt = 1 / dt
            context.pointee.h = dt / Float(subStepCount)
            context.pointee.maxLinearVelocity = r.int(0 ... 3) == 0 ? 4 : 400
        }
        contexts.1.pointee.maxLinearVelocity = contexts.0.pointee.maxLinearVelocity

        var block = Physics3D.b3SolverBlock()
        block.startIndex = Int32(r.int(0 ... bodies.count - 1))
        block.count = UInt16(r.int(1 ... bodies.count - Int(block.startIndex)))

        for _ in 0 ..< subStepCount {
            Physics3D.b3IntegrateVelocitiesTask(block, contexts.0)
            withUnsafePointer(to: block) { CBox3DInternal.b3x_IntegrateVelocitiesTask(UnsafeRawPointer($0), UnsafeMutableRawPointer(contexts.1)) }
            if let d = bodies.difference() {
                Issue.record("seed \(seed), velocities: \(d)")
                return
            }
            Physics3D.b3IntegratePositionsTask(block, contexts.0)
            withUnsafePointer(to: block) { CBox3DInternal.b3x_IntegratePositionsTask(UnsafeRawPointer($0), UnsafeMutableRawPointer(contexts.1)) }
            if let d = bodies.difference() {
                Issue.record("seed \(seed), positions: \(d)")
                return
            }
        }
    }

    @Test func blockCountsAreBox3Ds() {
        var r = Random(seed: 41)
        for i in 0 ..< 4000 {
            let itemCount = i < 200 ? i : r.int(0 ... 200_000)
            let minSize = [4, 32, r.int(1 ... 64)][r.int(0 ... 2)]
            let maxBlockCount = 4 * r.int(1 ... 32)
            let dim = Physics3D.b3ComputeBlockCount(Int32(itemCount), Int32(minSize), Int32(maxBlockCount))
            var size: Int32 = -1
            var count: Int32 = -1
            CBox3DInternal.b3x_ComputeBlockCount(Int32(itemCount), Int32(minSize), Int32(maxBlockCount), &size, &count)
            #expect(dim.size == size && dim.count == count, "\(itemCount) items, \(minSize), \(maxBlockCount)")
        }
    }

    @Test func blocksAreBox3Ds() {
        var r = Random(seed: 43)
        for i in 0 ..< 500 {
            let itemCount = r.int(1 ... 20000)
            let dim = Physics3D.b3ComputeBlockCount(Int32(itemCount), Int32([4, 32][i % 2]), Int32(4 * r.int(1 ... 8)))
            let count = Int(dim.count)
            let ours = zeroed(Physics3D.b3SyncBlock.self, count)
            let theirs = zeroed(Physics3D.b3SyncBlock.self, count)
            defer {
                ours.deallocate()
                theirs.deallocate()
            }
            // Stale sync indices, as a previous step leaves them.
            for k in 0 ..< count {
                ours[k].syncIndex = Physics3D.b3AtomicInt(value: Int32(k + 7))
                theirs[k].syncIndex = ours[k].syncIndex
            }
            let blockType = UInt8(r.int(0 ... 5))
            let colorIndex = UInt8(r.int(0 ... 255))
            Physics3D.b3InitBlocks(ours, dim, Int32(itemCount), blockType, colorIndex)
            CBox3DInternal.b3x_InitBlocks(UnsafeMutableRawPointer(theirs), dim.size, dim.count, Int32(itemCount), blockType, colorIndex)
            for k in 0 ..< count where bytes(ours[k]) != bytes(theirs[k]) {
                Issue.record("\(itemCount) items, block \(k): \(ours[k]), C's \(theirs[k])")
                return
            }
        }
    }

    @Test func colorStagesAreBox3Ds() {
        var r = Random(seed: 47)
        let blocks = zeroed(Physics3D.b3SyncBlock.self, 64)
        defer { blocks.deallocate() }
        for _ in 0 ..< 200 {
            let activeColorCount = r.int(0 ... 23)
            let iterations = r.int(0 ... 3)
            var colorBlocks: [UnsafeMutablePointer<Physics3D.b3SyncBlock>?] = (0 ..< max(activeColorCount, 1)).map { _ in
                r.int(0 ... 4) == 0 ? nil : blocks + r.int(0 ... 63)
            }
            var colorBlockCounts: [Int32] = (0 ..< max(activeColorCount, 1)).map { _ in Int32(r.int(0 ... 9)) }
            var activeColorIndices: [Int32] = (0 ..< max(activeColorCount, 1)).map { _ in Int32(r.int(0 ... 22)) }
            let type = Physics3D.b3SolverStageType(rawValue: UInt32(r.int(0 ... 10)))
            let stageCount = max(iterations * activeColorCount, 1)
            let ours = zeroed(Physics3D.b3SolverStage.self, stageCount)
            let theirs = zeroed(Physics3D.b3SolverStage.self, stageCount)
            defer {
                ours.deallocate()
                theirs.deallocate()
            }
            for k in 0 ..< stageCount {
                ours[k].completionCount = Physics3D.b3AtomicInt(value: 3)
                theirs[k].completionCount = ours[k].completionCount
            }

            let end = colorBlocks.withUnsafeBufferPointer { cb in
                colorBlockCounts.withUnsafeBufferPointer { counts in
                    activeColorIndices.withUnsafeBufferPointer { indices in
                        Physics3D.b3InitColorStages(
                            ours, type, Int32(iterations), Int32(activeColorCount), cb.baseAddress!, counts.baseAddress!, indices.baseAddress!
                        )
                    }
                }
            }
            var rawBlocks = colorBlocks.map { UnsafeMutableRawPointer($0) }
            let theirCount = CBox3DInternal.b3x_InitColorStages(
                UnsafeMutableRawPointer(theirs), Int32(type.rawValue), Int32(iterations), Int32(activeColorCount), &rawBlocks,
                &colorBlockCounts, &activeColorIndices
            )
            #expect(end - ours == Int(theirCount))
            for k in 0 ..< Int(theirCount) {
                let (a, b) = (ours[k], theirs[k])
                #expect(
                    a.type.rawValue == b.type.rawValue && a.blocks == b.blocks && a.blockCount == b.blockCount && a.colorIndex == b.colorIndex
                        && a.completionCount.value == b.completionCount.value,
                    "stage \(k)"
                )
            }
        }
    }

    @Test func workerStartIndicesAreBox3Ds() {
        for workerCount in 1 ... 32 {
            for blockCount in 0 ... 200 {
                for workerIndex in 0 ..< workerCount {
                    let ours = Physics3D.GetWorkerStartIndex(Int32(workerIndex), Int32(blockCount), Int32(workerCount))
                    let theirs = CBox3DInternal.b3x_GetWorkerStartIndex(Int32(workerIndex), Int32(blockCount), Int32(workerCount))
                    if ours != theirs {
                        Issue.record("worker \(workerIndex) of \(workerCount), \(blockCount) blocks: \(ours), C's \(theirs)")
                        return
                    }
                }
            }
        }
    }

    @Test func localTypesHaveBox3DsLayouts() {
        typealias T = Physics3D.b3ContinuousContext
        #expect(MemoryLayout<T>.size <= Int(CBox3DInternal.b3x_SolverTypeSize(0)))
        #expect(MemoryLayout<T>.stride == Int(CBox3DInternal.b3x_SolverTypeSize(0)))
        #expect(MemoryLayout<T>.alignment == Int(CBox3DInternal.b3x_SolverTypeAlignment(0)))
        #expect(MemoryLayout<Physics3D.b3BlockDim>.stride == Int(CBox3DInternal.b3x_SolverTypeSize(1)))
        #expect(MemoryLayout<Physics3D.b3BlockDim>.alignment == Int(CBox3DInternal.b3x_SolverTypeAlignment(1)))

        let offsets: [(String, Int?)] = [
            ("world", MemoryLayout<T>.offset(of: \.world)),
            ("fastBodySim", MemoryLayout<T>.offset(of: \.fastBodySim)),
            ("fastShape", MemoryLayout<T>.offset(of: \.fastShape)),
            ("centroid1", MemoryLayout<T>.offset(of: \.centroid1)),
            ("centroid2", MemoryLayout<T>.offset(of: \.centroid2)),
            ("sweep", MemoryLayout<T>.offset(of: \.sweep)),
            ("base", MemoryLayout<T>.offset(of: \.base)),
            ("fraction", MemoryLayout<T>.offset(of: \.fraction)),
            ("sensorHits", MemoryLayout<T>.offset(of: \.sensorHits)),
            ("sensorFractions", MemoryLayout<T>.offset(of: \.sensorFractions)),
            ("sensorCount", MemoryLayout<T>.offset(of: \.sensorCount)),
            ("distanceIterations", MemoryLayout<T>.offset(of: \.distanceIterations)),
            ("pushBackIterations", MemoryLayout<T>.offset(of: \.pushBackIterations)),
            ("rootIterations", MemoryLayout<T>.offset(of: \.rootIterations)),
        ]
        for (i, (name, offset)) in offsets.enumerated() {
            let theirs = Int(CBox3DInternal.b3x_ContinuousContextFieldOffset(Int32(i)))
            #expect(offset == theirs, "b3ContinuousContext.\(name): \(String(describing: offset)), C's \(theirs)")
        }
        #expect(CBox3DInternal.b3x_ContinuousContextFieldOffset(Int32(offsets.count)) == -1)
    }
}

extension WorldSuites {

@Suite struct SolverWorldTests {

    init() {
        C.syncWorldGenerations()
    }

    /// Clones the task contexts' bit sets that b3BeginSolve resets, so that
    /// the copy's are its own.
    private static func cloneTaskContexts(_ s: P3World) {
        s.pointee.taskContexts = cloneArray(s.pointee.taskContexts)
        for i in 0 ..< Int(s.pointee.taskContexts.count) {
            let t = s.pointee.taskContexts.data! + i
            t.pointee.jointStateBitSet = cloneBitSet(t.pointee.jointStateBitSet)
            t.pointee.hitEventBitSet = cloneBitSet(t.pointee.hitEventBitSet)
        }
    }

    private static func destroyTaskContexts(_ s: P3World) {
        for i in 0 ..< Int(s.pointee.taskContexts.count) {
            let t = s.pointee.taskContexts.data! + i
            Physics3D.b3DestroyBitSet(&t.pointee.jointStateBitSet)
            Physics3D.b3DestroyBitSet(&t.pointee.hitEventBitSet)
        }
        Physics3D.b3Array_Destroy(&s.pointee.taskContexts)
    }

    /// b3BeginSolve's set-up of the solver, on a world Box3D stepped and a
    /// copy of it: the counts, spans, stages, blocks, mesh lane order and
    /// manifold starts, the colors' slices of the wide constraints, the
    /// overflow constraints, the staged tasks and the stack.
    @Test(arguments: 1 ... 24 as ClosedRange<UInt64>)
    func beginSolveIsBox3Ds(seed: UInt64) {
        var r = Random(seed: seed &* 31)
        let (worldId, mesh) = makeSolverScene(seed: seed, steps: r.int(2 ... 25))
        let twin = TwinWorld(worldId)
        Self.cloneTaskContexts(twin.s)
        defer {
            Self.destroyTaskContexts(twin.s)
            twin.destroy()
            if let mesh {
                CBox3D.b3DestroyMesh(mesh)
            }
        }

        let contexts = (s: zeroed(Physics3D.b3StepContext.self), c: zeroed(Physics3D.b3StepContext.self))
        defer {
            contexts.s.deallocate()
            contexts.c.deallocate()
        }
        Physics3D.b3ResetTaskBatch(contexts.s)
        Physics3D.b3ResetTaskBatch(contexts.c)

        let ours = Physics3D.b3BeginSolve(twin.s, contexts.s)
        let theirs = CBox3DInternal.b3x_BeginSolve(UnsafeMutableRawPointer(twin.c), UnsafeMutableRawPointer(contexts.c))
        #expect(ours == theirs)
        guard ours && theirs else {
            return
        }

        var d = WorldDiff()
        let (s, c) = (contexts.s.pointee, contexts.c.pointee)
        func at(_ p: UnsafeRawPointer?, _ world: P3World, _ context: UnsafeMutablePointer<Physics3D.b3StepContext>) -> String {
            locate(p, world, context)
        }
        func both(_ name: String, _ a: UnsafeRawPointer?, _ b: UnsafeRawPointer?) {
            d.check(name, at(a, twin.s, contexts.s), at(b, twin.c, contexts.c))
        }

        d.check("awakeBodyCount", s.awakeBodyCount, c.awakeBodyCount)
        d.check("bulletBodyCount", s.bulletBodyCount.value, c.bulletBodyCount.value)
        both("bulletBodies", s.bulletBodies, c.bulletBodies)
        d.check("sims is the awake set's", s.sims == Physics3D.b3GetSolverSet(twin.s, Physics3D.b3_awakeSet).pointee.bodySims.data, true)
        d.check("states is the awake set's", s.states == Physics3D.b3GetSolverSet(twin.s, Physics3D.b3_awakeSet).pointee.bodyStates.data, true)
        d.check("activeColorCount", s.activeColorCount, c.activeColorCount)
        d.check("workerCount", s.workerCount, c.workerCount)
        d.check("stageCount", s.stageCount, c.stageCount)
        d.check("wideContactCount", s.wideContactCount, c.wideContactCount)
        d.check("orchestratorIndex", s.orchestratorIndex, c.orchestratorIndex)
        d.check("atomicSyncBits", s.atomicSyncBits.value, c.atomicSyncBits.value)
        d.check("orchestratorClaimed", s.orchestratorClaimed.value, c.orchestratorClaimed.value)
        d.check("graph is the world's", s.graph == Physics3D.b3Address(of: &twin.s.pointee.constraintGraph), true)
        both("wideConstraints", s.wideConstraints, c.wideConstraints)
        both("wideMeshConstraints", s.wideMeshConstraints, c.wideMeshConstraints)
        both("wideMeshManifoldStarts", s.wideMeshManifoldStarts, c.wideMeshManifoldStarts)
        both("meshLaneOrder", s.meshLaneOrder, c.meshLaneOrder)
        both("stages", s.stages, c.stages)
        both("bodyBlocks", s.bodyBlocks, c.bodyBlocks)
        both("convexBlocks", s.convexBlocks, c.convexBlocks)
        both("meshBlocks", s.meshBlocks, c.meshBlocks)
        both("jointBlocks", s.jointBlocks, c.jointBlocks)
        both("graphBlocks", s.graphBlocks, c.graphBlocks)
        // Not maxAllocation: the copy's stack is new, the C world's has served its steps.
        d.check("stack.index", twin.s.pointee.stack.index, twin.c.pointee.stack.index)
        d.check("stack.allocation", twin.s.pointee.stack.allocation, twin.c.pointee.stack.allocation)
        d.check("stack.entryCount", twin.s.pointee.stack.entryCount, twin.c.pointee.stack.entryCount)
        d.check("stepIndex", twin.s.pointee.stepIndex, twin.c.pointee.stepIndex)
        d.array("bodyMoveEvents", twin.s.pointee.bodyMoveEvents, twin.c.pointee.bodyMoveEvents)
        for i in 0 ..< Int(twin.s.pointee.taskContexts.count) {
            let (x, y) = (twin.s.pointee.taskContexts.data![i], twin.c.pointee.taskContexts.data![i])
            d.bitSet("taskContexts[\(i)].jointStateBitSet", x.jointStateBitSet, y.jointStateBitSet)
            d.bitSet("taskContexts[\(i)].hitEventBitSet", x.hitEventBitSet, y.hitEventBitSet)
            d.check("taskContexts[\(i)].hasHitEvents", x.hasHitEvents, y.hasHitEvents)
        }

        // The spans, with their sentinels.
        guard d.lines.isEmpty else {
            Issue.record("seed \(seed): \(d.description)")
            return
        }
        let activeColorCount = Int(s.activeColorCount)
        for i in 0 ... activeColorCount {
            let (a, b) = (s.widePrepareSpans[i], c.widePrepareSpans[i])
            d.check("widePrepareSpans[\(i)]", [a.start, a.count], [b.start, b.count])
            both("widePrepareSpans[\(i)].contacts", a.contacts, b.contacts)
            let (m, n) = (s.meshPrepareSpans[i], c.meshPrepareSpans[i])
            d.check("meshPrepareSpans[\(i)]", [m.start, m.count], [n.start, n.count])
            both("meshPrepareSpans[\(i)].contacts", m.contacts, n.contacts)
            both("meshPrepareSpans[\(i)].order", m.order, n.order)
            let (j, k) = (s.jointPrepareSpans[i], c.jointPrepareSpans[i])
            d.check("jointPrepareSpans[\(i)]", [j.start, j.count], [k.start, k.count])
            both("jointPrepareSpans[\(i)].joints", j.joints, k.joints)
        }

        // The stages and their blocks.
        var graphBlockCount = 0
        for i in 0 ..< Int(s.stageCount) {
            let (a, b) = (s.stages![i], c.stages![i])
            d.check("stages[\(i)]", [Int(a.type.rawValue), Int(a.blockCount), Int(a.colorIndex), Int(a.completionCount.value)], [
                Int(b.type.rawValue), Int(b.blockCount), Int(b.colorIndex), Int(b.completionCount.value),
            ])
            both("stages[\(i)].blocks", a.blocks, b.blocks)
            if a.type.rawValue == Physics3D.b3_stageWarmStart.rawValue {
                graphBlockCount += Int(a.blockCount)
            }
            for k in 0 ..< Int(min(a.blockCount, b.blockCount)) where bytes(a.blocks![k]) != bytes(b.blocks![k]) {
                d.lines.append("stages[\(i)].blocks[\(k)]: \(a.blocks![k]), C's \(b.blocks![k])")
            }
        }
        for k in 0 ..< graphBlockCount where bytes(s.graphBlocks![k]) != bytes(c.graphBlocks![k]) {
            d.lines.append("graphBlocks[\(k)]: \(s.graphBlocks![k]), C's \(c.graphBlocks![k])")
        }

        // The mesh contacts' lane order and the groups' manifold starts.
        let meshContactCount = (0 ..< activeColorCount).reduce(0) { $0 + Int(s.meshPrepareSpans[$1].count) }
        let meshGroupCount = Int(s.meshPrepareSpans[activeColorCount].start)
        #expect(s.wideContactCount > 0, "seed \(seed): no convex contacts")
        #expect(mesh == nil || meshContactCount > 0, "seed \(seed): no mesh contacts")
        for k in 0 ..< meshContactCount where s.meshLaneOrder![k] != c.meshLaneOrder![k] {
            d.lines.append("meshLaneOrder[\(k)]: \(s.meshLaneOrder![k]), C's \(c.meshLaneOrder![k])")
        }
        for k in 0 ... meshGroupCount where s.wideMeshManifoldStarts![k] != c.wideMeshManifoldStarts![k] {
            d.lines.append("wideMeshManifoldStarts[\(k)]: \(s.wideMeshManifoldStarts![k]), C's \(c.wideMeshManifoldStarts![k])")
        }

        // The colors' slices and the overflow constraints.
        let (sc, cc) = (graphColors(twin.s), graphColors(twin.c))
        // The active colors: the others keep what the last step left.
        for i in 0 ..< Int(Physics3D.B3_OVERFLOW_INDEX) {
            let (a, b) = (sc[i], cc[i])
            if a.convexContacts.count + a.contacts.count + a.jointSims.count == 0 {
                continue
            }
            both("colors[\(i)].wideConstraints", a.wideConstraints, b.wideConstraints)
            d.check("colors[\(i)].wideConstraintCount", a.wideConstraintCount, b.wideConstraintCount)
            both("colors[\(i)].wideMeshConstraints", a.wideMeshConstraints, b.wideMeshConstraints)
            both("colors[\(i)].wideMeshManifoldStarts", a.wideMeshManifoldStarts, b.wideMeshManifoldStarts)
            d.check("colors[\(i)].wideMeshConstraintCount", a.wideMeshConstraintCount, b.wideMeshConstraintCount)
        }
        let overflow = Int(Physics3D.B3_OVERFLOW_INDEX)
        both("overflow contactConstraints", sc[overflow].contactConstraints, cc[overflow].contactConstraints)
        both("overflow manifoldConstraints", sc[overflow].manifoldConstraints, cc[overflow].manifoldConstraints)
        for k in 0 ..< Int(sc[overflow].contacts.count) {
            d.check("overflow contacts[\(k)].manifoldStart", sc[overflow].contacts.data![k].manifoldStart, cc[overflow].contacts.data![k].manifoldStart)
        }

        // The staged tasks: the island split, then one solver task per worker.
        d.check("batchTaskCount", s.batchTaskCount, c.batchTaskCount)
        d.check("taskCount", s.taskCount, c.taskCount)
        for k in Int(s.batchTaskBase) ..< Int(s.batchTaskBase + s.batchTaskCount) {
            let (a, b) = (s.tasks[k], c.tasks[k])
            d.check("tasks[\(k)].type", a.type.rawValue, b.type.rawValue)
            d.check("tasks[\(k)].deferred", a.deferred, b.deferred)
            both("stepTasks[\(k)].context", s.stepTasks[k].context, c.stepTasks[k].context)
        }
        for k in 0 ..< Int(s.workerCount) {
            d.check("workerContexts[\(k)]", s.workerContexts[k].workerIndex, c.workerContexts[k].workerIndex)
            d.check("workerContexts[\(k)].context", s.workerContexts[k].context == contexts.s, c.workerContexts[k].context == contexts.c)
        }

        if !d.lines.isEmpty {
            Issue.record("seed \(seed): \(d.description)")
        }

        // Free as b3BeginBullets does, without the rest of it (the copy shares the C world's trees).
        Self.freeSolve(twin.s, contexts.s, .swift)
        Self.freeSolve(twin.c, contexts.c, .c)
        #expect(twin.s.pointee.stack.index == 0 && twin.c.pointee.stack.index == 0)
    }

    private static func freeSolve(_ world: P3World, _ context: UnsafeMutablePointer<Physics3D.b3StepContext>, _ library: Library) {
        let overflow = graphColors(world) + Int(Physics3D.B3_OVERFLOW_INDEX)
        let pointers: [UnsafeMutableRawPointer?] = [
            UnsafeMutableRawPointer(context.pointee.graphBlocks), UnsafeMutableRawPointer(context.pointee.jointBlocks),
            UnsafeMutableRawPointer(context.pointee.meshBlocks), UnsafeMutableRawPointer(context.pointee.convexBlocks),
            UnsafeMutableRawPointer(context.pointee.bodyBlocks), UnsafeMutableRawPointer(context.pointee.stages),
            UnsafeMutableRawPointer(overflow.pointee.manifoldConstraints), UnsafeMutableRawPointer(overflow.pointee.contactConstraints),
            context.pointee.wideMeshConstraints, UnsafeMutableRawPointer(context.pointee.wideMeshManifoldStarts),
            UnsafeMutableRawPointer(context.pointee.meshLaneOrder), context.pointee.wideConstraints,
            UnsafeMutableRawPointer(context.pointee.bulletBodies),
        ]
        for p in pointers {
            switch library {
            case .c: CBox3DInternal.b3x_StackFree(UnsafeMutableRawPointer(world), p)
            case .swift: Physics3D.b3StackFree(&world.pointee.stack, p)
            }
        }
    }

    // MARK: Finalize, continuous, bullets

    /// A scene in both libraries for finalization: static walls and ground,
    /// static sensors in the way, small fast bodies shot at the walls, bullets
    /// shot at dynamic and kinematic boxes, resting bodies that fall asleep,
    /// and random others.
    final class FastScene {
        let world: Physics3D.b3WorldId
        let cWorld: CBox3D.b3WorldId
        var bullets: [Int32] = []

        init(seed: UInt64) {
            var r = Random(seed: seed)
            let settings = WorldSettings.defaults
            world = Physics3D.b3CreateWorld(settings.def)
            var cDef = settings.cDef
            cWorld = CBox3D.b3CreateWorld(&cDef)

            let origin = r.bool() ? Physics3D.b3Vec3(x: 0, y: 0, z: 0) : Physics3D.b3Vec3(x: 3000, y: -200, z: -5000)
            let identity = Physics3D.b3Quat_identity

            // Walls of each kind, along +x.
            for lane in 0 ..< 6 {
                let z = Float(lane) * 6
                let kind: Physics3D.b3BodyType = lane < 3 ? Physics3D.b3_staticBody : (lane == 3 ? Physics3D.b3_kinematicBody : Physics3D.b3_dynamicBody)
                var wallDef = Physics3D.b3DefaultBodyDef()
                wallDef.type = kind
                wallDef.position = b3Add(origin, Physics3D.b3Vec3(x: 20 + r.float(-1 ... 1), y: 0, z: z))
                wallDef.rotation = r.bool() ? identity : r.quat()
                wallDef.gravityScale = 0
                add(body: wallDef) { body, cBody, shapeDef, cShapeDef in
                    let (hx, hy, hz) = (Float(0.25), Float(3), Float(3))
                    self.box(body, cBody, shapeDef, cShapeDef, hx, hy, hz)
                }

                // A sensor between, in some lanes.
                if lane % 2 == 0 {
                    var sensorDef = Physics3D.b3DefaultBodyDef()
                    sensorDef.position = b3Add(origin, Physics3D.b3Vec3(x: 10, y: 0, z: z))
                    add(body: sensorDef) { body, cBody, shapeDef, cShapeDef in
                        var def = shapeDef
                        def.isSensor = true
                        def.enableSensorEvents = true
                        self.box(body, cBody, def, reinterpret(def), 0.5, 3, 3)
                    }
                }

                // Shooters: small, fast, some bullets.
                for k in 0 ..< r.int(1 ... 3) {
                    var def = Physics3D.b3DefaultBodyDef()
                    def.type = Physics3D.b3_dynamicBody
                    def.position = b3Add(origin, Physics3D.b3Vec3(x: r.float(-2 ... 4), y: Float(k) - 1, z: z + r.float(-1 ... 1)))
                    def.rotation = r.quat()
                    def.linearVelocity = Physics3D.b3Vec3(x: r.float(60 ... 400), y: r.float(-5 ... 5), z: r.float(-5 ... 5))
                    def.angularVelocity = r.vec3(-30 ... 30)
                    def.isBullet = lane >= 3 || r.int(0 ... 3) == 0
                    def.allowFastRotation = r.bool()
                    def.gravityScale = r.float(0 ... 1)
                    let bodyIndex = add(body: def) { body, cBody, shapeDef, cShapeDef in
                        var sd = shapeDef
                        sd.enableSensorEvents = r.int(0 ... 3) != 0
                        let cd: CBox3D.b3ShapeDef = reinterpret(sd)
                        switch r.int(0 ... 2) {
                        case 0:
                            self.sphere(body, cBody, sd, cd, Physics3D.b3Vec3(), r.float(0.05 ... 0.3))
                        case 1:
                            self.capsule(body, cBody, sd, cd, r.vec3(-0.3 ... 0.3), r.vec3(-0.3 ... 0.3), r.float(0.05 ... 0.2))
                        default:
                            self.box(body, cBody, sd, cd, r.float(0.05 ... 0.3), r.float(0.05 ... 0.3), r.float(0.05 ... 0.3))
                        }
                    }
                    if def.isBullet {
                        bullets.append(bodyIndex)
                    }
                }
            }

            // Resting bodies that fall asleep, and slow ones.
            for k in 0 ..< r.int(2 ... 8) {
                var def = Physics3D.b3DefaultBodyDef()
                def.type = Physics3D.b3_dynamicBody
                def.position = b3Add(origin, Physics3D.b3Vec3(x: -20 - Float(k) * 3, y: 0, z: r.float(-5 ... 5)))
                def.gravityScale = 0
                def.enableSleep = r.int(0 ... 4) != 0
                if r.bool() {
                    def.linearVelocity = r.vec3(-0.5 ... 0.5)
                    def.angularVelocity = r.vec3(-0.5 ... 0.5)
                    def.linearDamping = r.float(0 ... 3)
                    def.angularDamping = r.float(0 ... 3)
                }
                add(body: def) { body, cBody, shapeDef, cShapeDef in
                    self.capsule(body, cBody, shapeDef, cShapeDef, Physics3D.b3Vec3(x: -1, y: 0, z: 0), Physics3D.b3Vec3(x: 1, y: 0, z: 0), 0.3)
                    self.sphere(body, cBody, shapeDef, cShapeDef, Physics3D.b3Vec3(x: 0, y: 0.5, z: 0), 0.4)
                }
            }
        }

        @discardableResult
        private func add(
            body def: Physics3D.b3BodyDef,
            _ shapes: (Physics3D.b3BodyId, CBox3D.b3BodyId, Physics3D.b3ShapeDef, CBox3D.b3ShapeDef) -> Void
        ) -> Int32 {
            let body = Physics3D.b3CreateBody(world, def)
            var cBodyDef: CBox3D.b3BodyDef = reinterpret(def)
            let cBody = CBox3D.b3CreateBody(cWorld, &cBodyDef)
            let shapeDef = Physics3D.b3DefaultShapeDef()
            shapes(body, cBody, shapeDef, reinterpret(shapeDef))
            return body.index1 - 1
        }

        private func sphere(_ body: Physics3D.b3BodyId, _ cBody: CBox3D.b3BodyId, _ def: Physics3D.b3ShapeDef, _ cDef: CBox3D.b3ShapeDef, _ center: Physics3D.b3Vec3, _ radius: Float) {
            let sphere = Physics3D.b3Sphere(center: center, radius: radius)
            _ = Physics3D.b3CreateSphereShape(body, def, sphere)
            var cSphere: CBox3D.b3Sphere = reinterpret(sphere)
            var cDef = cDef
            _ = CBox3D.b3CreateSphereShape(cBody, &cDef, &cSphere)
        }

        private func capsule(
            _ body: Physics3D.b3BodyId, _ cBody: CBox3D.b3BodyId, _ def: Physics3D.b3ShapeDef, _ cDef: CBox3D.b3ShapeDef,
            _ c1: Physics3D.b3Vec3, _ c2: Physics3D.b3Vec3, _ radius: Float
        ) {
            let capsule = Physics3D.b3Capsule(center1: c1, center2: c2, radius: radius)
            _ = Physics3D.b3CreateCapsuleShape(body, def, capsule)
            var cCapsule: CBox3D.b3Capsule = reinterpret(capsule)
            var cDef = cDef
            _ = CBox3D.b3CreateCapsuleShape(cBody, &cDef, &cCapsule)
        }

        private func box(
            _ body: Physics3D.b3BodyId, _ cBody: CBox3D.b3BodyId, _ def: Physics3D.b3ShapeDef, _ cDef: CBox3D.b3ShapeDef,
            _ hx: Float, _ hy: Float, _ hz: Float
        ) {
            var box = Physics3D.b3MakeBoxHull(hx, hy, hz)
            var cBox = CBox3D.b3MakeBoxHull(hx, hy, hz)
            var cDef = cDef
            _ = withUnsafePointer(to: &box) {
                Physics3D.b3CreateHullShape(body, def, UnsafeRawPointer($0).assumingMemoryBound(to: Physics3D.b3HullData.self))
            }
            _ = withUnsafePointer(to: &cBox) {
                CBox3D.b3CreateHullShape(cBody, &cDef, UnsafeRawPointer($0).assumingMemoryBound(to: CBox3D.b3HullData.self))
            }
        }

        var s: P3World { Physics3D.b3GetWorldFromId(world) }
        var c: P3World { C.world(cWorld) }

        func destroy() {
            Physics3D.b3DestroyWorld(world)
            CBox3D.b3DestroyWorld(cWorld)
        }
    }

    /// The differences the solver's phases make: body sims and states of
    /// every set, bodies, shapes' bounds and fat bounds, the trees' proxy
    /// bounds, move events, sensor hits, islands, and the world's records.
    static func solveDifference(_ s: P3World, _ c: P3World) -> String? {
        var d = WorldDiff()
        d.world(s, c)
        var lines = d.lines

        func sets(_ w: P3World) -> [UnsafeMutablePointer<Physics3D.b3SolverSet>] {
            (0 ..< 3).map { Physics3D.b3GetFixedSolverSets(w) + $0 }
                + (0 ..< Int(w.pointee.sleepingSets.count)).map { w.pointee.sleepingSets.data! + $0 }
        }
        let (ss, cs) = (sets(s), sets(c))
        if ss.count == cs.count {
            for i in 0 ..< ss.count {
                for diff in [
                    diffArray("set \(i) bodySims", ss[i].pointee.bodySims, cs[i].pointee.bodySims),
                    diffArray("set \(i) bodyStates", ss[i].pointee.bodyStates, cs[i].pointee.bodyStates),
                    diffArray("set \(i) islandSims", ss[i].pointee.islandSims, cs[i].pointee.islandSims),
                ] {
                    if let diff {
                        lines.append(diff)
                    }
                }
            }
        }

        if let diff = diffArray("fatAABBs", s.pointee.fatAABBs, c.pointee.fatAABBs) {
            lines.append(diff)
        }
        // Up to the tail padding, which C's resize leaves as it was.
        let moveEventByteCount = MemoryLayout.offset(of: \Physics3D.b3BodyMoveEvent.fellAsleep)! + 1
        if let diff = diffArray("bodyMoveEvents", s.pointee.bodyMoveEvents, c.pointee.bodyMoveEvents, byteCount: moveEventByteCount) {
            lines.append(diff)
        }
        if s.pointee.bodies.count == c.pointee.bodies.count {
            for i in 0 ..< Int(s.pointee.bodies.count) {
                let (a, b) = (s.pointee.bodies.data![i], c.pointee.bodies.data![i])
                if bytes(a) != bytes(b) {
                    lines.append("bodies[\(i)]: \(a), C's \(b)")
                }
            }
        }
        if s.pointee.shapes.count == c.pointee.shapes.count {
            for i in 0 ..< Int(s.pointee.shapes.count) {
                let (a, b) = (s.pointee.shapes.data! + i, c.pointee.shapes.data! + i)
                if a.pointee.id == Physics3D.B3_NULL_INDEX {
                    continue
                }
                if bytes(a.pointee.aabb) != bytes(b.pointee.aabb) {
                    lines.append("shapes[\(i)].aabb: \(a.pointee.aabb), C's \(b.pointee.aabb)")
                }
                let key = a.pointee.proxyKey
                if key != Physics3D.B3_NULL_INDEX {
                    let tree = Int(Physics3D.B3_PROXY_TYPE(key).rawValue)
                    let x = Physics3D.b3DynamicTree_GetAABB(s.pointee.broadPhase.trees[tree], Physics3D.B3_PROXY_ID(key))
                    let y = Physics3D.b3DynamicTree_GetAABB(c.pointee.broadPhase.trees[tree], Physics3D.B3_PROXY_ID(key))
                    if bytes(x) != bytes(y) {
                        lines.append("shapes[\(i)] proxy aabb: \(x), C's \(y)")
                    }
                }
            }
        }
        if s.pointee.sensors.count == c.pointee.sensors.count {
            for i in 0 ..< Int(s.pointee.sensors.count) {
                // A b3Visitor is an int and a uint16_t: gcc leaves its last 2 bytes, padding, as they were.
                if let diff = diffArray("sensors[\(i)].hits", s.pointee.sensors.data![i].hits, c.pointee.sensors.data![i].hits, byteCount: 6) {
                    lines.append(diff)
                }
            }
        }
        for i in 0 ..< Int(min(s.pointee.taskContexts.count, c.pointee.taskContexts.count)) {
            let (a, b) = (s.pointee.taskContexts.data! + i, c.pointee.taskContexts.data! + i)
            if let diff = diffArray("taskContexts[\(i)].sensorHits", a.pointee.sensorHits, b.pointee.sensorHits) {
                lines.append(diff)
            }
            d = WorldDiff()
            d.check("taskContexts[\(i)] iterations", [a.pointee.distanceIterations, a.pointee.pushBackIterations, a.pointee.rootIterations], [
                b.pointee.distanceIterations, b.pointee.pushBackIterations, b.pointee.rootIterations,
            ])
            lines += d.lines
        }
        return lines.isEmpty ? nil : lines.prefix(12).joined(separator: "\n")
    }

    /// The solver's phases (with the integrators in place of the solver
    /// task) step by step on the same scene in both libraries: finalization,
    /// continuous collision of fast bodies and bullets, sensor hits, bullet
    /// proxies, island sleep. The world is compared after every step.
    @Test(arguments: 1 ... 16 as ClosedRange<UInt64>)
    func finalizeAndContinuousAreBox3Ds(seed: UInt64) {
        let scene = FastScene(seed: seed)
        defer { scene.destroy() }
        var r = Random(seed: seed &* 13)
        let (s, c) = (scene.s, scene.c)

        var impacts = 0
        var bulletImpacts = 0
        var sensorHits = 0
        var fellAsleep = false
        for step in 0 ..< 50 {
            let timeStep: Float = r.int(0 ... 4) == 0 ? r.float(0.005 ... 0.05) : 1.0 / 60.0
            let subStepCount = Int32(r.int(1 ... 8))
            let ours = solvePhases(s, .swift, timeStep: timeStep, subStepCount: subStepCount)
            let theirs = solvePhases(c, .c, timeStep: timeStep, subStepCount: subStepCount)
            // Box3D times the phases: Physics3D leaves the profile zero.
            c.pointee.profile = s.pointee.profile
            #expect(ours == theirs)
            if let d = Self.solveDifference(s, c) {
                Issue.record("seed \(seed), step \(step):\n\(d)")
                return
            }

            let awake = Physics3D.b3GetSolverSet(c, Physics3D.b3_awakeSet)
            for i in 0 ..< Int(awake.pointee.bodySims.count) {
                let flags = awake.pointee.bodySims.data![i].flags
                if flags & Physics3D.b3_hadTimeOfImpact != 0 {
                    impacts += 1
                    if flags & Physics3D.b3_isBullet != 0 {
                        bulletImpacts += 1
                    }
                }
            }
            for i in 0 ..< Int(c.pointee.sensors.count) {
                sensorHits += Int(c.pointee.sensors.data![i].hits.count)
                // The sensor step clears these: b3OverlapSensors isn't part of this.
                Physics3D.b3Array_Clear(&c.pointee.sensors.data![i].hits)
                Physics3D.b3Array_Clear(&s.pointee.sensors.data![i].hits)
            }
            fellAsleep = fellAsleep || c.pointee.sleepingSets.count > 0
        }

        #expect(impacts > 0, "seed \(seed): no time of impact")
        #expect(bulletImpacts > 0, "seed \(seed): no bullet time of impact")
        #expect(sensorHits > 0, "seed \(seed): no continuous sensor hit")
        #expect(fellAsleep, "seed \(seed): nothing slept")
    }
}

}

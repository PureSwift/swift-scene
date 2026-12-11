//
//  Oracle+ContactSolver.swift
//  Physics3DTests
//
//  The contact solver's oracle: a seeded scene stepped by Box3D's library,
//  then a step context set up on it as a step sets one up before the
//  contact solver runs (wrapper_a.c's `b3x_SetUpContactSolver`). The C world
//  and the context are read in place with Physics3D's layouts (the layout
//  tests check they are C's), so C's solver functions and Physics3D's run on
//  the same memory: each solver call is made from one snapshot of every
//  byte the solver reads or writes, once by C and once by Physics3D, and
//  the two results compared byte for byte.
//

import CBox3D
import CBox3DInternal
@testable import Physics3D

/// A seeded scene for the contact solver, in Box3D's library: a dynamic
/// plate on the ground carrying more bodies than there are graph colors, so
/// the plate's contacts overflow, and bodies dropped on the ground beside it.
/// Spheres, capsules, boxes and random hulls, with random friction,
/// restitution, rolling resistance, tangent velocity and hit events, on a box
/// or a height field (whose contacts have several manifolds), with a
/// kinematic body pushing through.
struct SolverScene {
    let worldId: CBox3D.b3WorldId
    private let heightField: UnsafeMutablePointer<CBox3D.b3HeightFieldData>?

    init(seed: UInt64, steps: Int) {
        var random = Random(seed: seed)
        var worldDef = CBox3D.b3DefaultWorldDef()
        worldDef.enableSleep = false
        worldDef.restitutionThreshold = random.float(0.1 ... 2)
        worldDef.hitEventThreshold = random.float(0.1 ... 2)
        worldDef.contactHertz = random.float(10 ... 60)
        worldDef.contactDampingRatio = random.float(1 ... 10)
        worldDef.contactSpeed = random.float(1 ... 5)
        worldId = CBox3D.b3CreateWorld(&worldDef)

        var groundDef = CBox3D.b3DefaultBodyDef()
        var top: Float = 0
        var center = CBox3D.b3Vec3(x: 0, y: 0, z: 0)
        if random.bool() {
            groundDef.position = CBox3D.b3Vec3(x: 0, y: -1, z: 0)
            let ground = CBox3D.b3CreateBody(worldId, &groundDef)
            var def = CBox3D.b3DefaultShapeDef()
            def.baseMaterial.friction = random.float(0.2 ... 1)
            var box = CBox3D.b3MakeBoxHull(30, 1, 30)
            _ = CBox3D.b3CreateHullShape(ground, &def, &box.base)
            heightField = nil
        } else {
            let scale = CBox3D.b3Vec3(x: 1, y: random.float(0.2 ... 1), z: 1)
            let field = CBox3D.b3CreateWave(40, 40, scale, random.float(0.05 ... 0.3), random.float(0.05 ... 0.3), false)!
            heightField = field
            let ground = CBox3D.b3CreateBody(worldId, &groundDef)
            var def = CBox3D.b3DefaultShapeDef()
            def.baseMaterial.friction = random.float(0.2 ... 1)
            def.baseMaterial.restitution = random.bool() ? 0 : random.float(0 ... 0.5)
            _ = CBox3D.b3CreateHeightFieldShape(ground, &def, field)
            let box = CBox3D.b3ComputeHeightFieldAABB(field, CBox3D.b3Transform(p: CBox3D.b3Vec3(x: 0, y: 0, z: 0), q: CBox3D.b3Quat(v: CBox3D.b3Vec3(x: 0, y: 0, z: 0), s: 1)))
            top = box.upperBound.y
            center = CBox3D.b3Vec3(x: 0.5 * (box.lowerBound.x + box.upperBound.x), y: 0, z: 0.5 * (box.lowerBound.z + box.upperBound.z))
        }

        // The plate.
        var plateDef = CBox3D.b3DefaultBodyDef()
        plateDef.type = CBox3D.b3_dynamicBody
        plateDef.position = CBox3D.b3Vec3(x: center.x, y: top + 0.3, z: center.z)
        let plate = CBox3D.b3CreateBody(worldId, &plateDef)
        var plateShape = CBox3D.b3DefaultShapeDef()
        plateShape.baseMaterial.friction = random.float(0.3 ... 1)
        plateShape.enableHitEvents = random.bool()
        var plateBox = CBox3D.b3MakeBoxHull(3, 0.25, 3)
        _ = CBox3D.b3CreateHullShape(plate, &plateShape, &plateBox.base)

        // Bodies on the plate, then beside it.
        let count = random.int(30 ... 48)
        for i in 0 ..< count {
            let onPlate = i < count - 8
            var bodyDef = CBox3D.b3DefaultBodyDef()
            bodyDef.type = CBox3D.b3_dynamicBody
            let gx = Float(i % 6) - 2.5, gz = Float((i / 6) % 6) - 2.5
            if onPlate {
                bodyDef.position = CBox3D.b3Vec3(x: center.x + gx * 0.95, y: top + 0.85 + Float(i / 36) * 0.8, z: center.z + gz * 0.95)
            } else {
                bodyDef.position = CBox3D.b3Vec3(x: center.x + 5 + gx, y: top + 0.6, z: center.z + gz)
            }
            bodyDef.rotation = random.int(0 ... 2) == 0 ? quat(&random) : CBox3D.b3Quat(v: CBox3D.b3Vec3(x: 0, y: 0, z: 0), s: 1)
            bodyDef.linearVelocity = vec3(&random, -1 ... 1)
            bodyDef.angularVelocity = vec3(&random, -2 ... 2)
            bodyDef.isBullet = random.int(0 ... 7) == 0
            let body = CBox3D.b3CreateBody(worldId, &bodyDef)

            var def = CBox3D.b3DefaultShapeDef()
            def.baseMaterial.friction = random.float(0 ... 1)
            def.baseMaterial.restitution = random.bool() ? 0 : random.float(0 ... 0.9)
            def.baseMaterial.rollingResistance = random.bool() ? 0 : random.float(0 ... 0.3)
            if random.int(0 ... 4) == 0 {
                def.baseMaterial.tangentVelocity = vec3(&random, -1 ... 1)
            }
            def.enableHitEvents = random.bool()

            switch random.int(0 ... 3) {
            case 0:
                var sphere = CBox3D.b3Sphere(center: CBox3D.b3Vec3(x: 0, y: 0, z: 0), radius: random.float(0.2 ... 0.4))
                _ = CBox3D.b3CreateSphereShape(body, &def, &sphere)
            case 1:
                let h = random.float(0.05 ... 0.25)
                var capsule = CBox3D.b3Capsule(center1: CBox3D.b3Vec3(x: -h, y: 0, z: 0), center2: CBox3D.b3Vec3(x: h, y: 0, z: 0), radius: random.float(0.1 ... 0.25))
                _ = CBox3D.b3CreateCapsuleShape(body, &def, &capsule)
            case 2:
                var box = CBox3D.b3MakeBoxHull(random.float(0.15 ... 0.4), random.float(0.15 ... 0.4), random.float(0.15 ... 0.4))
                _ = CBox3D.b3CreateHullShape(body, &def, &box.base)
            default:
                let points = (0 ..< random.int(8 ... 16)).map { _ in vec3(&random, -0.35 ... 0.35) }
                if let hull = CBox3D.b3CreateHull(points, Int32(points.count), 16) {
                    _ = CBox3D.b3CreateHullShape(body, &def, hull)
                    CBox3D.b3DestroyHull(hull)
                } else {
                    var box = CBox3D.b3MakeBoxHull(0.3, 0.3, 0.3)
                    _ = CBox3D.b3CreateHullShape(body, &def, &box.base)
                }
            }
        }

        // A kinematic body pushing through the bodies beside the plate.
        var kinematicDef = CBox3D.b3DefaultBodyDef()
        kinematicDef.type = CBox3D.b3_kinematicBody
        kinematicDef.position = CBox3D.b3Vec3(x: center.x + 2, y: top + 0.6, z: center.z + random.float(-1 ... 1))
        kinematicDef.linearVelocity = CBox3D.b3Vec3(x: 1, y: 0, z: 0)
        kinematicDef.angularVelocity = CBox3D.b3Vec3(x: 0, y: random.float(-1 ... 1), z: 0)
        let kinematic = CBox3D.b3CreateBody(worldId, &kinematicDef)
        var kinematicShape = CBox3D.b3DefaultShapeDef()
        var kinematicBox = CBox3D.b3MakeBoxHull(0.4, 0.4, 0.4)
        _ = CBox3D.b3CreateHullShape(kinematic, &kinematicShape, &kinematicBox.base)

        for _ in 0 ..< steps {
            CBox3D.b3World_Step(worldId, 1.0 / 60.0, 4)
        }
    }

    func destroy() {
        CBox3D.b3DestroyWorld(worldId)
        if let heightField {
            CBox3D.b3DestroyHeightField(heightField)
        }
    }

    private func vec3(_ random: inout Random, _ range: ClosedRange<Float>) -> CBox3D.b3Vec3 {
        let v = random.vec3(range)
        return CBox3D.b3Vec3(x: v.x, y: v.y, z: v.z)
    }

    private func quat(_ random: inout Random) -> CBox3D.b3Quat {
        let q = random.quat()
        return CBox3D.b3Quat(v: CBox3D.b3Vec3(x: q.v.x, y: q.v.y, z: q.v.z), s: q.s)
    }
}

/// A byte range the contact solver reads or writes.
private struct SolverRegion {
    let name: String
    let base: UnsafeMutableRawPointer
    let stride: Int
    let count: Int

    var byteCount: Int { stride * count }
}

/// A Box3D world with a step context set up to solve, and the memory the
/// contact solver touches.
final class SolverRig {
    let scene: SolverScene
    let world: P3World
    let context: UnsafeMutablePointer<Physics3D.b3StepContext>
    private var regions: [SolverRegion] = []
    private var savedOverflowContacts: Physics3D.b3Array<Physics3D.b3ContactSpec>?

    /// The scene, stepped, then set up to solve a step of `timeStep` in
    /// `subStepCount` sub-steps. With `allContactsOverflow`, the overflow
    /// color's contact list is replaced, for the rig's life, by one of every
    /// touching contact in the graph, so the overflow solver runs on all of
    /// them (mesh and height field contacts, of several manifolds, included).
    init(_ scene: SolverScene, timeStep: Float, subStepCount: Int32, allContactsOverflow: Bool) {
        self.scene = scene
        world = C.world(scene.worldId)
        context = .allocate(capacity: 1)
        context.initialize(to: Physics3D.b3StepContext())

        if allContactsOverflow {
            let overflow = graphColors(world) + Int(Physics3D.B3_OVERFLOW_INDEX)
            savedOverflowContacts = overflow.pointee.contacts
            var specs: [Physics3D.b3ContactSpec] = []
            for colorIndex in 0 ..< Int(Physics3D.B3_GRAPH_COLOR_COUNT) {
                let color = graphColors(world) + colorIndex
                for j in 0 ..< Int(color.pointee.convexContacts.count) {
                    specs.append(spec(color.pointee.convexContacts.data![j]))
                }
                for j in 0 ..< Int(color.pointee.contacts.count) {
                    specs.append(spec(color.pointee.contacts.data![j].contactId))
                }
            }
            let data = UnsafeMutablePointer<Physics3D.b3ContactSpec>.allocate(capacity: max(specs.count, 1))
            data.initialize(from: specs, count: specs.count)
            var array = Physics3D.b3Array<Physics3D.b3ContactSpec>()
            array.data = data
            array.count = Int32(specs.count)
            array.capacity = Int32(max(specs.count, 1))
            overflow.pointee.contacts = array
        }

        CBox3DInternal.b3x_SetUpContactSolver(UnsafeMutableRawPointer(world), UnsafeMutableRawPointer(context), timeStep, subStepCount)
        collectRegions()
    }

    private func spec(_ contactId: Int32) -> Physics3D.b3ContactSpec {
        let contact = world.pointee.contacts.data! + Int(contactId)
        var s = Physics3D.b3ContactSpec()
        s.contactId = contactId
        s.manifoldCount = UInt16(contact.pointee.manifoldCount)
        return s
    }

    func destroy() {
        CBox3DInternal.b3x_TearDownContactSolver(UnsafeMutableRawPointer(world), UnsafeMutableRawPointer(context))
        if let saved = savedOverflowContacts {
            let overflow = graphColors(world) + Int(Physics3D.B3_OVERFLOW_INDEX)
            overflow.pointee.contacts.data?.deallocate()
            overflow.pointee.contacts = saved
        }
        context.deallocate()
        scene.destroy()
    }

    var overflow: UnsafeMutablePointer<Physics3D.b3GraphColor> {
        graphColors(world) + Int(Physics3D.B3_OVERFLOW_INDEX)
    }

    /// The overflow color's contacts.
    var overflowContactCount: Int { Int(overflow.pointee.contacts.count) }

    /// The overflow color's manifolds.
    var overflowManifoldCount: Int {
        (0 ..< overflowContactCount).reduce(0) { $0 + Int(overflow.pointee.contacts.data![$1].manifoldCount) }
    }

    private func collectRegions() {
        let awakeSet = Physics3D.b3GetSolverSet(world, Physics3D.b3_awakeSet)
        let bodyCount = Int(awakeSet.pointee.bodySims.count)
        regions = []
        regions.append(SolverRegion(name: "step context", base: UnsafeMutableRawPointer(context), stride: MemoryLayout<Physics3D.b3StepContext>.stride, count: 1))
        regions.append(SolverRegion(name: "body states", base: UnsafeMutableRawPointer(awakeSet.pointee.bodyStates.data!), stride: MemoryLayout<Physics3D.b3BodyState>.stride, count: bodyCount))
        regions.append(SolverRegion(name: "body sims", base: UnsafeMutableRawPointer(awakeSet.pointee.bodySims.data!), stride: MemoryLayout<Physics3D.b3BodySim>.stride, count: bodyCount))
        let taskContext = world.pointee.taskContexts.data!
        regions.append(SolverRegion(name: "task context", base: UnsafeMutableRawPointer(taskContext), stride: MemoryLayout<Physics3D.b3TaskContext>.stride, count: 1))
        regions.append(SolverRegion(name: "hit event bits", base: UnsafeMutableRawPointer(taskContext.pointee.hitEventBitSet.bits!), stride: 8, count: Int(taskContext.pointee.hitEventBitSet.blockCount)))

        regions.append(SolverRegion(name: "overflow contact constraints", base: UnsafeMutableRawPointer(overflow.pointee.contactConstraints!), stride: MemoryLayout<Physics3D.b3ContactConstraint>.stride, count: overflowContactCount))
        regions.append(SolverRegion(name: "overflow manifold constraints", base: UnsafeMutableRawPointer(overflow.pointee.manifoldConstraints!), stride: MemoryLayout<Physics3D.b3ManifoldConstraint>.stride, count: overflowManifoldCount))

        let wideByteCount = Int(CBox3DInternal.b3GetWideContactConstraintByteCount(4))
        if context.pointee.wideContactCount > 0 {
            regions.append(SolverRegion(name: "wide contact constraints", base: context.pointee.wideConstraints!, stride: wideByteCount, count: Int(context.pointee.wideContactCount)))
        }
        let activeColorCount = Int(context.pointee.activeColorCount)
        let meshGroupCount = Int(context.pointee.meshPrepareSpans[activeColorCount].start)
        if meshGroupCount > 0 {
            let slotCount = Int(context.pointee.wideMeshManifoldStarts![meshGroupCount])
            let byteCount = meshGroupCount * Int(CBox3DInternal.b3GetWideMeshConstraintByteCount(4)) + slotCount * Int(CBox3DInternal.b3GetWideMeshManifoldByteCount(4))
            regions.append(SolverRegion(name: "wide mesh constraints", base: context.pointee.wideMeshConstraints!, stride: 1, count: byteCount))
        }

        for i in 0 ..< Int(world.pointee.contacts.count) {
            let contact = world.pointee.contacts.data! + i
            if contact.pointee.contactId == Int32(i), contact.pointee.manifoldCount > 0, let manifolds = contact.pointee.manifolds {
                regions.append(SolverRegion(name: "contact \(i) manifolds", base: UnsafeMutableRawPointer(manifolds), stride: MemoryLayout<Physics3D.b3Manifold>.stride, count: Int(contact.pointee.manifoldCount)))
            }
        }
    }

    func snapshot() -> [[UInt8]] {
        regions.map { Array(UnsafeRawBufferPointer(start: $0.base, count: $0.byteCount)) }
    }

    func restore(_ snapshot: [[UInt8]]) {
        for (region, bytes) in zip(regions, snapshot) {
            bytes.withUnsafeBytes { region.base.copyMemory(from: $0.baseAddress!, byteCount: region.byteCount) }
        }
    }

    /// The first difference of two snapshots: region, element and byte.
    func diff(_ a: [[UInt8]], _ b: [[UInt8]]) -> String? {
        for (k, region) in regions.enumerated() where a[k] != b[k] {
            let offset = a[k].indices.first { a[k][$0] != b[k][$0] }!
            var differing = 0
            for i in 0 ..< a[k].count where a[k][i] != b[k][i] {
                differing += 1
            }
            return "\(region.name): element \(offset / region.stride), byte \(offset % region.stride) (\(differing) bytes differ)"
        }
        return nil
    }

    /// Runs `theirs` and `ours` from the same state, compares what they
    /// leave, and keeps ours.
    func compare(_ theirs: () -> Void, _ ours: () -> Void) -> String? {
        let before = snapshot()
        theirs()
        let c = snapshot()
        restore(before)
        ours()
        return diff(c, snapshot())
    }

    /// Velocities nudged and the sub-step's delta positions and rotations
    /// moved, as integration would, for every awake body that moves.
    func perturbStates(_ random: inout Random, velocity: Float, delta: Float) {
        let awakeSet = Physics3D.b3GetSolverSet(world, Physics3D.b3_awakeSet)
        for i in 0 ..< Int(awakeSet.pointee.bodyStates.count) {
            let state = awakeSet.pointee.bodyStates.data! + i
            guard state.pointee.flags & Physics3D.b3_dynamicFlag != 0 else { continue }
            state.pointee.linearVelocity = b3Add(state.pointee.linearVelocity, random.vec3(-velocity ... velocity))
            state.pointee.angularVelocity = b3Add(state.pointee.angularVelocity, random.vec3(-velocity ... velocity))
            state.pointee.deltaPosition = b3Add(state.pointee.deltaPosition, random.vec3(-delta ... delta))
            let q = b3Quat(v: random.vec3(-delta ... delta), s: 1)
            state.pointee.deltaRotation = b3NormalizeQuat(b3MulQuat(q, state.pointee.deltaRotation))
        }
    }

    /// Some awake bodies marked as having had a time of impact this step,
    /// as continuous collision marks them, the rest cleared.
    func flagTimesOfImpact(_ random: inout Random) {
        let awakeSet = Physics3D.b3GetSolverSet(world, Physics3D.b3_awakeSet)
        for i in 0 ..< Int(awakeSet.pointee.bodySims.count) {
            let sim = awakeSet.pointee.bodySims.data! + i
            if random.int(0 ... 3) == 0 {
                sim.pointee.flags |= Physics3D.b3_hadTimeOfImpact
            } else {
                sim.pointee.flags &= ~Physics3D.b3_hadTimeOfImpact
            }
        }
    }
}

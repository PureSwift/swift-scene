//
//  Oracle+Solver.swift
//  Physics3DTests
//
//  Helpers for solver.c's tests: zeroed memory for step contexts and body
//  arrays, the step's task batches run by hand, the solver phases of a
//  step run on a C world and a Physics3D one alike, and a scene stepped by
//  Box3D's library with convex and mesh contacts and joints.
//

import CBox3D
import CBox3DInternal
@testable import Physics3D

/// `count` zeroed values of `T`, as C's `b3AllocZero` gives them. Free with
/// `deallocate()`.
func zeroed<T>(_: T.Type, _ count: Int = 1) -> UnsafeMutablePointer<T> {
    let byteCount = MemoryLayout<T>.stride * max(count, 1)
    let raw = UnsafeMutableRawPointer.allocate(byteCount: byteCount, alignment: MemoryLayout<T>.alignment)
    raw.initializeMemory(as: UInt8.self, repeating: 0, count: byteCount)
    return raw.bindMemory(to: T.self, capacity: max(count, 1))
}

/// Runs the tasks of the step context's current batch, as the step driver
/// does with no user task system: each inline, in order. The solver task is
/// left out when `solver` is false (it needs the contact solver, and the
/// joint solver of phase 5 when there are joints).
func runTaskBatch(_ stepContext: UnsafeMutablePointer<Physics3D.b3StepContext>, solver: Bool) {
    let base = Int(stepContext.pointee.batchTaskBase)
    for k in base ..< base + Int(stepContext.pointee.batchTaskCount) {
        let task = stepContext.pointee.tasks[k]
        if solver == false && task.type.rawValue == Physics3D.b3_taskSolver.rawValue {
            continue
        }
        task.fcn!(task.context)
    }
}

/// The library a world belongs to.
enum Library {
    case c, swift
}

/// The solver's phases of a step, on a world of either library: the step
/// context made as b3PrepareStepContext makes it, then b3BeginSolve and its
/// batch, the solver itself (the solver task when `solver` is true; else
/// b3IntegrateVelocitiesTask and b3IntegratePositionsTask over every awake
/// body, sub-step by sub-step, as the solver task runs them with no
/// constraints), b3BeginFinalize and its batch, b3BeginBullets and its batch,
/// and b3EndBullets. Returns whether b3BeginSolve solved.
@discardableResult
func solvePhases(_ world: P3World, _ library: Library, timeStep: Float, subStepCount: Int32, solver: Bool = false) -> Bool {
    let context = world.pointee.stepContext!
    context.pointee.world = world
    context.pointee.dt = timeStep
    context.pointee.subStepCount = max(1, subStepCount)
    context.pointee.inv_dt = 1.0 / timeStep
    context.pointee.h = timeStep / Float(context.pointee.subStepCount)
    context.pointee.inv_h = Float(context.pointee.subStepCount) * context.pointee.inv_dt
    world.pointee.inv_h = context.pointee.inv_h
    world.pointee.inv_dt = context.pointee.inv_dt
    context.pointee.maxLinearVelocity = world.pointee.maxLinearSpeed
    context.pointee.enableWarmStarting = world.pointee.enableWarmStarting

    Physics3D.b3ResetTaskBatch(context)
    let solving = switch library {
    case .c: CBox3DInternal.b3x_BeginSolve(UnsafeMutableRawPointer(world), UnsafeMutableRawPointer(context))
    case .swift: Physics3D.b3BeginSolve(world, context)
    }
    if solving == false {
        return false
    }
    runTaskBatch(context, solver: solver)

    if solver == false {
        var block = Physics3D.b3SolverBlock()
        block.startIndex = 0
        block.count = UInt16(context.pointee.awakeBodyCount)
        for _ in 0 ..< context.pointee.subStepCount {
            switch library {
            case .c:
                withUnsafePointer(to: block) {
                    CBox3DInternal.b3x_IntegrateVelocitiesTask(UnsafeRawPointer($0), UnsafeMutableRawPointer(context))
                    CBox3DInternal.b3x_IntegratePositionsTask(UnsafeRawPointer($0), UnsafeMutableRawPointer(context))
                }
            case .swift:
                Physics3D.b3IntegrateVelocitiesTask(block, context)
                Physics3D.b3IntegratePositionsTask(block, context)
            }
        }
    }

    Physics3D.b3ResetTaskBatch(context)
    switch library {
    case .c: CBox3DInternal.b3x_BeginFinalize(UnsafeMutableRawPointer(world), UnsafeMutableRawPointer(context))
    case .swift: Physics3D.b3BeginFinalize(world, context)
    }
    runTaskBatch(context, solver: false)

    Physics3D.b3ResetTaskBatch(context)
    switch library {
    case .c: CBox3DInternal.b3x_BeginBullets(UnsafeMutableRawPointer(world), UnsafeMutableRawPointer(context))
    case .swift: Physics3D.b3BeginBullets(world, context)
    }
    runTaskBatch(context, solver: false)

    switch library {
    case .c: CBox3DInternal.b3x_EndBullets(UnsafeMutableRawPointer(world), UnsafeMutableRawPointer(context))
    case .swift: Physics3D.b3EndBullets(world, context)
    }
    return true
}

/// A seeded scene built and stepped with Box3D's library: a static ground
/// (a box, or a grid mesh beside a box for mesh contacts), piles of spheres,
/// capsules and boxes on it, some chained by revolute joints, stepped
/// `steps` times. Returns the world and the mesh, to destroy after it.
func makeSolverScene(seed: UInt64, steps: Int) -> (CBox3D.b3WorldId, UnsafeMutablePointer<CBox3D.b3MeshData>?) {
    var random = Random(seed: seed)
    var worldDef = CBox3D.b3DefaultWorldDef()
    let worldId = CBox3D.b3CreateWorld(&worldDef)

    var groundDef = CBox3D.b3DefaultBodyDef()
    groundDef.position = CBox3D.b3Vec3(x: 0, y: -1, z: 0)
    let ground = CBox3D.b3CreateBody(worldId, &groundDef)
    var shapeDef = CBox3D.b3DefaultShapeDef()
    var groundBox = CBox3D.b3MakeBoxHull(10, 1, 20)
    _ = CBox3D.b3CreateHullShape(ground, &shapeDef, &groundBox.base)

    // A grid mesh to the right of the box, x 10 to 30.
    var mesh: UnsafeMutablePointer<CBox3D.b3MeshData>? = nil
    if seed % 3 != 0 {
        mesh = CBox3D.b3CreateGridMesh(20, 20, 1.0, 1, true)
        var meshBodyDef = CBox3D.b3DefaultBodyDef()
        meshBodyDef.position = CBox3D.b3Vec3(x: 20, y: 0, z: 0)
        let meshBody = CBox3D.b3CreateBody(worldId, &meshBodyDef)
        var meshShapeDef = CBox3D.b3DefaultShapeDef()
        _ = CBox3D.b3CreateMeshShape(meshBody, &meshShapeDef, mesh, CBox3D.b3Vec3(x: 1, y: 1, z: 1))
    }

    let pileCount = random.int(3 ... 12)
    for p in 0 ..< pileCount {
        let onMesh = mesh != nil && p % 3 != 0
        let x: Float = onMesh ? 11 + Float(p) * 1.5 : -8 + Float(p) * 1.4
        let z = random.float(-6 ... 6)
        let count = random.int(1 ... 6)
        let joined = random.int(0 ... 2) == 0
        var previous: CBox3D.b3BodyId? = nil
        for k in 0 ..< count {
            var bodyDef = CBox3D.b3DefaultBodyDef()
            bodyDef.type = CBox3D.b3_dynamicBody
            bodyDef.position = CBox3D.b3Vec3(x: x + random.float(-0.1 ... 0.1), y: 0.5 + Float(k) * 1.02, z: z + random.float(-0.1 ... 0.1))
            bodyDef.angularVelocity = CBox3D.b3Vec3(x: random.float(-1 ... 1), y: random.float(-1 ... 1), z: random.float(-1 ... 1))
            let body = CBox3D.b3CreateBody(worldId, &bodyDef)
            var def = CBox3D.b3DefaultShapeDef()
            def.baseMaterial.restitution = random.int(0 ... 3) == 0 ? 0.5 : 0
            switch random.int(0 ... 2) {
            case 0:
                var sphere = CBox3D.b3Sphere(center: CBox3D.b3Vec3(x: 0, y: 0, z: 0), radius: 0.5)
                _ = CBox3D.b3CreateSphereShape(body, &def, &sphere)
            case 1:
                var capsule = CBox3D.b3Capsule(
                    center1: CBox3D.b3Vec3(x: -0.3, y: 0, z: 0), center2: CBox3D.b3Vec3(x: 0.3, y: 0, z: 0), radius: 0.3
                )
                _ = CBox3D.b3CreateCapsuleShape(body, &def, &capsule)
            default:
                var box = CBox3D.b3MakeBoxHull(0.5, 0.5, 0.5)
                _ = CBox3D.b3CreateHullShape(body, &def, &box.base)
            }

            if joined, let previous {
                var jd = CBox3D.b3DefaultRevoluteJointDef()
                jd.base.bodyIdA = previous
                jd.base.bodyIdB = body
                jd.base.localFrameA = CBox3D.b3Transform(p: CBox3D.b3Vec3(x: 0, y: 0.5, z: 0), q: CBox3D.b3Quat(v: CBox3D.b3Vec3(x: 0, y: 0, z: 0), s: 1))
                jd.base.localFrameB = CBox3D.b3Transform(p: CBox3D.b3Vec3(x: 0, y: -0.5, z: 0), q: CBox3D.b3Quat(v: CBox3D.b3Vec3(x: 0, y: 0, z: 0), s: 1))
                _ = CBox3D.b3CreateRevoluteJoint(worldId, &jd)
            }
            previous = body
        }
    }

    for _ in 0 ..< steps {
        CBox3D.b3World_Step(worldId, 1.0 / 60.0, 4)
    }
    return (worldId, mesh)
}

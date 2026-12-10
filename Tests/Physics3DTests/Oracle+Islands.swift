//
//  Oracle+Islands.swift
//  Physics3DTests
//
//  Twin worlds for island.c, solver_set.c and constraint_graph.c: a world
//  Box3D's C library builds, and a deep copy of it in Physics3D's memory.
//  Physics3D's world types have C's layouts, so the C world is read through
//  them; the copy owns every array the islands, solver sets and constraint
//  graph use (the rest, such as the broad-phase and the shapes, it shares
//  read-only). A test applies a C function to one and Physics3D's port to
//  the other, then compares them: `diff` names the first difference.
//

import CBox3D
import CBox3DInternal
@testable import Physics3D

typealias P3World = UnsafeMutablePointer<Physics3D.b3World>

// MARK: Copies

/// An array with its own storage of the same capacity and contents.
func cloneArray<T>(_ a: Physics3D.b3Array<T>) -> Physics3D.b3Array<T> {
    var b = Physics3D.b3Array<T>()
    b.count = a.count
    b.capacity = a.capacity
    if a.capacity > 0, let data = a.data {
        let byteCount = Int(a.capacity) * MemoryLayout<T>.stride
        let raw = Physics3D.b3Alloc(byteCount)!
        raw.copyMemory(from: data, byteCount: byteCount)
        b.data = raw.bindMemory(to: T.self, capacity: Int(a.capacity))
    } else {
        b.data = nil
        b.capacity = 0
    }
    return b
}

func cloneBitSet(_ a: Physics3D.b3BitSet) -> Physics3D.b3BitSet {
    var b = a
    if a.blockCapacity > 0, let bits = a.bits {
        let byteCount = Int(a.blockCapacity) * 8
        let raw = Physics3D.b3Alloc(byteCount)!
        raw.copyMemory(from: bits, byteCount: byteCount)
        b.bits = raw.bindMemory(to: UInt64.self, capacity: Int(a.blockCapacity))
    }
    return b
}

private func cloneSet(_ set: UnsafeMutablePointer<Physics3D.b3SolverSet>) {
    set.pointee.bodySims = cloneArray(set.pointee.bodySims)
    set.pointee.bodyStates = cloneArray(set.pointee.bodyStates)
    set.pointee.jointSims = cloneArray(set.pointee.jointSims)
    set.pointee.contactIndices = cloneArray(set.pointee.contactIndices)
    set.pointee.islandSims = cloneArray(set.pointee.islandSims)
}

private func destroySet(_ set: UnsafeMutablePointer<Physics3D.b3SolverSet>) {
    Physics3D.b3Array_Destroy(&set.pointee.bodySims)
    Physics3D.b3Array_Destroy(&set.pointee.bodyStates)
    Physics3D.b3Array_Destroy(&set.pointee.jointSims)
    Physics3D.b3Array_Destroy(&set.pointee.contactIndices)
    Physics3D.b3Array_Destroy(&set.pointee.islandSims)
}

/// The world's colors, as C's `world->constraintGraph.colors`.
func graphColors(_ world: P3World) -> UnsafeMutablePointer<Physics3D.b3GraphColor> {
    Physics3D.b3ConstraintGraphColors(Physics3D.b3Address(of: &world.pointee.constraintGraph))
}

/// A copy of a C world (or any world) in Physics3D's memory: its own bodies,
/// contacts, joints, islands, solver sets, constraint graph, id pools, body
/// move events and stack. Free it with `destroyClone`.
func cloneWorld(_ c: P3World) -> P3World {
    let s = P3World.allocate(capacity: 1)
    UnsafeMutableRawPointer(s).copyMemory(from: c, byteCount: MemoryLayout<Physics3D.b3World>.stride)

    s.pointee.bodies = cloneArray(c.pointee.bodies)
    s.pointee.contacts = cloneArray(c.pointee.contacts)
    s.pointee.joints = cloneArray(c.pointee.joints)
    s.pointee.bodyMoveEvents = cloneArray(c.pointee.bodyMoveEvents)

    s.pointee.islands = cloneArray(c.pointee.islands)
    for i in 0 ..< Int(s.pointee.islands.count) {
        let island = s.pointee.islands.data! + i
        island.pointee.bodies = cloneArray(island.pointee.bodies)
        island.pointee.contacts = cloneArray(island.pointee.contacts)
        island.pointee.joints = cloneArray(island.pointee.joints)
    }

    s.pointee.bodyIdPool.freeArray = cloneArray(c.pointee.bodyIdPool.freeArray)
    s.pointee.solverSetIdPool.freeArray = cloneArray(c.pointee.solverSetIdPool.freeArray)
    s.pointee.jointIdPool.freeArray = cloneArray(c.pointee.jointIdPool.freeArray)
    s.pointee.contactIdPool.freeArray = cloneArray(c.pointee.contactIdPool.freeArray)
    s.pointee.islandIdPool.freeArray = cloneArray(c.pointee.islandIdPool.freeArray)

    for i in 0 ..< 3 {
        cloneSet(Physics3D.b3GetFixedSolverSets(s) + i)
    }
    s.pointee.sleepingSets = cloneArray(c.pointee.sleepingSets)
    for i in 0 ..< Int(s.pointee.sleepingSets.count) {
        cloneSet(s.pointee.sleepingSets.data! + i)
    }

    let colors = graphColors(s)
    for i in 0 ..< Int(Physics3D.B3_GRAPH_COLOR_COUNT) {
        let color = colors + i
        color.pointee.bodySet = cloneBitSet(color.pointee.bodySet)
        color.pointee.jointSims = cloneArray(color.pointee.jointSims)
        color.pointee.convexContacts = cloneArray(color.pointee.convexContacts)
        color.pointee.contacts = cloneArray(color.pointee.contacts)
    }

    s.pointee.stack = Physics3D.b3CreateStack(c.pointee.stack.capacity)
    return s
}

func destroyClone(_ s: P3World) {
    Physics3D.b3Array_Destroy(&s.pointee.bodies)
    Physics3D.b3Array_Destroy(&s.pointee.contacts)
    Physics3D.b3Array_Destroy(&s.pointee.joints)
    Physics3D.b3Array_Destroy(&s.pointee.bodyMoveEvents)

    for i in 0 ..< Int(s.pointee.islands.count) {
        let island = s.pointee.islands.data! + i
        Physics3D.b3Array_Destroy(&island.pointee.bodies)
        Physics3D.b3Array_Destroy(&island.pointee.contacts)
        Physics3D.b3Array_Destroy(&island.pointee.joints)
    }
    Physics3D.b3Array_Destroy(&s.pointee.islands)

    Physics3D.b3Array_Destroy(&s.pointee.bodyIdPool.freeArray)
    Physics3D.b3Array_Destroy(&s.pointee.solverSetIdPool.freeArray)
    Physics3D.b3Array_Destroy(&s.pointee.jointIdPool.freeArray)
    Physics3D.b3Array_Destroy(&s.pointee.contactIdPool.freeArray)
    Physics3D.b3Array_Destroy(&s.pointee.islandIdPool.freeArray)

    for i in 0 ..< 3 {
        destroySet(Physics3D.b3GetFixedSolverSets(s) + i)
    }
    for i in 0 ..< Int(s.pointee.sleepingSets.count) {
        destroySet(s.pointee.sleepingSets.data! + i)
    }
    Physics3D.b3Array_Destroy(&s.pointee.sleepingSets)

    Physics3D.b3DestroyGraph(&s.pointee.constraintGraph)
    Physics3D.b3DestroyStack(&s.pointee.stack)
    s.deallocate()
}

// MARK: Comparisons

/// The first difference of two arrays: count, capacity or an element's bytes.
/// The bytes of a `b3ContactSpec` before its tail padding, which gcc leaves
/// uninitialised where Box3D builds one with an initializer.
let contactSpecByteCount = MemoryLayout.offset(of: \Physics3D.b3ContactSpec.manifoldCount)! + MemoryLayout<UInt16>.size

/// Elements are compared byte by byte, the first `byteCount` bytes of each
/// (all of it by default): fewer leaves out tail padding that C's compiler
/// may leave uninitialised (gcc does, clang zeroes it).
func diffArray<T>(_ name: String, _ a: Physics3D.b3Array<T>, _ b: Physics3D.b3Array<T>, byteCount: Int = MemoryLayout<T>.stride) -> String? {
    if a.count != b.count || a.capacity != b.capacity {
        return "\(name): count \(a.count), capacity \(a.capacity) vs \(b.count), \(b.capacity)"
    }
    for i in 0 ..< Int(a.count) {
        let x = UnsafeRawBufferPointer(start: UnsafeRawPointer(a.data! + i), count: byteCount)
        let y = UnsafeRawBufferPointer(start: UnsafeRawPointer(b.data! + i), count: byteCount)
        if !x.elementsEqual(y) {
            let at = zip(x, y).enumerated().first { $0.element.0 != $0.element.1 }!.offset
            return "\(name)[\(i)]: byte \(at) of \(byteCount) is \(x[at]) vs \(y[at])"
        }
    }
    return nil
}

func diffBitSet(_ name: String, _ a: Physics3D.b3BitSet, _ b: Physics3D.b3BitSet) -> String? {
    if a.blockCount != b.blockCount || a.blockCapacity != b.blockCapacity {
        return "\(name): blocks \(a.blockCount)/\(a.blockCapacity) vs \(b.blockCount)/\(b.blockCapacity)"
    }
    if (a.bits == nil) != (b.bits == nil) {
        return "\(name): bits nil \(a.bits == nil) vs \(b.bits == nil)"
    }
    for i in 0 ..< Int(a.blockCount) where a.bits![i] != b.bits![i] {
        return "\(name): block \(i) is \(a.bits![i]) vs \(b.bits![i])"
    }
    return nil
}

func diffGraph(_ a: UnsafeMutablePointer<Physics3D.b3ConstraintGraph>, _ b: UnsafeMutablePointer<Physics3D.b3ConstraintGraph>) -> String? {
    let ca = Physics3D.b3ConstraintGraphColors(a)
    let cb = Physics3D.b3ConstraintGraphColors(b)
    for i in 0 ..< Int(Physics3D.B3_GRAPH_COLOR_COUNT) {
        let x = ca + i
        let y = cb + i
        if let d = diffBitSet("color \(i) bodySet", x.pointee.bodySet, y.pointee.bodySet) { return d }
        if let d = diffArray("color \(i) jointSims", x.pointee.jointSims, y.pointee.jointSims) { return d }
        if let d = diffArray("color \(i) convexContacts", x.pointee.convexContacts, y.pointee.convexContacts) { return d }
        if let d = diffArray("color \(i) contacts", x.pointee.contacts, y.pointee.contacts, byteCount: contactSpecByteCount) { return d }
        if x.pointee.wideConstraintCount != y.pointee.wideConstraintCount || x.pointee.wideMeshConstraintCount != y.pointee.wideMeshConstraintCount {
            return "color \(i): wide counts"
        }
    }
    return nil
}

private func diffPool(_ name: String, _ a: Physics3D.b3IdPool, _ b: Physics3D.b3IdPool) -> String? {
    if a.nextIndex != b.nextIndex {
        return "\(name): nextIndex \(a.nextIndex) vs \(b.nextIndex)"
    }
    return diffArray("\(name).freeArray", a.freeArray, b.freeArray)
}

private func diffSet(_ name: String, _ a: UnsafeMutablePointer<Physics3D.b3SolverSet>, _ b: UnsafeMutablePointer<Physics3D.b3SolverSet>) -> String? {
    if a.pointee.setIndex != b.pointee.setIndex {
        return "\(name): setIndex \(a.pointee.setIndex) vs \(b.pointee.setIndex)"
    }
    if let d = diffArray("\(name).bodySims", a.pointee.bodySims, b.pointee.bodySims) { return d }
    if let d = diffArray("\(name).bodyStates", a.pointee.bodyStates, b.pointee.bodyStates) { return d }
    if let d = diffArray("\(name).jointSims", a.pointee.jointSims, b.pointee.jointSims) { return d }
    if let d = diffArray("\(name).contactIndices", a.pointee.contactIndices, b.pointee.contactIndices) { return d }
    if let d = diffArray("\(name).islandSims", a.pointee.islandSims, b.pointee.islandSims) { return d }
    return nil
}

/// The first difference of two worlds' bodies, contacts, joints, islands,
/// solver sets, constraint graphs, id pools and island bookkeeping.
func diffWorlds(_ a: P3World, _ b: P3World) -> String? {
    if let d = diffArray("bodies", a.pointee.bodies, b.pointee.bodies) { return d }
    if let d = diffArray("contacts", a.pointee.contacts, b.pointee.contacts) { return d }
    if let d = diffArray("joints", a.pointee.joints, b.pointee.joints) { return d }
    if let d = diffArray("bodyMoveEvents", a.pointee.bodyMoveEvents, b.pointee.bodyMoveEvents) { return d }

    if a.pointee.islands.count != b.pointee.islands.count || a.pointee.islands.capacity != b.pointee.islands.capacity {
        return "islands: count \(a.pointee.islands.count) vs \(b.pointee.islands.count)"
    }
    for i in 0 ..< Int(a.pointee.islands.count) {
        let x = a.pointee.islands.data! + i
        let y = b.pointee.islands.data! + i
        if x.pointee.setIndex != y.pointee.setIndex || x.pointee.localIndex != y.pointee.localIndex || x.pointee.islandId != y.pointee.islandId
            || x.pointee.constraintRemoveCount != y.pointee.constraintRemoveCount
        {
            return "island \(i): (\(x.pointee.setIndex), \(x.pointee.localIndex), \(x.pointee.islandId), \(x.pointee.constraintRemoveCount)) vs "
                + "(\(y.pointee.setIndex), \(y.pointee.localIndex), \(y.pointee.islandId), \(y.pointee.constraintRemoveCount))"
        }
        if let d = diffArray("island \(i).bodies", x.pointee.bodies, y.pointee.bodies) { return d }
        if let d = diffArray("island \(i).contacts", x.pointee.contacts, y.pointee.contacts) { return d }
        if let d = diffArray("island \(i).joints", x.pointee.joints, y.pointee.joints) { return d }
    }

    if let d = diffPool("bodyIdPool", a.pointee.bodyIdPool, b.pointee.bodyIdPool) { return d }
    if let d = diffPool("solverSetIdPool", a.pointee.solverSetIdPool, b.pointee.solverSetIdPool) { return d }
    if let d = diffPool("jointIdPool", a.pointee.jointIdPool, b.pointee.jointIdPool) { return d }
    if let d = diffPool("contactIdPool", a.pointee.contactIdPool, b.pointee.contactIdPool) { return d }
    if let d = diffPool("islandIdPool", a.pointee.islandIdPool, b.pointee.islandIdPool) { return d }

    for i in 0 ..< 3 {
        if let d = diffSet("fixedSets[\(i)]", Physics3D.b3GetFixedSolverSets(a) + i, Physics3D.b3GetFixedSolverSets(b) + i) { return d }
    }
    if a.pointee.sleepingSets.count != b.pointee.sleepingSets.count || a.pointee.sleepingSets.capacity != b.pointee.sleepingSets.capacity {
        return "sleepingSets: count \(a.pointee.sleepingSets.count) vs \(b.pointee.sleepingSets.count)"
    }
    for i in 0 ..< Int(a.pointee.sleepingSets.count) {
        if let d = diffSet("sleepingSets[\(i)]", a.pointee.sleepingSets.data! + i, b.pointee.sleepingSets.data! + i) { return d }
    }

    if let d = diffGraph(Physics3D.b3Address(of: &a.pointee.constraintGraph), Physics3D.b3Address(of: &b.pointee.constraintGraph)) {
        return d
    }

    if a.pointee.splitIslandId != b.pointee.splitIslandId {
        return "splitIslandId \(a.pointee.splitIslandId) vs \(b.pointee.splitIslandId)"
    }
    if a.pointee.stack.allocation != b.pointee.stack.allocation || a.pointee.stack.entryCount != b.pointee.stack.entryCount {
        return "stack in use"
    }
    return nil
}

// MARK: Twin worlds

/// A C world and its copy in Physics3D's memory.
struct TwinWorld {
    let id: CBox3D.b3WorldId
    let c: P3World
    let s: P3World

    /// A copy of the C world `id`.
    init(_ id: CBox3D.b3WorldId) {
        self.id = id
        c = CBox3DInternal.b3x_WorldFromId(id)!.assumingMemoryBound(to: Physics3D.b3World.self)
        s = cloneWorld(c)
    }

    func destroy() {
        destroyClone(s)
        CBox3D.b3DestroyWorld(id)
    }

    func diff() -> String? {
        diffWorlds(c, s)
    }

    /// C's contact and Physics3D's of the same id.
    func contacts(_ id: Int32) -> (UnsafeMutablePointer<Physics3D.b3Contact>, UnsafeMutablePointer<Physics3D.b3Contact>) {
        (Physics3D.b3Array_Get(c.pointee.contacts, id), Physics3D.b3Array_Get(s.pointee.contacts, id))
    }

    func joints(_ id: Int32) -> (UnsafeMutablePointer<Physics3D.b3Joint>, UnsafeMutablePointer<Physics3D.b3Joint>) {
        (Physics3D.b3Array_Get(c.pointee.joints, id), Physics3D.b3Array_Get(s.pointee.joints, id))
    }

    func bodies(_ id: Int32) -> (UnsafeMutablePointer<Physics3D.b3Body>, UnsafeMutablePointer<Physics3D.b3Body>) {
        (Physics3D.b3Array_Get(c.pointee.bodies, id), Physics3D.b3Array_Get(s.pointee.bodies, id))
    }

    func sets(_ index: Int32) -> (UnsafeMutablePointer<Physics3D.b3SolverSet>, UnsafeMutablePointer<Physics3D.b3SolverSet>) {
        (Physics3D.b3GetSolverSet(c, index), Physics3D.b3GetSolverSet(s, index))
    }
}

// MARK: Scenes

/// A seeded scene built with Box3D's public API and stepped: piles of
/// spheres and boxes on a static ground, some joined by joints of several
/// types (some to the ground, some with collideConnected), a kinematic
/// body, bodies that never sleep, a disabled body and a dynamic body with
/// no shapes. After `steps` steps some islands sleep and some don't.
func makeIslandScene(seed: UInt64, steps: Int) -> CBox3D.b3WorldId {
    var random = Random(seed: seed)
    var worldDef = CBox3D.b3DefaultWorldDef()
    let worldId = CBox3D.b3CreateWorld(&worldDef)

    var groundDef = CBox3D.b3DefaultBodyDef()
    groundDef.position = CBox3D.b3Vec3(x: 0, y: -1, z: 0)
    let ground = CBox3D.b3CreateBody(worldId, &groundDef)
    var shapeDef = CBox3D.b3DefaultShapeDef()
    var groundBox = CBox3D.b3MakeBoxHull(60, 1, 60)
    _ = CBox3D.b3CreateHullShape(ground, &shapeDef, &groundBox.base)

    let groupCount = random.int(3 ... 9)
    for g in 0 ..< groupCount {
        let x = Float(g) * 4.0 - 16.0
        let z = random.float(-6 ... 6)
        let count = random.int(1 ... 5)
        var previous = ground
        let jointKind = random.int(0 ... 5)
        let neverSleep = random.int(0 ... 4) == 0
        for k in 0 ..< count {
            var bodyDef = CBox3D.b3DefaultBodyDef()
            bodyDef.type = CBox3D.b3_dynamicBody
            bodyDef.position = CBox3D.b3Vec3(x: x + random.float(-0.05 ... 0.05), y: 0.5 + Float(k) * 1.02, z: z + random.float(-0.05 ... 0.05))
            if neverSleep && k == count - 1 {
                bodyDef.enableSleep = false
            }
            let body = CBox3D.b3CreateBody(worldId, &bodyDef)
            var def = CBox3D.b3DefaultShapeDef()
            if random.bool() {
                var sphere = CBox3D.b3Sphere(center: CBox3D.b3Vec3(x: 0, y: 0, z: 0), radius: 0.5)
                _ = CBox3D.b3CreateSphereShape(body, &def, &sphere)
            } else {
                var box = CBox3D.b3MakeBoxHull(0.5, 0.5, 0.5)
                _ = CBox3D.b3CreateHullShape(body, &def, &box.base)
            }

            let anchor = CBox3D.b3Transform(p: CBox3D.b3Vec3(x: 0, y: -0.5, z: 0), q: CBox3D.b3Quat(v: CBox3D.b3Vec3(x: 0, y: 0, z: 0), s: 1))
            let frameA = CBox3D.b3Transform(p: CBox3D.b3Vec3(x: 0, y: 0.5, z: 0), q: CBox3D.b3Quat(v: CBox3D.b3Vec3(x: 0, y: 0, z: 0), s: 1))
            switch jointKind {
            case 1 where k > 0:
                var jd = CBox3D.b3DefaultRevoluteJointDef()
                jd.base.bodyIdA = previous
                jd.base.bodyIdB = body
                jd.base.localFrameA = frameA
                jd.base.localFrameB = anchor
                jd.base.collideConnected = random.bool()
                _ = CBox3D.b3CreateRevoluteJoint(worldId, &jd)
            case 2:
                var jd = CBox3D.b3DefaultSphericalJointDef()
                jd.base.bodyIdA = previous
                jd.base.bodyIdB = body
                jd.base.localFrameA = k == 0 ? CBox3D.b3Transform(p: CBox3D.b3Vec3(x: x, y: 1.0, z: z), q: frameA.q) : frameA
                jd.base.localFrameB = anchor
                _ = CBox3D.b3CreateSphericalJoint(worldId, &jd)
            case 3 where k > 0:
                var jd = CBox3D.b3DefaultWeldJointDef()
                jd.base.bodyIdA = previous
                jd.base.bodyIdB = body
                jd.base.localFrameA = frameA
                jd.base.localFrameB = anchor
                _ = CBox3D.b3CreateWeldJoint(worldId, &jd)
            case 4 where k > 0:
                var jd = CBox3D.b3DefaultDistanceJointDef()
                jd.base.bodyIdA = previous
                jd.base.bodyIdB = body
                jd.length = 1.0
                jd.base.collideConnected = true
                _ = CBox3D.b3CreateDistanceJoint(worldId, &jd)
            default:
                break
            }
            previous = body
        }
    }

    // A kinematic body sliding through a pile.
    var kinematicDef = CBox3D.b3DefaultBodyDef()
    kinematicDef.type = CBox3D.b3_kinematicBody
    kinematicDef.position = CBox3D.b3Vec3(x: -16, y: 0.5, z: random.float(-1 ... 1))
    kinematicDef.linearVelocity = CBox3D.b3Vec3(x: 0.5, y: 0, z: 0)
    let kinematic = CBox3D.b3CreateBody(worldId, &kinematicDef)
    var kinematicShape = CBox3D.b3DefaultShapeDef()
    var kinematicBox = CBox3D.b3MakeBoxHull(0.4, 0.4, 0.4)
    _ = CBox3D.b3CreateHullShape(kinematic, &kinematicShape, &kinematicBox.base)

    // A disabled body and a body without shapes.
    var loneDef = CBox3D.b3DefaultBodyDef()
    loneDef.type = CBox3D.b3_dynamicBody
    loneDef.position = CBox3D.b3Vec3(x: 40, y: 20, z: 40)
    loneDef.gravityScale = 0
    _ = CBox3D.b3CreateBody(worldId, &loneDef)
    loneDef.position = CBox3D.b3Vec3(x: 30, y: 0.5, z: 30)
    loneDef.gravityScale = 1
    let disabled = CBox3D.b3CreateBody(worldId, &loneDef)
    var disabledShape = CBox3D.b3DefaultShapeDef()
    var disabledSphere = CBox3D.b3Sphere(center: CBox3D.b3Vec3(x: 0, y: 0, z: 0), radius: 0.5)
    _ = CBox3D.b3CreateSphereShape(disabled, &disabledShape, &disabledSphere)
    CBox3D.b3Body_Disable(disabled)

    for _ in 0 ..< steps {
        CBox3D.b3World_Step(worldId, 1.0 / 60.0, 4)
    }
    return worldId
}

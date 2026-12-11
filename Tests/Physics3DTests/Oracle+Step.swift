//
//  Oracle+Step.swift
//  Physics3DTests
//
//  Twin worlds for the step tests: the same seeded scene built in Physics3D
//  and in Box3D (bodies of every type with every shape kind, sensors,
//  events on and off), changed the same way between steps, stepped in
//  both, and compared: every body's state, contact data and the step's
//  events through the API, the worlds' internal records with phase 3's
//  `WorldDiff`, and every live contact, body sim and body state read in
//  place.
//
//  Box3D times its step and counts the tasks it stages; Physics3D's
//  profile stays zero and its tasks run inline, uncounted. The comparison
//  leaves those out: it reads Box3D's world with Physics3D's profile, task
//  count and enqueue count in place, and puts Box3D's back after.
//

import CBox3D
import CBox3DInternal
@testable import Physics3D
import Testing

// MARK: Records

/// A world's observable state as tagged bytes, for finding the first
/// difference between two worlds.
struct StepRecord {
    var entries: [(tag: String, bytes: [UInt8])] = []

    /// A value's bytes. Not for arrays, whose bytes are their buffer's address.
    mutating func add<T>(_ tag: @autoclosure () -> String, _ value: T) {
        precondition(!(value is any Collection), "add a collection's elements")
        entries.append((tag(), bytes(value)))
    }

    /// The first entry that differs, as a description, or nil.
    func difference(_ other: StepRecord) -> String? {
        let n = min(entries.count, other.entries.count)
        for i in 0 ..< n where entries[i].tag != other.entries[i].tag || entries[i].bytes != other.entries[i].bytes {
            return "\(entries[i].tag): \(entries[i].bytes), C's (\(other.entries[i].tag)) \(other.entries[i].bytes)"
        }
        if entries.count != other.entries.count {
            let what = entries.count > n ? entries[n].tag : other.entries[n].tag
            return "record lengths \(entries.count), C's \(other.entries.count), at \(what)"
        }
        return nil
    }

    mutating func manifold(_ tag: String, _ m: Physics3D.b3Manifold) {
        add("\(tag).normal", m.normal)
        add("\(tag).twistImpulse", m.twistImpulse)
        add("\(tag).frictionImpulse", m.frictionImpulse)
        add("\(tag).rollingImpulse", m.rollingImpulse)
        add("\(tag).pointCount", m.pointCount)
        for i in 0 ..< Int(m.pointCount) {
            let p = m.points[i]
            add("\(tag).points[\(i)].anchorA", p.anchorA)
            add("\(tag).points[\(i)].anchorB", p.anchorB)
            add("\(tag).points[\(i)].separation", p.separation)
            add("\(tag).points[\(i)].normalImpulse", p.normalImpulse)
            add("\(tag).points[\(i)].totalNormalImpulse", p.totalNormalImpulse)
            add("\(tag).points[\(i)].normalVelocity", p.normalVelocity)
            add("\(tag).points[\(i)].baseSeparation", p.baseSeparation)
            add("\(tag).points[\(i)].featureId", p.featureId)
            add("\(tag).points[\(i)].triangleIndex", p.triangleIndex)
            add("\(tag).points[\(i)].persisted", p.persisted)
            add("\(tag).points[\(i)].triangleFeature", p.triangleFeature)
            add("\(tag).points[\(i)].meshFlags", p.meshFlags)
        }
    }

    mutating func contactData(_ tag: String, _ data: [Physics3D.b3ContactData]) {
        add("\(tag) contact count", data.count)
        for (i, d) in data.enumerated() {
            add("\(tag).contacts[\(i)].contactId", d.contactId)
            add("\(tag).contacts[\(i)].shapeIdA", d.shapeIdA)
            add("\(tag).contacts[\(i)].shapeIdB", d.shapeIdB)
            add("\(tag).contacts[\(i)].manifoldCount", d.manifoldCount)
            for j in 0 ..< Int(d.manifoldCount) {
                manifold("\(tag).contacts[\(i)].manifolds[\(j)]", d.manifolds![j])
            }
        }
    }

    mutating func events(
        body: Physics3D.b3BodyEvents, contact: Physics3D.b3ContactEvents, sensor: Physics3D.b3SensorEvents
    ) {
        add("moveCount", body.moveCount)
        for i in 0 ..< Int(body.moveCount) {
            let e = body.moveEvents![i]
            add("moveEvents[\(i)].bodyId", e.bodyId)
            add("moveEvents[\(i)].transform", e.transform)
            add("moveEvents[\(i)].fellAsleep", e.fellAsleep)
            add("moveEvents[\(i)].userData", e.userData)
        }
        add("contact beginCount", contact.beginCount)
        for i in 0 ..< Int(contact.beginCount) {
            add("contact beginEvents[\(i)]", contact.beginEvents![i])
        }
        add("contact endCount", contact.endCount)
        for i in 0 ..< Int(contact.endCount) {
            add("contact endEvents[\(i)]", contact.endEvents![i])
        }
        add("contact hitCount", contact.hitCount)
        for i in 0 ..< Int(contact.hitCount) {
            add("contact hitEvents[\(i)]", contact.hitEvents![i])
        }
        add("sensor beginCount", sensor.beginCount)
        for i in 0 ..< Int(sensor.beginCount) {
            add("sensor beginEvents[\(i)]", sensor.beginEvents![i])
        }
        add("sensor endCount", sensor.endCount)
        for i in 0 ..< Int(sensor.endCount) {
            add("sensor endEvents[\(i)]", sensor.endEvents![i])
        }
    }

    /// A world's live contacts, body sims and body states, read in place
    /// with Physics3D's layout.
    mutating func internals(_ w: UnsafeMutablePointer<Physics3D.b3World>) {
        let contacts = w.pointee.contacts
        for i in 0 ..< Int(contacts.count) {
            let c = contacts.data![i]
            add("contacts[\(i)].contactId", c.contactId)
            guard c.contactId != Physics3D.B3_NULL_INDEX else {
                continue
            }
            add("contacts[\(i)].setIndex", c.setIndex)
            add("contacts[\(i)].colorIndex", c.colorIndex)
            add("contacts[\(i)].localIndex", c.localIndex)
            add("contacts[\(i)].edges", c.edges)
            add("contacts[\(i)].shapeIdA", c.shapeIdA)
            add("contacts[\(i)].shapeIdB", c.shapeIdB)
            add("contacts[\(i)].childIndex", c.childIndex)
            add("contacts[\(i)].islandId", c.islandId)
            add("contacts[\(i)].islandIndex", c.islandIndex)
            add("contacts[\(i)].encodedBodySimA", c.encodedBodySimA)
            add("contacts[\(i)].encodedBodySimB", c.encodedBodySimB)
            add("contacts[\(i)].flags", c.flags)
            add("contacts[\(i)].manifoldCount", c.manifoldCount)
            for j in 0 ..< Int(c.manifoldCount) {
                manifold("contacts[\(i)].manifolds[\(j)]", c.manifolds![j])
            }
            add("contacts[\(i)].cachedRotationA", c.cachedRotationA)
            add("contacts[\(i)].cachedRotationB", c.cachedRotationB)
            add("contacts[\(i)].cachedRelativePose", c.cachedRelativePose)
            add("contacts[\(i)].friction", c.friction)
            add("contacts[\(i)].restitution", c.restitution)
            add("contacts[\(i)].rollingResistance", c.rollingResistance)
            add("contacts[\(i)].tangentVelocity", c.tangentVelocity)
            add("contacts[\(i)].generation", c.generation)
        }

        func set(_ tag: String, _ s: Physics3D.b3SolverSet) {
            for i in 0 ..< Int(s.bodySims.count) {
                add("\(tag).bodySims[\(i)]", s.bodySims.data![i])
            }
            for i in 0 ..< Int(s.bodyStates.count) {
                let state = s.bodyStates.data![i]
                add("\(tag).bodyStates[\(i)].linearVelocity", state.linearVelocity)
                add("\(tag).bodyStates[\(i)].angularVelocity", state.angularVelocity)
                add("\(tag).bodyStates[\(i)].deltaPosition", state.deltaPosition)
                add("\(tag).bodyStates[\(i)].flags", state.flags)
                add("\(tag).bodyStates[\(i)].deltaRotation", state.deltaRotation)
            }
        }
        for i in 0 ..< 3 {
            set("fixedSets[\(i)]", w.pointee.fixedSets[i])
        }
        for i in 0 ..< Int(w.pointee.sleepingSets.count) {
            set("sleepingSets[\(i)]", w.pointee.sleepingSets.data![i])
        }

        let islands = w.pointee.islands
        for i in 0 ..< Int(islands.count) {
            let island = islands.data![i]
            add("islands[\(i)].islandId", island.islandId)
            guard island.islandId != Physics3D.B3_NULL_INDEX else {
                continue
            }
            add("islands[\(i)].setIndex", island.setIndex)
            add("islands[\(i)].localIndex", island.localIndex)
            add("islands[\(i)].constraintRemoveCount", island.constraintRemoveCount)
            add("islands[\(i)].bodies.count", island.bodies.count)
            for j in 0 ..< Int(island.bodies.count) {
                add("islands[\(i)].bodies[\(j)]", island.bodies.data![j])
            }
            add("islands[\(i)].contacts.count", island.contacts.count)
            for j in 0 ..< Int(island.contacts.count) {
                add("islands[\(i)].contacts[\(j)]", island.contacts.data![j])
            }
        }

        let shapes = w.pointee.shapes
        for i in 0 ..< Int(shapes.count) {
            add("fatAABBs[\(i)]", w.pointee.fatAABBs.data![i])
        }
    }
}

// MARK: Twin worlds

/// How a twin steps each library's world.
enum StepMode: CaseIterable {
    /// `b3World_Step` in both.
    case step
    /// `b3World_BeginStep`, then `b3World_ContinueStep` until the batch is
    /// empty, in both, running each batch's tasks in order.
    case pull
    /// Physics3D pulls; Box3D steps.
    case pullAgainstStep
}

/// Which kinds of change `StepScene.perturb` may make between steps.
struct Perturbations: OptionSet {
    let rawValue: Int
    static let move = Perturbations(rawValue: 1 << 0)
    static let velocity = Perturbations(rawValue: 1 << 1)
    static let force = Perturbations(rawValue: 1 << 2)
    static let awake = Perturbations(rawValue: 1 << 3)
    static let create = Perturbations(rawValue: 1 << 4)
    static let destroy = Perturbations(rawValue: 1 << 5)
    static let explode = Perturbations(rawValue: 1 << 6)
    static let settings = Perturbations(rawValue: 1 << 7)
    static let enable = Perturbations(rawValue: 1 << 8)
    static let bullet = Perturbations(rawValue: 1 << 9)
    static let type = Perturbations(rawValue: 1 << 10)
    static let shapes = Perturbations(rawValue: 1 << 11)
    static let all = Perturbations(rawValue: (1 << 12) - 1)
}

/// The same scene in a Physics3D world and in a Box3D one.
final class StepScene {

    struct Body {
        var ids: (Physics3D.b3BodyId, CBox3D.b3BodyId)
        var shapes: [(Physics3D.b3ShapeId, CBox3D.b3ShapeId)] = []
        /// A mesh, height field or compound: the body stays static.
        var fixed = false
    }

    let world: Physics3D.b3WorldId
    let cWorld: CBox3D.b3WorldId
    var bodies: [Body] = []
    /// Half the width of the region bodies are made in.
    var extent: Float
    var stepIndex = 0

    private var hulls: [(UnsafeMutablePointer<Physics3D.b3HullData>, UnsafeMutablePointer<CBox3D.b3HullData>)] = []
    private var meshes: [(UnsafeMutablePointer<Physics3D.b3MeshData>, UnsafeMutablePointer<CBox3D.b3MeshData>)] = []
    private var heightFields: [(UnsafeMutablePointer<Physics3D.b3HeightFieldData>, UnsafeMutablePointer<CBox3D.b3HeightFieldData>)] = []
    private var compounds: [CompoundFixture] = []

    init(_ r: inout Random, settings: WorldSettings = .defaults, bodyCount: Int, extent: Float = 6, ground: Int? = nil) {
        self.extent = extent
        world = Physics3D.b3CreateWorld(settings.def)
        var cDef = settings.cDef
        cWorld = CBox3D.b3CreateWorld(&cDef)

        for _ in 0 ..< 3 {
            let points = (0 ..< r.int(6 ... 20)).map { _ in r.vec3(-0.8 ... 0.8) }
            let ours = points.withUnsafeBufferPointer { Physics3D.b3CreateHull($0.baseAddress!, Int32(points.count), 32)! }
            let theirs = C.b3CreateHull(points, 32)!
            hulls.append((ours, theirs))
        }

        makeGround(&r, kind: ground ?? r.int(0 ... 4))

        for _ in 0 ..< bodyCount {
            addBody(&r)
        }
    }

    func destroy() {
        Physics3D.b3DestroyWorld(world)
        CBox3D.b3DestroyWorld(cWorld)
        for (ours, theirs) in hulls {
            Physics3D.b3DestroyHull(ours)
            CBox3D.b3DestroyHull(theirs)
        }
        for (ours, theirs) in meshes {
            Physics3D.b3DestroyMesh(ours)
            CBox3D.b3DestroyMesh(theirs)
        }
        for (ours, theirs) in heightFields {
            Physics3D.b3DestroyHeightField(ours)
            CBox3D.b3DestroyHeightField(theirs)
        }
        compounds.removeAll()
    }

    // MARK: Building

    private func createBody(_ def: Physics3D.b3BodyDef) -> Int {
        let ours = Physics3D.b3CreateBody(world, def)
        var cDef: CBox3D.b3BodyDef = reinterpret(def)
        let theirs = CBox3D.b3CreateBody(cWorld, &cDef)
        #expect(bytes(ours) == bytes(theirs), "body ids")
        bodies.append(Body(ids: (ours, theirs)))
        return bodies.count - 1
    }

    private func appendShape(_ body: Int, _ ours: Physics3D.b3ShapeId, _ theirs: CBox3D.b3ShapeId) {
        #expect(bytes(ours) == bytes(theirs), "shape ids")
        bodies[body].shapes.append((ours, theirs))
    }

    /// A static ground: a box, a wave mesh, a height field, a baked compound,
    /// or all of them side by side.
    private func makeGround(_ r: inout Random, kind: Int) {
        var def = Physics3D.b3DefaultBodyDef()
        def.position = Physics3D.b3Vec3(x: 0, y: -1, z: 0)
        let body = createBody(def)
        bodies[body].fixed = true
        let shapeDef = randomShapeDef(&r, sensor: false)
        var cShapeDef: CBox3D.b3ShapeDef = reinterpret(shapeDef)
        let ids = bodies[body].ids

        if kind == 0 || kind == 4 {
            var box = Physics3D.b3MakeBoxHull(extent + 4, 1, extent + 4)
            var cBox = CBox3D.b3MakeBoxHull(extent + 4, 1, extent + 4)
            let ours = withUnsafePointer(to: &box) {
                Physics3D.b3CreateHullShape(ids.0, shapeDef, UnsafeRawPointer($0).assumingMemoryBound(to: Physics3D.b3HullData.self))
            }
            let theirs = withUnsafePointer(to: &cBox) {
                CBox3D.b3CreateHullShape(ids.1, &cShapeDef, UnsafeRawPointer($0).assumingMemoryBound(to: CBox3D.b3HullData.self))
            }
            appendShape(body, ours, theirs)
        }
        if kind == 1 || kind == 4 {
            let count = Int32(r.int(6 ... 14))
            let cell = 2 * (extent + 4) / Float(count)
            let amplitude = r.float(0.1 ... 0.8)
            let (rowF, colF) = (r.float(0.1 ... 1), r.float(0.1 ... 1))
            let ours = Physics3D.b3CreateWaveMesh(count, count, cell, amplitude, rowF, colF)!
            let theirs = CBox3D.b3CreateWaveMesh(count, count, cell, amplitude, rowF, colF)!
            meshes.append((ours, theirs))
            let scale = Physics3D.b3Vec3(x: 1, y: 1, z: 1)
            let s = Physics3D.b3CreateMeshShape(ids.0, shapeDef, ours, scale)
            let t = CBox3D.b3CreateMeshShape(ids.1, &cShapeDef, theirs, reinterpret(scale))
            appendShape(body, s, t)
        }
        if kind == 2 || kind == 4 {
            let count = Int32(r.int(8 ... 16))
            let scale = Physics3D.b3Vec3(x: 2 * (extent + 4) / Float(count), y: r.float(0.2 ... 1), z: 2 * (extent + 4) / Float(count))
            let holes = r.bool()
            let ours = Physics3D.b3CreateGrid(count, count, scale, holes)!
            let theirs = C.b3CreateGrid(count, count, scale, holes)!
            heightFields.append((ours, theirs))
            let s = Physics3D.b3CreateHeightFieldShape(ids.0, shapeDef, ours)
            let t = CBox3D.b3CreateHeightFieldShape(ids.1, &cShapeDef, theirs)
            appendShape(body, s, t)
        }
        if kind == 3 || kind == 4 {
            var tries = 0
            while tries < 8 {
                tries += 1
                let fixture = CompoundFixture(&r)
                guard fixture.poolsAgree, let ours = fixture.ours, let theirs = fixture.theirs else {
                    continue
                }
                compounds.append(fixture)
                let s = Physics3D.b3CreateBakedCompoundShape(ids.0, shapeDef, ours)
                let t = CBox3D.b3CreateBakedCompoundShape(ids.1, &cShapeDef, theirs)
                appendShape(body, s, t)
                break
            }
        }
    }

    private func randomShapeDef(_ r: inout Random, sensor: Bool) -> Physics3D.b3ShapeDef {
        var def = Physics3D.b3DefaultShapeDef()
        def.density = r.float(0.5 ... 3)
        def.baseMaterial.friction = r.float(0 ... 1)
        def.baseMaterial.restitution = r.int(0 ... 3) == 0 ? r.float(0 ... 1) : 0
        def.baseMaterial.rollingResistance = r.int(0 ... 4) == 0 ? r.float(0 ... 0.3) : 0
        def.baseMaterial.userMaterialId = r.next()
        def.explosionScale = r.float(0.2 ... 2)
        def.filter.categoryBits = 1 << UInt64(r.int(0 ... 3))
        def.enableContactEvents = r.int(0 ... 3) != 0
        def.enableHitEvents = r.bool()
        def.enableSensorEvents = r.int(0 ... 3) != 0
        def.isSensor = sensor
        return def
    }

    /// A body of a random type with one to three shapes.
    @discardableResult
    func addBody(_ r: inout Random) -> Int {
        var def = Physics3D.b3DefaultBodyDef()
        switch r.int(0 ... 7) {
        case 0: def.type = Physics3D.b3_staticBody
        case 1: def.type = Physics3D.b3_kinematicBody
        default: def.type = Physics3D.b3_dynamicBody
        }
        def.position = Physics3D.b3Vec3(x: r.float(-extent ... extent), y: r.float(0 ... 2 * extent), z: r.float(-extent ... extent))
        def.rotation = r.quat()
        if def.type != Physics3D.b3_staticBody {
            def.linearVelocity = r.vec3(-3 ... 3)
            def.angularVelocity = r.vec3(-2 ... 2)
        }
        def.linearDamping = r.int(0 ... 3) == 0 ? r.float(0 ... 1) : 0
        def.angularDamping = r.int(0 ... 3) == 0 ? r.float(0 ... 1) : 0
        def.gravityScale = r.int(0 ... 5) == 0 ? r.float(-1 ... 2) : 1
        def.fixedRotation = r.int(0 ... 9) == 0
        def.enableSleep = r.int(0 ... 4) != 0
        def.isAwake = r.int(0 ... 7) != 0
        def.isBullet = r.int(0 ... 5) == 0
        def.allowFastRotation = r.int(0 ... 5) == 0
        def.enableContactRecycling = r.int(0 ... 4) != 0
        if r.int(0 ... 5) == 0 {
            def.sleepThreshold = r.float(0 ... 0.5)
        }
        let body = createBody(def)

        for _ in 0 ..< r.int(1 ... 3) {
            addShape(&r, body)
        }
        return body
    }

    /// A sphere, capsule, box or hull, sometimes a sensor.
    func addShape(_ r: inout Random, _ body: Int) {
        let ids = bodies[body].ids
        let def = randomShapeDef(&r, sensor: r.int(0 ... 7) == 0)
        var cDef: CBox3D.b3ShapeDef = reinterpret(def)
        let ours: Physics3D.b3ShapeId
        let theirs: CBox3D.b3ShapeId
        switch r.int(0 ... 4) {
        case 0:
            let sphere = Physics3D.b3Sphere(center: r.vec3(-0.5 ... 0.5), radius: r.float(0.1 ... 1))
            ours = Physics3D.b3CreateSphereShape(ids.0, def, sphere)
            var cSphere: CBox3D.b3Sphere = reinterpret(sphere)
            theirs = CBox3D.b3CreateSphereShape(ids.1, &cDef, &cSphere)
        case 1:
            let capsule = Physics3D.b3Capsule(center1: r.vec3(-0.8 ... 0.8), center2: r.vec3(-0.8 ... 0.8), radius: r.float(0.1 ... 0.6))
            ours = Physics3D.b3CreateCapsuleShape(ids.0, def, capsule)
            var cCapsule: CBox3D.b3Capsule = reinterpret(capsule)
            theirs = CBox3D.b3CreateCapsuleShape(ids.1, &cDef, &cCapsule)
        case 2:
            let (hx, hy, hz) = (r.float(0.1 ... 1), r.float(0.1 ... 1), r.float(0.1 ... 1))
            var box = Physics3D.b3MakeBoxHull(hx, hy, hz)
            var cBox = CBox3D.b3MakeBoxHull(hx, hy, hz)
            ours = withUnsafePointer(to: &box) {
                Physics3D.b3CreateHullShape(ids.0, def, UnsafeRawPointer($0).assumingMemoryBound(to: Physics3D.b3HullData.self))
            }
            theirs = withUnsafePointer(to: &cBox) {
                CBox3D.b3CreateHullShape(ids.1, &cDef, UnsafeRawPointer($0).assumingMemoryBound(to: CBox3D.b3HullData.self))
            }
        case 3:
            let (hull, cHull) = hulls[r.int(0 ... hulls.count - 1)]
            ours = Physics3D.b3CreateHullShape(ids.0, def, hull)
            theirs = CBox3D.b3CreateHullShape(ids.1, &cDef, cHull)
        default:
            let (hull, cHull) = hulls[r.int(0 ... hulls.count - 1)]
            let transform = r.transform(-0.5 ... 0.5)
            let scale = Physics3D.b3Vec3(x: r.float(0.5 ... 1.5), y: r.float(0.5 ... 1.5), z: r.float(0.5 ... 1.5))
            ours = Physics3D.b3CreateTransformedHullShape(ids.0, def, hull, transform, scale)
            theirs = CBox3D.b3CreateTransformedHullShape(ids.1, &cDef, cHull, reinterpret(transform), reinterpret(scale))
        }
        appendShape(body, ours, theirs)
    }

    // MARK: Changes

    /// A random body index, the ground's too if `ground`.
    private func pick(_ r: inout Random, ground: Bool = false) -> Int? {
        let candidates = bodies.indices.filter { ground || bodies[$0].fixed == false }
        return candidates.isEmpty ? nil : candidates[r.int(0 ... candidates.count - 1)]
    }

    /// Changes both worlds the same way, at random, among `allowed`.
    func perturb(_ r: inout Random, _ allowed: Perturbations) {
        let kinds = (0 ..< 12).filter { allowed.contains(Perturbations(rawValue: 1 << $0)) }
        guard kinds.isEmpty == false else {
            return
        }
        switch kinds[r.int(0 ... kinds.count - 1)] {
        case 0:
            guard let i = pick(&r) else { return }
            let p = Physics3D.b3Vec3(x: r.float(-extent ... extent), y: r.float(0 ... 2 * extent), z: r.float(-extent ... extent))
            let q = r.int(0 ... 1) == 0 ? Physics3D.b3Body_GetRotation(bodies[i].ids.0) : r.quat()
            Physics3D.b3Body_SetTransform(bodies[i].ids.0, p, q)
            CBox3D.b3Body_SetTransform(bodies[i].ids.1, reinterpret(p), reinterpret(q))
        case 1:
            guard let i = pick(&r) else { return }
            let v = r.vec3(-5 ... 5)
            let w = r.vec3(-3 ... 3)
            Physics3D.b3Body_SetLinearVelocity(bodies[i].ids.0, v)
            CBox3D.b3Body_SetLinearVelocity(bodies[i].ids.1, reinterpret(v))
            Physics3D.b3Body_SetAngularVelocity(bodies[i].ids.0, w)
            CBox3D.b3Body_SetAngularVelocity(bodies[i].ids.1, reinterpret(w))
        case 2:
            guard let i = pick(&r) else { return }
            let wake = r.bool()
            let point = Physics3D.b3Add(Physics3D.b3Body_GetWorldCenter(bodies[i].ids.0), r.vec3(-0.5 ... 0.5))
            switch r.int(0 ... 3) {
            case 0:
                let f = r.vec3(-50 ... 50)
                Physics3D.b3Body_ApplyForce(bodies[i].ids.0, f, point, wake)
                CBox3D.b3Body_ApplyForce(bodies[i].ids.1, reinterpret(f), reinterpret(point), wake)
            case 1:
                let t = r.vec3(-20 ... 20)
                Physics3D.b3Body_ApplyTorque(bodies[i].ids.0, t, wake)
                CBox3D.b3Body_ApplyTorque(bodies[i].ids.1, reinterpret(t), wake)
            case 2:
                let j = r.vec3(-5 ... 5)
                Physics3D.b3Body_ApplyLinearImpulse(bodies[i].ids.0, j, point, wake)
                CBox3D.b3Body_ApplyLinearImpulse(bodies[i].ids.1, reinterpret(j), reinterpret(point), wake)
            default:
                let j = r.vec3(-2 ... 2)
                Physics3D.b3Body_ApplyAngularImpulse(bodies[i].ids.0, j, wake)
                CBox3D.b3Body_ApplyAngularImpulse(bodies[i].ids.1, reinterpret(j), wake)
            }
        case 3:
            guard let i = pick(&r) else { return }
            let awake = r.bool()
            Physics3D.b3Body_SetAwake(bodies[i].ids.0, awake)
            CBox3D.b3Body_SetAwake(bodies[i].ids.1, awake)
        case 4:
            addBody(&r)
        case 5:
            guard bodies.count > 2, let i = pick(&r) else { return }
            Physics3D.b3DestroyBody(bodies[i].ids.0)
            CBox3D.b3DestroyBody(bodies[i].ids.1)
            bodies.remove(at: i)
        case 6:
            var def = Physics3D.b3DefaultExplosionDef()
            def.position = Physics3D.b3Vec3(x: r.float(-extent ... extent), y: r.float(0 ... extent), z: r.float(-extent ... extent))
            def.radius = r.float(0.5 ... 6)
            def.falloff = r.float(0 ... 3)
            def.impulsePerArea = r.float(-5 ... 20)
            def.maskBits = r.bool() ? UInt64.max : UInt64(r.int(1 ... 15))
            Physics3D.b3World_Explode(world, def)
            var cDef: CBox3D.b3ExplosionDef = reinterpret(def)
            CBox3D.b3World_Explode(cWorld, &cDef)
        case 7:
            changeSettings(&r)
        case 8:
            guard let i = pick(&r) else { return }
            if Physics3D.b3Body_IsEnabled(bodies[i].ids.0) && r.bool() {
                Physics3D.b3Body_Disable(bodies[i].ids.0)
                CBox3D.b3Body_Disable(bodies[i].ids.1)
            } else {
                Physics3D.b3Body_Enable(bodies[i].ids.0)
                CBox3D.b3Body_Enable(bodies[i].ids.1)
            }
        case 9:
            guard let i = pick(&r) else { return }
            let flag = r.bool()
            Physics3D.b3Body_SetBullet(bodies[i].ids.0, flag)
            CBox3D.b3Body_SetBullet(bodies[i].ids.1, flag)
        case 10:
            guard let i = pick(&r) else { return }
            let type: Physics3D.b3BodyType
            switch r.int(0 ... 3) {
            case 0: type = Physics3D.b3_staticBody
            case 1: type = Physics3D.b3_kinematicBody
            default: type = Physics3D.b3_dynamicBody
            }
            Physics3D.b3Body_SetType(bodies[i].ids.0, type)
            CBox3D.b3Body_SetType(bodies[i].ids.1, CBox3D.b3BodyType(rawValue: type.rawValue))
        default:
            guard let i = pick(&r) else { return }
            if bodies[i].shapes.count > 1 && r.bool() {
                let k = r.int(0 ... bodies[i].shapes.count - 1)
                let update = r.bool()
                Physics3D.b3DestroyShape(bodies[i].shapes[k].0, update)
                CBox3D.b3DestroyShape(bodies[i].shapes[k].1, update)
                bodies[i].shapes.remove(at: k)
            } else {
                addShape(&r, i)
            }
        }
    }

    private func changeSettings(_ r: inout Random) {
        switch r.int(0 ... 9) {
        case 0:
            let g = r.vec3(-15 ... 15)
            Physics3D.b3World_SetGravity(world, g)
            CBox3D.b3World_SetGravity(cWorld, reinterpret(g))
        case 1:
            let flag = r.bool()
            Physics3D.b3World_EnableSleeping(world, flag)
            CBox3D.b3World_EnableSleeping(cWorld, flag)
        case 2:
            let flag = r.bool()
            Physics3D.b3World_EnableContinuous(world, flag)
            CBox3D.b3World_EnableContinuous(cWorld, flag)
        case 3:
            let flag = r.bool()
            Physics3D.b3World_EnableWarmStarting(world, flag)
            CBox3D.b3World_EnableWarmStarting(cWorld, flag)
        case 4:
            let (hertz, damping, speed) = (r.float(0 ... 120), r.float(0 ... 20), r.float(0 ... 10))
            Physics3D.b3World_SetContactTuning(world, hertz, damping, speed)
            CBox3D.b3World_SetContactTuning(cWorld, hertz, damping, speed)
        case 5:
            let d = r.int(0 ... 3) == 0 ? 0 : r.float(0 ... 0.2)
            Physics3D.b3World_SetContactRecycleDistance(world, d)
            CBox3D.b3World_SetContactRecycleDistance(cWorld, d)
        case 6:
            let flag = r.bool()
            Physics3D.b3World_EnableSpeculative(world, flag)
            CBox3D.b3World_EnableSpeculative(cWorld, flag)
        case 7:
            let v = r.float(0 ... 5)
            Physics3D.b3World_SetRestitutionThreshold(world, v)
            CBox3D.b3World_SetRestitutionThreshold(cWorld, v)
        case 8:
            let v = r.float(0 ... 5)
            Physics3D.b3World_SetHitEventThreshold(world, v)
            CBox3D.b3World_SetHitEventThreshold(cWorld, v)
        default:
            let v = r.float(1 ... 100)
            Physics3D.b3World_SetMaximumLinearSpeed(world, v)
            CBox3D.b3World_SetMaximumLinearSpeed(cWorld, v)
        }
    }

    // MARK: Stepping

    func step(_ timeStep: Float, _ subStepCount: Int32, mode: StepMode = .step) {
        switch mode {
        case .step:
            Physics3D.b3World_Step(world, timeStep, subStepCount)
            CBox3D.b3World_Step(cWorld, timeStep, subStepCount)
        case .pull:
            pullOurs(timeStep, subStepCount)
            pullTheirs(timeStep, subStepCount)
        case .pullAgainstStep:
            pullOurs(timeStep, subStepCount)
            CBox3D.b3World_Step(cWorld, timeStep, subStepCount)
        }
        stepIndex += 1
    }

    private func pullOurs(_ timeStep: Float, _ subStepCount: Int32) {
        var batch = Physics3D.b3World_BeginStep(world, timeStep, subStepCount)
        while batch.count > 0 {
            for i in 0 ..< Int(batch.count) {
                batch.tasks![i].fcn!(batch.tasks![i].context)
            }
            batch = Physics3D.b3World_ContinueStep(world)
        }
    }

    private func pullTheirs(_ timeStep: Float, _ subStepCount: Int32) {
        var batch = CBox3D.b3World_BeginStep(cWorld, timeStep, subStepCount)
        while batch.count > 0 {
            // A deferred task runs with its batch: the join tasks have run.
            for i in 0 ..< Int(batch.count) {
                batch.tasks![i].fcn!(batch.tasks![i].context)
            }
            batch = CBox3D.b3World_ContinueStep(cWorld)
        }
    }

    // MARK: Comparing

    private func record(
        _ w: UnsafeMutablePointer<Physics3D.b3World>, bodyIds: [Physics3D.b3BodyId],
        state: (Physics3D.b3BodyId) -> (Physics3D.b3BodyType, Bool, Bool, Bool, Physics3D.b3WorldTransform, Physics3D.b3Vec3, Physics3D.b3Vec3),
        contacts: (Physics3D.b3BodyId) -> [Physics3D.b3ContactData],
        events: () -> (Physics3D.b3BodyEvents, Physics3D.b3ContactEvents, Physics3D.b3SensorEvents),
        awakeCount: Int32
    ) -> StepRecord {
        var r = StepRecord()
        for (i, id) in bodyIds.enumerated() {
            let (type, awake, enabled, bullet, transform, v, w) = state(id)
            r.add("bodies[\(i)].type", type.rawValue)
            r.add("bodies[\(i)].awake", awake)
            r.add("bodies[\(i)].enabled", enabled)
            r.add("bodies[\(i)].bullet", bullet)
            r.add("bodies[\(i)].transform", transform)
            r.add("bodies[\(i)].linearVelocity", v)
            r.add("bodies[\(i)].angularVelocity", w)
            r.contactData("bodies[\(i)]", contacts(id))
        }
        let (body, contact, sensor) = events()
        r.events(body: body, contact: contact, sensor: sensor)
        r.add("awakeBodyCount", awakeCount)
        r.internals(w)
        return r
    }

    /// Physics3D's world and Box3D's, with what the comparison leaves out
    /// (see the file comment) taken from Physics3D's for the length of `body`.
    private func withComparableWorlds<R>(_ body: () -> R) -> R {
        let s = Physics3D.b3_worlds + (Int(world.index1) - 1)
        let c = C.world(cWorld)
        let profile = c.pointee.profile
        let taskCount = c.pointee.stepContext!.pointee.taskCount
        let enqueueCount = c.pointee.stepContext!.pointee.enqueueCount
        c.pointee.profile = s.pointee.profile
        c.pointee.stepContext!.pointee.taskCount = s.pointee.stepContext!.pointee.taskCount
        c.pointee.stepContext!.pointee.enqueueCount = s.pointee.stepContext!.pointee.enqueueCount
        defer {
            c.pointee.profile = profile
            c.pointee.stepContext!.pointee.taskCount = taskCount
            c.pointee.stepContext!.pointee.enqueueCount = enqueueCount
        }
        return body()
    }

    /// Compares the worlds, recording the first difference of each kind.
    /// Returns whether they are the same.
    @discardableResult
    func expectSame(_ comment: String, sourceLocation: SourceLocation = #_sourceLocation) -> Bool {
        withComparableWorlds {
            var same = true
            if let difference = worldDifference(world, cWorld) {
                Issue.record("\(comment), step \(stepIndex): world\n\(difference)", sourceLocation: sourceLocation)
                same = false
            }
            if let difference = countersDifference(Physics3D.b3World_GetCounters(world), CBox3D.b3World_GetCounters(cWorld)) {
                Issue.record("\(comment), step \(stepIndex): \(difference)", sourceLocation: sourceLocation)
                same = false
            }

            let ours = record(
                Physics3D.b3_worlds + (Int(world.index1) - 1), bodyIds: bodies.map(\.ids.0),
                state: { id in
                    (
                        Physics3D.b3Body_GetType(id), Physics3D.b3Body_IsAwake(id), Physics3D.b3Body_IsEnabled(id), Physics3D.b3Body_IsBullet(id),
                        Physics3D.b3Body_GetTransform(id), Physics3D.b3Body_GetLinearVelocity(id), Physics3D.b3Body_GetAngularVelocity(id)
                    )
                },
                contacts: { id in
                    let capacity = Physics3D.b3Body_GetContactCapacity(id)
                    var data = [Physics3D.b3ContactData](repeating: Physics3D.b3ContactData(), count: Int(max(capacity, 1)))
                    let count = data.withUnsafeMutableBufferPointer { Physics3D.b3Body_GetContactData(id, $0.baseAddress!, capacity) }
                    return Array(data.prefix(Int(count)))
                },
                events: { (Physics3D.b3World_GetBodyEvents(world), Physics3D.b3World_GetContactEvents(world), Physics3D.b3World_GetSensorEvents(world)) },
                awakeCount: Physics3D.b3World_GetAwakeBodyCount(world)
            )
            let cIds: [CBox3D.b3BodyId] = bodies.map(\.ids.1)
            let theirs = record(
                C.world(cWorld), bodyIds: cIds.map { reinterpret($0) },
                state: { id in
                    let c: CBox3D.b3BodyId = reinterpret(id)
                    return (
                        Physics3D.b3BodyType(rawValue: CBox3D.b3Body_GetType(c).rawValue), CBox3D.b3Body_IsAwake(c), CBox3D.b3Body_IsEnabled(c),
                        CBox3D.b3Body_IsBullet(c), reinterpret(CBox3D.b3Body_GetTransform(c)), reinterpret(CBox3D.b3Body_GetLinearVelocity(c)),
                        reinterpret(CBox3D.b3Body_GetAngularVelocity(c))
                    )
                },
                contacts: { id in
                    let c: CBox3D.b3BodyId = reinterpret(id)
                    let capacity = CBox3D.b3Body_GetContactCapacity(c)
                    var data = [CBox3D.b3ContactData](repeating: CBox3D.b3ContactData(), count: Int(max(capacity, 1)))
                    let count = data.withUnsafeMutableBufferPointer { CBox3D.b3Body_GetContactData(c, $0.baseAddress!, capacity) }
                    return data.prefix(Int(count)).map { reinterpret($0) }
                },
                events: {
                    (
                        reinterpret(CBox3D.b3World_GetBodyEvents(cWorld)), reinterpret(CBox3D.b3World_GetContactEvents(cWorld)),
                        reinterpret(CBox3D.b3World_GetSensorEvents(cWorld))
                    )
                },
                awakeCount: CBox3D.b3World_GetAwakeBodyCount(cWorld)
            )
            if let difference = ours.difference(theirs) {
                Issue.record("\(comment), step \(stepIndex): \(difference)", sourceLocation: sourceLocation)
                same = false
            }
            return same
        }
    }
}

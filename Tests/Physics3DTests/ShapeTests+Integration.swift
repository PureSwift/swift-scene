//
//  ShapeTests+Integration.swift
//  Physics3DTests
//
//  shape.c's world functions against Box3D's C library: the same seeded
//  calls on a world of each, compared through the public API and through
//  each world's internals (the shapes array, fat bounds, sensors, the
//  body's shape list and flags, body sim forces), bit for bit.
//
//  Shapes of every type: spheres, capsules (and capsules short enough to be
//  spheres), hulls, transformed hulls, meshes with per-triangle materials,
//  height fields and baked compounds, on static, kinematic, dynamic and
//  disabled bodies, across two worlds at once. Then every getter, the
//  setters (density, friction, restitution, materials, filter, events,
//  user data, name, and changing a shape's geometry), ray casts, closest
//  points, wind, contact and sensor data, and destruction with recycled ids.
//
//  These need the world, bodies, the broad-phase and contacts, which other
//  files of phase 3 port: they run once those are merged.
//

import CBox3D
import CBox3DInternal
@testable import Physics3D
import Testing

// MARK: Comparisons

private func same(_ a: Physics3D.b3ShapeId, _ b: CBox3D.b3ShapeId) -> Bool {
    a.index1 == b.index1 && a.world0 == b.world0 && a.generation == b.generation
}

private func same(_ a: Physics3D.b3BodyId, _ b: CBox3D.b3BodyId) -> Bool {
    a.index1 == b.index1 && a.world0 == b.world0 && a.generation == b.generation
}

/// A static C string, for shape names.
private func cName(_ s: StaticString) -> UnsafePointer<CChar> {
    UnsafeRawPointer(s.utf8Start).assumingMemoryBound(to: CChar.self)
}

private let shapeNames: [StaticString] = ["", "crate", "wheel", "ground", "a much longer shape name for the name cache"]

/// A world in Physics3D and the same in Box3D, with a body of each type and a disabled dynamic body.
private final class WorldPair {

    let world: Physics3D.b3WorldId
    let cWorld: CBox3D.b3WorldId
    /// Static, kinematic, dynamic, and dynamic disabled.
    var bodies: [Physics3D.b3BodyId] = []
    var cBodies: [CBox3D.b3BodyId] = []

    init(_ r: inout Random) {
        world = Physics3D.b3CreateWorld(Physics3D.b3DefaultWorldDef())
        var cDef = CBox3D.b3DefaultWorldDef()
        cWorld = CBox3D.b3CreateWorld(&cDef)

        let types = [Physics3D.b3_staticBody, Physics3D.b3_kinematicBody, Physics3D.b3_dynamicBody, Physics3D.b3_dynamicBody]
        for type in types {
            var def = Physics3D.b3DefaultBodyDef()
            def.type = type
            def.position = r.vec3(-20 ... 20)
            def.rotation = b3NormalizeQuat(r.quat())
            var cBodyDef: CBox3D.b3BodyDef = reinterpret(def)
            bodies.append(Physics3D.b3CreateBody(world, def))
            cBodies.append(CBox3D.b3CreateBody(cWorld, &cBodyDef))
        }
        Physics3D.b3Body_Disable(bodies[3])
        CBox3D.b3Body_Disable(cBodies[3])
    }

    func destroy() {
        Physics3D.b3DestroyWorld(world)
        CBox3D.b3DestroyWorld(cWorld)
    }

    var swiftWorld: UnsafeMutablePointer<Physics3D.b3World> {
        Physics3D.b3_worlds + (Int(world.index1) - 1)
    }

    var cWorldIndex: Int32 {
        Int32(cWorld.index1) - 1
    }
}

/// The geometry pools both libraries' shapes point into.
private struct Pools {
    let fixture: CompoundFixture
    let heightFields: ShapeTests.HeightFields

    func meshIndex(_ data: UnsafePointer<Physics3D.b3MeshData>?) -> Int? {
        fixture.swiftMeshes.firstIndex { UnsafePointer($0) == data }
    }

    func cMeshIndex(_ data: UnsafePointer<CBox3D.b3MeshData>?) -> Int? {
        fixture.cMeshes.firstIndex { UnsafePointer($0) == data }
    }
}

/// A shape's fields, C's read as Physics3D's, against Physics3D's.
private func sameShape(_ a: Physics3D.b3Shape, _ c: CBox3DInternal.b3x_Shape, _ pools: Pools) -> String? {
    let b: Physics3D.b3Shape = bitcast(c)
    var differences: [String] = []
    func check(_ name: String, _ ok: Bool) {
        if !ok {
            differences.append(name)
        }
    }

    check("id", a.id == b.id)
    check("generation", a.generation == b.generation)
    if a.id == Physics3D.B3_NULL_INDEX {
        return differences.isEmpty ? nil : differences.joined(separator: ", ")
    }

    check("bodyId", a.bodyId == b.bodyId)
    check("prevShapeId", a.prevShapeId == b.prevShapeId)
    check("nextShapeId", a.nextShapeId == b.nextShapeId)
    check("sensorIndex", a.sensorIndex == b.sensorIndex)
    check("proxyKey", a.proxyKey == b.proxyKey)
    check("type", a.type == b.type)
    check("density", same(a.density, b.density))
    check("explosionScale", same(a.explosionScale, b.explosionScale))
    check("aabbMargin", same(a.aabbMargin, b.aabbMargin))
    check("aabb", sameWords(a.aabb, b.aabb))
    check("localCentroid", sameWords(a.localCentroid, b.localCentroid))
    check("materialCount", a.materialCount == b.materialCount)
    check("materials", (a.materials == nil) == (b.materials == nil))
    if let materials = a.materials, let cMaterials = b.materials, a.materialCount == b.materialCount {
        for i in 0 ..< Int(a.materialCount) where !sameWords(materials[i], cMaterials[i]) {
            check("materials[\(i)]", false)
            break
        }
    } else {
        check("material", sameWords(a.material, b.material))
    }
    check("filter", sameWords(a.filter, b.filter))
    check("userData", a.userData == b.userData)
    check("userShape", a.userShape == nil && b.userShape == nil)
    check("nameId", a.nameId == b.nameId)
    check("flags", a.flags == b.flags)

    switch a.type {
    case Physics3D.b3_sphereShape:
        check("sphere", sameWords(a.sphere, b.sphere))
    case Physics3D.b3_capsuleShape:
        check("capsule", sameWords(a.capsule, b.capsule))
    case Physics3D.b3_hullShape:
        let cHull = UnsafeRawPointer(b.hull).map { $0.assumingMemoryBound(to: CBox3D.b3HullData.self) }
        check("hull", a.hull != nil && cHull != nil && blobBytes(a.hull!) == blobBytes(cHull!))
    case Physics3D.b3_meshShape:
        let cData = UnsafeRawPointer(b.mesh.data).map { $0.assumingMemoryBound(to: CBox3D.b3MeshData.self) }
        check("mesh.data", pools.meshIndex(a.mesh.data) != nil && pools.meshIndex(a.mesh.data) == pools.cMeshIndex(cData))
        check("mesh.scale", sameWords(a.mesh.scale, b.mesh.scale))
    case Physics3D.b3_heightShape:
        let index = pools.heightFields.ours.firstIndex { UnsafePointer($0) == a.heightField }
        let cIndex = pools.heightFields.theirs.firstIndex { UnsafeRawPointer($0) == UnsafeRawPointer(b.heightField) }
        check("heightField", index != nil && index == cIndex)
    default:
        check("compound", a.compound == UnsafePointer(pools.fixture.ours) && UnsafeRawPointer(b.compound) == UnsafeRawPointer(pools.fixture.theirs))
    }

    return differences.isEmpty ? nil : differences.joined(separator: ", ")
}

/// Both worlds' internals: every shape, the fat bounds, sensors, compounds, the id pool and each body's shape list.
private func expectSameWorld(_ pair: WorldPair, _ pools: Pools, _ label: String, sourceLocation: SourceLocation = #_sourceLocation) {
    let world = pair.swiftWorld
    let index = pair.cWorldIndex

    var count: Int32 = 0
    let cShapes = CBox3DInternal.b3x_WorldShapes(index, &count)!
    #expect(world.pointee.shapes.count == count, "\(label): shape count", sourceLocation: sourceLocation)
    for i in 0 ..< Int(min(count, world.pointee.shapes.count)) {
        if let difference = sameShape(world.pointee.shapes[i], cShapes[i], pools) {
            Issue.record("\(label): shape \(i) differs in \(difference)", sourceLocation: sourceLocation)
        }
    }

    var fatCount: Int32 = 0
    let cFat = CBox3DInternal.b3x_WorldFatAABBs(index, &fatCount)!
    #expect(world.pointee.fatAABBs.count == fatCount, "\(label): fat count", sourceLocation: sourceLocation)
    for i in 0 ..< Int(min(fatCount, world.pointee.fatAABBs.count)) where world.pointee.shapes[i].id != Physics3D.B3_NULL_INDEX {
        #expect(sameWords(world.pointee.fatAABBs[i], cFat[i]), "\(label): fat AABB \(i)", sourceLocation: sourceLocation)
    }

    #expect(world.pointee.compoundShapeCount == CBox3DInternal.b3x_WorldCompoundShapeCount(index), "\(label): compounds", sourceLocation: sourceLocation)
    #expect(world.pointee.shapeIdPool.freeArray.count == CBox3DInternal.b3x_WorldShapeFreeCount(index), "\(label): free ids", sourceLocation: sourceLocation)

    #expect(world.pointee.sensors.count == CBox3DInternal.b3x_WorldSensorCount(index), "\(label): sensors", sourceLocation: sourceLocation)
    for i in 0 ..< Int(min(world.pointee.sensors.count, CBox3DInternal.b3x_WorldSensorCount(index))) {
        #expect(world.pointee.sensors[i].shapeId == CBox3DInternal.b3x_WorldSensorShapeId(index, Int32(i)), "\(label): sensor \(i)", sourceLocation: sourceLocation)
    }
    #expect(world.pointee.endEventArrayIndex == CBox3DInternal.b3x_WorldEndEventArrayIndex(index), sourceLocation: sourceLocation)
    for k in 0 ..< 2 {
        #expect(
            world.pointee.sensorEndEvents[k].count == CBox3DInternal.b3x_WorldSensorEndEventCount(index, Int32(k)), "\(label): sensor end events",
            sourceLocation: sourceLocation
        )
    }

    for (n, body) in pair.bodies.enumerated() {
        let b = world.pointee.bodies[body.index1 - 1]
        let bodyIndex = pair.cBodies[n].index1 - 1
        #expect(b.headShapeId == CBox3DInternal.b3x_WorldBodyHeadShapeId(index, bodyIndex), "\(label): body \(n) head", sourceLocation: sourceLocation)
        #expect(b.shapeCount == CBox3DInternal.b3x_WorldBodyShapeCount(index, bodyIndex), "\(label): body \(n) count", sourceLocation: sourceLocation)
        #expect(b.flags == CBox3DInternal.b3x_WorldBodyFlags(index, bodyIndex), "\(label): body \(n) flags", sourceLocation: sourceLocation)
        #expect(b.setIndex == CBox3DInternal.b3x_WorldBodySetIndex(index, bodyIndex), "\(label): body \(n) set", sourceLocation: sourceLocation)
        #expect(sameWords(Physics3D.b3Body_GetMassData(body), CBox3D.b3Body_GetMassData(pair.cBodies[n])), "\(label): body \(n) mass", sourceLocation: sourceLocation)
    }
}

/// The public getters of a shape, both libraries.
private func expectSameGetters(
    _ id: Physics3D.b3ShapeId, _ cId: CBox3D.b3ShapeId, _ pair: WorldPair, _ r: inout Random, _ label: String,
    sourceLocation: SourceLocation = #_sourceLocation
) {
    #expect(Physics3D.b3Shape_IsValid(id) == CBox3D.b3Shape_IsValid(cId), "\(label): valid", sourceLocation: sourceLocation)
    let type = Physics3D.b3Shape_GetType(id)
    #expect(type.rawValue == CBox3D.b3Shape_GetType(cId).rawValue, "\(label): type", sourceLocation: sourceLocation)
    #expect(same(Physics3D.b3Shape_GetBody(id), CBox3D.b3Shape_GetBody(cId)), "\(label): body", sourceLocation: sourceLocation)
    let worldId = Physics3D.b3Shape_GetWorld(id)
    let cWorldId = CBox3D.b3Shape_GetWorld(cId)
    // Each library numbers its worlds by the slots earlier tests used, so
    // each id is checked against its own library's world.
    #expect(worldId.index1 == pair.world.index1 && worldId.generation == pair.world.generation, "\(label): world", sourceLocation: sourceLocation)
    #expect(cWorldId.index1 == pair.cWorld.index1 && cWorldId.generation == pair.cWorld.generation, "\(label): C world", sourceLocation: sourceLocation)
    #expect(Physics3D.b3Shape_IsSensor(id) == CBox3D.b3Shape_IsSensor(cId), "\(label): sensor", sourceLocation: sourceLocation)
    #expect(String(cString: Physics3D.b3Shape_GetName(id)) == String(cString: CBox3D.b3Shape_GetName(cId)), "\(label): name", sourceLocation: sourceLocation)
    #expect(Physics3D.b3Shape_GetUserData(id) == CBox3D.b3Shape_GetUserData(cId), "\(label): user data", sourceLocation: sourceLocation)
    #expect(same(Physics3D.b3Shape_GetDensity(id), CBox3D.b3Shape_GetDensity(cId)), "\(label): density", sourceLocation: sourceLocation)
    #expect(same(Physics3D.b3Shape_GetFriction(id), CBox3D.b3Shape_GetFriction(cId)), "\(label): friction", sourceLocation: sourceLocation)
    #expect(same(Physics3D.b3Shape_GetRestitution(id), CBox3D.b3Shape_GetRestitution(cId)), "\(label): restitution", sourceLocation: sourceLocation)
    #expect(sameWords(Physics3D.b3Shape_GetSurfaceMaterial(id), CBox3D.b3Shape_GetSurfaceMaterial(cId)), "\(label): material", sourceLocation: sourceLocation)
    let materialCount = Physics3D.b3Shape_GetMeshMaterialCount(id)
    #expect(materialCount == CBox3D.b3Shape_GetMeshMaterialCount(cId), "\(label): material count", sourceLocation: sourceLocation)
    for i in 0 ..< materialCount {
        #expect(
            sameWords(Physics3D.b3Shape_GetMeshSurfaceMaterial(id, i), CBox3D.b3Shape_GetMeshSurfaceMaterial(cId, i)), "\(label): material \(i)",
            sourceLocation: sourceLocation
        )
    }
    #expect(sameWords(Physics3D.b3Shape_GetFilter(id), CBox3D.b3Shape_GetFilter(cId)), "\(label): filter", sourceLocation: sourceLocation)
    #expect(Physics3D.b3Shape_AreSensorEventsEnabled(id) == CBox3D.b3Shape_AreSensorEventsEnabled(cId), sourceLocation: sourceLocation)
    #expect(Physics3D.b3Shape_AreContactEventsEnabled(id) == CBox3D.b3Shape_AreContactEventsEnabled(cId), sourceLocation: sourceLocation)
    #expect(Physics3D.b3Shape_ArePreSolveEventsEnabled(id) == CBox3D.b3Shape_ArePreSolveEventsEnabled(cId), sourceLocation: sourceLocation)
    #expect(Physics3D.b3Shape_AreHitEventsEnabled(id) == CBox3D.b3Shape_AreHitEventsEnabled(cId), sourceLocation: sourceLocation)

    switch type {
    case Physics3D.b3_sphereShape:
        #expect(sameWords(Physics3D.b3Shape_GetSphere(id), CBox3D.b3Shape_GetSphere(cId)), "\(label): sphere", sourceLocation: sourceLocation)
    case Physics3D.b3_capsuleShape:
        #expect(sameWords(Physics3D.b3Shape_GetCapsule(id), CBox3D.b3Shape_GetCapsule(cId)), "\(label): capsule", sourceLocation: sourceLocation)
    case Physics3D.b3_hullShape:
        #expect(blobBytes(Physics3D.b3Shape_GetHull(id)!) == blobBytes(CBox3D.b3Shape_GetHull(cId)!), "\(label): hull", sourceLocation: sourceLocation)
    case Physics3D.b3_meshShape:
        let mesh = Physics3D.b3Shape_GetMesh(id)
        let cMesh = CBox3D.b3Shape_GetMesh(cId)
        #expect(sameWords(mesh.scale, cMesh.scale), "\(label): mesh scale", sourceLocation: sourceLocation)
        #expect(blobBytes(mesh.data!) == blobBytes(cMesh.data!), "\(label): mesh", sourceLocation: sourceLocation)
    case Physics3D.b3_heightShape:
        #expect(blobBytes(Physics3D.b3Shape_GetHeightField(id)!) == blobBytes(CBox3D.b3Shape_GetHeightField(cId)!), "\(label): height field", sourceLocation: sourceLocation)
    default:
        #expect(blobBytes(Physics3D.b3Shape_GetCompound(id)!) == blobBytes(CBox3D.b3Shape_GetCompound(cId)!), "\(label): compound", sourceLocation: sourceLocation)
    }

    let aabb = Physics3D.b3Shape_GetAABB(id)
    #expect(sameWords(aabb, CBox3D.b3Shape_GetAABB(cId)), "\(label): aabb", sourceLocation: sourceLocation)
    #expect(sameWords(Physics3D.b3Shape_ComputeMassData(id), CBox3D.b3Shape_ComputeMassData(cId)), "\(label): mass", sourceLocation: sourceLocation)

    // Closest point and ray cast toward the shape's bounds.
    for _ in 0 ..< 3 {
        let inside = b3Lerp(aabb.lowerBound, aabb.upperBound, r.float(0 ... 1))
        let target = b3Add(inside, r.vec3(-3 ... 3))
        if type != Physics3D.b3_meshShape && type != Physics3D.b3_heightShape && type != Physics3D.b3_compoundShape {
            #expect(
                sameWords(Physics3D.b3Shape_GetClosestPoint(id, target), CBox3D.b3Shape_GetClosestPoint(cId, reinterpret(target))),
                "\(label): closest point", sourceLocation: sourceLocation
            )
        }
        let origin = b3Add(inside, r.vec3(-4 ... 4))
        let translation = b3MulSV(r.float(1 ... 2), b3Sub(inside, origin))
        let output = Physics3D.b3Shape_RayCast(id, origin, translation)
        let cOutput = CBox3D.b3Shape_RayCast(cId, reinterpret(origin), reinterpret(translation))
        #expect(sameWords(output, cOutput), "\(label): ray cast \(output)", sourceLocation: sourceLocation)
    }

    // No step has run: no contacts and no sensor overlaps, in both.
    let capacity = Physics3D.b3Shape_GetContactCapacity(id)
    #expect(capacity == CBox3D.b3Shape_GetContactCapacity(cId), "\(label): contact capacity", sourceLocation: sourceLocation)
    var contacts = [Physics3D.b3ContactData](repeating: Physics3D.b3ContactData(), count: 8)
    var cContacts = [CBox3D.b3ContactData](repeating: CBox3D.b3ContactData(), count: 8)
    #expect(
        Physics3D.b3Shape_GetContactData(id, &contacts, 8) == CBox3D.b3Shape_GetContactData(cId, &cContacts, 8), "\(label): contact data",
        sourceLocation: sourceLocation
    )
    #expect(Physics3D.b3Shape_GetSensorCapacity(id) == CBox3D.b3Shape_GetSensorCapacity(cId), "\(label): sensor capacity", sourceLocation: sourceLocation)
    var visitors = [Physics3D.b3ShapeId](repeating: Physics3D.b3ShapeId(), count: 8)
    var cVisitors = [CBox3D.b3ShapeId](repeating: CBox3D.b3ShapeId(), count: 8)
    #expect(
        Physics3D.b3Shape_GetSensorData(id, &visitors, 8) == CBox3D.b3Shape_GetSensorData(cId, &cVisitors, 8), "\(label): sensor data",
        sourceLocation: sourceLocation
    )
}

// MARK: Shapes

extension WorldSuites {

@Suite struct ShapeIntegrationTests {

    /// A shape definition: random material, filter, events, sensor, name and user data.
    private static func shapeDef(_ r: inout Random, sensor: Bool) -> Physics3D.b3ShapeDef {
        var def = Physics3D.b3DefaultShapeDef()
        def.density = r.int(0 ... 7) == 0 ? 0 : r.float(0.1 ... 5)
        def.explosionScale = r.float(0 ... 2)
        def.baseMaterial = r.material()
        def.filter.categoryBits = 1 << UInt64(r.int(0 ... 63))
        def.filter.maskBits = r.bool() ? UInt64.max : r.next()
        def.filter.groupIndex = r.int32(-3 ... 3)
        def.isSensor = sensor && r.int(0 ... 3) == 0
        def.enableSensorEvents = r.bool()
        def.enableContactEvents = r.bool()
        def.enableHitEvents = r.bool()
        def.enablePreSolveEvents = r.bool()
        def.enableCustomFiltering = r.bool()
        def.invokeContactCreation = r.bool()
        def.updateBodyMass = r.int(0 ... 3) != 0
        def.enableSpeculativeContact = r.int(0 ... 3) != 0
        def.userData = UnsafeMutableRawPointer(bitPattern: UInt(r.int(1 ... 1_000_000)))
        if r.int(0 ... 2) == 0 {
            def.name = cName(shapeNames[r.int(0 ... shapeNames.count - 1)])
        }
        return def
    }

    /// Create a random shape in both worlds on body `n`.
    private static func createShape(
        _ r: inout Random, _ pair: WorldPair, _ n: Int, _ pools: Pools, _ materials: UnsafeMutablePointer<Physics3D.b3SurfaceMaterial>
    ) -> (Physics3D.b3ShapeId, CBox3D.b3ShapeId, String) {
        let body = pair.bodies[n]
        let cBody = pair.cBodies[n]
        let kind = r.int(0 ... 7)
        var def = shapeDef(&r, sensor: kind != 7)
        let fixture = pools.fixture

        switch kind {
        case 0:
            let sphere = r.sphere()
            var cDef: CBox3D.b3ShapeDef = reinterpret(def)
            var cSphere: CBox3D.b3Sphere = reinterpret(sphere)
            return (Physics3D.b3CreateSphereShape(body, def, sphere), CBox3D.b3CreateSphereShape(cBody, &cDef, &cSphere), "sphere")
        case 1:
            var capsule = r.capsule()
            if r.int(0 ... 4) == 0 {
                // Short enough to become a sphere.
                capsule.center2 = b3Add(capsule.center1, r.vec3(-0.001 ... 0.001))
            }
            var cDef: CBox3D.b3ShapeDef = reinterpret(def)
            var cCapsule: CBox3D.b3Capsule = reinterpret(capsule)
            return (Physics3D.b3CreateCapsuleShape(body, def, capsule), CBox3D.b3CreateCapsuleShape(cBody, &cDef, &cCapsule), "capsule")
        case 2:
            let index = r.int(0 ... fixture.swiftHulls.count - 1)
            var cDef: CBox3D.b3ShapeDef = reinterpret(def)
            return (
                Physics3D.b3CreateHullShape(body, def, fixture.swiftHulls[index]), CBox3D.b3CreateHullShape(cBody, &cDef, fixture.cHulls[index]),
                "hull"
            )
        case 3:
            let index = r.int(0 ... fixture.swiftHulls.count - 1)
            let transform = r.shapeTransform()
            var scale = r.vec3(0.3 ... 2)
            if r.bool() {
                scale.x = -scale.x
            }
            var cDef: CBox3D.b3ShapeDef = reinterpret(def)
            return (
                Physics3D.b3CreateTransformedHullShape(body, def, fixture.swiftHulls[index], transform, scale),
                CBox3D.b3CreateTransformedHullShape(cBody, &cDef, fixture.cHulls[index], reinterpret(transform), reinterpret(scale)),
                "transformed hull"
            )
        case 4:
            let index = r.int(0 ... fixture.swiftMeshes.count - 1)
            var scale = r.vec3(0.3 ... 2.5)
            if r.bool() {
                scale.z = -scale.z
            }
            switch r.int(0 ... 2) {
            case 0:
                def.materialCount = 1
                materials[0] = r.material()
                def.materials = materials
            case 1:
                def.materialCount = r.int32(2 ... 64)
                for i in 0 ..< Int(def.materialCount) {
                    materials[i] = r.material()
                }
                def.materials = materials
            default:
                break
            }
            var cDef: CBox3D.b3ShapeDef = reinterpret(def)
            return (
                Physics3D.b3CreateMeshShape(body, def, fixture.swiftMeshes[index], scale),
                CBox3D.b3CreateMeshShape(cBody, &cDef, fixture.cMeshes[index], reinterpret(scale)), "mesh"
            )
        case 5:
            let index = r.int(0 ... pools.heightFields.ours.count - 1)
            var cDef: CBox3D.b3ShapeDef = reinterpret(def)
            return (
                Physics3D.b3CreateHeightFieldShape(body, def, pools.heightFields.ours[index]),
                CBox3D.b3CreateHeightFieldShape(cBody, &cDef, pools.heightFields.theirs[index]), "height field"
            )
        default:
            def.isSensor = false
            var cDef: CBox3D.b3ShapeDef = reinterpret(def)
            return (
                Physics3D.b3CreateBakedCompoundShape(body, def, fixture.ours!), CBox3D.b3CreateBakedCompoundShape(cBody, &cDef, fixture.theirs!),
                "compound"
            )
        }
    }

    @Test(arguments: 0 ..< 3)
    func shapesInWorldsAreBox3Ds(batch: Int) {
        var r = Random(seed: 13_100 + UInt64(batch))
        let heightFields = ShapeTests.HeightFields(&r)
        let materials = UnsafeMutablePointer<Physics3D.b3SurfaceMaterial>.allocate(capacity: 64)
        defer { materials.deallocate() }

        CompoundTests.forEachFixture(seed: 13_200 + UInt64(batch), count: 4) { fixture, r, fixtureIndex in
            let pools = Pools(fixture: fixture, heightFields: heightFields)
            // Two worlds at once, so shape ids carry their world.
            let pairs = [WorldPair(&r), WorldPair(&r)]
            defer { pairs.forEach { $0.destroy() } }

            var live: [(pair: Int, id: Physics3D.b3ShapeId, cId: CBox3D.b3ShapeId, kind: String)] = []
            for step in 0 ..< 120 {
                let p = r.int(0 ... 1)
                let pair = pairs[p]
                let label = "fixture \(fixtureIndex) step \(step)"

                switch r.int(0 ... 9) {
                case 0 ... 4:
                    let n = r.int(0 ... 3)
                    let (id, cId, kind) = Self.createShape(&r, pair, n, pools, materials)
                    #expect(same(id, cId), "\(label): create \(kind) on body \(n): \(id) vs \(cId)")
                    if id.index1 != 0 {
                        live.append((p, id, cId, kind))
                    }
                    expectSameWorld(pair, pools, "\(label) create \(kind)")

                case 5 ... 7 where !live.isEmpty:
                    let (q, id, cId, kind) = live[r.int(0 ... live.count - 1)]
                    Self.change(&r, pairs[q], id, cId, kind, pools, materials, "\(label) change \(kind)")
                    expectSameGetters(id, cId, pairs[q], &r, "\(label) \(kind)")
                    expectSameWorld(pairs[q], pools, "\(label) change \(kind)")

                case 8 where !live.isEmpty:
                    let (q, id, cId, kind) = live.remove(at: r.int(0 ... live.count - 1))
                    let update = r.bool()
                    Physics3D.b3DestroyShape(id, update)
                    CBox3D.b3DestroyShape(cId, update)
                    #expect(Physics3D.b3Shape_IsValid(id) == CBox3D.b3Shape_IsValid(cId), "\(label): destroyed \(kind) valid")
                    #expect(Physics3D.b3Shape_IsValid(id) == false)
                    expectSameWorld(pairs[q], pools, "\(label) destroy \(kind)")

                default:
                    // Disable or enable the fourth body, which removes or adds its shapes' proxies.
                    let body = pair.bodies[3]
                    let cBody = pair.cBodies[3]
                    if r.bool() {
                        Physics3D.b3Body_Enable(body)
                        CBox3D.b3Body_Enable(cBody)
                    } else {
                        Physics3D.b3Body_Disable(body)
                        CBox3D.b3Body_Disable(cBody)
                    }
                    expectSameWorld(pair, pools, "\(label) toggle body")
                }
            }

            for (q, id, cId, kind) in live {
                expectSameGetters(id, cId, pairs[q], &r, "fixture \(fixtureIndex) final \(kind)")
            }
        }
    }

    /// One random setter, both libraries.
    private static func change(
        _ r: inout Random, _ pair: WorldPair, _ id: Physics3D.b3ShapeId, _ cId: CBox3D.b3ShapeId, _ kind: String, _ pools: Pools,
        _ materials: UnsafeMutablePointer<Physics3D.b3SurfaceMaterial>, _ label: String
    ) {
        let type = Physics3D.b3Shape_GetType(id)
        let fixture = pools.fixture
        let compound = type == Physics3D.b3_compoundShape
        let staticOnly = type == Physics3D.b3_heightShape || compound

        switch r.int(0 ... 15) {
        case 0:
            let density = r.int(0 ... 3) == 0 ? Physics3D.b3Shape_GetDensity(id) : r.float(0 ... 4)
            let update = r.bool()
            Physics3D.b3Shape_SetDensity(id, density, update)
            CBox3D.b3Shape_SetDensity(cId, density, update)
        case 1 where !compound:
            let friction = r.float(0 ... 1)
            Physics3D.b3Shape_SetFriction(id, friction)
            CBox3D.b3Shape_SetFriction(cId, friction)
        case 2 where !compound:
            let restitution = r.float(0 ... 1)
            Physics3D.b3Shape_SetRestitution(id, restitution)
            CBox3D.b3Shape_SetRestitution(cId, restitution)
        case 3 where !compound:
            let material = r.material()
            Physics3D.b3Shape_SetSurfaceMaterial(id, material)
            CBox3D.b3Shape_SetSurfaceMaterial(cId, reinterpret(material))
        case 4 where !compound:
            let count = Physics3D.b3Shape_GetMeshMaterialCount(id)
            let index = r.int32(0 ... Int(count) - 1)
            let material = r.material()
            Physics3D.b3Shape_SetMeshMaterial(id, material, index)
            CBox3D.b3Shape_SetMeshMaterial(cId, reinterpret(material), index)
        case 5:
            var filter = Physics3D.b3Shape_GetFilter(id)
            switch r.int(0 ... 3) {
            case 0: break
            case 1: filter.categoryBits = 1 << UInt64(r.int(0 ... 63))
            case 2: filter.maskBits = r.next()
            default: filter.groupIndex = r.int32(-3 ... 3)
            }
            let invoke = r.bool()
            Physics3D.b3Shape_SetFilter(id, filter, invoke)
            CBox3D.b3Shape_SetFilter(cId, reinterpret(filter), invoke)
        case 6:
            let flag = r.bool()
            switch r.int(0 ... 3) {
            case 0:
                Physics3D.b3Shape_EnableSensorEvents(id, flag)
                CBox3D.b3Shape_EnableSensorEvents(cId, flag)
            case 1:
                Physics3D.b3Shape_EnableContactEvents(id, flag)
                CBox3D.b3Shape_EnableContactEvents(cId, flag)
            case 2:
                Physics3D.b3Shape_EnablePreSolveEvents(id, flag)
                CBox3D.b3Shape_EnablePreSolveEvents(cId, flag)
            default:
                Physics3D.b3Shape_EnableHitEvents(id, flag)
                CBox3D.b3Shape_EnableHitEvents(cId, flag)
            }
        case 7:
            let userData = UnsafeMutableRawPointer(bitPattern: UInt(r.int(0 ... 1_000_000)))
            Physics3D.b3Shape_SetUserData(id, userData)
            CBox3D.b3Shape_SetUserData(cId, userData)
        case 8:
            let name = r.int(0 ... 4) == 0 ? nil : cName(shapeNames[r.int(0 ... shapeNames.count - 1)])
            Physics3D.b3Shape_SetName(id, name)
            CBox3D.b3Shape_SetName(cId, name)
        case 9 where !staticOnly:
            let sphere = r.sphere()
            var cSphere: CBox3D.b3Sphere = reinterpret(sphere)
            Physics3D.b3Shape_SetSphere(id, sphere)
            CBox3D.b3Shape_SetSphere(cId, &cSphere)
        case 10 where !staticOnly:
            let capsule = r.capsule()
            var cCapsule: CBox3D.b3Capsule = reinterpret(capsule)
            Physics3D.b3Shape_SetCapsule(id, capsule)
            CBox3D.b3Shape_SetCapsule(cId, &cCapsule)
        case 11 where !staticOnly:
            // A pool hull, or the shape's own hull again (the database keeps one copy).
            if type == Physics3D.b3_hullShape && r.bool() {
                let hull = Physics3D.b3Shape_GetHull(id)!
                let cHull = CBox3D.b3Shape_GetHull(cId)!
                Physics3D.b3Shape_SetHull(id, hull)
                CBox3D.b3Shape_SetHull(cId, cHull)
            } else {
                let index = r.int(0 ... fixture.swiftHulls.count - 1)
                Physics3D.b3Shape_SetHull(id, fixture.swiftHulls[index])
                CBox3D.b3Shape_SetHull(cId, fixture.cHulls[index])
            }
        case 12 where !staticOnly:
            let index = r.int(0 ... fixture.swiftMeshes.count - 1)
            let scale = r.vec3(0.3 ... 2)
            Physics3D.b3Shape_SetMesh(id, fixture.swiftMeshes[index], scale)
            CBox3D.b3Shape_SetMesh(cId, fixture.cMeshes[index], reinterpret(scale))
        case 13 ... 15:
            // Wind on the shape's body, moving and perhaps asleep.
            let body = Physics3D.b3Shape_GetBody(id)
            let cBody = CBox3D.b3Shape_GetBody(cId)
            guard let n = pair.bodies.firstIndex(of: body), n == 2 else {
                return
            }
            let v = r.vec3(-3 ... 3)
            let w = r.vec3(-2 ... 2)
            Physics3D.b3Body_SetLinearVelocity(body, v)
            CBox3D.b3Body_SetLinearVelocity(cBody, reinterpret(v))
            Physics3D.b3Body_SetAngularVelocity(body, w)
            CBox3D.b3Body_SetAngularVelocity(cBody, reinterpret(w))
            if r.int(0 ... 3) == 0 {
                Physics3D.b3Body_SetAwake(body, false)
                CBox3D.b3Body_SetAwake(cBody, false)
            }
            let wind = r.vec3(-12 ... 12)
            let drag = r.float(0 ... 2)
            let lift = r.float(0 ... 1)
            let maxSpeed = r.float(1 ... 10)
            let wake = r.bool()
            Physics3D.b3Shape_ApplyWind(id, wind, drag, lift, maxSpeed, wake)
            CBox3D.b3Shape_ApplyWind(cId, reinterpret(wind), drag, lift, maxSpeed, wake)
            #expect(Physics3D.b3Body_IsAwake(body) == CBox3D.b3Body_IsAwake(cBody), "\(label): awake after wind")

            if Physics3D.b3Body_IsAwake(body) {
                let world = pair.swiftWorld
                let b = Physics3D.b3Array_Get(world.pointee.bodies, body.index1 - 1)
                let sim = Physics3D.b3GetBodySim(world, b)
                var force = CBox3D.b3Vec3()
                var torque = CBox3D.b3Vec3()
                CBox3DInternal.b3x_WorldBodyForce(pair.cWorldIndex, cBody.index1 - 1, &force, &torque)
                #expect(sameWords(sim.pointee.force, force), "\(label): wind force \(sim.pointee.force) vs \(force)")
                #expect(sameWords(sim.pointee.torque, torque), "\(label): wind torque \(sim.pointee.torque) vs \(torque)")
            }
        default:
            break
        }
    }

    /// Height fields and compounds only go on static bodies; on others both libraries return the null id.
    @Test func staticOnlyShapesNeedStaticBodies() {
        var r = Random(seed: 13_300)
        let heightFields = ShapeTests.HeightFields(&r)
        CompoundTests.forEachFixture(seed: 13_400, count: 1) { fixture, r, _ in
            let pair = WorldPair(&r)
            defer { pair.destroy() }
            for n in 1 ... 2 {
                let def = Physics3D.b3DefaultShapeDef()
                var cDef = CBox3D.b3DefaultShapeDef()
                let id = Physics3D.b3CreateHeightFieldShape(pair.bodies[n], def, heightFields.ours[0])
                let cId = CBox3D.b3CreateHeightFieldShape(pair.cBodies[n], &cDef, heightFields.theirs[0])
                #expect(id.index1 == 0 && same(id, cId))
                let compoundId = Physics3D.b3CreateBakedCompoundShape(pair.bodies[n], def, fixture.ours!)
                let cCompoundId = CBox3D.b3CreateBakedCompoundShape(pair.cBodies[n], &cDef, fixture.theirs!)
                #expect(compoundId.index1 == 0 && same(compoundId, cCompoundId))
            }
            expectSameWorld(pair, Pools(fixture: fixture, heightFields: heightFields), "static only")
        }
    }

    /// Destroying a body's shapes one by one, then recreating, recycles ids with a new generation, as C does.
    @Test func destroyedShapeIdsAreRecycledAsBox3Ds() {
        var r = Random(seed: 13_500)
        let heightFields = ShapeTests.HeightFields(&r)
        let materials = UnsafeMutablePointer<Physics3D.b3SurfaceMaterial>.allocate(capacity: 64)
        defer { materials.deallocate() }
        CompoundTests.forEachFixture(seed: 13_600, count: 2) { fixture, r, fixtureIndex in
            let pools = Pools(fixture: fixture, heightFields: heightFields)
            let pair = WorldPair(&r)
            defer { pair.destroy() }
            for round in 0 ..< 3 {
                var ids: [(Physics3D.b3ShapeId, CBox3D.b3ShapeId)] = []
                for _ in 0 ..< 24 {
                    let (id, cId, kind) = Self.createShape(&r, pair, r.int(0 ... 3), pools, materials)
                    #expect(same(id, cId), "fixture \(fixtureIndex) round \(round): \(kind)")
                    if id.index1 != 0 {
                        ids.append((id, cId))
                    }
                }
                expectSameWorld(pair, pools, "fixture \(fixtureIndex) round \(round) created")
                while !ids.isEmpty {
                    let (id, cId) = ids.remove(at: r.int(0 ... ids.count - 1))
                    let update = r.bool()
                    Physics3D.b3DestroyShape(id, update)
                    CBox3D.b3DestroyShape(cId, update)
                }
                expectSameWorld(pair, pools, "fixture \(fixtureIndex) round \(round) destroyed")
            }
        }
    }
}

}

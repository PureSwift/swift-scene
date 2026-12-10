//
//  BodyTests+Integration.swift
//  Physics3DTests
//
//  The public body API (body.c's b3CreateBody, b3DestroyBody and every
//  b3Body_*) against Box3D's. Each scenario builds a world the same way in
//  Physics3D (`BodyOurs`) and in Box3D's C library (`BodyTheirs`, in
//  Oracle+Body.swift), with seeded random bodies and shapes, and records
//  every getter, the effect of every setter and each body's internal
//  b3Body, b3BodySim and b3BodyState; the two records must be the same
//  bits. These need physics_world.c, shape.c, joint.c, island.c and
//  solver_set.c, which other parts of the port provide.
//
//  No scenario steps the world (that is phase 4), so no body has contacts:
//  the contact data is recorded but empty.
//

import Testing
@testable import Physics3D

/// Physics3D.
enum BodyOurs: BodyAPI {

    static func createWorld(gravity: b3Vec3) -> b3WorldId {
        var def = b3DefaultWorldDef()
        def.gravity = gravity
        return b3CreateWorld(def)
    }

    static func destroyWorld(_ worldId: b3WorldId) { b3DestroyWorld(worldId) }
    static func counters(_ worldId: b3WorldId) -> b3Counters { b3World_GetCounters(worldId) }
    static func awakeBodyCount(_ worldId: b3WorldId) -> Int32 { b3World_GetAwakeBodyCount(worldId) }
    static func createSphere(_ bodyId: b3BodyId, _ def: b3ShapeDef, _ sphere: b3Sphere) -> b3ShapeId { b3CreateSphereShape(bodyId, def, sphere) }
    static func createCapsule(_ bodyId: b3BodyId, _ def: b3ShapeDef, _ capsule: b3Capsule) -> b3ShapeId { b3CreateCapsuleShape(bodyId, def, capsule) }
    static func createHull(_ bodyId: b3BodyId, _ def: b3ShapeDef, _ hull: UnsafePointer<b3HullData>) -> b3ShapeId { b3CreateHullShape(bodyId, def, hull) }
    static func destroyShape(_ shapeId: b3ShapeId, _ updateBodyMass: Bool) { b3DestroyShape(shapeId, updateBodyMass) }
    static func createDistanceJoint(_ worldId: b3WorldId, _ def: b3DistanceJointDef) -> b3JointId { b3CreateDistanceJoint(worldId, def) }
    static func destroyJoint(_ jointId: b3JointId, _ wakeAttached: Bool) { b3DestroyJoint(jointId, wakeAttached) }
    static func createBody(_ worldId: b3WorldId, _ def: b3BodyDef) -> b3BodyId { b3CreateBody(worldId, def) }
    static func destroyBody(_ bodyId: b3BodyId) { b3DestroyBody(bodyId) }
    static func isValid(_ bodyId: b3BodyId) -> Bool { b3Body_IsValid(bodyId) }
    static func getType(_ bodyId: b3BodyId) -> b3BodyType { b3Body_GetType(bodyId) }
    static func setType(_ bodyId: b3BodyId, _ type: b3BodyType) { b3Body_SetType(bodyId, type) }

    static func setName(_ bodyId: b3BodyId, _ name: String?) {
        if let name {
            name.withCString { b3Body_SetName(bodyId, $0) }
        } else {
            b3Body_SetName(bodyId, nil)
        }
    }

    static func getName(_ bodyId: b3BodyId) -> [UInt8] { Array(String(cString: b3Body_GetName(bodyId)!).utf8) }
    static func setUserData(_ bodyId: b3BodyId, _ userData: UnsafeMutableRawPointer?) { b3Body_SetUserData(bodyId, userData) }
    static func getUserData(_ bodyId: b3BodyId) -> UnsafeMutableRawPointer? { b3Body_GetUserData(bodyId) }
    static func getPosition(_ bodyId: b3BodyId) -> b3Pos { b3Body_GetPosition(bodyId) }
    static func getRotation(_ bodyId: b3BodyId) -> b3Quat { b3Body_GetRotation(bodyId) }
    static func getTransform(_ bodyId: b3BodyId) -> b3WorldTransform { b3Body_GetTransform(bodyId) }
    static func setTransform(_ bodyId: b3BodyId, _ position: b3Pos, _ rotation: b3Quat) { b3Body_SetTransform(bodyId, position, rotation) }
    static func getLocalPoint(_ bodyId: b3BodyId, _ worldPoint: b3Pos) -> b3Vec3 { b3Body_GetLocalPoint(bodyId, worldPoint) }
    static func getWorldPoint(_ bodyId: b3BodyId, _ localPoint: b3Vec3) -> b3Pos { b3Body_GetWorldPoint(bodyId, localPoint) }
    static func getLocalVector(_ bodyId: b3BodyId, _ worldVector: b3Vec3) -> b3Vec3 { b3Body_GetLocalVector(bodyId, worldVector) }
    static func getWorldVector(_ bodyId: b3BodyId, _ localVector: b3Vec3) -> b3Vec3 { b3Body_GetWorldVector(bodyId, localVector) }
    static func getLinearVelocity(_ bodyId: b3BodyId) -> b3Vec3 { b3Body_GetLinearVelocity(bodyId) }
    static func getAngularVelocity(_ bodyId: b3BodyId) -> b3Vec3 { b3Body_GetAngularVelocity(bodyId) }
    static func setLinearVelocity(_ bodyId: b3BodyId, _ v: b3Vec3) { b3Body_SetLinearVelocity(bodyId, v) }
    static func setAngularVelocity(_ bodyId: b3BodyId, _ w: b3Vec3) { b3Body_SetAngularVelocity(bodyId, w) }

    static func setTargetTransform(_ bodyId: b3BodyId, _ target: b3WorldTransform, _ timeStep: Float, _ wake: Bool) {
        b3Body_SetTargetTransform(bodyId, target, timeStep, wake)
    }

    static func getLocalPointVelocity(_ bodyId: b3BodyId, _ localPoint: b3Vec3) -> b3Vec3 { b3Body_GetLocalPointVelocity(bodyId, localPoint) }
    static func getWorldPointVelocity(_ bodyId: b3BodyId, _ worldPoint: b3Pos) -> b3Vec3 { b3Body_GetWorldPointVelocity(bodyId, worldPoint) }
    static func applyForce(_ bodyId: b3BodyId, _ force: b3Vec3, _ point: b3Pos, _ wake: Bool) { b3Body_ApplyForce(bodyId, force, point, wake) }
    static func applyForceToCenter(_ bodyId: b3BodyId, _ force: b3Vec3, _ wake: Bool) { b3Body_ApplyForceToCenter(bodyId, force, wake) }
    static func applyTorque(_ bodyId: b3BodyId, _ torque: b3Vec3, _ wake: Bool) { b3Body_ApplyTorque(bodyId, torque, wake) }

    static func applyLinearImpulse(_ bodyId: b3BodyId, _ impulse: b3Vec3, _ point: b3Pos, _ wake: Bool) {
        b3Body_ApplyLinearImpulse(bodyId, impulse, point, wake)
    }

    static func applyLinearImpulseToCenter(_ bodyId: b3BodyId, _ impulse: b3Vec3, _ wake: Bool) { b3Body_ApplyLinearImpulseToCenter(bodyId, impulse, wake) }
    static func applyAngularImpulse(_ bodyId: b3BodyId, _ impulse: b3Vec3, _ wake: Bool) { b3Body_ApplyAngularImpulse(bodyId, impulse, wake) }
    static func getMass(_ bodyId: b3BodyId) -> Float { b3Body_GetMass(bodyId) }
    static func getLocalRotationalInertia(_ bodyId: b3BodyId) -> b3Matrix3 { b3Body_GetLocalRotationalInertia(bodyId) }
    static func getInverseMass(_ bodyId: b3BodyId) -> Float { b3Body_GetInverseMass(bodyId) }
    static func getWorldInverseRotationalInertia(_ bodyId: b3BodyId) -> b3Matrix3 { b3Body_GetWorldInverseRotationalInertia(bodyId) }
    static func getLocalCenter(_ bodyId: b3BodyId) -> b3Vec3 { b3Body_GetLocalCenter(bodyId) }
    static func getWorldCenter(_ bodyId: b3BodyId) -> b3Pos { b3Body_GetWorldCenter(bodyId) }
    static func setMassData(_ bodyId: b3BodyId, _ massData: b3MassData) { b3Body_SetMassData(bodyId, massData) }
    static func getMassData(_ bodyId: b3BodyId) -> b3MassData { b3Body_GetMassData(bodyId) }
    static func applyMassFromShapes(_ bodyId: b3BodyId) { b3Body_ApplyMassFromShapes(bodyId) }
    static func setLinearDamping(_ bodyId: b3BodyId, _ value: Float) { b3Body_SetLinearDamping(bodyId, value) }
    static func getLinearDamping(_ bodyId: b3BodyId) -> Float { b3Body_GetLinearDamping(bodyId) }
    static func setAngularDamping(_ bodyId: b3BodyId, _ value: Float) { b3Body_SetAngularDamping(bodyId, value) }
    static func getAngularDamping(_ bodyId: b3BodyId) -> Float { b3Body_GetAngularDamping(bodyId) }
    static func setGravityScale(_ bodyId: b3BodyId, _ value: Float) { b3Body_SetGravityScale(bodyId, value) }
    static func getGravityScale(_ bodyId: b3BodyId) -> Float { b3Body_GetGravityScale(bodyId) }
    static func isAwake(_ bodyId: b3BodyId) -> Bool { b3Body_IsAwake(bodyId) }
    static func setAwake(_ bodyId: b3BodyId, _ awake: Bool) { b3Body_SetAwake(bodyId, awake) }
    static func isEnabled(_ bodyId: b3BodyId) -> Bool { b3Body_IsEnabled(bodyId) }
    static func isSleepEnabled(_ bodyId: b3BodyId) -> Bool { b3Body_IsSleepEnabled(bodyId) }
    static func setSleepThreshold(_ bodyId: b3BodyId, _ value: Float) { b3Body_SetSleepThreshold(bodyId, value) }
    static func getSleepThreshold(_ bodyId: b3BodyId) -> Float { b3Body_GetSleepThreshold(bodyId) }
    static func setSafetyFactor(_ bodyId: b3BodyId, _ value: Float) { b3Body_SetSafetyFactor(bodyId, value) }
    static func getSafetyFactor(_ bodyId: b3BodyId) -> Float { b3Body_GetSafetyFactor(bodyId) }
    static func enableSleep(_ bodyId: b3BodyId, _ flag: Bool) { b3Body_EnableSleep(bodyId, flag) }
    static func disable(_ bodyId: b3BodyId) { b3Body_Disable(bodyId) }
    static func enable(_ bodyId: b3BodyId) { b3Body_Enable(bodyId) }
    static func setFixedRotation(_ bodyId: b3BodyId, _ flag: Bool) { b3Body_SetFixedRotation(bodyId, flag) }
    static func isFixedRotation(_ bodyId: b3BodyId) -> Bool { b3Body_IsFixedRotation(bodyId) }
    static func setBullet(_ bodyId: b3BodyId, _ flag: Bool) { b3Body_SetBullet(bodyId, flag) }
    static func isBullet(_ bodyId: b3BodyId) -> Bool { b3Body_IsBullet(bodyId) }
    static func allowFastRotation(_ bodyId: b3BodyId, _ flag: Bool) { b3Body_AllowFastRotation(bodyId, flag) }
    static func isFastRotationAllowed(_ bodyId: b3BodyId) -> Bool { b3Body_IsFastRotationAllowed(bodyId) }
    static func enableContactRecycling(_ bodyId: b3BodyId, _ flag: Bool) { b3Body_EnableContactRecycling(bodyId, flag) }
    static func isContactRecyclingEnabled(_ bodyId: b3BodyId) -> Bool { b3Body_IsContactRecyclingEnabled(bodyId) }
    static func enableHitEvents(_ bodyId: b3BodyId, _ flag: Bool) { b3Body_EnableHitEvents(bodyId, flag) }
    static func getWorld(_ bodyId: b3BodyId) -> b3WorldId { b3Body_GetWorld(bodyId) }
    static func getShapeCount(_ bodyId: b3BodyId) -> Int32 { b3Body_GetShapeCount(bodyId) }

    static func getShapes(_ bodyId: b3BodyId, _ capacity: Int32) -> [b3ShapeId] {
        var shapes = [b3ShapeId](repeating: b3ShapeId(), count: max(Int(capacity), 1))
        let count = shapes.withUnsafeMutableBufferPointer { b3Body_GetShapes(bodyId, $0.baseAddress!, capacity) }
        return Array(shapes[0 ..< Int(count)])
    }

    static func getJointCount(_ bodyId: b3BodyId) -> Int32 { b3Body_GetJointCount(bodyId) }

    static func getJoints(_ bodyId: b3BodyId, _ capacity: Int32) -> [b3JointId] {
        var joints = [b3JointId](repeating: b3JointId(), count: max(Int(capacity), 1))
        let count = joints.withUnsafeMutableBufferPointer { b3Body_GetJoints(bodyId, $0.baseAddress!, capacity) }
        return Array(joints[0 ..< Int(count)])
    }

    static func getContactCapacity(_ bodyId: b3BodyId) -> Int32 { b3Body_GetContactCapacity(bodyId) }

    static func getContactData(_ bodyId: b3BodyId, _ capacity: Int32) -> [b3ContactData] {
        var data = [b3ContactData](repeating: b3ContactData(), count: max(Int(capacity), 1))
        let count = data.withUnsafeMutableBufferPointer { b3Body_GetContactData(bodyId, $0.baseAddress!, capacity) }
        return Array(data[0 ..< Int(count)])
    }

    static func computeAABB(_ bodyId: b3BodyId) -> b3AABB { b3Body_ComputeAABB(bodyId) }
    static func getMinExtent(_ bodyId: b3BodyId) -> Float { b3Body_GetMinExtent(bodyId) }
    static func getMaxExtent(_ bodyId: b3BodyId) -> b3Vec3 { b3Body_GetMaxExtent(bodyId) }
    static func getMaxExtentOrigin(_ bodyId: b3BodyId) -> b3Vec3 { b3Body_GetMaxExtentOrigin(bodyId) }

    static func getClosestPoint(_ bodyId: b3BodyId, _ target: b3Vec3) -> (Float, b3Vec3) {
        var point = b3Vec3()
        let distance = b3Body_GetClosestPoint(bodyId, &point, target)
        return (distance, point)
    }

    static func castRay(
        _ bodyId: b3BodyId, _ origin: b3Pos, _ translation: b3Vec3, _ filter: b3QueryFilter, _ maxFraction: Float,
        _ bodyTransform: b3WorldTransform
    ) -> b3BodyCastResult {
        b3Body_CastRay(bodyId, origin, translation, filter, maxFraction, bodyTransform)
    }

    static func castShape(
        _ bodyId: b3BodyId, _ origin: b3Pos, _ points: [b3Vec3], _ radius: Float, _ translation: b3Vec3, _ filter: b3QueryFilter,
        _ maxFraction: Float, _ canEncroach: Bool, _ bodyTransform: b3WorldTransform
    ) -> b3BodyCastResult {
        points.withUnsafeBufferPointer { buffer in
            let proxy = b3ShapeProxy(points: buffer.baseAddress, count: Int32(buffer.count), radius: radius)
            return b3Body_CastShape(bodyId, origin, proxy, translation, filter, maxFraction, canEncroach, bodyTransform)
        }
    }

    static func overlapShape(
        _ bodyId: b3BodyId, _ origin: b3Pos, _ points: [b3Vec3], _ radius: Float, _ filter: b3QueryFilter, _ bodyTransform: b3WorldTransform
    ) -> Bool {
        points.withUnsafeBufferPointer { buffer in
            let proxy = b3ShapeProxy(points: buffer.baseAddress, count: Int32(buffer.count), radius: radius)
            return b3Body_OverlapShape(bodyId, origin, proxy, filter, bodyTransform)
        }
    }

    static func collideMover(
        _ bodyId: b3BodyId, _ capacity: Int32, _ origin: b3Pos, _ mover: b3Capsule, _ filter: b3QueryFilter, _ bodyTransform: b3WorldTransform
    ) -> [b3BodyPlaneResult] {
        var planes = [b3BodyPlaneResult](repeating: b3BodyPlaneResult(), count: max(Int(capacity), 1))
        let count = planes.withUnsafeMutableBufferPointer {
            b3Body_CollideMover(bodyId, $0.baseAddress!, capacity, origin, mover, filter, bodyTransform)
        }
        return Array(planes[0 ..< Int(count)])
    }

    static func timeOfImpactMover(
        _ bodyId: b3BodyId, _ origin: b3Pos, _ mover: b3Capsule, _ moverTranslation: b3Vec3, _ filter: b3QueryFilter,
        _ bodyTransform1: b3WorldTransform, _ bodyTransform2: b3WorldTransform
    ) -> b3BodyTOIResult {
        b3Body_TimeOfImpactMover(bodyId, origin, mover, moverTranslation, filter, bodyTransform1, bodyTransform2)
    }

    static func internalState(_ bodyId: b3BodyId) -> [UInt8] {
        let world = b3_worlds + Int(bodyId.world0)
        let index = bodyId.index1 - 1
        guard index >= 0, index < world.pointee.bodies.count else {
            return []
        }
        let body = world.pointee.bodies.data! + Int(index)
        var result = bytes(body.pointee)
        if body.pointee.setIndex != B3_NULL_INDEX {
            result += bytes(b3GetBodySim(world, body).pointee)
        }
        if body.pointee.setIndex == b3_awakeSet, let state = b3GetBodyState(world, body) {
            result += bytes(state.pointee)
        }
        return result
    }
}

// MARK: Recording

/// What a scenario saw, in order: a label and the bytes of a value.
final class BodyRecord {
    var entries: [(String, [UInt8])] = []

    /// The world the scenario runs in. Ids are recorded without their world
    /// index, which depends on what other tests have created, but checked
    /// to name this world.
    var worldId = b3WorldId()

    /// Box hulls the world's shapes point to, freed after the world.
    var hulls: [UnsafeMutablePointer<b3BoxHull>] = []

    func add<T>(_ label: String, _ value: T) {
        entries.append((label, bytes(value)))
    }

    /// Bytes recorded as they are, such as a name or a body's internals.
    func add(_ label: String, _ value: [UInt8]) {
        entries.append((label, value))
    }

    func add(_ label: String, _ id: b3BodyId) {
        #expect(id.index1 == 0 || id.world0 == worldId.index1 - 1, "\(label): world \(id.world0)")
        entries.append((label, bytes(id.index1) + bytes(id.generation)))
    }

    func add(_ label: String, _ id: b3ShapeId) {
        #expect(id.index1 == 0 || id.world0 == worldId.index1 - 1, "\(label): world \(id.world0)")
        entries.append((label, bytes(id.index1) + bytes(id.generation)))
    }

    func add(_ label: String, _ id: b3JointId) {
        #expect(id.index1 == 0 || id.world0 == worldId.index1 - 1, "\(label): world \(id.world0)")
        entries.append((label, bytes(id.index1) + bytes(id.generation)))
    }

    func add(_ label: String, _ id: b3WorldId) {
        entries.append((label, bytes(id.index1 == worldId.index1) + bytes(id.generation == worldId.generation)))
    }

    func add(_ label: String, _ counters: b3Counters) {
        add(label + ".bodyCount", counters.bodyCount)
        add(label + ".shapeCount", counters.shapeCount)
        add(label + ".contactCount", counters.contactCount)
        add(label + ".jointCount", counters.jointCount)
        add(label + ".islandCount", counters.islandCount)
    }

    func add(_ label: String, _ result: b3BodyCastResult) {
        add(label + ".shapeId", result.shapeId)
        add(label + ".point", result.point)
        add(label + ".normal", result.normal)
        add(label + ".fraction", result.fraction)
        add(label + ".triangleIndex", result.triangleIndex)
        add(label + ".userMaterialId", result.userMaterialId)
        add(label + ".iterations", result.iterations)
        add(label + ".hit", result.hit)
    }

    func add(_ label: String, _ result: b3BodyTOIResult) {
        add(label + ".point", result.point)
        add(label + ".normal", result.normal)
        add(label + ".fraction", result.fraction)
        add(label + ".shapeId", result.shapeId)
    }

    func add(_ label: String, _ result: b3BodyPlaneResult) {
        add(label + ".shapeId", result.shapeId)
        add(label + ".plane", result.result.plane)
        add(label + ".point", result.result.point)
        add(label + ".triangleIndex", result.result.triangleIndex)
        add(label + ".childIndex", result.result.childIndex)
        add(label + ".materialIndex", result.result.materialIndex)
    }

    /// A box hull that lives until the scenario's world is gone.
    func boxHull(_ hx: Float, _ hy: Float, _ hz: Float, _ offset: b3Vec3) -> UnsafePointer<b3HullData> {
        let hull = UnsafeMutablePointer<b3BoxHull>.allocate(capacity: 1)
        hull.initialize(to: b3MakeOffsetBoxHull(hx, hy, hz, offset))
        hulls.append(hull)
        return UnsafeRawPointer(hull).assumingMemoryBound(to: b3HullData.self)
    }

    /// Destroys the world, then frees the hulls.
    func destroyWorld<API: BodyAPI>(_ api: API.Type) {
        api.destroyWorld(worldId)
        for hull in hulls {
            hull.deinitialize(count: 1)
            hull.deallocate()
        }
        hulls = []
    }
}

/// Expects a scenario's records from both libraries to be the same.
func expectBodySameAsBox3D(_ ours: BodyRecord, _ theirs: BodyRecord, sourceLocation: SourceLocation = #_sourceLocation) {
    #expect(ours.entries.count == theirs.entries.count, "\(ours.entries.count) entries, Box3D's \(theirs.entries.count)", sourceLocation: sourceLocation)
    var differences: [String] = []
    for (a, b) in zip(ours.entries, theirs.entries) {
        if a.0 != b.0 {
            differences.append("order: \(a.0) vs \(b.0)")
            break
        }
        if a.1 != b.1 {
            differences.append("\(a.0): \(a.1) vs Box3D's \(b.1)")
        }
    }
    #expect(differences.isEmpty, "\(differences.count) differ: \(differences.prefix(12).joined(separator: "; "))", sourceLocation: sourceLocation)
}

/// Every getter of a body, and its internal state.
func recordBody<API: BodyAPI>(
    _ api: API.Type, _ r: BodyRecord, _ label: String, _ bodyId: b3BodyId, probe: b3Vec3 = b3Vec3(x: 0.75, y: -1.25, z: 0.5)
) {
    let l = label + "."
    r.add(l + "isValid", api.isValid(bodyId))
    guard api.isValid(bodyId) else { return }
    r.add(l + "type", api.getType(bodyId))
    r.add(l + "name", api.getName(bodyId))
    r.add(l + "position", api.getPosition(bodyId))
    r.add(l + "rotation", api.getRotation(bodyId))
    r.add(l + "transform", api.getTransform(bodyId))
    r.add(l + "localPoint", api.getLocalPoint(bodyId, probe))
    r.add(l + "worldPoint", api.getWorldPoint(bodyId, probe))
    r.add(l + "localVector", api.getLocalVector(bodyId, probe))
    r.add(l + "worldVector", api.getWorldVector(bodyId, probe))
    r.add(l + "linearVelocity", api.getLinearVelocity(bodyId))
    r.add(l + "angularVelocity", api.getAngularVelocity(bodyId))
    r.add(l + "localPointVelocity", api.getLocalPointVelocity(bodyId, probe))
    r.add(l + "worldPointVelocity", api.getWorldPointVelocity(bodyId, probe))
    r.add(l + "mass", api.getMass(bodyId))
    r.add(l + "inverseMass", api.getInverseMass(bodyId))
    r.add(l + "localRotationalInertia", api.getLocalRotationalInertia(bodyId))
    r.add(l + "worldInverseRotationalInertia", api.getWorldInverseRotationalInertia(bodyId))
    r.add(l + "localCenter", api.getLocalCenter(bodyId))
    r.add(l + "worldCenter", api.getWorldCenter(bodyId))
    r.add(l + "massData", api.getMassData(bodyId))
    r.add(l + "linearDamping", api.getLinearDamping(bodyId))
    r.add(l + "angularDamping", api.getAngularDamping(bodyId))
    r.add(l + "gravityScale", api.getGravityScale(bodyId))
    r.add(l + "isAwake", api.isAwake(bodyId))
    r.add(l + "isEnabled", api.isEnabled(bodyId))
    r.add(l + "isSleepEnabled", api.isSleepEnabled(bodyId))
    r.add(l + "sleepThreshold", api.getSleepThreshold(bodyId))
    r.add(l + "safetyFactor", api.getSafetyFactor(bodyId))
    r.add(l + "isFixedRotation", api.isFixedRotation(bodyId))
    r.add(l + "isBullet", api.isBullet(bodyId))
    r.add(l + "isFastRotationAllowed", api.isFastRotationAllowed(bodyId))
    r.add(l + "isContactRecyclingEnabled", api.isContactRecyclingEnabled(bodyId))
    r.add(l + "world", api.getWorld(bodyId))
    r.add(l + "shapeCount", api.getShapeCount(bodyId))
    for (i, shape) in api.getShapes(bodyId, 16).enumerated() {
        r.add(l + "shapes[\(i)]", shape)
    }
    r.add(l + "shapes(capacity 1).count", api.getShapes(bodyId, 1).count)
    r.add(l + "jointCount", api.getJointCount(bodyId))
    for (i, joint) in api.getJoints(bodyId, 16).enumerated() {
        r.add(l + "joints[\(i)]", joint)
    }
    r.add(l + "joints(capacity 1).count", api.getJoints(bodyId, 1).count)
    r.add(l + "contactCapacity", api.getContactCapacity(bodyId))
    r.add(l + "contactData.count", api.getContactData(bodyId, 16).count)
    r.add(l + "aabb", api.computeAABB(bodyId))
    r.add(l + "minExtent", api.getMinExtent(bodyId))
    r.add(l + "maxExtent", api.getMaxExtent(bodyId))
    r.add(l + "maxExtentOrigin", api.getMaxExtentOrigin(bodyId))
    r.add(l + "internal", api.internalState(bodyId))
}

func recordBodyWorld<API: BodyAPI>(_ api: API.Type, _ r: BodyRecord, _ label: String) {
    r.add(label + ".counters", api.counters(r.worldId))
    r.add(label + ".awakeBodyCount", api.awakeBodyCount(r.worldId))
}

// MARK: Scenarios

/// A C string that lives as long as the program.
func bodyTestCString(_ string: StaticString) -> UnsafePointer<CChar> {
    UnsafeRawPointer(string.utf8Start).assumingMemoryBound(to: CChar.self)
}

/// A body definition with Box3D's defaults and the given changes.
func makeBodyDef(
    _ type: b3BodyType, at position: b3Vec3 = b3Vec3(), rotation: b3Quat = b3Quat_identity, _ change: (inout b3BodyDef) -> Void = { _ in }
) -> b3BodyDef {
    var def = b3DefaultBodyDef()
    def.type = type
    def.position = position
    def.rotation = rotation
    change(&def)
    return def
}

func makeShapeDef(density: Float = 1) -> b3ShapeDef {
    var def = b3DefaultShapeDef()
    def.density = density
    return def
}

/// A symmetric positive definite rotational inertia.
func randomInertia(_ random: inout Random) -> b3Matrix3 {
    let m = random.mat3(-1 ... 1)
    let d = random.float(0.1 ... 1)
    var a = b3MulMM(m, b3Transpose(m))
    a.cx.x += d
    a.cy.y += d
    a.cz.z += d
    return a
}

/// One to three random shapes of each kind on a body.
func addRandomShapes<API: BodyAPI>(_ api: API.Type, _ r: BodyRecord, _ label: String, _ id: b3BodyId, _ count: Int, _ random: inout Random) -> [b3ShapeId] {
    var shapes: [b3ShapeId] = []
    for j in 0 ..< count {
        let density: Float = random.int(0 ... 4) == 0 ? 0 : random.float(0.1 ... 5)
        let shape: b3ShapeId
        switch random.int(0 ... 2) {
        case 0:
            shape = api.createSphere(id, makeShapeDef(density: density), b3Sphere(center: random.vec3(-1 ... 1), radius: random.float(0.1 ... 1.5)))
        case 1:
            let capsule = b3Capsule(center1: random.vec3(-1 ... 1), center2: random.vec3(-1 ... 1), radius: random.float(0.1 ... 1))
            shape = api.createCapsule(id, makeShapeDef(density: density), capsule)
        default:
            let hull = r.boxHull(random.float(0.1 ... 2), random.float(0.1 ... 2), random.float(0.1 ... 2), random.vec3(-1 ... 1))
            shape = api.createHull(id, makeShapeDef(density: density), hull)
        }
        r.add("\(label) shape[\(j)]", shape)
        shapes.append(shape)
    }
    return shapes
}

/// Creates, destroys and recreates bodies of each kind: ids, generations,
/// validity and the world's counts.
func bodyLifecycleScenario<API: BodyAPI>(_ api: API.Type) -> BodyRecord {
    let r = BodyRecord()
    r.worldId = api.createWorld(gravity: b3Vec3(x: 0, y: -10, z: 0))
    recordBodyWorld(api, r, "empty")

    var bodies: [b3BodyId] = []
    let kinds: [(b3BodyType, Bool, Bool)] = [
        // type, awake, enabled
        (b3_staticBody, true, true), (b3_kinematicBody, true, true), (b3_dynamicBody, true, true),
        (b3_dynamicBody, false, true), (b3_kinematicBody, false, true), (b3_dynamicBody, true, false),
        (b3_staticBody, true, false), (b3_dynamicBody, false, true),
    ]
    for (i, (type, awake, enabled)) in kinds.enumerated() {
        let def = makeBodyDef(type, at: b3Vec3(x: Float(i), y: 2 * Float(i), z: -Float(i)), rotation: b3MakeQuatFromAxisAngle(b3Vec3(x: 0, y: 0, z: 1), 0.3 * Float(i))) {
            $0.isAwake = awake
            $0.isEnabled = enabled
            $0.linearVelocity = b3Vec3(x: 1, y: -2, z: 0.5)
            $0.angularVelocity = b3Vec3(x: 0.5, y: 0, z: -0.25)
            $0.name = [bodyTestCString("a body with a long name, longer than any fixed buffer"), bodyTestCString("short"), nil][i % 3]
        }
        let id = api.createBody(r.worldId, def)
        bodies.append(id)
        r.add("create[\(i)]", id)
        recordBody(api, r, "body[\(i)]", id)
        recordBodyWorld(api, r, "after create[\(i)]")
    }

    // Destroy every other one, then reuse the slots: the generation advances.
    for i in stride(from: 0, to: bodies.count, by: 2) {
        api.destroyBody(bodies[i])
        r.add("destroyed[\(i)].isValid", api.isValid(bodies[i]))
        recordBodyWorld(api, r, "after destroy[\(i)]")
    }
    for i in 0 ..< 6 {
        let id = api.createBody(r.worldId, makeBodyDef(b3_dynamicBody, at: b3Vec3(x: -Float(i), y: 1, z: 0)))
        r.add("recreate[\(i)]", id)
        recordBody(api, r, "recreated[\(i)]", id)
    }
    recordBodyWorld(api, r, "end")
    for i in stride(from: 0, to: bodies.count, by: 2) {
        r.add("stale[\(i)].isValid", api.isValid(bodies[i]))
    }
    r.destroyWorld(api)
    return r
}

/// Seeded random bodies with random shapes, every getter, and point and
/// vector conversions at random points.
func bodyGettersScenario<API: BodyAPI>(_ api: API.Type, seed: UInt64) -> BodyRecord {
    let r = BodyRecord()
    r.worldId = api.createWorld(gravity: b3Vec3(x: 0, y: -10, z: 0))
    var random = Random(seed: seed)

    for i in 0 ..< 12 {
        let type = [b3_staticBody, b3_kinematicBody, b3_dynamicBody][random.int(0 ... 2)]
        let def = makeBodyDef(type, at: random.vec3(-50 ... 50), rotation: random.quat()) {
            $0.linearVelocity = random.vec3(-5 ... 5)
            $0.angularVelocity = random.vec3(-2 ... 2)
            $0.linearDamping = random.float(0 ... 1)
            $0.angularDamping = random.float(0 ... 1)
            $0.gravityScale = random.float(-1 ... 2)
            $0.sleepThreshold = random.float(0 ... 0.2)
            $0.safetyFactor = random.float(0 ... 1)
            $0.isBullet = random.int(0 ... 3) == 0
            $0.enableSleep = random.int(0 ... 4) != 0
            $0.isAwake = random.int(0 ... 4) != 0
            $0.isEnabled = random.int(0 ... 5) != 0
            $0.fixedRotation = random.int(0 ... 4) == 0
            $0.allowFastRotation = random.bool()
            $0.enableContactRecycling = random.bool()
        }
        let id = api.createBody(r.worldId, def)
        r.add("create[\(i)]", id)
        _ = addRandomShapes(api, r, "body[\(i)]", id, random.int(0 ... 4), &random)
        for k in 0 ..< 3 {
            recordBody(api, r, "body[\(i)] probe \(k)", id, probe: random.vec3(-100 ... 100))
        }
    }
    recordBodyWorld(api, r, "end")
    r.destroyWorld(api)
    return r
}

/// Every setter, each followed by the getters.
func bodySettersScenario<API: BodyAPI>(_ api: API.Type) -> BodyRecord {
    let r = BodyRecord()
    r.worldId = api.createWorld(gravity: b3Vec3(x: 0, y: -10, z: 0))
    var random = Random(seed: 13)

    let types = [b3_staticBody, b3_kinematicBody, b3_dynamicBody, b3_dynamicBody]
    // A fixed address in both runs: the bodies' internal bytes hold it.
    let userData = UnsafeMutableRawPointer(bitPattern: 0x1000)!
    do {
        for (i, type) in types.enumerated() {
            let id = api.createBody(r.worldId, makeBodyDef(type, at: random.vec3(-10 ... 10)) { $0.isAwake = i != 3 })
            r.add("box[\(i)]", api.createHull(id, makeShapeDef(), r.boxHull(0.5, 0.25, 0.75, b3Vec3())))
            let b = "body[\(i)]"

            api.setTransform(id, random.vec3(-20 ... 20), random.quat())
            recordBody(api, r, b + " transform", id)
            api.setLinearVelocity(id, random.vec3(-3 ... 3))
            api.setAngularVelocity(id, random.vec3(-3 ... 3))
            recordBody(api, r, b + " velocity", id)
            api.setLinearVelocity(id, b3Vec3())
            api.setAngularVelocity(id, b3Vec3())
            recordBody(api, r, b + " zero velocity", id)

            let target = b3WorldTransform(p: random.vec3(-20 ... 20), q: random.quat())
            api.setTargetTransform(id, target, 1.0 / 60.0, false)
            recordBody(api, r, b + " target no wake", id)
            api.setTargetTransform(id, target, 1.0 / 60.0, true)
            recordBody(api, r, b + " target", id)
            api.setTargetTransform(id, target, 0, true)
            recordBody(api, r, b + " target zero step", id)

            api.setLinearDamping(id, 0.25)
            api.setAngularDamping(id, 0.75)
            api.setGravityScale(id, -0.5)
            api.setSleepThreshold(id, 0.125)
            api.setSafetyFactor(id, 0.3)
            api.setBullet(id, true)
            api.allowFastRotation(id, true)
            api.enableContactRecycling(id, false)
            api.enableHitEvents(id, true)
            api.setName(id, "body number \(i)")
            api.setUserData(id, userData + i)
            r.add(b + " userData", api.getUserData(id) == userData + i)
            recordBody(api, r, b + " settings", id)

            api.setName(id, "b\(i)")
            api.setBullet(id, false)
            api.allowFastRotation(id, false)
            api.enableContactRecycling(id, true)
            api.enableHitEvents(id, false)
            recordBody(api, r, b + " short name", id)
            api.setName(id, nil)
            api.setUserData(id, nil)
            r.add(b + " no userData", api.getUserData(id) == nil)
            recordBody(api, r, b + " no name", id)

            api.setFixedRotation(id, true)
            recordBody(api, r, b + " fixed rotation", id)
            api.setFixedRotation(id, true)
            recordBody(api, r, b + " fixed rotation again", id)
            api.setFixedRotation(id, false)
            recordBody(api, r, b + " free rotation", id)
        }
    }
    recordBodyWorld(api, r, "end")
    r.destroyWorld(api)
    return r
}

/// Mass from shapes, overridden mass data, fixed rotation and the extents.
func bodyMassScenario<API: BodyAPI>(_ api: API.Type, seed: UInt64) -> BodyRecord {
    let r = BodyRecord()
    r.worldId = api.createWorld(gravity: b3Vec3(x: 0, y: -10, z: 0))
    var random = Random(seed: seed)

    for i in 0 ..< 10 {
        let type = i % 5 == 4 ? b3_kinematicBody : b3_dynamicBody
        let id = api.createBody(r.worldId, makeBodyDef(type, at: random.vec3(-5 ... 5), rotation: random.quat()) {
            $0.angularVelocity = random.vec3(-2 ... 2)
            $0.linearVelocity = random.vec3(-2 ... 2)
        })
        var shapes: [b3ShapeId] = []
        for j in 0 ... i % 5 {
            shapes += addRandomShapes(api, r, "body[\(i)] \(j)", id, 1, &random)
            recordBody(api, r, "body[\(i)] shape \(j)", id)
        }

        api.setMassData(id, b3MassData(mass: random.float(0.5 ... 10), center: random.vec3(-1 ... 1), inertia: randomInertia(&random)))
        recordBody(api, r, "body[\(i)] mass data", id)
        api.setMassData(id, b3MassData(mass: 0, center: random.vec3(-1 ... 1), inertia: b3Mat3_zero))
        recordBody(api, r, "body[\(i)] zero mass data", id)
        api.applyMassFromShapes(id)
        recordBody(api, r, "body[\(i)] from shapes", id)

        api.setFixedRotation(id, true)
        recordBody(api, r, "body[\(i)] fixed rotation", id)
        api.setMassData(id, b3MassData(mass: 2, center: b3Vec3(x: 0.5, y: 0, z: -0.25), inertia: randomInertia(&random)))
        recordBody(api, r, "body[\(i)] fixed rotation mass data", id)
        api.setFixedRotation(id, false)
        recordBody(api, r, "body[\(i)] free rotation", id)

        api.destroyShape(shapes[0], true)
        recordBody(api, r, "body[\(i)] destroyed shape", id)
        if shapes.count > 1 {
            api.destroyShape(shapes[1], false)
            recordBody(api, r, "body[\(i)] destroyed shape no update", id)
            api.applyMassFromShapes(id)
            recordBody(api, r, "body[\(i)] updated", id)
        }
        recordBodyWorld(api, r, "body[\(i)]")
    }
    r.destroyWorld(api)
    return r
}

/// Forces, impulses and the velocities they leave, including the speed
/// limit, on awake, sleeping, disabled, kinematic and static bodies.
func bodyImpulseScenario<API: BodyAPI>(_ api: API.Type) -> BodyRecord {
    let r = BodyRecord()
    r.worldId = api.createWorld(gravity: b3Vec3(x: 0, y: -10, z: 0))
    var random = Random(seed: 34)

    let setups: [(b3BodyType, Bool, Bool, Bool)] = [
        // type, awake, enabled, fixed rotation
        (b3_dynamicBody, true, true, false), (b3_dynamicBody, false, true, false), (b3_dynamicBody, true, false, false),
        (b3_kinematicBody, true, true, false), (b3_staticBody, true, true, false), (b3_dynamicBody, false, true, false),
        (b3_dynamicBody, true, true, true),
    ]
    for (i, (type, awake, enabled, fixedRotation)) in setups.enumerated() {
        let id = api.createBody(r.worldId, makeBodyDef(type, at: random.vec3(-5 ... 5), rotation: random.quat()) {
            $0.isAwake = awake
            $0.isEnabled = enabled
            $0.fixedRotation = fixedRotation
        })
        _ = api.createHull(id, makeShapeDef(density: 2), r.boxHull(1, 0.5, 0.75, b3Vec3(x: 0.25, y: -0.1, z: 0.3)))
        let b = "body[\(i)]"
        let wake = i != 5

        for k in 0 ..< 3 {
            api.applyForce(id, random.vec3(-10 ... 10), random.vec3(-5 ... 5), wake)
            api.applyForceToCenter(id, random.vec3(-10 ... 10), wake)
            api.applyTorque(id, random.vec3(-10 ... 10), wake)
            recordBody(api, r, b + " force \(k)", id)
            api.applyLinearImpulse(id, random.vec3(-10 ... 10), random.vec3(-5 ... 5), wake)
            recordBody(api, r, b + " impulse \(k)", id)
            api.applyLinearImpulseToCenter(id, random.vec3(-10 ... 10), wake)
            recordBody(api, r, b + " center impulse \(k)", id)
            api.applyAngularImpulse(id, random.vec3(-10 ... 10), wake)
            recordBody(api, r, b + " angular impulse \(k)", id)
        }

        // Past the speed limit
        api.applyLinearImpulse(id, b3Vec3(x: 1.0e5, y: -3.0e5, z: 2.0e5), b3Vec3(x: 1, y: 1, z: 1), true)
        recordBody(api, r, b + " limited", id)
        api.applyLinearImpulseToCenter(id, b3Vec3(x: -7.0e5, y: 2.0e5, z: 1.0e5), true)
        recordBody(api, r, b + " center limited", id)
        recordBodyWorld(api, r, b)
    }
    r.destroyWorld(api)
    return r
}

/// Two bodies joined by a distance joint, a third alone.
func bodyTestJoinedBodies<API: BodyAPI>(
    _ api: API.Type, _ r: BodyRecord, _ typeA: b3BodyType, _ typeB: b3BodyType
) -> (b3BodyId, b3BodyId, b3BodyId, b3JointId) {
    let a = api.createBody(r.worldId, makeBodyDef(typeA, at: b3Vec3(x: -2, y: 0, z: 0)))
    let b = api.createBody(r.worldId, makeBodyDef(typeB, at: b3Vec3(x: 2, y: 0.5, z: 0.25), rotation: b3MakeQuatFromAxisAngle(b3Vec3(x: 0, y: 1, z: 0), 0.4)))
    let c = api.createBody(r.worldId, makeBodyDef(b3_dynamicBody, at: b3Vec3(x: 0, y: 5, z: 0)))
    _ = api.createHull(a, makeShapeDef(), r.boxHull(0.5, 0.5, 0.5, b3Vec3()))
    _ = api.createSphere(b, makeShapeDef(density: 3), b3Sphere(center: b3Vec3(x: 0.1, y: 0, z: 0), radius: 0.4))
    _ = api.createCapsule(c, makeShapeDef(), b3Capsule(center1: b3Vec3(x: -1, y: 0, z: 0), center2: b3Vec3(x: 1, y: 0, z: 0), radius: 0.2))
    var def = b3DefaultDistanceJointDef()
    def.base.bodyIdA = a
    def.base.bodyIdB = b
    def.length = 4
    let joint = api.createDistanceJoint(r.worldId, def)
    r.add("joint", joint)
    return (a, b, c, joint)
}

/// Every change of type, with and without a joint, and the shape and joint
/// lists.
func bodySetTypeScenario<API: BodyAPI>(_ api: API.Type) -> BodyRecord {
    let r = BodyRecord()
    r.worldId = api.createWorld(gravity: b3Vec3(x: 0, y: -10, z: 0))
    let types = [b3_staticBody, b3_kinematicBody, b3_dynamicBody]

    for (i, typeA) in types.enumerated() {
        for (j, typeB) in types.enumerated() {
            let (a, b, c, joint) = bodyTestJoinedBodies(api, r, typeA, typeB)
            for (k, type) in (types + types.reversed()).enumerated() {
                api.setType(a, type)
                let label = "pair \(i)\(j) a -> \(k)"
                recordBody(api, r, label + " a", a)
                recordBody(api, r, label + " b", b)
                recordBodyWorld(api, r, label)
                api.setType(c, type)
                recordBody(api, r, label + " c", c)
            }
            // A sleeping body changing type
            api.setType(c, b3_dynamicBody)
            api.setAwake(c, false)
            api.setType(c, b3_kinematicBody)
            recordBody(api, r, "pair \(i)\(j) sleeping c", c)
            // A disabled body changing type
            api.disable(b)
            api.setType(b, b3_dynamicBody)
            recordBody(api, r, "pair \(i)\(j) disabled b", b)
            api.enable(b)
            recordBody(api, r, "pair \(i)\(j) enabled b", b)
            recordBodyWorld(api, r, "pair \(i)\(j)")

            api.destroyJoint(joint, true)
            recordBody(api, r, "pair \(i)\(j) unjoined a", a)
            api.destroyBody(a)
            api.destroyBody(b)
            api.destroyBody(c)
            recordBodyWorld(api, r, "pair \(i)\(j) destroyed")
        }
    }
    r.destroyWorld(api)
    return r
}

/// Disabling and enabling bodies, joined and not, in either order.
func bodyEnableScenario<API: BodyAPI>(_ api: API.Type) -> BodyRecord {
    let r = BodyRecord()
    r.worldId = api.createWorld(gravity: b3Vec3(x: 0, y: -10, z: 0))
    let types = [b3_staticBody, b3_kinematicBody, b3_dynamicBody]

    for (i, typeA) in types.enumerated() {
        let (a, b, c, _) = bodyTestJoinedBodies(api, r, typeA, b3_dynamicBody)
        let order: [(String, b3BodyId, Bool)] = [
            ("a off", a, false), ("b off", b, false), ("a on", a, true), ("b on", b, true),
            ("b off", b, false), ("a off", a, false), ("b on", b, true), ("a on", a, true),
            ("c off", c, false), ("c off again", c, false), ("c on", c, true), ("c on again", c, true),
        ]
        for (k, (name, id, on)) in order.enumerated() {
            if on { api.enable(id) } else { api.disable(id) }
            let label = "set \(i) step \(k) \(name)"
            recordBody(api, r, label + " a", a)
            recordBody(api, r, label + " b", b)
            recordBody(api, r, label + " c", c)
            recordBodyWorld(api, r, label)
        }
        // Destroying a disabled body takes its joint
        api.disable(a)
        api.destroyBody(a)
        recordBody(api, r, "set \(i) destroyed a, b", b)
        recordBodyWorld(api, r, "set \(i) destroyed a")
        api.destroyBody(b)
        api.destroyBody(c)
    }
    r.destroyWorld(api)
    return r
}

/// Sleeping and waking, alone and through a joint.
func bodySleepScenario<API: BodyAPI>(_ api: API.Type) -> BodyRecord {
    let r = BodyRecord()
    r.worldId = api.createWorld(gravity: b3Vec3(x: 0, y: -10, z: 0))

    let (a, b, c, joint) = bodyTestJoinedBodies(api, r, b3_dynamicBody, b3_dynamicBody)
    let steps: [(String, () -> Void)] = [
        ("a sleeps", { api.setAwake(a, false) }),
        ("c sleeps", { api.setAwake(c, false) }),
        ("b wakes", { api.setAwake(b, true) }),
        ("c wakes by velocity", { api.setLinearVelocity(c, b3Vec3(x: 1, y: 0, z: 0)) }),
        ("c sleeps", { api.setAwake(c, false) }),
        ("c wakes by angular velocity", { api.setAngularVelocity(c, b3Vec3(x: 0, y: 2, z: 0)) }),
        ("a sleeps", { api.setAwake(a, false) }),
        ("a impulse without wake", { api.applyLinearImpulseToCenter(a, b3Vec3(x: 3, y: 0, z: 0), false) }),
        ("a impulse with wake", { api.applyLinearImpulseToCenter(a, b3Vec3(x: 3, y: 0, z: 0), true) }),
        ("a no sleeping", { api.enableSleep(a, false) }),
        ("a sleeps", { api.setAwake(a, false) }),
        ("a sleeping", { api.enableSleep(a, true) }),
        ("a sleeps", { api.setAwake(a, false) }),
        ("c sleeps", { api.setAwake(c, false) }),
        ("c force without wake", { api.applyForceToCenter(c, b3Vec3(x: 1, y: 1, z: 1), false) }),
        ("c torque with wake", { api.applyTorque(c, b3Vec3(x: 1, y: 1, z: 1), true) }),
        ("joint destroyed", { api.destroyJoint(joint, false) }),
        ("b sleeps alone", { api.setAwake(b, false) }),
        ("a still awake?", {}),
        ("b slow target", { api.setTargetTransform(b, api.getTransform(b), 1.0 / 60.0, true) }),
        ("b fast target", { api.setTargetTransform(b, b3WorldTransform(p: b3Vec3(x: 9, y: 9, z: 9), q: b3Quat_identity), 1.0 / 60.0, true) }),
        ("b sleeps", { api.setAwake(b, false) }),
        ("b destroyed asleep", { api.destroyBody(b) }),
    ]
    for (k, (name, step)) in steps.enumerated() {
        step()
        let label = "step \(k) \(name)"
        recordBody(api, r, label + " a", a)
        recordBody(api, r, label + " b", b)
        recordBody(api, r, label + " c", c)
        recordBodyWorld(api, r, label)
    }
    r.destroyWorld(api)
    return r
}

/// The body queries at random: closest point, ray and shape casts,
/// overlaps, mover planes and mover time of impact, with filters that pass
/// and that don't, at the body's transform and at others.
func bodyQueriesScenario<API: BodyAPI>(_ api: API.Type, seed: UInt64) -> BodyRecord {
    let r = BodyRecord()
    r.worldId = api.createWorld(gravity: b3Vec3(x: 0, y: -10, z: 0))
    var random = Random(seed: seed)

    for i in 0 ..< 8 {
        let type = [b3_staticBody, b3_kinematicBody, b3_dynamicBody][random.int(0 ... 2)]
        let id = api.createBody(r.worldId, makeBodyDef(type, at: random.vec3(-3 ... 3), rotation: random.quat()) {
            $0.isEnabled = i != 5
        })
        _ = addRandomShapes(api, r, "body[\(i)]", id, random.int(0 ... 4), &random)
        let b = "body[\(i)]"

        for k in 0 ..< 6 {
            let q = "\(b) query \(k)"
            var filter = b3DefaultQueryFilter()
            if random.int(0 ... 5) == 0 {
                filter.maskBits = 0
            }
            let transform = random.bool() ? api.getTransform(id) : b3WorldTransform(p: random.vec3(-3 ... 3), q: random.quat())
            // Near the body, half the time aimed at it
            let origin = b3Add(transform.p, random.vec3(-4 ... 4))
            let near = b3Add(transform.p, random.vec3(-1.5 ... 1.5))
            let aimed = b3Add(b3MulSV(2, b3Sub(transform.p, origin)), random.vec3(-1 ... 1))

            let (distance, point) = api.getClosestPoint(id, b3Add(transform.p, random.vec3(-4 ... 4)))
            r.add(q + " closest distance", distance)
            r.add(q + " closest point", point)

            r.add(q + " ray", api.castRay(id, origin, random.bool() ? aimed : random.vec3(-12 ... 12), filter, random.float(0.2 ... 1), transform))

            var points: [b3Vec3] = []
            for _ in 0 ..< random.int(1 ... 4) {
                points.append(random.vec3(-0.5 ... 0.5))
            }
            let radius = random.float(0 ... 0.3)
            r.add(q + " cast", api.castShape(id, origin, points, radius, random.bool() ? aimed : random.vec3(-12 ... 12), filter, random.float(0.2 ... 1), random.bool(), transform))
            r.add(q + " overlap", api.overlapShape(id, near, points, radius, filter, transform))

            let mover = b3Capsule(center1: random.vec3(-0.5 ... 0.5), center2: random.vec3(-0.5 ... 0.5), radius: random.float(0.1 ... 0.6))
            let planes = api.collideMover(id, Int32(random.int(0 ... 8)), near, mover, filter, transform)
            r.add(q + " planes", planes.count)
            for (p, plane) in planes.enumerated() {
                r.add(q + " plane[\(p)]", plane)
            }

            let transform2 = b3WorldTransform(p: b3Add(transform.p, random.vec3(-1 ... 1)), q: random.quat())
            r.add(q + " toi", api.timeOfImpactMover(id, origin, mover, random.bool() ? aimed : random.vec3(-8 ... 8), filter, transform, transform2))
        }
    }
    r.destroyWorld(api)
    return r
}

// MARK: Tests

/// The body API against Box3D's. The scenarios share the world arrays of
/// both libraries, so they run one at a time.
extension WorldSuites {

@Suite struct BodyIntegrationTests {

    @Test() func lifecycleIsBox3Ds() {
        expectBodySameAsBox3D(bodyLifecycleScenario(BodyOurs.self), bodyLifecycleScenario(BodyTheirs.self))
    }

    @Test(arguments: [7, 8, 9, 10] as [UInt64]) func gettersAreBox3Ds(seed: UInt64) {
        expectBodySameAsBox3D(bodyGettersScenario(BodyOurs.self, seed: seed), bodyGettersScenario(BodyTheirs.self, seed: seed))
    }

    @Test() func settersAreBox3Ds() {
        expectBodySameAsBox3D(bodySettersScenario(BodyOurs.self), bodySettersScenario(BodyTheirs.self))
    }

    @Test(arguments: [21, 22, 23] as [UInt64]) func massIsBox3Ds(seed: UInt64) {
        expectBodySameAsBox3D(bodyMassScenario(BodyOurs.self, seed: seed), bodyMassScenario(BodyTheirs.self, seed: seed))
    }

    @Test() func forcesAndImpulsesAreBox3Ds() {
        expectBodySameAsBox3D(bodyImpulseScenario(BodyOurs.self), bodyImpulseScenario(BodyTheirs.self))
    }

    @Test() func setTypeIsBox3Ds() {
        expectBodySameAsBox3D(bodySetTypeScenario(BodyOurs.self), bodySetTypeScenario(BodyTheirs.self))
    }

    @Test() func enableAndDisableAreBox3Ds() {
        expectBodySameAsBox3D(bodyEnableScenario(BodyOurs.self), bodyEnableScenario(BodyTheirs.self))
    }

    @Test() func sleepAndWakeAreBox3Ds() {
        expectBodySameAsBox3D(bodySleepScenario(BodyOurs.self), bodySleepScenario(BodyTheirs.self))
    }

    @Test(arguments: [41, 42, 43, 44] as [UInt64]) func queriesAreBox3Ds(seed: UInt64) {
        expectBodySameAsBox3D(bodyQueriesScenario(BodyOurs.self, seed: seed), bodyQueriesScenario(BodyTheirs.self, seed: seed))
    }
}
}

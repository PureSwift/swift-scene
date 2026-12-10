//
//  Oracle+Body.swift
//  Physics3DTests
//
//  Box3D's body API (body.c), and the world, shape and joint calls the
//  body tests need, as one protocol over Physics3D's types. The integration
//  tests (BodyTests+Integration.swift) run each scenario through
//  `BodyOurs` (Physics3D) and `BodyTheirs` (Box3D's C library) and compare
//  what the two record, bit for bit, along with each body's internal
//  b3Body, b3BodySim and b3BodyState.
//

import CBox3D
import CBox3DInternal
@testable import Physics3D


/// The body API, and what a body test needs around it.
protocol BodyAPI {
    // World
    static func createWorld(gravity: Physics3D.b3Vec3) -> Physics3D.b3WorldId
    static func destroyWorld(_ worldId: Physics3D.b3WorldId)
    static func counters(_ worldId: Physics3D.b3WorldId) -> Physics3D.b3Counters
    static func awakeBodyCount(_ worldId: Physics3D.b3WorldId) -> Int32

    // Shapes and joints
    static func createSphere(_ bodyId: Physics3D.b3BodyId, _ def: Physics3D.b3ShapeDef, _ sphere: Physics3D.b3Sphere) -> Physics3D.b3ShapeId
    static func createCapsule(_ bodyId: Physics3D.b3BodyId, _ def: Physics3D.b3ShapeDef, _ capsule: Physics3D.b3Capsule) -> Physics3D.b3ShapeId
    static func createHull(_ bodyId: Physics3D.b3BodyId, _ def: Physics3D.b3ShapeDef, _ hull: UnsafePointer<Physics3D.b3HullData>) -> Physics3D.b3ShapeId
    static func destroyShape(_ shapeId: Physics3D.b3ShapeId, _ updateBodyMass: Bool)
    static func createDistanceJoint(_ worldId: Physics3D.b3WorldId, _ def: Physics3D.b3DistanceJointDef) -> Physics3D.b3JointId
    static func destroyJoint(_ jointId: Physics3D.b3JointId, _ wakeAttached: Bool)

    // Bodies
    static func createBody(_ worldId: Physics3D.b3WorldId, _ def: Physics3D.b3BodyDef) -> Physics3D.b3BodyId
    static func destroyBody(_ bodyId: Physics3D.b3BodyId)
    static func isValid(_ bodyId: Physics3D.b3BodyId) -> Bool
    static func getType(_ bodyId: Physics3D.b3BodyId) -> Physics3D.b3BodyType
    static func setType(_ bodyId: Physics3D.b3BodyId, _ type: Physics3D.b3BodyType)
    static func setName(_ bodyId: Physics3D.b3BodyId, _ name: String?)
    static func getName(_ bodyId: Physics3D.b3BodyId) -> [UInt8]
    static func setUserData(_ bodyId: Physics3D.b3BodyId, _ userData: UnsafeMutableRawPointer?)
    static func getUserData(_ bodyId: Physics3D.b3BodyId) -> UnsafeMutableRawPointer?
    static func getPosition(_ bodyId: Physics3D.b3BodyId) -> Physics3D.b3Pos
    static func getRotation(_ bodyId: Physics3D.b3BodyId) -> Physics3D.b3Quat
    static func getTransform(_ bodyId: Physics3D.b3BodyId) -> Physics3D.b3WorldTransform
    static func setTransform(_ bodyId: Physics3D.b3BodyId, _ position: Physics3D.b3Pos, _ rotation: Physics3D.b3Quat)
    static func getLocalPoint(_ bodyId: Physics3D.b3BodyId, _ worldPoint: Physics3D.b3Pos) -> Physics3D.b3Vec3
    static func getWorldPoint(_ bodyId: Physics3D.b3BodyId, _ localPoint: Physics3D.b3Vec3) -> Physics3D.b3Pos
    static func getLocalVector(_ bodyId: Physics3D.b3BodyId, _ worldVector: Physics3D.b3Vec3) -> Physics3D.b3Vec3
    static func getWorldVector(_ bodyId: Physics3D.b3BodyId, _ localVector: Physics3D.b3Vec3) -> Physics3D.b3Vec3
    static func getLinearVelocity(_ bodyId: Physics3D.b3BodyId) -> Physics3D.b3Vec3
    static func getAngularVelocity(_ bodyId: Physics3D.b3BodyId) -> Physics3D.b3Vec3
    static func setLinearVelocity(_ bodyId: Physics3D.b3BodyId, _ v: Physics3D.b3Vec3)
    static func setAngularVelocity(_ bodyId: Physics3D.b3BodyId, _ w: Physics3D.b3Vec3)
    static func setTargetTransform(_ bodyId: Physics3D.b3BodyId, _ target: Physics3D.b3WorldTransform, _ timeStep: Float, _ wake: Bool)
    static func getLocalPointVelocity(_ bodyId: Physics3D.b3BodyId, _ localPoint: Physics3D.b3Vec3) -> Physics3D.b3Vec3
    static func getWorldPointVelocity(_ bodyId: Physics3D.b3BodyId, _ worldPoint: Physics3D.b3Pos) -> Physics3D.b3Vec3
    static func applyForce(_ bodyId: Physics3D.b3BodyId, _ force: Physics3D.b3Vec3, _ point: Physics3D.b3Pos, _ wake: Bool)
    static func applyForceToCenter(_ bodyId: Physics3D.b3BodyId, _ force: Physics3D.b3Vec3, _ wake: Bool)
    static func applyTorque(_ bodyId: Physics3D.b3BodyId, _ torque: Physics3D.b3Vec3, _ wake: Bool)
    static func applyLinearImpulse(_ bodyId: Physics3D.b3BodyId, _ impulse: Physics3D.b3Vec3, _ point: Physics3D.b3Pos, _ wake: Bool)
    static func applyLinearImpulseToCenter(_ bodyId: Physics3D.b3BodyId, _ impulse: Physics3D.b3Vec3, _ wake: Bool)
    static func applyAngularImpulse(_ bodyId: Physics3D.b3BodyId, _ impulse: Physics3D.b3Vec3, _ wake: Bool)
    static func getMass(_ bodyId: Physics3D.b3BodyId) -> Float
    static func getLocalRotationalInertia(_ bodyId: Physics3D.b3BodyId) -> Physics3D.b3Matrix3
    static func getInverseMass(_ bodyId: Physics3D.b3BodyId) -> Float
    static func getWorldInverseRotationalInertia(_ bodyId: Physics3D.b3BodyId) -> Physics3D.b3Matrix3
    static func getLocalCenter(_ bodyId: Physics3D.b3BodyId) -> Physics3D.b3Vec3
    static func getWorldCenter(_ bodyId: Physics3D.b3BodyId) -> Physics3D.b3Pos
    static func setMassData(_ bodyId: Physics3D.b3BodyId, _ massData: Physics3D.b3MassData)
    static func getMassData(_ bodyId: Physics3D.b3BodyId) -> Physics3D.b3MassData
    static func applyMassFromShapes(_ bodyId: Physics3D.b3BodyId)
    static func setLinearDamping(_ bodyId: Physics3D.b3BodyId, _ value: Float)
    static func getLinearDamping(_ bodyId: Physics3D.b3BodyId) -> Float
    static func setAngularDamping(_ bodyId: Physics3D.b3BodyId, _ value: Float)
    static func getAngularDamping(_ bodyId: Physics3D.b3BodyId) -> Float
    static func setGravityScale(_ bodyId: Physics3D.b3BodyId, _ value: Float)
    static func getGravityScale(_ bodyId: Physics3D.b3BodyId) -> Float
    static func isAwake(_ bodyId: Physics3D.b3BodyId) -> Bool
    static func setAwake(_ bodyId: Physics3D.b3BodyId, _ awake: Bool)
    static func isEnabled(_ bodyId: Physics3D.b3BodyId) -> Bool
    static func isSleepEnabled(_ bodyId: Physics3D.b3BodyId) -> Bool
    static func setSleepThreshold(_ bodyId: Physics3D.b3BodyId, _ value: Float)
    static func getSleepThreshold(_ bodyId: Physics3D.b3BodyId) -> Float
    static func setSafetyFactor(_ bodyId: Physics3D.b3BodyId, _ value: Float)
    static func getSafetyFactor(_ bodyId: Physics3D.b3BodyId) -> Float
    static func enableSleep(_ bodyId: Physics3D.b3BodyId, _ flag: Bool)
    static func disable(_ bodyId: Physics3D.b3BodyId)
    static func enable(_ bodyId: Physics3D.b3BodyId)
    static func setFixedRotation(_ bodyId: Physics3D.b3BodyId, _ flag: Bool)
    static func isFixedRotation(_ bodyId: Physics3D.b3BodyId) -> Bool
    static func setBullet(_ bodyId: Physics3D.b3BodyId, _ flag: Bool)
    static func isBullet(_ bodyId: Physics3D.b3BodyId) -> Bool
    static func allowFastRotation(_ bodyId: Physics3D.b3BodyId, _ flag: Bool)
    static func isFastRotationAllowed(_ bodyId: Physics3D.b3BodyId) -> Bool
    static func enableContactRecycling(_ bodyId: Physics3D.b3BodyId, _ flag: Bool)
    static func isContactRecyclingEnabled(_ bodyId: Physics3D.b3BodyId) -> Bool
    static func enableHitEvents(_ bodyId: Physics3D.b3BodyId, _ flag: Bool)
    static func getWorld(_ bodyId: Physics3D.b3BodyId) -> Physics3D.b3WorldId
    static func getShapeCount(_ bodyId: Physics3D.b3BodyId) -> Int32
    static func getShapes(_ bodyId: Physics3D.b3BodyId, _ capacity: Int32) -> [Physics3D.b3ShapeId]
    static func getJointCount(_ bodyId: Physics3D.b3BodyId) -> Int32
    static func getJoints(_ bodyId: Physics3D.b3BodyId, _ capacity: Int32) -> [Physics3D.b3JointId]
    static func getContactCapacity(_ bodyId: Physics3D.b3BodyId) -> Int32
    static func getContactData(_ bodyId: Physics3D.b3BodyId, _ capacity: Int32) -> [Physics3D.b3ContactData]
    static func computeAABB(_ bodyId: Physics3D.b3BodyId) -> Physics3D.b3AABB
    static func getMinExtent(_ bodyId: Physics3D.b3BodyId) -> Float
    static func getMaxExtent(_ bodyId: Physics3D.b3BodyId) -> Physics3D.b3Vec3
    static func getMaxExtentOrigin(_ bodyId: Physics3D.b3BodyId) -> Physics3D.b3Vec3

    // Queries
    static func getClosestPoint(_ bodyId: Physics3D.b3BodyId, _ target: Physics3D.b3Vec3) -> (Float, Physics3D.b3Vec3)
    static func castRay(
        _ bodyId: Physics3D.b3BodyId, _ origin: Physics3D.b3Pos, _ translation: Physics3D.b3Vec3, _ filter: Physics3D.b3QueryFilter, _ maxFraction: Float,
        _ bodyTransform: Physics3D.b3WorldTransform
    ) -> Physics3D.b3BodyCastResult
    static func castShape(
        _ bodyId: Physics3D.b3BodyId, _ origin: Physics3D.b3Pos, _ points: [Physics3D.b3Vec3], _ radius: Float, _ translation: Physics3D.b3Vec3, _ filter: Physics3D.b3QueryFilter,
        _ maxFraction: Float, _ canEncroach: Bool, _ bodyTransform: Physics3D.b3WorldTransform
    ) -> Physics3D.b3BodyCastResult
    static func overlapShape(
        _ bodyId: Physics3D.b3BodyId, _ origin: Physics3D.b3Pos, _ points: [Physics3D.b3Vec3], _ radius: Float, _ filter: Physics3D.b3QueryFilter, _ bodyTransform: Physics3D.b3WorldTransform
    ) -> Bool
    static func collideMover(
        _ bodyId: Physics3D.b3BodyId, _ capacity: Int32, _ origin: Physics3D.b3Pos, _ mover: Physics3D.b3Capsule, _ filter: Physics3D.b3QueryFilter, _ bodyTransform: Physics3D.b3WorldTransform
    ) -> [Physics3D.b3BodyPlaneResult]
    static func timeOfImpactMover(
        _ bodyId: Physics3D.b3BodyId, _ origin: Physics3D.b3Pos, _ mover: Physics3D.b3Capsule, _ moverTranslation: Physics3D.b3Vec3, _ filter: Physics3D.b3QueryFilter,
        _ bodyTransform1: Physics3D.b3WorldTransform, _ bodyTransform2: Physics3D.b3WorldTransform
    ) -> Physics3D.b3BodyTOIResult

    /// The bytes of the body's b3Body, b3BodySim and b3BodyState in the
    /// library's world, those that exist.
    static func internalState(_ bodyId: Physics3D.b3BodyId) -> [UInt8]
}

/// Box3D's C library.
enum BodyTheirs: BodyAPI {

    private static func id(_ bodyId: Physics3D.b3BodyId) -> CBox3D.b3BodyId {
        bitcast(bodyId)
    }

    // MARK: World

    static func createWorld(gravity: Physics3D.b3Vec3) -> Physics3D.b3WorldId {
        var def = CBox3D.b3DefaultWorldDef()
        def.gravity = bitcast(gravity)
        return bitcast(CBox3D.b3CreateWorld(&def))
    }

    static func destroyWorld(_ worldId: Physics3D.b3WorldId) {
        CBox3D.b3DestroyWorld(bitcast(worldId))
    }

    static func counters(_ worldId: Physics3D.b3WorldId) -> Physics3D.b3Counters {
        bitcast(CBox3D.b3World_GetCounters(bitcast(worldId)))
    }

    static func awakeBodyCount(_ worldId: Physics3D.b3WorldId) -> Int32 {
        CBox3D.b3World_GetAwakeBodyCount(bitcast(worldId))
    }

    // MARK: Shapes and joints

    static func createSphere(_ bodyId: Physics3D.b3BodyId, _ def: Physics3D.b3ShapeDef, _ sphere: Physics3D.b3Sphere) -> Physics3D.b3ShapeId {
        var cDef: CBox3D.b3ShapeDef = bitcast(def)
        var cSphere: CBox3D.b3Sphere = bitcast(sphere)
        return bitcast(CBox3D.b3CreateSphereShape(id(bodyId), &cDef, &cSphere))
    }

    static func createCapsule(_ bodyId: Physics3D.b3BodyId, _ def: Physics3D.b3ShapeDef, _ capsule: Physics3D.b3Capsule) -> Physics3D.b3ShapeId {
        var cDef: CBox3D.b3ShapeDef = bitcast(def)
        var cCapsule: CBox3D.b3Capsule = bitcast(capsule)
        return bitcast(CBox3D.b3CreateCapsuleShape(id(bodyId), &cDef, &cCapsule))
    }

    static func createHull(_ bodyId: Physics3D.b3BodyId, _ def: Physics3D.b3ShapeDef, _ hull: UnsafePointer<Physics3D.b3HullData>) -> Physics3D.b3ShapeId {
        var cDef: CBox3D.b3ShapeDef = bitcast(def)
        let cHull = UnsafeRawPointer(hull).assumingMemoryBound(to: CBox3D.b3HullData.self)
        return bitcast(CBox3D.b3CreateHullShape(id(bodyId), &cDef, cHull))
    }

    static func destroyShape(_ shapeId: Physics3D.b3ShapeId, _ updateBodyMass: Bool) {
        CBox3D.b3DestroyShape(bitcast(shapeId), updateBodyMass)
    }

    static func createDistanceJoint(_ worldId: Physics3D.b3WorldId, _ def: Physics3D.b3DistanceJointDef) -> Physics3D.b3JointId {
        var cDef: CBox3D.b3DistanceJointDef = bitcast(def)
        return bitcast(CBox3D.b3CreateDistanceJoint(bitcast(worldId), &cDef))
    }

    static func destroyJoint(_ jointId: Physics3D.b3JointId, _ wakeAttached: Bool) {
        CBox3D.b3DestroyJoint(bitcast(jointId), wakeAttached)
    }

    // MARK: Bodies

    static func createBody(_ worldId: Physics3D.b3WorldId, _ def: Physics3D.b3BodyDef) -> Physics3D.b3BodyId {
        var cDef: CBox3D.b3BodyDef = bitcast(def)
        return bitcast(CBox3D.b3CreateBody(bitcast(worldId), &cDef))
    }

    static func destroyBody(_ bodyId: Physics3D.b3BodyId) { CBox3D.b3DestroyBody(id(bodyId)) }
    static func isValid(_ bodyId: Physics3D.b3BodyId) -> Bool { CBox3D.b3Body_IsValid(id(bodyId)) }
    static func getType(_ bodyId: Physics3D.b3BodyId) -> Physics3D.b3BodyType { bitcast(CBox3D.b3Body_GetType(id(bodyId))) }
    static func setType(_ bodyId: Physics3D.b3BodyId, _ type: Physics3D.b3BodyType) { CBox3D.b3Body_SetType(id(bodyId), bitcast(type)) }

    static func setName(_ bodyId: Physics3D.b3BodyId, _ name: String?) {
        if let name {
            name.withCString { CBox3D.b3Body_SetName(id(bodyId), $0) }
        } else {
            CBox3D.b3Body_SetName(id(bodyId), nil)
        }
    }

    static func getName(_ bodyId: Physics3D.b3BodyId) -> [UInt8] {
        Array(String(cString: CBox3D.b3Body_GetName(id(bodyId))!).utf8)
    }

    static func setUserData(_ bodyId: Physics3D.b3BodyId, _ userData: UnsafeMutableRawPointer?) { CBox3D.b3Body_SetUserData(id(bodyId), userData) }
    static func getUserData(_ bodyId: Physics3D.b3BodyId) -> UnsafeMutableRawPointer? { CBox3D.b3Body_GetUserData(id(bodyId)) }
    static func getPosition(_ bodyId: Physics3D.b3BodyId) -> Physics3D.b3Pos { bitcast(CBox3D.b3Body_GetPosition(id(bodyId))) }
    static func getRotation(_ bodyId: Physics3D.b3BodyId) -> Physics3D.b3Quat { bitcast(CBox3D.b3Body_GetRotation(id(bodyId))) }
    static func getTransform(_ bodyId: Physics3D.b3BodyId) -> Physics3D.b3WorldTransform { bitcast(CBox3D.b3Body_GetTransform(id(bodyId))) }

    static func setTransform(_ bodyId: Physics3D.b3BodyId, _ position: Physics3D.b3Pos, _ rotation: Physics3D.b3Quat) {
        CBox3D.b3Body_SetTransform(id(bodyId), bitcast(position), bitcast(rotation))
    }

    static func getLocalPoint(_ bodyId: Physics3D.b3BodyId, _ worldPoint: Physics3D.b3Pos) -> Physics3D.b3Vec3 {
        bitcast(CBox3D.b3Body_GetLocalPoint(id(bodyId), bitcast(worldPoint)))
    }

    static func getWorldPoint(_ bodyId: Physics3D.b3BodyId, _ localPoint: Physics3D.b3Vec3) -> Physics3D.b3Pos {
        bitcast(CBox3D.b3Body_GetWorldPoint(id(bodyId), bitcast(localPoint)))
    }

    static func getLocalVector(_ bodyId: Physics3D.b3BodyId, _ worldVector: Physics3D.b3Vec3) -> Physics3D.b3Vec3 {
        bitcast(CBox3D.b3Body_GetLocalVector(id(bodyId), bitcast(worldVector)))
    }

    static func getWorldVector(_ bodyId: Physics3D.b3BodyId, _ localVector: Physics3D.b3Vec3) -> Physics3D.b3Vec3 {
        bitcast(CBox3D.b3Body_GetWorldVector(id(bodyId), bitcast(localVector)))
    }

    static func getLinearVelocity(_ bodyId: Physics3D.b3BodyId) -> Physics3D.b3Vec3 { bitcast(CBox3D.b3Body_GetLinearVelocity(id(bodyId))) }
    static func getAngularVelocity(_ bodyId: Physics3D.b3BodyId) -> Physics3D.b3Vec3 { bitcast(CBox3D.b3Body_GetAngularVelocity(id(bodyId))) }
    static func setLinearVelocity(_ bodyId: Physics3D.b3BodyId, _ v: Physics3D.b3Vec3) { CBox3D.b3Body_SetLinearVelocity(id(bodyId), bitcast(v)) }
    static func setAngularVelocity(_ bodyId: Physics3D.b3BodyId, _ w: Physics3D.b3Vec3) { CBox3D.b3Body_SetAngularVelocity(id(bodyId), bitcast(w)) }

    static func setTargetTransform(_ bodyId: Physics3D.b3BodyId, _ target: Physics3D.b3WorldTransform, _ timeStep: Float, _ wake: Bool) {
        CBox3D.b3Body_SetTargetTransform(id(bodyId), bitcast(target), timeStep, wake)
    }

    static func getLocalPointVelocity(_ bodyId: Physics3D.b3BodyId, _ localPoint: Physics3D.b3Vec3) -> Physics3D.b3Vec3 {
        bitcast(CBox3D.b3Body_GetLocalPointVelocity(id(bodyId), bitcast(localPoint)))
    }

    static func getWorldPointVelocity(_ bodyId: Physics3D.b3BodyId, _ worldPoint: Physics3D.b3Pos) -> Physics3D.b3Vec3 {
        bitcast(CBox3D.b3Body_GetWorldPointVelocity(id(bodyId), bitcast(worldPoint)))
    }

    static func applyForce(_ bodyId: Physics3D.b3BodyId, _ force: Physics3D.b3Vec3, _ point: Physics3D.b3Pos, _ wake: Bool) {
        CBox3D.b3Body_ApplyForce(id(bodyId), bitcast(force), bitcast(point), wake)
    }

    static func applyForceToCenter(_ bodyId: Physics3D.b3BodyId, _ force: Physics3D.b3Vec3, _ wake: Bool) {
        CBox3D.b3Body_ApplyForceToCenter(id(bodyId), bitcast(force), wake)
    }

    static func applyTorque(_ bodyId: Physics3D.b3BodyId, _ torque: Physics3D.b3Vec3, _ wake: Bool) {
        CBox3D.b3Body_ApplyTorque(id(bodyId), bitcast(torque), wake)
    }

    static func applyLinearImpulse(_ bodyId: Physics3D.b3BodyId, _ impulse: Physics3D.b3Vec3, _ point: Physics3D.b3Pos, _ wake: Bool) {
        CBox3D.b3Body_ApplyLinearImpulse(id(bodyId), bitcast(impulse), bitcast(point), wake)
    }

    static func applyLinearImpulseToCenter(_ bodyId: Physics3D.b3BodyId, _ impulse: Physics3D.b3Vec3, _ wake: Bool) {
        CBox3D.b3Body_ApplyLinearImpulseToCenter(id(bodyId), bitcast(impulse), wake)
    }

    static func applyAngularImpulse(_ bodyId: Physics3D.b3BodyId, _ impulse: Physics3D.b3Vec3, _ wake: Bool) {
        CBox3D.b3Body_ApplyAngularImpulse(id(bodyId), bitcast(impulse), wake)
    }

    static func getMass(_ bodyId: Physics3D.b3BodyId) -> Float { CBox3D.b3Body_GetMass(id(bodyId)) }
    static func getLocalRotationalInertia(_ bodyId: Physics3D.b3BodyId) -> Physics3D.b3Matrix3 { bitcast(CBox3D.b3Body_GetLocalRotationalInertia(id(bodyId))) }
    static func getInverseMass(_ bodyId: Physics3D.b3BodyId) -> Float { CBox3D.b3Body_GetInverseMass(id(bodyId)) }

    static func getWorldInverseRotationalInertia(_ bodyId: Physics3D.b3BodyId) -> Physics3D.b3Matrix3 {
        bitcast(CBox3D.b3Body_GetWorldInverseRotationalInertia(id(bodyId)))
    }

    static func getLocalCenter(_ bodyId: Physics3D.b3BodyId) -> Physics3D.b3Vec3 { bitcast(CBox3D.b3Body_GetLocalCenter(id(bodyId))) }
    static func getWorldCenter(_ bodyId: Physics3D.b3BodyId) -> Physics3D.b3Pos { bitcast(CBox3D.b3Body_GetWorldCenter(id(bodyId))) }
    static func setMassData(_ bodyId: Physics3D.b3BodyId, _ massData: Physics3D.b3MassData) { CBox3D.b3Body_SetMassData(id(bodyId), bitcast(massData)) }
    static func getMassData(_ bodyId: Physics3D.b3BodyId) -> Physics3D.b3MassData { bitcast(CBox3D.b3Body_GetMassData(id(bodyId))) }
    static func applyMassFromShapes(_ bodyId: Physics3D.b3BodyId) { CBox3D.b3Body_ApplyMassFromShapes(id(bodyId)) }
    static func setLinearDamping(_ bodyId: Physics3D.b3BodyId, _ value: Float) { CBox3D.b3Body_SetLinearDamping(id(bodyId), value) }
    static func getLinearDamping(_ bodyId: Physics3D.b3BodyId) -> Float { CBox3D.b3Body_GetLinearDamping(id(bodyId)) }
    static func setAngularDamping(_ bodyId: Physics3D.b3BodyId, _ value: Float) { CBox3D.b3Body_SetAngularDamping(id(bodyId), value) }
    static func getAngularDamping(_ bodyId: Physics3D.b3BodyId) -> Float { CBox3D.b3Body_GetAngularDamping(id(bodyId)) }
    static func setGravityScale(_ bodyId: Physics3D.b3BodyId, _ value: Float) { CBox3D.b3Body_SetGravityScale(id(bodyId), value) }
    static func getGravityScale(_ bodyId: Physics3D.b3BodyId) -> Float { CBox3D.b3Body_GetGravityScale(id(bodyId)) }
    static func isAwake(_ bodyId: Physics3D.b3BodyId) -> Bool { CBox3D.b3Body_IsAwake(id(bodyId)) }
    static func setAwake(_ bodyId: Physics3D.b3BodyId, _ awake: Bool) { CBox3D.b3Body_SetAwake(id(bodyId), awake) }
    static func isEnabled(_ bodyId: Physics3D.b3BodyId) -> Bool { CBox3D.b3Body_IsEnabled(id(bodyId)) }
    static func isSleepEnabled(_ bodyId: Physics3D.b3BodyId) -> Bool { CBox3D.b3Body_IsSleepEnabled(id(bodyId)) }
    static func setSleepThreshold(_ bodyId: Physics3D.b3BodyId, _ value: Float) { CBox3D.b3Body_SetSleepThreshold(id(bodyId), value) }
    static func getSleepThreshold(_ bodyId: Physics3D.b3BodyId) -> Float { CBox3D.b3Body_GetSleepThreshold(id(bodyId)) }
    static func setSafetyFactor(_ bodyId: Physics3D.b3BodyId, _ value: Float) { CBox3D.b3Body_SetSafetyFactor(id(bodyId), value) }
    static func getSafetyFactor(_ bodyId: Physics3D.b3BodyId) -> Float { CBox3D.b3Body_GetSafetyFactor(id(bodyId)) }
    static func enableSleep(_ bodyId: Physics3D.b3BodyId, _ flag: Bool) { CBox3D.b3Body_EnableSleep(id(bodyId), flag) }
    static func disable(_ bodyId: Physics3D.b3BodyId) { CBox3D.b3Body_Disable(id(bodyId)) }
    static func enable(_ bodyId: Physics3D.b3BodyId) { CBox3D.b3Body_Enable(id(bodyId)) }
    static func setFixedRotation(_ bodyId: Physics3D.b3BodyId, _ flag: Bool) { CBox3D.b3Body_SetFixedRotation(id(bodyId), flag) }
    static func isFixedRotation(_ bodyId: Physics3D.b3BodyId) -> Bool { CBox3D.b3Body_IsFixedRotation(id(bodyId)) }
    static func setBullet(_ bodyId: Physics3D.b3BodyId, _ flag: Bool) { CBox3D.b3Body_SetBullet(id(bodyId), flag) }
    static func isBullet(_ bodyId: Physics3D.b3BodyId) -> Bool { CBox3D.b3Body_IsBullet(id(bodyId)) }
    static func allowFastRotation(_ bodyId: Physics3D.b3BodyId, _ flag: Bool) { CBox3D.b3Body_AllowFastRotation(id(bodyId), flag) }
    static func isFastRotationAllowed(_ bodyId: Physics3D.b3BodyId) -> Bool { CBox3D.b3Body_IsFastRotationAllowed(id(bodyId)) }
    static func enableContactRecycling(_ bodyId: Physics3D.b3BodyId, _ flag: Bool) { CBox3D.b3Body_EnableContactRecycling(id(bodyId), flag) }
    static func isContactRecyclingEnabled(_ bodyId: Physics3D.b3BodyId) -> Bool { CBox3D.b3Body_IsContactRecyclingEnabled(id(bodyId)) }
    static func enableHitEvents(_ bodyId: Physics3D.b3BodyId, _ flag: Bool) { CBox3D.b3Body_EnableHitEvents(id(bodyId), flag) }
    static func getWorld(_ bodyId: Physics3D.b3BodyId) -> Physics3D.b3WorldId { bitcast(CBox3D.b3Body_GetWorld(id(bodyId))) }
    static func getShapeCount(_ bodyId: Physics3D.b3BodyId) -> Int32 { CBox3D.b3Body_GetShapeCount(id(bodyId)) }

    static func getShapes(_ bodyId: Physics3D.b3BodyId, _ capacity: Int32) -> [Physics3D.b3ShapeId] {
        var shapes = [CBox3D.b3ShapeId](repeating: CBox3D.b3ShapeId(), count: max(Int(capacity), 1))
        let count = shapes.withUnsafeMutableBufferPointer { CBox3D.b3Body_GetShapes(id(bodyId), $0.baseAddress!, capacity) }
        return shapes[0 ..< Int(count)].map { bitcast($0) }
    }

    static func getJointCount(_ bodyId: Physics3D.b3BodyId) -> Int32 { CBox3D.b3Body_GetJointCount(id(bodyId)) }

    static func getJoints(_ bodyId: Physics3D.b3BodyId, _ capacity: Int32) -> [Physics3D.b3JointId] {
        var joints = [CBox3D.b3JointId](repeating: CBox3D.b3JointId(), count: max(Int(capacity), 1))
        let count = joints.withUnsafeMutableBufferPointer { CBox3D.b3Body_GetJoints(id(bodyId), $0.baseAddress!, capacity) }
        return joints[0 ..< Int(count)].map { bitcast($0) }
    }

    static func getContactCapacity(_ bodyId: Physics3D.b3BodyId) -> Int32 { CBox3D.b3Body_GetContactCapacity(id(bodyId)) }

    static func getContactData(_ bodyId: Physics3D.b3BodyId, _ capacity: Int32) -> [Physics3D.b3ContactData] {
        var data = [CBox3D.b3ContactData](repeating: CBox3D.b3ContactData(), count: max(Int(capacity), 1))
        let count = data.withUnsafeMutableBufferPointer { CBox3D.b3Body_GetContactData(id(bodyId), $0.baseAddress!, capacity) }
        return data[0 ..< Int(count)].map { bitcast($0) }
    }

    static func computeAABB(_ bodyId: Physics3D.b3BodyId) -> Physics3D.b3AABB { bitcast(CBox3D.b3Body_ComputeAABB(id(bodyId))) }
    static func getMinExtent(_ bodyId: Physics3D.b3BodyId) -> Float { CBox3D.b3Body_GetMinExtent(id(bodyId)) }
    static func getMaxExtent(_ bodyId: Physics3D.b3BodyId) -> Physics3D.b3Vec3 { bitcast(CBox3D.b3Body_GetMaxExtent(id(bodyId))) }
    static func getMaxExtentOrigin(_ bodyId: Physics3D.b3BodyId) -> Physics3D.b3Vec3 { bitcast(CBox3D.b3Body_GetMaxExtentOrigin(id(bodyId))) }

    // MARK: Queries

    static func getClosestPoint(_ bodyId: Physics3D.b3BodyId, _ target: Physics3D.b3Vec3) -> (Float, Physics3D.b3Vec3) {
        var point = CBox3D.b3Vec3()
        let distance = CBox3D.b3Body_GetClosestPoint(id(bodyId), &point, bitcast(target))
        return (distance, bitcast(point))
    }

    static func castRay(
        _ bodyId: Physics3D.b3BodyId, _ origin: Physics3D.b3Pos, _ translation: Physics3D.b3Vec3, _ filter: Physics3D.b3QueryFilter, _ maxFraction: Float,
        _ bodyTransform: Physics3D.b3WorldTransform
    ) -> Physics3D.b3BodyCastResult {
        bitcast(CBox3D.b3Body_CastRay(id(bodyId), bitcast(origin), bitcast(translation), bitcast(filter), maxFraction, bitcast(bodyTransform)))
    }

    static func castShape(
        _ bodyId: Physics3D.b3BodyId, _ origin: Physics3D.b3Pos, _ points: [Physics3D.b3Vec3], _ radius: Float, _ translation: Physics3D.b3Vec3, _ filter: Physics3D.b3QueryFilter,
        _ maxFraction: Float, _ canEncroach: Bool, _ bodyTransform: Physics3D.b3WorldTransform
    ) -> Physics3D.b3BodyCastResult {
        points.withUnsafeBufferPointer { buffer in
            var proxy = CBox3D.b3ShapeProxy()
            proxy.points = UnsafeRawPointer(buffer.baseAddress!).assumingMemoryBound(to: CBox3D.b3Vec3.self)
            proxy.count = Int32(buffer.count)
            proxy.radius = radius
            return bitcast(
                CBox3D.b3Body_CastShape(
                    id(bodyId), bitcast(origin), &proxy, bitcast(translation), bitcast(filter), maxFraction, canEncroach, bitcast(bodyTransform)
                )
            )
        }
    }

    static func overlapShape(
        _ bodyId: Physics3D.b3BodyId, _ origin: Physics3D.b3Pos, _ points: [Physics3D.b3Vec3], _ radius: Float, _ filter: Physics3D.b3QueryFilter, _ bodyTransform: Physics3D.b3WorldTransform
    ) -> Bool {
        points.withUnsafeBufferPointer { buffer in
            var proxy = CBox3D.b3ShapeProxy()
            proxy.points = UnsafeRawPointer(buffer.baseAddress!).assumingMemoryBound(to: CBox3D.b3Vec3.self)
            proxy.count = Int32(buffer.count)
            proxy.radius = radius
            return CBox3D.b3Body_OverlapShape(id(bodyId), bitcast(origin), &proxy, bitcast(filter), bitcast(bodyTransform))
        }
    }

    static func collideMover(
        _ bodyId: Physics3D.b3BodyId, _ capacity: Int32, _ origin: Physics3D.b3Pos, _ mover: Physics3D.b3Capsule, _ filter: Physics3D.b3QueryFilter, _ bodyTransform: Physics3D.b3WorldTransform
    ) -> [Physics3D.b3BodyPlaneResult] {
        var planes = [CBox3D.b3BodyPlaneResult](repeating: CBox3D.b3BodyPlaneResult(), count: max(Int(capacity), 1))
        var cMover: CBox3D.b3Capsule = bitcast(mover)
        let count = planes.withUnsafeMutableBufferPointer {
            CBox3D.b3Body_CollideMover(id(bodyId), $0.baseAddress!, capacity, bitcast(origin), &cMover, bitcast(filter), bitcast(bodyTransform))
        }
        return planes[0 ..< Int(count)].map { bitcast($0) }
    }

    static func timeOfImpactMover(
        _ bodyId: Physics3D.b3BodyId, _ origin: Physics3D.b3Pos, _ mover: Physics3D.b3Capsule, _ moverTranslation: Physics3D.b3Vec3, _ filter: Physics3D.b3QueryFilter,
        _ bodyTransform1: Physics3D.b3WorldTransform, _ bodyTransform2: Physics3D.b3WorldTransform
    ) -> Physics3D.b3BodyTOIResult {
        var cMover: CBox3D.b3Capsule = bitcast(mover)
        return bitcast(
            CBox3D.b3Body_TimeOfImpactMover(
                id(bodyId), bitcast(origin), &cMover, bitcast(moverTranslation), bitcast(filter), bitcast(bodyTransform1), bitcast(bodyTransform2)
            )
        )
    }

    static func internalState(_ bodyId: Physics3D.b3BodyId) -> [UInt8] {
        let worldIndex = Int32(bodyId.world0)
        let index = bodyId.index1 - 1
        var result: [UInt8] = []
        if let body = b3x_WorldBody(worldIndex, index) {
            result += Array(UnsafeRawBufferPointer(start: body, count: MemoryLayout<Physics3D.b3Body>.size))
        }
        if let sim = b3x_WorldBodySim(worldIndex, index) {
            result += Array(UnsafeRawBufferPointer(start: sim, count: MemoryLayout<Physics3D.b3BodySim>.size))
        }
        if let state = b3x_WorldBodyState(worldIndex, index) {
            result += Array(UnsafeRawBufferPointer(start: state, count: MemoryLayout<Physics3D.b3BodyState>.size))
        }
        return result
    }
}

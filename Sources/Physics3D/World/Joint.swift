//
//  Joint.swift
//  Physics3D
//
//  Box3D's joint.c, its generic part (lines 161-1760): the joint lookups,
//  creation of every joint type, destruction, and the generic `b3Joint_*`
//  API. The default joint definitions (lines 23-159) are in
//  Types+Defaults.swift. The functions that dispatch into the per-type joint
//  files (`b3GetJointSimTorque`, `b3GetJointConstraintForce`/`Torque`,
//  `b3Joint_GetConstraintForce`/`Torque`, `b3PrepareJoint`,
//  `b3WarmStartJoint`, `b3SolveJoint` and `b3DrawJoint`) are in
//  JointDispatch.swift, the `_Overflow` functions in Joint+Overflow.swift.
//  `b3Joint_SetSpringRotationTarget` is compiled out in Box3D (`#if 0`).
//  Recording (`B3_REC`) is left out.
//  SPDX-FileCopyrightText: 2025 Erin Catto
//  SPDX-License-Identifier: MIT
//

func b3GetJointFullId(_ world: UnsafeMutablePointer<b3World>, _ jointId: b3JointId) -> UnsafeMutablePointer<b3Joint> {
    let id = jointId.index1 - 1
    let joint = b3Array_Get(world.pointee.joints, id)
    B3_ASSERT(joint.pointee.jointId == id && joint.pointee.generation == jointId.generation)
    return joint
}

func b3GetJointSim(_ world: UnsafeMutablePointer<b3World>, _ joint: UnsafeMutablePointer<b3Joint>) -> UnsafeMutablePointer<b3JointSim> {
    if joint.pointee.setIndex == b3_awakeSet {
        B3_ASSERT(0 <= joint.pointee.colorIndex && joint.pointee.colorIndex < B3_GRAPH_COLOR_COUNT)
        let color = b3ConstraintGraphColors(b3Address(of: &world.pointee.constraintGraph)) + Int(joint.pointee.colorIndex)
        return b3Array_Get(color.pointee.jointSims, joint.pointee.localIndex)
    }

    let set = b3GetSolverSet(world, joint.pointee.setIndex)
    return b3Array_Get(set.pointee.jointSims, joint.pointee.localIndex)
}

func b3GetJointSimCheckType(_ jointId: b3JointId, _ type: b3JointType) -> UnsafeMutablePointer<b3JointSim> {
    let world = b3GetWorld(Int32(jointId.world0))
    let joint = b3GetJointFullId(world, jointId)
    B3_ASSERT(joint.pointee.type == type)
    let jointSim = b3GetJointSim(world, joint)
    B3_ASSERT(jointSim.pointee.type == type)
    return jointSim
}

private func b3DestroyContactsBetweenBodies(
    _ world: UnsafeMutablePointer<b3World>, _ bodyA: UnsafeMutablePointer<b3Body>, _ bodyB: UnsafeMutablePointer<b3Body>
) {
    var contactKey: Int32
    let otherBodyId: Int32

    // use the smaller of the two contact lists
    if bodyA.pointee.contactCount < bodyB.pointee.contactCount {
        contactKey = bodyA.pointee.headContactKey
        otherBodyId = bodyB.pointee.id
    } else {
        contactKey = bodyB.pointee.headContactKey
        otherBodyId = bodyA.pointee.id
    }

    // no need to wake bodies when a joint removes collision between them
    let wakeBodies = false

    // destroy the contacts
    while contactKey != B3_NULL_INDEX {
        let contactId = contactKey >> 1
        let edgeIndex = contactKey & 1

        let contact = b3Array_Get(world.pointee.contacts, contactId)
        contactKey = contact.pointee.edges[Int(edgeIndex)].nextKey

        let otherEdgeIndex = edgeIndex ^ 1
        if contact.pointee.edges[Int(otherEdgeIndex)].bodyId == otherBodyId {
            // Careful, this removes the contact from the current doubly linked list
            b3DestroyContact(world, contact, wakeBodies)
        }
    }

    b3ValidateSolverSets(world)
}

private func b3IsValidJointDef(_ def: b3JointDef) -> Bool {
    b3IsValidTransform(def.localFrameA) && b3IsValidTransform(def.localFrameB)
        && b3IsValidFloat(def.forceThreshold) && def.forceThreshold >= 0.0
        && b3IsValidFloat(def.torqueThreshold) && def.torqueThreshold >= 0.0
        && b3IsValidFloat(def.constraintHertz) && def.constraintHertz >= 0.0
        && b3IsValidFloat(def.constraintDampingRatio) && def.constraintDampingRatio >= 0.0
        && b3IsValidFloat(def.drawScale)
}

/// C's `memset( jointSim, 0, sizeof( b3JointSim ) )`.
@inline(__always)
private func b3ZeroJointSim(_ jointSim: UnsafeMutablePointer<b3JointSim>) {
    UnsafeMutableRawPointer(jointSim).initializeMemory(as: UInt8.self, repeating: 0, count: MemoryLayout<b3JointSim>.stride)
}

/// `b3JointPair` is in JointTypes.swift; its pointers are never nil here.
private func b3CreateJoint(_ world: UnsafeMutablePointer<b3World>, _ def: b3JointDef, _ type: b3JointType) -> b3JointPair {
    B3_ASSERT(b3IsValidTransform(def.localFrameA))
    B3_ASSERT(b3IsValidTransform(def.localFrameB))
    B3_ASSERT(world.pointee.worldId == def.bodyIdA.world0)
    B3_ASSERT(world.pointee.worldId == def.bodyIdB.world0)
    B3_ASSERT(B3_ID_EQUALS(def.bodyIdA, def.bodyIdB) == false)

    let bodyA = b3GetBodyFullId(world, def.bodyIdA)
    let bodyB = b3GetBodyFullId(world, def.bodyIdB)

    // If the joint prevents collisions, then destroy all contacts between attached bodies.
    // Do this first so world arrays are not disturbed in the following code.
    if def.collideConnected == false {
        b3DestroyContactsBetweenBodies(world, bodyA, bodyB)
    }

    let bodyIdA = bodyA.pointee.id
    let bodyIdB = bodyB.pointee.id
    let maxSetIndex = b3MaxInt(bodyA.pointee.setIndex, bodyB.pointee.setIndex)

    // Create joint id and joint
    let jointId = b3AllocId(&world.pointee.jointIdPool)
    if jointId == world.pointee.joints.count {
        b3Array_Push(&world.pointee.joints, b3Joint())
    }

    let joint = b3Array_Get(world.pointee.joints, jointId)
    joint.pointee.jointId = jointId
    joint.pointee.userData = def.userData
    joint.pointee.generation &+= 1
    joint.pointee.setIndex = B3_NULL_INDEX
    joint.pointee.colorIndex = B3_NULL_INDEX
    joint.pointee.localIndex = B3_NULL_INDEX
    joint.pointee.islandId = B3_NULL_INDEX
    joint.pointee.islandIndex = B3_NULL_INDEX
    joint.pointee.drawScale = def.drawScale
    joint.pointee.type = type
    joint.pointee.collideConnected = def.collideConnected

    // Doubly linked list on bodyA
    joint.pointee.edges[0].bodyId = bodyIdA
    joint.pointee.edges[0].prevKey = B3_NULL_INDEX
    joint.pointee.edges[0].nextKey = bodyA.pointee.headJointKey

    let keyA = (jointId << 1) | 0
    if bodyA.pointee.headJointKey != B3_NULL_INDEX {
        let jointA = b3Array_Get(world.pointee.joints, bodyA.pointee.headJointKey >> 1)
        jointA.pointee.edges[Int(bodyA.pointee.headJointKey & 1)].prevKey = keyA
    }
    bodyA.pointee.headJointKey = keyA
    bodyA.pointee.jointCount += 1

    // Doubly linked list on bodyB
    joint.pointee.edges[1].bodyId = bodyIdB
    joint.pointee.edges[1].prevKey = B3_NULL_INDEX
    joint.pointee.edges[1].nextKey = bodyB.pointee.headJointKey

    let keyB = (jointId << 1) | 1
    if bodyB.pointee.headJointKey != B3_NULL_INDEX {
        let jointB = b3Array_Get(world.pointee.joints, bodyB.pointee.headJointKey >> 1)
        jointB.pointee.edges[Int(bodyB.pointee.headJointKey & 1)].prevKey = keyB
    }
    bodyB.pointee.headJointKey = keyB
    bodyB.pointee.jointCount += 1

    var jointSim: UnsafeMutablePointer<b3JointSim>

    if bodyA.pointee.setIndex == b3_disabledSet || bodyB.pointee.setIndex == b3_disabledSet {
        // if either body is disabled, create in disabled set
        let set = b3GetSolverSet(world, b3_disabledSet)
        joint.pointee.setIndex = b3_disabledSet
        joint.pointee.localIndex = set.pointee.jointSims.count

        jointSim = b3Array_Emplace(&set.pointee.jointSims)
        b3ZeroJointSim(jointSim)

        jointSim.pointee.jointId = jointId
        jointSim.pointee.bodyIdA = bodyIdA
        jointSim.pointee.bodyIdB = bodyIdB
    } else if bodyA.pointee.type != b3_dynamicBody && bodyB.pointee.type != b3_dynamicBody {
        // joint is not attached to a dynamic body
        let set = b3GetSolverSet(world, b3_staticSet)
        joint.pointee.setIndex = b3_staticSet
        joint.pointee.localIndex = set.pointee.jointSims.count

        jointSim = b3Array_Emplace(&set.pointee.jointSims)
        b3ZeroJointSim(jointSim)

        jointSim.pointee.jointId = jointId
        jointSim.pointee.bodyIdA = bodyIdA
        jointSim.pointee.bodyIdB = bodyIdB
    } else if bodyA.pointee.setIndex == b3_awakeSet || bodyB.pointee.setIndex == b3_awakeSet {
        // if either body is sleeping, wake it
        if maxSetIndex >= b3_firstSleepingSet {
            b3WakeSolverSet(world, maxSetIndex)
        }

        joint.pointee.setIndex = b3_awakeSet

        jointSim = b3CreateJointInGraph(world, joint)
        jointSim.pointee.jointId = jointId
        jointSim.pointee.bodyIdA = bodyIdA
        jointSim.pointee.bodyIdB = bodyIdB
    } else {
        // joint connected between sleeping and/or static bodies
        B3_ASSERT(bodyA.pointee.setIndex >= b3_firstSleepingSet || bodyB.pointee.setIndex >= b3_firstSleepingSet)
        B3_ASSERT(bodyA.pointee.setIndex != b3_staticSet || bodyB.pointee.setIndex != b3_staticSet)

        // joint should go into the sleeping set (not static set)
        var setIndex = maxSetIndex

        let set = b3GetSolverSet(world, setIndex)
        joint.pointee.setIndex = setIndex
        joint.pointee.localIndex = set.pointee.jointSims.count

        jointSim = b3Array_Emplace(&set.pointee.jointSims)
        b3ZeroJointSim(jointSim)

        jointSim.pointee.jointId = jointId
        jointSim.pointee.bodyIdA = bodyIdA
        jointSim.pointee.bodyIdB = bodyIdB

        if bodyA.pointee.setIndex != bodyB.pointee.setIndex && bodyA.pointee.setIndex >= b3_firstSleepingSet
            && bodyB.pointee.setIndex >= b3_firstSleepingSet
        {
            // merge sleeping sets
            b3MergeSolverSets(world, bodyA.pointee.setIndex, bodyB.pointee.setIndex)
            B3_ASSERT(bodyA.pointee.setIndex == bodyB.pointee.setIndex)

            // fix potentially invalid set index
            setIndex = bodyA.pointee.setIndex

            let mergedSet = b3GetSolverSet(world, setIndex)

            // Careful! The joint sim pointer was orphaned by the set merge.
            jointSim = b3Array_Get(mergedSet.pointee.jointSims, joint.pointee.localIndex)
        }

        B3_ASSERT(joint.pointee.setIndex == setIndex)
    }

    jointSim.pointee.localFrameA = def.localFrameA
    jointSim.pointee.localFrameB = def.localFrameB
    jointSim.pointee.type = type
    jointSim.pointee.constraintHertz = def.constraintHertz
    jointSim.pointee.constraintDampingRatio = def.constraintDampingRatio
    jointSim.pointee.constraintSoftness = b3Softness(biasRate: 0.0, massScale: 1.0, impulseScale: 0.0)

    B3_ASSERT(b3IsValidFloat(def.forceThreshold) && def.forceThreshold >= 0.0)
    B3_ASSERT(b3IsValidFloat(def.torqueThreshold) && def.torqueThreshold >= 0.0)

    jointSim.pointee.forceThreshold = def.forceThreshold
    jointSim.pointee.torqueThreshold = def.torqueThreshold

    B3_ASSERT(jointSim.pointee.jointId == jointId)
    B3_ASSERT(jointSim.pointee.bodyIdA == bodyIdA)
    B3_ASSERT(jointSim.pointee.bodyIdB == bodyIdB)

    if joint.pointee.setIndex > b3_disabledSet {
        // Add edge to island graph
        b3LinkJoint(world, joint)
    }

    b3ValidateSolverSets(world)

    return b3JointPair(joint: joint, jointSim: jointSim)
}

public func b3Joint_SetConstraintTuning(_ jointId: b3JointId, _ hertz: Float, _ dampingRatio: Float) {
    guard B3_CHECK_INPUT(b3IsValidFloat(hertz) && hertz >= 0.0) else { return }
    guard B3_CHECK_INPUT(b3IsValidFloat(dampingRatio) && dampingRatio >= 0.0) else { return }

    let world = b3GetWorld(Int32(jointId.world0))
    let joint = b3GetJointFullId(world, jointId)
    let base = b3GetJointSim(world, joint)
    base.pointee.constraintHertz = hertz
    base.pointee.constraintDampingRatio = dampingRatio
}

public func b3Joint_GetConstraintTuning(_ jointId: b3JointId, _ hertz: inout Float, _ dampingRatio: inout Float) {
    let world = b3GetWorld(Int32(jointId.world0))
    let joint = b3GetJointFullId(world, jointId)
    let base = b3GetJointSim(world, joint)
    hertz = base.pointee.constraintHertz
    dampingRatio = base.pointee.constraintDampingRatio
}

public func b3Joint_SetForceThreshold(_ jointId: b3JointId, _ threshold: Float) {
    guard B3_CHECK_INPUT(b3IsValidFloat(threshold) && threshold >= 0.0) else { return }

    let world = b3GetWorld(Int32(jointId.world0))
    let joint = b3GetJointFullId(world, jointId)
    let base = b3GetJointSim(world, joint)
    base.pointee.forceThreshold = threshold
}

public func b3Joint_GetForceThreshold(_ jointId: b3JointId) -> Float {
    let world = b3GetWorld(Int32(jointId.world0))
    let joint = b3GetJointFullId(world, jointId)
    let base = b3GetJointSim(world, joint)
    return base.pointee.forceThreshold
}

public func b3Joint_SetTorqueThreshold(_ jointId: b3JointId, _ threshold: Float) {
    guard B3_CHECK_INPUT(b3IsValidFloat(threshold) && threshold >= 0.0) else { return }

    let world = b3GetWorld(Int32(jointId.world0))
    let joint = b3GetJointFullId(world, jointId)
    let base = b3GetJointSim(world, joint)
    base.pointee.torqueThreshold = threshold
}

public func b3Joint_GetTorqueThreshold(_ jointId: b3JointId) -> Float {
    let world = b3GetWorld(Int32(jointId.world0))
    let joint = b3GetJointFullId(world, jointId)
    let base = b3GetJointSim(world, joint)
    return base.pointee.torqueThreshold
}

public func b3CreateDistanceJoint(_ worldId: b3WorldId, _ def: b3DistanceJointDef) -> b3JointId {
    B3_CHECK_DEF(def.base.internalValue)
    guard B3_CHECK_INPUT(b3IsValidJointDef(def.base)) else { return b3JointId() }
    guard B3_CHECK_INPUT(b3IsValidFloat(def.length) && def.length > 0.0) else { return b3JointId() }
    guard B3_CHECK_INPUT(b3IsValidFloat(def.hertz)) else { return b3JointId() }
    guard B3_CHECK_INPUT(b3IsValidFloat(def.dampingRatio)) else { return b3JointId() }
    guard B3_CHECK_INPUT(b3IsValidFloat(def.minLength)) else { return b3JointId() }
    guard B3_CHECK_INPUT(b3IsValidFloat(def.maxLength)) else { return b3JointId() }
    guard B3_CHECK_INPUT(b3IsValidFloat(def.maxMotorForce)) else { return b3JointId() }
    guard B3_CHECK_INPUT(b3IsValidFloat(def.motorSpeed)) else { return b3JointId() }
    guard B3_CHECK_INPUT(b3IsValidFloat(def.lowerSpringForce)) else { return b3JointId() }
    guard B3_CHECK_INPUT(b3IsValidFloat(def.upperSpringForce)) else { return b3JointId() }
    guard B3_CHECK_INPUT(def.lowerSpringForce <= def.upperSpringForce) else { return b3JointId() }

    guard let world = b3GetUnlockedWorldFromId(worldId) else {
        return b3JointId()
    }

    let pair = b3CreateJoint(world, def.base, b3_distanceJoint)

    let joint = pair.jointSim!

    let distanceJoint = joint.distanceJoint
    distanceJoint.pointee = b3DistanceJoint()
    distanceJoint.pointee.length = b3MaxFloat(def.length, B3_LINEAR_SLOP)
    distanceJoint.pointee.hertz = def.hertz
    distanceJoint.pointee.dampingRatio = def.dampingRatio
    distanceJoint.pointee.lowerSpringForce = def.lowerSpringForce
    distanceJoint.pointee.upperSpringForce = def.upperSpringForce
    distanceJoint.pointee.minLength = b3MaxFloat(def.minLength, B3_LINEAR_SLOP)
    distanceJoint.pointee.maxLength = b3MaxFloat(def.minLength, def.maxLength)
    distanceJoint.pointee.maxMotorForce = def.maxMotorForce
    distanceJoint.pointee.motorSpeed = def.motorSpeed
    distanceJoint.pointee.enableSpring = def.enableSpring
    distanceJoint.pointee.enableLimit = def.enableLimit
    distanceJoint.pointee.enableMotor = def.enableMotor
    distanceJoint.pointee.impulse = 0.0
    distanceJoint.pointee.lowerImpulse = 0.0
    distanceJoint.pointee.upperImpulse = 0.0
    distanceJoint.pointee.motorImpulse = 0.0

    let jointId = b3JointId(index1: joint.pointee.jointId + 1, world0: world.pointee.worldId, generation: pair.joint!.pointee.generation)
    return jointId
}

public func b3CreateMotorJoint(_ worldId: b3WorldId, _ def: b3MotorJointDef) -> b3JointId {
    B3_CHECK_DEF(def.base.internalValue)
    guard B3_CHECK_INPUT(b3IsValidJointDef(def.base)) else { return b3JointId() }
    guard B3_CHECK_INPUT(b3IsValidVec3(def.linearVelocity)) else { return b3JointId() }
    guard B3_CHECK_INPUT(b3IsValidFloat(def.maxVelocityForce)) else { return b3JointId() }
    guard B3_CHECK_INPUT(b3IsValidVec3(def.angularVelocity)) else { return b3JointId() }
    guard B3_CHECK_INPUT(b3IsValidFloat(def.maxVelocityTorque)) else { return b3JointId() }
    guard B3_CHECK_INPUT(b3IsValidFloat(def.linearHertz)) else { return b3JointId() }
    guard B3_CHECK_INPUT(b3IsValidFloat(def.linearDampingRatio)) else { return b3JointId() }
    guard B3_CHECK_INPUT(b3IsValidFloat(def.maxSpringForce)) else { return b3JointId() }
    guard B3_CHECK_INPUT(b3IsValidFloat(def.angularHertz)) else { return b3JointId() }
    guard B3_CHECK_INPUT(b3IsValidFloat(def.angularDampingRatio)) else { return b3JointId() }
    guard B3_CHECK_INPUT(b3IsValidFloat(def.maxSpringTorque)) else { return b3JointId() }

    guard let world = b3GetUnlockedWorldFromId(worldId) else {
        return b3JointId()
    }

    let pair = b3CreateJoint(world, def.base, b3_motorJoint)
    let joint = pair.jointSim!

    let motorJoint = joint.motorJoint
    motorJoint.pointee = b3MotorJoint()
    motorJoint.pointee.linearVelocity = def.linearVelocity
    motorJoint.pointee.maxVelocityForce = def.maxVelocityForce
    motorJoint.pointee.angularVelocity = def.angularVelocity
    motorJoint.pointee.maxVelocityTorque = def.maxVelocityTorque
    motorJoint.pointee.linearHertz = def.linearHertz
    motorJoint.pointee.linearDampingRatio = def.linearDampingRatio
    motorJoint.pointee.maxSpringForce = def.maxSpringForce
    motorJoint.pointee.angularHertz = def.angularHertz
    motorJoint.pointee.angularDampingRatio = def.angularDampingRatio
    motorJoint.pointee.maxSpringTorque = def.maxSpringTorque

    let jointId = b3JointId(index1: joint.pointee.jointId + 1, world0: world.pointee.worldId, generation: pair.joint!.pointee.generation)
    return jointId
}

public func b3CreateMoverJoint(_ worldId: b3WorldId, _ def: b3MoverJointDef) -> b3JointId {
    B3_CHECK_DEF(def.base.internalValue)
    guard B3_CHECK_INPUT(b3IsValidJointDef(def.base)) else { return b3JointId() }
    guard B3_CHECK_INPUT(b3IsValidVec3(def.linearVelocity)) else { return b3JointId() }
    guard B3_CHECK_INPUT(b3IsValidFloat(def.maxForce) && def.maxForce >= 0.0) else { return b3JointId() }

    guard let world = b3GetUnlockedWorldFromId(worldId) else {
        return b3JointId()
    }

    let pair = b3CreateJoint(world, def.base, b3_moverJoint)
    let joint = pair.jointSim!

    let moverJoint = joint.moverJoint
    moverJoint.pointee = b3MoverJoint()
    moverJoint.pointee.linearVelocity = def.linearVelocity
    moverJoint.pointee.maxForce = def.maxForce

    let jointId = b3JointId(index1: joint.pointee.jointId + 1, world0: world.pointee.worldId, generation: pair.joint!.pointee.generation)
    return jointId
}

public func b3CreatePogoJoint(_ worldId: b3WorldId, _ def: b3PogoJointDef) -> b3JointId {
    B3_CHECK_DEF(def.base.internalValue)
    guard B3_CHECK_INPUT(b3IsValidJointDef(def.base)) else { return b3JointId() }
    guard B3_CHECK_INPUT(b3IsValidVec3(def.normal) && b3IsNormalized(def.normal)) else { return b3JointId() }
    guard B3_CHECK_INPUT(b3IsValidFloat(def.restLength) && def.restLength >= 0.0) else { return b3JointId() }
    guard B3_CHECK_INPUT(b3IsValidFloat(def.hertz) && def.hertz >= 0.0) else { return b3JointId() }
    guard B3_CHECK_INPUT(b3IsValidFloat(def.dampingRatio) && def.dampingRatio >= 0.0) else { return b3JointId() }
    guard B3_CHECK_INPUT(b3IsValidFloat(def.maxTensionForce) && def.maxTensionForce >= 0.0) else { return b3JointId() }
    guard B3_CHECK_INPUT(b3IsValidFloat(def.maxCompressionForce) && def.maxCompressionForce >= 0.0) else { return b3JointId() }
    guard B3_CHECK_INPUT(b3IsValidFloat(def.impulse)) else { return b3JointId() }
    guard B3_CHECK_INPUT(b3IsValidFloat(def.velocity)) else { return b3JointId() }

    guard let world = b3GetUnlockedWorldFromId(worldId) else {
        return b3JointId()
    }

    let pair = b3CreateJoint(world, def.base, b3_pogoJoint)
    let joint = pair.jointSim!

    let pogoJoint = joint.pogoJoint
    pogoJoint.pointee = b3PogoJoint()
    pogoJoint.pointee.normal = def.normal
    pogoJoint.pointee.restLength = def.restLength
    pogoJoint.pointee.hertz = def.hertz
    pogoJoint.pointee.dampingRatio = def.dampingRatio
    pogoJoint.pointee.maxTensionForce = def.maxTensionForce
    pogoJoint.pointee.maxCompressionForce = def.maxCompressionForce
    pogoJoint.pointee.impulse = def.impulse
    pogoJoint.pointee.velocity = def.velocity

    let jointId = b3JointId(index1: joint.pointee.jointId + 1, world0: world.pointee.worldId, generation: pair.joint!.pointee.generation)
    return jointId
}

public func b3CreateTireJoint(_ worldId: b3WorldId, _ def: b3TireJointDef) -> b3JointId {
    B3_CHECK_DEF(def.base.internalValue)
    guard B3_CHECK_INPUT(b3IsValidJointDef(def.base)) else { return b3JointId() }
    guard B3_CHECK_INPUT(b3IsValidVec3(def.normal) && b3IsNormalized(def.normal)) else { return b3JointId() }
    guard B3_CHECK_INPUT(b3IsValidFloat(def.radius) && def.radius >= 0.0) else { return b3JointId() }
    guard B3_CHECK_INPUT(b3IsValidFloat(def.halfWidth) && 0.0 <= def.halfWidth && def.halfWidth <= def.radius) else { return b3JointId() }
    guard B3_CHECK_INPUT(b3IsValidFloat(def.maxSuspensionLength) && def.maxSuspensionLength >= 0.0) else { return b3JointId() }
    guard B3_CHECK_INPUT(b3IsValidFloat(def.restLength) && def.restLength >= 0.0) else { return b3JointId() }
    guard B3_CHECK_INPUT(b3IsValidFloat(def.suspensionHertz) && def.suspensionHertz >= 0.0) else { return b3JointId() }
    guard B3_CHECK_INPUT(b3IsValidFloat(def.suspensionDampingRatio) && def.suspensionDampingRatio >= 0.0) else { return b3JointId() }
    guard B3_CHECK_INPUT(b3IsValidFloat(def.bumpDampingRatio) && def.bumpDampingRatio >= 0.0) else { return b3JointId() }
    guard B3_CHECK_INPUT(b3IsValidFloat(def.maxSuspensionForce) && def.maxSuspensionForce >= 0.0) else { return b3JointId() }
    guard B3_CHECK_INPUT(b3IsValidFloat(def.bumpStopHertz) && def.bumpStopHertz >= 0.0) else { return b3JointId() }
    guard B3_CHECK_INPUT(b3IsValidFloat(def.bumpStopDampingRatio) && def.bumpStopDampingRatio >= 0.0) else { return b3JointId() }
    guard B3_CHECK_INPUT(b3IsValidFloat(def.lateralFriction) && def.lateralFriction >= 0.0) else { return b3JointId() }
    guard B3_CHECK_INPUT(b3IsValidFloat(def.rollingFriction) && def.rollingFriction >= 0.0) else { return b3JointId() }
    guard B3_CHECK_INPUT(b3IsValidFloat(def.rollingResistance) && def.rollingResistance >= 0.0) else { return b3JointId() }
    guard B3_CHECK_INPUT(b3IsValidFloat(def.brakeForce) && def.brakeForce >= 0.0) else { return b3JointId() }
    guard B3_CHECK_INPUT(b3IsValidFloat(def.tireForceHeight)) else { return b3JointId() }
    guard B3_CHECK_INPUT(b3IsValidFloat(def.suspensionImpulse)) else { return b3JointId() }
    guard B3_CHECK_INPUT(b3IsValidFloat(def.stopImpulse)) else { return b3JointId() }
    guard B3_CHECK_INPUT(b3IsValidFloat(def.lateralImpulse)) else { return b3JointId() }
    guard B3_CHECK_INPUT(b3IsValidFloat(def.rollingImpulse)) else { return b3JointId() }

    guard let world = b3GetUnlockedWorldFromId(worldId) else {
        return b3JointId()
    }

    let pair = b3CreateJoint(world, def.base, b3_tireJoint)
    let joint = pair.jointSim!

    let rotationA = b3GetBodyTransform(world, joint.pointee.bodyIdA).q

    let tireJoint = joint.tireJoint
    tireJoint.pointee = b3TireJoint()
    tireJoint.pointee.localNormal = b3InvRotateVector(rotationA, def.normal)
    tireJoint.pointee.radius = def.radius
    tireJoint.pointee.halfWidth = def.halfWidth
    tireJoint.pointee.maxLength = def.maxSuspensionLength
    tireJoint.pointee.restLength = def.restLength
    tireJoint.pointee.hertz = def.suspensionHertz
    tireJoint.pointee.dampingRatio = def.suspensionDampingRatio
    tireJoint.pointee.bumpDampingRatio = def.bumpDampingRatio
    tireJoint.pointee.maxSuspensionForce = def.maxSuspensionForce
    tireJoint.pointee.stopHertz = def.bumpStopHertz
    tireJoint.pointee.stopDampingRatio = def.bumpStopDampingRatio
    tireJoint.pointee.lateralFriction = def.lateralFriction
    tireJoint.pointee.rollingFriction = def.rollingFriction
    tireJoint.pointee.rollingResistance = def.rollingResistance
    tireJoint.pointee.brakeForce = def.brakeForce
    tireJoint.pointee.forceHeight = def.tireForceHeight
    tireJoint.pointee.suspensionImpulse = b3MaxFloat(def.suspensionImpulse, 0.0)
    tireJoint.pointee.stopImpulse = b3MaxFloat(def.stopImpulse, 0.0)
    tireJoint.pointee.lateralImpulse = def.lateralImpulse
    tireJoint.pointee.rollingImpulse = def.rollingImpulse
    tireJoint.pointee.indexA = B3_NULL_INDEX
    tireJoint.pointee.indexB = B3_NULL_INDEX

    let jointId = b3JointId(index1: joint.pointee.jointId + 1, world0: world.pointee.worldId, generation: pair.joint!.pointee.generation)
    return jointId
}

public func b3CreateFilterJoint(_ worldId: b3WorldId, _ def: b3FilterJointDef) -> b3JointId {
    B3_CHECK_DEF(def.base.internalValue)
    guard B3_CHECK_INPUT(b3IsValidJointDef(def.base)) else { return b3JointId() }

    guard let world = b3GetUnlockedWorldFromId(worldId) else {
        return b3JointId()
    }

    let pair = b3CreateJoint(world, def.base, b3_filterJoint)

    let joint = pair.jointSim!

    let jointId = b3JointId(index1: joint.pointee.jointId + 1, world0: world.pointee.worldId, generation: pair.joint!.pointee.generation)
    return jointId
}

public func b3CreateMotionLockJoint(_ worldId: b3WorldId, _ def: b3MotionLockJointDef) -> b3JointId {
    B3_CHECK_DEF(def.base.internalValue)
    guard B3_CHECK_INPUT(b3IsValidJointDef(def.base)) else { return b3JointId() }

    guard let world = b3GetUnlockedWorldFromId(worldId) else {
        return b3JointId()
    }

    let pair = b3CreateJoint(world, def.base, b3_motionLockJoint)

    let joint = pair.jointSim!

    let motionLockJoint = joint.motionLockJoint
    motionLockJoint.pointee = b3MotionLockJoint()
    motionLockJoint.pointee.lockLinear[0] = def.lockLinearX
    motionLockJoint.pointee.lockLinear[1] = def.lockLinearY
    motionLockJoint.pointee.lockLinear[2] = def.lockLinearZ
    motionLockJoint.pointee.lockRotationXY = def.lockAngularXY

    let jointId = b3JointId(index1: joint.pointee.jointId + 1, world0: world.pointee.worldId, generation: pair.joint!.pointee.generation)
    return jointId
}

public func b3CreateParallelJoint(_ worldId: b3WorldId, _ def: b3ParallelJointDef) -> b3JointId {
    B3_CHECK_DEF(def.base.internalValue)
    guard B3_CHECK_INPUT(b3IsValidJointDef(def.base)) else { return b3JointId() }
    guard B3_CHECK_INPUT(b3IsValidFloat(def.hertz) && def.hertz >= 0.0) else { return b3JointId() }
    guard B3_CHECK_INPUT(b3IsValidFloat(def.dampingRatio) && def.dampingRatio >= 0.0) else { return b3JointId() }
    guard B3_CHECK_INPUT(b3IsValidFloat(def.maxTorque) && def.maxTorque >= 0.0) else { return b3JointId() }

    guard let world = b3GetUnlockedWorldFromId(worldId) else {
        return b3JointId()
    }

    let pair = b3CreateJoint(world, def.base, b3_parallelJoint)

    let joint = pair.jointSim!

    let parallelJoint = joint.parallelJoint
    parallelJoint.pointee = b3ParallelJoint()
    parallelJoint.pointee.hertz = def.hertz
    parallelJoint.pointee.dampingRatio = def.dampingRatio
    parallelJoint.pointee.maxTorque = def.maxTorque

    let jointId = b3JointId(index1: joint.pointee.jointId + 1, world0: world.pointee.worldId, generation: pair.joint!.pointee.generation)
    return jointId
}

public func b3CreatePrismaticJoint(_ worldId: b3WorldId, _ def: b3PrismaticJointDef) -> b3JointId {
    B3_CHECK_DEF(def.base.internalValue)
    guard B3_CHECK_INPUT(b3IsValidJointDef(def.base)) else { return b3JointId() }
    guard B3_CHECK_INPUT(b3IsValidFloat(def.hertz)) else { return b3JointId() }
    guard B3_CHECK_INPUT(b3IsValidFloat(def.dampingRatio)) else { return b3JointId() }
    guard B3_CHECK_INPUT(b3IsValidFloat(def.targetTranslation)) else { return b3JointId() }
    guard B3_CHECK_INPUT(b3IsValidFloat(def.lowerTranslation)) else { return b3JointId() }
    guard B3_CHECK_INPUT(b3IsValidFloat(def.upperTranslation)) else { return b3JointId() }
    guard B3_CHECK_INPUT(b3IsValidFloat(def.maxMotorForce)) else { return b3JointId() }
    guard B3_CHECK_INPUT(b3IsValidFloat(def.motorSpeed)) else { return b3JointId() }
    guard B3_CHECK_INPUT(def.lowerTranslation <= def.upperTranslation) else { return b3JointId() }

    guard let world = b3GetUnlockedWorldFromId(worldId) else {
        return b3JointId()
    }

    let pair = b3CreateJoint(world, def.base, b3_prismaticJoint)

    let joint = pair.jointSim!

    let prismaticJoint = joint.prismaticJoint
    prismaticJoint.pointee = b3PrismaticJoint()
    prismaticJoint.pointee.hertz = def.hertz
    prismaticJoint.pointee.dampingRatio = def.dampingRatio
    prismaticJoint.pointee.targetTranslation = def.targetTranslation
    prismaticJoint.pointee.lowerTranslation = def.lowerTranslation
    prismaticJoint.pointee.upperTranslation = def.upperTranslation
    prismaticJoint.pointee.maxMotorForce = def.maxMotorForce
    prismaticJoint.pointee.motorSpeed = def.motorSpeed
    prismaticJoint.pointee.enableSpring = def.enableSpring
    prismaticJoint.pointee.enableLimit = def.enableLimit
    prismaticJoint.pointee.enableMotor = def.enableMotor

    let jointId = b3JointId(index1: joint.pointee.jointId + 1, world0: world.pointee.worldId, generation: pair.joint!.pointee.generation)
    return jointId
}

public func b3CreateRevoluteJoint(_ worldId: b3WorldId, _ def: b3RevoluteJointDef) -> b3JointId {
    B3_CHECK_DEF(def.base.internalValue)
    guard B3_CHECK_INPUT(b3IsValidJointDef(def.base)) else { return b3JointId() }
    guard B3_CHECK_INPUT(b3IsValidFloat(def.targetAngle)) else { return b3JointId() }
    guard B3_CHECK_INPUT(b3IsValidFloat(def.hertz)) else { return b3JointId() }
    guard B3_CHECK_INPUT(b3IsValidFloat(def.dampingRatio)) else { return b3JointId() }
    guard B3_CHECK_INPUT(b3IsValidFloat(def.lowerAngle)) else { return b3JointId() }
    guard B3_CHECK_INPUT(b3IsValidFloat(def.upperAngle)) else { return b3JointId() }
    guard B3_CHECK_INPUT(b3IsValidFloat(def.maxMotorTorque)) else { return b3JointId() }
    guard B3_CHECK_INPUT(b3IsValidFloat(def.motorSpeed)) else { return b3JointId() }

    guard let world = b3GetUnlockedWorldFromId(worldId) else {
        return b3JointId()
    }

    let pair = b3CreateJoint(world, def.base, b3_revoluteJoint)

    let joint = pair.jointSim!

    let revoluteJoint = joint.revoluteJoint
    revoluteJoint.pointee = b3RevoluteJoint()
    revoluteJoint.pointee.hertz = def.hertz
    revoluteJoint.pointee.dampingRatio = def.dampingRatio
    revoluteJoint.pointee.targetAngle = b3ClampFloat(def.targetAngle, -B3_PI, B3_PI)

    let lowerAngle = b3MinFloat(def.lowerAngle, def.upperAngle)
    let upperAngle = b3MaxFloat(def.lowerAngle, def.upperAngle)
    revoluteJoint.pointee.lowerAngle = b3ClampFloat(lowerAngle, -0.99 * B3_PI, 0.99 * B3_PI)
    revoluteJoint.pointee.upperAngle = b3ClampFloat(upperAngle, -0.99 * B3_PI, 0.99 * B3_PI)

    revoluteJoint.pointee.maxMotorTorque = def.maxMotorTorque
    revoluteJoint.pointee.motorSpeed = def.motorSpeed
    revoluteJoint.pointee.enableSpring = def.enableSpring
    revoluteJoint.pointee.enableLimit = def.enableLimit
    revoluteJoint.pointee.enableMotor = def.enableMotor

    let jointId = b3JointId(index1: joint.pointee.jointId + 1, world0: world.pointee.worldId, generation: pair.joint!.pointee.generation)
    return jointId
}

public func b3CreateSphericalJoint(_ worldId: b3WorldId, _ def: b3SphericalJointDef) -> b3JointId {
    B3_CHECK_DEF(def.base.internalValue)
    guard B3_CHECK_INPUT(b3IsValidJointDef(def.base)) else { return b3JointId() }
    guard B3_CHECK_INPUT(b3IsValidFloat(def.hertz)) else { return b3JointId() }
    guard B3_CHECK_INPUT(b3IsValidFloat(def.dampingRatio)) else { return b3JointId() }
    guard B3_CHECK_INPUT(b3IsValidQuat(def.targetRotation)) else { return b3JointId() }
    guard B3_CHECK_INPUT(b3IsValidFloat(def.coneAngle) && 0.0 <= def.coneAngle && def.coneAngle <= 0.99 * B3_PI) else { return b3JointId() }
    guard B3_CHECK_INPUT(b3IsValidFloat(def.lowerTwistAngle)) else { return b3JointId() }
    guard B3_CHECK_INPUT(b3IsValidFloat(def.upperTwistAngle)) else { return b3JointId() }
    guard B3_CHECK_INPUT(b3IsValidFloat(def.maxMotorTorque)) else { return b3JointId() }
    guard B3_CHECK_INPUT(b3IsValidVec3(def.motorVelocity)) else { return b3JointId() }

    guard let world = b3GetUnlockedWorldFromId(worldId) else {
        return b3JointId()
    }

    let pair = b3CreateJoint(world, def.base, b3_sphericalJoint)

    let joint = pair.jointSim!

    let sphericalJoint = joint.sphericalJoint
    sphericalJoint.pointee = b3SphericalJoint()
    sphericalJoint.pointee.hertz = def.hertz
    sphericalJoint.pointee.dampingRatio = def.dampingRatio
    sphericalJoint.pointee.targetRotation = def.targetRotation
    sphericalJoint.pointee.coneAngle = b3ClampFloat(def.coneAngle, 0.0, 0.5 * B3_PI)

    let lowerAngle = b3MinFloat(def.lowerTwistAngle, def.upperTwistAngle)
    let upperAngle = b3MaxFloat(def.lowerTwistAngle, def.upperTwistAngle)
    sphericalJoint.pointee.lowerTwistAngle = b3ClampFloat(lowerAngle, -0.99 * B3_PI, 0.99 * B3_PI)
    sphericalJoint.pointee.upperTwistAngle = b3ClampFloat(upperAngle, -0.99 * B3_PI, 0.99 * B3_PI)

    sphericalJoint.pointee.maxMotorTorque = def.maxMotorTorque
    sphericalJoint.pointee.motorVelocity = def.motorVelocity
    sphericalJoint.pointee.enableSpring = def.enableSpring
    sphericalJoint.pointee.enableConeLimit = def.enableConeLimit
    sphericalJoint.pointee.enableTwistLimit = def.enableTwistLimit
    sphericalJoint.pointee.enableMotor = def.enableMotor

    let jointId = b3JointId(index1: joint.pointee.jointId + 1, world0: world.pointee.worldId, generation: pair.joint!.pointee.generation)
    return jointId
}

public func b3CreateWeldJoint(_ worldId: b3WorldId, _ def: b3WeldJointDef) -> b3JointId {
    B3_CHECK_DEF(def.base.internalValue)
    guard B3_CHECK_INPUT(b3IsValidJointDef(def.base)) else { return b3JointId() }
    guard B3_CHECK_INPUT(b3IsValidFloat(def.angularHertz) && def.angularHertz >= 0.0) else { return b3JointId() }
    guard B3_CHECK_INPUT(b3IsValidFloat(def.angularDampingRatio) && def.angularDampingRatio >= 0.0) else { return b3JointId() }
    guard B3_CHECK_INPUT(b3IsValidFloat(def.linearHertz) && def.linearHertz >= 0.0) else { return b3JointId() }
    guard B3_CHECK_INPUT(b3IsValidFloat(def.linearDampingRatio) && def.linearDampingRatio >= 0.0) else { return b3JointId() }

    guard let world = b3GetUnlockedWorldFromId(worldId) else {
        return b3JointId()
    }

    let pair = b3CreateJoint(world, def.base, b3_weldJoint)

    let joint = pair.jointSim!

    let weldJoint = joint.weldJoint
    weldJoint.pointee = b3WeldJoint()
    weldJoint.pointee.linearHertz = def.linearHertz
    weldJoint.pointee.linearDampingRatio = def.linearDampingRatio
    weldJoint.pointee.angularHertz = def.angularHertz
    weldJoint.pointee.angularDampingRatio = def.angularDampingRatio

    let jointId = b3JointId(index1: joint.pointee.jointId + 1, world0: world.pointee.worldId, generation: pair.joint!.pointee.generation)
    return jointId
}

public func b3CreateWheelJoint(_ worldId: b3WorldId, _ def: b3WheelJointDef) -> b3JointId {
    B3_CHECK_DEF(def.base.internalValue)
    guard B3_CHECK_INPUT(b3IsValidJointDef(def.base)) else { return b3JointId() }
    guard B3_CHECK_INPUT(b3IsValidFloat(def.suspensionHertz)) else { return b3JointId() }
    guard B3_CHECK_INPUT(b3IsValidFloat(def.suspensionDampingRatio)) else { return b3JointId() }
    guard B3_CHECK_INPUT(b3IsValidFloat(def.lowerSuspensionLimit)) else { return b3JointId() }
    guard B3_CHECK_INPUT(b3IsValidFloat(def.upperSuspensionLimit)) else { return b3JointId() }
    guard B3_CHECK_INPUT(b3IsValidFloat(def.maxSpinTorque)) else { return b3JointId() }
    guard B3_CHECK_INPUT(b3IsValidFloat(def.spinSpeed)) else { return b3JointId() }
    guard B3_CHECK_INPUT(b3IsValidFloat(def.steeringHertz)) else { return b3JointId() }
    guard B3_CHECK_INPUT(b3IsValidFloat(def.steeringDampingRatio)) else { return b3JointId() }
    guard B3_CHECK_INPUT(b3IsValidFloat(def.targetSteeringAngle)) else { return b3JointId() }
    guard B3_CHECK_INPUT(b3IsValidFloat(def.maxSteeringTorque)) else { return b3JointId() }
    guard B3_CHECK_INPUT(b3IsValidFloat(def.lowerSteeringLimit)) else { return b3JointId() }
    guard B3_CHECK_INPUT(b3IsValidFloat(def.upperSteeringLimit)) else { return b3JointId() }
    guard B3_CHECK_INPUT(def.lowerSuspensionLimit <= def.upperSuspensionLimit) else { return b3JointId() }

    guard let world = b3GetUnlockedWorldFromId(worldId) else {
        return b3JointId()
    }

    let pair = b3CreateJoint(world, def.base, b3_wheelJoint)

    let joint = pair.jointSim!

    let wheelJoint = joint.wheelJoint
    wheelJoint.pointee = b3WheelJoint()
    wheelJoint.pointee.enableSuspensionSpring = def.enableSuspensionSpring
    wheelJoint.pointee.suspensionHertz = def.suspensionHertz
    wheelJoint.pointee.suspensionDampingRatio = def.suspensionDampingRatio
    wheelJoint.pointee.enableSuspensionLimit = def.enableSuspensionLimit
    wheelJoint.pointee.lowerSuspensionLimit = def.lowerSuspensionLimit
    wheelJoint.pointee.upperSuspensionLimit = def.upperSuspensionLimit
    wheelJoint.pointee.enableSpinMotor = def.enableSpinMotor
    wheelJoint.pointee.maxSpinTorque = def.maxSpinTorque
    wheelJoint.pointee.spinSpeed = def.spinSpeed

    wheelJoint.pointee.enableSteering = def.enableSteering
    wheelJoint.pointee.steeringHertz = def.steeringHertz
    wheelJoint.pointee.steeringDampingRatio = def.steeringDampingRatio
    wheelJoint.pointee.targetSteeringAngle = def.targetSteeringAngle
    wheelJoint.pointee.maxSteeringTorque = def.maxSteeringTorque
    wheelJoint.pointee.enableSteeringLimit = def.enableSteeringLimit
    wheelJoint.pointee.lowerSteeringLimit = def.lowerSteeringLimit
    wheelJoint.pointee.upperSteeringLimit = def.upperSteeringLimit

    let jointId = b3JointId(index1: joint.pointee.jointId + 1, world0: world.pointee.worldId, generation: pair.joint!.pointee.generation)
    return jointId
}

func b3DestroyJointInternal(_ world: UnsafeMutablePointer<b3World>, _ joint: UnsafeMutablePointer<b3Joint>, _ wakeBodies: Bool) {
    let jointId = joint.pointee.jointId

    let edgeA = joint.pointee.edges[0]
    let edgeB = joint.pointee.edges[1]

    let idA = edgeA.bodyId
    let idB = edgeB.bodyId
    let bodyA = b3Array_Get(world.pointee.bodies, idA)
    let bodyB = b3Array_Get(world.pointee.bodies, idB)

    // Remove from body A
    if edgeA.prevKey != B3_NULL_INDEX {
        let prevJoint = b3Array_Get(world.pointee.joints, edgeA.prevKey >> 1)
        prevJoint.pointee.edges[Int(edgeA.prevKey & 1)].nextKey = edgeA.nextKey
    }

    if edgeA.nextKey != B3_NULL_INDEX {
        let nextJoint = b3Array_Get(world.pointee.joints, edgeA.nextKey >> 1)
        nextJoint.pointee.edges[Int(edgeA.nextKey & 1)].prevKey = edgeA.prevKey
    }

    let edgeKeyA = (jointId << 1) | 0
    if bodyA.pointee.headJointKey == edgeKeyA {
        bodyA.pointee.headJointKey = edgeA.nextKey
    }

    bodyA.pointee.jointCount -= 1

    // Remove from body B
    if edgeB.prevKey != B3_NULL_INDEX {
        let prevJoint = b3Array_Get(world.pointee.joints, edgeB.prevKey >> 1)
        prevJoint.pointee.edges[Int(edgeB.prevKey & 1)].nextKey = edgeB.nextKey
    }

    if edgeB.nextKey != B3_NULL_INDEX {
        let nextJoint = b3Array_Get(world.pointee.joints, edgeB.nextKey >> 1)
        nextJoint.pointee.edges[Int(edgeB.nextKey & 1)].prevKey = edgeB.prevKey
    }

    let edgeKeyB = (jointId << 1) | 1
    if bodyB.pointee.headJointKey == edgeKeyB {
        bodyB.pointee.headJointKey = edgeB.nextKey
    }

    bodyB.pointee.jointCount -= 1

    if joint.pointee.islandId != B3_NULL_INDEX {
        B3_ASSERT(joint.pointee.setIndex > b3_disabledSet)
        b3UnlinkJoint(world, joint)
    } else {
        B3_ASSERT(joint.pointee.setIndex <= b3_disabledSet)
    }

    // Remove joint from solver set that owns it
    let setIndex = joint.pointee.setIndex
    let localIndex = joint.pointee.localIndex

    if setIndex == b3_awakeSet {
        b3RemoveJointFromGraph(world, joint.pointee.edges[0].bodyId, joint.pointee.edges[1].bodyId, joint.pointee.colorIndex, localIndex)
    } else {
        let set = b3GetSolverSet(world, setIndex)
        let movedIndex = b3Array_RemoveSwap(&set.pointee.jointSims, localIndex)
        if movedIndex != B3_NULL_INDEX {
            // Fix moved joint
            let movedJointSim = set.pointee.jointSims.data! + Int(localIndex)
            let movedId = movedJointSim.pointee.jointId
            let movedJoint = b3Array_Get(world.pointee.joints, movedId)
            B3_ASSERT(movedJoint.pointee.localIndex == movedIndex)
            movedJoint.pointee.localIndex = localIndex
        }
    }

    // Free joint and id (preserve joint revision)
    joint.pointee.setIndex = B3_NULL_INDEX
    joint.pointee.localIndex = B3_NULL_INDEX
    joint.pointee.colorIndex = B3_NULL_INDEX
    joint.pointee.jointId = B3_NULL_INDEX
    b3FreeId(&world.pointee.jointIdPool, jointId)

    if wakeBodies {
        _ = b3WakeBody(world, bodyA)
        _ = b3WakeBody(world, bodyB)
    }

    b3ValidateSolverSets(world)
}

public func b3DestroyJoint(_ jointId: b3JointId, _ wakeAttached: Bool) {
    // C checks the world for NULL; b3GetWorld never returns one.
    let world = b3GetWorld(Int32(jointId.world0))

    let joint = b3GetJointFullId(world, jointId)

    b3DestroyJointInternal(world, joint, wakeAttached)
}

public func b3Joint_GetType(_ jointId: b3JointId) -> b3JointType {
    let world = b3GetWorld(Int32(jointId.world0))
    let joint = b3GetJointFullId(world, jointId)
    return joint.pointee.type
}

public func b3Joint_GetBodyA(_ jointId: b3JointId) -> b3BodyId {
    let world = b3GetWorld(Int32(jointId.world0))
    let joint = b3GetJointFullId(world, jointId)
    return b3MakeBodyId(world, joint.pointee.edges[0].bodyId)
}

public func b3Joint_GetBodyB(_ jointId: b3JointId) -> b3BodyId {
    let world = b3GetWorld(Int32(jointId.world0))
    let joint = b3GetJointFullId(world, jointId)
    return b3MakeBodyId(world, joint.pointee.edges[1].bodyId)
}

public func b3Joint_GetWorld(_ jointId: b3JointId) -> b3WorldId {
    let world = b3GetWorld(Int32(jointId.world0))
    return b3WorldId(index1: jointId.world0 &+ 1, generation: world.pointee.generation)
}

public func b3Joint_SetLocalFrameA(_ jointId: b3JointId, _ localFrame: b3Transform) {
    guard B3_CHECK_INPUT(b3IsValidTransform(localFrame)) else { return }

    let world = b3GetWorld(Int32(jointId.world0))
    let joint = b3GetJointFullId(world, jointId)
    let jointSim = b3GetJointSim(world, joint)
    jointSim.pointee.localFrameA = localFrame
}

public func b3Joint_GetLocalFrameA(_ jointId: b3JointId) -> b3Transform {
    let world = b3GetWorld(Int32(jointId.world0))
    let joint = b3GetJointFullId(world, jointId)
    let jointSim = b3GetJointSim(world, joint)
    return jointSim.pointee.localFrameA
}

public func b3Joint_SetLocalFrameB(_ jointId: b3JointId, _ localFrame: b3Transform) {
    guard B3_CHECK_INPUT(b3IsValidTransform(localFrame)) else { return }

    let world = b3GetWorld(Int32(jointId.world0))
    let joint = b3GetJointFullId(world, jointId)
    let jointSim = b3GetJointSim(world, joint)
    jointSim.pointee.localFrameB = localFrame
}

public func b3Joint_GetLocalFrameB(_ jointId: b3JointId) -> b3Transform {
    let world = b3GetWorld(Int32(jointId.world0))
    let joint = b3GetJointFullId(world, jointId)
    let jointSim = b3GetJointSim(world, joint)
    return jointSim.pointee.localFrameB
}

public func b3Joint_SetCollideConnected(_ jointId: b3JointId, _ shouldCollide: Bool) {
    guard let world = b3GetUnlockedWorld(Int32(jointId.world0)) else {
        return
    }

    let joint = b3GetJointFullId(world, jointId)
    if joint.pointee.collideConnected == shouldCollide {
        return
    }

    joint.pointee.collideConnected = shouldCollide

    let bodyA = b3Array_Get(world.pointee.bodies, joint.pointee.edges[0].bodyId)
    let bodyB = b3Array_Get(world.pointee.bodies, joint.pointee.edges[1].bodyId)

    if shouldCollide {
        // need to tell the broad-phase to look for new pairs for one of the
        // two bodies. Pick the one with the fewest shapes.
        let shapeCountA = bodyA.pointee.shapeCount
        let shapeCountB = bodyB.pointee.shapeCount

        var shapeId = shapeCountA < shapeCountB ? bodyA.pointee.headShapeId : bodyB.pointee.headShapeId
        while shapeId != B3_NULL_INDEX {
            let shape = b3Array_Get(world.pointee.shapes, shapeId)

            if shape.pointee.proxyKey != B3_NULL_INDEX {
                b3BroadPhase_MarkProxyMovedSerial(&world.pointee.broadPhase, shape.pointee.proxyKey)
            }

            shapeId = shape.pointee.nextShapeId
        }
    } else {
        b3DestroyContactsBetweenBodies(world, bodyA, bodyB)
    }
}

public func b3Joint_GetCollideConnected(_ jointId: b3JointId) -> Bool {
    let world = b3GetWorld(Int32(jointId.world0))
    let joint = b3GetJointFullId(world, jointId)
    return joint.pointee.collideConnected
}

public func b3Joint_SetUserData(_ jointId: b3JointId, _ userData: UnsafeMutableRawPointer?) {
    let world = b3GetWorld(Int32(jointId.world0))
    let joint = b3GetJointFullId(world, jointId)
    joint.pointee.userData = userData
}

public func b3Joint_GetUserData(_ jointId: b3JointId) -> UnsafeMutableRawPointer? {
    let world = b3GetWorld(Int32(jointId.world0))
    let joint = b3GetJointFullId(world, jointId)
    return joint.pointee.userData
}

public func b3Joint_WakeBodies(_ jointId: b3JointId) {
    guard let world = b3GetUnlockedWorld(Int32(jointId.world0)) else {
        return
    }

    world.pointee.locked = true

    let joint = b3GetJointFullId(world, jointId)
    let bodyA = b3Array_Get(world.pointee.bodies, joint.pointee.edges[0].bodyId)
    let bodyB = b3Array_Get(world.pointee.bodies, joint.pointee.edges[1].bodyId)

    _ = b3WakeBody(world, bodyA)
    _ = b3WakeBody(world, bodyB)

    world.pointee.locked = false
}

public func b3Joint_IsAwake(_ jointId: b3JointId) -> Bool {
    let world = b3GetWorld(Int32(jointId.world0))
    let joint = b3GetJointFullId(world, jointId)

    // Cheaper than checking if the bodies are awake.
    return joint.pointee.setIndex == b3_awakeSet
}

/// The torque comes from `b3GetJointSimTorque` (JointDispatch.swift), which
/// dispatches into the per-type joint files.
func b3GetJointReaction(
    _ world: UnsafeMutablePointer<b3World>, _ sim: UnsafeMutablePointer<b3JointSim>, _ invTimeStep: Float, _ force: inout Float,
    _ torque: inout Float
) {
    var linearImpulse: Float = 0.0

    switch sim.pointee.type {
    case b3_distanceJoint:
        let joint = sim.distanceJoint
        linearImpulse = b3AbsFloat(joint.pointee.impulse + joint.pointee.lowerImpulse - joint.pointee.upperImpulse + joint.pointee.motorImpulse)

    case b3_motorJoint:
        let joint = sim.motorJoint
        linearImpulse = b3Length(b3Add(joint.pointee.linearVelocityImpulse, joint.pointee.linearSpringImpulse))

    case b3_prismaticJoint:
        let joint = sim.prismaticJoint
        let impulse = b3Vec3(
            x: joint.pointee.motorImpulse + joint.pointee.lowerImpulse - joint.pointee.upperImpulse,
            y: joint.pointee.perpImpulse.x,
            z: joint.pointee.perpImpulse.y
        )
        linearImpulse = b3Length(impulse)

    case b3_revoluteJoint:
        linearImpulse = b3Length(sim.revoluteJoint.pointee.linearImpulse)

    case b3_sphericalJoint:
        linearImpulse = b3Length(sim.sphericalJoint.pointee.linearImpulse)

    case b3_weldJoint:
        linearImpulse = b3Length(sim.weldJoint.pointee.linearImpulse)

    case b3_wheelJoint:
        let joint = sim.wheelJoint
        let perpImpulse = joint.pointee.linearImpulse
        let axialImpulse = joint.pointee.suspensionSpringImpulse + joint.pointee.lowerSuspensionImpulse - joint.pointee.upperSuspensionImpulse
        linearImpulse = (perpImpulse.x * perpImpulse.x + perpImpulse.y * perpImpulse.y + axialImpulse * axialImpulse).squareRoot()

    case b3_moverJoint:
        linearImpulse = b3Length2(sim.moverJoint.pointee.impulse)

    case b3_pogoJoint:
        linearImpulse = b3AbsFloat(sim.pogoJoint.pointee.impulse)

    case b3_tireJoint:
        let joint = sim.tireJoint
        let impulse = b3Vec3(
            x: joint.pointee.suspensionImpulse + joint.pointee.stopImpulse,
            y: joint.pointee.lateralImpulse,
            z: joint.pointee.rollingImpulse
        )
        linearImpulse = b3Length(impulse)

    case b3_motionLockJoint:
        linearImpulse = b3Length(sim.motionLockJoint.pointee.linearImpulse)

    default:
        break
    }

    force = linearImpulse * invTimeStep

    let torqueVector = b3GetJointSimTorque(world, sim)
    torque = b3Length(torqueVector)
}

public func b3Joint_GetLinearSeparation(_ jointId: b3JointId) -> Float {
    let world = b3GetWorld(Int32(jointId.world0))
    let joint = b3GetJointFullId(world, jointId)
    let base = b3GetJointSim(world, joint)

    let xfA = b3GetBodyTransform(world, joint.pointee.edges[0].bodyId)
    let xfB = b3GetBodyTransform(world, joint.pointee.edges[1].bodyId)

    let pA = b3TransformWorldPoint(xfA, base.pointee.localFrameA.p)
    let pB = b3TransformWorldPoint(xfB, base.pointee.localFrameB.p)
    let dp = b3SubPos(pB, pA)

    switch joint.pointee.type {
    case b3_parallelJoint:
        return 0.0

    case b3_distanceJoint:
        let distanceJoint = base.distanceJoint
        let length = b3Length(dp)
        if distanceJoint.pointee.enableSpring {
            if distanceJoint.pointee.enableLimit {
                if length < distanceJoint.pointee.minLength {
                    return distanceJoint.pointee.minLength - length
                }

                if length > distanceJoint.pointee.maxLength {
                    return length - distanceJoint.pointee.maxLength
                }

                return 0.0
            }

            return 0.0
        }

        return b3AbsFloat(length - distanceJoint.pointee.length)

    case b3_motorJoint:
        return 0.0

    case b3_moverJoint:
        return 0.0

    case b3_pogoJoint:
        return 0.0

    case b3_tireJoint:
        return 0.0

    case b3_filterJoint:
        return 0.0

    case b3_motionLockJoint:
        let motionLockJoint = base.motionLockJoint
        var localDelta = b3InvRotateVector(b3MulQuat(xfA.q, base.pointee.localFrameA.q), dp)
        localDelta.x = motionLockJoint.pointee.lockLinear[0] ? localDelta.x : 0.0
        localDelta.y = motionLockJoint.pointee.lockLinear[1] ? localDelta.y : 0.0
        localDelta.z = motionLockJoint.pointee.lockLinear[2] ? localDelta.z : 0.0
        return b3Length(localDelta)

    case b3_prismaticJoint:
        let prismaticJoint = base.prismaticJoint
        let axisA = b3RotateVector(xfA.q, b3Vec3_axisX)
        let perpA = b3Perp(axisA)
        let perpendicularSeparation = b3AbsFloat(b3Dot(perpA, dp))
        var limitSeparation: Float = 0.0

        if prismaticJoint.pointee.enableLimit {
            let translation = b3Dot(axisA, dp)
            if translation < prismaticJoint.pointee.lowerTranslation {
                limitSeparation = prismaticJoint.pointee.lowerTranslation - translation
            }

            if prismaticJoint.pointee.upperTranslation < translation {
                limitSeparation = translation - prismaticJoint.pointee.upperTranslation
            }
        }

        return (perpendicularSeparation * perpendicularSeparation + limitSeparation * limitSeparation).squareRoot()

    case b3_revoluteJoint:
        return b3Length(dp)

    case b3_sphericalJoint:
        return b3Length(dp)

    case b3_weldJoint:
        let weldJoint = base.weldJoint
        if weldJoint.pointee.linearHertz == 0.0 {
            return b3Length(dp)
        }

        return 0.0

    case b3_wheelJoint:
        let wheelJoint = base.wheelJoint
        let axisA = b3RotateVector(xfA.q, b3Vec3_axisX)
        let perpA = b3Perp(axisA)
        let perpendicularSeparation = b3AbsFloat(b3Dot(perpA, dp))
        var limitSeparation: Float = 0.0

        if wheelJoint.pointee.enableSuspensionLimit {
            let translation = b3Dot(axisA, dp)
            if translation < wheelJoint.pointee.lowerSuspensionLimit {
                limitSeparation = wheelJoint.pointee.lowerSuspensionLimit - translation
            }

            if wheelJoint.pointee.upperSuspensionLimit < translation {
                limitSeparation = translation - wheelJoint.pointee.upperSuspensionLimit
            }
        }

        return (perpendicularSeparation * perpendicularSeparation + limitSeparation * limitSeparation).squareRoot()

    default:
        B3_ASSERT(false)
        return 0.0
    }
}

public func b3Joint_GetAngularSeparation(_ jointId: b3JointId) -> Float {
    let world = b3GetWorld(Int32(jointId.world0))
    let joint = b3GetJointFullId(world, jointId)
    let base = b3GetJointSim(world, joint)

    let xfA = b3GetBodyTransform(world, joint.pointee.edges[0].bodyId)
    let xfB = b3GetBodyTransform(world, joint.pointee.edges[1].bodyId)

    var relQ = b3InvMulQuat(xfA.q, xfB.q)

    switch joint.pointee.type {
    case b3_parallelJoint:
        // Remove hinge angle
        relQ.v.z = 0.0
        return b3GetQuatAngle(relQ)

    case b3_distanceJoint:
        return 0.0

    case b3_motorJoint:
        return 0.0

    case b3_moverJoint:
        return 0.0

    case b3_pogoJoint:
        return 0.0

    case b3_tireJoint:
        return 0.0

    case b3_filterJoint:
        return 0.0

    case b3_motionLockJoint:
        if base.motionLockJoint.pointee.lockRotationXY == false {
            return 0.0
        }

        let axisA = b3RotateVector(b3MulQuat(xfA.q, base.pointee.localFrameA.q), b3Vec3_axisZ)
        let axisB = b3RotateVector(b3MulQuat(xfB.q, base.pointee.localFrameB.q), b3Vec3_axisZ)
        return b3Atan2(b3Length(b3Cross(axisA, axisB)), b3Dot(axisA, axisB))

    case b3_prismaticJoint:
        return b3GetQuatAngle(relQ)

    case b3_revoluteJoint:
        let revoluteJoint = base.revoluteJoint
        if revoluteJoint.pointee.enableLimit {
            let angle = b3GetTwistAngle(relQ)
            if angle < revoluteJoint.pointee.lowerAngle {
                return b3GetQuatAngle(relQ)
            }

            if revoluteJoint.pointee.upperAngle < angle {
                return b3GetQuatAngle(relQ)
            }
        }

        // Remove hinge angle
        relQ.v.z = 0.0
        return b3GetQuatAngle(relQ)

    case b3_sphericalJoint:
        let sphericalJoint = base.sphericalJoint
        var sum: Float = 0.0
        if sphericalJoint.pointee.enableConeLimit {
            let swingAngle = b3GetSwingAngle(relQ)
            sum += b3MaxFloat(0.0, swingAngle - sphericalJoint.pointee.coneAngle)
        }

        if sphericalJoint.pointee.enableTwistLimit {
            let twistAngle = b3GetTwistAngle(relQ)
            sum += b3MaxFloat(0.0, sphericalJoint.pointee.lowerTwistAngle - twistAngle)
            sum += b3MaxFloat(0.0, twistAngle - sphericalJoint.pointee.upperTwistAngle)
        }

        return sum

    case b3_weldJoint:
        let weldJoint = base.weldJoint
        if weldJoint.pointee.angularHertz == 0.0 {
            return b3GetQuatAngle(relQ)
        }

        return 0.0

    case b3_wheelJoint:
        // todo
        B3_ASSERT(false)
        return 0.0

    default:
        B3_ASSERT(false)
        return 0.0
    }
}

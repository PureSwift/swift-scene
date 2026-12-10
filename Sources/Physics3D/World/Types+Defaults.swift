//
//  Types+Defaults.swift
//  Physics3D
//
//  Box3D's types.c (all but b3DefaultFilter and b3DefaultSurfaceMaterial,
//  which are in ShapeTypes.swift), the default joint definitions of joint.c
//  (lines 23-159) and b3GetGraphColor of constraint_graph.c (lines 27-38).
//  SPDX-FileCopyrightText: 2025 Erin Catto
//  SPDX-License-Identifier: MIT
//

// MARK: types.c

/// Helper to get a string for a task type.
public func b3GetTaskTypeName(_ type: b3TaskType) -> UnsafePointer<CChar> {
    let name: StaticString
    switch type {
    case b3_taskPairs:
        name = "pairs"
    case b3_taskCollide:
        name = "collide"
    case b3_taskTreeRebuild:
        name = "tree"
    case b3_taskIslandSplit:
        name = "split"
    case b3_taskSolver:
        name = "solve"
    case b3_taskFinalize:
        name = "finalize"
    case b3_taskContinuous:
        name = "continuous"
    case b3_taskSensors:
        name = "sensors"
    default:
        name = ""
    }
    // A string literal is stored with a terminating zero, as C's.
    return UnsafeRawPointer(name.utf8Start).assumingMemoryBound(to: CChar.self)
}

/// Use this to initialize your world definition
/// @ingroup world
public func b3DefaultWorldDef() -> b3WorldDef {
    let lengthUnits = b3GetLengthUnitsPerMeter()

    var def = b3WorldDef()
    def.gravity.x = 0.0
    def.gravity.y = -10.0
    def.hitEventThreshold = 1.0 * lengthUnits
    def.restitutionThreshold = 1.0 * lengthUnits
    def.restitutionIterations = 2
    def.enableRestitutionPropagation = false
    def.contactSpeed = 3.0 * lengthUnits
    def.contactHertz = 30.0
    def.contactDampingRatio = 10.0

    // 400 meters per second, faster than the speed of sound
    def.maximumLinearSpeed = 400.0 * lengthUnits

    def.isotropicInertiaTolerance = 0.2

    def.enableSleep = true
    def.enableContinuous = true
    def.internalValue = B3_SECRET_COOKIE
    return def
}

/// Use this to initialize your body definition
/// @ingroup body
public func b3DefaultBodyDef() -> b3BodyDef {
    var def = b3BodyDef()
    def.type = b3_staticBody
    def.rotation = b3Quat_identity
    def.sleepThreshold = 0.05 * b3GetLengthUnitsPerMeter()
    def.safetyFactor = 0.5
    def.gravityScale = 1.0
    def.enableSleep = true
    def.isAwake = true
    def.isEnabled = true
    def.enableContactRecycling = true
    def.internalValue = B3_SECRET_COOKIE
    return def
}

/// Use this to initialize your query filter
/// @ingroup shape
public func b3DefaultQueryFilter() -> b3QueryFilter {
    b3QueryFilter(categoryBits: B3_DEFAULT_CATEGORY_BITS, maskBits: B3_DEFAULT_MASK_BITS, id: 0, name: nil)
}

/// Use this to initialize your shape definition
/// @ingroup shape
public func b3DefaultShapeDef() -> b3ShapeDef {
    let lengthUnits = b3GetLengthUnitsPerMeter()

    var def = b3ShapeDef()
    def.baseMaterial = b3DefaultSurfaceMaterial()
    // density of water
    def.density = 1000.0 / (lengthUnits * lengthUnits * lengthUnits)
    def.explosionScale = 1.0
    def.filter = b3DefaultFilter()
    def.updateBodyMass = true
    def.invokeContactCreation = true
    def.enableSpeculativeContact = true
    def.internalValue = B3_SECRET_COOKIE
    return def
}

private func b3EmptyDrawShape(_ userShape: UnsafeMutableRawPointer?, _ transform: UnsafePointer<b3WorldTransform>, _ color: b3HexColor, _ context: UnsafeMutableRawPointer?) {}

private func b3EmptyDrawSegment(_ p1: b3Pos, _ p2: b3Pos, _ color: b3HexColor, _ context: UnsafeMutableRawPointer?) {}

private func b3EmptyDrawTransform(_ transform: UnsafePointer<b3WorldTransform>, _ context: UnsafeMutableRawPointer?) {}

private func b3EmptyDrawPoint(_ p: b3Pos, _ size: Float, _ color: b3HexColor, _ context: UnsafeMutableRawPointer?) {}

private func b3EmptyDrawSphere(_ p: b3Pos, _ radius: Float, _ color: b3HexColor, _ alpha: Float, _ context: UnsafeMutableRawPointer?) {}

private func b3EmptyDrawCapsule(
    _ p1: b3Pos, _ p2: b3Pos, _ radius: Float, _ color: b3HexColor, _ alpha: Float, _ context: UnsafeMutableRawPointer?
) {}

private func b3EmptyDrawBounds(_ aabb: UnsafePointer<b3AABB>, _ color: b3HexColor, _ context: UnsafeMutableRawPointer?) {}

private func b3EmptyDrawBox(_ extents: b3Vec3, _ transform: UnsafePointer<b3WorldTransform>, _ color: b3HexColor, _ context: UnsafeMutableRawPointer?) {}

private func b3EmptyDrawString(_ p: b3Pos, _ s: UnsafePointer<CChar>?, _ color: b3HexColor, _ context: UnsafeMutableRawPointer?) {}

/// Create a debug draw struct with default values.
public func b3DefaultDebugDraw() -> b3DebugDraw {
    var draw = b3DebugDraw()

    // These allow the user to skip some implementations and not hit null exceptions.
    // (Closures, as Swift 6 can't yet convert a function name to `@convention(thin)`.)
    draw.DrawShapeFcn = { a, b, c, d in b3EmptyDrawShape(a, b, c, d) }
    draw.DrawSegmentFcn = { a, b, c, d in b3EmptyDrawSegment(a, b, c, d) }
    draw.DrawTransformFcn = { a, b in b3EmptyDrawTransform(a, b) }
    draw.DrawPointFcn = { a, b, c, d in b3EmptyDrawPoint(a, b, c, d) }
    draw.DrawSphereFcn = { a, b, c, d, e in b3EmptyDrawSphere(a, b, c, d, e) }
    draw.DrawCapsuleFcn = { a, b, c, d, e, f in b3EmptyDrawCapsule(a, b, c, d, e, f) }
    draw.DrawBoundsFcn = { a, b, c in b3EmptyDrawBounds(a, b, c) }
    draw.DrawBoxFcn = { a, b, c, d in b3EmptyDrawBox(a, b, c, d) }
    draw.DrawStringFcn = { a, b, c, d in b3EmptyDrawString(a, b, c, d) }

    // Not too small, not too big.
    let h: Float = 100.0 * b3GetLengthUnitsPerMeter()
    draw.drawingBounds = b3AABB(
        lowerBound: b3Vec3(x: -h, y: -h, z: -h),
        upperBound: b3Vec3(x: h, y: h, z: h)
    )

    draw.jointScale = 1.0
    draw.forceScale = 0.001

    return draw
}

// MARK: joint.c

private func b3DefaultJointDef() -> b3JointDef {
    var def = b3JointDef()
    def.localFrameA.q = b3Quat_identity
    def.localFrameB.q = b3Quat_identity
    def.forceThreshold = FLT_MAX
    def.torqueThreshold = FLT_MAX
    def.constraintHertz = 60.0
    def.constraintDampingRatio = 2.0
    def.drawScale = b3GetLengthUnitsPerMeter()
    def.internalValue = B3_SECRET_COOKIE
    return def
}

/// Use this to initialize your joint definition
public func b3DefaultMotionLockJointDef() -> b3MotionLockJointDef {
    var def = b3MotionLockJointDef()
    def.base = b3DefaultJointDef()
    return def
}

/// Use this to initialize your joint definition
public func b3DefaultParallelJointDef() -> b3ParallelJointDef {
    var def = b3ParallelJointDef()
    def.base = b3DefaultJointDef()
    def.hertz = 1.0
    def.dampingRatio = 1.0
    def.maxTorque = FLT_MAX
    return def
}

/// Use this to initialize your joint definition
public func b3DefaultDistanceJointDef() -> b3DistanceJointDef {
    var def = b3DistanceJointDef()
    def.base = b3DefaultJointDef()
    def.lowerSpringForce = -FLT_MAX
    def.upperSpringForce = FLT_MAX
    def.length = 1.0
    def.maxLength = B3_HUGE
    return def
}

/// Use this to initialize your joint definition
public func b3DefaultMotorJointDef() -> b3MotorJointDef {
    var def = b3MotorJointDef()
    def.base = b3DefaultJointDef()
    return def
}

/// Use this to initialize your joint definition
public func b3DefaultMoverJointDef() -> b3MoverJointDef {
    var def = b3MoverJointDef()
    def.base = b3DefaultJointDef()
    return def
}

/// Use this to initialize your joint definition
public func b3DefaultPogoJointDef() -> b3PogoJointDef {
    var def = b3PogoJointDef()
    def.base = b3DefaultJointDef()
    def.normal = b3Vec3_axisY
    return def
}

/// Use this to initialize your joint definition
public func b3DefaultTireJointDef() -> b3TireJointDef {
    var def = b3TireJointDef()
    def.base = b3DefaultJointDef()
    def.normal = b3Vec3_axisY
    def.radius = 0.5 * b3GetLengthUnitsPerMeter()
    def.maxSuspensionLength = 0.1 * b3GetLengthUnitsPerMeter()
    def.restLength = def.maxSuspensionLength
    def.suspensionHertz = 2.0
    def.suspensionDampingRatio = 0.5
    def.bumpDampingRatio = 0.5
    def.maxSuspensionForce = FLT_MAX
    def.bumpStopDampingRatio = 1.0
    def.lateralFriction = 0.8
    def.rollingFriction = 0.8
    def.rollingResistance = 0.02
    return def
}

/// Use this to initialize your joint definition
public func b3DefaultFilterJointDef() -> b3FilterJointDef {
    var def = b3FilterJointDef()
    def.base = b3DefaultJointDef()
    return def
}

/// Use this to initialize your joint definition
public func b3DefaultPrismaticJointDef() -> b3PrismaticJointDef {
    var def = b3PrismaticJointDef()
    def.base = b3DefaultJointDef()
    return def
}

/// Use this to initialize your joint definition
public func b3DefaultRevoluteJointDef() -> b3RevoluteJointDef {
    var def = b3RevoluteJointDef()
    def.base = b3DefaultJointDef()
    return def
}

/// Use this to initialize your joint definition
public func b3DefaultSphericalJointDef() -> b3SphericalJointDef {
    var def = b3SphericalJointDef()
    def.base = b3DefaultJointDef()
    def.targetRotation = b3Quat_identity
    return def
}

/// Use this to initialize your joint definition
public func b3DefaultWeldJointDef() -> b3WeldJointDef {
    var def = b3WeldJointDef()
    def.base = b3DefaultJointDef()
    return def
}

/// Use this to initialize your joint definition
public func b3DefaultWheelJointDef() -> b3WheelJointDef {
    var def = b3WheelJointDef()
    def.base = b3DefaultJointDef()
    def.enableSuspensionSpring = true
    def.suspensionHertz = 1.0
    def.suspensionDampingRatio = 0.7
    def.steeringHertz = 1.0
    def.steeringDampingRatio = 0.7
    return def
}

/// Use this to initialize your explosion definition
public func b3DefaultExplosionDef() -> b3ExplosionDef {
    var def = b3ExplosionDef()
    def.maskBits = B3_DEFAULT_MASK_BITS
    return def
}

// MARK: constraint_graph.c

/// C's `b3_graphColors[B3_GRAPH_COLOR_COUNT]`.
private let b3_graphColors: FixedArray24<b3HexColor> = {
    let colors = (
        b3_colorRed, b3_colorOrange, b3_colorYellow, b3_colorLimeGreen, b3_colorSpringGreen,
        b3_colorAqua, b3_colorDodgerBlue, b3_colorBlueViolet, b3_colorMagenta, b3_colorDeepPink,
        b3_colorCrimson, b3_colorCoral, b3_colorGold, b3_colorGreenYellow, b3_colorMediumSeaGreen,
        b3_colorTurquoise, b3_colorDeepSkyBlue, b3_colorCornflowerBlue, b3_colorMediumSlateBlue, b3_colorMediumOrchid,
        b3_colorHotPink, b3_colorTomato, b3_colorKhaki, b3_colorSilver
    )
    var array = FixedArray24(repeating: b3HexColor(rawValue: 0))
    array.storage = colors
    return array
}()

/// Get the visualization color assigned to a constraint graph color slot. The last index
/// (B3_GRAPH_COLOR_COUNT - 1) is the overflow color.
public func b3GetGraphColor(_ index: Int32) -> b3HexColor {
    assert(0 <= index && index < B3_GRAPH_COLOR_COUNT)
    return b3_graphColors[Int(index)]
}

//
//  PhysicsWorld+Draw.swift
//  Physics3D
//
//  Box3D's physics_world.c, its debug drawing (lines 1590-2093):
//  `DrawContext`, `DrawQueryCallback` and `b3World_Draw`. Also the
//  `snprintf` the drawing formats its strings with, which Embedded Swift
//  doesn't have, and the graph colors the drawing of contacts and joints
//  shows (C's local `graphColors` arrays, here and in joint.c's
//  `b3DrawJoint`).
//  SPDX-FileCopyrightText: 2025 Erin Catto
//  SPDX-License-Identifier: MIT
//

struct DrawContext {
    var world: UnsafeMutablePointer<b3World>
    var draw: UnsafeMutablePointer<b3DebugDraw>
}

private func DrawQueryCallback(_ proxyId: Int32, _ userData: UInt64, _ context: UnsafeMutableRawPointer?) -> Bool {
    let shapeId = Int32(truncatingIfNeeded: userData)

    let drawContext = context!.assumingMemoryBound(to: DrawContext.self)
    let world = drawContext.pointee.world
    let draw = drawContext.pointee.draw

    let shape = b3Array_Get(world.pointee.shapes, shapeId)
    B3_ASSERT(shape.pointee.id == shapeId)

    b3SetBit(&world.pointee.debugBodySet, shape.pointee.bodyId)

    if draw.pointee.drawShapes {
        let body = b3Array_Get(world.pointee.bodies, shape.pointee.bodyId)
        let bodySim = b3GetBodySim(world, body)

        let color: b3HexColor

        let surfaceMaterial = b3GetShapeMaterials(shape)
        if surfaceMaterial[0].customColor != 0 {
            // May already carry a packed material preset, pass through unchanged
            color = b3HexColor(rawValue: surfaceMaterial[0].customColor)
        } else {
            // Hue carries the state, material carries its energy. Calm matte for the
            // resting masses, glossy for fast bodies, metallic for the driven kinematic.
            // Diagnostic states keep a saturated hue and the default material so they pop.
            let rgb: b3HexColor
            var material = b3_debugMaterialDefault

            if body.pointee.type == b3_dynamicBody && body.pointee.mass == 0.0 {
                // Bad body
                rgb = b3_colorRed
            } else if body.pointee.setIndex == b3_disabledSet {
                rgb = b3_colorSlateGray
            } else if shape.pointee.sensorIndex != B3_NULL_INDEX {
                rgb = b3_colorWheat
            } else if bodySim.pointee.flags & b3_hadTimeOfImpact != 0 {
                rgb = b3_colorLime
            } else if (bodySim.pointee.flags & b3_isBullet != 0) && body.pointee.setIndex == b3_awakeSet {
                rgb = b3_colorTurquoise
            } else if body.pointee.flags & b3_isSpeedCapped != 0 {
                rgb = b3_colorYellow
            } else if bodySim.pointee.flags & b3_isFast != 0 {
                rgb = b3_colorOrange
                material = b3_debugMaterialGlossy
            } else if body.pointee.type == b3_staticBody {
                rgb = b3_colorDarkGray
                material = b3_debugMaterialMatte
            } else if body.pointee.type == b3_kinematicBody {
                if body.pointee.setIndex == b3_awakeSet {
                    rgb = b3_colorSteelBlue
                    material = b3_debugMaterialMetallic
                } else {
                    rgb = b3_colorLightSteelBlue
                    material = b3_debugMaterialMatte
                }
            } else if body.pointee.setIndex == b3_awakeSet {
                rgb = b3_colorTan
                material = b3_debugMaterialSoft
            } else {
                rgb = b3_colorLightSlateGray
                material = b3_debugMaterialDead
            }

            color = b3HexColor(rawValue: b3MakeDebugColor(rgb, material))
        }

        if shape.pointee.userShape == nil, let createDebugShape = world.pointee.createDebugShape {
            var debugShape = b3DebugShape()
            debugShape.shapeId = b3ShapeId(index1: shapeId + 1, world0: world.pointee.worldId, generation: shape.pointee.generation)
            debugShape.type = shape.pointee.type

            // C's &shape->capsule and the like: the union's storage, in place.
            let union = UnsafeRawPointer(b3Address(of: &shape.pointee.shapeUnion))

            switch shape.pointee.type {
            case b3_capsuleShape:
                debugShape.capsule = union.assumingMemoryBound(to: b3Capsule.self)
                shape.pointee.userShape = createDebugShape(&debugShape, world.pointee.userDebugShapeContext)
            case b3_compoundShape:
                debugShape.compound = shape.pointee.compound
                shape.pointee.userShape = createDebugShape(&debugShape, world.pointee.userDebugShapeContext)
            case b3_heightShape:
                debugShape.heightField = shape.pointee.heightField
                shape.pointee.userShape = createDebugShape(&debugShape, world.pointee.userDebugShapeContext)
            case b3_hullShape:
                debugShape.hull = shape.pointee.hull
                shape.pointee.userShape = createDebugShape(&debugShape, world.pointee.userDebugShapeContext)
            case b3_meshShape:
                debugShape.mesh = union.assumingMemoryBound(to: b3Mesh.self)
                shape.pointee.userShape = createDebugShape(&debugShape, world.pointee.userDebugShapeContext)
            case b3_sphereShape:
                debugShape.sphere = union.assumingMemoryBound(to: b3Sphere.self)
                shape.pointee.userShape = createDebugShape(&debugShape, world.pointee.userDebugShapeContext)
            default:
                B3_ASSERT(false)
            }
        }

        if shape.pointee.userShape != nil {
            var transform = bodySim.pointee.transform
            draw.pointee.DrawShapeFcn!(shape.pointee.userShape, &transform, color, draw.pointee.context)
        }
    }

    if draw.pointee.drawBounds {
        var aabb = world.pointee.fatAABBs.data![Int(shapeId)]
        draw.pointee.DrawBoundsFcn!(&aabb, b3_colorGold, draw.pointee.context)
    }

    return true
}

/// Call this to draw shapes and other debug draw data
public func b3World_Draw(_ worldId: b3WorldId, _ draw: UnsafeMutablePointer<b3DebugDraw>, _ maskBits: UInt64) {
    guard B3_CHECK_INPUT(b3IsValidAABB(draw.pointee.drawingBounds)) else { return }

    guard let world = b3GetUnlockedWorldFromId(worldId) else {
        return
    }

    let lengthScale = b3GetLengthUnitsPerMeter()
    let axisScale: Float = 0.3 * lengthScale
    let farColor = b3_colorDarkBlue
    let speculativeColor = b3_colorBlue
    let addColor = b3_colorLimeGreen
    let persistColor = b3_colorLightBlue
    // b3HexColor normalColors[3] = { b3_colorLightGray, b3_colorLightSalmon, b3_colorLightSeaGreen };
    let impulseColor = b3_colorMagenta
    let frictionColor = b3_colorYellow

    let bodyCapacity = b3GetIdCapacity(world.pointee.bodyIdPool)
    b3SetBitCountAndClear(&world.pointee.debugBodySet, bodyCapacity)

    let jointCapacity = b3GetIdCapacity(world.pointee.jointIdPool)
    b3SetBitCountAndClear(&world.pointee.debugJointSet, jointCapacity)

    let contactCapacity = b3GetIdCapacity(world.pointee.contactIdPool)
    b3SetBitCountAndClear(&world.pointee.debugContactSet, contactCapacity)

    let islandCapacity = b3GetIdCapacity(world.pointee.islandIdPool)
    b3SetBitCountAndClear(&world.pointee.debugIslandSet, islandCapacity)

    var drawContext = DrawContext(world: world, draw: draw)

    withUnsafeMutablePointer(to: &drawContext) { drawContext in
        for i in 0 ..< Int(b3_bodyTypeCount.rawValue) {
            _ = b3DynamicTree_Query(world.pointee.broadPhase.trees[i], draw.pointee.drawingBounds, maskBits, false) {
                DrawQueryCallback($0, $1, UnsafeMutableRawPointer(drawContext))
            }
        }
    }

    let wordCount = world.pointee.debugBodySet.blockCount
    let bits = world.pointee.debugBodySet.bits
    var wordIndex: UInt32 = 0
    while wordIndex < wordCount {
        var word = bits![Int(wordIndex)]
        while word != 0 {
            let ctz = b3CTZ64(word)
            let bodyId = Int32(64 * wordIndex + ctz)

            let body = b3Array_Get(world.pointee.bodies, bodyId)
            let bodySim = b3GetBodySim(world, body)

            if draw.pointee.drawBodyNames && body.pointee.nameId != B3_NULL_NAME {
                let offset = b3Vec3(x: 0.05, y: 0.05, z: 0.05)
                let transform = b3WorldTransform(p: bodySim.pointee.center, q: bodySim.pointee.transform.q)
                let p = b3TransformWorldPoint(transform, offset)
                if let name = b3FindName(world.pointee.names, body.pointee.nameId) {
                    draw.pointee.DrawStringFcn!(p, name, b3_colorWhite, draw.pointee.context)
                }
            }

            if draw.pointee.drawMass {
                var transform = b3WorldTransform(p: bodySim.pointee.center, q: bodySim.pointee.transform.q)
                draw.pointee.DrawTransformFcn!(&transform, draw.pointee.context)

                if body.pointee.type == b3_dynamicBody {
                    let offset = b3Vec3(x: 0.05, y: 0.05, z: 0.05)
                    let p = b3TransformWorldPoint(transform, offset)
                    b3DrawFormat(32) { buffer in
                        // snprintf( buffer, 32, "%.2f", body->mass )
                        buffer.appendFixed(body.pointee.mass, 2)
                        draw.pointee.DrawStringFcn!(p, buffer.string, b3_colorWhite, draw.pointee.context)
                    }
                }
            }

            if draw.pointee.drawSleep {
                if b3GetBodyState(world, body) != nil {
                    var color = b3_colorBlack
                    if body.pointee.sleepThreshold > 0.0 {
                        let ratio = body.pointee.sleepVelocity / body.pointee.sleepThreshold
                        let index = b3ClampInt(b3TruncateToInt32(ratio), 0, 3)
                        color = b3SleepColor(index)
                    }

                    let center = bodySim.pointee.center
                    draw.pointee.DrawPointFcn!(center, 10.0, color, draw.pointee.context)

                    let offset = b3Vec3(x: 0.1, y: 0.1, z: 0.1)
                    let p = b3OffsetPos(center, offset)

                    b3DrawFormat(32) { buffer in
                        // snprintf( buffer, 32, "  %.3f", body->sleepVelocity )
                        buffer.append("  ")
                        buffer.appendFixed(body.pointee.sleepVelocity, 3)
                        draw.pointee.DrawStringFcn!(p, buffer.string, color, draw.pointee.context)
                    }
                }
            }

            if draw.pointee.drawJoints {
                var jointKey = body.pointee.headJointKey
                while jointKey != B3_NULL_INDEX {
                    let jointId = jointKey >> 1
                    let edgeIndex = Int(jointKey & 1)
                    let joint = b3Array_Get(world.pointee.joints, jointId)

                    // avoid double draw
                    if b3GetBit(world.pointee.debugJointSet, jointId) == false {
                        b3DrawJoint(draw, world, joint)
                        b3SetBit(&world.pointee.debugJointSet, jointId)
                    }

                    jointKey = joint.pointee.edges[edgeIndex].nextKey
                }
            }

            let speculativeDistance = B3_SPECULATIVE_DISTANCE
            if draw.pointee.drawContacts && body.pointee.type == b3_dynamicBody && body.pointee.setIndex == b3_awakeSet {
                var contactKey = body.pointee.headContactKey
                while contactKey != B3_NULL_INDEX {
                    let contactId = contactKey >> 1
                    let edgeIndex = Int(contactKey & 1)
                    let contact = b3Array_Get(world.pointee.contacts, contactId)
                    contactKey = contact.pointee.edges[edgeIndex].nextKey

                    if contact.pointee.setIndex != b3_awakeSet || contact.pointee.colorIndex == B3_NULL_INDEX {
                        continue
                    }

                    // avoid double draw
                    if b3GetBit(world.pointee.debugContactSet, contactId) == false {
                        let bodyA = b3Array_Get(world.pointee.bodies, contact.pointee.edges[0].bodyId)
                        let bodySimA = b3GetBodySim(world, bodyA)
                        let bodyB = b3Array_Get(world.pointee.bodies, contact.pointee.edges[1].bodyId)
                        let bodySimB = b3GetBodySim(world, bodyB)

                        for manifoldIndex in 0 ..< Int(contact.pointee.manifoldCount) {
                            let manifold = contact.pointee.manifolds! + manifoldIndex
                            B3_ASSERT(manifold.pointee.pointCount > 0)

                            let normal = manifold.pointee.normal

                            // Average the anchors not the world points so the friction center stays exact far from the origin
                            let contactCenter = draw.pointee.drawAnchorA ? bodySimA.pointee.center : bodySimB.pointee.center
                            var frictionAnchor = b3Vec3_zero
                            var totalWeight: Float = 0.0
                            let invTau: Float = 1.0 / B3_SPECULATIVE_DISTANCE

                            let points = UnsafeMutableRawPointer(b3Address(of: &manifold.pointee.points.storage)).assumingMemoryBound(to: b3ManifoldPoint.self)
                            for pointIndex in 0 ..< Int(manifold.pointee.pointCount) {
                                let mp = points + pointIndex

                                let anchor = draw.pointee.drawAnchorA ? mp.pointee.anchorA : mp.pointee.anchorB
                                let p = b3OffsetPos(contactCenter, anchor)

                                // See similar friction anchor weights in b3PrepareContacts_Mesh.
                                let weight = b3ClampFloat(2.0 - mp.pointee.separation * invTau, B3_MIN_FRICTION_WEIGHT, 1.0)
                                frictionAnchor = b3MulAdd(frictionAnchor, weight, anchor)
                                totalWeight += weight

                                if draw.pointee.drawContactNormals {
                                    let p1 = p
                                    let p2 = b3OffsetPos(p1, b3MulSV(axisScale, normal))
                                    draw.pointee.DrawSegmentFcn!(p1, p2, b3_colorLightGray, draw.pointee.context)

                                    b3DrawFormat(32) { buffer in
                                        // snprintf( buffer, B3_ARRAY_COUNT( buffer ), "   %.2f", 100.0f * mp->separation )
                                        buffer.append("   ")
                                        buffer.appendFixed(100.0 * mp.pointee.separation, 2)
                                        draw.pointee.DrawStringFcn!(p, buffer.string, b3_colorWhite, draw.pointee.context)
                                    }
                                } else if draw.pointee.drawContactForces {
                                    // Hack inv_dt for single step debugging
                                    let inv_dt: Float = world.pointee.inv_dt > 0.0 ? world.pointee.inv_dt : 60.0
                                    let force = mp.pointee.totalNormalImpulse * inv_dt
                                    let p1 = p
                                    let p2 = b3OffsetPos(p1, b3MulSV(draw.pointee.forceScale * force, normal))
                                    draw.pointee.DrawSegmentFcn!(p1, p2, impulseColor, draw.pointee.context)
                                    b3DrawFormat(32) { buffer in
                                        // snprintf( buffer, B3_ARRAY_COUNT( buffer ), "  %.1f", force )
                                        buffer.append("  ")
                                        buffer.appendFixed(force, 1)
                                        draw.pointee.DrawStringFcn!(p1, buffer.string, b3_colorWhite, draw.pointee.context)
                                    }
                                } else if draw.pointee.drawContactFeatures {
                                    b3DrawFormat(32) { buffer in
                                        // snprintf( buffer, B3_ARRAY_COUNT( buffer ), "   %#X", mp->featureId )
                                        buffer.append("   ")
                                        buffer.appendAlternateHex(mp.pointee.featureId)
                                        draw.pointee.DrawStringFcn!(p, buffer.string, b3_colorWhite, draw.pointee.context)
                                    }
                                }

                                if draw.pointee.drawGraphColors {
                                    // graph color
                                    let pointSize: Float = contact.pointee.colorIndex == B3_OVERFLOW_INDEX ? 15.0 : 10.0
                                    draw.pointee.DrawPointFcn!(p, pointSize, b3DrawGraphColor(contact.pointee.colorIndex), draw.pointee.context)
                                    // g_draw.DrawString(point->position, "%d", point->color);
                                } else if mp.pointee.persisted == false {
                                    // Add
                                    draw.pointee.DrawPointFcn!(p, 20.0, addColor, draw.pointee.context)
                                } else if mp.pointee.separation > speculativeDistance {
                                    // Speculative
                                    draw.pointee.DrawPointFcn!(p, 10.0, farColor, draw.pointee.context)
                                } else if mp.pointee.separation > 0.0 {
                                    // Speculative
                                    draw.pointee.DrawPointFcn!(p, 10.0, speculativeColor, draw.pointee.context)
                                } else {
                                    // Persist
                                    draw.pointee.DrawPointFcn!(p, 10.0, persistColor, draw.pointee.context)
                                }
                            }

                            if draw.pointee.drawContactForces {
                                // Hack inv_dt for single step debugging
                                let inv_dt: Float = world.pointee.inv_dt > 0.0 ? world.pointee.inv_dt : 60.0
                                frictionAnchor = b3MulSV(1.0 / totalWeight, frictionAnchor)
                                var p1 = b3OffsetPos(contactCenter, frictionAnchor)
                                let frictionForce = b3MulSV(0.5 * inv_dt, manifold.pointee.frictionImpulse)
                                let p2 = b3OffsetPos(p1, b3MulSV(draw.pointee.forceScale, frictionForce))
                                draw.pointee.DrawSegmentFcn!(p1, p2, frictionColor, draw.pointee.context)
                                draw.pointee.DrawPointFcn!(p1, 5.0, frictionColor, draw.pointee.context)

                                p1 = b3OffsetPos(p1, b3MulSV(0.05 * lengthScale, normal))
                                b3DrawFormat(32) { buffer in
                                    // snprintf( buffer, B3_ARRAY_COUNT( buffer ), "%.2f", b3Length( frictionForce ) )
                                    buffer.appendFixed(b3Length(frictionForce), 2)
                                    draw.pointee.DrawStringFcn!(p1, buffer.string, b3_colorWhite, draw.pointee.context)
                                }
                            }
                        }

                        b3SetBit(&world.pointee.debugContactSet, contactId)
                    }

                    contactKey = contact.pointee.edges[edgeIndex].nextKey
                }
            }

            if draw.pointee.drawIslands {
                let islandId = body.pointee.islandId
                if islandId != B3_NULL_INDEX && b3GetBit(world.pointee.debugIslandSet, islandId) == false {
                    let island = world.pointee.islands.data! + Int(islandId)
                    if island.pointee.setIndex == B3_NULL_INDEX {
                        // As in C, this skips clearing the bit below.
                        continue
                    }

                    var shapeCount: Int32 = 0
                    var aabb = b3AABB(
                        lowerBound: b3Vec3(x: FLT_MAX, y: FLT_MAX, z: FLT_MAX),
                        upperBound: b3Vec3(x: -FLT_MAX, y: -FLT_MAX, z: -FLT_MAX)
                    )

                    for b in 0 ..< Int(island.pointee.bodies.count) {
                        let islandBodyId = island.pointee.bodies.data![b]
                        let islandBody = b3Array_Get(world.pointee.bodies, islandBodyId)
                        var shapeId = islandBody.pointee.headShapeId
                        while shapeId != B3_NULL_INDEX {
                            let shape = b3Array_Get(world.pointee.shapes, shapeId)
                            aabb = b3AABB_Union(aabb, world.pointee.fatAABBs.data![Int(shapeId)])
                            shapeCount += 1
                            shapeId = shape.pointee.nextShapeId
                        }
                    }

                    if shapeCount > 0 {
                        draw.pointee.DrawBoundsFcn!(&aabb, b3_colorOrangeRed, draw.pointee.context)
                    }

                    b3SetBit(&world.pointee.debugIslandSet, islandId)
                }
            }

            // Clear the smallest set bit
            word = word & (word - 1)
        }
        wordIndex += 1
    }

    let lengthUnits = b3GetLengthUnitsPerMeter()
    let offset = b3Vec3(x: 0.002 * lengthUnits, y: 0.002 * lengthUnits, z: 0.002 * lengthUnits)
    b3DrawFormat(32) { buffer in
        for i in 0 ..< Int(world.pointee.workerCount) {
            let taskContext = world.pointee.taskContexts.data! + i
            let pointCount = Int(taskContext.pointee.pointCount)
            let points = UnsafeMutableRawPointer(b3Address(of: &taskContext.pointee.points.storage)).assumingMemoryBound(to: b3DebugPoint.self)
            for j in 0 ..< pointCount {
                let point = points + j
                let p = point.pointee.p
                draw.pointee.DrawPointFcn!(p, 5.0, point.pointee.color, draw.pointee.context)
                // snprintf( buffer, 32, "   %d, %.2f", point->label, point->value )
                buffer.reset()
                buffer.append("   ")
                buffer.appendInt(point.pointee.label)
                buffer.append(", ")
                buffer.appendFixed(point.pointee.value, 2)
                let ps = b3OffsetPos(p, offset)
                draw.pointee.DrawStringFcn!(ps, buffer.string, point.pointee.color, draw.pointee.context)
            }

            let lineCount = Int(taskContext.pointee.lineCount)
            let lines = UnsafeMutableRawPointer(b3Address(of: &taskContext.pointee.lines.storage)).assumingMemoryBound(to: b3DebugLine.self)
            for j in 0 ..< lineCount {
                let line = lines + j
                let p1 = line.pointee.p1
                let p2 = line.pointee.p2
                draw.pointee.DrawSegmentFcn!(p1, p2, line.pointee.color, draw.pointee.context)
                draw.pointee.DrawPointFcn!(p1, 10.0, line.pointee.color, draw.pointee.context)
                // snprintf( buffer, 32, "%d", line->label )
                buffer.reset()
                buffer.appendInt(line.pointee.label)
                let ps = b3OffsetPos(p1, offset)
                draw.pointee.DrawStringFcn!(ps, buffer.string, line.pointee.color, draw.pointee.context)
            }
        }
    }
}

// MARK: Colors

/// C's `graphColors[B3_GRAPH_COLOR_COUNT]`, local to `b3World_Draw` and
/// `b3DrawJoint`. Not `b3GetGraphColor`'s palette.
private let b3_drawGraphColors: FixedArray24<b3HexColor> = {
    let colors = (
        b3_colorRed, b3_colorOrange, b3_colorYellow, b3_colorGreen, b3_colorCyan, b3_colorBlue,
        b3_colorViolet, b3_colorPink, b3_colorChocolate, b3_colorGoldenRod, b3_colorCoral, b3_colorRosyBrown,
        b3_colorAqua, b3_colorPeru, b3_colorLime, b3_colorGold, b3_colorPlum, b3_colorSnow,
        b3_colorTeal, b3_colorKhaki, b3_colorSalmon, b3_colorPeachPuff, b3_colorHoneyDew, b3_colorBlack
    )
    var array = FixedArray24(repeating: b3HexColor(rawValue: 0))
    array.storage = colors
    return array
}()

/// `graphColors[index]`.
@inline(__always)
func b3DrawGraphColor(_ index: Int32) -> b3HexColor {
    b3_drawGraphColors[Int(index)]
}

/// `b3World_Draw`'s `colors[4]` for sleep: `{ b3_colorBlue, b3_colorSkyBlue, b3_colorOrange, b3_colorRed }`.
@inline(__always)
private func b3SleepColor(_ index: Int32) -> b3HexColor {
    switch index {
    case 0: return b3_colorBlue
    case 1: return b3_colorSkyBlue
    case 2: return b3_colorOrange
    default: return b3_colorRed
    }
}

// MARK: snprintf

/// C's `char buffer[size]` written by `snprintf`, for the formats Box3D's
/// drawing uses: text, `%d`, `%#X`, `%.Nf` and `%g`. A float is formatted
/// from its exact decimal value, rounded to nearest with ties to even, as
/// glibc and Apple's libc do. Output past `size - 1` characters is cut,
/// and the buffer stays nul terminated, as `snprintf` does.
struct b3DrawFormatBuffer {
    let buffer: UnsafeMutablePointer<CChar>
    let size: Int

    /// The length the whole output would have: `snprintf`'s result.
    var length: Int = 0

    /// The nul-terminated text.
    var string: UnsafePointer<CChar> {
        UnsafePointer(buffer)
    }

    init(_ buffer: UnsafeMutablePointer<CChar>, _ size: Int) {
        self.buffer = buffer
        self.size = size
        buffer[0] = 0
    }

    /// Start over, as a new `snprintf` into the same buffer.
    mutating func reset() {
        length = 0
        buffer[0] = 0
    }

    mutating func appendCharacter(_ c: UInt8) {
        if length < size - 1 {
            buffer[length] = CChar(bitPattern: c)
            buffer[length + 1] = 0
        }
        length += 1
    }

    mutating func append(_ text: StaticString) {
        text.withUTF8Buffer { utf8 in
            for c in utf8 {
                appendCharacter(c)
            }
        }
    }

    private mutating func appendDigit(_ d: UInt8) {
        appendCharacter(UInt8(ascii: "0") + d)
    }

    /// `%d`
    mutating func appendInt(_ value: Int32) {
        var magnitude = value.magnitude
        if value < 0 {
            appendCharacter(UInt8(ascii: "-"))
        }

        var digits: (UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8) = (0, 0, 0, 0, 0, 0, 0, 0, 0, 0)
        var count = 0
        withUnsafeMutableBytes(of: &digits) { digits in
            repeat {
                digits[count] = UInt8(magnitude % 10)
                magnitude /= 10
                count += 1
            } while magnitude != 0
        }

        withUnsafeBytes(of: &digits) { digits in
            var i = count - 1
            while i >= 0 {
                appendDigit(digits[i])
                i -= 1
            }
        }
    }

    /// `%#X`: upper-case hexadecimal with a `0X` prefix, except zero, which
    /// is `0`.
    mutating func appendAlternateHex(_ value: UInt32) {
        if value == 0 {
            appendCharacter(UInt8(ascii: "0"))
            return
        }

        append("0X")
        var shift = 28
        while shift > 0 && (value >> UInt32(shift)) & 0xF == 0 {
            shift -= 4
        }
        while shift >= 0 {
            let d = UInt8((value >> UInt32(shift)) & 0xF)
            appendCharacter(d < 10 ? UInt8(ascii: "0") + d : UInt8(ascii: "A") + d - 10)
            shift -= 4
        }
    }

    /// The sign, and `inf` or `nan`; true if that is the whole number. Apple's
    /// libc prints a nan without its sign, and glibc with it (`-nan`).
    private mutating func appendSpecial(_ value: Float) -> Bool {
        #if os(macOS) || os(iOS) || os(tvOS) || os(watchOS) || os(visionOS)
        if value.isNaN {
            append("nan")
            return true
        }
        #endif

        if value.sign == .minus {
            appendCharacter(UInt8(ascii: "-"))
        }

        if value.isNaN {
            append("nan")
            return true
        }

        if value.isInfinite {
            append("inf")
            return true
        }

        return false
    }

    /// `%.Nf`, with `precision` N.
    mutating func appendFixed(_ value: Float, _ precision: Int) {
        if appendSpecial(value) {
            return
        }

        b3WithExactDecimal(value) { digits, count, point in
            b3RoundDecimal(digits, &count, &point, point + precision)
            appendFixedDigits(digits, count, point, precision, false)
        }
    }

    /// `%g`: six significant digits, in `%e` style when the exponent is
    /// below -4 or at least six, else in `%f` style, without trailing zeros.
    mutating func appendGeneral(_ value: Float) {
        if appendSpecial(value) {
            return
        }

        let P = 6

        b3WithExactDecimal(value) { digits, count, point in
            var X = 0
            var tieDown = false
            if count > 0 {
                tieDown = b3RoundDecimal(digits, &count, &point, P)
                X = point - 1
            }

            if P > X && X >= -4 {
                // Rounding to P - 1 - X decimals is rounding to P digits, done above.
                appendFixedDigits(digits, count, point, P - 1 - X, true)
                return
            }

            // %e style: one digit, the point and P - 1 digits, trailing zeros removed
            appendDigit(count > 0 ? digits[0] : 0)

            var last = P - 1
            #if os(macOS) || os(iOS) || os(tvOS) || os(watchOS) || os(visionOS)
            // Apple's libc keeps the trailing zeros of an exact tie it
            // rounded down (1369005 is 1.36900e+06); glibc removes them.
            let removeZeros = tieDown == false
            #else
            let removeZeros = true
            #endif
            while removeZeros && last > 0 && (last >= count || digits[last] == 0) {
                last -= 1
            }

            if last > 0 {
                appendCharacter(UInt8(ascii: "."))
                var j = 1
                while j <= last {
                    appendDigit(j < count ? digits[j] : 0)
                    j += 1
                }
            }

            appendCharacter(UInt8(ascii: "e"))
            appendCharacter(X < 0 ? UInt8(ascii: "-") : UInt8(ascii: "+"))
            let exponent = X < 0 ? -X : X
            if exponent < 10 {
                appendDigit(0)
            }
            appendInt(Int32(exponent))
        }
    }

    /// The digits of 0.d0d1d2... × 10^point in `%f` style with `precision`
    /// decimals, the digits past `count` being zeros.
    private mutating func appendFixedDigits(
        _ digits: UnsafeMutablePointer<UInt8>, _ count: Int, _ point: Int, _ precision: Int, _ removeTrailingZeros: Bool
    ) {
        if point <= 0 {
            appendDigit(0)
        } else {
            var i = 0
            while i < point {
                appendDigit(i < count ? digits[i] : 0)
                i += 1
            }
        }

        var decimals = precision
        if removeTrailingZeros {
            while decimals > 0 {
                let index = point + decimals - 1
                if index >= 0 && index < count && digits[index] != 0 {
                    break
                }
                decimals -= 1
            }
        }

        if decimals > 0 {
            appendCharacter(UInt8(ascii: "."))
            var j = 0
            while j < decimals {
                let index = point + j
                appendDigit(index >= 0 && index < count ? digits[index] : 0)
                j += 1
            }
        }
    }
}

/// C's `char buffer[size]` for `snprintf`, on the stack.
@inline(__always)
func b3DrawFormat(_ size: Int, _ body: (inout b3DrawFormatBuffer) -> Void) {
    withUnsafeTemporaryAllocation(of: CChar.self, capacity: size) { storage in
        var buffer = b3DrawFormatBuffer(storage.baseAddress!, size)
        body(&buffer)
    }
}

/// The exact decimal value of a finite float's magnitude, which `printf`
/// receives promoted to double without change: `count` digits, most
/// significant first and nonzero, with the value 0.d0d1d2... × 10^point.
/// Zero has no digits.
private func b3WithExactDecimal(
    _ value: Float, _ body: (UnsafeMutablePointer<UInt8>, inout Int, inout Int) -> Void
) {
    // 2^104 × 2^24 has 39 digits; 2^24 × 5^149 has 112.
    withUnsafeTemporaryAllocation(of: UInt8.self, capacity: 128) { storage in
        let digits = storage.baseAddress!

        let bits = value.bitPattern & 0x7FFF_FFFF
        let biasedExponent = Int(bits >> 23)
        let fraction = bits & 0x007F_FFFF

        var count = 0
        var point = 0

        if bits != 0 {
            // value = m × 2^e
            var m: UInt32
            let e: Int
            if biasedExponent == 0 {
                m = fraction
                e = -149
            } else {
                m = fraction | 0x0080_0000
                e = biasedExponent - 150
            }

            // The integer m × 2^e, or m × 5^-e = value × 10^-e, least significant digit first
            while m != 0 {
                digits[count] = UInt8(m % 10)
                m /= 10
                count += 1
            }

            let factor: UInt32 = e >= 0 ? 2 : 5
            var n = e >= 0 ? e : -e
            while n > 0 {
                var carry: UInt32 = 0
                var i = 0
                while i < count {
                    let v = UInt32(digits[i]) * factor + carry
                    digits[i] = UInt8(v % 10)
                    carry = v / 10
                    i += 1
                }
                while carry != 0 {
                    digits[count] = UInt8(carry % 10)
                    carry /= 10
                    count += 1
                }
                n -= 1
            }

            // Most significant first
            var lo = 0
            var hi = count - 1
            while lo < hi {
                let t = digits[lo]
                digits[lo] = digits[hi]
                digits[hi] = t
                lo += 1
                hi -= 1
            }

            // Trailing zeros (from × 2^e) carry no information: drop them, so
            // `count` counts significant digits.
            point = e >= 0 ? count : count + e
            while count > 0 && digits[count - 1] == 0 {
                count -= 1
            }
        }

        body(digits, &count, &point)
    }
}

/// Round 0.d0d1d2... × 10^point to its first `keep` digits, to nearest with
/// ties to even. A carry out of the first digit moves the point. Returns
/// whether the value was a tie, rounded down.
@discardableResult
private func b3RoundDecimal(_ digits: UnsafeMutablePointer<UInt8>, _ count: inout Int, _ point: inout Int, _ keep: Int) -> Bool {
    if keep >= count {
        return false
    }

    if keep < 0 {
        // Below half of the last place kept: zero
        count = 0
        return false
    }

    var tie = false

    let first = digits[keep]
    var roundUp: Bool
    if first > 5 {
        roundUp = true
    } else if first < 5 {
        roundUp = false
    } else {
        roundUp = false
        var i = keep + 1
        while i < count {
            if digits[i] != 0 {
                roundUp = true
                break
            }
            i += 1
        }

        if roundUp == false {
            // A tie: to even
            tie = true
            roundUp = keep > 0 && digits[keep - 1] & 1 == 1
        }
    }

    count = keep

    if roundUp {
        var i = keep - 1
        while i >= 0 {
            if digits[i] == 9 {
                digits[i] = 0
                i -= 1
            } else {
                digits[i] += 1
                break
            }
        }

        if i < 0 {
            // Carry out of the first digit: 0.999 becomes 1.000
            digits[0] = 1
            if count == 0 {
                count = 1
            }
            point += 1
        }
    }

    return tie && roundUp == false
}

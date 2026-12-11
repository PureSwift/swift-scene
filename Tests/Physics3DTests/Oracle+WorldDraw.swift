//
//  Oracle+WorldDraw.swift
//  Physics3DTests
//
//  Debug drawing in both libraries, recorded: every `b3DebugDraw` callback
//  call with its arguments' bytes (a string's text), and every debug shape
//  the worlds make and destroy through `createDebugShape` and
//  `destroyDebugShape`, in order. A `DrawDConfig` is one `b3DebugDraw`'s
//  settings, made the same for both libraries.
//
//  The recorders are globals: the callbacks are C function pointers and
//  `@convention(thin)` functions, which capture nothing. The world suites
//  run one test at a time.
//

import CBox3D
import CBox3DInternal
@testable import Physics3D
import Testing

/// One recorded callback call.
struct DrawDCall: Equatable, CustomStringConvertible {
    var kind: String
    var arguments: [UInt8]
    var text: String? = nil

    var description: String {
        text.map { "\(kind) \(arguments) \"\($0)\"" } ?? "\(kind) \(arguments)"
    }
}

/// What a library's drawing did.
final class DrawDRecorder {
    var calls: [DrawDCall] = []
    /// `createDebugShape` calls, each with the shape it was given.
    var created: [DrawDCall] = []
    /// `destroyDebugShape` calls: the user shapes destroyed.
    var destroyed: [UInt] = []
    /// The user shape the next `createDebugShape` returns: not a real
    /// pointer, a number both libraries hand out in the same order.
    var nextUserShape: UInt = 0x10_0000
    /// The kinds of call made since the last `reset`, with a count of each.
    var seen: [String: Int] = [:]

    /// Forgets everything, for a new scene.
    func reset() {
        calls.removeAll()
        created.removeAll()
        destroyed.removeAll()
        seen.removeAll()
    }

    func add(_ kind: String, _ parts: [UInt8]..., text: String? = nil) {
        calls.append(DrawDCall(kind: kind, arguments: parts.flatMap { $0 }, text: text))
        seen[kind, default: 0] += 1
    }

    /// `createDebugShape` for a shape of `type` with the union member at
    /// `member`: records the shape and the member's bytes.
    func create(_ shapeId: [UInt8], _ type: UInt32, _ member: UnsafeRawPointer?) -> UnsafeMutableRawPointer? {
        var payload: [UInt8] = []
        if let member {
            let size: Int
            switch Physics3D.b3ShapeType(rawValue: type) {
            case Physics3D.b3_capsuleShape: size = MemoryLayout<Physics3D.b3Capsule>.size
            case Physics3D.b3_compoundShape: size = MemoryLayout<Physics3D.b3CompoundData>.size
            case Physics3D.b3_heightShape: size = MemoryLayout<Physics3D.b3HeightFieldData>.size
            case Physics3D.b3_hullShape: size = MemoryLayout<Physics3D.b3HullData>.size
            case Physics3D.b3_sphereShape: size = MemoryLayout<Physics3D.b3Sphere>.size
            default:
                // b3Mesh: its data pointer differs between the libraries; its scale doesn't.
                size = 0
                payload = bytes(member.load(fromByteOffset: MemoryLayout<Physics3D.b3Mesh>.offset(of: \.scale)!, as: Physics3D.b3Vec3.self))
            }
            payload += Array(UnsafeRawBufferPointer(start: member, count: size))
        }
        created.append(DrawDCall(kind: "createDebugShape", arguments: shapeId + bytes(type) + [member == nil ? 0 : 1] + payload))
        nextUserShape += 16
        return UnsafeMutableRawPointer(bitPattern: nextUserShape)
    }

    /// The first difference from `other`'s record, or nil.
    func difference(_ other: DrawDRecorder) -> String? {
        if let d = Self.difference("calls", calls, other.calls) {
            return d
        }
        if let d = Self.difference("created", created, other.created) {
            return d
        }
        if destroyed != other.destroyed {
            return "destroyed \(destroyed), C's \(other.destroyed)"
        }
        return nil
    }

    private static func difference(_ name: String, _ a: [DrawDCall], _ b: [DrawDCall]) -> String? {
        for i in 0 ..< min(a.count, b.count) where a[i] != b[i] {
            return "\(name)[\(i)] of \(a.count): \(a[i]), C's \(b[i])"
        }
        if a.count != b.count {
            let n = min(a.count, b.count)
            return "\(name) count \(a.count), C's \(b.count), first extra \(a.count > n ? a[n] : b[n])"
        }
        return nil
    }
}

/// Physics3D's drawing.
nonisolated(unsafe) let drawDOurs = DrawDRecorder()
/// Box3D's drawing.
nonisolated(unsafe) let drawDTheirs = DrawDRecorder()

/// The text of a C string.
private func drawDText(_ s: UnsafePointer<CChar>?) -> String {
    s.map { String(cString: $0) } ?? "(null)"
}

// MARK: Debug shapes

/// Installs the recording `createDebugShape` and `destroyDebugShape` in
/// both worlds, as a world definition would.
func drawDInstallDebugShapes(_ world: Physics3D.b3WorldId, _ cWorld: CBox3D.b3WorldId) {
    let s = Physics3D.b3_worlds + (Int(world.index1) - 1)
    s.pointee.createDebugShape = { debugShape, _ in
        let d = debugShape!.pointee
        return drawDOurs.create(bytes(d.shapeId), d.type.rawValue, d.storage)
    }
    s.pointee.destroyDebugShape = { userShape, _ in
        drawDOurs.destroyed.append(UInt(bitPattern: userShape))
    }

    // Box3D's world read with Physics3D's layout: store C function pointers
    // at the callbacks' offsets.
    let create: @convention(c) (UnsafePointer<CBox3D.b3DebugShape>?, UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? = { debugShape, _ in
        let d = debugShape!
        // The union is one pointer after the id and the type.
        let member = UnsafeRawPointer(d).load(fromByteOffset: MemoryLayout<Physics3D.b3DebugShape>.offset(of: \.storage)!, as: UnsafeRawPointer?.self)
        return drawDTheirs.create(bytes(d.pointee.shapeId), d.pointee.type.rawValue, member)
    }
    let destroy: @convention(c) (UnsafeMutableRawPointer?, UnsafeMutableRawPointer?) -> Void = { userShape, _ in
        drawDTheirs.destroyed.append(UInt(bitPattern: userShape))
    }
    let c = UnsafeMutableRawPointer(C.world(cWorld))
    c.storeBytes(of: create, toByteOffset: MemoryLayout<Physics3D.b3World>.offset(of: \.createDebugShape)!, as: (@convention(c) (UnsafePointer<CBox3D.b3DebugShape>?, UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer?).self)
    c.storeBytes(of: destroy, toByteOffset: MemoryLayout<Physics3D.b3World>.offset(of: \.destroyDebugShape)!, as: (@convention(c) (UnsafeMutableRawPointer?, UnsafeMutableRawPointer?) -> Void).self)
}

// MARK: Draw settings

/// A `b3DebugDraw`'s settings.
struct DrawDConfig: CustomStringConvertible {
    var bounds = Physics3D.b3AABB(lowerBound: Physics3D.b3Vec3(x: -1e9, y: -1e9, z: -1e9), upperBound: Physics3D.b3Vec3(x: 1e9, y: 1e9, z: 1e9))
    var maskBits = UInt64.max
    var forceScale: Float = 0.01
    var jointScale: Float = 1
    var drawShapes = true
    var drawJoints = true
    var drawJointExtras = false
    var drawBounds = false
    var drawMass = false
    var drawSleep = false
    var drawBodyNames = false
    var drawContacts = false
    var drawAnchorA = false
    var drawGraphColors = false
    var drawContactFeatures = false
    var drawContactNormals = false
    var drawContactForces = false
    var drawIslands = false

    /// Every flag on.
    static var all: DrawDConfig {
        var c = DrawDConfig()
        c.drawJointExtras = true
        c.drawBounds = true
        c.drawMass = true
        c.drawSleep = true
        c.drawBodyNames = true
        c.drawContacts = true
        c.drawGraphColors = true
        c.drawContactForces = true
        c.drawIslands = true
        return c
    }

    /// Random flags, bounds that cover all of a scene or part of it, and a
    /// random mask.
    static func random(_ r: inout Random, extent: Float) -> DrawDConfig {
        var c = DrawDConfig()
        switch r.int(0 ... 3) {
        case 0:
            break
        case 1:
            let lower = r.vec3(-extent ... extent)
            let size = r.vec3(0.5 ... extent)
            c.bounds = Physics3D.b3AABB(lowerBound: lower, upperBound: Physics3D.b3Add(lower, size))
        case 2:
            c.bounds = Physics3D.b3AABB(
                lowerBound: Physics3D.b3Vec3(x: -extent, y: -2, z: -extent), upperBound: Physics3D.b3Vec3(x: 0, y: 2 * extent, z: extent)
            )
        default:
            // Nothing inside.
            c.bounds = Physics3D.b3AABB(lowerBound: Physics3D.b3Vec3(x: 1e6, y: 1e6, z: 1e6), upperBound: Physics3D.b3Vec3(x: 1e6 + 1, y: 1e6 + 1, z: 1e6 + 1))
        }
        c.maskBits = r.int(0 ... 2) == 0 ? UInt64(r.int(1 ... 15)) : UInt64.max
        c.forceScale = r.float(0 ... 0.1)
        c.jointScale = r.float(0 ... 3)
        c.drawShapes = r.int(0 ... 3) != 0
        c.drawJoints = r.int(0 ... 3) != 0
        c.drawJointExtras = r.bool()
        c.drawBounds = r.bool()
        c.drawMass = r.bool()
        c.drawSleep = r.bool()
        c.drawBodyNames = r.bool()
        c.drawContacts = r.bool()
        c.drawAnchorA = r.bool()
        c.drawGraphColors = r.bool()
        c.drawContactFeatures = r.bool()
        c.drawContactNormals = r.bool()
        c.drawContactForces = r.bool()
        c.drawIslands = r.bool()
        return c
    }

    var description: String {
        var flags: [String] = []
        if drawShapes { flags.append("shapes") }
        if drawJoints { flags.append("joints") }
        if drawJointExtras { flags.append("jointExtras") }
        if drawBounds { flags.append("bounds") }
        if drawMass { flags.append("mass") }
        if drawSleep { flags.append("sleep") }
        if drawBodyNames { flags.append("names") }
        if drawContacts { flags.append("contacts") }
        if drawAnchorA { flags.append("anchorA") }
        if drawGraphColors { flags.append("graphColors") }
        if drawContactFeatures { flags.append("features") }
        if drawContactNormals { flags.append("normals") }
        if drawContactForces { flags.append("forces") }
        if drawIslands { flags.append("islands") }
        return "draw [\(flags.joined(separator: " "))] mask \(maskBits) bounds \(bounds)"
    }

    /// Physics3D's `b3DebugDraw`, recording into `drawDOurs`.
    var ours: Physics3D.b3DebugDraw {
        var d = settings
        d.DrawShapeFcn = { userShape, transform, color, _ in
            drawDOurs.add("shape", bytes(UInt(bitPattern: userShape)), bytes(transform.pointee), bytes(color.rawValue))
        }
        d.DrawSegmentFcn = { p1, p2, color, _ in
            drawDOurs.add("segment", bytes(p1), bytes(p2), bytes(color.rawValue))
        }
        d.DrawTransformFcn = { transform, _ in
            drawDOurs.add("transform", bytes(transform.pointee))
        }
        d.DrawPointFcn = { p, size, color, _ in
            drawDOurs.add("point", bytes(p), bytes(size), bytes(color.rawValue))
        }
        d.DrawSphereFcn = { p, radius, color, alpha, _ in
            drawDOurs.add("sphere", bytes(p), bytes(radius), bytes(color.rawValue), bytes(alpha))
        }
        d.DrawCapsuleFcn = { p1, p2, radius, color, alpha, _ in
            drawDOurs.add("capsule", bytes(p1), bytes(p2), bytes(radius), bytes(color.rawValue), bytes(alpha))
        }
        d.DrawBoundsFcn = { aabb, color, _ in
            drawDOurs.add("bounds", bytes(aabb.pointee), bytes(color.rawValue))
        }
        d.DrawBoxFcn = { extents, transform, color, _ in
            drawDOurs.add("box", bytes(extents), bytes(transform.pointee), bytes(color.rawValue))
        }
        d.DrawStringFcn = { p, s, color, _ in
            drawDOurs.add("string", bytes(p), bytes(color.rawValue), text: drawDText(s))
        }
        return d
    }

    /// Box3D's `b3DebugDraw`, recording into `drawDTheirs`.
    var theirs: CBox3D.b3DebugDraw {
        var d: CBox3D.b3DebugDraw = reinterpret(settings)
        d.DrawShapeFcn = { userShape, transform, color, _ in
            drawDTheirs.add("shape", bytes(UInt(bitPattern: userShape)), bytes(transform), bytes(color.rawValue))
        }
        d.DrawSegmentFcn = { p1, p2, color, _ in
            drawDTheirs.add("segment", bytes(p1), bytes(p2), bytes(color.rawValue))
        }
        d.DrawTransformFcn = { transform, _ in
            drawDTheirs.add("transform", bytes(transform))
        }
        d.DrawPointFcn = { p, size, color, _ in
            drawDTheirs.add("point", bytes(p), bytes(size), bytes(color.rawValue))
        }
        d.DrawSphereFcn = { p, radius, color, alpha, _ in
            drawDTheirs.add("sphere", bytes(p), bytes(radius), bytes(color.rawValue), bytes(alpha))
        }
        d.DrawCapsuleFcn = { p1, p2, radius, color, alpha, _ in
            drawDTheirs.add("capsule", bytes(p1), bytes(p2), bytes(radius), bytes(color.rawValue), bytes(alpha))
        }
        d.DrawBoundsFcn = { aabb, color, _ in
            drawDTheirs.add("bounds", bytes(aabb), bytes(color.rawValue))
        }
        d.DrawBoxFcn = { extents, transform, color, _ in
            drawDTheirs.add("box", bytes(extents), bytes(transform), bytes(color.rawValue))
        }
        d.DrawStringFcn = { p, s, color, _ in
            drawDTheirs.add("string", bytes(p), bytes(color.rawValue), text: drawDText(s))
        }
        return d
    }

    /// The settings without callbacks.
    private var settings: Physics3D.b3DebugDraw {
        var d = Physics3D.b3DefaultDebugDraw()
        d.drawingBounds = bounds
        d.forceScale = forceScale
        d.jointScale = jointScale
        d.drawShapes = drawShapes
        d.drawJoints = drawJoints
        d.drawJointExtras = drawJointExtras
        d.drawBounds = drawBounds
        d.drawMass = drawMass
        d.drawSleep = drawSleep
        d.drawBodyNames = drawBodyNames
        d.drawContacts = drawContacts
        d.drawAnchorA = drawAnchorA
        d.drawGraphColors = drawGraphColors
        d.drawContactFeatures = drawContactFeatures
        d.drawContactNormals = drawContactNormals
        d.drawContactForces = drawContactForces
        d.drawIslands = drawIslands
        d.context = nil
        return d
    }
}

// MARK: Drawing a scene

extension StepScene {

    /// Draws both worlds with `config` and compares the calls, the debug
    /// shapes made and destroyed, and the worlds after (the draw's bit sets
    /// among them). Returns whether they are the same.
    @discardableResult
    func expectSameDrawing(_ config: DrawDConfig, _ comment: String, sourceLocation: SourceLocation = #_sourceLocation) -> Bool {
        // The debug shapes made and destroyed accumulate over a scene.
        drawDOurs.calls.removeAll()
        drawDTheirs.calls.removeAll()
        var ours = config.ours
        var theirs = config.theirs
        Physics3D.b3World_Draw(world, &ours, config.maskBits)
        CBox3D.b3World_Draw(cWorld, &theirs, config.maskBits)
        if let d = drawDOurs.difference(drawDTheirs) {
            Issue.record("\(comment), \(config): \(d)", sourceLocation: sourceLocation)
            return false
        }
        return expectSame("\(comment): after \(config)", sourceLocation: sourceLocation)
    }

    /// Fills both worlds' first task context with the same debug points and
    /// lines, which `b3World_Draw` draws last.
    func addDebugPoints(_ r: inout Random) {
        let s = Physics3D.b3_worlds + (Int(world.index1) - 1)
        let c = C.world(cWorld)
        let pointCount = Int32(r.int(0 ... 6))
        let lineCount = Int32(r.int(0 ... 6))
        var points: [Physics3D.b3DebugPoint] = []
        var lines: [Physics3D.b3DebugLine] = []
        for _ in 0 ..< pointCount {
            let value: Float
            switch r.int(0 ... 5) {
            case 0: value = r.float(-1e9 ... 1e9)
            case 1: value = r.float(-1 ... 1) * 1e-6
            case 2: value = [Float.nan, .infinity, -.infinity, 0, -0.0, 0.005, 0.015, 0.125, 1e30, -3e38][r.int(0 ... 9)]
            default: value = r.float(-100 ... 100)
            }
            points.append(Physics3D.b3DebugPoint(p: r.vec3(-10 ... 10), label: Int32(truncatingIfNeeded: r.next()), value: value, color: Physics3D.b3HexColor(rawValue: UInt32(truncatingIfNeeded: r.next()) & 0xFF_FFFF)))
        }
        for _ in 0 ..< lineCount {
            lines.append(Physics3D.b3DebugLine(p1: r.vec3(-10 ... 10), p2: r.vec3(-10 ... 10), label: Int32(truncatingIfNeeded: r.next()), color: Physics3D.b3HexColor(rawValue: UInt32(truncatingIfNeeded: r.next()) & 0xFF_FFFF)))
        }
        for w in [s, c] {
            let context = w.pointee.taskContexts.data!
            context.pointee.pointCount = pointCount
            context.pointee.lineCount = lineCount
            for (i, p) in points.enumerated() {
                context.pointee.points[i] = p
            }
            for (i, l) in lines.enumerated() {
                context.pointee.lines[i] = l
            }
        }
    }

    /// Names some bodies and gives some shapes custom colors, in both worlds.
    func decorate(_ r: inout Random) {
        for (k, body) in bodies.enumerated() where r.int(0 ... 2) == 0 {
            let name = r.int(0 ... 4) == 0 ? "" : "body \(k) \(r.int(0 ... 999))"
            Physics3D.b3Body_SetName(body.ids.0, name)
            CBox3D.b3Body_SetName(body.ids.1, name)
        }
        for body in bodies {
            // A compound's materials are its children's: Box3D asserts.
            for shape in body.shapes where Physics3D.b3Shape_GetType(shape.0) != Physics3D.b3_compoundShape && r.int(0 ... 4) == 0 {
                var material = Physics3D.b3Shape_GetSurfaceMaterial(shape.0)
                material.customColor = r.bool() ? UInt32(truncatingIfNeeded: r.next()) : 0
                Physics3D.b3Shape_SetSurfaceMaterial(shape.0, material)
                CBox3D.b3Shape_SetSurfaceMaterial(shape.1, reinterpret(material))
            }
        }
    }
}

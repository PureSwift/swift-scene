//
//  JointADrawTests.swift
//  Physics3DTests
//
//  The debug draw of the revolute, prismatic, weld, parallel and motion lock
//  joints against Box3D's: seeded joint sims (frames, limits, locks, scales
//  and body transforms of every kind) drawn by both libraries through
//  callbacks that record each call and its arguments' bits, compared in order.
//

import CBox3D
import CBox3DInternal
@testable import Physics3D
import Testing

@Suite struct JointADrawTests {

    @Test(arguments: 0 ..< UInt64(16))
    func drawIsBox3Ds(seed: UInt64) {
        var r = Random(seed: 53_000 &+ seed)
        for _ in 0 ..< 200 {
            let kind = jointAKinds[r.int(0 ... jointAKinds.count - 1)]
            var sim = Physics3D.b3JointSim()
            sim.type = jointAType(kind)
            sim.localFrameA = r.transform(-3 ... 3)
            sim.localFrameB = r.transform(-3 ... 3)
            // The union holds the fields the draw reads.
            switch kind {
            case 2:
                var lock = Physics3D.b3MotionLockJoint()
                lock.lockLinear[0] = r.bool()
                lock.lockLinear[1] = r.bool()
                lock.lockLinear[2] = r.bool()
                lock.lockRotationXY = r.bool()
                sim.motionLockJoint = lock
            case 7:
                var joint = Physics3D.b3PrismaticJoint()
                joint.enableLimit = r.bool()
                joint.lowerTranslation = r.float(-3 ... 0)
                joint.upperTranslation = r.float(0 ... 3)
                sim.prismaticJoint = joint
            case 8:
                var joint = Physics3D.b3RevoluteJoint()
                joint.enableLimit = r.bool()
                joint.lowerAngle = r.float(-3 ... 0)
                joint.upperAngle = r.float(0 ... 3)
                sim.revoluteJoint = joint
            default:
                break
            }
            let transformA = r.transform(-10 ... 10)
            let transformB = r.transform(-10 ... 10)
            let scale = r.float(0.1 ... 3)

            let theirs = JointADrawRecorder()
            let ours = JointADrawRecorder()
            withUnsafeMutablePointer(to: &sim) { base in
                var cDraw = theirs.cDraw()
                let rawBase = UnsafeMutableRawPointer(base)
                let cA = reinterpret(transformA, as: CBox3D.b3WorldTransform.self)
                let cB = reinterpret(transformB, as: CBox3D.b3WorldTransform.self)
                let saved = bytes(base.pointee)
                switch kind {
                case 2: CBox3DInternal.b3DrawMotionLockJoint(&cDraw, rawBase, cA, cB, scale)
                case 5: CBox3DInternal.b3DrawParallelJoint(&cDraw, rawBase, cA, cB, scale)
                case 7: CBox3DInternal.b3DrawPrismaticJoint(&cDraw, rawBase, cA, cB, scale)
                case 8: CBox3DInternal.b3DrawRevoluteJoint(&cDraw, rawBase, cA, cB, scale)
                default: CBox3DInternal.b3DrawWeldJoint(&cDraw, rawBase, cA, cB, scale)
                }
                #expect(saved == bytes(base.pointee), "Box3D's draw changed the joint")

                var sDraw = ours.sDraw()
                switch kind {
                case 2: Physics3D.b3DrawMotionLockJoint(&sDraw, base, transformA, transformB, scale)
                case 5: Physics3D.b3DrawParallelJoint(&sDraw, base, transformA, transformB, scale)
                case 7: Physics3D.b3DrawPrismaticJoint(&sDraw, base, transformA, transformB, scale)
                case 8: Physics3D.b3DrawRevoluteJoint(&sDraw, base, transformA, transformB, scale)
                default: Physics3D.b3DrawWeldJoint(&sDraw, base, transformA, transformB, scale)
                }
                #expect(saved == bytes(base.pointee), "Physics3D's draw changed the joint")
            }
            #expect(!theirs.calls.isEmpty)
            if theirs.calls != ours.calls {
                let first = zip(theirs.calls, ours.calls).enumerated().first { $0.element.0 != $0.element.1 }?.offset
                Issue.record("seed \(seed) \(jointKindNames[kind]): \(theirs.calls.count) calls vs \(ours.calls.count), first difference at \(first.map(String.init) ?? "the end")")
                return
            }
        }
    }
}

/// Records debug draw calls, Box3D's and Physics3D's alike, as a name and the
/// bits of each argument.
final class JointADrawRecorder {
    var calls: [[UInt32]] = []

    static func from(_ context: UnsafeMutableRawPointer?) -> JointADrawRecorder {
        Unmanaged<JointADrawRecorder>.fromOpaque(context!).takeUnretainedValue()
    }

    var context: UnsafeMutableRawPointer {
        Unmanaged.passUnretained(self).toOpaque()
    }

    func record(_ tag: UInt32, _ floats: [Float], _ words: [UInt32] = []) {
        calls.append([tag] + floats.map(\.bitPattern) + words)
    }

    /// Box3D's draw with every callback recording.
    func cDraw() -> CBox3D.b3DebugDraw {
        var draw = CBox3D.b3DefaultDebugDraw()
        draw.context = context
        draw.DrawSegmentFcn = { p1, p2, color, context in
            JointADrawRecorder.from(context).record(1, [p1.x, p1.y, p1.z, p2.x, p2.y, p2.z], [UInt32(truncatingIfNeeded: color.rawValue)])
        }
        draw.DrawPointFcn = { p, size, color, context in
            JointADrawRecorder.from(context).record(2, [p.x, p.y, p.z, size], [UInt32(truncatingIfNeeded: color.rawValue)])
        }
        draw.DrawBoxFcn = { extents, transform, color, context in
            let t = transform
            JointADrawRecorder.from(context).record(3, [extents.x, extents.y, extents.z, t.p.x, t.p.y, t.p.z, t.q.v.x, t.q.v.y, t.q.v.z, t.q.s], [UInt32(truncatingIfNeeded: color.rawValue)])
        }
        draw.DrawTransformFcn = { _, context in
            JointADrawRecorder.from(context).record(4, [Float]())
        }
        draw.DrawSphereFcn = { _, _, _, _, context in
            JointADrawRecorder.from(context).record(5, [Float]())
        }
        draw.DrawCapsuleFcn = { _, _, _, _, _, context in
            JointADrawRecorder.from(context).record(6, [Float]())
        }
        draw.DrawBoundsFcn = { _, _, context in
            JointADrawRecorder.from(context).record(7, [Float]())
        }
        draw.DrawShapeFcn = { _, _, _, context in
            JointADrawRecorder.from(context).record(8, [Float]())
        }
        draw.DrawStringFcn = { _, _, _, context in
            JointADrawRecorder.from(context).record(9, [Float]())
        }
        return draw
    }

    /// Physics3D's draw with every callback recording.
    func sDraw() -> Physics3D.b3DebugDraw {
        var draw = Physics3D.b3DefaultDebugDraw()
        draw.context = context
        draw.DrawSegmentFcn = { p1, p2, color, context in
            JointADrawRecorder.from(context).record(1, [p1.x, p1.y, p1.z, p2.x, p2.y, p2.z], [UInt32(truncatingIfNeeded: color.rawValue)])
        }
        draw.DrawPointFcn = { p, size, color, context in
            JointADrawRecorder.from(context).record(2, [p.x, p.y, p.z, size], [UInt32(truncatingIfNeeded: color.rawValue)])
        }
        draw.DrawBoxFcn = { extents, transform, color, context in
            let t = transform.pointee
            JointADrawRecorder.from(context).record(3, [extents.x, extents.y, extents.z, t.p.x, t.p.y, t.p.z, t.q.v.x, t.q.v.y, t.q.v.z, t.q.s], [UInt32(truncatingIfNeeded: color.rawValue)])
        }
        draw.DrawTransformFcn = { _, context in
            JointADrawRecorder.from(context).record(4, [Float]())
        }
        draw.DrawSphereFcn = { _, _, _, _, context in
            JointADrawRecorder.from(context).record(5, [Float]())
        }
        draw.DrawCapsuleFcn = { _, _, _, _, _, context in
            JointADrawRecorder.from(context).record(6, [Float]())
        }
        draw.DrawBoundsFcn = { _, _, context in
            JointADrawRecorder.from(context).record(7, [Float]())
        }
        draw.DrawShapeFcn = { _, _, _, context in
            JointADrawRecorder.from(context).record(8, [Float]())
        }
        draw.DrawStringFcn = { _, _, _, context in
            JointADrawRecorder.from(context).record(9, [Float]())
        }
        return draw
    }
}

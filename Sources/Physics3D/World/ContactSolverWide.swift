//
//  ContactSolverWide.swift
//  Physics3D
//
//  Box3D's contact_solver_wide.inl (all of it, lines 1-1673), built 4 wide
//  as wide4.c builds it (`B3_SIMD_WIDTH 4`): the contact solver for the
//  graph colors, one contact per lane. `B3_WIDE( name )` is `nameW4`, as the
//  4-wide build's symbols are: `b3PrepareContacts_ConvexW4`, ...,
//  `b3StoreImpulses_MeshWideW4` and the three byte counts. The wide types
//  are in SolverTypes.swift. SPDX-FileCopyrightText: 2026 Erin Catto
//  SPDX-License-Identifier: MIT
//
//  The 8-wide branch (`B3_SIMD_WIDTH == 8`) and the scalar `B3_SIMD_NONE`
//  branch aren't ported: Box3D on arm64 builds the 4-wide NEON code, and
//  the wide floats of SIMD.swift give NEON's bits.
//
//  The C loads rows of four floats and transposes them (the body gather,
//  the inverse inertia, the manifold and its points). A transpose only moves
//  lanes, so here each wide float is set from the lanes' fields directly,
//  which gives the same bits. The body scatter stores the transposed rows,
//  whose fourth float is the zero lane: it writes the padding after each
//  velocity (`padding1`, `padding2`) with +0, as C does.
//
//  The C's `static const` zero contact, manifold and body sim, which empty
//  lanes read, are allocated once and never written.
//

// MARK: Wide math

/// a + b
@inline(__always)
func b3AddV2W(_ a: b3Vec2W, _ b: b3Vec2W) -> b3Vec2W {
    b3Vec2W(x: b3AddW(a.x, b.x), y: b3AddW(a.y, b.y))
}

/// m * a
@inline(__always)
func b3MulMV2W(_ m: b3SymMatrix2W, _ a: b3Vec2W) -> b3Vec2W {
    let b = b3Vec2W(
        x: b3AddW(b3MulW(m.cxx, a.x), b3MulW(m.cxy, a.y)),
        y: b3AddW(b3MulW(m.cxy, a.x), b3MulW(m.cyy, a.y))
    )

    return b
}

/// m * a
@inline(__always)
func b3MulMVW(_ m: b3SymMatrix3W, _ a: b3Vec3W) -> b3Vec3W {
    let b = b3Vec3W(
        X: b3AddW(b3MulW(m.cxx, a.X), b3AddW(b3MulW(m.cxy, a.Y), b3MulW(m.cxz, a.Z))),
        Y: b3AddW(b3MulW(m.cxy, a.X), b3AddW(b3MulW(m.cyy, a.Y), b3MulW(m.cyz, a.Z))),
        Z: b3AddW(b3MulW(m.cxz, a.X), b3AddW(b3MulW(m.cyz, a.Y), b3MulW(m.czz, a.Z)))
    )

    return b
}

/// a - m * b
@inline(__always)
func b3MulSubMVW(_ a: b3Vec3W, _ m: b3SymMatrix3W, _ b: b3Vec3W) -> b3Vec3W {
    let c = b3Vec3W(
        X: b3AddW(b3MulW(m.cxx, b.X), b3AddW(b3MulW(m.cxy, b.Y), b3MulW(m.cxz, b.Z))),
        Y: b3AddW(b3MulW(m.cxy, b.X), b3AddW(b3MulW(m.cyy, b.Y), b3MulW(m.cyz, b.Z))),
        Z: b3AddW(b3MulW(m.cxz, b.X), b3AddW(b3MulW(m.cyz, b.Y), b3MulW(m.czz, b.Z)))
    )

    return b3Vec3W(X: b3SubW(a.X, c.X), Y: b3SubW(a.Y, c.Y), Z: b3SubW(a.Z, c.Z))
}

/// a + m * b
@inline(__always)
func b3MulAddMVW(_ a: b3Vec3W, _ m: b3SymMatrix3W, _ b: b3Vec3W) -> b3Vec3W {
    let c = b3Vec3W(
        X: b3AddW(b3MulW(m.cxx, b.X), b3AddW(b3MulW(m.cxy, b.Y), b3MulW(m.cxz, b.Z))),
        Y: b3AddW(b3MulW(m.cxy, b.X), b3AddW(b3MulW(m.cyy, b.Y), b3MulW(m.cyz, b.Z))),
        Z: b3AddW(b3MulW(m.cxz, b.X), b3AddW(b3MulW(m.cyz, b.Y), b3MulW(m.czz, b.Z)))
    )

    return b3Vec3W(X: b3AddW(a.X, c.X), Y: b3AddW(a.Y, c.Y), Z: b3AddW(a.Z, c.Z))
}

@inline(__always)
func b3MulM3VW(_ m: b3Matrix3W, _ a: b3Vec3W) -> b3Vec3W {
    let b = b3Vec3W(
        X: b3AddW(b3MulW(m.cx.X, a.X), b3AddW(b3MulW(m.cy.X, a.Y), b3MulW(m.cz.X, a.Z))),
        Y: b3AddW(b3MulW(m.cx.Y, a.X), b3AddW(b3MulW(m.cy.Y, a.Y), b3MulW(m.cz.Y, a.Z))),
        Z: b3AddW(b3MulW(m.cx.Z, a.X), b3AddW(b3MulW(m.cy.Z, a.Y), b3MulW(m.cz.Z, a.Z)))
    )

    return b
}

@inline(__always)
func b3InvRotateVectorW(_ q: b3QuatW, _ a: b3Vec3W) -> b3Vec3W {
    var t = b3CrossW(q.V, a)
    t = b3Vec3W(X: b3AddW(t.X, t.X), Y: b3AddW(t.Y, t.Y), Z: b3AddW(t.Z, t.Z))
    let u = b3CrossW(q.V, t)
    return b3Vec3W(
        X: b3AddW(b3SubW(a.X, b3MulW(q.S, t.X)), u.X),
        Y: b3AddW(b3SubW(a.Y, b3MulW(q.S, t.Y)), u.Y),
        Z: b3AddW(b3SubW(a.Z, b3MulW(q.S, t.Z)), u.Z)
    )
}

// MARK: Byte counts

func b3GetWideContactConstraintByteCountW4() -> Int32 {
    Int32(MemoryLayout<b3ConvexConstraintWide>.size)
}

func b3GetWideMeshConstraintByteCountW4() -> Int32 {
    Int32(MemoryLayout<b3ContactConstraintWide>.size)
}

func b3GetWideMeshManifoldByteCountW4() -> Int32 {
    Int32(MemoryLayout<b3ContactManifoldWide>.size)
}

// MARK: Gather and scatter

/// C's `const float* p = indices[i] == 0 ? identity : (const float*)( states + indices[i] - 1 )`.
@inline(__always)
private func b3GatherState(_ states: UnsafePointer<b3BodyState>?, _ index: Int32) -> b3BodyState {
    // Indices are 0 for null
    index == 0 ? b3_identityBodyState : states![Int(index - 1)]
}

/// The load and transpose of four body states.
@inline(__always)
func b3GatherBodies(_ states: UnsafePointer<b3BodyState>?, _ indices: UnsafePointer<Int32>) -> b3BodyStateW {
    let s1 = b3GatherState(states, indices[0])
    let s2 = b3GatherState(states, indices[1])
    let s3 = b3GatherState(states, indices[2])
    let s4 = b3GatherState(states, indices[3])

    var s = b3BodyStateW()
    s.v.X = b3SetW(s1.linearVelocity.x, s2.linearVelocity.x, s3.linearVelocity.x, s4.linearVelocity.x)
    s.v.Y = b3SetW(s1.linearVelocity.y, s2.linearVelocity.y, s3.linearVelocity.y, s4.linearVelocity.y)
    s.v.Z = b3SetW(s1.linearVelocity.z, s2.linearVelocity.z, s3.linearVelocity.z, s4.linearVelocity.z)
    s.w.X = b3SetW(s1.angularVelocity.x, s2.angularVelocity.x, s3.angularVelocity.x, s4.angularVelocity.x)
    s.w.Y = b3SetW(s1.angularVelocity.y, s2.angularVelocity.y, s3.angularVelocity.y, s4.angularVelocity.y)
    s.w.Z = b3SetW(s1.angularVelocity.z, s2.angularVelocity.z, s3.angularVelocity.z, s4.angularVelocity.z)
    s.dp.X = b3SetW(s1.deltaPosition.x, s2.deltaPosition.x, s3.deltaPosition.x, s4.deltaPosition.x)
    s.dp.Y = b3SetW(s1.deltaPosition.y, s2.deltaPosition.y, s3.deltaPosition.y, s4.deltaPosition.y)
    s.dp.Z = b3SetW(s1.deltaPosition.z, s2.deltaPosition.z, s3.deltaPosition.z, s4.deltaPosition.z)
    s.dq.V.X = b3SetW(s1.deltaRotation.v.x, s2.deltaRotation.v.x, s3.deltaRotation.v.x, s4.deltaRotation.v.x)
    s.dq.V.Y = b3SetW(s1.deltaRotation.v.y, s2.deltaRotation.v.y, s3.deltaRotation.v.y, s4.deltaRotation.v.y)
    s.dq.V.Z = b3SetW(s1.deltaRotation.v.z, s2.deltaRotation.v.z, s3.deltaRotation.v.z, s4.deltaRotation.v.z)
    s.dq.S = b3SetW(s1.deltaRotation.s, s2.deltaRotation.s, s3.deltaRotation.s, s4.deltaRotation.s)
    return s
}

/// Stores a transposed velocity row pair: the linear velocity and its
/// padding, then the angular velocity and its padding.
@inline(__always)
func b3StoreBodyVelocity(_ states: UnsafeMutablePointer<b3BodyState>?, _ index: Int32, _ v: b3FloatW, _ w: b3FloatW) {
    // Indices are 0 for null
    if index == 0 {
        return
    }

    let state = states! + Int(index - 1)
    let flags = state.pointee.flags
    if (flags & b3_dynamicFlag) == 0 {
        return
    }

    state.pointee.linearVelocity = b3Vec3(x: v.x, y: v.y, z: v.z)
    state.pointee.padding1 = v.w
    state.pointee.angularVelocity = b3Vec3(x: w.x, y: w.y, z: w.z)
    state.pointee.padding2 = w.w
}

/// This writes only the velocities back to the solver bodies
@inline(__always)
func b3ScatterBodies(_ states: UnsafeMutablePointer<b3BodyState>?, _ indices: UnsafePointer<Int32>, _ simdBody: b3BodyStateW) {
    // I don't use any dummy body in the body array because this will lead to multithreaded sharing and the
    // associated cache flushing.
    let zero = b3ZeroW()
    var v1 = zero, v2 = zero, v3 = zero, v4 = zero
    b3TransposeW(simdBody.v.X, simdBody.v.Y, simdBody.v.Z, zero, &v1, &v2, &v3, &v4)
    var w1 = zero, w2 = zero, w3 = zero, w4 = zero
    b3TransposeW(simdBody.w.X, simdBody.w.Y, simdBody.w.Z, zero, &w1, &w2, &w3, &w4)

    b3StoreBodyVelocity(states, indices[0], v1, w1)
    b3StoreBodyVelocity(states, indices[1], v2, w2)
    b3StoreBodyVelocity(states, indices[2], v3, w3)
    b3StoreBodyVelocity(states, indices[3], v4, w4)
}

// MARK: Lanes

/// `static const b3Contact b3_zeroContact = { 0 }`
nonisolated(unsafe) let b3_zeroContact: UnsafeMutablePointer<b3Contact> = {
    let p = UnsafeMutablePointer<b3Contact>.allocate(capacity: 1)
    p.initialize(to: b3Contact())
    return p
}()

/// `static const b3Manifold b3_zeroManifold = { 0 }`
nonisolated(unsafe) let b3_zeroManifold: UnsafeMutablePointer<b3Manifold> = {
    let p = UnsafeMutablePointer<b3Manifold>.allocate(capacity: 1)
    p.initialize(to: b3Manifold())
    return p
}()

/// `static const b3BodySim b3_zeroBodySim = { 0 }`
nonisolated(unsafe) let b3_zeroBodySim: UnsafeMutablePointer<b3BodySim> = {
    let p = UnsafeMutablePointer<b3BodySim>.allocate(capacity: 1)
    p.initialize(to: b3BodySim())
    return p
}()

/// The lanes' base-1 body indices, as C passes `c->indexA`.
@inline(__always)
private func b3IndexPointer(_ indices: UnsafeMutablePointer<FixedArray4<Int32>>) -> UnsafeMutablePointer<Int32> {
    UnsafeMutableRawPointer(indices).assumingMemoryBound(to: Int32.self)
}

@inline(__always)
func b3GatherInvInertiaW(_ simLanes: FixedArray4<UnsafeMutablePointer<b3BodySim>>) -> b3SymMatrix3W {
    let i0 = simLanes[0].pointee.invInertiaWorld
    let i1 = simLanes[1].pointee.invInertiaWorld
    let i2 = simLanes[2].pointee.invInertiaWorld
    let i3 = simLanes[3].pointee.invInertiaWorld

    var m = b3SymMatrix3W()
    m.cxx = b3SetW(i0.cx.x, i1.cx.x, i2.cx.x, i3.cx.x)
    m.cxy = b3SetW(i0.cx.y, i1.cx.y, i2.cx.y, i3.cx.y)
    m.cxz = b3SetW(i0.cx.z, i1.cx.z, i2.cx.z, i3.cx.z)
    m.cyy = b3SetW(i0.cy.y, i1.cy.y, i2.cy.y, i3.cy.y)
    m.cyz = b3SetW(i0.cy.z, i1.cy.z, i2.cy.z, i3.cy.z)
    m.czz = b3SetW(i0.cz.z, i1.cz.z, i2.cz.z, i3.cz.z)
    return m
}

@inline(__always)
func b3AddSymW(_ a: b3SymMatrix3W, _ b: b3SymMatrix3W) -> b3SymMatrix3W {
    b3SymMatrix3W(
        cxx: b3AddW(a.cxx, b.cxx), cxy: b3AddW(a.cxy, b.cxy), cxz: b3AddW(a.cxz, b.cxz),
        cyy: b3AddW(a.cyy, b.cyy), cyz: b3AddW(a.cyz, b.cyz), czz: b3AddW(a.czz, b.czz)
    )
}

@inline(__always)
func b3InvertSymW(_ m: b3SymMatrix3W) -> b3SymMatrix3W {
    let cxx = b3SubW(b3MulW(m.cyy, m.czz), b3MulW(m.cyz, m.cyz))
    let cxy = b3SubW(b3MulW(m.cxz, m.cyz), b3MulW(m.cxy, m.czz))
    let cxz = b3SubW(b3MulW(m.cxy, m.cyz), b3MulW(m.cxz, m.cyy))
    let cyy = b3SubW(b3MulW(m.cxx, m.czz), b3MulW(m.cxz, m.cxz))
    let cyz = b3SubW(b3MulW(m.cxy, m.cxz), b3MulW(m.cxx, m.cyz))
    let czz = b3SubW(b3MulW(m.cxx, m.cyy), b3MulW(m.cxy, m.cxy))

    let det = b3AddW(b3MulW(m.cxx, cxx), b3AddW(b3MulW(m.cxy, cxy), b3MulW(m.cxz, cxz)))
    let valid = b3GreaterThanW(b3AbsW(det), b3SplatW(1000.0 * FLT_MIN))
    let invDet = b3BlendW(b3ZeroW(), b3DivW(b3SplatW(1.0), det), valid)

    return b3SymMatrix3W(
        cxx: b3MulW(invDet, cxx), cxy: b3MulW(invDet, cxy), cxz: b3MulW(invDet, cxz),
        cyy: b3MulW(invDet, cyy), cyz: b3MulW(invDet, cyz), czz: b3MulW(invDet, czz)
    )
}

@inline(__always)
func b3PerpW(_ a: b3Vec3W) -> b3Vec3W {
    let zero = b3ZeroW()
    let half = b3SplatW(0.5)
    let mask = b3OrW(b3LessThanW(a.X, b3NegW(half)), b3GreaterThanW(a.X, half))

    var p = b3Vec3W(X: zero, Y: zero, Z: zero)
    p.X = b3BlendW(zero, a.Y, mask)
    p.Y = b3BlendW(a.Z, b3NegW(a.X), mask)
    p.Z = b3BlendW(b3NegW(a.Y), zero, mask)

    let lengthSquared = b3DotW(p, p)
    let valid = b3GreaterThanW(lengthSquared, b3SplatW(1000.0 * FLT_MIN))
    let s = b3BlendW(zero, b3DivW(b3SplatW(1.0), b3SqrtW(lengthSquared)), valid)
    return b3MulSVW(s, p)
}

@inline(__always)
func b3IntsToFloatW(_ v: FixedArray4<Int32>) -> b3FloatW {
    b3SetW(Float(v[0]), Float(v[1]), Float(v[2]), Float(v[3]))
}

/// Get the contiguous manifold array that trails the constraint.
@inline(__always)
func b3GetManifoldsW(_ c: UnsafeMutablePointer<b3ContactConstraintWide>) -> UnsafeMutablePointer<b3ContactManifoldWide> {
    UnsafeMutableRawPointer(c + 1).assumingMemoryBound(to: b3ContactManifoldWide.self)
}

/// fixedManifoldCount is 1 to indicate a convex contact with one manifold.
/// Nil only for a null base, which C offsets as a null pointer.
@inline(__always)
func b3GetConstraintW(
    _ base: UnsafeMutableRawPointer?, _ manifoldStarts: UnsafePointer<Int32>?, _ index: Int32, _ fixedManifoldCount: Int32
) -> UnsafeMutablePointer<b3ContactConstraintWide>? {
    guard let base else {
        return nil
    }

    if fixedManifoldCount > 0 {
        let stride = MemoryLayout<b3ContactConstraintWide>.size + Int(fixedManifoldCount) * MemoryLayout<b3ContactManifoldWide>.size
        return (base + Int(index) * stride).assumingMemoryBound(to: b3ContactConstraintWide.self)
    }

    let offset = Int(index) * MemoryLayout<b3ContactConstraintWide>.size
        + Int(manifoldStarts![Int(index)] - manifoldStarts![0]) * MemoryLayout<b3ContactManifoldWide>.size
    return (base + offset).assumingMemoryBound(to: b3ContactConstraintWide.self)
}

@inline(__always)
func b3NextConstraintW(_ c: UnsafeMutablePointer<b3ContactConstraintWide>, _ manifoldCount: Int32) -> UnsafeMutablePointer<b3ContactConstraintWide> {
    (UnsafeMutableRawPointer(c) + MemoryLayout<b3ContactConstraintWide>.size + Int(manifoldCount) * MemoryLayout<b3ContactManifoldWide>.size)
        .assumingMemoryBound(to: b3ContactConstraintWide.self)
}

// MARK: Prepare

/// Contact constraint data is stored in a heterogious stream. Constraints followed by an array of constraint manifolds.
/// [c1 m11 m12 c2 m21 c3 m31 m32 m33 ... ]
@inline(__always)
func b3PrepareConstraintW(
    _ c: UnsafeMutablePointer<b3ContactConstraintWide>, _ contacts: FixedArray4<UnsafeMutablePointer<b3Contact>?>, _ manifoldCount: Int32,
    _ context: UnsafeMutablePointer<b3StepContext>, _ warmStartScale: b3FloatW
) -> Bool {
    let sims = context.pointee.sims
    let states = context.pointee.states

    let zeroW = b3ZeroW()
    let oneW = b3SplatW(1.0)
    let twoW = b3SplatW(2.0)
    let invTau = b3SplatW(1.0 / B3_SPECULATIVE_DISTANCE)
    let minFrictionWeight = b3SplatW(B3_MIN_FRICTION_WEIGHT)
    let minDet = b3SplatW(1000.0 * FLT_MIN)
    let separationLimit = b3SplatW(B3_TOI_RIGID_SEPARATION_LIMIT)

    var contactLanes = FixedArray4<UnsafeMutablePointer<b3Contact>>(repeating: b3_zeroContact)
    var simLanesA = FixedArray4<UnsafeMutablePointer<b3BodySim>>(repeating: b3_zeroBodySim)
    var simLanesB = FixedArray4<UnsafeMutablePointer<b3BodySim>>(repeating: b3_zeroBodySim)
    var manifoldCounts = FixedArray4<Int32>(repeating: 0)
    var hitEventLanes: Int32 = 0
    var separationFloors = FixedArray4<Float>(repeating: 0)
    var maxManifoldCount: Int32 = 0

    for lane in 0 ..< Int(B3_SIMD_WIDTH) {
        let contact = contacts[lane]
        c.pointee.contacts[lane] = contact

        if let contact {
            let indexA = b3DecodeAwakeIndex(contact.pointee.encodedBodySimA)
            let indexB = b3DecodeAwakeIndex(contact.pointee.encodedBodySimB)

            c.pointee.indexA[lane] = indexA + 1
            c.pointee.indexB[lane] = indexB + 1
            manifoldCounts[lane] = contact.pointee.manifoldCount

            contactLanes[lane] = contact
            simLanesA[lane] = indexA == B3_NULL_INDEX ? b3_zeroBodySim : sims! + Int(indexA)
            simLanesB[lane] = indexB == B3_NULL_INDEX ? b3_zeroBodySim : sims! + Int(indexB)
            hitEventLanes |= (contact.pointee.flags & b3_simEnableHitEvent) != 0 ? Int32(1) << Int32(lane) : 0

            // When a body has a TOI event, we make the contact rigid by putting it slightly into the speculative band.
            let simFlags = simLanesA[lane].pointee.flags | simLanesB[lane].pointee.flags
            separationFloors[lane] = (simFlags & b3_hadTimeOfImpact) != 0 ? B3_TOI_RIGID_SEPARATION : -FLT_MAX
            maxManifoldCount = b3MaxInt(maxManifoldCount, contact.pointee.manifoldCount)
        } else {
            c.pointee.indexA[lane] = 0
            c.pointee.indexB[lane] = 0
            manifoldCounts[lane] = 0

            contactLanes[lane] = b3_zeroContact
            simLanesA[lane] = b3_zeroBodySim
            simLanesB[lane] = b3_zeroBodySim
            separationFloors[lane] = -FLT_MAX
        }
    }

    let separationFloor = b3SetW(separationFloors[0], separationFloors[1], separationFloors[2], separationFloors[3])

    B3_VALIDATE(maxManifoldCount == manifoldCount)
    _ = maxManifoldCount
    c.pointee.manifoldCount = manifoldCount

    let mA = b3SetW(simLanesA[0].pointee.invMass, simLanesA[1].pointee.invMass, simLanesA[2].pointee.invMass, simLanesA[3].pointee.invMass)
    let mB = b3SetW(simLanesB[0].pointee.invMass, simLanesB[1].pointee.invMass, simLanesB[2].pointee.invMass, simLanesB[3].pointee.invMass)
    let iA = b3GatherInvInertiaW(simLanesA)
    let iB = b3GatherInvInertiaW(simLanesB)
    c.pointee.invMassA = mA
    c.pointee.invMassB = mB
    c.pointee.invIA = iA
    c.pointee.invIB = iB

    let l0 = contactLanes[0], l1 = contactLanes[1], l2 = contactLanes[2], l3 = contactLanes[3]
    var tangentVelocity = b3Vec3W(X: zeroW, Y: zeroW, Z: zeroW)
    c.pointee.friction = b3SetW(l0.pointee.friction, l1.pointee.friction, l2.pointee.friction, l3.pointee.friction)
    c.pointee.rollingResistance = b3SetW(
        l0.pointee.rollingResistance, l1.pointee.rollingResistance, l2.pointee.rollingResistance, l3.pointee.rollingResistance
    )
    c.pointee.restitution = b3SetW(l0.pointee.restitution, l1.pointee.restitution, l2.pointee.restitution, l3.pointee.restitution)
    tangentVelocity.X = b3SetW(l0.pointee.tangentVelocity.x, l1.pointee.tangentVelocity.x, l2.pointee.tangentVelocity.x, l3.pointee.tangentVelocity.x)
    tangentVelocity.Y = b3SetW(l0.pointee.tangentVelocity.y, l1.pointee.tangentVelocity.y, l2.pointee.tangentVelocity.y, l3.pointee.tangentVelocity.y)
    tangentVelocity.Z = b3SetW(l0.pointee.tangentVelocity.z, l1.pointee.tangentVelocity.z, l2.pointee.tangentVelocity.z, l3.pointee.tangentVelocity.z)

    let invIAB = b3AddSymW(iA, iB)
    if b3AllZeroW(c.pointee.rollingResistance) == false {
        c.pointee.rollingMass = b3InvertSymW(invIAB)
    } else {
        c.pointee.rollingMass = b3SymMatrix3W(cxx: zeroW, cxy: zeroW, cxz: zeroW, cyy: zeroW, cyz: zeroW, czz: zeroW)
    }

    let rollingResistanceMask = b3GreaterThanW(c.pointee.rollingResistance, zeroW)

    let manifolds = b3GetManifoldsW(c)
    var manifoldIndex: Int32 = 0
    while manifoldIndex < manifoldCount {
        defer { manifoldIndex += 1 }
        let cm = manifolds + Int(manifoldIndex)

        var manifoldLanes = FixedArray4<UnsafeMutablePointer<b3Manifold>>(repeating: b3_zeroManifold)
        var activeLanes = FixedArray4<Int32>(repeating: 0)
        var pointCounts = FixedArray4<Int32>(repeating: 0)
        var pointCount: Int32 = 0
        for lane in 0 ..< Int(B3_SIMD_WIDTH) {
            if manifoldIndex < manifoldCounts[lane] {
                let manifold = contactLanes[lane].pointee.manifolds! + Int(manifoldIndex)
                manifoldLanes[lane] = manifold
                activeLanes[lane] = 1
                pointCounts[lane] = manifold.pointee.pointCount
            } else {
                manifoldLanes[lane] = b3_zeroManifold
                activeLanes[lane] = 0
                pointCounts[lane] = 0
            }

            pointCount = b3MaxInt(pointCount, pointCounts[lane])
        }

        B3_VALIDATE(0 <= pointCount && pointCount <= B3_MAX_MANIFOLD_POINTS)
        cm.pointee.pointCount = pointCount
        cm.pointee.rollingMask = b3AndW(rollingResistanceMask, b3GreaterThanW(b3IntsToFloatW(activeLanes), zeroW))

        let m0 = manifoldLanes[0], m1 = manifoldLanes[1], m2 = manifoldLanes[2], m3 = manifoldLanes[3]

        // The transposes of the manifolds' normal, twist impulse, friction impulse and rolling impulse floats.
        let normal = b3Vec3W(
            X: b3SetW(m0.pointee.normal.x, m1.pointee.normal.x, m2.pointee.normal.x, m3.pointee.normal.x),
            Y: b3SetW(m0.pointee.normal.y, m1.pointee.normal.y, m2.pointee.normal.y, m3.pointee.normal.y),
            Z: b3SetW(m0.pointee.normal.z, m1.pointee.normal.z, m2.pointee.normal.z, m3.pointee.normal.z)
        )
        let twistImpulse = b3SetW(m0.pointee.twistImpulse, m1.pointee.twistImpulse, m2.pointee.twistImpulse, m3.pointee.twistImpulse)
        let frictionImpulse = b3Vec3W(
            X: b3SetW(m0.pointee.frictionImpulse.x, m1.pointee.frictionImpulse.x, m2.pointee.frictionImpulse.x, m3.pointee.frictionImpulse.x),
            Y: b3SetW(m0.pointee.frictionImpulse.y, m1.pointee.frictionImpulse.y, m2.pointee.frictionImpulse.y, m3.pointee.frictionImpulse.y),
            Z: b3SetW(m0.pointee.frictionImpulse.z, m1.pointee.frictionImpulse.z, m2.pointee.frictionImpulse.z, m3.pointee.frictionImpulse.z)
        )
        let rollingImpulse = b3Vec3W(
            X: b3SetW(m0.pointee.rollingImpulse.x, m1.pointee.rollingImpulse.x, m2.pointee.rollingImpulse.x, m3.pointee.rollingImpulse.x),
            Y: b3SetW(m0.pointee.rollingImpulse.y, m1.pointee.rollingImpulse.y, m2.pointee.rollingImpulse.y, m3.pointee.rollingImpulse.y),
            Z: b3SetW(m0.pointee.rollingImpulse.z, m1.pointee.rollingImpulse.z, m2.pointee.rollingImpulse.z, m3.pointee.rollingImpulse.z)
        )

        let tangent1 = b3PerpW(normal)
        let tangent2 = b3CrossW(tangent1, normal)
        cm.pointee.normal = normal
        cm.pointee.tangent1 = tangent1
        cm.pointee.tangent2 = tangent2
        cm.pointee.tangentVelocity1 = b3DotW(tangentVelocity, tangent1)
        cm.pointee.tangentVelocity2 = b3DotW(tangentVelocity, tangent2)

        cm.pointee.twistImpulse = b3MulW(warmStartScale, twistImpulse)
        cm.pointee.rollingImpulse.X = b3BlendW(zeroW, b3MulW(warmStartScale, rollingImpulse.X), cm.pointee.rollingMask)
        cm.pointee.rollingImpulse.Y = b3BlendW(zeroW, b3MulW(warmStartScale, rollingImpulse.Y), cm.pointee.rollingMask)
        cm.pointee.rollingImpulse.Z = b3BlendW(zeroW, b3MulW(warmStartScale, rollingImpulse.Z), cm.pointee.rollingMask)
        cm.pointee.frictionImpulse.x = b3MulW(warmStartScale, b3DotW(frictionImpulse, tangent1))
        cm.pointee.frictionImpulse.y = b3MulW(warmStartScale, b3DotW(frictionImpulse, tangent2))

        let pointCountW = b3IntsToFloatW(pointCounts)

        var centerA = b3Vec3W(X: zeroW, Y: zeroW, Z: zeroW)
        var centerB = b3Vec3W(X: zeroW, Y: zeroW, Z: zeroW)
        var totalFrictionWeight = zeroW

        let cpBase = UnsafeMutableRawPointer(b3Address(of: &cm.pointee.points)).assumingMemoryBound(to: b3ContactConstraintPointWide.self)

        var pointIndex: Int32 = 0
        while pointIndex < pointCount {
            defer { pointIndex += 1 }
            let cp = cpBase + Int(pointIndex)
            let pointMask = b3GreaterThanW(pointCountW, b3SplatW(Float(pointIndex)))

            let p0 = m0.pointee.points[Int(pointIndex)]
            let p1 = m1.pointee.points[Int(pointIndex)]
            let p2 = m2.pointee.points[Int(pointIndex)]
            let p3 = m3.pointee.points[Int(pointIndex)]

            // The transposes of the points' anchors, separation and normal impulse.
            var rA = b3Vec3W(
                X: b3SetW(p0.anchorA.x, p1.anchorA.x, p2.anchorA.x, p3.anchorA.x),
                Y: b3SetW(p0.anchorA.y, p1.anchorA.y, p2.anchorA.y, p3.anchorA.y),
                Z: b3SetW(p0.anchorA.z, p1.anchorA.z, p2.anchorA.z, p3.anchorA.z)
            )
            var rB = b3Vec3W(
                X: b3SetW(p0.anchorB.x, p1.anchorB.x, p2.anchorB.x, p3.anchorB.x),
                Y: b3SetW(p0.anchorB.y, p1.anchorB.y, p2.anchorB.y, p3.anchorB.y),
                Z: b3SetW(p0.anchorB.z, p1.anchorB.z, p2.anchorB.z, p3.anchorB.z)
            )
            var separation = b3SetW(p0.separation, p1.separation, p2.separation, p3.separation)
            var normalImpulse = b3SetW(p0.normalImpulse, p1.normalImpulse, p2.normalImpulse, p3.normalImpulse)

            rA.X = b3BlendW(zeroW, rA.X, pointMask)
            rA.Y = b3BlendW(zeroW, rA.Y, pointMask)
            rA.Z = b3BlendW(zeroW, rA.Z, pointMask)
            rB.X = b3BlendW(zeroW, rB.X, pointMask)
            rB.Y = b3BlendW(zeroW, rB.Y, pointMask)
            rB.Z = b3BlendW(zeroW, rB.Z, pointMask)
            separation = b3BlendW(zeroW, separation, pointMask)
            normalImpulse = b3BlendW(zeroW, normalImpulse, pointMask)

            // C0 friction center decay. Needed to prevent spinning top drift (GyroscopicPrecession sample).
            // See details in b3PrepareContacts_Mesh. This code should stay in sync.
            var weight = b3MinW(b3MaxW(b3SubW(twoW, b3MulW(separation, invTau)), minFrictionWeight), oneW)
            weight = b3BlendW(zeroW, weight, pointMask)
            centerA = b3MulAddSVW(centerA, weight, rA)
            centerB = b3MulAddSVW(centerB, weight, rB)
            totalFrictionWeight = b3AddW(totalFrictionWeight, weight)

            cp.pointee.anchorAs = rA
            cp.pointee.anchorBs = rB
            let liftMask = b3GreaterThanW(separation, separationLimit)
            let lifted = b3BlendW(separation, b3MaxW(separation, separationFloor), liftMask)
            cp.pointee.baseSeparations = b3SubW(lifted, b3DotW(b3SubVW(rB, rA), normal))
            cp.pointee.normalImpulses = b3MulW(warmStartScale, normalImpulse)
            cp.pointee.totalNormalImpulses = zeroW
            cp.pointee.relativeVelocities = zeroW
            cp.pointee.restitutionImpulses = zeroW

            let rnA = b3CrossW(rA, normal)
            let rnB = b3CrossW(rB, normal)
            var kNormal = b3AddW(mA, mB)
            kNormal = b3AddW(kNormal, b3DotW(rnA, b3MulMVW(iA, rnA)))
            kNormal = b3AddW(kNormal, b3DotW(rnB, b3MulMVW(iB, rnB)))
            let valid = b3AndW(b3GreaterThanW(kNormal, zeroW), pointMask)
            cp.pointee.normalMasses = b3BlendW(zeroW, b3DivW(oneW, kNormal), valid)
        }

        let frictionValid = b3GreaterThanW(totalFrictionWeight, zeroW)
        let invWeight = b3BlendW(zeroW, b3DivW(oneW, totalFrictionWeight), frictionValid)
        centerA = b3MulSVW(invWeight, centerA)
        centerB = b3MulSVW(invWeight, centerB)
        cm.pointee.centerA = centerA
        cm.pointee.centerB = centerB

        pointIndex = 0
        while pointIndex < pointCount {
            defer { pointIndex += 1 }
            let cp = cpBase + Int(pointIndex)
            let pointMask = b3GreaterThanW(pointCountW, b3SplatW(Float(pointIndex)))
            let d = b3SubVW(cp.pointee.anchorAs, centerA)
            cp.pointee.leverArms = b3BlendW(zeroW, b3SqrtW(b3DotW(d, d)), pointMask)
        }

        do {
            let rtA1 = b3CrossW(centerA, tangent1)
            let rtA2 = b3CrossW(centerA, tangent2)
            let rtB1 = b3CrossW(centerB, tangent1)
            let rtB2 = b3CrossW(centerB, tangent2)
            let iArtA1 = b3MulMVW(iA, rtA1)
            let iArtA2 = b3MulMVW(iA, rtA2)
            let iBrtB1 = b3MulMVW(iB, rtB1)
            let iBrtB2 = b3MulMVW(iB, rtB2)

            let kxx = b3AddW(b3AddW(b3AddW(mA, mB), b3DotW(rtA1, iArtA1)), b3DotW(rtB1, iBrtB1))
            let kyy = b3AddW(b3AddW(b3AddW(mA, mB), b3DotW(rtA2, iArtA2)), b3DotW(rtB2, iBrtB2))
            let kxy = b3AddW(b3DotW(rtA1, iArtA2), b3DotW(rtB1, iBrtB2))

            let det = b3SubW(b3MulW(kxx, kyy), b3MulW(kxy, kxy))
            let valid = b3AndW(b3GreaterThanW(b3AbsW(det), minDet), frictionValid)
            let invDet = b3BlendW(zeroW, b3DivW(oneW, det), valid)
            cm.pointee.tangentMass.cxx = b3MulW(invDet, kyy)
            cm.pointee.tangentMass.cxy = b3NegW(b3MulW(invDet, kxy))
            cm.pointee.tangentMass.cyy = b3MulW(invDet, kxx)
        }

        do {
            let kTwist = b3DotW(normal, b3MulMVW(invIAB, normal))
            cm.pointee.twistMass = b3BlendW(zeroW, b3DivW(oneW, kTwist), b3GreaterThanW(kTwist, zeroW))
        }
    }

    // Only sample contact point normal velocity if needed.
    let haveRestitution = b3AnyTrueW(b3GreaterThanW(c.pointee.restitution, zeroW))
    if hitEventLanes != 0 || haveRestitution {
        let bA = b3GatherBodies(states, b3IndexPointer(b3Address(of: &c.pointee.indexA)))
        let bB = b3GatherBodies(states, b3IndexPointer(b3Address(of: &c.pointee.indexB)))

        manifoldIndex = 0
        while manifoldIndex < manifoldCount {
            defer { manifoldIndex += 1 }
            let cm = manifolds + Int(manifoldIndex)
            let cpBase = UnsafeMutableRawPointer(b3Address(of: &cm.pointee.points)).assumingMemoryBound(to: b3ContactConstraintPointWide.self)

            var pointIndex: Int32 = 0
            while pointIndex < cm.pointee.pointCount {
                defer { pointIndex += 1 }
                let cp = cpBase + Int(pointIndex)

                let vrA = b3AddVW(bA.v, b3CrossW(bA.w, cp.pointee.anchorAs))
                let vrB = b3AddVW(bB.v, b3CrossW(bB.w, cp.pointee.anchorBs))
                let vn = b3DotW(cm.pointee.normal, b3SubVW(vrB, vrA))
                cp.pointee.relativeVelocities = vn

                if hitEventLanes != 0 {
                    let normalVelocities = vn

                    for lane in 0 ..< Int(B3_SIMD_WIDTH) {
                        if (hitEventLanes & (Int32(1) << Int32(lane))) == 0 || manifoldIndex >= manifoldCounts[lane] {
                            continue
                        }

                        let manifold = c.pointee.contacts[lane]!.pointee.manifolds! + Int(manifoldIndex)
                        if pointIndex < manifold.pointee.pointCount {
                            manifold.pointee.points[Int(pointIndex)].normalVelocity = normalVelocities[Int32(lane)]
                        }
                    }
                }
            }
        }
    }

    return haveRestitution
}

func b3PrepareContacts_ConvexW4(_ block: b3SolverBlock, _ context: UnsafeMutablePointer<b3StepContext>) {
    let world = context.pointee.world!
    let spans = UnsafeMutableRawPointer(b3Address(of: &context.pointee.widePrepareSpans)).assumingMemoryBound(to: b3WidePrepareSpan.self)
    let wideBase = context.pointee.wideConstraints
    let warmStartScale = world.pointee.enableWarmStarting ? b3SplatW(1.0) : b3ZeroW()
    var anyRestitution = false

    var wideIndex = block.startIndex
    let endWideIndex = block.startIndex + Int32(block.count)

    // Find color for start index. Linear search but fast.
    var colorIndex: Int32 = 0
    while spans[Int(colorIndex + 1)].start <= wideIndex {
        colorIndex += 1
    }

    // Loop over block
    while wideIndex < endWideIndex {
        let colorWideStart = spans[Int(colorIndex)].start
        let colorWideEndIndex = b3MinInt(spans[Int(colorIndex + 1)].start, endWideIndex)
        let colorContactCount = spans[Int(colorIndex)].count
        let contactIds = spans[Int(colorIndex)].contacts

        // Loop over color
        while wideIndex < colorWideEndIndex {
            defer { wideIndex += 1 }
            let c = b3GetConstraintW(wideBase, nil, wideIndex, 1)!
            let localWideIndex = wideIndex - colorWideStart

            var contacts = FixedArray4<UnsafeMutablePointer<b3Contact>?>(repeating: nil)
            for lane in 0 ..< Int(B3_SIMD_WIDTH) {
                let contactIndex = B3_SIMD_WIDTH * localWideIndex + Int32(lane)
                if contactIndex < colorContactCount {
                    contacts[lane] = b3Array_Get(world.pointee.contacts, contactIds![Int(contactIndex)])
                    B3_ASSERT(contacts[lane]!.pointee.manifoldCount == 1)
                } else {
                    contacts[lane] = nil
                }
            }

            let haveRestitution = b3PrepareConstraintW(c, contacts, 1, context, warmStartScale)
            anyRestitution = anyRestitution || haveRestitution
        }

        // Advance to next color
        colorIndex += 1
    }

    if anyRestitution {
        b3AtomicStoreInt(&context.pointee.anyRestitution, 1)
    }
}

func b3PrepareContacts_MeshWideW4(_ block: b3SolverBlock, _ context: UnsafeMutablePointer<b3StepContext>) {
    let world = context.pointee.world!
    let spans = UnsafeMutableRawPointer(b3Address(of: &context.pointee.meshPrepareSpans)).assumingMemoryBound(to: b3MeshPrepareSpan.self)
    let wideBase = context.pointee.wideMeshConstraints
    let manifoldStarts = UnsafePointer(context.pointee.wideMeshManifoldStarts)
    let warmStartScale = world.pointee.enableWarmStarting ? b3SplatW(1.0) : b3ZeroW()
    var anyRestitution = false

    var wideIndex = block.startIndex
    let endWideIndex = block.startIndex + Int32(block.count)

    var colorIndex: Int32 = 0
    while spans[Int(colorIndex + 1)].start <= wideIndex {
        colorIndex += 1
    }

    while wideIndex < endWideIndex {
        let colorWideStart = spans[Int(colorIndex)].start
        let colorWideEndIndex = b3MinInt(spans[Int(colorIndex + 1)].start, endWideIndex)
        let colorContactCount = spans[Int(colorIndex)].count
        let specs = spans[Int(colorIndex)].contacts

        // This order is used to group contacts with similar manifold counts to keep the lanes full.
        let order = spans[Int(colorIndex)].order

        while wideIndex < colorWideEndIndex {
            defer { wideIndex += 1 }
            let c = b3GetConstraintW(wideBase, manifoldStarts, wideIndex, 0)!
            let localWideIndex = wideIndex - colorWideStart

            var contacts = FixedArray4<UnsafeMutablePointer<b3Contact>?>(repeating: nil)
            for lane in 0 ..< Int(B3_SIMD_WIDTH) {
                let contactIndex = B3_SIMD_WIDTH * localWideIndex + Int32(lane)
                if contactIndex < colorContactCount {
                    let spec = specs! + Int(order![Int(contactIndex)])
                    let contact = b3Array_Get(world.pointee.contacts, spec.pointee.contactId)
                    B3_ASSERT(contact.pointee.contactId == spec.pointee.contactId)
                    B3_ASSERT(contact.pointee.manifoldCount == Int32(spec.pointee.manifoldCount))
                    contacts[lane] = contact
                } else {
                    contacts[lane] = nil
                }
            }

            let manifoldCount = manifoldStarts![Int(wideIndex + 1)] - manifoldStarts![Int(wideIndex)]
            let haveRestitution = b3PrepareConstraintW(c, contacts, manifoldCount, context, warmStartScale)
            anyRestitution = anyRestitution || haveRestitution
        }

        colorIndex += 1
    }

    if anyRestitution {
        b3AtomicStoreInt(&context.pointee.anyRestitution, 1)
    }
}

// MARK: Warm start

@inline(__always)
func b3WarmStartContactsW(
    _ block: b3SolverBlock, _ context: UnsafeMutablePointer<b3StepContext>, _ base: UnsafeMutableRawPointer?,
    _ manifoldStarts: UnsafePointer<Int32>?, _ fixedManifoldCount: Int32
) {
    let states = context.pointee.states
    let zeroW = b3ZeroW()

    var next = b3GetConstraintW(base, manifoldStarts, block.startIndex, fixedManifoldCount)
    for _ in 0 ..< Int(block.count) {
        let c = next!
        let manifoldCount = fixedManifoldCount > 0 ? fixedManifoldCount : c.pointee.manifoldCount
        let anyRolling = b3AllZeroW(c.pointee.rollingResistance) == false

        var linearImpulse = b3Vec3W(X: zeroW, Y: zeroW, Z: zeroW)
        var angularImpulseA = b3Vec3W(X: zeroW, Y: zeroW, Z: zeroW)
        var angularImpulseB = b3Vec3W(X: zeroW, Y: zeroW, Z: zeroW)

        let manifolds = b3GetManifoldsW(c)
        var manifoldIndex: Int32 = 0
        while manifoldIndex < manifoldCount {
            defer { manifoldIndex += 1 }
            let cm = manifolds + Int(manifoldIndex)
            let cpBase = UnsafeMutableRawPointer(b3Address(of: &cm.pointee.points)).assumingMemoryBound(to: b3ContactConstraintPointWide.self)

            var totalNormalImpulse = zeroW
            var momentA = b3Vec3W(X: zeroW, Y: zeroW, Z: zeroW)
            var momentB = b3Vec3W(X: zeroW, Y: zeroW, Z: zeroW)

            var pointIndex: Int32 = 0
            while pointIndex < cm.pointee.pointCount {
                defer { pointIndex += 1 }
                let cp = cpBase + Int(pointIndex)
                let normalImpulse = cp.pointee.normalImpulses
                totalNormalImpulse = b3AddW(totalNormalImpulse, normalImpulse)
                momentA = b3MulAddSVW(momentA, normalImpulse, cp.pointee.anchorAs)
                momentB = b3MulAddSVW(momentB, normalImpulse, cp.pointee.anchorBs)
            }

            let normal = cm.pointee.normal
            var frictionImpulse = b3MulSVW(cm.pointee.frictionImpulse.x, cm.pointee.tangent1)
            frictionImpulse = b3MulAddSVW(frictionImpulse, cm.pointee.frictionImpulse.y, cm.pointee.tangent2)

            let linear = b3MulAddSVW(frictionImpulse, totalNormalImpulse, normal)

            let twistImpulse = b3MulSVW(cm.pointee.twistImpulse, normal)
            var angularA = b3AddVW(b3AddVW(b3CrossW(momentA, normal), b3CrossW(cm.pointee.centerA, frictionImpulse)), twistImpulse)
            var angularB = b3AddVW(b3AddVW(b3CrossW(momentB, normal), b3CrossW(cm.pointee.centerB, frictionImpulse)), twistImpulse)

            if anyRolling {
                angularA = b3AddVW(angularA, cm.pointee.rollingImpulse)
                angularB = b3AddVW(angularB, cm.pointee.rollingImpulse)
            }

            linearImpulse = b3AddVW(linearImpulse, linear)
            angularImpulseA = b3AddVW(angularImpulseA, angularA)
            angularImpulseB = b3AddVW(angularImpulseB, angularB)
        }

        let indexA = b3IndexPointer(b3Address(of: &c.pointee.indexA))
        let indexB = b3IndexPointer(b3Address(of: &c.pointee.indexB))
        var bA = b3GatherBodies(states, indexA)
        var bB = b3GatherBodies(states, indexB)

        bA.w = b3MulSubMVW(bA.w, c.pointee.invIA, angularImpulseA)
        bA.v = b3MulSubSVW(bA.v, c.pointee.invMassA, linearImpulse)
        bB.w = b3MulAddMVW(bB.w, c.pointee.invIB, angularImpulseB)
        bB.v = b3MulAddSVW(bB.v, c.pointee.invMassB, linearImpulse)

        b3ScatterBodies(states, indexA, bA)
        b3ScatterBodies(states, indexB, bB)

        next = b3NextConstraintW(c, manifoldCount)
    }
}

// MARK: Push

/// Solve the non-penetration constraints with the soft bias. No friction and no restitution.
@inline(__always)
func b3PushContactsW(
    _ block: b3SolverBlock, _ context: UnsafeMutablePointer<b3StepContext>, _ base: UnsafeMutableRawPointer?,
    _ manifoldStarts: UnsafePointer<Int32>?, _ fixedManifoldCount: Int32
) {
    let states = context.pointee.states
    let inv_h = b3SplatW(context.pointee.inv_h)
    let contactSpeed = b3SplatW(-context.pointee.world!.pointee.contactSpeed)
    let oneW = b3SplatW(1.0)
    let zeroW = b3ZeroW()

    // Stiffer for static contacts to avoid bodies getting pushed through the ground. Selected per
    // lane from the null body index instead of stored per constraint.
    let contactSoftness = context.pointee.contactSoftness
    let staticSoftness = context.pointee.staticSoftness
    let dynamicBiasRate = b3SplatW(contactSoftness.massScale * contactSoftness.biasRate)
    let dynamicMassScale = b3SplatW(contactSoftness.massScale)
    let dynamicImpulseScale = b3SplatW(contactSoftness.impulseScale)
    let staticBiasRate = b3SplatW(staticSoftness.massScale * staticSoftness.biasRate)
    let staticMassScale = b3SplatW(staticSoftness.massScale)
    let staticImpulseScale = b3SplatW(staticSoftness.impulseScale)

    var next = b3GetConstraintW(base, manifoldStarts, block.startIndex, fixedManifoldCount)
    for _ in 0 ..< Int(block.count) {
        let c = next!
        let manifoldCount = fixedManifoldCount > 0 ? fixedManifoldCount : c.pointee.manifoldCount
        let indexA = b3IndexPointer(b3Address(of: &c.pointee.indexA))
        let indexB = b3IndexPointer(b3Address(of: &c.pointee.indexB))
        var bA = b3GatherBodies(states, indexA)
        var bB = b3GatherBodies(states, indexB)

        let softMask = b3SoftMaskW(indexA, indexB)
        let biasRate = b3BlendW(dynamicBiasRate, staticBiasRate, softMask)
        let massScale = b3BlendW(dynamicMassScale, staticMassScale, softMask)
        let impulseScale = b3BlendW(dynamicImpulseScale, staticImpulseScale, softMask)

        let dp = b3SubVW(bB.dp, bA.dp)
        let invMass = b3AddW(c.pointee.invMassA, c.pointee.invMassB)

        let manifolds = b3GetManifoldsW(c)
        var manifoldIndex: Int32 = 0
        while manifoldIndex < manifoldCount {
            defer { manifoldIndex += 1 }
            let cm = manifolds + Int(manifoldIndex)
            let cpBase = UnsafeMutableRawPointer(b3Address(of: &cm.pointee.points)).assumingMemoryBound(to: b3ContactConstraintPointWide.self)

            // Convert to normals to local space to reduce transform math.
            // Read the normal rather than put on stack to avoid register spills.
            let normalSeparation = b3DotW(cm.pointee.normal, dp)
            let normalA = b3InvRotateVectorW(bA.dq, cm.pointee.normal)
            let normalB = b3InvRotateVectorW(bB.dq, cm.pointee.normal)

            var linearNormalVelocity = b3DotW(cm.pointee.normal, b3SubVW(bB.v, bA.v))
            var manifoldImpulse = zeroW

            var pointIndex: Int32 = 0
            while pointIndex < cm.pointee.pointCount {
                defer { pointIndex += 1 }
                let cp = cpBase + Int(pointIndex)

                // Fixed anchor points for applying impulses
                let rA = cp.pointee.anchorAs
                let rB = cp.pointee.anchorBs

                let s = b3AddW(b3AddW(normalSeparation, b3SubW(b3DotW(normalB, rB), b3DotW(normalA, rA))), cp.pointee.baseSeparations)

                // Apply speculative bias if separation is greater than zero, otherwise apply soft constraint bias
                let separated = b3GreaterThanW(s, zeroW)

                // Speculative bias - positive
                let specBias = b3MulW(s, inv_h)

                // Overlap bias - negative
                let overlapBias = b3MaxW(b3MulW(biasRate, s), contactSpeed)
                let velocityBias = b3BlendW(overlapBias, specBias, separated)

                let pointMassScale = b3BlendW(massScale, oneW, separated)
                let pointImpulseScale = b3BlendW(impulseScale, zeroW, separated)

                let uA = b3CrossW(rA, cm.pointee.normal)
                let uB = b3CrossW(rB, cm.pointee.normal)
                let gA = b3MulMVW(c.pointee.invIA, uA)
                let gB = b3MulMVW(c.pointee.invIB, uB)

                let vn = b3AddW(linearNormalVelocity, b3SubW(b3DotW(uB, bB.w), b3DotW(uA, bA.w)))

                let negImpulse = b3AddW(
                    b3MulW(cp.pointee.normalMasses, b3AddW(b3MulW(pointMassScale, vn), velocityBias)),
                    b3MulW(pointImpulseScale, cp.pointee.normalImpulses)
                )
                let impulse = b3MaxW(b3NegW(negImpulse), b3NegW(cp.pointee.normalImpulses))
                cp.pointee.normalImpulses = b3AddW(cp.pointee.normalImpulses, impulse)

                linearNormalVelocity = b3MulAddW(linearNormalVelocity, invMass, impulse)
                manifoldImpulse = b3AddW(manifoldImpulse, impulse)
                bA.w = b3MulSubSVW(bA.w, impulse, gA)
                bB.w = b3MulAddSVW(bB.w, impulse, gB)
            }

            let P = b3MulSVW(manifoldImpulse, cm.pointee.normal)
            bA.v = b3MulSubSVW(bA.v, c.pointee.invMassA, P)
            bB.v = b3MulAddSVW(bB.v, c.pointee.invMassB, P)
        }

        b3ScatterBodies(states, indexA, bA)
        b3ScatterBodies(states, indexB, bB)

        next = b3NextConstraintW(c, manifoldCount)
    }
}

// MARK: Solve

/// Solve the normal constraint, friction, and rolling resistance.
@inline(__always)
func b3SolveContactsW(
    _ block: b3SolverBlock, _ context: UnsafeMutablePointer<b3StepContext>, _ base: UnsafeMutableRawPointer?,
    _ manifoldStarts: UnsafePointer<Int32>?, _ fixedManifoldCount: Int32
) {
    let states = context.pointee.states
    let inv_h = b3SplatW(context.pointee.inv_h)
    let oneW = b3SplatW(1.0)
    let zeroW = b3ZeroW()
    let epsilonW = b3SplatW(FLT_EPSILON)

    var next = b3GetConstraintW(base, manifoldStarts, block.startIndex, fixedManifoldCount)
    for _ in 0 ..< Int(block.count) {
        let c = next!
        let manifoldCount = fixedManifoldCount > 0 ? fixedManifoldCount : c.pointee.manifoldCount
        let indexA = b3IndexPointer(b3Address(of: &c.pointee.indexA))
        let indexB = b3IndexPointer(b3Address(of: &c.pointee.indexB))
        var bA = b3GatherBodies(states, indexA)
        var bB = b3GatherBodies(states, indexB)

        let anyRolling = b3AllZeroW(c.pointee.rollingResistance) == false
        let dp = b3SubVW(bB.dp, bA.dp)
        let invMass = b3AddW(c.pointee.invMassA, c.pointee.invMassB)

        let manifolds = b3GetManifoldsW(c)
        var manifoldIndex: Int32 = 0
        while manifoldIndex < manifoldCount {
            defer { manifoldIndex += 1 }
            let cm = manifolds + Int(manifoldIndex)
            let cpBase = UnsafeMutableRawPointer(b3Address(of: &cm.pointee.points)).assumingMemoryBound(to: b3ContactConstraintPointWide.self)

            // Read the normal rather than put on stack to avoid register spills.
            let normalSeparation = b3DotW(cm.pointee.normal, dp)
            let normalA = b3InvRotateVectorW(bA.dq, cm.pointee.normal)
            let normalB = b3InvRotateVectorW(bB.dq, cm.pointee.normal)

            let dv = b3SubVW(bB.v, bA.v)
            var linearNormalVelocity = b3DotW(cm.pointee.normal, dv)
            let linearTangentVelocity1 = b3SubW(b3DotW(cm.pointee.tangent1, dv), cm.pointee.tangentVelocity1)
            let linearTangentVelocity2 = b3SubW(b3DotW(cm.pointee.tangent2, dv), cm.pointee.tangentVelocity2)
            var manifoldImpulse = zeroW

            var totalNormalImpulse = zeroW
            var totalTwistLimit = zeroW

            // Normal contraints
            var pointIndex: Int32 = 0
            while pointIndex < cm.pointee.pointCount {
                defer { pointIndex += 1 }
                let cp = cpBase + Int(pointIndex)

                // Fixed anchor points for applying impulses
                let rA = cp.pointee.anchorAs
                let rB = cp.pointee.anchorBs

                let s = b3AddW(b3AddW(normalSeparation, b3SubW(b3DotW(normalB, rB), b3DotW(normalA, rA))), cp.pointee.baseSeparations)

                // Speculative bias, positive if separated and zero if overlapped
                let velocityBias = b3MaxW(zeroW, b3MulW(s, inv_h))

                let uA = b3CrossW(rA, cm.pointee.normal)
                let uB = b3CrossW(rB, cm.pointee.normal)
                let gA = b3MulMVW(c.pointee.invIA, uA)
                let gB = b3MulMVW(c.pointee.invIB, uB)

                let vn = b3AddW(linearNormalVelocity, b3SubW(b3DotW(uB, bB.w), b3DotW(uA, bA.w)))

                let negImpulse = b3MulW(cp.pointee.normalMasses, b3AddW(vn, velocityBias))
                let impulse = b3MaxW(b3NegW(negImpulse), b3NegW(cp.pointee.normalImpulses))
                let newImpulse = b3AddW(cp.pointee.normalImpulses, impulse)
                cp.pointee.normalImpulses = newImpulse
                cp.pointee.totalNormalImpulses = b3AddW(cp.pointee.totalNormalImpulses, newImpulse)
                totalNormalImpulse = b3AddW(totalNormalImpulse, newImpulse)
                totalTwistLimit = b3AddW(totalTwistLimit, b3MulW(cp.pointee.leverArms, newImpulse))

                linearNormalVelocity = b3MulAddW(linearNormalVelocity, invMass, impulse)
                manifoldImpulse = b3AddW(manifoldImpulse, impulse)
                bA.w = b3MulSubSVW(bA.w, impulse, gA)
                bB.w = b3MulAddSVW(bB.w, impulse, gB)
            }

            // Rolling resistance. After normal constraints because it uses the normal impulse.
            if anyRolling {
                // flip A/B order to negate
                var deltaImpulse = b3MulMVW(c.pointee.rollingMass, b3SubVW(bA.w, bB.w))
                let oldImpulse = cm.pointee.rollingImpulse
                cm.pointee.rollingImpulse = b3AddVW(oldImpulse, deltaImpulse)

                let maxImpulse = b3MulW(c.pointee.rollingResistance, totalNormalImpulse)
                let lengthSquared = b3DotW(cm.pointee.rollingImpulse, cm.pointee.rollingImpulse)

                // if ( magSqr > maxLambda * maxLambda + FLT_EPSILON )
                //{
                //	c->rollingImpulse *= maxLambda / sqrtf( magSqr );
                // }

                let mask = b3GreaterThanW(lengthSquared, b3MulAddW(epsilonW, maxImpulse, maxImpulse))

                // No approximate _mm_rsqrt_ps here to maintain cross-platform determinism
                let normalize = b3DivW(maxImpulse, b3AddW(b3SqrtW(lengthSquared), epsilonW))
                let scale = b3BlendW(oneW, normalize, mask)

                // Blend the result to ensure there are no +/-0 determinism problems, since 0 * -1 == -0.
                let scaledImpulse = b3MulSVW(scale, cm.pointee.rollingImpulse)
                cm.pointee.rollingImpulse.X = b3BlendW(zeroW, scaledImpulse.X, cm.pointee.rollingMask)
                cm.pointee.rollingImpulse.Y = b3BlendW(zeroW, scaledImpulse.Y, cm.pointee.rollingMask)
                cm.pointee.rollingImpulse.Z = b3BlendW(zeroW, scaledImpulse.Z, cm.pointee.rollingMask)

                deltaImpulse = b3SubVW(cm.pointee.rollingImpulse, oldImpulse)

                bA.w = b3MulSubMVW(bA.w, c.pointee.invIA, deltaImpulse)
                bB.w = b3MulAddMVW(bB.w, c.pointee.invIB, deltaImpulse)
            }

            // Central twist friction. Friction goes last to improve stacking stability.
            do {
                let twistSpeed = b3DotW(cm.pointee.normal, b3SubVW(bB.w, bA.w))
                let maxLambda = b3MulW(c.pointee.friction, totalTwistLimit)
                let oldImpulse = cm.pointee.twistImpulse
                var impulse = b3NegW(b3MulW(cm.pointee.twistMass, twistSpeed))
                impulse = b3MaxW(b3SubW(b3NegW(maxLambda), oldImpulse), b3MinW(impulse, b3SubW(maxLambda, oldImpulse)))
                cm.pointee.twistImpulse = b3AddW(oldImpulse, impulse)

                bA.w = b3MulSubSVW(bA.w, impulse, b3MulMVW(c.pointee.invIA, cm.pointee.normal))
                bB.w = b3MulAddSVW(bB.w, impulse, b3MulMVW(c.pointee.invIB, cm.pointee.normal))
            }

            // Central friction. Friction goes last to improve stacking stability.
            do {
                let tangent1 = cm.pointee.tangent1
                let tangent2 = cm.pointee.tangent2

                // Fixed anchor points for applying impulses
                let rA = cm.pointee.centerA
                let rB = cm.pointee.centerB

                let angularRelativeVelocity = b3SubVW(b3CrossW(bB.w, rB), b3CrossW(bA.w, rA))

                // Relative tangent velocity at contact
                let vt = b3Vec2W(
                    x: b3AddW(linearTangentVelocity1, b3DotW(angularRelativeVelocity, tangent1)),
                    y: b3AddW(linearTangentVelocity2, b3DotW(angularRelativeVelocity, tangent2))
                )

                // Incremental tangent impulse
                var deltaImpulse = b3MulMV2W(cm.pointee.tangentMass, vt)
                deltaImpulse = b3Vec2W(x: b3NegW(deltaImpulse.x), y: b3NegW(deltaImpulse.y))
                var newImpulse = b3AddV2W(cm.pointee.frictionImpulse, deltaImpulse)

                let maxImpulse = b3MulW(c.pointee.friction, totalNormalImpulse)

                // Clamp the accumulated impulse
                let lengthSquared = b3AddW(b3MulW(newImpulse.x, newImpulse.x), b3MulW(newImpulse.y, newImpulse.y))

                // Max impulse can be zero
                let mask = b3GreaterThanW(lengthSquared, b3MulW(maxImpulse, maxImpulse))

                // No approximate _mm_rsqrt_ps here to maintain cross-platform determinism. Add epsilon to avoid divide by
                // zero.
                let normalize = b3DivW(maxImpulse, b3AddW(b3SqrtW(lengthSquared), epsilonW))
                let scale = b3BlendW(oneW, normalize, mask)
                newImpulse = b3Vec2W(x: b3MulW(scale, newImpulse.x), y: b3MulW(scale, newImpulse.y))

                deltaImpulse = b3Vec2W(
                    x: b3SubW(newImpulse.x, cm.pointee.frictionImpulse.x),
                    y: b3SubW(newImpulse.y, cm.pointee.frictionImpulse.y)
                )

                cm.pointee.frictionImpulse = newImpulse

                // Apply delta impulse
                var P = b3AddVW(b3MulSVW(deltaImpulse.x, tangent1), b3MulSVW(deltaImpulse.y, tangent2))
                bA.w = b3MulSubMVW(bA.w, c.pointee.invIA, b3CrossW(rA, P))
                bB.w = b3MulAddMVW(bB.w, c.pointee.invIB, b3CrossW(rB, P))

                P = b3MulAddSVW(P, manifoldImpulse, cm.pointee.normal)
                bA.v = b3MulSubSVW(bA.v, c.pointee.invMassA, P)
                bB.v = b3MulAddSVW(bB.v, c.pointee.invMassB, P)
            }
        }

        b3ScatterBodies(states, indexA, bA)
        b3ScatterBodies(states, indexB, bB)

        next = b3NextConstraintW(c, manifoldCount)
    }
}

// MARK: Restitution

@inline(__always)
func b3ApplyRestitutionW(
    _ block: b3SolverBlock, _ context: UnsafeMutablePointer<b3StepContext>, _ base: UnsafeMutableRawPointer?,
    _ manifoldStarts: UnsafePointer<Int32>?, _ fixedManifoldCount: Int32
) {
    let states = context.pointee.states
    let inv_h = b3SplatW(context.pointee.inv_h)
    let negRestitutionThreshold = b3SplatW(-context.pointee.world!.pointee.restitutionThreshold)
    let zeroW = b3ZeroW()
    let propagate = context.pointee.world!.pointee.enableRestitutionPropagation

    var next = b3GetConstraintW(base, manifoldStarts, block.startIndex, fixedManifoldCount)
    for _ in 0 ..< Int(block.count) {
        let c = next!
        let manifoldCount = fixedManifoldCount > 0 ? fixedManifoldCount : c.pointee.manifoldCount
        next = b3NextConstraintW(c, manifoldCount)

        if propagate == false && b3AllZeroW(c.pointee.restitution) {
            continue
        }

        let indexA = b3IndexPointer(b3Address(of: &c.pointee.indexA))
        let indexB = b3IndexPointer(b3Address(of: &c.pointee.indexB))
        var bA = b3GatherBodies(states, indexA)
        var bB = b3GatherBodies(states, indexB)

        let restitutionMask = b3GreaterThanW(c.pointee.restitution, zeroW)
        let dp = b3SubVW(bB.dp, bA.dp)

        let manifolds = b3GetManifoldsW(c)
        var manifoldIndex: Int32 = 0
        while manifoldIndex < manifoldCount {
            defer { manifoldIndex += 1 }
            let cm = manifolds + Int(manifoldIndex)
            let cpBase = UnsafeMutableRawPointer(b3Address(of: &cm.pointee.points)).assumingMemoryBound(to: b3ContactConstraintPointWide.self)

            let normalSeparation = b3DotW(cm.pointee.normal, dp)
            let normalA = b3InvRotateVectorW(bA.dq, cm.pointee.normal)
            let normalB = b3InvRotateVectorW(bB.dq, cm.pointee.normal)

            // Read the point count rather than put on stack to avoid register spills.
            var pointIndex: Int32 = 0
            while pointIndex < cm.pointee.pointCount {
                defer { pointIndex += 1 }
                let cp = cpBase + Int(pointIndex)

                let rA = cp.pointee.anchorAs
                let rB = cp.pointee.anchorBs

                let s = b3AddW(b3AddW(normalSeparation, b3SubW(b3DotW(normalB, rB), b3DotW(normalA, rA))), cp.pointee.baseSeparations)

                let normalMass = propagate ? cp.pointee.normalMasses : b3BlendW(zeroW, cp.pointee.normalMasses, restitutionMask)

                let compressionImpulse = b3SubW(cp.pointee.totalNormalImpulses, cp.pointee.restitutionImpulses)
                let armed = b3AndW(
                    b3AndW(restitutionMask, b3LessThanW(cp.pointee.relativeVelocities, negRestitutionThreshold)),
                    b3GreaterThanW(compressionImpulse, zeroW)
                )

                let specBias = b3MaxW(zeroW, b3MulW(s, inv_h))
                let velocityBias = b3BlendW(specBias, b3MulW(c.pointee.restitution, cp.pointee.relativeVelocities), armed)

                let vrA = b3AddVW(bA.v, b3CrossW(bA.w, rA))
                let vrB = b3AddVW(bB.v, b3CrossW(bB.w, rB))
                let vn = b3DotW(b3SubVW(vrB, vrA), cm.pointee.normal)

                let negImpulse = b3MulW(normalMass, b3AddW(vn, velocityBias))

                let newImpulse = b3MaxW(b3SubW(cp.pointee.normalImpulses, negImpulse), zeroW)
                var impulse = b3SubW(newImpulse, cp.pointee.normalImpulses)

                let approachImpulse = b3MinW(b3MaxW(b3NegW(b3MulW(normalMass, vn)), zeroW), b3MaxW(impulse, zeroW))
                let allowance = b3SubW(
                    b3MulW(c.pointee.restitution, b3AddW(compressionImpulse, approachImpulse)), cp.pointee.restitutionImpulses
                )
                let maxImpulse = b3AddW(approachImpulse, b3MaxW(allowance, zeroW))
                impulse = b3BlendW(impulse, b3MinW(impulse, maxImpulse), armed)

                cp.pointee.normalImpulses = b3AddW(cp.pointee.normalImpulses, impulse)
                cp.pointee.restitutionImpulses = b3AddW(cp.pointee.restitutionImpulses, b3SubW(impulse, approachImpulse))
                cp.pointee.totalNormalImpulses = b3AddW(cp.pointee.totalNormalImpulses, impulse)

                let P = b3MulSVW(impulse, cm.pointee.normal)
                bA.w = b3MulSubMVW(bA.w, c.pointee.invIA, b3CrossW(rA, P))
                bA.v = b3MulSubSVW(bA.v, c.pointee.invMassA, P)
                bB.w = b3MulAddMVW(bB.w, c.pointee.invIB, b3CrossW(rB, P))
                bB.v = b3MulAddSVW(bB.v, c.pointee.invMassB, P)
            }
        }

        b3ScatterBodies(states, indexA, bA)
        b3ScatterBodies(states, indexB, bB)
    }
}

// MARK: Store impulses

/// Store impulses by contact constraint
@inline(__always)
func b3StoreImpulsesW(
    _ block: b3SolverBlock, _ context: UnsafeMutablePointer<b3StepContext>, _ workerIndex: Int32, _ base: UnsafeMutableRawPointer?,
    _ manifoldStarts: UnsafePointer<Int32>?, _ fixedManifoldCount: Int32
) {
    let world = context.pointee.world!
    let taskContext = world.pointee.taskContexts.data! + Int(workerIndex)
    var hasHitEvents = taskContext.pointee.hasHitEvents
    let negHitThreshold = -world.pointee.hitEventThreshold

    var next = b3GetConstraintW(base, manifoldStarts, block.startIndex, fixedManifoldCount)
    for _ in 0 ..< Int(block.count) {
        let c = next!
        let manifoldCount = fixedManifoldCount > 0 ? fixedManifoldCount : c.pointee.manifoldCount
        let manifolds = b3GetManifoldsW(c)

        // Pay the cache misses up front.
        var laneManifolds = FixedArray4<UnsafeMutablePointer<b3Manifold>?>(repeating: nil)
        for lane in 0 ..< Int(B3_SIMD_WIDTH) {
            let contact = c.pointee.contacts[lane]
            laneManifolds[lane] = contact != nil ? contact!.pointee.manifolds : nil
        }

        for lane in 0 ..< Int(B3_SIMD_WIDTH) {
            guard let contact = c.pointee.contacts[lane] else {
                continue
            }
            let laneIndex = Int32(lane)

            let laneManifoldCount = fixedManifoldCount > 0 ? fixedManifoldCount : contact.pointee.manifoldCount
            B3_ASSERT(laneManifoldCount == contact.pointee.manifoldCount && laneManifoldCount <= manifoldCount)

            var manifoldIndex: Int32 = 0
            while manifoldIndex < laneManifoldCount {
                defer { manifoldIndex += 1 }
                let cm = manifolds + Int(manifoldIndex)
                let m = laneManifolds[lane]! + Int(manifoldIndex)

                let f1 = cm.pointee.frictionImpulse.x[laneIndex]
                let f2 = cm.pointee.frictionImpulse.y[laneIndex]
                let tangent1 = cm.pointee.tangent1
                let tangent2 = cm.pointee.tangent2
                m.pointee.frictionImpulse = b3Vec3(
                    x: f1 * tangent1.X[laneIndex] + f2 * tangent2.X[laneIndex],
                    y: f1 * tangent1.Y[laneIndex] + f2 * tangent2.Y[laneIndex],
                    z: f1 * tangent1.Z[laneIndex] + f2 * tangent2.Z[laneIndex]
                )
                m.pointee.twistImpulse = cm.pointee.twistImpulse[laneIndex]
                m.pointee.rollingImpulse = b3Vec3(
                    x: cm.pointee.rollingImpulse.X[laneIndex],
                    y: cm.pointee.rollingImpulse.Y[laneIndex],
                    z: cm.pointee.rollingImpulse.Z[laneIndex]
                )

                let pointCount = m.pointee.pointCount
                B3_ASSERT(pointCount <= cm.pointee.pointCount)
                let cpBase = UnsafeMutableRawPointer(b3Address(of: &cm.pointee.points)).assumingMemoryBound(to: b3ContactConstraintPointWide.self)
                let mpBase = UnsafeMutableRawPointer(b3Address(of: &m.pointee.points)).assumingMemoryBound(to: b3ManifoldPoint.self)
                var pointIndex: Int32 = 0
                while pointIndex < pointCount {
                    defer { pointIndex += 1 }
                    let cp = cpBase + Int(pointIndex)

                    let mp = mpBase + Int(pointIndex)
                    mp.pointee.normalImpulse = cp.pointee.normalImpulses[laneIndex]
                    mp.pointee.totalNormalImpulse = cp.pointee.totalNormalImpulses[laneIndex]
                }
            }

            if (contact.pointee.flags & b3_simEnableHitEvent) != 0 {
                var flagged = false
                manifoldIndex = 0
                while manifoldIndex < laneManifoldCount && flagged == false {
                    defer { manifoldIndex += 1 }
                    let m = contact.pointee.manifolds! + Int(manifoldIndex)
                    let mpBase = UnsafeMutableRawPointer(b3Address(of: &m.pointee.points)).assumingMemoryBound(to: b3ManifoldPoint.self)
                    var pointIndex: Int32 = 0
                    while pointIndex < m.pointee.pointCount {
                        defer { pointIndex += 1 }
                        let mp = mpBase + Int(pointIndex)

                        // Need to check total impulse because the point may be speculative and not colliding
                        if mp.pointee.normalVelocity < negHitThreshold && mp.pointee.totalNormalImpulse > 0.0 {
                            b3SetBit(&taskContext.pointee.hitEventBitSet, contact.pointee.contactId)
                            hasHitEvents = true
                            flagged = true
                            break
                        }
                    }
                }
            }
        }

        next = b3NextConstraintW(c, manifoldCount)
    }

    taskContext.pointee.hasHitEvents = hasHitEvents
}

// MARK: Entry points

// These wrappers allow the implementation be shared between convex and mesh contacts.

func b3WarmStartContacts_ConvexW4(_ block: b3SolverBlock, _ context: UnsafeMutablePointer<b3StepContext>) {
    b3WarmStartContactsW(block, context, context.pointee.graph!.pointee.colors[Int(block.colorIndex)].wideConstraints, nil, 1)
}

func b3PushContacts_ConvexW4(_ block: b3SolverBlock, _ context: UnsafeMutablePointer<b3StepContext>) {
    b3PushContactsW(block, context, context.pointee.graph!.pointee.colors[Int(block.colorIndex)].wideConstraints, nil, 1)
}

func b3SolveContacts_ConvexW4(_ block: b3SolverBlock, _ context: UnsafeMutablePointer<b3StepContext>) {
    b3SolveContactsW(block, context, context.pointee.graph!.pointee.colors[Int(block.colorIndex)].wideConstraints, nil, 1)
}

func b3ApplyRestitution_ConvexW4(_ block: b3SolverBlock, _ context: UnsafeMutablePointer<b3StepContext>) {
    b3ApplyRestitutionW(block, context, context.pointee.graph!.pointee.colors[Int(block.colorIndex)].wideConstraints, nil, 1)
}

func b3StoreImpulses_ConvexW4(_ block: b3SolverBlock, _ context: UnsafeMutablePointer<b3StepContext>, _ workerIndex: Int32) {
    b3StoreImpulsesW(block, context, workerIndex, context.pointee.wideConstraints, nil, 1)
}

func b3WarmStartContacts_MeshWideW4(_ block: b3SolverBlock, _ context: UnsafeMutablePointer<b3StepContext>) {
    let color = context.pointee.graph!.pointee.colors[Int(block.colorIndex)]
    b3WarmStartContactsW(block, context, color.wideMeshConstraints, UnsafePointer(color.wideMeshManifoldStarts), 0)
}

func b3PushContacts_MeshWideW4(_ block: b3SolverBlock, _ context: UnsafeMutablePointer<b3StepContext>) {
    let color = context.pointee.graph!.pointee.colors[Int(block.colorIndex)]
    b3PushContactsW(block, context, color.wideMeshConstraints, UnsafePointer(color.wideMeshManifoldStarts), 0)
}

func b3SolveContacts_MeshWideW4(_ block: b3SolverBlock, _ context: UnsafeMutablePointer<b3StepContext>) {
    let color = context.pointee.graph!.pointee.colors[Int(block.colorIndex)]
    b3SolveContactsW(block, context, color.wideMeshConstraints, UnsafePointer(color.wideMeshManifoldStarts), 0)
}

func b3ApplyRestitution_MeshWideW4(_ block: b3SolverBlock, _ context: UnsafeMutablePointer<b3StepContext>) {
    let color = context.pointee.graph!.pointee.colors[Int(block.colorIndex)]
    b3ApplyRestitutionW(block, context, color.wideMeshConstraints, UnsafePointer(color.wideMeshManifoldStarts), 0)
}

func b3StoreImpulses_MeshWideW4(_ block: b3SolverBlock, _ context: UnsafeMutablePointer<b3StepContext>, _ workerIndex: Int32) {
    b3StoreImpulsesW(
        block, context, workerIndex, context.pointee.wideMeshConstraints, UnsafePointer(context.pointee.wideMeshManifoldStarts), 0
    )
}

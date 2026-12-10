//
//  SIMDWide.swift
//  Physics3D
//
//  Box3D's simd_wide.h, built 4 wide as wide4.c builds it
//  (`B3_SIMD_WIDTH 4`): the width-neutral names convex_manifold_wide.inl
//  and contact_solver_wide.inl are written in, each the `W4` function of
//  SIMD.swift. SPDX-FileCopyrightText: 2026 Erin Catto
//  SPDX-License-Identifier: MIT
//

/// `B3_SIMD_WIDTH` of the 4-wide build.
let B3_SIMD_WIDTH: Int32 = 4

/// `B3_WIDE_ALIGNMENT`: the byte alignment Box3D gives wide arrays.
let B3_WIDE_ALIGNMENT: Int32 = 4 * B3_SIMD_WIDTH

typealias b3FloatW = b3FloatW4
typealias b3Vec3W = b3Vec3W4

@inline(__always)
func b3ZeroW() -> b3FloatW {
    b3ZeroW4()
}

@inline(__always)
func b3SplatW(_ scalar: Float) -> b3FloatW {
    b3SplatW4(scalar)
}

@inline(__always)
func b3SetW(_ a: Float, _ b: Float, _ c: Float, _ d: Float) -> b3FloatW {
    b3SetW4(a, b, c, d)
}

@inline(__always)
func b3LoadW(_ data: UnsafePointer<Float>) -> b3FloatW {
    b3LoadW4(data)
}

@inline(__always)
func b3StoreW(_ data: UnsafeMutablePointer<Float>, _ a: b3FloatW) {
    b3StoreW4(data, a)
}

@inline(__always)
func b3NegW(_ a: b3FloatW) -> b3FloatW {
    b3NegW4(a)
}

@inline(__always)
func b3AbsW(_ a: b3FloatW) -> b3FloatW {
    b3AbsW4(a)
}

@inline(__always)
func b3AddW(_ a: b3FloatW, _ b: b3FloatW) -> b3FloatW {
    b3AddW4(a, b)
}

@inline(__always)
func b3SubW(_ a: b3FloatW, _ b: b3FloatW) -> b3FloatW {
    b3SubW4(a, b)
}

@inline(__always)
func b3MulW(_ a: b3FloatW, _ b: b3FloatW) -> b3FloatW {
    b3MulW4(a, b)
}

@inline(__always)
func b3DivW(_ a: b3FloatW, _ b: b3FloatW) -> b3FloatW {
    b3DivW4(a, b)
}

@inline(__always)
func b3SqrtW(_ a: b3FloatW) -> b3FloatW {
    b3SqrtW4(a)
}

@inline(__always)
func b3MulAddW(_ a: b3FloatW, _ b: b3FloatW, _ c: b3FloatW) -> b3FloatW {
    b3MulAddW4(a, b, c)
}

@inline(__always)
func b3MinW(_ a: b3FloatW, _ b: b3FloatW) -> b3FloatW {
    b3MinW4(a, b)
}

@inline(__always)
func b3MaxW(_ a: b3FloatW, _ b: b3FloatW) -> b3FloatW {
    b3MaxW4(a, b)
}

@inline(__always)
func b3AndW(_ a: b3FloatW, _ b: b3FloatW) -> b3FloatW {
    b3AndW4(a, b)
}

@inline(__always)
func b3OrW(_ a: b3FloatW, _ b: b3FloatW) -> b3FloatW {
    b3OrW4(a, b)
}

@inline(__always)
func b3AndNotW(_ a: b3FloatW, _ b: b3FloatW) -> b3FloatW {
    b3AndNotW4(a, b)
}

@inline(__always)
func b3SoftMaskW(_ indexA: UnsafePointer<Int32>, _ indexB: UnsafePointer<Int32>) -> b3FloatW {
    b3SoftMaskW4(indexA, indexB)
}

@inline(__always)
func b3GreaterThanW(_ a: b3FloatW, _ b: b3FloatW) -> b3FloatW {
    b3GreaterThanW4(a, b)
}

@inline(__always)
func b3LessThanW(_ a: b3FloatW, _ b: b3FloatW) -> b3FloatW {
    b3LessThanW4(a, b)
}

@inline(__always)
func b3EqualsW(_ a: b3FloatW, _ b: b3FloatW) -> b3FloatW {
    b3EqualsW4(a, b)
}

@inline(__always)
func b3AllZeroW(_ a: b3FloatW) -> Bool {
    b3AllZeroW4(a)
}

@inline(__always)
func b3AnyTrueW(_ mask: b3FloatW) -> Bool {
    b3AnyTrueW4(mask)
}

@inline(__always)
func b3BlendW(_ a: b3FloatW, _ b: b3FloatW, _ mask: b3FloatW) -> b3FloatW {
    b3BlendW4(a, b, mask)
}

@inline(__always)
func b3EmbedIndexW(_ value: b3FloatW, _ baseIndex: Int32, _ bitCount: Int32) -> b3FloatW {
    b3EmbedIndexW4(value, baseIndex, bitCount)
}

@inline(__always)
func b3MinIndexW(_ a: b3FloatW, _ bitCount: Int32) -> Int32 {
    b3MinIndexW4(a, bitCount)
}

@inline(__always)
func b3TransposeW(
    _ r0: b3FloatW, _ r1: b3FloatW, _ r2: b3FloatW, _ r3: b3FloatW,
    _ c0: inout b3FloatW, _ c1: inout b3FloatW, _ c2: inout b3FloatW, _ c3: inout b3FloatW
) {
    b3TransposeW4(r0, r1, r2, r3, &c0, &c1, &c2, &c3)
}

@inline(__always)
func b3LoadVW(_ x: UnsafePointer<Float>, _ y: UnsafePointer<Float>, _ z: UnsafePointer<Float>) -> b3Vec3W {
    b3LoadVW4(x, y, z)
}

@inline(__always)
func b3StoreVW(_ x: UnsafeMutablePointer<Float>, _ y: UnsafeMutablePointer<Float>, _ z: UnsafeMutablePointer<Float>, _ v: b3Vec3W) {
    b3StoreVW4(x, y, z, v)
}

@inline(__always)
func b3SplatVW(_ v: b3Vec3) -> b3Vec3W {
    b3SplatVW4(v)
}

@inline(__always)
func b3NegVW(_ a: b3Vec3W) -> b3Vec3W {
    b3NegVW4(a)
}

@inline(__always)
func b3MulSVW(_ s: b3FloatW, _ a: b3Vec3W) -> b3Vec3W {
    b3MulSVW4(s, a)
}

@inline(__always)
func b3MulSubSVW(_ a: b3Vec3W, _ s: b3FloatW, _ b: b3Vec3W) -> b3Vec3W {
    b3MulSubSVW4(a, s, b)
}

@inline(__always)
func b3MulAddSVW(_ a: b3Vec3W, _ s: b3FloatW, _ b: b3Vec3W) -> b3Vec3W {
    b3MulAddSVW4(a, s, b)
}

@inline(__always)
func b3SubVW(_ a: b3Vec3W, _ b: b3Vec3W) -> b3Vec3W {
    b3SubVW4(a, b)
}

@inline(__always)
func b3AddVW(_ a: b3Vec3W, _ b: b3Vec3W) -> b3Vec3W {
    b3AddVW4(a, b)
}

@inline(__always)
func b3DotW(_ a: b3Vec3W, _ b: b3Vec3W) -> b3FloatW {
    b3DotW4(a, b)
}

@inline(__always)
func b3CrossW(_ a: b3Vec3W, _ b: b3Vec3W) -> b3Vec3W {
    b3CrossW4(a, b)
}

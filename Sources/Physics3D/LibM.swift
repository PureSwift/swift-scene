//
//  LibM.swift
//  Physics3D
//
//  The C library's `remainderf`, which Box3D's `b3UnwindAngle` calls: musl's
//  remquof without the quotient. Copyright © 2005-2020 Rich Felker, et al.
//  MIT licensed.
//
//  IEEE 754's remainder is exact, so every conforming libm gives the same
//  bits; this one needs no libm, which a wasm32 guest may not have.
//

/// IEEE 754 remainder: `x - n·y`, `n` the integer nearest `x / y`, ties to
/// even. C's `remainderf`.
func remainderf(_ x: Float, _ y: Float) -> Float {
    var uxi = x.bitPattern
    var uyi = y.bitPattern
    var ex = Int32(truncatingIfNeeded: uxi >> 23 & 0xff)
    var ey = Int32(truncatingIfNeeded: uyi >> 23 & 0xff)
    let sx = uxi >> 31 != 0
    let sy = uyi >> 31 != 0
    var q: UInt32 = 0
    var i: UInt32

    if uyi << 1 == 0 || y.isNaN || ex == 0xff {
        return (x * y) / (x * y)
    }
    if uxi << 1 == 0 {
        return x
    }

    // normalize x and y
    if ex == 0 {
        i = uxi << 9
        while i >> 31 == 0 {
            ex -= 1
            i <<= 1
        }
        uxi <<= UInt32(-ex + 1)
    } else {
        uxi &= UInt32.max >> 9
        uxi |= 1 << 23
    }
    if ey == 0 {
        i = uyi << 9
        while i >> 31 == 0 {
            ey -= 1
            i <<= 1
        }
        uyi <<= UInt32(-ey + 1)
    } else {
        uyi &= UInt32.max >> 9
        uyi |= 1 << 23
    }

    var reduce = true
    if ex < ey {
        if ex + 1 != ey {
            return x
        }
        reduce = false
    }

    if reduce {
        // x mod y
        while ex > ey {
            i = uxi &- uyi
            if i >> 31 == 0 {
                uxi = i
                q &+= 1
            }
            uxi <<= 1
            q <<= 1
            ex -= 1
        }
        i = uxi &- uyi
        if i >> 31 == 0 {
            uxi = i
            q &+= 1
        }
        if uxi == 0 {
            ex = -30
        } else {
            while uxi >> 23 == 0 {
                uxi <<= 1
                ex -= 1
            }
        }
    }

    // scale result and decide between |x| and |x|-|y|
    if ex > 0 {
        uxi -= 1 << 23
        uxi |= UInt32(ex) << 23
    } else {
        uxi >>= UInt32(-ex + 1)
    }
    var r = Float(bitPattern: uxi)
    var ay = y
    if sy {
        ay = -ay
    }
    if ex == ey || (ex + 1 == ey && (2 * r > ay || (2 * r == ay && q % 2 != 0))) {
        r -= ay
    }
    return sx ? -r : r
}

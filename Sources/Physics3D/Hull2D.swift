//
//  Hull2D.swift
//  Physics3D
//
//  The 2D hull of Box3D's hull.c (Andrew's monotone chain), which contact
//  manifold reduction uses, and qsort.h's quicksort it sorts with.
//  SPDX-FileCopyrightText: 2026 Erin Catto
//  SPDX-License-Identifier: MIT
//  qsort.h: Copyright (c) 2013, 2017 Alexey Tourbin. SPDX-License-Identifier: MIT
//

// MARK: qsort.h

/// qsort.h's `QSORT`: a traditional quicksort which mostly follows
/// [Sedgewick 1978], over indices, with `less(i, j)` comparing A[i] to A[j]
/// and `swap(i, j)` exchanging them. The same comparisons and swaps in the
/// same order as C's, so equal elements end up where C's do.
@inline(__always)
func QSORT(_ n: Int, _ less: (Int, Int) -> Bool, _ swap: (Int, Int) -> Void) {
    if n > 1 {
        Q_LOOP(n, less, swap)
    }
}

/// When the size of [q_l,q_r], i.e. q_r-q_l+1, is greater than or equal to
/// Q_THRESH, the algorithm performs recursive partitioning. When the size
/// drops below Q_THRESH, the algorithm switches to insertion sort.
private let Q_THRESH = 16

/// Sort 3 elements.
@inline(__always)
private func Q_SORT3(_ a1: Int, _ a2: Int, _ a3: Int, _ less: (Int, Int) -> Bool, _ swap: (Int, Int) -> Void) {
    if less(a2, a1) {
        if less(a3, a2) {
            swap(a1, a3)
        } else {
            swap(a1, a2)
            if less(a3, a2) {
                swap(a2, a3)
            }
        }
    } else if less(a3, a2) {
        swap(a2, a3)
        if less(a2, a1) {
            swap(a1, a2)
        }
    }
}

private func Q_LOOP(_ n: Int, _ less: (Int, Int) -> Bool, _ swap: (Int, Int) -> Void) {
    var l = 0
    var r = n - 1
    // the number of frames pushed to the stack
    var sp = 0
    // 48 frames, as C's on a 64-bit target.
    withUnsafeTemporaryAllocation(of: (Int, Int).self, capacity: 48) { st in
        while true {
            if r - l + 1 >= Q_THRESH {
                // Partition [l,r] around a pivot. After partitioning,
                // [l,j] are the elements that are less than or equal to the pivot,
                // while [i,r] are the elements greater than or equal to the pivot.

                // The middle element, not to be confused with the median.
                let m = l + ((r - l) >> 1)
                // Reorder the second, the middle, and the last items.
                Q_SORT3(l + 1, m, r, less, swap)
                // Place the median at the beginning.
                swap(l, m)
                // Partition [l+2, r-1] around the median which is in l.
                // i and j are initially off by one, they get decremented
                // in the do-while loops.
                var i = l + 1
                var j = r
                while true {
                    repeat {
                        i += 1
                    } while less(i, l)
                    repeat {
                        j -= 1
                    } while less(l, j)
                    if i >= j {
                        break
                    }
                    swap(i, j)
                }
                // Compensate for the i==j case.
                i = j + 1
                // Put the median to its final place.
                swap(l, j)
                // The median is not part of the left subfile.
                j -= 1

                // Now have two subfiles: [l,j] and [i,r].
                // Dealing with them depends on which one is bigger.
                let (l1, r1, l2, r2) = j - l >= r - i ? (l, j, i, r) : (i, r, l, j)

                // If the second subfile is only a single element, it needs
                // no further processing. The first subfile will be processed
                // on the next iteration (both subfiles cannot be only a single
                // element, due to Q_THRESH).
                if l2 == r2 {
                    l = l1
                    r = r1
                } else {
                    // Otherwise, both subfiles need processing.
                    // Push the larger subfile onto the stack.
                    st[sp] = (l1, r1)
                    sp += 1
                    // Process the smaller subfile on the next iteration.
                    l = l2
                    r = r2
                }
            } else {
                // Insertion sort is applied to small subfiles.
                var i = l + 1
                while i <= r {
                    var j = i
                    while j > l && less(j, j - 1) {
                        swap(j, j - 1)
                        j -= 1
                    }
                    i += 1
                }
                // Pop subfiles from the stack, until it gets empty.
                if sp == 0 {
                    break
                }
                sp -= 1
                l = st[sp].0
                r = st[sp].1
            }
        }
    }
}

// MARK: 2D hull (Andrew's monotone chain)

/// cross(b - a, c - a)
@inline(__always)
private func b3Cross2D(_ a: b3Vec2, _ b: b3Vec2, _ c: b3Vec2) -> Float {
    (b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x)
}

/// Iteratively remove the vertices contributing the least area.
public func b3SimplifyHull2D(_ hull: UnsafeMutablePointer<b3Point2D>, _ count1: Int32, _ target: Int32) -> Int32 {
    B3_ASSERT(target >= 3)

    if count1 <= 3 {
        return count1
    }

    let linearSlop = B3_LINEAR_SLOP
    let areaTol = 0.25 * linearSlop * linearSlop
    var count2 = count1

    while true {
        var minArea = FLT_MAX
        var minIndex: Int32 = 0

        for i in 0 ..< count2 {
            let prev = (i + count2 - 1) % count2
            let next = (i + 1) % count2
            let area = b3Cross2D(hull[Int(prev)].p, hull[Int(i)].p, hull[Int(next)].p)
            B3_VALIDATE(area >= -FLT_EPSILON)

            if area + areaTol < minArea {
                minArea = area
                minIndex = i
            }
        }

        if count2 <= 3 || (minArea > areaTol && count2 <= target) {
            break
        }

        count2 -= 1
        if minIndex < count2 {
            // memmove down by one
            for k in Int(minIndex) ..< Int(count2) {
                hull[k] = hull[k + 1]
            }
        }
    }

    return count2
}

/// Comparator for sorting points for the 2D hull.
@inline(__always)
private func b3IsPoint2DLess(_ a: b3Point2D, _ b: b3Point2D) -> Bool {
    if a.p.x != b.p.x {
        return a.p.x < b.p.x
    }

    if a.p.y != b.p.y {
        return a.p.y < b.p.y
    }

    return a.originalIndex < b.originalIndex
}

/// Welds points that have been sorted O(n) time
private func b3Weld2D(_ pts: UnsafeMutablePointer<b3Point2D>, _ count1: Int32) -> Int32 {
    if count1 <= 1 {
        return count1
    }

    let linearSlop = 0.25 * B3_LINEAR_SLOP
    let tolSqr = linearSlop * linearSlop

    var count2: Int32 = 1
    var baseIndex = 0
    for i in 1 ..< Int(count1) {
        let distanceSqr = b3DistanceSquared2(pts[i].p, pts[baseIndex].p)
        if distanceSqr < tolSqr {
            if pts[i].originalIndex < pts[baseIndex].originalIndex {
                pts[baseIndex] = pts[i]
            }
        } else {
            pts[Int(count2)] = pts[i]
            baseIndex = Int(count2)
            count2 += 1
        }
    }

    return count2
}

/// Only merge points that line up exactly.
private func b3MergeExact2D(_ pts: UnsafeMutablePointer<b3Point2D>, _ count1: Int32) -> Int32 {
    let separationTol = B3_LINEAR_SLOP

    var count2 = 0
    for i in 0 ..< Int(count1) {
        let point = pts[i]
        if count2 > 0 && pts[count2 - 1].p.x == point.p.x && pts[count2 - 1].p.y == point.p.y {
            if point.separation < pts[count2 - 1].separation - separationTol {
                pts[count2 - 1] = point
            }
        } else {
            pts[count2] = point
            count2 += 1
        }
    }

    return Int32(count2)
}

/// Andrew's monotone chain convex hull algorithm. Sorts `pts` in place; `hull` must have
/// space for 2 * count points. `flags` are `b3Hull2DFlags` raw values. Returns the
/// hull point count.
public func b3Hull2D(_ pts: UnsafeMutablePointer<b3Point2D>, _ count: Int32, _ hull: UnsafeMutablePointer<b3Point2D>, _ flags: Int32) -> Int32 {
    if count <= 0 {
        return 0
    }

    QSORT(
        Int(count),
        { i, j in b3IsPoint2DLess(pts[i], pts[j]) },
        { i, j in
            let swapPoint = pts[i]
            pts[i] = pts[j]
            pts[j] = swapPoint
        }
    )

    let count1: Int32
    if flags & Int32(b3_hull2DExactMerge.rawValue) != 0 {
        count1 = b3MergeExact2D(pts, count)
    } else {
        count1 = b3Weld2D(pts, count)
    }

    let keepCollinear = (flags & Int32(b3_hull2DKeepCollinear.rawValue)) != 0

    var count2 = 0
    if count1 <= 2 {
        for i in 0 ..< Int(count1) {
            hull[i] = pts[i]
        }

        count2 = Int(count1)
    } else {
        for i in 0 ..< Int(count1) {
            while count2 >= 2 {
                let area = b3Cross2D(hull[count2 - 2].p, hull[count2 - 1].p, pts[i].p)
                if area > 0 || (keepCollinear && area == 0) {
                    break
                }

                count2 -= 1
            }

            B3_VALIDATE(count2 < 2 * Int(count1))
            hull[count2] = pts[i]
            count2 += 1
        }

        let lowerCount = count2 + 1
        var lowerIndex = count2 - 2

        var i = Int(count1) - 2
        while i >= 0 {
            defer { i -= 1 }
            if lowerIndex >= 0 && hull[lowerIndex].p.x == pts[i].p.x && hull[lowerIndex].p.y == pts[i].p.y {
                lowerIndex -= 1
                if i > 0 {
                    continue
                }
            }

            while count2 >= lowerCount {
                let area = b3Cross2D(hull[count2 - 2].p, hull[count2 - 1].p, pts[i].p)
                if area > 0 || (keepCollinear && area == 0) {
                    break
                }

                count2 -= 1
            }

            B3_VALIDATE(count2 < 2 * Int(count1))
            hull[count2] = pts[i]
            count2 += 1
        }

        B3_VALIDATE(hull[0].originalIndex == hull[count2 - 1].originalIndex)
        count2 -= 1
    }

    B3_VALIDATE(count2 <= Int(count1))

    if flags & Int32(b3_hull2DIndexOrder.rawValue) != 0 {
        QSORT(
            count2,
            { i, j in hull[i].originalIndex < hull[j].originalIndex },
            { i, j in
                let swapPoint = hull[i]
                hull[i] = hull[j]
                hull[j] = swapPoint
            }
        )
    }

    return Int32(count2)
}

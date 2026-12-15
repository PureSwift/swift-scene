#if canImport(SwiftUI) && canImport(Spatial) && !os(watchOS)
import Foundation
import SceneCore
import simd
@_spi(SceneRealityEngine) public import SceneReality
public import Spatial
public import SwiftUI

/// Changes places between SwiftUI's spaces, in points, and entities', in metres, as RealityKit's
/// `RealityCoordinateSpaceConverting`: as if the view had depth, the plane it looks at being its own. `project` and
/// `unproject` say where things are seen.
@MainActor
public protocol RealityCoordinateSpaceConverting {
    func transform(from: some RealityCoordinateSpace, to: some CoordinateSpaceProtocol) -> AffineTransform3D
    func transform(from: some CoordinateSpaceProtocol, to: some RealityCoordinateSpace) -> AffineTransform3D
}

/// What turns an entity's axes into SwiftUI's, whose y runs down.
private let mirrored = simd_double3x3(diagonal: SIMD3(1, -1, 1))

private extension AffineTransform3D {

    var axes: simd_double3x3 {
        let m = matrix4x4
        func column(_ c: SIMD4<Double>) -> SIMD3<Double> { SIMD3(c.x, c.y, c.z) }
        return simd_double3x3(column(m.columns.0), column(m.columns.1), column(m.columns.2))
    }

    func place(_ point: SIMD3<Double>) -> SIMD3<Double> {
        let moved = matrix4x4 * SIMD4(point, 1)
        return SIMD3(moved.x, moved.y, moved.z)
    }

    func box(_ low: SIMD3<Double>, _ high: SIMD3<Double>) -> (min: SIMD3<Double>, max: SIMD3<Double>) {
        let corners = (0..<8).map { place(SIMD3($0 & 1 == 0 ? low.x : high.x, $0 & 2 == 0 ? low.y : high.y, $0 & 4 == 0 ? low.z : high.z)) }
        return corners.dropFirst().reduce((corners[0], corners[0])) { (simd_min($0.0, $1), simd_max($0.1, $1)) }
    }

    /// A turn in one space's axes, in the other's.
    func turn(_ turn: simd_double3x3) -> simd_quatd {
        let axes = axes
        let unit = simd_double3x3(simd_normalize(axes.columns.0), simd_normalize(axes.columns.1), simd_normalize(axes.columns.2))
        return simd_quatd(unit * turn * mirrored).normalized
    }
}

public extension RealityCoordinateSpaceConverting {

    func convert(_ point: Point3D, from space: some CoordinateSpaceProtocol, to realitySpace: some RealityCoordinateSpace) -> SIMD3<Float> {
        SIMD3<Float>(transform(from: space, to: realitySpace).place(point.vector))
    }

    func convert(point: SIMD3<Float>, from realitySpace: some RealityCoordinateSpace, to space: some CoordinateSpaceProtocol) -> Point3D {
        Point3D(transform(from: realitySpace, to: space).place(SIMD3<Double>(point)))
    }

    func convert(_ vector: Vector3D, from space: some CoordinateSpaceProtocol, to realitySpace: some RealityCoordinateSpace) -> SIMD3<Float> {
        SIMD3<Float>(transform(from: space, to: realitySpace).axes * vector.vector)
    }

    func convert(vector: SIMD3<Float>, from realitySpace: some RealityCoordinateSpace, to space: some CoordinateSpaceProtocol) -> Vector3D {
        Vector3D(vector: transform(from: realitySpace, to: space).axes * SIMD3<Double>(vector))
    }

    func convert(_ size: Size3D, from space: some CoordinateSpaceProtocol, to realitySpace: some RealityCoordinateSpace) -> SIMD3<Float> {
        SIMD3<Float>(simd_abs(transform(from: space, to: realitySpace).axes * size.vector))
    }

    func convert(size: SIMD3<Float>, from realitySpace: some RealityCoordinateSpace, to space: some CoordinateSpaceProtocol) -> Size3D {
        Size3D(vector: simd_abs(transform(from: realitySpace, to: space).axes * SIMD3<Double>(size)))
    }

    func convert(_ rect: Rect3D, from space: some CoordinateSpaceProtocol, to realitySpace: some RealityCoordinateSpace) -> BoundingBox {
        let box = transform(from: space, to: realitySpace).box(rect.min.vector, rect.max.vector)
        return BoundingBox(min: SIMD3<Float>(box.min), max: SIMD3<Float>(box.max))
    }

    func convert(boundingBox: BoundingBox, from realitySpace: some RealityCoordinateSpace, to space: some CoordinateSpaceProtocol) -> Rect3D {
        let box = transform(from: realitySpace, to: space).box(SIMD3<Double>(boundingBox.min), SIMD3<Double>(boundingBox.max))
        return Rect3D(origin: Point3D(box.min), size: Size3D(vector: box.max - box.min))
    }

    func convert(_ rotation: Rotation3D, from space: some CoordinateSpaceProtocol, to realitySpace: some RealityCoordinateSpace) -> Quaternion {
        let turn = transform(from: space, to: realitySpace).turn(simd_double3x3(rotation.quaternion))
        return Quaternion(vector: SIMD4<Float>(turn.vector))
    }

    func convert(rotation: Quaternion, from realitySpace: some RealityCoordinateSpace, to space: some CoordinateSpaceProtocol) -> Rotation3D {
        let quaternion = simd_quatd(vector: SIMD4<Double>(rotation.vector))
        return Rotation3D(transform(from: realitySpace, to: space).turn(simd_double3x3(quaternion)))
    }

    /// A transform of something in points, whose y runs down, for something in metres, whose y runs up: what's as it was
    /// made in one is in the other too.
    func convert(_ transform: AffineTransform3D, from space: some CoordinateSpaceProtocol, to realitySpace: some RealityCoordinateSpace) -> Transform {
        let points = Double(pointsPerMetre), own = simd_double4x4(diagonal: SIMD4(points, -points, points, 1))
        return Transform(AffineTransform3D(truncating: self.transform(from: space, to: realitySpace).matrix4x4 * transform.matrix4x4 * own))
    }

    func convert(transform: Transform, from realitySpace: some RealityCoordinateSpace, to space: some CoordinateSpaceProtocol) -> AffineTransform3D {
        let metres = 1 / Double(pointsPerMetre), own = simd_double4x4(diagonal: SIMD4(metres, -metres, metres, 1))
        return AffineTransform3D(truncating: self.transform(from: realitySpace, to: space).matrix4x4 * AffineTransform3D(transform).matrix4x4 * own)
    }
}

extension RealityViewModel {

    /// What takes the scene's places to one of SwiftUI's spaces.
    private func toPoints(_ space: some CoordinateSpaceProtocol) -> simd_double4x4 {
        let frame = geometry?.frame(in: space) ?? view.bounds, points = Double(pointsShown)
        let middle = SIMD3<Double>(planeShown)
        var matrix = simd_double4x4(diagonal: SIMD4(points, -points, points, 1))
        matrix.columns.3 = SIMD4(Double(frame.midX) - points * middle.x, Double(frame.midY) + points * middle.y, -points * middle.z, 1)
        return matrix
    }

    private func toScene(_ space: some RealityCoordinateSpace) -> simd_double4x4 {
        let matrix = space._transform(in: view.scene)
        func column(_ i: Int) -> SIMD4<Double> { SIMD4<Double>(matrix[i]) }
        return simd_double4x4(column(0), column(1), column(2), column(3))
    }

    func transform(from space: some RealityCoordinateSpace, to other: some CoordinateSpaceProtocol) -> AffineTransform3D {
        AffineTransform3D(truncating: toPoints(other) * toScene(space))
    }

    func transform(from space: some CoordinateSpaceProtocol, to other: some RealityCoordinateSpace) -> AffineTransform3D {
        AffineTransform3D(truncating: (toPoints(space) * toScene(other)).inverse)
    }
}

extension RealityViewContent: RealityCoordinateSpaceConverting, RealityCoordinateSpace {

    /// Its space is its scene's.
    public var _transformInScene: Matrix4x4 { .identity }

    public func transform(from: some RealityCoordinateSpace, to: some CoordinateSpaceProtocol) -> AffineTransform3D {
        model.transform(from: from, to: to)
    }

    public func transform(from: some CoordinateSpaceProtocol, to: some RealityCoordinateSpace) -> AffineTransform3D {
        model.transform(from: from, to: to)
    }
}

extension EntityTargetValue: RealityCoordinateSpaceConverting {

    public func transform(from: some RealityCoordinateSpace, to: some CoordinateSpaceProtocol) -> AffineTransform3D {
        model.transform(from: from, to: to)
    }

    public func transform(from: some CoordinateSpaceProtocol, to: some RealityCoordinateSpace) -> AffineTransform3D {
        model.transform(from: from, to: to)
    }
}
#endif

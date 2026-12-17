// QuickDraw 3D's cameras, following Quesa's E3Camera.cpp and its OpenGL renderer's GLCamera.cpp.
// Copyright (c) 1999-2021, Quesa Developers. All rights reserved.
// Licensed under the BSD 3-Clause License; see LICENSE-Quesa.

import SceneCore

/// `TQ3CameraPlacement`: in world space.
public struct Q3CameraPlacement: Hashable, Sendable {
    public var cameraLocation: Q3Point3D
    public var pointOfInterest: Q3Point3D
    public var upVector: Q3Vector3D

    public init(cameraLocation: Q3Point3D, pointOfInterest: Q3Point3D = .zero, upVector: Q3Vector3D = Q3Vector3D(0, 1, 0)) {
        self.cameraLocation = cameraLocation
        self.pointOfInterest = pointOfInterest
        self.upVector = upVector
    }
}

/// `TQ3CameraRange`: the near and far planes' distances.
public struct Q3CameraRange: Hashable, Sendable {
    public var hither: Float
    /// Infinity for no far plane.
    public var yon: Float

    public init(hither: Float, yon: Float) {
        self.hither = hither
        self.yon = yon
    }
}

/// `TQ3CameraViewPort`: the part of the view plane drawn, from (−1, 1) wide 2 and high 2 for all of it.
public struct Q3CameraViewPort: Hashable, Sendable {
    public var origin: Q3Point2D
    public var width: Float
    public var height: Float

    public init(origin: Q3Point2D = Q3Point2D(-1, 1), width: Float = 2, height: Float = 2) {
        self.origin = origin
        self.width = width
        self.height = height
    }
}

/// `TQ3CameraData`.
public struct Q3CameraData: Hashable, Sendable {
    public var placement: Q3CameraPlacement
    public var range: Q3CameraRange
    public var viewPort: Q3CameraViewPort

    public init(placement: Q3CameraPlacement, range: Q3CameraRange, viewPort: Q3CameraViewPort = Q3CameraViewPort()) {
        self.placement = placement
        self.range = range
        self.viewPort = viewPort
    }
}

/// `TQ3CameraObject`: where a view looks from, and how it projects.
///
/// Quesa's frustum: x and y from −1 to 1, z from 0 at hither to −1 at yon, for row vectors. A perspective camera's
/// matrix is Apple's QuickDraw 3D's, which is Quesa's over yon: the same points once divided, but a w of the
/// distance over yon, which programs that test points against the frustum themselves rely on.
public final class Q3Camera: Q3Shape {

    public enum Projection: Hashable, Sendable {
        /// `TQ3OrthographicCameraData`: the view's sides, in view space.
        case orthographic(left: Float, top: Float, right: Float, bottom: Float)
        /// `TQ3ViewPlaneCameraData`: the only camera that can look off its axis.
        case viewPlane(viewPlane: Float, halfWidthAtViewPlane: Float, halfHeightAtViewPlane: Float,
                       centerXOnViewPlane: Float, centerYOnViewPlane: Float)
        /// `TQ3ViewAngleAspectCameraData`: the field of view in radians along the smaller dimension, and width
        /// over height.
        case viewAngleAspect(fov: Float, aspectRatioXToY: Float)
    }

    public var data: Q3CameraData { didSet { edited() } }
    public var projection: Projection { didSet { edited() } }

    public init(data: Q3CameraData, projection: Projection) {
        self.data = data
        self.projection = projection
    }

    override public class var typeHierarchy: [Q3ObjectType] { [.shared, .shape, .camera] }

    override public var leafType: Q3ObjectType {
        switch projection {
        case .orthographic: .orthographicCamera
        case .viewPlane: .viewPlaneCamera
        case .viewAngleAspect: .viewAngleAspectCamera
        }
    }

    override public func isType(_ type: Q3ObjectType) -> Bool { super.isType(type) || type == leafType }

    override public func duplicate() throws(Q3Error) -> Q3Object {
        let copy = Q3Camera(data: data, projection: projection)
        try copyShape(to: copy)
        return copy
    }

    /// `Q3Camera_GetWorldToView`: the camera at the origin, looking down −z, up +y.
    public var worldToView: Q3Matrix4x4 {
        let placement = data.placement
        let back = Q3Math.normalize(placement.cameraLocation - placement.pointOfInterest)
        let right = Q3Math.normalize(Q3Math.cross(placement.upVector, back))
        let up = Q3Math.cross(back, right)
        let location = placement.cameraLocation
        return Q3Matrix4x4(
            SIMD4(right.x, up.x, back.x, 0),
            SIMD4(right.y, up.y, back.y, 0),
            SIMD4(right.z, up.z, back.z, 0),
            SIMD4(-Q3Math.dot(location, right), -Q3Math.dot(location, up), -Q3Math.dot(location, back), 1)
        )
    }

    /// `Q3Camera_GetViewToFrustum`, its viewport applied.
    public var viewToFrustum: Q3Matrix4x4 {
        let viewPort = data.viewPort
        let translate = Q3Matrix4x4.translation(Q3Vector3D(-(viewPort.origin.x + viewPort.width / 2),
                                                           -(viewPort.origin.y - viewPort.height / 2), 0))
        return projectionMatrix * translate * .scale(Q3Vector3D(2 / viewPort.width, 2 / viewPort.height, 1))
    }

    /// How much of the frustum's half height a unit at distance 1 takes up (at any distance, when orthographic).
    var verticalScale: Float {
        let m = viewToFrustum
        return abs(m[1, 1]) / (m[2, 3] == 0 ? 1 : abs(m[2, 3]))
    }

    /// `Q3Camera_GetWorldToFrustum`.
    public var worldToFrustum: Q3Matrix4x4 { worldToView * viewToFrustum }

    private var projectionMatrix: Q3Matrix4x4 {
        let hither = data.range.hither, yon = data.range.yon
        switch projection {
        case .orthographic(let left, let top, let right, let bottom):
            let x = 2 / (right - left), y = 2 / (top - bottom), z = 1 / (yon - hither)
            let tx = -(right + left) / (right - left), ty = -(top + bottom) / (top - bottom)
            return Q3Matrix4x4(SIMD4(x, 0, 0, 0), SIMD4(0, y, 0, 0), SIMD4(0, 0, z, 0), SIMD4(tx, ty, hither * z, 1))

        case .viewAngleAspect(let fov, let aspect):
            var w = 1 / Float(Elementary.tan(Double(fov * 0.5)))
            if aspect > 1 { w /= aspect }
            let h = w * aspect
            return perspective(w: w, h: h, hither: hither, yon: yon)

        case .viewPlane(let distance, let halfWidth, let halfHeight, let centerX, let centerY):
            // The view plane's rectangle, widened to one centred on the axis, as a view angle camera would see it;
            // then the rectangle's part of that, as a viewport selects it.
            let minimum = Q3Point2D(centerX - halfWidth, centerY - halfHeight)
            let maximum = Q3Point2D(centerX + halfWidth, centerY + halfHeight)
            let symmetricMin = Q3Point2D(min(minimum.x, -maximum.x), min(minimum.y, -maximum.y))
            let symmetricMax = Q3Point2D(max(maximum.x, -minimum.x), max(maximum.y, -minimum.y))
            let size = symmetricMax - symmetricMin
            let standard = perspective(w: 2 * distance / size.x, h: 2 * distance / size.y, hither: hither, yon: yon)
            let portMin = minimum / symmetricMax, portMax = maximum / symmetricMax
            let half = (portMax - portMin) / 2
            let center = portMin + half
            return standard * .translation(Q3Vector3D(-center.x, -center.y, 0)) * .scale(Q3Vector3D(1 / half.x, 1 / half.y, 1))
        }
    }

    private func perspective(w: Float, h: Float, hither: Float, yon: Float) -> Q3Matrix4x4 {
        let q: Float = yon.isInfinite ? 1 : yon / (yon - hither)
        // Apple's w, as Mac OS 9.2.2's QuickDraw 3D returns it: 1 at yon. An endless frustum has no yon to divide by.
        let s: Float = yon.isInfinite || yon <= 0 ? 1 : 1 / yon
        return Q3Matrix4x4(SIMD4(w * s, 0, 0, 0), SIMD4(0, h * s, 0, 0), SIMD4(0, 0, q * s, -s),
                           SIMD4(0, 0, q * hither * s, 0))
    }

    /// The view-to-frustum matrix in OpenGL's clip space: Quesa's z from 0 to −1 becomes −1 to 1, as
    /// `GLCamera_SetProjection` rewrites the third column.
    public var viewToClip: Q3Matrix4x4 {
        var m = viewToFrustum
        // The renderer's w is the distance, so a perspective frustum's scale comes out.
        if m[2, 3] != 0 {
            let scale = -1 / m[2, 3]
            for row in 0..<4 { for column in 0..<4 { m[row, column] *= scale } }
        }
        for row in 0..<4 { m[row, 2] = -2 * m[row, 2] - m[row, 3] }
        return m
    }

    /// The default camera `Q3View_NewWithDefaults` gives a pane of this aspect ratio.
    public static func viewDefault(aspectRatio: Float) -> Q3Camera {
        Q3Camera(
            data: Q3CameraData(placement: Q3CameraPlacement(cameraLocation: Q3Point3D(0, 0, 5)),
                               range: Q3CameraRange(hither: 0.1, yon: 60)),
            projection: .viewAngleAspect(fov: 50 * .pi / 180, aspectRatioXToY: aspectRatio)
        )
    }
}


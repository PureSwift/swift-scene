import SceneCore

/// `MDLCameraProjection`.
public enum CameraProjection: UInt, Hashable, Sendable {
    case perspective = 0
    case orthographic = 1
}

/// A physically described camera (`MDLCamera`). Lengths of the lens and sensor are in millimeters, angles in
/// degrees, as in Model I/O.
///
/// The field of view follows from the focal length and the sensor's vertical aperture: setting it changes the focal
/// length. The defaults are Model I/O's: a 54° view on a 24 mm aperture, so a focal length of about 23.55 mm.
open class ModelCamera: ModelObject {

    public var projection: CameraProjection = .perspective
    public var nearVisibilityDistance: Float = 0.1
    public var farVisibilityDistance: Float = 1000
    public var worldToMetersConversionScale: Float = 1
    public var barrelDistortion: Float = 0
    public var fisheyeDistortion: Float = 0
    public var opticalVignetting: Float = 0
    public var chromaticAberration: Float = 0
    public var focalLength: Float
    public var focusDistance: Float = 2.5
    public var fStop: Float = 5.6
    public var apertureBladeCount: Int = 0
    public var maximumCircleOfConfusion: Float = 0.05
    public var shutterOpenInterval: Double = 0
    public var sensorVerticalAperture: Float = 24
    public var sensorAspect: Float = 1.5
    public var sensorEnlargement = SIMD2<Float>(1, 1)
    public var sensorShift = SIMD2<Float>(0, 0)
    public var flash = SIMD3<Float>(0, 0, 0)
    public var exposureCompression = SIMD2<Float>(1, 1)
    public var exposure = SIMD3<Float>(1, 1, 1)

    public override init(name: String = "") {
        focalLength = Self.focalLength(fieldOfView: 54, aperture: 24)
        super.init(name: name)
    }

    /// The vertical field of view, in degrees.
    public var fieldOfView: Float {
        get { 2 * degrees(radians: Elementary.atan(sensorVerticalAperture / (2 * focalLength))) }
        set { focalLength = Self.focalLength(fieldOfView: newValue, aperture: sensorVerticalAperture) }
    }

    static func focalLength(fieldOfView: Float, aperture: Float) -> Float {
        aperture / (2 * Elementary.tan(radians(degrees: fieldOfView) / 2))
    }

    /// A right-handed perspective projection onto [-1, 1] depth, of the field of view, sensor aspect and visibility
    /// distances. Model I/O gives the perspective projection for an orthographic camera too, and so does this.
    public var projectionMatrix: Matrix4x4 {
        Matrix4x4.perspective(verticalFieldOfView: radians(degrees: fieldOfView), aspectRatio: sensorAspect,
                              near: nearVisibilityDistance, far: farVisibilityDistance)
    }

    /// Points the camera at `target` from `position`, with y up, setting its transform.
    public func look(at target: SIMD3<Float>, from position: SIMD3<Float>) {
        let back = (position - target).normalized
        var side = SIMD3<Float>(0, 1, 0).cross(back)
        if side.lengthSquared == 0 { side = SIMD3(1, 0, 0) }
        side = side.normalized
        let up = back.cross(side)
        let matrix = Matrix4x4(SIMD4(side, 0), SIMD4(up, 0), SIMD4(back, 0), SIMD4(position, 1))
        if let transform { transform.matrix = matrix } else { transform = ModelTransform(matrix: matrix) }
    }

    /// Points the camera at `target` from where it is.
    public func look(at target: SIMD3<Float>) {
        look(at: target, from: transform?.matrix[3].xyz ?? .zero)
    }

    /// The direction, in the camera's space, through `pixel` of a viewport `viewport` pixels across, with y down
    /// the viewport (`rayTo:forViewPort:`). The sensor aspect, not the viewport's, sets the horizontal extent, as in
    /// Model I/O.
    public func ray(to pixel: SIMD2<Int32>, viewport: SIMD2<Int32>) -> SIMD3<Float> {
        let tangent = Elementary.tan(radians(degrees: fieldOfView) / 2)
        let u = Float(pixel.x) / Float(viewport.x) * 2 - 1
        let v = 1 - Float(pixel.y) / Float(viewport.y) * 2
        return SIMD3(u * tangent * sensorAspect, v * tangent, -1).normalized
    }

    /// Moves the camera back along z from the box's center until the box fits the field of view, and with
    /// `setNearAndFar`, sets the visibility distances around it.
    ///
    /// Model I/O's own result for an untransformed camera on macOS 27 isn't finite, so this isn't compared with it.
    public func frameBoundingBox(_ box: BoundingBox, setNearAndFar: Bool) {
        let center = box.center
        let radius = Swift.max(box.halfExtents.length, .leastNonzeroMagnitude)
        let halfAngle = radians(degrees: fieldOfView) / 2
        let distance = radius / Elementary.sin(halfAngle)
        look(at: center, from: center + SIMD3(0, 0, distance))
        if setNearAndFar {
            nearVisibilityDistance = Swift.max(distance - radius, distance * 0.001)
            farVisibilityDistance = distance + radius
        }
    }
}

/// A camera with two eyes (`MDLStereoscopicCamera`). The interpupillary distance is in millimeters.
///
/// As in Model I/O, each eye's view matrix is a translation along x by a hundredth of the interpupillary distance,
/// to the left eye's negative side, and both eyes have the camera's projection; vergence and overlap are kept but
/// change neither.
open class ModelStereoscopicCamera: ModelCamera {
    public var interPupillaryDistance: Float = 63
    public var leftVergence: Float = 0
    public var rightVergence: Float = 0
    public var overlap: Float = 0

    public var leftViewMatrix: Matrix4x4 { Matrix4x4(translation: SIMD3(-interPupillaryDistance / 100, 0, 0)) }
    public var rightViewMatrix: Matrix4x4 { Matrix4x4(translation: SIMD3(interPupillaryDistance / 100, 0, 0)) }
    public var leftProjectionMatrix: Matrix4x4 { projectionMatrix }
    public var rightProjectionMatrix: Matrix4x4 { projectionMatrix }
}

import Foundation
import SceneCore
import SceneGraph

/// A point of view's lens and what's done to the light it's shown, as SceneKit's `SCNCamera`, over a SceneGraph `Camera`.
///
/// The defaults are the ones SceneKit's cameras have, which aren't always those its documentation gives.
public final class SCNCamera: NSObject, NSCopying {

    /// The camera in swift-scene's terms.
    public let sceneGraphCamera: Camera

    /// The focal length that was set, in millimetres, and the field of view it made: a field of view set since makes its own.
    private var setFocalLength: (length: Double, fieldOfView: Float)?

    /// In millimetres.
    private var storedSensorHeight = 24.0

    public override convenience init() {
        self.init(wrapping: Camera(CameraDescriptor()))
    }

    /// The SceneKit face of a SceneGraph camera, which it shares.
    public init(wrapping camera: Camera) {
        sceneGraphCamera = camera
        if let grading = camera.effects.colorGrading {
            colorGrading = SCNMaterialProperty(.texture(.image(grading)))
            colorGrading.intensity = CGFloat(camera.effects.colorGradingIntensity)
        } else {
            colorGrading = SCNMaterialProperty(MaterialProperty())
        }
        super.init()
        colorGrading.didChange = { [weak self] _ in self?.readColorGrading() }
    }

    public func copy(with zone: NSZone? = nil) -> Any {
        let camera = Camera(sceneGraphCamera.descriptor)
        camera.effects = sceneGraphCamera.effects
        let copy = SCNCamera(wrapping: camera)
        copy.name = name
        copy.setFocalLength = setFocalLength
        copy.storedSensorHeight = storedSensorHeight
        copy.colorGrading.copyState(from: colorGrading)
        copy.automaticallyAdjustsZRange = automaticallyAdjustsZRange
        copy.categoryBitMask = categoryBitMask
        copy.wantsDepthOfField = wantsDepthOfField
        copy.focusDistance = focusDistance
        copy.focalBlurSampleCount = focalBlurSampleCount
        copy.fStop = fStop
        copy.apertureBladeCount = apertureBladeCount
        copy.motionBlurIntensity = motionBlurIntensity
        copy.screenSpaceAmbientOcclusionIntensity = screenSpaceAmbientOcclusionIntensity
        copy.screenSpaceAmbientOcclusionRadius = screenSpaceAmbientOcclusionRadius
        copy.screenSpaceAmbientOcclusionBias = screenSpaceAmbientOcclusionBias
        copy.screenSpaceAmbientOcclusionDepthThreshold = screenSpaceAmbientOcclusionDepthThreshold
        copy.screenSpaceAmbientOcclusionNormalThreshold = screenSpaceAmbientOcclusionNormalThreshold
        copy.bloomIterationSpread = bloomIterationSpread
        return copy
    }

    public var name: String? {
        get { sceneGraphCamera.name }
        set { sceneGraphCamera.name = newValue }
    }

    // MARK: Lens

    /// Changes the lens, which takes the place of a projection that was set.
    private func updateLens(_ change: (inout CameraDescriptor) -> Void) {
        sceneGraphCamera.descriptor.projection = nil
        change(&sceneGraphCamera.descriptor)
    }

    /// Degrees, along `projectionDirection`. Setting it changes the focal length.
    public var fieldOfView: CGFloat {
        get { CGFloat(sceneGraphCamera.fieldOfView) }
        set {
            setFocalLength = nil
            updateLens { $0.fieldOfView = Float(newValue) }
        }
    }

    /// Millimetres. Setting it changes the field of view.
    public var focalLength: CGFloat {
        get {
            if let setFocalLength, setFocalLength.fieldOfView == sceneGraphCamera.fieldOfView { return CGFloat(setFocalLength.length) }
            return CGFloat(storedSensorHeight / 2 / tan(Double(sceneGraphCamera.fieldOfView) * .pi / 360))
        }
        set {
            let fieldOfView = Float(atan(storedSensorHeight / 2 / Double(newValue)) * 360 / .pi)
            setFocalLength = (Double(newValue), fieldOfView)
            updateLens { $0.fieldOfView = fieldOfView }
        }
    }

    /// Millimetres. Setting it changes the field of view, and keeps the focal length.
    public var sensorHeight: CGFloat {
        get { CGFloat(storedSensorHeight) }
        set {
            let length = focalLength
            storedSensorHeight = Double(newValue)
            focalLength = length
        }
    }

    public var projectionDirection: SCNCameraProjectionDirection {
        get { sceneGraphCamera.projectionDirection == .horizontal ? .horizontal : .vertical }
        set { updateLens { $0.projectionDirection = newValue == .horizontal ? .horizontal : .vertical } }
    }

    public var zNear: Double {
        get { Double(sceneGraphCamera.zNear) }
        set { updateLens { $0.zNear = Float(newValue) } }
    }

    public var zFar: Double {
        get { Double(sceneGraphCamera.zFar) }
        set { updateLens { $0.zFar = Float(newValue) } }
    }

    public var usesOrthographicProjection: Bool {
        get { sceneGraphCamera.usesOrthographicProjection }
        set { updateLens { $0.usesOrthographicProjection = newValue } }
    }

    /// Half the height an orthographic camera sees.
    public var orthographicScale: Double {
        get { Double(sceneGraphCamera.orthographicScale) }
        set { updateLens { $0.orthographicScale = Float(newValue) } }
    }

    /// The projection for a square view. One that's set is used as it is for any view, until the lens is changed.
    public var projectionTransform: SCNMatrix4 {
        get { SCNMatrix4(sceneGraphCamera.projectionMatrix(aspectRatio: 1)) }
        set { sceneGraphCamera.descriptor.projection = Matrix4x4(newValue) }
    }

    public func projectionTransform(withViewportSize viewportSize: CGSize) -> SCNMatrix4 {
        let aspect = viewportSize.height > 0 ? Float(viewportSize.width / viewportSize.height) : 1
        return SCNMatrix4(sceneGraphCamera.projectionMatrix(aspectRatio: aspect))
    }

    /// Kept, but not used: the near and far planes stay where they are.
    public var automaticallyAdjustsZRange = false

    /// Only nodes whose category bit mask shares a bit with this are seen.
    public var categoryBitMask: Int {
        get { sceneGraphCamera.categoryBitMask }
        set { sceneGraphCamera.categoryBitMask = newValue }
    }

    // MARK: High dynamic range

    private func effect(_ path: KeyPath<CameraEffects, Float>) -> CGFloat {
        CGFloat(sceneGraphCamera.effects[keyPath: path])
    }

    /// Exposes the frame, maps its tones and lets what's bright bloom.
    public var wantsHDR: Bool {
        get { sceneGraphCamera.effects.wantsHDR }
        set { sceneGraphCamera.effects.wantsHDR = newValue }
    }

    /// The light's doubled for each.
    public var exposureOffset: CGFloat {
        get { effect(\.exposureOffset) }
        set { sceneGraphCamera.effects.exposureOffset = Float(newValue) }
    }

    /// What the average light's shown as, when the exposure adapts to it. Otherwise the light's scaled by this over 0.18.
    public var averageGray: CGFloat {
        get { effect(\.averageGray) }
        set { sceneGraphCamera.effects.averageGray = Float(newValue) }
    }

    /// The light that's shown as white.
    public var whitePoint: CGFloat {
        get { effect(\.whitePoint) }
        set { sceneGraphCamera.effects.whitePoint = Float(newValue) }
    }

    /// Whether the exposure follows the average light, a sixtieth of a second's worth each frame drawn.
    public var wantsExposureAdaptation: Bool {
        get { sceneGraphCamera.effects.wantsExposureAdaptation }
        set { sceneGraphCamera.effects.wantsExposureAdaptation = newValue }
    }

    public var exposureAdaptationBrighteningSpeedFactor: CGFloat {
        get { effect(\.exposureAdaptationBrighteningSpeedFactor) }
        set { sceneGraphCamera.effects.exposureAdaptationBrighteningSpeedFactor = Float(newValue) }
    }

    public var exposureAdaptationDarkeningSpeedFactor: CGFloat {
        get { effect(\.exposureAdaptationDarkeningSpeedFactor) }
        set { sceneGraphCamera.effects.exposureAdaptationDarkeningSpeedFactor = Float(newValue) }
    }

    /// The least exposure it adapts to, as a power of 2.
    public var minimumExposure: CGFloat {
        get { effect(\.minimumExposure) }
        set { sceneGraphCamera.effects.minimumExposure = Float(newValue) }
    }

    /// The most exposure it adapts to, as a power of 2.
    public var maximumExposure: CGFloat {
        get { effect(\.maximumExposure) }
        set { sceneGraphCamera.effects.maximumExposure = Float(newValue) }
    }

    // MARK: Bloom

    /// The luminance that what's brighter than blooms, where `wantsHDR`.
    public var bloomThreshold: CGFloat {
        get { effect(\.bloomThreshold) }
        set { sceneGraphCamera.effects.bloomThreshold = Float(newValue) }
    }

    public var bloomIntensity: CGFloat {
        get { effect(\.bloomIntensity) }
        set { sceneGraphCamera.effects.bloomIntensity = Float(newValue) }
    }

    /// Pixels.
    public var bloomBlurRadius: CGFloat {
        get { effect(\.bloomBlurRadius) }
        set { sceneGraphCamera.effects.bloomBlurRadius = Float(newValue) }
    }

    /// Light spreads once for 1, and wider as well for 2. More draw as 2.
    public var bloomIterationCount: Int {
        get { sceneGraphCamera.effects.bloomIterationCount }
        set { sceneGraphCamera.effects.bloomIterationCount = newValue }
    }

    /// Kept, but not used: it changes nothing SceneKit draws.
    public var bloomIterationSpread: CGFloat = 0

    // MARK: Colour

    /// Warmer above 0, cooler below.
    public var whiteBalanceTemperature: CGFloat {
        get { effect(\.whiteBalanceTemperature) }
        set { sceneGraphCamera.effects.whiteBalanceTemperature = Float(newValue) }
    }

    /// Toward magenta above 0, toward green below.
    public var whiteBalanceTint: CGFloat {
        get { effect(\.whiteBalanceTint) }
        set { sceneGraphCamera.effects.whiteBalanceTint = Float(newValue) }
    }

    public var saturation: CGFloat {
        get { effect(\.saturation) }
        set { sceneGraphCamera.effects.saturation = Float(newValue) }
    }

    public var contrast: CGFloat {
        get { effect(\.contrast) }
        set { sceneGraphCamera.effects.contrast = Float(newValue) }
    }

    /// What each colour becomes: an image of a cube of colours, as `n` squares of `n` by `n` in a row. Red goes right in
    /// each square, green down, and blue from one square to the next. Linear colours look it up, and its numbers are
    /// linear colours, as in SceneKit. An image of any other shape is left out.
    public let colorGrading: SCNMaterialProperty

    private func readColorGrading() {
        sceneGraphCamera.effects.colorGradingIntensity = Float(colorGrading.intensity)
        sceneGraphCamera.effects.colorGrading = EnvironmentContents.image(colorGrading.contents)
    }

    // MARK: Lens effects

    public var vignettingPower: CGFloat {
        get { effect(\.vignettingPower) }
        set { sceneGraphCamera.effects.vignettingPower = Float(newValue) }
    }

    public var vignettingIntensity: CGFloat {
        get { effect(\.vignettingIntensity) }
        set { sceneGraphCamera.effects.vignettingIntensity = Float(newValue) }
    }

    /// How far red and blue part, toward the view's edges.
    public var colorFringeStrength: CGFloat {
        get { effect(\.colorFringeStrength) }
        set { sceneGraphCamera.effects.colorFringeStrength = Float(newValue) }
    }

    public var colorFringeIntensity: CGFloat {
        get { effect(\.colorFringeIntensity) }
        set { sceneGraphCamera.effects.colorFringeIntensity = Float(newValue) }
    }

    public var grainIntensity: CGFloat {
        get { effect(\.grainIntensity) }
        set { sceneGraphCamera.effects.grainIntensity = Float(newValue) }
    }

    /// The size of the grain's specks, in pixels.
    public var grainScale: CGFloat {
        get { effect(\.grainScale) }
        set { sceneGraphCamera.effects.grainScale = Float(newValue) }
    }

    public var grainIsColored: Bool {
        get { sceneGraphCamera.effects.grainIsColored }
        set { sceneGraphCamera.effects.grainIsColored = newValue }
    }

    // MARK: Kept, but not drawn

    public var wantsDepthOfField = false
    public var focusDistance: CGFloat = 2.5
    public var focalBlurSampleCount = 25
    public var fStop: CGFloat = 5.6
    public var apertureBladeCount = 6
    public var motionBlurIntensity: CGFloat = 0
    public var screenSpaceAmbientOcclusionIntensity: CGFloat = 0
    public var screenSpaceAmbientOcclusionRadius: CGFloat = 5
    public var screenSpaceAmbientOcclusionBias: CGFloat = 0.03
    public var screenSpaceAmbientOcclusionDepthThreshold: CGFloat = 0.2
    public var screenSpaceAmbientOcclusionNormalThreshold: CGFloat = 0.3
}

public enum SCNCameraProjectionDirection: Int, Sendable {
    case vertical = 0
    case horizontal = 1
}

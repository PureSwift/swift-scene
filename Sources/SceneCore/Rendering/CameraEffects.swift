/// What a camera does to the light it's shown, as SceneKit's `SCNCamera` has it: bloom, exposure, tone mapping and
/// colour. The defaults are SceneKit's, and change nothing.
///
/// A frame goes through them in this order, which is the one SceneKit's was measured to have: colour fringes, exposure,
/// white balance, tone mapping, contrast, bloom, colour grading, saturation, vignetting and grain.
public struct CameraEffects: Hashable, Sendable {

    // MARK: High dynamic range

    /// Whether the frame's exposed, its tones are mapped, and what's bright blooms. The effects on colour don't need it.
    public var wantsHDR = false

    /// The light's doubled for each.
    public var exposureOffset: Float = 0

    /// What the average light is shown as, when the exposure adapts to it. When it doesn't, the light's scaled by this
    /// over its default, 0.18.
    public var averageGray: Float = 0.18

    /// The light that's shown as white.
    public var whitePoint: Float = 1

    /// Whether the exposure follows the frame's average light, a little more each frame.
    public var wantsExposureAdaptation = true

    /// How fast it follows light that gets darker: what's left to go is divided by e in a second over this, at 60 frames
    /// a second.
    public var exposureAdaptationBrighteningSpeedFactor: Float = 0.4

    /// How fast it follows light that gets brighter.
    public var exposureAdaptationDarkeningSpeedFactor: Float = 0.6

    /// The least the light's scaled by to adapt, as a power of 2.
    public var minimumExposure: Float = -15

    /// The most the light's scaled by to adapt, as a power of 2.
    public var maximumExposure: Float = 15

    // MARK: Bloom

    /// The luminance that what's brighter than blooms.
    public var bloomThreshold: Float = 0.5

    public var bloomIntensity: Float = 0

    /// How far light spreads, in pixels: the Gaussian's standard deviation.
    public var bloomBlurRadius: Float = 4

    /// Spreads light once for 1, and again at half the size, which doubles it, for more.
    public var bloomIterationCount = 1

    // MARK: Colour

    /// Warmer above 0, cooler below.
    public var whiteBalanceTemperature: Float = 0

    /// Toward magenta above 0, toward green below.
    public var whiteBalanceTint: Float = 0

    public var contrast: Float = 0

    public var saturation: Float = 1

    /// What each colour becomes: a cube of `n` by `n` by `n` colours as `n` squares in a row, red going right in each,
    /// green down, and blue from one square to the next. It's looked up by linear colours, and gives them.
    public var colorGrading: ImageBuffer?

    /// How much of the graded colour is shown.
    public var colorGradingIntensity: Float = 1

    // MARK: Lens

    public var vignettingPower: Float = 0

    public var vignettingIntensity: Float = 1

    /// How far red and blue part, toward the picture's edges.
    public var colorFringeStrength: Float = 0

    public var colorFringeIntensity: Float = 1

    public var grainIntensity: Float = 0

    /// The size of the grain's specks, in pixels.
    public var grainScale: Float = 1

    public var grainIsColored = false

    public init() {}

    /// Whether what light blooms can be seen.
    public var blooms: Bool { wantsHDR && bloomIntensity != 0 }

    /// Whether the exposure follows the light.
    public var adaptsExposure: Bool { wantsHDR && wantsExposureAdaptation }

    /// Whether a frame is drawn otherwise with them than without.
    public var changesFrame: Bool {
        if wantsHDR, wantsExposureAdaptation || exposureOffset != 0 || averageGray != 0.18 || whitePoint != 1 || bloomIntensity != 0 {
            return true
        }
        if whiteBalanceTemperature != 0 || whiteBalanceTint != 0 || contrast != 0 || saturation != 1 { return true }
        if colorGrading != nil, colorGradingIntensity != 0 { return true }
        return (vignettingPower != 0 && vignettingIntensity != 0) || (colorFringeStrength != 0 && colorFringeIntensity != 0)
            || grainIntensity != 0
    }

    /// What the light's scaled by where the exposure doesn't adapt to it.
    public var fixedExposure: Float {
        wantsHDR ? Elementary.pow(2, exposureOffset) * averageGray / 0.18 : 1
    }

    /// What linear sRGB colours are multiplied by to balance white, in columns; nil to leave them.
    ///
    /// The eye's cones are made to answer to white as they would to a daylight that's warmer or cooler, or off the line
    /// of daylights. SceneKit scales them by what CAT02 finds for the two whites, but finds its cones' answers with
    /// another matrix, which was fitted to what it draws.
    public var whiteBalance: (SIMD3<Float>, SIMD3<Float>, SIMD3<Float>)? {
        guard whiteBalanceTemperature != 0 || whiteBalanceTint != 0 else { return nil }
        /// CAT02's cones for a white of a chromaticity.
        func cones(x: Float, y: Float) -> SIMD3<Float> {
            let white = SIMD3(x, y, 1 - x - y) / max(y, 1e-4)
            return SIMD3(0.7328 * white.x + 0.4296 * white.y - 0.1624 * white.z,
                         -0.7036 * white.x + 1.6975 * white.y + 0.0061 * white.z,
                         0.0030 * white.x + 0.0136 * white.y + 0.9834 * white.z)
        }
        func daylight(_ x: Float) -> Float { 2.87 * x - 3 * x * x - 0.27509507 }
        let d65: Float = 0.31271
        let x = d65 - whiteBalanceTemperature * (whiteBalanceTemperature < 0 ? 0.05 : 0.025)
        let scale = cones(x: d65, y: daylight(d65)) / cones(x: x, y: daylight(x) + whiteBalanceTint * 0.025)
        // Each row gives one kind of cone's answer to a linear sRGB colour, 1 to white.
        let long = SIMD3<Float>(0.27287, 0.66430, 0.06284), medium = SIMD3<Float>(0.10012, 0.78777, 0.11210)
        let short = SIMD3<Float>(0.01776, 0.10961, 0.87263)
        // The inverse of those rows, in columns.
        func cross(_ a: SIMD3<Float>, _ b: SIMD3<Float>) -> SIMD3<Float> {
            SIMD3(a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x)
        }
        let toLong = cross(medium, short), toMedium = cross(short, long), toShort = cross(long, medium)
        let determinant = long.x * toLong.x + long.y * toLong.y + long.z * toLong.z
        func column(_ channel: Int) -> SIMD3<Float> {
            (toLong * (scale.x * long[channel]) + toMedium * (scale.y * medium[channel]) + toShort * (scale.z * short[channel]))
                / determinant
        }
        return (column(0), column(1), column(2))
    }
}

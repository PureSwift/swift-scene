/// What's done to a frame's light before it's shown: bright parts made to glow, then bright and dark parts fitted to a
/// display. Backends that can draw into more range than a display's do it; others draw the frame without.
public struct FrameFinish: Hashable, Sendable {

    public var bloom: Bloom?

    public var toneCurve: ToneCurve?

    /// What a camera does to the light. Backends do it instead of the bloom and the tone curve, not as well.
    public var camera: CameraEffects?

    /// Whether a frame read back is linear `rgba32Float`, with the light that's brighter than shows, by backends that can.
    public var keepsLight: Bool

    public init(bloom: Bloom? = nil, toneCurve: ToneCurve? = nil, camera: CameraEffects? = nil, keepsLight: Bool = false) {
        self.bloom = bloom
        self.toneCurve = toneCurve
        self.camera = camera
        self.keepsLight = keepsLight
    }

    /// Light spread about what's bright: a pixel whose brightest channel is at least the threshold gives its whole light,
    /// and one below gives none.
    public struct Bloom: Hashable, Sendable {

        public var strength: Float

        public var threshold: Float

        /// How far it spreads, in pixels of a picture 256 wide and high: it grows with the picture, up to 12.
        public var radius: Float

        /// Whether only the draws that say they glow do.
        public var isScoped: Bool

        public init(strength: Float = 0.25, threshold: Float = 1, radius: Float = 6, isScoped: Bool = false) {
            self.strength = strength
            self.threshold = threshold
            self.radius = radius
            self.isScoped = isScoped
        }

        /// The Gaussians, across and up, that spread it in a picture of a size, as their standard deviations in pixels,
        /// and how much light they give for the light they take: RealityKit's, as measured.
        public func spread(width: Int, height: Int) -> (deviation: SIMD2<Float>, gain: Float) {
            func reach(_ side: Int) -> Float { min(max(radius, 0) * Float(side) / 256, 12) }
            func between(_ r: Float, _ points: [(radius: Float, value: Float)]) -> Float {
                var last = points[0]
                for point in points.dropFirst() {
                    if r <= point.radius { return last.value + (point.value - last.value) * (r - last.radius) / (point.radius - last.radius) }
                    last = point
                }
                return last.value
            }
            func deviation(_ r: Float) -> Float { between(r, [(0, 2.35), (2, 3.11), (6, 4.66), (12, 8.29)]) }
            return (SIMD2(deviation(reach(width)), deviation(reach(height))),
                    between(min(reach(width), reach(height)), [(0, 1.46), (2, 1.357), (6, 1.143), (12, 0.997)]))
        }
    }
}

/// How light becomes what's shown: John Hable's filmic curve in three pieces, a toe that crushes the dark, a line, and a
/// shoulder that rolls off the bright, as RealityKit maps tones.
public struct ToneCurve: Hashable, Sendable {

    /// The light's doubled for each.
    public var exposure: Float
    public var toeStrength: Float
    public var toeLength: Float
    public var shoulderStrength: Float
    public var shoulderLength: Float
    public var shoulderAngle: Float

    public init(exposure: Float = 0, toeStrength: Float = 0.25, toeLength: Float = 0.37, shoulderStrength: Float = 1,
                shoulderLength: Float = 0.7, shoulderAngle: Float = 1) {
        self.exposure = exposure
        self.toeStrength = toeStrength
        self.toeLength = toeLength
        self.shoulderStrength = shoulderStrength
        self.shoulderLength = shoulderLength
        self.shoulderAngle = shoulderAngle
    }

    /// The curve's pieces, for light scaled by `scale`. The toe is `(x / x0)^toePower · y0`, the line
    /// `slope · x + intercept`, and the shoulder `top.y − ((top.x − x) / (top.x − x1))^shoulderPower · (top.y − y1)`;
    /// what they give is then scaled by `gain`.
    public struct Pieces: Hashable, Sendable {
        public var scale: Float
        public var gain: Float
        /// Where the toe meets the line.
        public var start: SIMD2<Float>
        /// Where the line meets the shoulder.
        public var end: SIMD2<Float>
        /// Where the shoulder would level off.
        public var top: SIMD2<Float>
        public var slope: Float
        public var intercept: Float
        public var toePower: Float
        public var shoulderPower: Float

        /// What some light is shown as.
        public func apply(_ light: Float) -> Float {
            let x = max(light, 0) * scale
            if x < start.x { return start.y * Elementary.pow(x / start.x, toePower) * gain }
            if x < end.x { return (slope * x + intercept) * gain }
            let left = max(top.x - x, 0) / (top.x - end.x)
            return (top.y - (top.y - end.y) * (left > 0 ? Elementary.pow(left, shoulderPower) : 0)) * gain
        }

        /// The light that's shown as a value: the most that has an answer, for a value past the curve's top.
        public func undo(_ value: Float) -> Float {
            let y = max(value, 0) / gain
            if y < start.y { return start.x * Elementary.pow(y / start.y, 1 / toePower) / scale }
            if y < end.y { return (y - intercept) / slope / scale }
            let left = max(top.y - y, 0) / (top.y - end.y)
            return (top.x - (top.x - end.x) * (left > 0 ? Elementary.pow(left, 1 / shoulderPower) : 0)) / scale
        }

        /// What `undo` gives for each of a linear sRGB color's channels in Display P3, where RealityKit maps tones. It may
        /// be outside sRGB, below zero.
        public func undo(_ color: SIMD3<Float>) -> SIMD3<Float> {
            let x = undo(min(max(0.8224620 * color.x + 0.1775380 * color.y, 0), 1)), y = undo(min(max(0.0331942 * color.x + 0.9668058 * color.y, 0), 1))
            let z = undo(min(max(0.0170826 * color.x + 0.0723974 * color.y + 0.9105199 * color.z, 0), 1))
            return SIMD3(1.2249402 * x - 0.2249402 * y, 1.0420570 * y - 0.0420570 * x, 1.0982735 * z - 0.0196376 * x - 0.0786361 * y)
        }
    }

    public var pieces: Pieces {
        func clamped(_ v: Float) -> Float { min(max(v, 0), 1) }
        // Lengths are felt more evenly by a power, and a shoulder of no length has no slope to find.
        let toeReach = Elementary.pow(clamped(toeLength), 2.2) / 2
        let shoulderReach = max(clamped(shoulderLength), 1e-4)
        let strength = max(shoulderStrength, 0), angle = clamped(shoulderAngle)
        var start = SIMD2(toeReach, (1 - clamped(toeStrength)) * toeReach)
        let left = 1 - start.y
        let white = start.x + left + Elementary.pow(2, strength) - 1
        var end = start + SIMD2(repeating: (1 - shoulderReach) * left)
        var top = SIMD2(1 + 2 * angle * strength, 1 + angle * strength / 2)
        start.x /= white
        end.x /= white
        let slope = white
        let intercept = start.y - slope * start.x
        // Each end leaves where the line does, as steeply.
        let toePower = start.y > 0 ? slope * start.x / start.y : 1
        let shoulderPower = slope * (top.x - end.x) / max(top.y - end.y, 1e-6)
        if top.x <= end.x { top.x = end.x + 1e-6 }
        var pieces = Pieces(scale: Elementary.pow(2, exposure) / white, gain: 1, start: start, end: end, top: top, slope: slope,
                            intercept: intercept, toePower: toePower, shoulderPower: shoulderPower)
        // The whitest light the curve's made for is shown as white.
        let atWhite = Pieces(scale: 1, gain: 1, start: start, end: end, top: top, slope: slope, intercept: intercept,
                             toePower: toePower, shoulderPower: shoulderPower).apply(1)
        pieces.gain = atWhite > 0 ? 1 / atWhite : 1
        return pieces
    }
}

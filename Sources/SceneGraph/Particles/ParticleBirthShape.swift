import SceneCore

/// A shape RealityKit's emitters bear particles on, in it, or at evenly spaced places of it.
///
/// Each is worked out at a size of one, reaching from -1 to 1, then stretched by `size`; the directions out of it are
/// the unstretched shape's.
@_spi(SceneEngine)
public struct ParticleBirthShape: Hashable, Sendable {

    public enum Kind: Hashable, Sendable {
        case plane, box, sphere, cone, cylinder, torus
    }

    public enum Location: Hashable, Sendable {
        case surface
        case volume
        /// At the middles of the cells of a grid of the shape, taken in turn: across or around it first, then up it,
        /// then through it or out from its middle.
        case grid(SIMD3<Int>)
    }

    public var kind: Kind
    public var location: Location
    /// How far it reaches from its middle along each axis.
    public var size: SIMD3<Float>
    /// Radians around its axis it covers: from x toward z, or for a torus from x toward y.
    public var radialAmount: Float

    /// The torus's tube's radius, its ring's being 1. RealityKit draws the same one whatever `torusInnerRadius` is.
    static let tube: Float = 0.2

    public init(kind: Kind, location: Location, size: SIMD3<Float>, radialAmount: Float = 2 * .pi) {
        self.kind = kind
        self.location = location
        self.size = size
        self.radialAmount = radialAmount
    }

    /// Where the particle born after `index` others is, and the way out of the shape there.
    func point(_ index: Int, _ random: inout ParticleRandom) -> (position: SIMD3<Float>, normal: SIMD3<Float>) {
        let (position, normal): (SIMD3<Float>, SIMD3<Float>)
        switch location {
        case .surface: (position, normal) = place(SIMD3(random.unit(), random.unit(), 1), &random)
        case .volume:
            // As thick through the shape as at its surface: deep places are scarcer the more ways they shrink.
            let depth = random.unit()
            let out = switch kind {
            case .plane: Float(1)
            case .box, .sphere: Elementary.pow(depth, 1 / 3)
            case .cone, .cylinder, .torus: depth.squareRoot()
            }
            (position, normal) = place(SIMD3(random.unit(), random.unit(), out), &random)
        case .grid(let count):
            let x = max(count.x, 1), y = max(count.y, 1), z = max(count.z, 1)
            (position, normal) = cell(SIMD3((Float(index % x) + 0.5) / Float(x),
                                            (Float(index / x % y) + 0.5) / Float(y),
                                            (Float(index / x / y % z) + 0.5) / Float(z)))
        }
        return (position * size, normal)
    }

    /// Somewhere evenly picked by `at`'s x and y, `at.z` of the way out to the surface.
    private func place(_ at: SIMD3<Float>, _ random: inout ParticleRandom) -> (SIMD3<Float>, SIMD3<Float>) {
        let around = at.x * radialAmount
        switch kind {
        case .plane:
            return (SIMD3(at.x * 2 - 1, 0, at.y * 2 - 1), SIMD3(0, 1, 0))
        case .box:
            // Each face as likely as the others, whatever its size.
            let face = min(Int(random.unit() * 6), 5), side: Float = face < 3 ? 1 : -1
            let a = at.x * 2 - 1, b = at.y * 2 - 1
            let normal: SIMD3<Float>, position: SIMD3<Float>
            switch face % 3 {
            case 0: (position, normal) = (SIMD3(side, a, b), SIMD3(side, 0, 0))
            case 1: (position, normal) = (SIMD3(a, side, b), SIMD3(0, side, 0))
            default: (position, normal) = (SIMD3(a, b, side), SIMD3(0, 0, side))
            }
            return (position * at.z, normal)
        case .sphere:
            let y = at.y * 2 - 1
            let normal = Self.ring(around, radius: max(1 - y * y, 0).squareRoot(), y: y)
            return (normal * at.z, normal)
        case .cone:
            // Its point up; its base is open.
            let radius = at.y.squareRoot()
            return (Self.ring(around, radius: radius * at.z, y: 1 - 2 * radius), Self.coneNormal(around))
        case .cylinder:
            return (Self.ring(around, radius: at.z, y: at.y * 2 - 1), Self.ring(around, radius: 1, y: 0))
        case .torus:
            return Self.torus(around, turn: at.y * 2 * .pi, radius: Self.tube * at.z)
        }
    }

    /// The middle of a grid's cell, `at` being how far along each way of the grid it is, from 0 to 1.
    private func cell(_ at: SIMD3<Float>) -> (SIMD3<Float>, SIMD3<Float>) {
        let around = at.x * radialAmount, y = at.y * 2 - 1
        switch kind {
        case .plane:
            return (SIMD3(at.x * 2 - 1, 0, at.z * 2 - 1), SIMD3(0, 1, 0))
        case .box:
            let p = at * 2 - SIMD3(repeating: 1)
            let size = SIMD3(abs(p.x), abs(p.y), abs(p.z))
            let normal: SIMD3<Float> = if size.x >= size.y, size.x >= size.z { SIMD3(p.x < 0 ? -1 : 1, 0, 0) }
                else if size.y >= size.z { SIMD3(0, p.y < 0 ? -1 : 1, 0) } else { SIMD3(0, 0, p.z < 0 ? -1 : 1) }
            return (p, normal)
        case .sphere:
            let up = (at.y - 0.5) * .pi
            let normal = Self.ring(around, radius: Elementary.cos(up), y: Elementary.sin(up))
            return (normal * at.z, normal)
        case .cone: return (Self.ring(around, radius: (1 - y) / 2 * at.z, y: y), Self.coneNormal(around))
        case .cylinder: return (Self.ring(around, radius: at.z, y: y), Self.ring(around, radius: 1, y: 0))
        case .torus: return Self.torus(around, turn: at.y * 2 * .pi, radius: Self.tube * at.z)
        }
    }

    private static func ring(_ angle: Float, radius: Float, y: Float) -> SIMD3<Float> {
        SIMD3(Elementary.cos(angle) * radius, y, Elementary.sin(angle) * radius)
    }

    /// Square to the slope of a cone of radius 1 and height 2.
    private static func coneNormal(_ angle: Float) -> SIMD3<Float> {
        ring(angle, radius: 2, y: 1) / Float(5).squareRoot()
    }

    private static func torus(_ angle: Float, turn: Float, radius: Float) -> (SIMD3<Float>, SIMD3<Float>) {
        let out = SIMD3(Elementary.cos(angle), Elementary.sin(angle), 0)
        let normal = out * Elementary.cos(turn) + SIMD3(0, 0, Elementary.sin(turn))
        return (out + normal * radius, normal)
    }
}

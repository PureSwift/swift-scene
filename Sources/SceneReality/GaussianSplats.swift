#if canImport(Metal)
public import Metal
#endif
#if canImport(CoreGraphics)
public import CoreGraphics
#endif
import Foundation
import SceneCore

/// A cloud of soft, coloured ellipsoids that together look like what was scanned, as RealityKit's `GaussianSplatResource`.
///
/// Each is drawn as a quad facing the camera, farthest first, made on the CPU for each view.
public final class GaussianSplatResource: @unchecked Sendable {

    /// How a splat's colour varies with where it's seen from: with one, four, nine or sixteen coefficients.
    public enum SphericalHarmonicDegree: UInt8, Sendable {
        case zero
        case first
        case second
        case third

        var count: Int { (Int(rawValue) + 1) * (Int(rawValue) + 1) }
    }

    /// Where one of splats' values is: `stride` bytes apart, from `offset`.
    public struct BufferDescriptor {
        public let buffer: LowLevelBuffer
        public let format: MTLAttributeFormat
        public let stride: Int
        public let offset: Int

        public init(buffer: LowLevelBuffer, format: MTLAttributeFormat, stride: Int, offset: Int) {
            self.buffer = buffer
            self.format = format
            self.stride = stride
            self.offset = offset
        }

        var reader: VertexReader? { MTLVertexFormat(rawValue: .init(format.rawValue)).flatMap(VertexReader.init) }
    }

    public struct BufferResource {
        public let position: BufferDescriptor
        public let scale: BufferDescriptor
        /// Quaternions, with the real part last.
        public let rotation: BufferDescriptor
        public let opacity: BufferDescriptor
        /// Each splat's coefficients, one after the other: red, green and blue of each.
        public let sphericalHarmonics: BufferDescriptor
        public let count: Int
        public let degree: SphericalHarmonicDegree

        /// Throws unless positions are `float3` and there's room for `count` of them, or if another's format isn't read here:
        /// those of integers that aren't normalized to a vector.
        @MainActor
        public init(count: Int, position: BufferDescriptor, scale: BufferDescriptor, rotation: BufferDescriptor, opacity: BufferDescriptor,
                    sphericalHarmonics: (BufferDescriptor, SphericalHarmonicDegree)) throws {
            guard position.format == .float3 else { throw RealityKitError.unsupported("Position buffer must be float3 format") }
            guard position.stride > 0 else { throw RealityKitError.unsupported("Position stride must be > 0") }
            guard position.stride >= 12 else { throw RealityKitError.unsupported("Position stride must be at least the format size") }
            guard count >= 0, position.offset >= 0, count * position.stride + position.offset <= position.buffer.descriptor.capacity else {
                throw RealityKitError.unsupported("Position buffer is too small for provided count * stride, offset")
            }
            for (name, descriptor) in [("Scale", scale), ("Rotation", rotation), ("Opacity", opacity), ("Spherical harmonics", sphericalHarmonics.0)] {
                guard descriptor.format == .float || descriptor.reader != nil, descriptor.stride >= 0, descriptor.offset >= 0 else {
                    throw RealityKitError.unsupported("\(name) buffer's format isn't read")
                }
            }
            self.count = count
            self.position = position
            self.scale = scale
            self.rotation = rotation
            self.opacity = opacity
            self.sphericalHarmonics = sphericalHarmonics.0
            degree = sphericalHarmonics.1
        }
    }

    /// What a kept number goes through to be used.
    public enum ActivationFunction: Sendable {
        case identity
        case exponential
        case sigmoid

        func callAsFunction(_ x: Float) -> Float {
            switch self {
            case .identity: x
            case .exponential: exp(x)
            case .sigmoid: 1 / (1 + exp(-x))
            }
        }
    }

    /// How an ellipsoid's flattened: onto the image, or square to the line it's seen along.
    public enum ProjectionMode: Sendable {
        case perspective
        case tangential
    }

    /// What farthest means: along the camera's view, or from the camera.
    public enum SortingMode: Sendable {
        case depth
        case distance
    }

    public var scaleActivation = ActivationFunction.identity
    public var opacityActivation = ActivationFunction.identity
    public var projectionMode = ProjectionMode.tangential
    public var sortingMode = SortingMode.depth
    #if canImport(CoreGraphics)
    /// What the colours are in: sRGB, or any linear space, whose primaries are taken as sRGB's. They're blended as the rest
    /// of the frame is.
    public var colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
    private var isLinear: Bool { colorSpace.name.map { "\($0)".contains("Linear") } ?? false }
    #else
    private var isLinear: Bool { false }
    #endif
    public let bufferResource: BufferResource?

    public init(_ bufferResource: BufferResource) {
        self.bufferResource = bufferResource
    }

    // MARK: Reading

    private struct Splat {
        var position: SIMD3<Float>
        /// The ellipsoid's axes, each as long as its scale.
        var axes: (SIMD3<Float>, SIMD3<Float>, SIMD3<Float>)
        var opacity: Float
    }

    private struct ReadKey: Equatable {
        var revisions: [UInt64]
        var activations: [ActivationFunction]
    }

    private var readKey: ReadKey?
    private var splats: [Splat] = []
    private var harmonics: [SIMD3<Float>] = []
    /// What RealityKit has them fill: as far each way from their mean as they reach across.
    private(set) var bounds = BoundingBox.empty
    private var revision: UInt64 = 0

    /// Reads the buffers again when they've been written.
    func refresh() {
        guard let buffers = bufferResource else { return }
        let all = [buffers.position, buffers.scale, buffers.rotation, buffers.opacity, buffers.sphericalHarmonics]
        let key = ReadKey(revisions: all.map { (descriptor: BufferDescriptor) -> UInt64 in descriptor.buffer.revision }, activations: [scaleActivation, opacityActivation])
        guard key != readKey else { return }
        readKey = key
        revision &+= 1
        func read(_ descriptor: BufferDescriptor, each size: Int = 1) -> [SIMD4<Float>] {
            let reader = descriptor.reader, step = descriptor.format == .float ? 4 : reader?.size ?? 0
            var values: [SIMD4<Float>] = []
            values.reserveCapacity(buffers.count * size)
            descriptor.buffer.withUnsafeBytes { bytes in
                for index in 0 ..< buffers.count * size {
                    let offset = descriptor.offset + index / size * descriptor.stride + index % size * step
                    if let reader {
                        values.append(reader.read(bytes, at: offset))
                    } else {
                        values.append(SIMD4(offset + 4 <= bytes.count ? bytes.loadUnaligned(fromByteOffset: offset, as: Float.self) : 0, 0, 0, 1))
                    }
                }
            }
            return values
        }
        let positions = read(buffers.position), scales = read(buffers.scale), rotations = read(buffers.rotation), opacities = read(buffers.opacity)
        harmonics = read(buffers.sphericalHarmonics, each: buffers.degree.count).map(\.xyz)
        splats = positions.indices.map { index in
            let q = rotations[index], length = (q * q).sum().squareRoot()
            let turn = length > 0 ? Quaternion(ix: q.x / length, iy: q.y / length, iz: q.z / length, r: q.w / length) : Quaternion(ix: 0, iy: 0, iz: 0, r: 1)
            let s = scales[index]
            return Splat(position: positions[index].xyz,
                         axes: (turn.act(SIMD3(scaleActivation(s.x), 0, 0)), turn.act(SIMD3(0, scaleActivation(s.y), 0)), turn.act(SIMD3(0, 0, scaleActivation(s.z)))),
                         opacity: min(max(opacityActivation(opacities[index].x), 0), 1))
        }
        guard !positions.isEmpty else {
            bounds = .empty
            return
        }
        let filled = BoundingBox(points: positions.map(\.xyz))
        let mean = positions.reduce(into: SIMD3<Double>.zero) { $0 += SIMD3<Double>(Double($1.x), Double($1.y), Double($1.z)) } / Double(positions.count)
        let middle = SIMD3(Float(mean.x), Float(mean.y), Float(mean.z)), reach = filled.max - filled.min
        bounds = BoundingBox(min: middle - reach, max: middle + reach)
    }

    // MARK: Drawing

    private struct MeshKey: Equatable {
        var revision: UInt64
        var place: Matrix4x4
        var isOrthographic: Bool
        var isLinear: Bool
        var projection: ProjectionMode
        var sorting: SortingMode
    }

    private var meshKey: MeshKey?
    private var meshResource = ResourceKey.unique()
    private var made: SceneCore.MeshBuffer?

    /// How many standard deviations are drawn: as far as RealityKit draws.
    private static let reach = Float(8).squareRoot()

    /// The splats as seen from a camera, as quads in its space.
    func mesh(modelView: Matrix4x4, isOrthographic: Bool) -> (key: ResourceKey, mesh: SceneCore.MeshBuffer)? {
        refresh()
        let key = MeshKey(revision: revision, place: modelView, isOrthographic: isOrthographic, isLinear: isLinear, projection: projectionMode, sorting: sortingMode)
        if key != meshKey {
            meshKey = key
            meshResource.revision &+= 1
            made = makeMesh(modelView, isOrthographic)
        }
        return made.map { (meshResource, $0) }
    }

    private func makeMesh(_ place: Matrix4x4, _ isOrthographic: Bool) -> SceneCore.MeshBuffer? {
        var seen: [(index: Int, center: SIMD3<Float>, far: Float)] = []
        seen.reserveCapacity(splats.count)
        for (index, splat) in splats.enumerated() where splat.opacity > 0 {
            let center = place.transformPoint(splat.position)
            guard isOrthographic || center.z < -1e-4 else { continue }
            seen.append((index, center, sortingMode == .depth || isOrthographic ? -center.z : center.length))
        }
        guard !seen.isEmpty else { return nil }
        seen.sort { $0.far > $1.far }
        let back = place.inverted ?? .identity
        let eye = back.translation, ahead = back.transformDirection(SIMD3(0, 0, -1)).normalizedOrZero
        let linear = isLinear, size = bufferResource?.degree.count ?? 1

        var positions: [SIMD3<Float>] = [], colors: [SIMD4<Float>] = [], indices: [Int] = []
        positions.reserveCapacity(seen.count * 4)
        colors.reserveCapacity(seen.count * 4)
        indices.reserveCapacity(seen.count * 6)
        for (index, center, _) in seen {
            let splat = splats[index]
            // The plane it's flattened onto, and how far a step out of it moves it there.
            var right = SIMD3<Float>(1, 0, 0), up = SIMD3<Float>(0, 1, 0), slant = SIMD2<Float>.zero
            if !isOrthographic {
                if projectionMode == .tangential {
                    let toEye = -center.normalizedOrZero
                    right = up.cross(toEye).normalizedOrZero
                    if right == .zero { right = SIMD3(1, 0, 0) }
                    up = toEye.cross(right)
                } else {
                    slant = SIMD2(center.x, center.y) / center.z
                }
            }
            func flat(_ axis: SIMD3<Float>) -> SIMD2<Float> {
                let moved = place.transformDirection(axis)
                return SIMD2(moved.dot(right), moved.dot(up)) - slant * moved.z
            }
            let a = flat(splat.axes.0), b = flat(splat.axes.1), c = flat(splat.axes.2)
            // The ellipse that variance makes: its axes are the matrix's eigenvectors.
            let xx = a.x * a.x + b.x * b.x + c.x * c.x, xy = a.x * a.y + b.x * b.y + c.x * c.y, yy = a.y * a.y + b.y * b.y + c.y * c.y
            let middle = (xx + yy) / 2, spread = ((xx - yy) * (xx - yy) / 4 + xy * xy).squareRoot()
            let long = (middle + spread).squareRoot() * Self.reach, short = max(middle - spread, 0).squareRoot() * Self.reach
            guard long > 0, long.isFinite else { continue }
            var way = xx >= yy ? SIMD2(middle + spread - yy, xy) : SIMD2(xy, middle + spread - xx)
            let length = (way * way).sum().squareRoot()
            way = length > 0 ? way / length : SIMD2(1, 0)
            let along = (right * way.x + up * way.y) * long, across = (up * way.x - right * way.y) * short

            let direction = isOrthographic ? ahead : (splat.position - eye).normalizedOrZero
            var color = SIMD3<Float>(repeating: 0.5)
            Self.addHarmonics(harmonics[index * size ..< (index + 1) * size], direction, to: &color)
            // Drawn colours are linear.
            for i in 0..<3 {
                let value = max(color[i], 0)
                color[i] = linear ? value : value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
            }
            let base = positions.count
            positions += [center - along - across, center + along - across, center + along + across, center - along + across]
            colors += Array(repeating: SIMD4(color, splat.opacity), count: 4)
            indices += [base, base + 1, base + 2, base, base + 2, base + 3]
        }
        guard !positions.isEmpty else { return nil }
        let corners = [SIMD2<Float>(0, 1), SIMD2(1, 1), SIMD2(1, 0), SIMD2(0, 0)]
        return SceneCore.MeshBuffer(vertexCount: positions.count, streams: [
            VertexStream(semantic: .position, vectors: positions),
            VertexStream(semantic: .normal, vectors: Array(repeating: SIMD3<Float>(0, 0, 1), count: positions.count)),
            VertexStream(semantic: .textureCoordinate(0), vectors: positions.indices.map { corners[$0 % 4] }),
            VertexStream(semantic: .color, vectors: colors)
        ], indices: IndexBuffer(indices), submeshes: [Submesh(range: 0 ..< indices.count, materialIndex: 0)])
    }

    /// Adds what's seen along a direction, from the camera to the splat, of each coefficient in their usual order.
    static func addHarmonics(_ coefficients: ArraySlice<SIMD3<Float>>, _ direction: SIMD3<Float>, to color: inout SIMD3<Float>) {
        let first = coefficients.startIndex, (x, y, z) = (direction.x, direction.y, direction.z)
        func add(_ index: Int, _ weight: Float) { color += coefficients[first + index] * weight }
        add(0, 0.28209479)
        guard coefficients.count >= 4 else { return }
        add(1, -0.48860251 * y)
        add(2, 0.48860251 * z)
        add(3, -0.48860251 * x)
        guard coefficients.count >= 9 else { return }
        let xx = x * x, yy = y * y, zz = z * z
        add(4, 1.0925484 * x * y)
        add(5, -1.0925484 * y * z)
        add(6, 0.31539157 * (2 * zz - xx - yy))
        add(7, -1.0925484 * x * z)
        add(8, 0.5462742 * (xx - yy))
        guard coefficients.count >= 16 else { return }
        add(9, -0.5900436 * y * (3 * xx - yy))
        add(10, 2.8906114 * x * y * z)
        add(11, -0.4570458 * y * (4 * zz - xx - yy))
        add(12, 0.37317634 * z * (2 * zz - 3 * xx - 3 * yy))
        add(13, -0.4570458 * x * (4 * zz - xx - yy))
        add(14, 1.4453057 * z * (xx - yy))
        add(15, -0.5900436 * x * (xx - 3 * yy))
    }

    /// White that fades as a normal distribution does, to where splats end.
    static let material: MaterialDescriptor = {
        let size = 128
        var pixels = [UInt8](repeating: 255, count: size * size * 4)
        for y in 0..<size {
            for x in 0..<size {
                let across = (Float(x) + 0.5) / Float(size) * 2 - 1, down = (Float(y) + 0.5) / Float(size) * 2 - 1
                let square = across * across + down * down
                pixels[(y * size + x) * 4 + 3] = square < 1 ? UInt8((exp(-4 * square) * 255).rounded()) : 0
            }
        }
        var material = MaterialDescriptor.default
        material.lightingModel = .unlit
        material.diffuse = MaterialProperty(.texture(.image(ImageBuffer(width: size, height: size, format: .rgba8, pixels: pixels))))
        material.emission = .color(SIMD4(0, 0, 0, 1))
        material.alphaMode = .blend
        material.isBlendedAsShown = true
        material.writesToDepthBuffer = false
        material.isDoubleSided = true
        return material
    }()
}

/// Draws splats, as RealityKit's `GaussianSplatComponent`. An entity's `OpacityComponent` doesn't change them, as in
/// RealityKit.
public struct GaussianSplatComponent: Component {
    public var splatResource: GaussianSplatResource

    public init(_ res: GaussianSplatResource) {
        splatResource = res
    }
}

public enum GaussianSplatEvents {

    /// Told when RealityKit draws splats less finely to keep up. All are drawn here, so nothing sends it.
    public struct RenderingChanged: Event, Sendable {

        public enum Status: Int, Sendable {
            case normal
            case medium
            case low
        }

        public let entity: Entity
        public let renderingStatus: Status
        public let isRenderingLimited: Bool
    }
}

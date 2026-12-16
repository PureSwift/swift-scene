/// Identifies a resource a backend may keep on the GPU: the same identifier and revision is the same data.
public struct ResourceKey: Hashable, Sendable {

    public var id: UInt64

    public var revision: UInt64

    public init(id: UInt64, revision: UInt64 = 0) {
        self.id = id
        self.revision = revision
    }

    /// An identifier no other resource has (64 random bits).
    public static func unique() -> ResourceKey {
        ResourceKey(id: .random(in: 1 ... .max))
    }
}

/// What a frame is drawn into: its size in pixels, and how it starts.
public struct RenderTargetDescriptor: Hashable, Sendable {

    /// What a frame's colours mean, and so how they're written.
    public enum ColorSpace: Hashable, Sendable {
        /// Colours, lights and the clear colour are linear light and textures are sRGB; pixels are written as sRGB.
        /// SceneKit's, glTF's and USD's.
        case linear
        /// Colours, textures and the clear colour are written as they are, with no gamma. QuickDraw 3D's.
        case display
    }

    public var width: Int

    public var height: Int

    /// RGBA in the color space; nil leaves what is there.
    public var clearColor: SIMD4<Float>?

    /// Samples per pixel, for multisample antialiasing: 1 for none. A backend that draws into one it makes itself
    /// follows it; one that draws into a window keeps the window's.
    public var sampleCount: Int

    public var colorSpace: ColorSpace

    /// A pass run over the finished frame, by backends that can; others draw the frame without it.
    public var postProcess: PostProcessPass?

    /// What's done to the frame's light first, in a linear frame, by backends that can.
    public var finish: FrameFinish?

    public init(width: Int, height: Int, clearColor: SIMD4<Float>? = SIMD4(0, 0, 0, 1), sampleCount: Int = 1,
                colorSpace: ColorSpace = .linear, postProcess: PostProcessPass? = nil) {
        self.width = width
        self.height = height
        self.clearColor = clearColor
        self.sampleCount = sampleCount
        self.colorSpace = colorSpace
        self.postProcess = postProcess
    }

    public var aspectRatio: Float { height > 0 ? Float(width) / Float(height) : 1 }
}

/// Where a frame is seen from.
public struct CameraUniforms: Hashable, Sendable {

    public var viewMatrix: Matrix4x4

    public var projectionMatrix: Matrix4x4

    /// Seconds the scene has run: SceneKit's `scn_frame.time`, for shader modifiers.
    public var time: Float

    public func hash(into hasher: inout Hasher) {
        hasher.combine(viewMatrix)
        hasher.combine(projectionMatrix)
        hasher.combine(time)
    }

    public init(viewMatrix: Matrix4x4, projectionMatrix: Matrix4x4, time: Float = 0) {
        self.viewMatrix = viewMatrix
        self.projectionMatrix = projectionMatrix
        self.time = time
    }

    public var viewProjectionMatrix: Matrix4x4 { projectionMatrix * viewMatrix }

    /// The eye's position in world space.
    public var position: SIMD3<Float> { (viewMatrix.inverted ?? .identity).translation }

    /// Where the eye is, in homogeneous world coordinates: its position with w 1 for a perspective projection, or,
    /// for an orthographic one, whose eye is at infinity, the direction toward it (the camera's backward) with w 0.
    /// The way to the eye from a point `p` is then `eye.xyz - p * eye.w`.
    public var eye: SIMD4<Float> {
        let world = viewMatrix.inverted ?? .identity
        // A projection's bottom row makes w: an orthographic one keeps w 1 everywhere.
        let row = SIMD4(projectionMatrix.columns.0.w, projectionMatrix.columns.1.w,
                        projectionMatrix.columns.2.w, projectionMatrix.columns.3.w)
        if row == SIMD4(0, 0, 0, 1) {
            return SIMD4((world * SIMD4(0, 0, 1, 0)).xyz.normalized, 0)
        }
        return SIMD4(world.translation, 1)
    }

    public var frustum: Frustum { Frustum(viewProjection: viewProjectionMatrix) }
}

/// A light where it is in the world.
public struct LightInstance: Hashable, Sendable {

    public var light: LightDescriptor

    public var worldTransform: Matrix4x4

    public init(light: LightDescriptor, worldTransform: Matrix4x4) {
        self.light = light
        self.worldTransform = worldTransform
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(light)
        hasher.combine(worldTransform)
    }

    public var position: SIMD3<Float> { worldTransform.translation }

    /// The way it shines: its -z axis.
    public var direction: SIMD3<Float> { (-worldTransform.columns.2.xyz).normalized }

    /// From the world to a spot light's projected image, where x and y are divided by w, which is above 0 in front of it.
    public var projectionOfImage: Matrix4x4? {
        guard light.kind == .spot, let image = light.projectedImage, let inverse = worldTransform.inverted else { return nil }
        let half = radians(degrees: min(max(light.spotOuterAngle, 0.1), 179)) / 2
        let across = Elementary.cos(half) / Elementary.sin(half) / 2
        let lens = Matrix4x4(SIMD4(across, 0, 0, 0), SIMD4(0, -across, 0, 0), SIMD4(-0.5, -0.5, 0, -1), SIMD4(0, 0, 0, 0))
        return image.contentsTransform * lens * inverse
    }
}

/// The part of the world a draw is kept to: where it's in front of every plane, and not in front of every plane cut out.
/// A plane is its normal and, as w, the distance along it from the origin, negated. Backends that can't clip ignore it.
public struct ClipVolume: Hashable, Sendable {

    /// The most planes of both kinds a backend clips to; those past it are ignored.
    public static let maximumPlanes = 12

    /// A point is kept when it's in front of all of them.
    public var planes: [SIMD4<Float>]

    /// A point in front of all of these isn't, when there are any.
    public var cutOut: [SIMD4<Float>]

    public init(planes: [SIMD4<Float>] = [], cutOut: [SIMD4<Float>] = []) {
        self.planes = planes
        self.cutOut = cutOut
    }

    /// The six planes around what's inside a box, placed by a matrix.
    public static func planes(around box: BoundingBox, placed transform: Matrix4x4) -> [SIMD4<Float>] {
        let local: [SIMD4<Float>] = [
            SIMD4(1, 0, 0, -box.min.x), SIMD4(-1, 0, 0, box.max.x), SIMD4(0, 1, 0, -box.min.y),
            SIMD4(0, -1, 0, box.max.y), SIMD4(0, 0, 1, -box.min.z), SIMD4(0, 0, -1, box.max.z),
        ]
        return local.map { place($0, transform) }
    }

    /// A plane moved by a matrix, its normal a unit long again.
    public static func place(_ plane: SIMD4<Float>, _ transform: Matrix4x4) -> SIMD4<Float> {
        let moved = (transform.inverted ?? .identity).transpose * plane
        let length = moved.xyz.length
        return length > 0 ? moved / length : moved
    }

    /// Whether a point's kept.
    public func contains(_ point: SIMD3<Float>) -> Bool {
        func isInFront(_ plane: SIMD4<Float>) -> Bool { plane.xyz.dot(point) + plane.w >= 0 }
        return planes.allSatisfy(isInFront) && (cutOut.isEmpty || !cutOut.allSatisfy(isInFront))
    }
}

/// The first four spherical harmonics of the light at a place: what there's as much of from every way, then what there's
/// more of from +x, +y and +z.
public struct ProbeLight: Hashable, Sendable {

    public var constant: SIMD3<Float>
    public var x: SIMD3<Float>
    public var y: SIMD3<Float>
    public var z: SIMD3<Float>

    public init(constant: SIMD3<Float>, x: SIMD3<Float> = .zero, y: SIMD3<Float> = .zero, z: SIMD3<Float> = .zero) {
        self.constant = constant
        self.x = x
        self.y = y
        self.z = z
    }
}

/// One run of a mesh with one material at one place.
public struct DrawCall: Hashable, Sendable {

    /// The mesh's key, for a backend to keep its buffers by; nil for an immediate draw, uploaded every time.
    public var meshKey: ResourceKey?

    public var mesh: MeshBuffer

    public var submeshIndex: Int

    public var material: MaterialDescriptor

    public var worldTransform: Matrix4x4

    /// The opacity inherited from the node and its ancestors.
    public var opacity: Float

    /// Whether it casts shadows from lights that cast them.
    public var castsShadow: Bool

    /// The part of the world it's kept to; nil for all of it.
    public var clip: ClipVolume?

    /// Whether it glows, in a frame whose bloom asks which draws do.
    public var glows = false

    /// Light measured beforehand that falls on it, with what else does.
    public var probeLight: ProbeLight?

    /// Where its material's textures of `MaterialProperty.projectedChannel` are taken from: from the world to them.
    public var projection: Matrix4x4?

    /// Whether others' shadows fall on it.
    public var receivesShadow: Bool

    /// Whether it's smoothed by a multisampled target's samples. Only OpenGL can leave a draw out: on OpenGL ES, and
    /// with Apple's software renderer, all of a multisampled frame is smoothed.
    public var isAntialiased: Bool

    public init(
        meshKey: ResourceKey?,
        mesh: MeshBuffer,
        submeshIndex: Int,
        material: MaterialDescriptor,
        worldTransform: Matrix4x4,
        opacity: Float = 1,
        castsShadow: Bool = true,
        receivesShadow: Bool = true,
        isAntialiased: Bool = true
    ) {
        self.meshKey = meshKey
        self.mesh = mesh
        self.submeshIndex = submeshIndex
        self.material = material
        self.worldTransform = worldTransform
        self.opacity = opacity
        self.castsShadow = castsShadow
        self.receivesShadow = receivesShadow
        self.isAntialiased = isAntialiased
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(meshKey)
        hasher.combine(mesh)
        hasher.combine(submeshIndex)
        hasher.combine(material)
        hasher.combine(worldTransform)
        hasher.combine(opacity)
        hasher.combine(castsShadow)
        hasher.combine(clip)
        hasher.combine(glows)
        hasher.combine(probeLight)
        hasher.combine(projection)
        hasher.combine(receivesShadow)
        hasher.combine(isAntialiased)
    }

    public var submesh: Submesh { mesh.submeshes[submeshIndex] }
}

/// A command in a frame.
public enum RenderCommand: Hashable, Sendable {
    case setCamera(CameraUniforms)
    case setLights([LightInstance])
    /// The environment that lights the draws after it, until the next; nil for none. Backends that can't light by
    /// environment ignore it.
    case setEnvironment(EnvironmentLighting?)
    /// Draws an environment behind everything, as seen from the camera: after `setCamera`, before the frame's draws.
    case drawBackground(EnvironmentLighting)
    case draw(DrawCall)
    /// Something out of the camera's view that casts shadows into it: it isn't drawn itself. Backends that draw no
    /// shadows ignore it.
    case drawShadow(DrawCall)
    /// Opens a world of its own behind surfaces, until the `endPortal` that matches it: what's between is drawn only
    /// where the surfaces show, as if nothing were there but them, and it casts shadows there alone. Backends that
    /// can't keep to the surfaces draw them and skip what's between.
    case beginPortal([DrawCall])
    case endPortal
}

/// What a frame's commands are recorded into. A retained scene's renderer and immediate-mode code both
/// encode into one, and its backend draws what it holds.
public protocol FrameCommandBuffer {

    /// What the frame is drawn into, which can be changed until the frame ends.
    var target: RenderTargetDescriptor { get set }

    mutating func encode(_ command: RenderCommand)
}

public extension FrameCommandBuffer {

    mutating func setCamera(_ camera: CameraUniforms) {
        encode(.setCamera(camera))
    }

    mutating func setLights(_ lights: [LightInstance]) {
        encode(.setLights(lights))
    }

    mutating func setEnvironment(_ environment: EnvironmentLighting?) {
        encode(.setEnvironment(environment))
    }

    mutating func drawBackground(_ environment: EnvironmentLighting) {
        encode(.drawBackground(environment))
    }

    mutating func draw(_ call: DrawCall) {
        encode(.draw(call))
    }

    mutating func drawShadow(_ call: DrawCall) {
        encode(.drawShadow(call))
    }

    /// Draws every run of a mesh nothing keeps: QuickDraw 3D's immediate mode.
    mutating func drawImmediate(_ mesh: MeshBuffer, materials: [MaterialDescriptor], transform: Matrix4x4) {
        for index in mesh.submeshes.indices {
            let material = materials.isEmpty ? .default : materials[max(mesh.submeshes[index].materialIndex, 0) % materials.count]
            draw(DrawCall(meshKey: nil, mesh: mesh, submeshIndex: index, material: material, worldTransform: transform))
        }
    }
}

/// A frame's commands, as a list.
public struct RecordedCommandBuffer: FrameCommandBuffer, Hashable, Sendable {

    public var target: RenderTargetDescriptor

    public var commands: [RenderCommand] = []

    public init(target: RenderTargetDescriptor) {
        self.target = target
    }

    public mutating func encode(_ command: RenderCommand) {
        commands.append(command)
    }

    public var drawCalls: [DrawCall] {
        commands.compactMap { if case .draw(let call) = $0 { call } else { nil } }
    }
}

public enum RenderError: Error, Hashable, Sendable {
    /// The target can't be drawn into now: a window gone, a surface lost.
    case targetUnavailable
    case backendFailure(String)
}

/// Something that draws frames: OpenGL, Vulkan or Metal, or nothing at all.
public protocol RenderBackend: AnyObject {

    associatedtype CommandBuffer: FrameCommandBuffer

    /// Starts a frame into the target.
    func beginFrame(target: RenderTargetDescriptor) throws(RenderError) -> CommandBuffer

    /// Draws the frame's commands.
    func endFrame(_ commands: consuming CommandBuffer) throws(RenderError)
}

/// A backend that can also draw a frame into memory: for screenshots, tests, and views composited by a UI toolkit.
public protocol SnapshotRenderBackend: RenderBackend {

    /// Draws a frame's commands and reads the pixels back, rows from the top, without showing them.
    func snapshot(_ commands: CommandBuffer) throws(RenderError) -> ImageBuffer
}

/// A backend that draws nothing and keeps the last frame: for tests, tools and servers.
public final class HeadlessRenderBackend: RenderBackend {

    public private(set) var lastFrame: RecordedCommandBuffer?

    public private(set) var frameCount = 0

    public init() {}

    public func beginFrame(target: RenderTargetDescriptor) throws(RenderError) -> RecordedCommandBuffer {
        RecordedCommandBuffer(target: target)
    }

    public func endFrame(_ commands: consuming RecordedCommandBuffer) throws(RenderError) {
        lastFrame = commands
        frameCount += 1
    }
}

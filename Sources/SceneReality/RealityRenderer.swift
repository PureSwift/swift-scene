#if canImport(Metal)
public import CoreGraphics
public import Foundation
public import Metal
import SceneCore

/// Draws entities into Metal textures, as RealityKit's `RealityRenderer`. They're drawn with OpenGL, as a view's are,
/// then copied: SDL's video must be running, which making one sees to.
@MainActor
public class RealityRenderer {

    let scene = Scene()
    private let metal: MetalFrames
    private let drawer: FrameDrawer
    private var time: TimeInterval = 0

    /// Throws where there's no Metal device.
    public init() throws {
        guard let metal = MetalFrames.shared else { throw RealityKitError.unsupported("There's no Metal device") }
        self.metal = metal
        ViewShowing.startVideo()
        drawer = ARView.defaultDrawer()
    }

    init(_ drawer: FrameDrawer) throws {
        guard let metal = MetalFrames.shared else { throw RealityKitError.unsupported("There's no Metal device") }
        self.metal = metal
        self.drawer = drawer
    }

    /// The entities it draws.
    public var entities: EntityCollection {
        get { EntityCollection(scene: scene) }
        set {}
    }

    /// The camera it's seen through. Nothing's drawn without one.
    public var activeCamera: Entity? {
        get { scene.activeCamera }
        set { scene.activeCamera = newValue }
    }

    /// Where sounds are heard from; nil for the camera.
    public var audioListener: Entity? {
        get { scene.audio.listener }
        set { scene.audio.listener = newValue }
    }

    public var cameraSettings = CameraSettings()
    public var lighting = ImageBasedLight()

    /// Kept: frames hold what a screen without it can show.
    public var extendedDynamicRangeOutput = false
    public var extendedDynamicRangeHeadroom: Float = 2

    public func subscribe<E: Event>(to event: E.Type, on sourceObject: (any EventSource)? = nil, componentType: (any Component.Type)? = nil,
                                    _ handler: @escaping (E) -> Void) -> EventSubscription {
        scene.subscribe(to: event, on: sourceObject, componentType: componentType, handler)
    }

    /// Moves the scene on without drawing it.
    public func update(_ deltaTime: TimeInterval) throws {
        time += deltaTime
        scene.update(deltaTime: deltaTime)
    }

    /// Moves the scene on and draws it into a camera's textures, over what's there. The handlers are called once Metal
    /// has the work, and once it's done it.
    public func updateAndRender(deltaTime: TimeInterval, cameraOutput: CameraOutput,
                                whenScheduled: (@Sendable (RealityRenderer) -> Void)? = nil, onComplete: (@Sendable (RealityRenderer) -> Void)? = nil,
                                actionsBeforeRender: [MetalEventAction] = [], actionsAfterRender: [MetalEventAction] = []) throws {
        try update(deltaTime)
        guard let activeCamera, activeCamera.isActive else { return }
        var environment = ARView.Environment()
        environment.lighting.resource = lighting.resource
        environment.lighting.intensityExponent = lighting.intensityExponent
        environment.hasStudio = false
        var encoder = RealityFrameEncoder(scene: scene, environment: environment, time: Float(time))
        encoder.mapsTones = cameraSettings.isToneMappingEnabled
        let scheduled: (@Sendable () -> Void)? = if let whenScheduled { { whenScheduled(self) } } else { nil }
        let completed: (@Sendable () -> Void)? = if let onComplete { { onComplete(self) } } else { nil }
        try metal.present(cameraOutput, samples: cameraSettings.antialiasing == .multisample4X ? 4 : 1,
                          over: cameraSettings.colorBackground.color, waiting: actionsBeforeRender, signalling: actionsAfterRender,
                          whenScheduled: scheduled, onComplete: completed) { [drawer] target in
            try drawer.image(encoder, target)
        }
    }

    // MARK: Its types

    /// The entities a renderer draws: changing it changes them.
    @MainActor
    public struct EntityCollection: @MainActor SceneReality.EntityCollection {
        let scene: Scene

        public typealias Element = Entity
        public typealias Index = Int

        public var startIndex: Int { 0 }
        public var endIndex: Int { scene.roots.count }
        public var count: Int { scene.roots.count }
        public subscript(index: Int) -> Entity { scene.roots[index] }
        public func index(after i: Int) -> Int { i + 1 }

        public mutating func append(_ child: Entity) { scene.addRoot(child) }
        public mutating func append<S: Sequence>(contentsOf sequence: S) where S.Element: Entity {
            for entity in Array(sequence) { scene.addRoot(entity) }
        }
        public mutating func insert<S: Sequence>(contentsOf sequence: S, beforeIndex index: Int) where S.Element: Entity {
            scene.insertRoots(Array(sequence), at: index)
        }
        public mutating func remove(_ child: Entity) { scene.removeRoot(child) }
        public mutating func remove(at index: Int) { scene.removeRoot(scene.roots[index]) }
        public mutating func removeAll() { for entity in scene.roots { scene.removeRoot(entity) } }
        public mutating func replaceAll<S: Sequence>(_ children: S) where S.Element: Entity {
            let children = Array(children)
            removeAll()
            append(contentsOf: children)
        }
    }

    /// The light of the surroundings. There's none without a resource, as in RealityKit.
    public struct ImageBasedLight {
        public var resource: EnvironmentResource?
        public var intensityExponent: Float = 0
    }

    public struct CameraSettings {

        /// What's behind what's drawn.
        public struct ColorBackground {
            /// Linear; clear for what's in the texture already.
            let color: SIMD4<Float>

            public static func color(_ color: CGColor) -> ColorBackground {
                guard let space = CGColorSpace(name: CGColorSpace.linearSRGB), let linear = color.converted(to: space, intent: .defaultIntent, options: nil),
                      let parts = linear.components, parts.count == 4 else { return ColorBackground(color: .zero) }
                return ColorBackground(color: SIMD4(Float(parts[0]), Float(parts[1]), Float(parts[2]), Float(parts[3])))
            }

            public static func outputTexture() -> ColorBackground { ColorBackground(color: .zero) }
        }

        public var colorBackground = ColorBackground.outputTexture()
        public var antialiasing = AntialiasingMode.multisample4X

        /// Whether bright and dark parts are fitted to a display, by the scene's `ToneMappingComponent` or its defaults.
        public var isToneMappingEnabled = true
    }

    /// The textures a camera's drawn into.
    public struct CameraOutput {

        /// A part of a texture, 0 to 1 each way from its top left.
        public struct RelativeViewport: Hashable, Sendable {
            public var originX: Double
            public var originY: Double
            public var width: Double
            public var height: Double

            public init(originX: Double, originY: Double, width: Double, height: Double) {
                self.originX = originX
                self.originY = originY
                self.width = width
                self.height = height
            }
        }

        public struct Descriptor {
            public var colorTextures: [any MTLTexture]
            public var viewports: [RelativeViewport]

            /// The whole of one texture.
            public static func singleProjection(colorTexture: any MTLTexture) -> Descriptor {
                Descriptor(colorTextures: [colorTexture], viewports: [RelativeViewport(originX: 0, originY: 0, width: 1, height: 1)])
            }
        }

        public let colorTextures: [any MTLTexture]
        public let viewports: [RelativeViewport]

        /// Throws for textures that can't be drawn into, and for other than one viewport each.
        public init(_ descriptor: Descriptor) throws {
            guard !descriptor.colorTextures.isEmpty, descriptor.viewports.count == descriptor.colorTextures.count else {
                throw RealityKitError.unsupported("A camera has a viewport for each texture")
            }
            guard descriptor.colorTextures.allSatisfy({ $0.usage.contains(.renderTarget) }) else {
                throw RealityKitError.unsupported("A camera's textures have the render target usage")
            }
            colorTextures = descriptor.colorTextures
            viewports = descriptor.viewports
        }
    }

    /// Something to wait for before drawing, or to tell after.
    public struct MetalEventAction {
        public let event: any MTLEvent
        public let value: UInt64

        public static func wait(for event: any MTLEvent, value: UInt64) -> MetalEventAction { MetalEventAction(event: event, value: value) }
        public static func signal(_ event: any MTLEvent, value: UInt64) -> MetalEventAction { MetalEventAction(event: event, value: value) }
    }
}

// MARK: - Textures

extension MetalFrames {

    /// Draws frames over a camera's textures. It writes linear Display P3 colours, as bright as they are where the texture's
    /// format can keep them, which a texture of an sRGB format encodes.
    func present(_ output: RealityRenderer.CameraOutput, samples: Int, over background: SIMD4<Float>,
                 waiting: [RealityRenderer.MetalEventAction] = [], signalling: [RealityRenderer.MetalEventAction] = [],
                 whenScheduled: (@Sendable () -> Void)? = nil, onComplete: (@Sendable () -> Void)? = nil,
                 frame: (RenderTargetDescriptor) throws -> ImageBuffer) throws {
        guard let commands = queue.makeCommandBuffer() else { throw RealityKitError.unsupported("Metal has no room for more work") }
        for action in waiting { commands.encodeWaitForEvent(action.event, value: action.value) }
        for (texture, viewport) in zip(output.colorTextures, output.viewports) {
            let width = max(Int((viewport.width * Double(texture.width)).rounded()), 1)
            let height = max(Int((viewport.height * Double(texture.height)).rounded()), 1)
            var target = RenderTargetDescriptor(width: width, height: height, clearColor: background, sampleCount: samples)
            target.finish = FrameFinish(keepsLight: ![.rgba8Unorm, .rgba8Unorm_srgb, .bgra8Unorm, .bgra8Unorm_srgb].contains(texture.pixelFormat))
            let drawn = try frame(target)
            guard let source = self.texture(of: drawn) else { throw RealityKitError.unsupported("There's no memory for a frame") }
            let pass = MTLRenderPassDescriptor()
            pass.colorAttachments[0].texture = texture
            pass.colorAttachments[0].loadAction = .load
            pass.colorAttachments[0].storeAction = .store
            guard let encoder = commands.makeRenderCommandEncoder(descriptor: pass) else { continue }
            encoder.setRenderPipelineState(try pipeline(for: texture.pixelFormat))
            encoder.setViewport(MTLViewport(originX: viewport.originX * Double(texture.width), originY: viewport.originY * Double(texture.height),
                                            width: Double(width), height: Double(height), znear: 0, zfar: 1))
            encoder.setFragmentTexture(source, index: 0)
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            encoder.endEncoding()
        }
        for action in signalling { commands.encodeSignalEvent(action.event, value: action.value) }
        if let whenScheduled { commands.addScheduledHandler { _ in whenScheduled() } }
        if let onComplete { commands.addCompletedHandler { _ in onComplete() } }
        commands.commit()
    }

    /// Draws a texture over a target. A frame's colour is covered by its alpha once already, where it's clear behind.
    private func pipeline(for format: MTLPixelFormat) throws -> any MTLRenderPipelineState {
        if let made = pipelines[format] { return made }
        let library = try device.makeLibrary(source: """
        #include <metal_stdlib>
        using namespace metal;
        struct Corner { float4 position [[position]]; float2 uv; };
        vertex Corner corner(uint id [[vertex_id]]) {
            float2 uv = float2((id << 1) & 2, id & 2);
            return { float4(uv.x * 2 - 1, 1 - uv.y * 2, 0, 1), uv };
        }
        fragment float4 shade(Corner in [[stage_in]], texture2d<float> frame [[texture(0)]]) {
            float4 color = frame.sample(sampler(filter::nearest), in.uv);
            // sRGB's primaries in Display P3's.
            return float4(float3x3(float3(0.8224620, 0.0331942, 0.0170826), float3(0.1775380, 0.9668058, 0.0723974),
                                   float3(0.0, 0.0, 0.9105199)) * color.rgb, color.a);
        }
        """, options: nil)
        let descriptor = MTLRenderPipelineDescriptor()
        descriptor.vertexFunction = library.makeFunction(name: "corner")
        descriptor.fragmentFunction = library.makeFunction(name: "shade")
        let color = descriptor.colorAttachments[0]!
        color.pixelFormat = format
        color.isBlendingEnabled = true
        color.sourceRGBBlendFactor = .one
        color.sourceAlphaBlendFactor = .one
        color.destinationRGBBlendFactor = .oneMinusSourceAlpha
        color.destinationAlphaBlendFactor = .oneMinusSourceAlpha
        let made = try device.makeRenderPipelineState(descriptor: descriptor)
        pipelines[format] = made
        return made
    }
}

// MARK: - Extracting surfaces

public extension LightmapComponent {

    /// Draws how surfaces look into their places in a lightmap's atlas, as RealityKit's `LightmapComponent.SurfaceExtractor`,
    /// for a lightmap to be worked out from or kept.
    @MainActor
    class SurfaceExtractor {

        public enum ExtractionMode: Hashable, Sendable {
            /// The surfaces' own colours, unlit.
            case baseColor
            /// As they look to the camera, lit by the scene they're in. Normal maps and shader functions aren't applied.
            case finalShadedColor
        }

        private let root: Entity
        private let lightmap: LightmapComponent
        private let drawer: FrameDrawer
        private let metal: MetalFrames

        /// Throws for an entity without a `LightmapComponent`.
        public convenience init(lightmapRootEntity: Entity) throws {
            ViewShowing.startVideo()
            try self.init(lightmapRootEntity: lightmapRootEntity, ARView.defaultDrawer())
        }

        init(lightmapRootEntity: Entity, _ drawer: FrameDrawer) throws {
            guard let lightmap = lightmapRootEntity.components[LightmapComponent.self] else {
                throw RealityKitError.unsupported("The entity has no lightmap to extract surfaces for")
            }
            guard let metal = MetalFrames.shared else { throw RealityKitError.unsupported("There's no Metal device") }
            root = lightmapRootEntity
            self.lightmap = lightmap
            self.drawer = drawer
            self.metal = metal
        }

        /// Draws the parts whose place is in one slice of one of the atlas's textures. The field of view isn't used, as
        /// every part's drawn whatever the camera sees.
        public func extractSurfacesForAtlasSlice(mode: ExtractionMode, atlasTextureIndex: Int, textureSliceIndex: Int,
                                                 cameraOutput: RealityRenderer.CameraOutput, cameraTransform: Transform = .init(),
                                                 cameraFOVDegrees: Float = 90, onComplete: (@Sendable () -> Void)? = nil) throws {
            let encoder = encoder(mode, atlasTextureIndex, textureSliceIndex, eye: cameraTransform.translation)
            try metal.present(cameraOutput, samples: 1, over: .zero, onComplete: onComplete) { [drawer] target in
                try drawer.image(encoder, target)
            }
        }

        private func encoder(_ mode: ExtractionMode, _ texture: Int, _ slice: Int, eye: SIMD3<Float>) -> RealityFrameEncoder {
            var draws: [DrawCall] = []
            root.visit { entity in
                guard let model = entity.components[ModelComponent.self] else { return }
                let mesh = entity.drawnMesh(model.mesh).mesh, world = entity.worldMatrix
                for (index, submesh) in mesh.submeshes.enumerated() {
                    guard let bake = self.lightmap.bake(of: entity, owner: self.root, part: index), bake.source.atlasTextureIndex == texture,
                          bake.source.atlasTextureSlice == slice, let flat = Self.flattened(mesh, at: world, in: bake.source),
                          var material = RealityFrameEncoder.material(model.materials, submesh.materialIndex) else { continue }
                    material.isDoubleSided = true
                    material.readsFromDepthBuffer = false
                    material.writesToDepthBuffer = false
                    material.normal = MaterialProperty(.none)
                    material.shaderModifiers = [:]
                    if mode == .baseColor {
                        material.lightingModel = .unlit
                        material.emission = MaterialProperty(.none)
                    } else {
                        // Where the surface is comes in its tangents, as its positions are its places in the atlas.
                        material.shaderModifiers[.surface] = """
                        #pragma arguments
                        vec3 extraction_eye;
                        #pragma body
                        _surface.position = v_tangent.xyz;
                        _surface.normal = normalize(v_normal);
                        _surface.view = normalize(extraction_eye - v_tangent.xyz);
                        """
                        material.shaderUniforms = ["extraction_eye": .vector3(eye)]
                    }
                    draws.append(DrawCall(meshKey: nil, mesh: flat, submeshIndex: index, material: material, worldTransform: .identity,
                                          opacity: 1, castsShadow: false))
                }
            }
            var environment = ARView.Environment()
            environment.hasStudio = false
            var encoder = RealityFrameEncoder(scene: root.scene ?? Scene(), environment: environment, time: 0)
            encoder.flatDraws = draws
            return encoder
        }

        /// A mesh laid out by its second texture coordinates, or its first without them; nil for none.
        private static func flattened(_ mesh: SceneCore.MeshBuffer, at world: Matrix4x4, in place: LightmapResource.AtlasReference) -> SceneCore.MeshBuffer? {
            guard let coordinates = mesh.streams.first(where: { $0.semantic == .textureCoordinate(1) })
                    ?? mesh.streams.first(where: { $0.semantic == .textureCoordinate(0) }), coordinates.componentCount == 2 else { return nil }
            var positions: [SIMD3<Float>] = [], places: [SIMD4<Float>] = [], normals: [SIMD3<Float>] = []
            let own = mesh.positions, normalStream = mesh.streams.first { $0.semantic == .normal }
            let turned = (world.inverted ?? .identity).transpose
            for vertex in 0..<mesh.vertexCount {
                let u = coordinates.data[vertex * 2], v = coordinates.data[vertex * 2 + 1]
                let uv = SIMD2(u, v) * place.uvScale + place.uvOffset
                positions.append(SIMD3(uv.x * 2 - 1, uv.y * 2 - 1, 0))
                let point = world.transformPoint(own[vertex])
                places.append(SIMD4(point.x, point.y, point.z, 1))
                let normal = normalStream.map { SIMD3($0.data[vertex * 3], $0.data[vertex * 3 + 1], $0.data[vertex * 3 + 2]) } ?? SIMD3(0, 0, 1)
                normals.append(turned.transformDirection(normal).normalized)
            }
            var streams = mesh.streams.filter { ![.position, .tangent, .normal].contains($0.semantic) }
            streams += [VertexStream(semantic: .position, vectors: positions), VertexStream(semantic: .normal, vectors: normals),
                        VertexStream(semantic: .tangent, vectors: places)]
            return SceneCore.MeshBuffer(vertexCount: mesh.vertexCount, streams: streams, indices: mesh.indices, submeshes: mesh.submeshes)
        }
    }
}
#endif

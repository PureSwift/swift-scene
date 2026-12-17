// QuickDraw 3D's renderers, following Quesa's E3Renderer.cpp and its OpenGL renderer (Renderers/OpenGL).
// Copyright (c) 1999-2021, Quesa Developers. All rights reserved.
// Licensed under the BSD 3-Clause License; see LICENSE-Quesa.

import SceneCore

/// `TQ3RendererObject`: what a view hands each frame, pass and geometry to.
///
/// A renderer of a program's own overrides these. It either encodes commands into the draw context, which draws them
/// at the frame's end, or sets `drawsItself` and draws into the draw context's region. An error from any of them fails
/// the view's call.
open class Q3Renderer: Q3SharedObject {

    public override init() {}

    override open class var typeHierarchy: [Q3ObjectType] { [.shared, .renderer] }

    // The interactive renderer's settings, which every renderer keeps, as Quesa's do. They start at zero, but for the
    // interactive renderer's texture filter. The engine draws without RAVE, so they change nothing that's drawn, but
    // that the interactive renderer filters textures by its texture filter, draws solid geometry by its equation, and
    // draws shadows for a program that asks for Apple's accelerator.

    /// `Q3InteractiveRenderer_SetCSGEquation`: what the interactive renderer draws of the geometries with a solid
    /// geometry ID, as `Q3CSGEquation` has it. With 0, where it starts, they're drawn as any others are.
    public var csgEquation: UInt32 = 0 { didSet { edited() } }
    /// `Q3InteractiveRenderer_SetPreferences`: the RAVE vendor asked for.
    public var raveVendorID: Int32 = 0 { didSet { edited() } }
    /// `Q3InteractiveRenderer_SetPreferences`: the RAVE engine asked for.
    public var raveEngineID: Int32 = 0 { didSet { edited() } }
    /// `Q3InteractiveRenderer_SetDoubleBufferBypass`.
    public var doubleBufferBypass = false { didSet { edited() } }
    /// `Q3InteractiveRenderer_SetRAVEContextHints`.
    public var raveContextHints: UInt32 = 0 { didSet { edited() } }
    /// `Q3InteractiveRenderer_SetRAVETextureFilter`, which Quesa sets without marking the renderer edited:
    /// `kQATextureFilter_Fast` (0), `_Mid` (1) or `_Best` (2), where the interactive renderer starts.
    public var raveTextureFilter: UInt32 = 0
    /// `Q3Renderer_SetConfigurationData`: the bytes a program saved from `Q3Renderer_GetConfigurationData`, kept as
    /// given, for its settings to come back the next time it runs. The engine's renderers read nothing from them.
    public var configurationData: [UInt8] = [] { didSet { edited() } }

    /// `Q3Renderer_IsInteractive`: whether it draws as a model is submitted, as all but the generic renderer do.
    open var isInteractive: Bool { true }

    /// Whether it draws its own image, rather than encoding commands for the draw context to draw: the pixels are the
    /// draw context's `drawRegion`.
    open var drawsItself: Bool { false }

    open func startFrame(_ view: Q3View, drawContext: Q3DrawContext) throws(Q3Error) {}

    open func startPass(_ view: Q3View, camera: Q3Camera, lights: [Q3Light]) throws(Q3Error) {}

    open func submitGeometry(_ geometry: Q3Geometry, view: Q3View) throws(Q3Error) {}

    /// The view's state is about to be saved, and is what `view.state` says.
    open func push(_ view: Q3View) throws(Q3Error) {}

    /// The view's state is back to what it was when it was last saved.
    open func pop(_ view: Q3View) throws(Q3Error) {}

    /// Whether a box in local space may be in view, or nil for the view to say. A display group with a bounding box
    /// that isn't is left out.
    open func isBoundingBoxVisible(_ box: Q3BoundingBox, view: Q3View) -> Bool? { nil }

    /// Whether a display group left out for being out of view is submitted all the same, for the shadows it casts into
    /// view. The view's `isUnseen` is set while it is.
    open var drawsUnseenShadows: Bool { false }

    /// `.retraverse` asks for the model again. It isn't called for a cancelled pass.
    open func endPass(_ view: Q3View) throws(Q3Error) -> Q3ViewStatus { .done }

    open func endFrame(_ view: Q3View) throws(Q3Error) {}

    /// The frame was cancelled, or failed, and won't be ended.
    open func cancelFrame(_ view: Q3View) {}

    /// `Q3View_Flush`: draw what's been submitted so far.
    open func flushFrame(_ view: Q3View) throws(Q3Error) {}

    /// `Q3Renderer_NewFromType`.
    public static func new(ofType type: Q3ObjectType) throws(Q3Error) -> Q3Renderer {
        switch type {
        case .genericRenderer: Q3GenericRenderer()
        case .interactiveRenderer, .openGLRenderer: Q3InteractiveRenderer()
        case .wireFrameRenderer: Q3WireFrameRenderer()
        default: throw .invalidObjectType
        }
    }
}

/// `kQ3RendererTypeGeneric`: takes state and draws nothing.
public final class Q3GenericRenderer: Q3Renderer {
    public override init() {}

    override public class var typeHierarchy: [Q3ObjectType] { [.shared, .renderer, .genericRenderer] }

    override public var isInteractive: Bool { false }

    override public func duplicate() throws(Q3Error) -> Q3Object { Q3GenericRenderer() }
}

/// `kQ3RendererTypeWireFrame`: a line drawing, as Apple's "Renderer Objects" chapter describes it. It ignores the
/// view's lights and the standard illumination and texture shaders, so each line takes its geometry's diffuse colour;
/// surfaces draw as the edges of their triangles, as the interactive renderer's edges fill style draws them, while
/// lines, points and a points fill style draw as they are, and markers on top. Quesa has no wireframe renderer, so
/// Apple's description is the only reference.
public final class Q3WireFrameRenderer: Q3Renderer {

    private let lines = Q3InteractiveRenderer(wireFrame: true)

    public override init() {}

    override public class var typeHierarchy: [Q3ObjectType] { [.shared, .renderer, .wireFrameRenderer] }

    override public func duplicate() throws(Q3Error) -> Q3Object { Q3WireFrameRenderer() }

    /// Draw calls made this frame, for tests, in the order the interactive renderer makes them.
    public var frameDrawCalls: [DrawCall] { lines.frameDrawCalls }

    override public func startFrame(_ view: Q3View, drawContext: Q3DrawContext) {
        lines.startFrame(view, drawContext: drawContext)
    }

    override public func startPass(_ view: Q3View, camera: Q3Camera, lights: [Q3Light]) {
        lines.startPass(view, camera: camera, lights: lights)
    }

    override public func submitGeometry(_ geometry: Q3Geometry, view: Q3View) {
        lines.submitGeometry(geometry, view: view)
    }

    override public func endPass(_ view: Q3View) -> Q3ViewStatus {
        lines.endPass(view)
    }

    override public func endFrame(_ view: Q3View) {
        lines.endFrame(view)
    }
}

/// `kQ3RendererTypeInteractive`: draws through the draw context's render backend, as Quesa's OpenGL renderer does:
/// opaque geometry as it comes, transparent geometry after it, back to front, then markers on top.
public final class Q3InteractiveRenderer: Q3Renderer {

    /// Whether it draws as the wireframe renderer: lines, unlit.
    let drawsWireFrame: Bool

    public override convenience init() {
        self.init(wireFrame: false)
    }

    init(wireFrame: Bool) {
        drawsWireFrame = wireFrame
        super.init()
        raveTextureFilter = 2
    }

    override public class var typeHierarchy: [Q3ObjectType] { [.shared, .renderer, .interactiveRenderer] }

    /// A new renderer of the same type, as Quesa duplicates them.
    override public func duplicate() throws(Q3Error) -> Q3Object { Q3InteractiveRenderer() }

    /// Whether lights that cast shadows draw them, onto what receives them: directional and spot lights, up to eight,
    /// with a render backend that draws shadows. They start off, as Quesa's do.
    ///
    /// Apple's renderer drew shadows only with Apple's accelerator, so a program that asks for that with
    /// `Q3InteractiveRenderer_SetPreferences` has them too.
    public var drawsShadows = false { didSet { edited() } }

    /// Whether shadows are drawn: they're asked for, or Apple's accelerator is, by `kQAVendor_Apple` and one of
    /// `kQAEngine_AppleHW`, `_AppleHW2` and `_AppleHW3`.
    private var allowsShadows: Bool {
        drawsShadows || (raveVendorID == 0 && [-1, 1, 2].contains(raveEngineID))
    }

    /// Whether a light of this pass draws shadows.
    private var hasShadows = false

    override public var drawsUnseenShadows: Bool { hasShadows }

    /// The state a geometry draws with: as the view has it, or as the wireframe renderer draws, which lights and
    /// shades nothing and draws surfaces as the edges of their triangles. A points fill style still draws points.
    private func drawingState(_ view: Q3View) -> Q3ViewState {
        var state = view.state
        if drawsWireFrame {
            state.illumination = .null
            if state.fill == .filled { state.fill = .edges }
        }
        return state
    }

    private weak var drawContext: Q3DrawContext?
    private var worldToView = Q3Matrix4x4.identity
    private var transparent: [(depth: Float, call: DrawCall)] = []
    private var overlays: [DrawCall] = []
    /// The pass's draws, kept until its end, when what its anti-alias styles smooth is known.
    private var pending: [RenderCommand] = []
    /// The most samples a pixel the pass's anti-alias styles ask for, or 0 when none smooths anything.
    private var sampleCount = 0
    /// The pass's draws that are part of solids, and how many geometries they're of.
    private var solidDraws: [SolidDraw] = []
    private var solidGeometryCount = 0
    /// What the last pass with solids drew of them, for the next to draw while nothing changes.
    private var solidCache: SolidCache?
    private var cache: [ObjectIdentifier: CachedGeometry] = [:]
    private var usedThisFrame: Set<ObjectIdentifier> = []

    /// Draw calls made this frame, for tests: opaque first, then transparent back to front, then markers.
    public private(set) var frameDrawCalls: [DrawCall] = []

    private struct CachedGeometry {
        var signature: Int
        var draws: [(key: ResourceKey, mesh: MeshBuffer, material: MaterialDescriptor, transparent: Bool)]
        weak var geometry: Q3Geometry?
    }

    private struct SolidDraw {
        var surface: Q3SolidCutter.Surface
        var call: DrawCall
        var isTransparent: Bool
        /// Whether it's out of view, drawn for its shadow alone.
        var isUnseen: Bool
    }

    private struct SolidCache {
        /// What a draw's part of the solids depends on.
        struct Key: Hashable {
            var bit: UInt8
            var geometry: Int
            var mesh: ResourceKey?
            var submeshIndex: Int
            var localToWorld: Q3Matrix4x4
        }
        var equation: UInt32
        var keys: [Key]
        var results: [Q3SolidCutter.Result]
        /// The cut meshes' keys, by the draw's place, kept from one cut to the next for a backend to reuse its buffers.
        var meshKeys: [ResourceKey]
    }

    override public func startFrame(_ view: Q3View, drawContext: Q3DrawContext) {
        self.drawContext = drawContext
        frameDrawCalls = []
        usedThisFrame = []
    }

    override public func startPass(_ view: Q3View, camera: Q3Camera, lights: [Q3Light]) {
        worldToView = camera.worldToView
        transparent = []
        overlays = []
        pending = []
        sampleCount = 0
        solidDraws = []
        solidGeometryCount = 0
        drawContext?.encode(.setCamera(CameraUniforms(viewMatrix: camera.worldToView.engineMatrix,
                                                      projectionMatrix: camera.viewToClip.engineMatrix)))
        var instances = drawsWireFrame ? [] : lights.compactMap(Self.lightInstance)
        if !allowsShadows {
            for index in instances.indices { instances[index].light.castsShadow = false }
        }
        hasShadows = instances.contains { $0.light.drawsShadows }
        drawContext?.encode(.setLights(instances))
    }

    override public func endPass(_ view: Q3View) -> Q3ViewStatus {
        drawSolids()
        for entry in transparent.sorted(by: { $0.depth < $1.depth }) { pending.append(.draw(entry.call)) }
        for call in overlays { pending.append(.draw(call)) }
        // Only what asks to be smoothed is, unless nothing does: then the draw context's own samples smooth it all.
        if sampleCount > 0 { drawContext?.setSampleCount(sampleCount) }
        for command in pending {
            guard case .draw(var call) = command else {
                drawContext?.encode(command)
                continue
            }
            if sampleCount == 0 { call.isAntialiased = true }
            frameDrawCalls.append(call)
            drawContext?.encode(.draw(call))
        }
        transparent = []
        overlays = []
        pending = []
        return .done
    }

    /// Draws what the equation leaves of the pass's solids, which takes having them all.
    private func drawSolids() {
        guard !solidDraws.isEmpty else {
            solidCache = nil
            return
        }
        let keys = solidDraws.map {
            SolidCache.Key(bit: $0.surface.bit, geometry: $0.surface.geometry, mesh: $0.call.meshKey,
                           submeshIndex: $0.call.submeshIndex, localToWorld: $0.surface.localToWorld)
        }
        if solidCache?.equation != csgEquation || solidCache?.keys != keys {
            var meshKeys = (solidCache?.meshKeys ?? []).map { ResourceKey(id: $0.id, revision: $0.revision &+ 1) }
            while meshKeys.count < keys.count { meshKeys.append(.unique()) }
            solidCache = SolidCache(equation: csgEquation, keys: keys, results: Q3SolidCutter.cut(solidDraws.map(\.surface), by: csgEquation),
                                    meshKeys: meshKeys)
        }
        guard let solidCache else { return }
        for (index, draw) in solidDraws.enumerated() {
            var call = draw.call
            switch solidCache.results[index] {
            case .whole: break
            case .nothing: continue
            case .part(let mesh):
                call.mesh = mesh
                call.meshKey = solidCache.meshKeys[index]
                call.submeshIndex = 0
            }
            if draw.isUnseen {
                if call.castsShadow { pending.append(.drawShadow(call)) }
            } else {
                append(call, isTransparent: draw.isTransparent, localToWorld: draw.surface.localToWorld)
            }
        }
        solidDraws = []
    }

    /// A draw for the pass: as it comes when it's opaque, else by its depth with the other transparent ones.
    private func append(_ call: DrawCall, isTransparent: Bool, localToWorld: Q3Matrix4x4) {
        guard isTransparent else { return pending.append(.draw(call)) }
        let center = (call.mesh.bounds.min + call.mesh.bounds.max) / 2
        transparent.append(((localToWorld * worldToView).transform(center).z, call))
    }

    /// The bit of the solid a geometry is part of, when solid geometry is drawn: what's filled, with an ID of its own
    /// or the view's, once there's an equation.
    private func solidBit(_ geometry: Q3Geometry, _ state: Q3ViewState) -> UInt8? {
        guard csgEquation != 0, !drawsWireFrame, state.fill == .filled, Self.markerPlacement(geometry) == nil else { return nil }
        var attributes = state.attributes
        attributes.apply(geometry.attributeSet, naturalOnly: true)
        return attributes.solidGeometryID?.bit
    }

    override public func endFrame(_ view: Q3View) {
        // Forget geometry that wasn't drawn this frame, or has gone.
        cache = cache.filter { usedThisFrame.contains($0.key) && $0.value.geometry != nil }
    }

    override public func submitGeometry(_ geometry: Q3Geometry, view: Q3View) {
        let state = drawingState(view)
        let id = ObjectIdentifier(geometry)
        let signature = Self.signature(geometry, state, textureFilter: raveTextureFilter)
        let draws: [(key: ResourceKey, mesh: MeshBuffer, material: MaterialDescriptor, transparent: Bool)]
        if let cached = cache[id], cached.signature == signature, cached.geometry === geometry {
            draws = cached.draws
        } else {
            let builder = Q3DrawBuilder(state: state, geometrySet: geometry.attributeSet, textureFilter: raveTextureFilter)
            // A marker with no image draws nothing.
            let built = Self.markerPlacement(geometry) != nil ? builder.marker(geometry).map { [$0] } ?? []
                : builder.build(geometry.decompose(view.decompositionContext))
            draws = built.map { (ResourceKey.unique(), $0.mesh, $0.material, $0.transparent) }
            cache[id] = CachedGeometry(signature: signature, draws: draws, geometry: geometry)
        }
        usedThisFrame.insert(id)
        let solidBit = solidBit(geometry, state)
        if solidBit != nil { solidGeometryCount += 1 }
        /// Keeps a draw of triangles for the pass's end, if it's part of a solid.
        func addSolid(_ call: DrawCall, isTransparent: Bool) -> Bool {
            guard let solidBit, call.mesh.submeshes[call.submeshIndex].primitive == .triangles else { return false }
            let surface = Q3SolidCutter.Surface(bit: solidBit, geometry: solidGeometryCount, mesh: call.mesh,
                                                submeshIndex: call.submeshIndex, localToWorld: state.localToWorld)
            solidDraws.append(SolidDraw(surface: surface, call: call, isTransparent: isTransparent, isUnseen: view.isUnseen))
            return true
        }
        if view.isUnseen {
            for draw in draws where solidBit != nil || state.castShadows && !draw.transparent && Self.markerPlacement(geometry) == nil {
                for index in draw.mesh.submeshes.indices {
                    let call = DrawCall(meshKey: draw.key, mesh: draw.mesh, submeshIndex: index, material: draw.material,
                                        worldTransform: state.localToWorld.engineMatrix,
                                        castsShadow: state.castShadows && !draw.transparent)
                    // One that casts no shadow still cuts those that do.
                    if !addSolid(call, isTransparent: draw.transparent), call.castsShadow { pending.append(.drawShadow(call)) }
                }
            }
            return
        }
        if let marker = Self.markerPlacement(geometry) {
            // On top of the scene, where its place falls on the screen, if in front of the camera.
            guard let placement = Self.screenPlacement(of: marker.location, offset: marker.offset, view: view) else { return }
            for draw in draws {
                for index in draw.mesh.submeshes.indices {
                    overlays.append(DrawCall(meshKey: draw.key, mesh: draw.mesh, submeshIndex: index, material: draw.material,
                                             worldTransform: placement, castsShadow: false, receivesShadow: false,
                                             isAntialiased: false))
                }
            }
            return
        }
        let transform = state.localToWorld.engineMatrix
        for draw in draws {
            for index in draw.mesh.submeshes.indices {
                let primitive = draw.mesh.submeshes[index].primitive
                let isSmoothed = state.antiAlias.smooths(filled: primitive == .triangles || primitive == .triangleStrip)
                if isSmoothed { sampleCount = max(sampleCount, state.antiAlias.sampleCount) }
                // What's seen through casts none, as in Quesa.
                let call = DrawCall(meshKey: draw.key, mesh: draw.mesh, submeshIndex: index, material: draw.material,
                                    worldTransform: transform, castsShadow: state.castShadows && !draw.transparent,
                                    receivesShadow: state.receiveShadows, isAntialiased: isSmoothed)
                if addSolid(call, isTransparent: draw.transparent) { continue }
                append(call, isTransparent: draw.transparent, localToWorld: state.localToWorld)
            }
        }
    }

    /// What a geometry's draws depend on besides the matrix they're drawn at.
    private static func signature(_ geometry: Q3Geometry, _ state: Q3ViewState, textureFilter: UInt32) -> Int {
        var hasher = Hasher()
        hasher.combine(textureFilter)
        hasher.combine(geometry.editIndex)
        hasher.combine(geometry.attributeSet.map(ObjectIdentifier.init))
        hasher.combine(geometry.attributeSet?.editIndex)
        let a = state.attributes
        hasher.combine(a.ambientCoefficient)
        hasher.combine(a.diffuseColor)
        hasher.combine(a.specularColor)
        hasher.combine(a.specularControl)
        hasher.combine(a.transparencyColor)
        hasher.combine(a.emissiveColor)
        hasher.combine(a.metallic)
        hasher.combine(a.highlightState)
        hasher.combine(a.surfaceShader.map(ObjectIdentifier.init))
        hasher.combine(a.surfaceShader?.editIndex)
        if let texture = (a.surfaceShader as? Q3TextureShader)?.texture {
            hasher.combine(ObjectIdentifier(texture))
            hasher.combine(texture.editIndex)
            hasher.combine(texture.imageEditIndex)
        }
        hasher.combine(state.illumination)
        hasher.combine(state.backfacing)
        hasher.combine(state.interpolation)
        hasher.combine(state.fill)
        hasher.combine(state.highlight.map(ObjectIdentifier.init))
        hasher.combine(state.highlight?.editIndex)
        hasher.combine(state.subdivision)
        hasher.combine(state.orientation)
        hasher.combine(state.fog)
        if state.subdivision.method != .constant { hasher.combine(state.localToWorld.determinant) }
        return hasher.finalize()
    }

    /// A marker's place and the offset of its image's top-left corner from it, in pixels.
    private static func markerPlacement(_ geometry: Q3Geometry) -> (location: Q3Point3D, offset: SIMD2<Int>)? {
        switch geometry {
        case let marker as Q3Marker: (marker.data.location, SIMD2(marker.data.xOffset, marker.data.yOffset))
        case let marker as Q3PixmapMarker: (marker.data.position, SIMD2(marker.data.xOffset, marker.data.yOffset))
        default: nil
        }
    }

    /// The world transform that lays a marker's draw, a unit for each pixel with x right and y down, over the window's
    /// pixels from `offset` past where the local point falls, at its depth; nil when the point is outside the frustum's
    /// depth.
    static func screenPlacement(of location: Q3Point3D, offset: SIMD2<Int>, view: Q3View) -> Matrix4x4? {
        guard let worldToFrustum = try? view.worldToFrustumMatrixState(),
              let frustumToWindow = try? view.frustumToWindowMatrixState(),
              let windowToWorld = (worldToFrustum * frustumToWindow).inverse else { return nil }
        let localToFrustum = view.state.localToWorld * worldToFrustum
        let clip = localToFrustum.transform(rational: Q3RationalPoint4D(location.x, location.y, location.z, 1))
        guard clip.w > 0, clip.z / clip.w <= 0, clip.z / clip.w >= -1 else { return nil }
        let window = frustumToWindow.transform(Q3Point3D(clip.x / clip.w, clip.y / clip.w, clip.z / clip.w))
        // The corner on a pixel's edge, so each of the image's pixels covers one of the window's.
        let left = (window.x).rounded() + Float(offset.x), top = (window.y).rounded() + Float(offset.y)
        let origin = windowToWorld.transform(Q3Point3D(left, top, window.z))
        let across = windowToWorld.transform(Q3Point3D(left + 1, top, window.z)) - origin
        let down = windowToWorld.transform(Q3Point3D(left, top + 1, window.z)) - origin
        let normal = Q3Math.cross(across, down)
        return Matrix4x4(SIMD4(across, 0), SIMD4(down, 0), SIMD4(normal, 0), SIMD4(origin, 1))
    }

    /// QuickDraw 3D's attenuation and spot fall-off as OpenGL's terms, as Quesa's OpenGL renderer sets them.
    static func falloff(_ attenuation: Q3AttenuationType, _ fallOff: Q3FallOffType) -> LightDescriptor.FalloffModel {
        let spot: LightDescriptor.SpotFalloff = switch fallOff {
        case .none: .none
        case .linear: .linear
        case .exponential: .exponential
        case .cosine: .cosine
        case .smoothCubic: .smoothCubic
        }
        switch attenuation {
        case .none: return .reciprocal(constant: 1, linear: 0, quadratic: 0, spot: spot)
        case .inverseDistance: return .reciprocal(constant: 0, linear: 1, quadratic: 0, spot: spot)
        case .inverseDistanceSquared: return .reciprocal(constant: 0, linear: 0, quadratic: 1, spot: spot)
        }
    }

    /// A light as the engine shines it: brightness times colour, at its place in the world, shining down −z, with
    /// its attenuation and fall-off.
    static func lightInstance(_ light: Q3Light) -> LightInstance? {
        guard light.data.isOn, light.data.brightness > 0 else { return nil }
        var descriptor = LightDescriptor(color: light.data.color, intensity: 1000 * light.data.brightness)
        var location = Q3Point3D.zero, direction = Q3Vector3D(0, 0, -1)
        switch light.kind {
        case .ambient:
            descriptor.kind = .ambient
        case .directional(let d, let shadows):
            descriptor.kind = .directional
            descriptor.castsShadow = shadows
            direction = d
        case .point(let l, let attenuation, let shadows):
            descriptor.kind = .omni
            descriptor.castsShadow = shadows
            descriptor.falloffModel = falloff(attenuation, .none)
            location = l
        case .spot(let l, let d, let hot, let outer, let fallOff, let attenuation, let shadows):
            descriptor.kind = .spot
            descriptor.castsShadow = shadows
            descriptor.falloffModel = falloff(attenuation, fallOff)
            location = l
            direction = d
            // Whole cones, in degrees.
            descriptor.spotInnerAngle = 2 * hot * 180 / .pi
            descriptor.spotOuterAngle = 2 * outer * 180 / .pi
        }
        var transform = Matrix4x4(translation: location)
        if Q3Math.length(direction) > 0 {
            transform = transform * Matrix4x4(rotation: Quaternion(turning: SIMD3(0, 0, -1), to: Q3Math.normalize(direction)))
        }
        return LightInstance(light: descriptor, worldTransform: transform)
    }
}

// MARK: - Building draws

/// Turns a decomposed geometry and the view's state into meshes and materials, with QuickDraw 3D's precedence:
/// the view's attributes, then the geometry's, its faces' and its vertices'; a highlight's over all of them.
struct Q3DrawBuilder {

    let state: Q3ViewState
    let geometrySet: Q3AttributeSet?
    /// The renderer's `raveTextureFilter`.
    var textureFilter: UInt32 = 2

    struct Draw {
        var mesh: MeshBuffer
        var material: MaterialDescriptor
        var transparent: Bool
    }

    /// The values a material is made of, which faces of one geometry may differ in.
    private struct MaterialKey: Hashable {
        var specularColor: Q3ColorRGB
        var specularControl: Float
        var emissiveColor: Q3ColorRGB
        var shader: ObjectIdentifier?
    }

    private struct Batch {
        var positions: [SIMD3<Float>] = []
        var normals: [SIMD3<Float>] = []
        var uvs: [SIMD2<Float>] = []
        var colors: [SIMD4<Float>] = []
        var hasUVs = false
        var isTransparent = false
        var shader: Q3TextureShader?
        var state: Q3AttributeState
    }

    func build(_ d: Q3Decomposition) -> [Draw] {
        guard !d.isEmpty else { return [] }
        var geometryState = state.attributes
        geometryState.apply(geometrySet, naturalOnly: true)
        let highlighted = geometryState.highlightState
        if highlighted { geometryState.apply(state.highlight, naturalOnly: true) }

        var batches: [MaterialKey: Batch] = [:]
        var order: [MaterialKey] = []
        let n = d.primitive.vertexCount
        let clockwise = state.orientation == .clockwise
        for p in 0..<d.primitiveCount {
            var face = geometryState
            if let set = d.faceSet(p) {
                face.apply(set, naturalOnly: true)
                if highlighted { face.apply(state.highlight, naturalOnly: true) }
            }
            let shader = face.surfaceShader as? Q3TextureShader
            let key = MaterialKey(specularColor: face.specularColor, specularControl: face.specularControl,
                                  emissiveColor: face.emissiveColor, shader: shader.map(ObjectIdentifier.init))
            if batches[key] == nil {
                batches[key] = Batch(shader: shader, state: face)
                order.append(key)
            }
            var vertices = Array(d.indices[p * n ..< (p + 1) * n])
            // The engine's front faces wind counter-clockwise: reverse clockwise ones.
            if clockwise, n == 3 { vertices.swapAt(1, 2) }
            // Apple's renderer tells a triangle's front by its normal, when it has one, and by its winding only when
            // it hasn't: wind it to agree, for the backend's culling.
            if n == 3, state.backfacing == .remove || state.backfacing == .removeFront, let normal = d.faceNormal(p) {
                let corners = vertices.map { d.points[$0] }
                if Q3Math.dot(Q3Math.cross(corners[1] - corners[0], corners[2] - corners[0]), normal) < 0 {
                    vertices.swapAt(1, 2)
                }
            }
            let points = vertices.map { d.points[$0] }
            var flat = d.faceNormal(p).map(Q3Math.normalize) ?? Q3Vector3D(0, 0, 1)
            if n == 3, d.faceNormal(p) == nil {
                flat = Q3Math.normalize(Q3Math.cross(points[1] - points[0], points[2] - points[0]))
            }
            // With an illumination shader, a texture takes the place of the diffuse colour; without one, QuickDraw
            // 3D 1.6 keeps the vertex colours under it.
            let textured = shader != nil && state.illumination != .null
            func add(_ batch: inout Batch) {
                for (corner, index) in vertices.enumerated() {
                    let values = d.values[index]
                    batch.positions.append(points[corner])
                    let normal = state.interpolation == .none ? flat : values.normal.map(Q3Math.normalize) ?? flat
                    batch.normals.append(normal)
                    if let uv = values.uv {
                        batch.hasUVs = true
                        batch.uvs.append(SIMD2(uv.x, 1 - uv.y))
                    } else {
                        batch.uvs.append(.zero)
                    }
                    // A highlight's colour beats the vertices'; a texture takes the colour's place.
                    var color = highlighted ? face.diffuseColor : values.diffuseColor ?? face.diffuseColor
                    if textured, values.uv != nil { color = Q3ColorRGB(1, 1, 1) }
                    let transparency = values.transparencyColor ?? face.transparencyColor
                    let alpha = (transparency.x + transparency.y + transparency.z) / 3
                    if alpha < 0.99 { batch.isTransparent = true }
                    batch.colors.append(SIMD4(color, alpha))
                }
            }
            add(&batches[key]!)
        }
        return order.compactMap { key in batches[key].map { draw($0, primitive: d.primitive) } }
    }

    private func draw(_ batch: Batch, primitive: Q3Decomposition.Primitive) -> Draw {
        var streams = [
            VertexStream(semantic: .position, vectors: batch.positions),
            VertexStream(semantic: .normal, vectors: batch.normals),
            VertexStream(semantic: .color, vectors: batch.colors),
        ]
        if batch.hasUVs { streams.append(VertexStream(semantic: .textureCoordinate(0), vectors: batch.uvs)) }
        var mesh = MeshBuffer(vertexCount: batch.positions.count, streams: streams,
                              submeshes: [Submesh(primitive: primitiveType(primitive), range: 0..<batch.positions.count, materialIndex: 0)])
        if primitive == .triangles, state.fill != .filled {
            mesh = Self.outline(mesh, points: state.fill == .points)
        }
        var material = MaterialDescriptor(lightingModel: lightingModel(primitive))
        material.diffuse = .color(SIMD4(1, 1, 1, 1))
        var transparent = batch.isTransparent
        if let shader = batch.shader, batch.hasUVs, state.fill == .filled {
            material.diffuse = MaterialProperty(.texture(.image(shader.texture.imageBuffer)), sampler: shader.sampler(textureFilter: textureFilter),
                                                contentsTransform: shader.contentsTransform)
            if shader.texture.hasAlpha { transparent = true }
        }
        if state.illumination == .phong {
            material.specular = .color(SIMD4(batch.state.specularColor, 1))
            // Quesa's GLUtils: 128 − 2560 / (control + 20) as the exponent; ours is shininess × 128.
            material.shininess = max(128 - 2560 / (batch.state.specularControl + 20), 1) / 128
        }
        if batch.state.emissiveColor != .zero {
            material.emission = .color(SIMD4(batch.state.emissiveColor, 1))
        }
        switch state.backfacing {
        case .both, .flip:
            material.isDoubleSided = true
        case .remove:
            material.cullMode = .back
        case .removeFront:
            material.cullMode = .front
        }
        if transparent {
            material.alphaMode = .blend
            material.writesToDepthBuffer = false
        }
        Self.applyFog(state.fog, to: &material)
        return Draw(mesh: mesh, material: material, transparent: transparent)
    }

    /// Fades a surface toward the fog's colour by its distance from the camera, as Quesa's OpenGL renderer does in its
    /// fragment shader: by (end − distance) ÷ (end − start) for linear fog, e^−(density × distance) for exponential
    /// and e^−(density × distance)² for exponential squared, the colour mixed by 1 less that. Alpha fog is QuickDraw
    /// 3D's alone, and Quesa draws none.
    static func applyFog(_ fog: Q3FogStyle, to material: inout MaterialDescriptor) {
        guard fog.isOn, fog.mode != .alpha else { return }
        material.shaderModifiers[.fragment] = fogModifier(fog.mode)
        material.shaderUniforms["q3FogRange"] = .vector3(SIMD3(fog.fogStart, fog.fogEnd, fog.density))
        material.shaderUniforms["q3FogColor"] = .vector3(SIMD3(fog.color.r, fog.color.g, fog.color.b))
    }

    /// The fog's modifier: one for each mode, rather than one that asks which, for graphics hardware whose programs can't
    /// branch (`OpenGLRenderer.Shading.simple`).
    static func fogModifier(_ mode: Q3FogStyle.Mode) -> String {
        let fog = switch mode {
        case .linear: "(q3FogRange.y - q3Distance) / max(q3FogRange.y - q3FogRange.x, 1e-6)"
        case .exponential: "exp(-q3FogRange.z * q3Distance)"
        case .exponentialSquared, .alpha: "exp(-q3FogRange.z * q3Distance * q3FogRange.z * q3Distance)"
        }
        return """
            #pragma arguments
            vec3 q3FogRange;
            vec3 q3FogColor;
            #pragma body
            float q3Distance = length(v_worldPosition - u_cameraPosition);
            float q3Fog = \(fog);
            _output.color.rgb = mix(_output.color.rgb, q3FogColor, clamp(1.0 - q3Fog, 0.0, 1.0));
            """
    }

    /// A marker's image on a rectangle a unit for each of its pixels, x right and y down, which the renderer lays over
    /// the window:
    /// a bitmap's set bits in the diffuse colour and transparency, or a pixmap as it is. Nil for other geometry.
    func marker(_ geometry: Q3Geometry) -> Draw? {
        let image: ImageBuffer
        switch geometry {
        case let marker as Q3Marker:
            var colorState = state.attributes
            colorState.apply(geometrySet, naturalOnly: true)
            if colorState.highlightState { colorState.apply(state.highlight, naturalOnly: true) }
            let t = colorState.transparencyColor
            let color = SIMD4(colorState.diffuseColor, (t.x + t.y + t.z) / 3)
            image = Self.image(of: marker.data.bitmap, color: color)
        case let marker as Q3PixmapMarker:
            image = marker.data.pixmap.imageBuffer
        default:
            return nil
        }
        guard image.width > 0, image.height > 0 else { return nil }
        let w = Float(image.width), h = Float(image.height)
        let mesh = MeshBuffer(
            vertexCount: 4,
            streams: [
                VertexStream(semantic: .position, vectors: [SIMD3(0, 0, 0), SIMD3(w, 0, 0), SIMD3(w, h, 0), SIMD3(0, h, 0)]),
                VertexStream(semantic: .textureCoordinate(0), vectors: [SIMD2<Float>(0, 0), SIMD2(1, 0), SIMD2(1, 1), SIMD2(0, 1)]),
            ],
            indices: IndexBuffer([0, 1, 2, 0, 2, 3]),
            submeshes: [Submesh(range: 0..<6, materialIndex: 0)]
        )
        var material = MaterialDescriptor(lightingModel: .unlit)
        material.diffuse = MaterialProperty(.texture(.image(image)),
                                            sampler: TextureSampler(minificationFilter: .nearest, magnificationFilter: .nearest))
        material.isDoubleSided = true
        material.alphaMode = .blend
        material.writesToDepthBuffer = false
        material.readsFromDepthBuffer = false
        return Draw(mesh: mesh, material: material, transparent: false)
    }

    /// A bitmap as RGBA, rows from the top: its set bits in the colour, its clear ones clear.
    static func image(of bitmap: Q3Bitmap, color: SIMD4<Float>) -> ImageBuffer {
        let rgba = (color * 255).rounded(.toNearestOrAwayFromZero).clamped(lowerBound: .zero, upperBound: SIMD4(repeating: 255))
        let set: [UInt8] = [UInt8(rgba.x), UInt8(rgba.y), UInt8(rgba.z), UInt8(rgba.w)]
        var pixels = [UInt8](repeating: 0, count: bitmap.width * bitmap.height * 4)
        for y in 0..<bitmap.height {
            for x in 0..<bitmap.width {
                let index = y * bitmap.rowBytes + x / 8
                guard index < bitmap.image.count else { continue }
                let bit = bitmap.bitOrder == .big ? 7 - x % 8 : x % 8
                if bitmap.image[index] & (1 << bit) != 0 {
                    pixels.replaceSubrange((y * bitmap.width + x) * 4 ..< (y * bitmap.width + x + 1) * 4, with: set)
                }
            }
        }
        return ImageBuffer(width: bitmap.width, height: bitmap.height, format: .rgba8, pixels: pixels)
    }

    private func lightingModel(_ primitive: Q3Decomposition.Primitive) -> LightingModel {
        guard primitive == .triangles else { return .unlit }
        switch state.illumination {
        case .null: return .unlit
        case .lambert, .nondirectional: return .lambert
        // Quesa's Phong uses Blinn's half vector.
        case .phong: return .blinn
        }
    }

    private func primitiveType(_ primitive: Q3Decomposition.Primitive) -> PrimitiveType {
        switch primitive {
        case .triangles: .triangles
        case .lines: .lines
        case .points: .points
        }
    }

    /// A triangle mesh's edges, as lines, or its vertices, as points: the edges and points fill styles.
    static func outline(_ mesh: MeshBuffer, points: Bool) -> MeshBuffer {
        let count = mesh.vertexCount
        var order: [Int] = []
        if points {
            order = Array(0..<count)
        } else {
            for t in stride(from: 0, to: count - 2, by: 3) { order += [t, t + 1, t + 1, t + 2, t + 2, t] }
        }
        let streams = mesh.streams.map { stream in
            VertexStream(semantic: stream.semantic, componentCount: stream.componentCount,
                         data: order.flatMap { Array(stream[$0]) })
        }
        return MeshBuffer(vertexCount: order.count, streams: streams,
                          submeshes: [Submesh(primitive: points ? .points : .lines, range: 0..<order.count, materialIndex: 0)])
    }
}

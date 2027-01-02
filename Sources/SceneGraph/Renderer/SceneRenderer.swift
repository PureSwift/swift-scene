import SceneCore

/// Draws a scene with any `RenderBackend`: an OpenGL or Vulkan framebuffer, a Metal texture, or nothing at all.
///
/// Each frame it finds the point of view, gathers the lights, walks the tree for what is visible and inside the
/// camera's frustum, and encodes a draw for each submesh of each geometry: opaque ones first, then translucent
/// ones from back to front.
public final class SceneRenderer<Backend: RenderBackend> {

    public let backend: Backend

    public var scene: Scene?

    /// The node seen from; the scene's first camera when nil, or a default one framing the scene.
    public var pointOfView: Node?

    /// Lights a scene that has neither lights nor a lighting environment, from the point of view.
    public var autoenablesDefaultLighting = false

    /// Skips geometry wholly outside the camera's view.
    public var isFrustumCullingEnabled = true

    /// Only nodes whose category bit mask shares a bit with this are drawn.
    public var categoryBitMask = Int(bitPattern: UInt(Int.max) * 2 + 1)

    public init(backend: Backend, scene: Scene? = nil) {
        self.backend = backend
        self.scene = scene
    }

    /// Moves the scene on by the time since the last frame.
    public func update(by delta: Duration) {
        scene?.update(by: delta)
    }

    /// Draws a frame of the scene.
    public func render(target: RenderTargetDescriptor) throws(RenderError) {
        let target = finished(target)
        var commands = try backend.beginFrame(target: target)
        if let scene {
            encode(scene, target: target, into: &commands)
        }
        try backend.endFrame(commands)
    }

    /// A target whose frame is finished by the effects of the camera the scene's seen from, unless it's finished already.
    public func finished(_ target: RenderTargetDescriptor) -> RenderTargetDescriptor {
        guard target.finish == nil, let scene, let camera = (pointOfView ?? scene.firstCameraNode)?.camera,
              camera.effects.changesFrame else { return target }
        var target = target
        target.finish = FrameFinish(camera: camera.effects)
        return target
    }

    /// Encodes a frame of the scene into a command buffer, for a caller that adds commands of its own.
    public func encode(_ scene: Scene, target: RenderTargetDescriptor, into commands: inout Backend.CommandBuffer) {
        var camera = cameraUniforms(for: scene, aspectRatio: target.aspectRatio)
        let (seconds, attoseconds) = scene.time.components
        camera.time = Float(Double(seconds) + Double(attoseconds) * 1e-18)
        commands.setCamera(camera)
        encodeBackground(of: scene, camera: camera, into: &commands)
        let lights = lights(in: scene, camera: camera)
        commands.setLights(lights)
        let frustum = isFrustumCullingEnabled ? camera.frustum : nil
        let categories = categoryBitMask & ((pointOfView ?? scene.firstCameraNode)?.camera?.categoryBitMask ?? -1)
        // By rendering order, then opaque before translucent, as SceneKit draws.
        var layers: [Int: (opaque: [DrawCall], translucent: [(depth: Float, call: DrawCall)])] = [:]
        // What's out of view still casts its shadow into it.
        var unseenCasters: [DrawCall]? = lights.contains { $0.light.drawsShadows } ? [] : nil
        collect(scene.rootNode, parentWorld: .identity, opacity: 1, frustum: frustum, view: camera.viewMatrix,
                categories: categories, unseenCasters: &unseenCasters) { order, call in
            if call.material.isTranslucent || call.opacity < 1 {
                let center = call.worldTransform.transformPoint(call.mesh.bounds.center)
                layers[order, default: ([], [])].translucent.append(((camera.viewMatrix.transformPoint(center)).z, call))
            } else {
                layers[order, default: ([], [])].opaque.append(call)
            }
        }
        for call in unseenCasters ?? [] {
            commands.drawShadow(call)
        }
        // Set only for the draws it lights, and only when that changes.
        var isEnvironmentSet = false
        var isAmbientSet = false
        func draw(_ call: DrawCall) {
            if let environment = scene.lightingEnvironment {
                let isLit = call.material.lightingModel == .physicallyBased
                if isLit != isEnvironmentSet {
                    commands.setEnvironment(isLit ? environment : nil)
                    isEnvironmentSet = isLit
                }
                // With no other light, what the environment doesn't light shows its whole colour, as in SceneKit.
                if lights.isEmpty, isAmbientSet == isLit {
                    commands.setLights(isLit ? [] : [LightInstance(light: LightDescriptor(kind: .ambient), worldTransform: .identity)])
                    isAmbientSet = !isLit
                }
            }
            commands.draw(call)
        }
        for order in layers.keys.sorted() {
            let layer = layers[order]!
            for call in layer.opaque {
                draw(call)
            }
            // Further first: view space looks down -z.
            for item in layer.translucent.sorted(by: { $0.depth < $1.depth }) {
                draw(item.call)
            }
        }
        // A caller's own commands after the scene's aren't lit by it.
        if isEnvironmentSet { commands.setEnvironment(nil) }
    }

    // MARK: Background

    /// The scene's skybox, or its background's texture over the whole view. The target is already cleared to a colour.
    private func encodeBackground(of scene: Scene, camera: CameraUniforms, into commands: inout Backend.CommandBuffer) {
        if let skybox = scene.skybox {
            commands.drawBackground(skybox)
            return
        }
        guard case .texture = scene.background.contents else { return }
        var material = MaterialDescriptor(lightingModel: .unlit)
        material.diffuse = scene.background
        material.alphaMode = .opaque
        material.isDoubleSided = true
        material.readsFromDepthBuffer = false
        material.writesToDepthBuffer = false
        // Laid out in clip space, so it covers the view whatever the camera.
        commands.setCamera(CameraUniforms(viewMatrix: .identity, projectionMatrix: .identity))
        commands.draw(DrawCall(
            meshKey: nil,
            mesh: .plane(width: 2, height: 2),
            submeshIndex: 0,
            material: material,
            worldTransform: .identity,
            castsShadow: false
        ))
        commands.setCamera(camera)
    }

    // MARK: Camera

    /// The view and projection the scene is seen with.
    public func cameraUniforms(for scene: Scene, aspectRatio: Float) -> CameraUniforms {
        scene.cameraUniforms(pointOfView: pointOfView, aspectRatio: aspectRatio)
    }

    // MARK: Lights

    private func lights(in scene: Scene, camera: CameraUniforms) -> [LightInstance] {
        var lights: [LightInstance] = []
        scene.rootNode.enumerateHierarchy { node, _ in
            if let light = node.light {
                lights.append(LightInstance(light: light.descriptor, worldTransform: node.worldTransform))
            }
        }
        if lights.isEmpty, autoenablesDefaultLighting, scene.lightingEnvironment == nil {
            // An omni light at the eye, and a little ambient light.
            let eye = camera.viewMatrix.inverted ?? .identity
            lights.append(LightInstance(light: LightDescriptor(kind: .omni), worldTransform: eye))
            lights.append(LightInstance(light: LightDescriptor(kind: .ambient, intensity: 100), worldTransform: .identity))
        }
        return lights
    }

    // MARK: Geometry

    private func collect(
        _ node: Node,
        parentWorld: Matrix4x4,
        opacity parentOpacity: Float,
        frustum: Frustum?,
        view: Matrix4x4,
        categories: Int,
        unseenCasters: inout [DrawCall]?,
        _ emit: (Int, DrawCall) -> Void
    ) {
        let visibility = node.visibility
        guard !visibility.isHidden else { return }
        let opacity = parentOpacity * visibility.opacity
        guard opacity > 0 else { return }
        let world = parentWorld * node.transform
        if let geometry = node.geometry, visibility.categoryBitMask & categories != 0 {
            let mesh = geometry.mesh
            let visible = frustum.map { $0.intersects(mesh.bounds.transformed(by: world)) } ?? true
            if visible || (unseenCasters != nil && node.castsShadow) {
                for index in mesh.submeshes.indices where !mesh.submeshes[index].range.isEmpty {
                    var material = geometry.material(forSubmesh: index).descriptor
                    // Vertex colours with alpha make SceneKit's materials blend, as their diffuse alpha does.
                    if material.alphaMode == .legacy, geometry.hasTranslucentVertexColors { material.alphaMode = .blend }
                    let call = DrawCall(
                        meshKey: geometry.key,
                        mesh: mesh,
                        submeshIndex: index,
                        material: material,
                        worldTransform: world,
                        opacity: opacity,
                        castsShadow: node.castsShadow
                    )
                    if visible { emit(node.renderingOrder, call) } else { unseenCasters?.append(call) }
                }
            }
        }
        if !node.particleSystems.isEmpty, visibility.categoryBitMask & categories != 0 {
            // Streamed each frame: the quads face the camera, and the particles move.
            for (system, mesh) in node.particleMeshes(world: world, view: view)
            where frustum.map({ $0.intersects(mesh.bounds) }) ?? true {
                emit(node.renderingOrder, DrawCall(
                    meshKey: nil,
                    mesh: mesh,
                    submeshIndex: 0,
                    material: system.material,
                    worldTransform: .identity,
                    opacity: opacity,
                    castsShadow: false
                ))
            }
        }
        for child in node.children {
            collect(child, parentWorld: world, opacity: opacity, frustum: frustum, view: view,
                    categories: categories, unseenCasters: &unseenCasters, emit)
        }
    }
}

public extension Scene {

    /// The view and projection a renderer sees the scene with from a node: its camera's lens, or the default one.
    /// With no node, the scene's first camera; with none, a camera on the +z axis that sees the whole scene.
    func cameraUniforms(pointOfView: Node?, aspectRatio: Float) -> CameraUniforms {
        if let node = pointOfView ?? firstCameraNode {
            let world = node.worldTransform
            let lens = node.camera?.descriptor ?? CameraDescriptor()
            return CameraUniforms(viewMatrix: world.inverted ?? .identity, projectionMatrix: lens.projectionMatrix(aspectRatio: aspectRatio))
        }
        // No camera: one on the +z axis, far enough back to see the whole scene.
        let bounds = rootNode.hierarchyBoundingBox.transformed(by: rootNode.transform)
        let sphere = bounds.boundingSphere
        var lens = CameraDescriptor()
        let radius = max(sphere.radius, 1)
        let distance = radius / Elementary.tan(radians(degrees: lens.fieldOfView) / 2) + radius
        lens.zNear = max(distance - radius * 2, 0.01)
        lens.zFar = distance + radius * 2
        let eye = sphere.center + SIMD3(0, 0, distance)
        return CameraUniforms(
            viewMatrix: .lookAt(eye: eye, target: sphere.center, up: SIMD3(0, 1, 0)),
            projectionMatrix: lens.projectionMatrix(aspectRatio: aspectRatio)
        )
    }
}

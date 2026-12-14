import SceneCore

/// Turns a scene's entities into a frame's commands: where it's seen from, its lights, and a draw for each part of
/// each active model, opaque parts first, then translucent ones from the back.
@MainActor
struct RealityFrameEncoder {

    let scene: Scene
    let environment: ARView.Environment
    let time: Float

    /// The camera the scene is seen through: the first active entity with a perspective lens.
    var cameraEntity: Entity? {
        scene.performQuery(EntityQuery(where: .has(PerspectiveCameraComponent.self))).first(where: \.isActive)
    }

    /// Where RealityKit's default camera is, without a camera entity: 2 m back along +z, looking down -z.
    static let defaultCameraPlacement = Transform(translation: SIMD3(0, 0, 2))

    /// Where the scene is seen from, unscaled.
    var cameraPlacement: Transform {
        var place = cameraEntity.map { Transform(matrix: $0.worldMatrix) } ?? Self.defaultCameraPlacement
        place.scale = SIMD3(repeating: 1)
        return place
    }

    /// Where the scene is seen from in a target of an aspect ratio.
    func cameraUniforms(aspectRatio: Float) -> CameraUniforms {
        let lens = cameraEntity?.components[PerspectiveCameraComponent.self] ?? PerspectiveCameraComponent()
        let place = cameraPlacement
        return CameraUniforms(
            viewMatrix: place.matrix.inverse ?? .identity,
            projectionMatrix: lens.descriptor.projectionMatrix(aspectRatio: aspectRatio),
            time: time
        )
    }

    /// The scene's lights, and, without an environment to light by, the lights standing in for one.
    func lights() -> [LightInstance] {
        var lights: [LightInstance] = []
        for entity in scene.performQuery(EntityQuery()) where entity.isActive {
            let world = entity.worldMatrix
            if let light = entity.components[DirectionalLightComponent.self] {
                var descriptor = light.descriptor
                if let shadow = entity.components[DirectionalLightComponent.Shadow.self] {
                    descriptor.castsShadow = true
                    descriptor.shadowMaximumDistance = max(shadow.maximumDistance, 0)
                    descriptor.shadowDepthBias = shadow.depthBias
                }
                lights.append(LightInstance(light: descriptor, worldTransform: world))
            }
            if let light = entity.components[PointLightComponent.self] {
                lights.append(LightInstance(light: light.descriptor, worldTransform: world))
            }
            if let light = entity.components[SpotLightComponent.self] {
                var descriptor = light.descriptor
                if let shadow = entity.components[SpotLightComponent.Shadow.self] {
                    descriptor.castsShadow = true
                    descriptor.shadowDepthBias = shadow.depthBias
                }
                lights.append(LightInstance(light: descriptor, worldTransform: world))
            }
        }
        return environment.sceneLighting == nil ? lights + environment.lighting.standInLights : lights
    }

    /// A draw for each part of each active model, then each emitter's particles as seen through a view matrix.
    func drawCalls(from eye: SIMD3<Float>, view: Matrix4x4 = .identity) -> [DrawCall] {
        draws(from: eye, view: view).map(\.call)
    }

    /// The draws, each with the environment that lights it: its receiver's light, else the view's.
    func draws(from eye: SIMD3<Float>, view: Matrix4x4 = .identity) -> [(call: DrawCall, environment: EnvironmentLighting?)] {
        typealias Draw = (call: DrawCall, environment: EnvironmentLighting?)
        // Occluders first, so what's behind them, drawn after, fails the depth test.
        var occluders: [Draw] = []
        var opaque: [Draw] = []
        var translucent: [(Draw, Float)] = []
        let sceneLighting = environment.sceneLighting
        func visit(_ entity: Entity, opacity inherited: Float, lighting inheritedLighting: EnvironmentLighting?,
                   castsShadow inheritedShadow: Bool) {
            guard entity.isEnabled else { return }
            let castsShadow = entity.components[DynamicLightShadowComponent.self]?.castsShadow ?? inheritedShadow
            let opacity = inherited * (entity.components[OpacityComponent.self]?.opacity ?? 1)
            var lighting = inheritedLighting
            if let receiver = entity.components[ImageBasedLightReceiverComponent.self] {
                let light = receiver.imageBasedLight
                lighting = light.components[ImageBasedLightComponent.self]?.lighting(of: light) ?? sceneLighting
            }
            if let model = entity.components[ModelComponent.self] {
                let world = entity.worldMatrix
                let distance = (world.transformPoint(model.mesh.bounds.center) - eye).length
                for (index, submesh) in model.mesh.mesh.submeshes.enumerated() {
                    guard let material = Self.material(model.materials, submesh.materialIndex) else { continue }
                    let call = DrawCall(meshKey: model.mesh.key, mesh: model.mesh.mesh, submeshIndex: index,
                                        material: material, worldTransform: world, opacity: opacity,
                                        castsShadow: castsShadow)
                    if !material.writesToColorBuffer {
                        occluders.append((call, lighting))
                    } else if material.isTranslucent || opacity < 1 {
                        translucent.append(((call, lighting), distance))
                    } else {
                        opaque.append((call, lighting))
                    }
                }
            }
            for child in entity.childList {
                visit(child, opacity: opacity, lighting: lighting, castsShadow: castsShadow)
            }
        }
        for anchor in scene.anchorList { visit(anchor, opacity: 1, lighting: sceneLighting, castsShadow: true) }
        for runtime in scene.particleEmitters.values {
            guard let entity = runtime.entity, entity.isActive else { continue }
            // Particles are in world space; they sort with the other translucent parts by their emitter.
            for (mesh, material) in runtime.meshes(view: view) {
                let call = DrawCall(meshKey: nil, mesh: mesh, submeshIndex: 0, material: material,
                                    worldTransform: .identity, opacity: 1, castsShadow: false)
                translucent.append(((call, sceneLighting), (entity.worldMatrix.translation - eye).length))
            }
        }
        return occluders + opaque + translucent.sorted { $0.1 > $1.1 }.map(\.0)
    }

    /// The material for a part: its index's, the last for an index past the end, and the default for none.
    static func material(_ materials: [any Material], _ index: Int) -> MaterialDescriptor? {
        guard let material = materials.isEmpty ? nil : materials[min(max(index, 0), materials.count - 1)] else {
            return defaultMaterial
        }
        return (material as? any DescribedMaterial)?.descriptor ?? defaultMaterial
    }

    /// What a model without materials draws with: RealityKit's plain white.
    static let defaultMaterial = SimpleMaterial().descriptor

    func encode<Buffer: FrameCommandBuffer>(target: RenderTargetDescriptor, into buffer: inout Buffer) {
        let camera = cameraUniforms(aspectRatio: target.aspectRatio)
        buffer.setCamera(camera)
        buffer.setLights(lights())
        if let skybox = environment.background.skybox {
            buffer.drawBackground(EnvironmentLighting(map: skybox.map))
        }
        // Each draw's environment, set when it changes; a frame starts with none.
        var current: EnvironmentLighting?
        for draw in draws(from: camera.position, view: camera.viewMatrix) {
            if draw.environment != current {
                buffer.setEnvironment(draw.environment)
                current = draw.environment
            }
            buffer.draw(draw.call)
        }
    }
}

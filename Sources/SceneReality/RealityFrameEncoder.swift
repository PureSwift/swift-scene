import SceneCore

/// Turns a scene's entities into a frame's commands: where it's seen from, its lights, and a draw for each part of
/// each active model, opaque parts first, then translucent ones from the back.
@MainActor
struct RealityFrameEncoder {

    let scene: Scene
    let environment: ARView.Environment
    let time: Float

    /// What to draw in place of the scene, in clip space, lit as the scene is.
    var flatDraws: [DrawCall]?

    /// Whether bright and dark parts are fitted to a display.
    var mapsTones = true

    /// What's drawn over the scene to look into it.
    var debugOptions: ARView.DebugOptions = []

    init(scene: Scene, environment: ARView.Environment, time: Float) {
        self.scene = scene
        self.environment = environment
        self.time = time
    }

    /// What's done to the frame's light before it's shown.
    func finish(keepingLight keepsLight: Bool = false) -> FrameFinish? {
        guard flatDraws == nil else { return nil }
        func first<T: Component>(_ type: T.Type) -> T? {
            scene.performQuery(EntityQuery(where: .has(type))).first(where: \.isActive)?.components[type]
        }
        var finish = FrameFinish(keepsLight: keepsLight)
        if mapsTones { finish.toneCurve = first(ToneMappingComponent.self)?.curve ?? ToneCurve() }
        let scopes = scene.performQuery(EntityQuery(where: .has(BloomComponent.self))).filter(\.isActive)
            .compactMap { $0.components[BloomComponent.self]?.scope }
        if !scopes.isEmpty {
            let options = first(BloomOptionsComponent.self) ?? BloomOptionsComponent()
            finish.bloom = FrameFinish.Bloom(strength: options.strength, threshold: options.threshold, radius: options.blurRadius,
                                             isScoped: scopes.allSatisfy(\.isHierarchical))
        }
        return finish
    }

    /// The camera the scene is seen through: the one chosen, or the first active entity with a lens of any kind.
    var cameraEntity: Entity? {
        if let chosen = scene.activeCamera, chosen.isActive { return chosen }
        let hasLens = QueryPredicate<Entity>.has(PerspectiveCameraComponent.self)
            || .has(OrthographicCameraComponent.self) || .has(ProjectiveTransformCameraComponent.self)
        return scene.performQuery(EntityQuery(where: hasLens)).first(where: \.isActive)
    }

    /// Where RealityKit's default camera is, without a camera entity: 2 m back along +z, looking down -z.
    static let defaultCameraPlacement = Transform(translation: SIMD3(0, 0, 2))

    /// Where the scene is seen from, unscaled.
    var cameraPlacement: Transform {
        var place = cameraEntity.map { Transform(matrix: $0.worldMatrix) } ?? scene.viewPlacement ?? Self.defaultCameraPlacement
        place.scale = SIMD3(repeating: 1)
        return place
    }

    /// Where the scene is seen from in a target of an aspect ratio.
    func cameraUniforms(aspectRatio: Float) -> CameraUniforms {
        let place = cameraPlacement
        let camera = cameraEntity
        let projection: Matrix4x4
        if let lens = camera?.components[ProjectiveTransformCameraComponent.self] {
            projection = lens.transform
        } else if let lens = camera?.components[OrthographicCameraComponent.self] {
            projection = lens.projectionMatrix(aspectRatio: aspectRatio)
        } else {
            let lens = camera?.components[PerspectiveCameraComponent.self] ?? (camera == nil ? scene.viewLens : nil) ?? PerspectiveCameraComponent()
            projection = lens.descriptor.projectionMatrix(aspectRatio: aspectRatio)
        }
        return CameraUniforms(
            viewMatrix: place.matrix.inverted ?? .identity,
            projectionMatrix: projection,
            time: time
        )
    }

    /// The scene's lights.
    func lights() -> [LightInstance] {
        layeredLights().map(\.light)
    }

    /// The lights that light what's in any of the layers.
    static func lights(_ lights: [LayeredLight], in layers: RenderLayer.Set) -> [LightInstance] {
        lights.compactMap { light, lit in lit.isDisjoint(with: layers) ? nil : light }
    }

    /// A light, and the layers it lights.
    typealias LayeredLight = (light: LightInstance, layers: RenderLayer.Set)

    /// The lights in a world: the scene's own for nil, or one that's seen through portals.
    func layeredLights(in world: Entity? = nil) -> [LayeredLight] {
        var lights: [LayeredLight] = []
        for entity in scene.performQuery(EntityQuery()) where entity.isActive && entity.worldRoot === world {
            let world = entity.worldMatrix
            if let light = entity.components[DirectionalLightComponent.self] {
                var descriptor = light.descriptor
                if let shadow = entity.components[DirectionalLightComponent.Shadow.self] {
                    descriptor.castsShadow = true
                    descriptor.shadowMaximumDistance = max(shadow.maximumDistance, 0)
                    descriptor.shadowDepthBias = shadow.depthBias
                }
                lights.append((LightInstance(light: descriptor, worldTransform: world), light.layers))
            }
            if let light = entity.components[PointLightComponent.self] {
                lights.append((LightInstance(light: light.descriptor, worldTransform: world), light.layers))
            }
            if let light = entity.components[SpotLightComponent.self] {
                var descriptor = light.descriptor
                if let shadow = entity.components[SpotLightComponent.Shadow.self] {
                    descriptor.castsShadow = true
                    descriptor.shadowDepthBias = shadow.depthBias
                }
                descriptor.projectedImage = entity.components[SpotLightComponent.ProjectiveTexture.self]?.property
                lights.append((LightInstance(light: descriptor, worldTransform: world), light.layers))
            }
        }
        return lights
    }

    /// What lights the scene when nothing nearer does: the view's environment, else the first active probe's, else a view's
    /// studio. A portal's world is lit by what's in it alone.
    var sceneLighting: EnvironmentLighting? {
        if let lighting = environment.sceneLighting { return lighting }
        for entity in scene.performQuery(EntityQuery(where: .has(VirtualEnvironmentProbeComponent.self))) where entity.isActive {
            if let lighting = entity.components[VirtualEnvironmentProbeComponent.self]?.lighting { return lighting }
        }
        return environment.hasStudio ? StudioEnvironment.lighting : nil
    }

    /// A draw for each part of each active model, then each emitter's particles as seen through a view matrix.
    func drawCalls(from eye: SIMD3<Float>, view: Matrix4x4 = .identity) -> [DrawCall] {
        let place = Matrix4x4(translation: eye).inverted ?? .identity
        let camera = CameraUniforms(viewMatrix: view == .identity ? place : view,
                                    projectionMatrix: PerspectiveCameraComponent().descriptor.projectionMatrix(aspectRatio: 1))
        return draws(camera: camera, height: 1, view: view).map(\.call)
    }

    /// A draw, with what lights it.
    struct Draw {
        var call: DrawCall
        /// Its receiver's light, else the scene's.
        var environment: EnvironmentLighting?
        var layers: RenderLayer.Set
        /// What's seen through it, for a portal's first surface.
        var portal: Portal?
    }

    /// A world seen through surfaces.
    struct Portal {
        var surfaces: [DrawCall]
        var world: Entity
        /// What of the world shows.
        var clip: ClipVolume?
    }

    /// What an entity passes on to those below it.
    private struct Inherited {
        var opacity: Float = 1
        var lighting: EnvironmentLighting?
        var castsShadow = true
        var layers: RenderLayer.Set = [.defaultLayer]
        var environmentWeight: Float = 1
        /// What billboards above have turned it by, in the world; nil for none.
        var turn: Matrix4x4?
        /// What it's kept to.
        var clip: ClipVolume?
        /// What shows the pointer's over it.
        var hover: HoverLight?
        /// Light worked out beforehand, and whose it is.
        var lightmap: (component: LightmapComponent, owner: Entity)?
        /// Whether only what crosses a portal is drawn: it's in the portal's world, and this is what's out of it.
        var drawsCrossingOnly = false
        /// Whether it's in a hierarchy that glows.
        var glows = false
    }

    /// The draws, in order, seen through a camera by a view so many pixels high.
    func draws(camera: CameraUniforms, height: Float) -> [Draw] {
        draws(camera: camera, height: height, view: camera.viewMatrix)
    }

    /// The draws of a world: the scene's own for no root.
    private func draws(of root: Entity? = nil, clippedTo clip: ClipVolume? = nil, camera: CameraUniforms, height: Float,
                       view: Matrix4x4) -> [Draw] {
        let eye = camera.position
        // Occluders first, so what's behind them, drawn after, fails the depth test.
        var occluders: [Draw] = []
        var opaque: [Draw] = []
        var portals: [Draw] = []
        var translucent: [(draws: [Draw], distance: Float)] = []
        var groups: [ModelSortGroup: [(order: Int32, draw: Draw, distance: Float)]] = [:]
        var groupOrder: [ModelSortGroup] = []
        let sceneLighting = root == nil ? sceneLighting : nil
        let decals = decals(in: root)
        var laid: [(order: Int, draw: Draw)] = []
        var hidden: Swift.Set<Entity> = []

        func visit(_ entity: Entity, _ inherited: Inherited) {
            guard entity.isEnabled, !hidden.contains(entity) else { return }
            // What's anchored to what can't be found isn't anywhere.
            if let anchoring = entity.components[AnchoringComponent.self], !anchoring.isAvailable, entity is any HasAnchoring { return }
            // A world of its own is seen through portals only.
            guard !entity.hasComponent(WorldComponent.self) || entity === root || inherited.drawsCrossingOnly else { return }
            var own = inherited
            if entity.hasComponent(PortalCrossingComponent.self) { own.drawsCrossingOnly = false }
            own.castsShadow = entity.components[DynamicLightShadowComponent.self]?.castsShadow ?? inherited.castsShadow
            own.opacity *= entity.components[OpacityComponent.self]?.opacity ?? 1
            own.layers = entity.components[RenderLayerComponent.self]?.layers ?? inherited.layers
            if let receiver = entity.components[ImageBasedLightReceiverComponent.self] {
                let light = receiver.imageBasedLight
                own.lighting = light.components[ImageBasedLightComponent.self]?.lighting(of: light) ?? sceneLighting
            }
            if entity.components[BloomComponent.self]?.scope.isHierarchical == true { own.glows = true }
            if let weight = entity.components[EnvironmentLightingConfigurationComponent.self]?.environmentLightingWeight {
                own.environmentWeight = max(weight, 0)
            }
            if let levels = entity.components[LevelOfDetailComponent.self] {
                hidden.formUnion(levels.hidden(for: entity, camera: camera, height: height))
            }
            var world = entity.worldMatrix
            if let turn = own.turn { world = turn * world }
            if let billboard = entity.components[BillboardComponent.self] {
                let turned = billboard.turned(world, toward: eye)
                own.turn = turned * (world.inverted ?? .identity) * (own.turn ?? .identity)
                world = turned
            }
            var children = own
            if let clipping = entity.components[ClippingComponent.self] {
                let clipped = ClipVolume(planes: (own.clip?.planes ?? []) + ClipVolume.planes(around: clipping.bounds, placed: world),
                                         cutOut: own.clip?.cutOut ?? [])
                if clipping.shouldClipSelf { own.clip = clipped }
                if clipping.shouldClipChildren { children.clip = clipped }
            }
            if let lightmap = entity.components[LightmapComponent.self] {
                own.lightmap = (lightmap, entity)
                children.lightmap = own.lightmap
            }
            if let light = scene.hoverLight(of: entity) {
                own.hover = light
                children.hover = light
            }
            if !own.drawsCrossingOnly {
                if let model = entity.components[ModelComponent.self] { add(model, of: entity, at: world, own) }
                #if (canImport(AVFoundation) && canImport(Darwin))
                if let video = entity.components[VideoPlayerComponent.self]?.model(of: entity) { add(video, of: entity, at: world, own) }
                #endif
                #if (canImport(ImageIO) && canImport(Darwin))
                if let image = entity.components[ImagePresentationComponent.self]?.model(of: entity) { add(image, of: entity, at: world, own) }
                #endif
                if let splats = entity.components[GaussianSplatComponent.self]?.splatResource { add(splats, at: world, own) }
                for draw in Entity.componentDrawings {
                    if let model = draw(entity) { add(model, of: entity, at: world, own) }
                }
            }
            for child in entity.childList { visit(child, children) }
        }

        /// What crosses a portal, out of its world.
        func addCrossing(_ portal: PortalComponent, at place: Matrix4x4, _ own: Inherited) {
            guard let target = portal.targetEntity, target.isActive, target !== root,
                  let region = portal.crossingMode.planes(placed: place) else { return }
            var crossing = own
            crossing.clip = ClipVolume(planes: own.clip?.planes ?? [], cutOut: region)
            crossing.drawsCrossingOnly = true
            visit(target, crossing)
        }

        /// Splats are in the camera's space, and sort with the other translucent parts as one.
        func add(_ splats: GaussianSplatResource, at world: Matrix4x4, _ own: Inherited) {
            guard let (key, mesh) = splats.mesh(modelView: camera.viewMatrix * world, isOrthographic: camera.eye.w == 0) else { return }
            var call = DrawCall(meshKey: key, mesh: mesh, submeshIndex: 0, material: GaussianSplatResource.material,
                                worldTransform: camera.viewMatrix.inverted ?? .identity, opacity: 1, castsShadow: false)
            call.clip = own.clip
            let distance = (world.transformPoint(splats.bounds.center) - eye).length
            translucent.append(([Draw(call: call, environment: nil, layers: own.layers)], distance))
        }

        /// The decals laid over a draw, the lowest first.
        func overlays(of draw: Draw) -> [(order: Int, draw: Draw)] {
            decals.enumerated().compactMap { index, decal in
                guard !decal.component.layers.isDisjoint(with: draw.layers),
                      let call = decal.component.laid(over: draw.call, at: decal.place) else { return nil }
                var overlay = draw
                overlay.call = call
                return (index, overlay)
            }
        }

        func add(_ model: ModelComponent, of entity: Entity, at world: Matrix4x4, _ own: Inherited) {
            let distance = (world.transformPoint(model.mesh.bounds.center) - eye).length
            let sorting = entity.components[ModelSortGroupComponent.self]
            let debugging = entity.components[ModelDebugOptionsComponent.self]
            var lighting = own.lighting
            lighting?.intensity *= own.environmentWeight
            if own.environmentWeight == 0 { lighting = nil }
            let (key, mesh) = entity.drawnMesh(model.mesh)
            let instances = entity.components[MeshInstancesComponent.self]
            let portal = entity.components[PortalComponent.self]
            let probeLight = entity.components[DiffuseLightProbeReceiverComponent.self].flatMap { receiver -> ProbeLight? in
                let group = receiver.probeGroup
                let place = group.worldMatrix.inverted ?? .identity
                return group.components[DiffuseLightProbeGroupComponent.self]?.resource
                    .light(at: place.transformPoint(world.transformPoint(mesh.bounds.center)))
            }
            let hasColors = mesh.streams.contains { $0.semantic == .color }
            var surfaces: [DrawCall] = []
            for (index, submesh) in mesh.submeshes.enumerated() {
                guard var material = Self.material(model.materials, submesh.materialIndex) else { continue }
                // The stripes show whatever the model's opacity.
                var opacity = model.materials.indices.contains(submesh.materialIndex) ? own.opacity : 1
                if let (lightmap, owner) = own.lightmap, let bake = lightmap.bake(of: entity, owner: owner, part: index) {
                    material = lightmap.lit(material, by: bake)
                }
                if let hover = own.hover { material = hover.lit(material) }
                if let debugging, debugging.visualizationMode != .none {
                    material = debugging.visualized(material, opacity: opacity)
                    opacity = 1
                }
                if !hasColors, material.shaderUniforms["sg_colored"] != nil { material.shaderUniforms["sg_colored"] = .int(0) }
                let places = instances?[partIndex: index]?.data.transforms.map { world * $0 } ?? [world]
                for (number, place) in places.enumerated() {
                    let distance = instances == nil ? distance : (place.transformPoint(mesh.bounds.center) - eye).length
                    var call = DrawCall(meshKey: key, mesh: mesh, submeshIndex: index,
                                        material: material, worldTransform: place, opacity: opacity,
                                        castsShadow: own.castsShadow)
                    if instances != nil, material.shaderUniforms["sg_instance"] != nil { call.material.shaderUniforms["sg_instance"] = .int(Int32(number)) }
                    call.clip = own.clip
                    call.glows = own.glows
                    call.probeLight = probeLight
                    if portal != nil, Self.isPortal(model.materials, submesh.materialIndex) {
                        surfaces.append(call)
                        continue
                    }
                    let draw = Draw(call: call, environment: lighting, layers: own.layers)
                    if let sorting {
                        if groups[sorting.group] == nil { groupOrder.append(sorting.group) }
                        groups[sorting.group, default: []].append((sorting.order, draw, distance))
                    } else if !material.writesToColorBuffer {
                        occluders.append(draw)
                    } else if material.isTranslucent || opacity < 1 {
                        translucent.append(([draw] + overlays(of: draw).map(\.draw), distance))
                    } else {
                        opaque.append(draw)
                        laid += overlays(of: draw)
                    }
                }
            }
            guard let portal else { return }
            if let first = surfaces.first {
                var draw = Draw(call: first, environment: lighting, layers: own.layers)
                if let target = portal.targetEntity, target.isActive {
                    draw.portal = Portal(surfaces: surfaces, world: target,
                                         clip: portal.clippingMode.planes(placed: world).map { ClipVolume(planes: $0) })
                }
                portals.append(draw)
            }
            addCrossing(portal, at: world, own)
        }

        if let root {
            visit(root, Inherited(clip: clip))
        } else {
            for anchor in scene.anchorList { visit(anchor, Inherited(lighting: sceneLighting)) }
        }
        for group in groupOrder {
            let members = groups[group] ?? []
            let distance = members.map(\.distance).max() ?? 0
            translucent.append((Self.draws(of: group, members.map { ($0.order, $0.draw) }), distance))
        }
        for runtime in scene.particleEmitters.values {
            guard let entity = runtime.entity, entity.isActive, entity.worldRoot === root else { continue }
            // Particles are in world space; they sort with the other translucent parts by their emitter.
            for (mesh, material) in runtime.meshes(view: view) {
                var call = DrawCall(meshKey: nil, mesh: mesh, submeshIndex: 0, material: material,
                                    worldTransform: .identity, opacity: 1, castsShadow: false)
                call.clip = clip
                let draw = Draw(call: call, environment: sceneLighting, layers: [.defaultLayer])
                translucent.append(([draw], (entity.worldMatrix.translation - eye).length))
            }
        }
        return occluders + opaque + laid.enumerated().sorted { ($0.element.order, $0.offset) < ($1.element.order, $1.offset) }.map(\.element.draw) + portals + translucent.sorted { $0.distance > $1.distance }.flatMap(\.draws)
    }

    /// A world's decals, the lowest first: of those in the same order, the first to be found is on top.
    private func decals(in root: Entity?) -> [(component: PhysicallyBasedDecalComponent, place: Matrix4x4)] {
        scene.performQuery(EntityQuery(where: .has(PhysicallyBasedDecalComponent.self))).filter { $0.isActive && $0.worldRoot === root }
            .enumerated().compactMap { index, entity in
                entity.components[PhysicallyBasedDecalComponent.self].map { (index, $0, entity.worldMatrix) }
            }
            .sorted { ($0.1.sortOrder, -$0.0) < ($1.1.sortOrder, -$1.0) }.map { ($0.1, $0.2) }
    }

    /// A sort group's draws: in order, with their depth before or after when the group asks.
    static func draws(of group: ModelSortGroup, _ members: [(order: Int32, draw: Draw)]) -> [Draw] {
        // Equal orders stay as they came.
        let ordered = members.enumerated().sorted { ($0.element.order, $0.offset) < ($1.element.order, $1.offset) }
            .map(\.element.draw)
        guard let pass = group.depthPass else { return ordered }
        let depths = ordered.map { draw in
            var depth = draw
            depth.call.material.writesToColorBuffer = false
            depth.call.material.writesToDepthBuffer = true
            depth.call.castsShadow = false
            return depth
        }
        switch pass {
        case .prePass: return depths + ordered
        case .postPass:
            let colors = ordered.map { draw in
                var color = draw
                color.call.material.writesToDepthBuffer = false
                return color
            }
            return colors + depths
        }
    }

    static func isPortal(_ materials: [any Material], _ index: Int) -> Bool {
        materials.indices.contains(index) && materials[index] is PortalMaterial
    }

    /// The material for a part: its index's, or stripes when there's none.
    static func material(_ materials: [any Material], _ index: Int) -> MaterialDescriptor? {
        guard materials.indices.contains(index) else { return missingMaterial }
        return (materials[index] as? any DescribedMaterial)?.descriptor ?? defaultMaterial
    }

    static let defaultMaterial = SimpleMaterial().descriptor

    /// What parts without a material draw with: RealityKit's magenta and purple stripes, unlit, eight to a metre along x
    /// and y in the model's own space, whatever its texture coordinates.
    static let missingMaterial: MaterialDescriptor = {
        var material = MaterialDescriptor(lightingModel: .unlit, diffuse: MaterialProperty(.color(SIMD4(0.815, 0, 0.718, 1))))
        material.isToneMapped = false
        material.shaderModifiers[.surface] = """
        vec3 stripe_position = (scn_node.inverseModelTransform * vec4(v_worldPosition, 1.0)).xyz;
        if (fract((stripe_position.x - stripe_position.y) * 8.0) >= 0.5) { _surface.diffuse.rgb *= 0.558; }
        """
        return material
    }()

    func encode<Buffer: FrameCommandBuffer>(target: RenderTargetDescriptor, into buffer: inout Buffer) {
        if let flatDraws {
            buffer.setCamera(CameraUniforms(viewMatrix: .identity, projectionMatrix: .identity, time: time))
            buffer.setLights(lights())
            buffer.setEnvironment(sceneLighting)
            for draw in flatDraws { buffer.draw(draw) }
            return
        }
        let camera = cameraUniforms(aspectRatio: target.aspectRatio)
        buffer.setCamera(camera)
        // All the lights at first, whichever layers they're for: a frame's shadows are drawn from them.
        let lights = layeredLights()
        buffer.setLights(lights.map(\.light))
        if let skybox = environment.background.skybox {
            buffer.drawBackground(EnvironmentLighting(map: skybox.sky))
        }
        // A frame starts with no environment.
        var state = State(lights: lights.map(\.light))
        encode(draws(camera: camera, height: Float(target.height)), lights, through: [], camera: camera,
               height: Float(target.height), &state, into: &buffer)
        for call in debugDrawCalls { buffer.draw(call) }
        updateAdaptiveResolutions(camera: camera, height: Float(target.height))
    }

    /// The lights and environment last set.
    private struct State {
        var lights: [LightInstance]
        var environment: EnvironmentLighting?
    }

    /// Records a world's draws, and, at a portal, those of the world behind it. Portals seen through portals are drawn
    /// until one would show a world that's being drawn already.
    private func encode<Buffer: FrameCommandBuffer>(_ draws: [Draw], _ lights: [LayeredLight], through worlds: [Entity],
                                                    camera: CameraUniforms, height: Float, _ state: inout State,
                                                    into buffer: inout Buffer) {
        for draw in draws {
            if let portal = draw.portal, !worlds.contains(where: { $0 === portal.world }) {
                buffer.encode(.beginPortal(portal.surfaces))
                let inner = layeredLights(in: portal.world)
                // All of them at first here too, for shadows.
                state.lights = inner.map(\.light)
                buffer.setLights(state.lights)
                encode(self.draws(of: portal.world, clippedTo: portal.clip, camera: camera, height: height, view: camera.viewMatrix),
                       inner, through: worlds + [portal.world], camera: camera, height: height, &state, into: &buffer)
                buffer.encode(.endPortal)
                continue
            }

            if draw.environment != state.environment {
                buffer.setEnvironment(draw.environment)
                state.environment = draw.environment
            }
            let drawLights = Self.lights(lights, in: draw.layers)
            if drawLights != state.lights {
                buffer.setLights(drawLights)
                state.lights = drawLights
            }
            buffer.draw(draw.call)
        }
    }

    /// Tells entities that ask how finely they're seen.
    private func updateAdaptiveResolutions(camera: CameraUniforms, height: Float) {
        for entity in scene.performQuery(EntityQuery(where: .has(AdaptiveResolutionComponent.self))) where entity.isActive {
            let distance = (entity.worldMatrix.translation - camera.position).length
            let perMeter = camera.projectionMatrix.columns.1.y * height / 2 / (camera.eye.w == 0 ? 1 : max(distance, 1e-6))
            guard var component = entity.components[AdaptiveResolutionComponent.self],
                  component.pixelsPerMeter != perMeter else { continue }
            component.pixelsPerMeter = perMeter
            entity.components.set(component)
        }
    }
}

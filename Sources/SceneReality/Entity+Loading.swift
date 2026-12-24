import Foundation
import SceneCore
import SceneGraph
import SceneFormats
import SceneUSD
#if canImport(AppKit) && !targetEnvironment(macCatalyst)
import AppKit
#elseif canImport(UIKit)
import UIKit
#endif

/// Reading files into entities, as RealityKit's `Entity(contentsOf:)` and `Entity.load`: USD (`.usdz`, `.usda`,
/// `.usdc`, `.usd`), and the other formats SceneFormats reads (glTF, Collada, `.scn`, OBJ, 3DMF, PLY, STL). `.reality`
/// files are read through Apple's RealityKit, on its platforms, by an app that links SceneRealityAppleLoading.
///
/// The file becomes an entity named after it, with an entity for each node below: a `ModelEntity` where there's a
/// mesh, with a light or camera component where there's one of those, named as the node (a USD prim's name). Its units
/// and up axis are folded into the transforms of the top entities.
///
/// A USD stage's time samples and skinning become one animation, "default subtree animation", and each glTF animation
/// one of its name, in the file entity's `availableAnimations`. They pose the file's nodes as SceneUSD and SceneFormats
/// play them, then copy the poses onto the entities: their transforms, their joints', and how much of each blend shape
/// they have, which blend as other animated values do.
extension Entity {

    /// Reads a file into an entity and the entities below it.
    public convenience init(contentsOf url: URL, withName name: String? = nil) async throws {
        self.init()
        try Self.read(url, into: self, name: name)
    }

    /// Reads a file from a bundle by name, with or without its extension: `.usdz`, then `.reality` where it can be
    /// read, then `.usda`, `.usdc` and `.usd`.
    public convenience init(named name: String, in bundle: Bundle? = nil) async throws {
        self.init()
        try Self.read(Self.url(named: name, in: bundle), into: self, name: name)
    }

    /// The deprecated synchronous loader.
    public static func load(contentsOf url: URL, withName name: String? = nil) throws -> Entity {
        let entity = Entity()
        try read(url, into: entity, name: name)
        return entity
    }

    public static func load(named name: String, in bundle: Bundle? = nil) throws -> Entity {
        let entity = Entity()
        try read(url(named: name, in: bundle), into: entity, name: name)
        return entity
    }

    /// The deprecated synchronous loader of a model: the file's first model entity, with the meshes below it joined,
    /// or an empty model entity when there are none.
    public static func loadModel(contentsOf url: URL, withName name: String? = nil) throws -> ModelEntity {
        try flattenedModel(load(contentsOf: url, withName: name))
    }

    public static func loadModel(named name: String, in bundle: Bundle? = nil) throws -> ModelEntity {
        try flattenedModel(load(named: name, in: bundle))
    }

    nonisolated static func url(named name: String, in bundle: Bundle?) throws -> URL {
        let bundle = bundle ?? .main
        let file = name as NSString
        if !file.pathExtension.isEmpty,
           let url = bundle.url(forResource: file.deletingPathExtension, withExtension: file.pathExtension) {
            return url
        }
        var extensions = ["usdz", "usda", "usdc", "usd"]
        #if canImport(ObjectiveC)
        if hasRealityFileReader { extensions.insert("reality", at: 1) }
        #endif
        for ext in extensions {
            if let url = bundle.url(forResource: name, withExtension: ext) { return url }
        }
        throw RealityKitError.resourceNotFound(name)
    }

    /// Reads a file as a SceneGraph scene, then makes entities of its nodes below the entity.
    static func read(_ url: URL, into root: Entity, name: String?) throws {
        if url.pathExtension.lowercased() == "reality" {
            #if canImport(ObjectiveC)
            if let reader = realityFileReader {
                do {
                    let own = try reader.read(url, into: root)
                    root.name = name ?? own
                } catch { throw RealityKitError.unreadable("\(url.lastPathComponent): \(error)") }
                return
            }
            #endif
            throw RealityKitError.unreadable("\(url.lastPathComponent): .reality files are read through Apple's RealityKit, by an app that links SceneRealityAppleLoading")
        }
        let loaded: SceneGraph.Scene
        do {
            switch url.pathExtension.lowercased() {
            case "usdz", "usda", "usdc", "usd":
                let base = url.deletingLastPathComponent()
                let decoder = USDSceneDecoder(resourceLoader: { uri throws(SceneFormatError) in
                    guard let reference = URL(string: uri, relativeTo: base), reference.isFileURL else {
                        throw .unsupported("Only local file resources are supported: \(uri)")
                    }
                    do { return [UInt8](try Data(contentsOf: reference)) }
                    catch { throw .malformed("Cannot read \(reference.path): \(error)", offset: nil) }
                })
                loaded = try decoder.decodeScene([UInt8](Data(contentsOf: url)))
            default:
                loaded = try SceneAssetFile(url: url).load()
            }
        } catch let error as RealityKitError {
            throw error
        } catch {
            throw RealityKitError.unreadable("\(url.lastPathComponent): \(error)")
        }
        root.name = name ?? url.deletingPathExtension().lastPathComponent
        var converter = NodeConverter()
        for system in loaded.systems {
            if let runtime = system as? USDSceneRuntime {
                for rig in runtime.takeRigs() { converter.add(FileRig(rig)) }
            } else if let runtime = system as? GLTFSceneRuntime {
                for rig in runtime.takeRigs() { converter.add(FileRig(rig)) }
            }
        }
        let rootTransform = loaded.rootNode.transform
        for node in loaded.rootNode.children {
            let entity = converter.entity(for: node)
            if rootTransform != .identity {
                entity.transformMatrix = rootTransform * entity.transformMatrix
            }
            root.addChild(entity)
        }
        let bindings = converter.converted.map { node, entity in
            FileAnimation.Binding(node: node, path: entity.indexPath(below: root),
                                  rootTransform: node.parent === loaded.rootNode ? rootTransform : nil)
        }
        let rigged = converter.rigged.map { rig, entity in FileAnimation.RigBinding(rig: rig, path: entity.indexPath(below: root)) }
        for system in loaded.systems {
            if let runtime = system as? USDSceneRuntime {
                let duration = (runtime.endTimeCode - runtime.startTimeCode) / runtime.timeCodesPerSecond
                guard duration > 0, duration.isFinite else { continue }
                runtime.loops = false
                let animation = FileAnimation(name: "default subtree animation", duration: duration, scene: loaded,
                                              bindings: bindings, rigs: rigged) { time in
                    runtime.time = time
                    try? runtime.apply(at: runtime.timeCode)
                    return runtime.timeCode
                }
                AnimationResource(name: animation.name, definition: animation).store(in: root)
            } else if let runtime = system as? GLTFSceneRuntime {
                runtime.loops = false
                for (index, (clip, length)) in zip(runtime.animationNames, runtime.animationDurations).enumerated() {
                    let animation = FileAnimation(name: clip, duration: TimeInterval(length), scene: loaded,
                                                  bindings: bindings, rigs: rigged) { time in
                        runtime.animationIndex = index
                        runtime.time = Float(time)
                        runtime.update(loaded, by: .zero)
                        return time
                    }
                    AnimationResource(name: clip, definition: animation).store(in: root)
                }
            }
        }
    }

    /// A model entity holding every mesh at or below the entity, placed as they are relative to it.
    static func flattenedModel(_ entity: Entity) -> ModelEntity {
        var parts: [(SceneCore.MeshBuffer, [any Material], Matrix4x4)] = []
        func gather(_ current: Entity) {
            if let model = current.components[ModelComponent.self] {
                parts.append((model.mesh.mesh, model.materials, current.transformMatrix(relativeTo: entity)))
            }
            current.childList.forEach(gather)
        }
        gather(entity)
        let result = ModelEntity()
        result.name = entity.name
        guard !parts.isEmpty else { return result }
        if let rigged = flattenedRig(entity) {
            result.model = rigged
            result.takePoses(from: entity)
            // The joints and blend shapes are all that still move: the rest is in one piece.
            for animation in entity.availableAnimations {
                guard var file = animation.definition as? FileAnimation else { continue }
                file.bindings = []
                file.rigs = file.rigs.map { .init(rig: $0.rig, path: []) }
                AnimationResource(name: file.name, definition: file).store(in: result)
            }
            return result
        }
        if parts.count == 1, parts[0].2 == .identity {
            result.model = ModelComponent(mesh: MeshResource(mesh: parts[0].0), materials: parts[0].1)
            return result
        }
        var materials: [any Material] = []
        var meshes: [SceneCore.MeshBuffer] = []
        for (mesh, partMaterials, matrix) in parts {
            var placed = mesh.transformed(by: matrix)
            let count = (mesh.submeshes.map(\.materialIndex).max() ?? 0) + 1
            for index in placed.submeshes.indices {
                placed.submeshes[index].materialIndex += materials.count
            }
            for index in 0..<count {
                materials.append(partMaterials.isEmpty
                                 ? SimpleMaterial()
                                 : partMaterials[min(index, partMaterials.count - 1)])
            }
            meshes.append(placed)
        }
        result.model = ModelComponent(mesh: MeshResource(mesh: .joined(meshes)), materials: materials)
        return result
    }
}

private extension Entity {

    /// Poses it as the entities its one model was made of, in the order their parts went into it.
    func takePoses(from entity: Entity) {
        var poses: [SkeletalPose] = [], weights: [Float] = [], isShaped = false
        func gather(_ current: Entity) {
            if let mesh = current.components[ModelComponent.self]?.mesh {
                poses += current.components[SkeletalPosesComponent.self].map { Array($0.poses) } ?? []
                let own = current.components[BlendShapeWeightsComponent.self]?.weightSet
                isShaped = isShaped || own != nil
                weights += (own ?? BlendShapeWeightsSet(BlendShapeWeightsMapping(meshResource: mesh).data)).flatMap(\.weights)
            }
            current.childList.forEach(gather)
        }
        gather(entity)
        if var component = components[SkeletalPosesComponent.self] {
            for pose in poses { component.poses.set(pose) }
            components.set(component)
        }
        guard isShaped, let mesh = components[ModelComponent.self]?.mesh else { return }
        var component = BlendShapeWeightsComponent(weightsMapping: BlendShapeWeightsMapping(meshResource: mesh)), start = 0
        for index in component.weightSet.indices {
            let count = component.weightSet[index].weights.count
            guard start + count <= weights.count else { return }
            component.weightSet[index].weights = BlendShapeWeights(weights[start ..< start + count])
            start += count
        }
        components.set(component)
    }

    /// The models below an entity as one that its skeletons and blend shapes still move; nil without any.
    static func flattenedRig(_ entity: Entity) -> ModelComponent? {
        var contents = MeshResource.Contents(), materials: [any Material] = [], moves = false
        func gather(_ current: Entity) {
            if let model = current.components[ModelComponent.self] {
                let place = current.transformMatrix(relativeTo: entity), isMoved = model.mesh.deformation != nil
                let hasStrokes = model.mesh.mesh.submeshes.contains { $0.primitive != .triangles && $0.primitive != .triangleStrip }
                // A mesh that nothing moves keeps its lines and points in what's drawn alone.
                let own = !isMoved && hasStrokes ? .init(model.mesh.mesh, withStrokes: true) : model.mesh.contents
                moves = moves || isMoved
                var names: [String: String] = [:]
                for var source in own.models {
                    var id = source.id, number = 1
                    while contents.models[id] != nil {
                        id = "\(source.id)[\(number)]"
                        number += 1
                    }
                    names[source.id] = id
                    source.id = id
                    source.parts = MeshPartCollection(source.parts.map { part in
                        var part = part
                        part.materialIndex += materials.count
                        return part
                    })
                    contents.models.insert(source)
                }
                for (index, instance) in own.instances.enumerated() {
                    guard let name = names[instance.model] else { continue }
                    contents.instances.insert(.init(id: "\(name)-\(index)", model: name, at: place * instance.transform))
                }
                for skeleton in own.skeletons { contents.skeletons.insert(skeleton) }
                let count = max(model.mesh.expectedMaterialCount, 1)
                materials += (0..<count).map { model.materials.isEmpty ? SimpleMaterial() : model.materials[min($0, model.materials.count - 1)] }
            }
            current.childList.forEach(gather)
        }
        gather(entity)
        guard moves, let mesh = try? MeshResource(from: contents) else { return nil }
        return ModelComponent(mesh: mesh, materials: materials)
    }
}

// MARK: - Rigs

/// A model that a file's skeletons and blend shapes move, whichever kind of file it's from.
struct FileRig {

    struct Mesh {
        let node: Node
        /// Which of the skeletons moves it, if any does.
        let skeleton: Int?
        /// The mesh as it's bound, in the skeleton's space, with streams of its joints' indices and weights.
        let mesh: SceneCore.MeshBuffer
        let shapes: [MeshDeformation.Shape]
    }

    /// The node whose entity it becomes.
    let root: Node
    let skeletons: [MeshResource.Skeleton]
    /// Where each mesh is in the root's space.
    let placements: [Matrix4x4]
    let meshes: [Mesh]
    /// Each skeleton's joints, in their parents' spaces, as its animation has them at a time.
    let joints: (Double) -> [JointTransforms]
    /// How much of each blend shape its animation has at a time, by name.
    let weights: (Double) -> [String: Float]
    /// Whether it starts as the file's nodes are posed, rather than at rest.
    let startsPosed: Bool

    init(_ rig: USDRig) {
        root = rig.root
        skeletons = rig.skeletons.map { Self.skeleton($0.path, $0.joints, $0.parents, $0.inverseBinds, $0.rest) }
        placements = rig.meshes.map { rig.placements[$0.skeleton] }
        meshes = rig.meshes.map { mesh in
            Mesh(node: mesh.node, skeleton: mesh.skeleton, mesh: mesh.mesh, shapes: mesh.shapes.map { .init(name: $0.name, offsets: $0.offsets) })
        }
        joints = { time in rig.skeletons.map { JointTransforms($0.transforms(at: time).map { Transform(matrix: $0) }) } }
        weights = { time in
            rig.skeletons.reduce(into: [:]) { weights, skeleton in weights.merge(skeleton.weights(at: time)) { first, _ in first } }
        }
        startsPosed = false
    }

    /// A glTF animation poses the file's nodes, which these are then read from.
    init(_ rig: GLTFRig) {
        root = rig.root
        let isSkinned = !rig.joints.isEmpty
        skeletons = isSkinned ? [Self.skeleton(rig.name, rig.joints, rig.parents, rig.inverseBinds, rig.rest)] : []
        placements = rig.meshes.map { _ in rig.placement }
        meshes = rig.meshes.map { mesh in
            Mesh(node: mesh.node, skeleton: isSkinned ? 0 : nil, mesh: mesh.mesh, shapes: mesh.shapes.map {
                .init(name: $0.name, offsets: $0.offsets, normals: $0.normals, tangents: $0.tangents)
            })
        }
        joints = { _ in isSkinned ? [JointTransforms(rig.transforms().map { Transform(matrix: $0) })] : [] }
        weights = { _ in rig.weights() }
        startsPosed = true
    }

    private static func skeleton(_ id: String, _ joints: [String], _ parents: [Int?], _ inverseBinds: [Matrix4x4],
                                 _ rest: [Matrix4x4]) -> MeshResource.Skeleton {
        .init(id: id, joints: joints.indices.map {
            .init(name: joints[$0], parentIndex: parents[$0], inverseBindPoseMatrix: inverseBinds[$0], restPoseTransform: Transform(matrix: rest[$0]))
        })
    }

    /// Gives each skeleton's joints and each part's blend shapes on an entity made of it, at a time.
    @MainActor
    func pose(_ target: Entity, at time: Double, joints setJoints: (JointTransforms, String) -> Void,
              shapes setShapes: (BlendShapeWeights, Int) -> Void) {
        for (skeleton, joints) in zip(skeletons, joints(time)) { setJoints(joints, skeleton.id) }
        let shapes = weights(time)
        guard !shapes.isEmpty, let mesh = target.components[ModelComponent.self]?.mesh else { return }
        for (index, names) in BlendShapeWeightsMapping(meshResource: mesh).data.map(\.weightNames).enumerated() {
            setShapes(BlendShapeWeights(names.map { shapes[$0] ?? 0 }), index)
        }
    }
}

// MARK: - Nodes to entities

/// Makes entities of SceneGraph nodes, sharing a mesh resource and materials between nodes that share a geometry.
@MainActor
struct NodeConverter {

    private var meshes: [ObjectIdentifier: (MeshResource, [any Material])] = [:]

    /// Each node converted, with its entity.
    private(set) var converted: [(Node, Entity)] = []

    /// The rigs given to it, by their roots, and the entity each became.
    private var rigs: [ObjectIdentifier: FileRig] = [:]
    private(set) var rigged: [(FileRig, Entity)] = []
    /// The nodes whose meshes are their rig's to draw.
    private var skinned: Set<ObjectIdentifier> = []

    mutating func add(_ rig: FileRig) {
        rigs[ObjectIdentifier(rig.root)] = rig
        skinned.formUnion(rig.meshes.map { ObjectIdentifier($0.node) })
    }

    /// A rig's meshes in one, each a model placed by its skeleton, as RealityKit has them.
    private mutating func model(for rig: FileRig) -> ModelComponent? {
        var contents = MeshResource.Contents(), materials: [any Material] = [], known: [MaterialDescriptor] = []
        for skeleton in rig.skeletons { contents.skeletons.insert(skeleton) }
        for (source, place) in zip(rig.meshes, rig.placements) where !source.node.isHidden {
            guard let geometry = source.node.geometry else { continue }
            let list = geometry.materials
            let places = (0 ..< max(source.mesh.submeshes.map { $0.materialIndex + 1 }.max() ?? 1, 1)).map { index -> Int in
                // One of each, however many meshes use it.
                let descriptor = list.isEmpty ? .default : list[index % list.count].descriptor
                if let place = known.firstIndex(of: descriptor) { return place }
                known.append(descriptor)
                materials.append(Self.material(descriptor))
                return materials.count - 1
            }
            let name = source.node.name ?? "Mesh"
            var id = name, number = 1
            while contents.models[id] != nil {
                id = "\(name)[\(number)]"
                number += 1
            }
            let joints = source.mesh.stream(.jointIndices), weights = source.mesh.stream(.jointWeights)
            let parts = MeshResource.Contents.parts(of: source.mesh, name: name, withStrokes: true) { part, vertices in
                part.materialIndex = places[min(part.materialIndex, places.count - 1)]
                for shape in source.shapes where shape.offsets.count == source.mesh.vertexCount {
                    part[MeshBuffers.blendShapeOffsets(named: shape.name)] = MeshBuffer(vertices.map { shape.offsets[$0] })
                    if let turns = shape.normals {
                        part[MeshBuffers.blendShapeNormals(named: shape.name)] = MeshBuffer(vertices.map { turns[$0] })
                    }
                    if let turns = shape.tangents {
                        part[MeshBuffers.blendShapeTangents(named: shape.name)] = MeshBuffer(vertices.map { turns[$0] })
                    }
                }
                guard let skeleton = source.skeleton, let joints, let weights else { return }
                let width = joints.componentCount
                part.skeletonID = rig.skeletons[skeleton].id
                part.jointInfluences = .init(influences: MeshBuffer(vertices.flatMap { vertex in
                    (vertex * width ..< (vertex + 1) * width).map { MeshJointInfluence(jointIndex: Int(joints.data[$0]), weight: weights.data[$0]) }
                }), influencesPerVertex: width)
            }
            contents.models.insert(.init(id: id, parts: parts))
            contents.instances.insert(.init(id: "\(id)-0", model: id, at: place))
        }
        return (try? MeshResource(from: contents)).map { ModelComponent(mesh: $0, materials: materials) }
    }

    mutating func entity(for node: Node) -> Entity {
        let rig = rigs[ObjectIdentifier(node)], geometry = skinned.contains(ObjectIdentifier(node)) ? nil : node.geometry
        let entity: Entity = geometry == nil && rig == nil ? Entity() : ModelEntity()
        converted.append((node, entity))
        entity.name = node.name ?? ""
        entity.transform = Self.transform(of: node)
        entity.isEnabled = !node.isHidden
        if let geometry {
            let (mesh, materials) = model(for: geometry)
            entity.components.set(ModelComponent(mesh: mesh, materials: materials))
        }
        if let rig, let model = model(for: rig) {
            entity.components.set(model)
            entity.addPoses(for: model.mesh)
            if rig.startsPosed {
                rig.pose(entity, at: 0, joints: { _ = entity.setAnimatedValue($0, .joints(pose: $1)) },
                         shapes: { _ = entity.setAnimatedValue($0, .blendShapes(.index($1))) })
            }
            rigged.append((rig, entity))
        }
        if let light = node.light {
            Self.lightComponent(light.descriptor).map { entity.components.set($0) }
        }
        if let camera = node.camera {
            let lens = camera.descriptor
            entity.components.set(PerspectiveCameraComponent(near: lens.zNear, far: lens.zFar,
                                                             fieldOfViewInDegrees: lens.fieldOfView))
        }
        if node.opacity < 1 {
            entity.components.set(OpacityComponent(opacity: node.opacity))
        }
        for child in node.children {
            entity.addChild(self.entity(for: child))
        }
        return entity
    }

    /// A node's transform, as an entity's.
    static func transform(of node: Node) -> Transform {
        let local = node.localTransform
        return local.pivot == nil ? local.transform : Transform(matrix: local.matrix)
    }

    mutating func model(for geometry: Geometry) -> (MeshResource, [any Material]) {
        let key = ObjectIdentifier(geometry)
        if let made = meshes[key] { return made }
        let mesh = MeshResource(mesh: geometry.mesh)
        let list = geometry.materials
        let count = mesh.expectedMaterialCount
        let materials: [any Material] = list.isEmpty
            ? []
            : (0..<count).map { Self.material(list[$0 % list.count].descriptor) }
        meshes[key] = (mesh, materials)
        return (mesh, materials)
    }

    /// A RealityKit material for a descriptor: unlit for an unlit one, else physically based, its colours, scalars and
    /// textures carried over.
    static func material(_ descriptor: MaterialDescriptor) -> any Material {
        let baseColor = PhysicallyBasedMaterial.BaseColor(
            tint: RealityColor.make(linear: descriptor.diffuse.color ?? descriptor.diffuseFactor),
            texture: texture(descriptor.diffuse)
        )
        let culling: MaterialFaceCulling = descriptor.isDoubleSided ? .none : descriptor.cullMode == .front ? .front : .back
        var blending = MaterialBlending.opaque
        var threshold: Float?
        switch descriptor.alphaMode {
        case .blend: blending = .transparent(opacity: .init(scale: descriptor.transparency))
        case .mask(let cutoff): threshold = cutoff
        case .opaque: break
        case .legacy:
            if descriptor.transparency < 1 || (descriptor.diffuse.color?.w ?? 1) < 1 {
                blending = .transparent(opacity: .init(scale: descriptor.transparency))
            }
        }
        if descriptor.lightingModel == .unlit {
            var material = UnlitMaterial()
            material.color = baseColor
            material.blending = blending
            material.opacityThreshold = threshold
            material.faceCulling = culling
            return material
        }
        var material = PhysicallyBasedMaterial()
        material.baseColor = baseColor
        material.metallic = PhysicallyBasedMaterial.Metallic(
            scale: scalar(descriptor.metalness, factor: descriptor.metalnessFactor, otherwise: 0),
            texture: texture(descriptor.metalness))
        material.roughness = PhysicallyBasedMaterial.Roughness(
            scale: scalar(descriptor.roughness, factor: descriptor.roughnessFactor, otherwise: 0.5),
            texture: texture(descriptor.roughness))
        if let texture = texture(descriptor.emission) {
            material.emissiveColor = .init(color: RealityColor.make(linear: SIMD4(descriptor.emissionFactor, 1)), texture: texture)
        } else if let color = descriptor.emission.color, color.xyz != .zero {
            material.emissiveColor = .init(color: RealityColor.make(linear: color))
        }
        material.normal = .init(texture: texture(descriptor.normal))
        material.ambientOcclusion = .init(texture: texture(descriptor.ambientOcclusion))
        material.blending = blending
        material.opacityThreshold = threshold
        material.faceCulling = culling
        return material
    }

    private static func scalar(_ property: MaterialProperty, factor: Float, otherwise: Float) -> Float {
        switch property.contents {
        case .scalar(let value): value
        case .texture: factor
        default: otherwise
        }
    }

    private static func texture(_ property: MaterialProperty) -> MaterialParameters.Texture? {
        guard case .texture(let source) = property.contents else { return nil }
        let image: ImageBuffer?
        if case .image(let buffer) = source { image = buffer } else { image = TextureImageLoader.load(source) }
        return image.map {
            var texture = MaterialParameters.Texture(TextureResource(image: $0, semantic: nil),
                                                     sampler: .init(property.sampler))
            texture.uvIndex = property.mappingChannel
            return texture
        }
    }

    /// The RealityKit light for a descriptor: ambient lights have none.
    static func lightComponent(_ light: LightDescriptor) -> (any Component)? {
        let color = RealityColor.make(linear: SIMD4(light.color, 1))
        // swift-scene's intensity back to lux, or to lumens through candela, as `DirectionalLightComponent` and
        // `PointLightComponent` take it.
        let physical = light.intensity / 1000 * realityLightUnit
        switch light.kind {
        case .ambient:
            return nil
        case .directional:
            return DirectionalLightComponent(color: color, intensity: physical)
        case .omni:
            return PointLightComponent(color: color, intensity: physical * 4 * .pi,
                                       attenuationRadius: light.attenuationEndDistance > 0 ? light.attenuationEndDistance : 10)
        case .spot:
            return SpotLightComponent(color: color, intensity: physical * .pi,
                                      innerAngleInDegrees: light.spotInnerAngle,
                                      outerAngleInDegrees: light.spotOuterAngle,
                                      attenuationRadius: light.attenuationEndDistance > 0 ? light.attenuationEndDistance : 10)
        }
    }
}

// MARK: - File animations

/// An animation read from a file, as the definition of an `AnimationResource`: it poses the file's SceneGraph nodes,
/// then copies their poses onto the entities made of them, found by their places below the entity it plays on.
struct FileAnimation: PlayableAnimation {

    struct Binding {
        let node: Node
        /// The entity's child indices from the file's entity.
        let path: [Int]
        /// The file's units and up axis, for the top nodes, whose entities have them folded in.
        let rootTransform: Matrix4x4?
    }

    struct RigBinding {
        let rig: FileRig
        /// The child indices of the entity it became.
        let path: [Int]
    }

    var name: String
    var blendLayer: Int32 = 0
    var fillMode: AnimationFillMode = []
    var bindTarget: BindTarget = .implied
    var trimStart: TimeInterval?
    var trimEnd: TimeInterval?
    var trimDuration: TimeInterval?
    var offset: TimeInterval = 0
    var delay: TimeInterval = 0
    var speed: Float = 1
    var repeatMode: AnimationRepeatMode = .none
    var duration: TimeInterval

    /// Keeps the file's scene, and with it the nodes the runtime poses.
    let scene: SceneGraph.Scene
    var bindings: [Binding]
    var rigs: [RigBinding]
    /// Poses the nodes at a time, giving the time their rigs take theirs at.
    let pose: (TimeInterval) -> Double

    init(name: String, duration: TimeInterval, scene: SceneGraph.Scene, bindings: [Binding], rigs: [RigBinding] = [],
         pose: @escaping (TimeInterval) -> Double) {
        self.name = name
        self.duration = duration
        self.scene = scene
        self.bindings = bindings
        self.rigs = rigs
        self.pose = pose
    }

    @MainActor
    func makeSampler(on entity: Entity) -> AnimationSampler? {
        let targets = bindings.compactMap { binding in entity.entity(atIndexPath: binding.path).map { (binding, $0) } }
        let rigs = rigs.compactMap { binding in entity.entity(atIndexPath: binding.path).map { (binding.rig, $0) } }
        guard !targets.isEmpty || !rigs.isEmpty else { return nil }
        let pose = pose
        // The mesh revision each entity last drew, and the mesh resource it was given of its own once its mesh
        // changed, so that entities sharing a mesh don't deform each other.
        var revisions: [ObjectIdentifier: UInt64] = [:]
        var ownMeshes: [ObjectIdentifier: MeshResource] = [:]
        return { time, _, output in
            let code = pose(time)
            for (rig, target) in rigs {
                rig.pose(target, at: code, joints: { output.write($0, to: .joints(pose: $1), on: target) },
                         shapes: { output.write($0, to: .blendShapes(.index($1)), on: target) })
            }
            for (binding, target) in targets {
                var transform = NodeConverter.transform(of: binding.node)
                if let root = binding.rootTransform { transform = Transform(matrix: root * transform.matrix) }
                output.write(transform, to: .transform, on: target)
                // A deformed mesh can't mix with another: the animation with the most weight shows its own.
                guard output.isDominant, let geometry = binding.node.geometry, var model = target.components[ModelComponent.self] else {
                    continue
                }
                let key = ObjectIdentifier(target)
                let revision = geometry.key.revision
                guard revisions[key] != revision else { continue }
                revisions[key] = revision
                if let own = ownMeshes[key] {
                    own.replace(with: geometry.mesh)
                } else {
                    let own = MeshResource(mesh: geometry.mesh)
                    ownMeshes[key] = own
                    model.mesh = own
                    target.components.set(model)
                }
            }
        }
    }
}

extension Entity {

    /// Its children's indices from an ancestor down to it.
    func indexPath(below ancestor: Entity) -> [Int] {
        var path: [Int] = []
        var current = self
        while current !== ancestor, let parent = current.parent {
            path.insert(parent.childList.firstIndex { $0 === current } ?? 0, at: 0)
            current = parent
        }
        return path
    }

    /// The entity at children's indices below it.
    func entity(atIndexPath path: [Int]) -> Entity? {
        var current = self
        for index in path {
            guard current.childList.indices.contains(index) else { return nil }
            current = current.childList[index]
        }
        return current
    }
}

extension RealityColor {

    /// The colour of a linear red, green, blue and alpha.
    static func make(linear rgba: SIMD4<Float>) -> RealityColor {
        func srgb(_ value: Float) -> Float {
            let v = max(value, 0)
            return v <= 0.0031308 ? v * 12.92 : Float(1.055 * pow(Double(v), 1 / 2.4) - 0.055)
        }
        let c = SIMD4(srgb(rgba.x), srgb(rgba.y), srgb(rgba.z), rgba.w)
        #if canImport(AppKit) && !targetEnvironment(macCatalyst)
        return NSColor(srgbRed: CGFloat(c.x), green: CGFloat(c.y), blue: CGFloat(c.z), alpha: CGFloat(c.w))
        #elseif canImport(UIKit)
        return UIColor(red: CGFloat(c.x), green: CGFloat(c.y), blue: CGFloat(c.z), alpha: CGFloat(c.w))
        #else
        return RealityColor(red: c.x, green: c.y, blue: c.z, alpha: c.w)
        #endif
    }
}

extension SceneCore.MeshBuffer {

    /// The mesh with its positions moved and its normals turned by a matrix.
    func transformed(by matrix: Matrix4x4) -> SceneCore.MeshBuffer {
        let normalMatrix = (matrix.inverted ?? .identity).transpose
        let streams = streams.map { stream -> VertexStream in
            guard stream.componentCount == 3 else { return stream }
            switch stream.semantic {
            case .position:
                let moved = (0..<stream.vertexCount).map { i -> SIMD3<Float> in
                    let v = stream[i]
                    return matrix.transformPoint(SIMD3(v[v.startIndex], v[v.startIndex + 1], v[v.startIndex + 2]))
                }
                return VertexStream(semantic: .position, vectors: moved)
            case .normal, .tangent, .bitangent:
                let matrixFor = stream.semantic == .normal ? normalMatrix : matrix
                let turned = (0..<stream.vertexCount).map { i -> SIMD3<Float> in
                    let v = stream[i]
                    return matrixFor.transformDirection(SIMD3(v[v.startIndex], v[v.startIndex + 1], v[v.startIndex + 2])).normalized
                }
                return VertexStream(semantic: stream.semantic, vectors: turned)
            default:
                return stream
            }
        }
        return SceneCore.MeshBuffer(vertexCount: vertexCount, streams: streams, indices: indices, submeshes: submeshes)
    }

    /// Meshes one after another: the streams every mesh has, and each mesh's submeshes.
    static func joined(_ meshes: [SceneCore.MeshBuffer]) -> SceneCore.MeshBuffer {
        guard let first = meshes.first else { return .empty }
        let semantics = first.streams.map(\.semantic).filter { semantic in
            meshes.allSatisfy { $0.stream(semantic)?.componentCount == first.stream(semantic)?.componentCount }
        }
        var data: [VertexSemantic: [Float]] = [:]
        var indices: [Int] = []
        var submeshes: [Submesh] = []
        var base = 0
        for mesh in meshes {
            for semantic in semantics { data[semantic, default: []] += mesh.stream(semantic)!.data }
            for submesh in mesh.submeshes {
                let start = indices.count
                for position in submesh.range { indices.append(base + mesh.vertex(at: position)) }
                submeshes.append(Submesh(primitive: submesh.primitive, range: start..<indices.count,
                                         materialIndex: submesh.materialIndex, name: submesh.name))
            }
            base += mesh.vertexCount
        }
        let streams = semantics.map { semantic in
            VertexStream(semantic: semantic, componentCount: first.stream(semantic)!.componentCount, data: data[semantic]!)
        }
        return SceneCore.MeshBuffer(vertexCount: base, streams: streams, indices: IndexBuffer(indices), submeshes: submeshes)
    }
}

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
/// `.usdc`, `.usd`), and the other formats SceneFormats reads (glTF, Collada, `.scn`, OBJ, 3DMF, PLY, STL).
///
/// The file becomes an entity named after it, with an entity for each node below: a `ModelEntity` where there's a
/// mesh, with a light or camera component where there's one of those, named as the node (a USD prim's name). Its units
/// and up axis are folded into the transforms of the top entities.
///
/// A USD stage's time samples and skinning become one animation, "default subtree animation", and each glTF animation
/// one of its name, in the file entity's `availableAnimations`. They pose the file's nodes as SceneUSD and SceneFormats
/// play them, then copy the poses onto the entities: their transforms, and their meshes where skinning or blend shapes
/// change them.
extension Entity {

    /// Reads a file into an entity and the entities below it.
    public convenience init(contentsOf url: URL, withName name: String? = nil) async throws {
        self.init()
        try Self.read(url, into: self, name: name)
    }

    /// Reads a file from a bundle by name, with or without its extension: `.usdz`, then `.reality` isn't read, then
    /// `.usda`, `.usdc` and `.usd`.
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

    static func url(named name: String, in bundle: Bundle?) throws -> URL {
        let bundle = bundle ?? .main
        let file = name as NSString
        if !file.pathExtension.isEmpty,
           let url = bundle.url(forResource: file.deletingPathExtension, withExtension: file.pathExtension) {
            return url
        }
        for ext in ["usdz", "usda", "usdc", "usd"] {
            if let url = bundle.url(forResource: name, withExtension: ext) { return url }
        }
        throw RealityKitError.resourceNotFound(name)
    }

    /// Reads a file as a SceneGraph scene, then makes entities of its nodes below the entity.
    static func read(_ url: URL, into root: Entity, name: String?) throws {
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
        for system in loaded.systems {
            if let runtime = system as? USDSceneRuntime {
                let duration = (runtime.endTimeCode - runtime.startTimeCode) / runtime.timeCodesPerSecond
                guard duration > 0, duration.isFinite else { continue }
                runtime.loops = false
                let animation = FileAnimation(name: "default subtree animation", duration: duration, scene: loaded,
                                              bindings: bindings) { time in
                    runtime.time = time
                    try? runtime.apply(at: runtime.timeCode)
                }
                AnimationResource(name: animation.name, definition: animation).store(in: root)
            } else if let runtime = system as? GLTFSceneRuntime {
                runtime.loops = false
                for (index, (clip, length)) in zip(runtime.animationNames, runtime.animationDurations).enumerated() {
                    let animation = FileAnimation(name: clip, duration: TimeInterval(length), scene: loaded,
                                                  bindings: bindings) { time in
                        runtime.animationIndex = index
                        runtime.time = Float(time)
                        runtime.update(loaded, by: .zero)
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

// MARK: - Nodes to entities

/// Makes entities of SceneGraph nodes, sharing a mesh resource and materials between nodes that share a geometry.
@MainActor
struct NodeConverter {

    private var meshes: [ObjectIdentifier: (MeshResource, [any Material])] = [:]

    /// Each node converted, with its entity.
    private(set) var converted: [(Node, Entity)] = []

    mutating func entity(for node: Node) -> Entity {
        let entity: Entity = node.geometry == nil ? Entity() : ModelEntity()
        converted.append((node, entity))
        entity.name = node.name ?? ""
        entity.transform = Self.transform(of: node)
        entity.isEnabled = !node.isHidden
        if let geometry = node.geometry {
            let (mesh, materials) = model(for: geometry)
            entity.components.set(ModelComponent(mesh: mesh, materials: materials))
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

    private mutating func model(for geometry: Geometry) -> (MeshResource, [any Material]) {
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
        case .blend: blending = .transparent(opacity: descriptor.transparency)
        case .mask(let cutoff): threshold = cutoff
        case .opaque: break
        case .legacy:
            if descriptor.transparency < 1 || (descriptor.diffuse.color?.w ?? 1) < 1 {
                blending = .transparent(opacity: descriptor.transparency)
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
        return image.map { MaterialParameters.Texture(TextureResource(image: $0, semantic: nil)) }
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
            return SpotLightComponent(color: color, intensity: physical * 4 * .pi,
                                      innerAngleInDegrees: light.spotInnerAngle / 2,
                                      outerAngleInDegrees: light.spotOuterAngle / 2,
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
    let bindings: [Binding]
    let pose: (TimeInterval) -> Void

    init(name: String, duration: TimeInterval, scene: SceneGraph.Scene, bindings: [Binding],
         pose: @escaping (TimeInterval) -> Void) {
        self.name = name
        self.duration = duration
        self.scene = scene
        self.bindings = bindings
        self.pose = pose
    }

    @MainActor
    func makeSampler(on entity: Entity) -> AnimationSampler? {
        let targets = bindings.compactMap { binding in entity.entity(atIndexPath: binding.path).map { (binding, $0) } }
        guard !targets.isEmpty else { return nil }
        let pose = pose
        // The mesh revision each entity last drew, and the mesh resource it was given of its own once its mesh
        // changed, so that entities sharing a mesh don't deform each other.
        var revisions: [ObjectIdentifier: UInt64] = [:]
        var ownMeshes: [ObjectIdentifier: MeshResource] = [:]
        return { time, _, output in
            pose(time)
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
        let normalMatrix = (matrix.inverse ?? .identity).transpose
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

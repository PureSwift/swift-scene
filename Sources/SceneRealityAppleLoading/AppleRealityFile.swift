// Reads `.reality` files with Apple's RealityKit, whose format isn't published, and copies what they hold into
// SceneReality's entities. Empty but on its platforms, by name: the package's own `RealityKit` module isn't built on
// Apple platforms, so here that name is Apple's.
#if os(macOS) || os(iOS) || os(visionOS)
import Foundation
import Metal
import RealityKit
import SceneCore
import SceneReality
import SceneRealityPhysics

/// A `.reality` file read through Apple's RealityKit. An app that links this module needn't use it: `Entity.load` and
/// `Entity(contentsOf:)` read `.reality` files by it.
@available(macOS 15, iOS 18, macCatalyst 18, visionOS 2, *)
@MainActor
public struct AppleRealityFile {

    /// The file's entity, with those below it.
    public let entity: SceneReality.Entity
    /// What couldn't be copied, each with the entity it's on: RealityKit gives no way to read shader graphs, audio or
    /// environments back.
    public let uncopied: [String]

    public init(contentsOf url: URL) throws {
        let source = try RealityKit.Entity.load(contentsOf: url)
        var copier = AppleEntityCopier()
        entity = copier.copy(source)
        uncopied = copier.uncopied
    }
}

/// What `Entity.load` finds by name.
@available(macOS 15, iOS 18, macCatalyst 18, visionOS 2, *)
@MainActor
@objc(SceneRealityAppleFileReader)
final class AppleFileReader: NSObject, RealityFileReader {

    override required init() { super.init() }

    func read(_ url: URL, into entity: SceneReality.Entity) throws -> String {
        let source = try RealityKit.Entity.load(contentsOf: url)
        var copier = AppleEntityCopier()
        copier.copy(source, into: entity)
        for part in copier.uncopied { NSLog("%@", "\(url.lastPathComponent): not copied from Apple's RealityKit: \(part)") }
        return source.name
    }
}

/// Copies Apple's entities, sharing what they share.
@available(macOS 15, iOS 18, macCatalyst 18, visionOS 2, *)
@MainActor
struct AppleEntityCopier {

    private(set) var uncopied: [String] = []
    private var meshes: [ObjectIdentifier: SceneReality.MeshResource] = [:]
    private var textures: [ObjectIdentifier: SceneReality.TextureResource] = [:]
    private var shapes: [ObjectIdentifier: SceneRealityPhysics.ShapeResource] = [:]
    lazy var prober = AppleShapeProber()

    /// The name of the entity being copied.
    var place = ""

    mutating func miss(_ what: String) { uncopied.append("\(place.isEmpty ? "an entity" : place): \(what)") }

    mutating func copy(_ source: RealityKit.Entity) -> SceneReality.Entity {
        let entity: SceneReality.Entity = switch source {
        case is RealityKit.AnchorEntity: SceneReality.AnchorEntity()
        case is RealityKit.DirectionalLight: SceneReality.DirectionalLight()
        case is RealityKit.PointLight: SceneReality.PointLight()
        case is RealityKit.SpotLight: SceneReality.SpotLight()
        case is RealityKit.PerspectiveCamera: SceneReality.PerspectiveCamera()
        case is RealityKit.ModelEntity: SceneReality.ModelEntity()
        default: source.components.has(RealityKit.ModelComponent.self) ? SceneReality.ModelEntity() : SceneReality.Entity()
        }
        copy(source, into: entity)
        return entity
    }

    mutating func copy(_ source: RealityKit.Entity, into entity: SceneReality.Entity) {
        place = source.name
        entity.name = source.name
        entity.isEnabled = source.isEnabled
        entity.transform = Self.transform(source.transform)
        copyDrawing(source, to: entity)
        copyLights(source, to: entity)
        copyPhysics(source, to: entity)
        copyRest(source, to: entity)
        copyAnimations(source, to: entity)
        for component in source.components where !Self.isCopied(component) { miss("\(type(of: component))") }
        for child in source.children { entity.addChild(copy(child)) }
    }

    /// Those copied below, and what RealityKit keeps for itself.
    private static func isCopied(_ component: any RealityKit.Component) -> Bool {
        switch component {
        case is RealityKit.Transform, is RealityKit.SynchronizationComponent, is RealityKit.ModelComponent,
             is RealityKit.DirectionalLightComponent, is RealityKit.DirectionalLightComponent.Shadow, is RealityKit.PointLightComponent,
             is RealityKit.SpotLightComponent, is RealityKit.SpotLightComponent.Shadow, is RealityKit.PerspectiveCameraComponent,
             is RealityKit.OrthographicCameraComponent, is RealityKit.CollisionComponent, is RealityKit.PhysicsBodyComponent,
             is RealityKit.PhysicsMotionComponent, is RealityKit.PhysicsSimulationComponent, is RealityKit.CharacterControllerComponent,
             is RealityKit.OpacityComponent, is RealityKit.GroundingShadowComponent, is RealityKit.InputTargetComponent,
             is RealityKit.BillboardComponent, is RealityKit.AccessibilityComponent, is RealityKit.ParticleEmitterComponent,
             is RealityKit.AnimationLibraryComponent, is RealityKit.SkeletalPosesComponent, is RealityKit.BlendShapeWeightsComponent:
            true
        case let anchoring as RealityKit.AnchoringComponent: anchor(anchoring.target) != nil
        // What entities keep of their animations and characters, with nothing to read.
        default: ["AnimationComponent", "CharacterControllerStateComponent", "MeshDeformerComponent"].contains("\(type(of: component))")
        }
    }

    static func transform(_ value: RealityKit.Transform) -> SceneReality.Transform {
        SceneReality.Transform(scale: value.scale, rotation: value.rotation, translation: value.translation)
    }

    /// A value of one's type as the other's, both of which code the same cases alike.
    static func mirrored<From: Encodable, To: Decodable>(_ value: From, as type: To.Type = To.self) -> To? {
        try? JSONDecoder().decode(To.self, from: JSONEncoder().encode(value))
    }

    // MARK: Models

    private mutating func copyDrawing(_ source: RealityKit.Entity, to entity: SceneReality.Entity) {
        guard let model = source.components[RealityKit.ModelComponent.self] else { return }
        guard let mesh = mesh(model.mesh) else { return miss("a mesh") }
        var copy = SceneReality.ModelComponent(mesh: mesh, materials: model.materials.map { material($0) })
        copy.boundsMargin = model.boundsMargin
        entity.components.set(copy)
        #if canImport(ComputeGraph) // An SDK from macOS 27 on: older ones don't have what's new in it.
        if #available(macOS 27, iOS 27, macCatalyst 27, visionOS 27, *) { copyDeformers(source, to: entity) }
        #endif
        if let poses = source.components[RealityKit.SkeletalPosesComponent.self] {
            entity.components.set(SceneReality.SkeletalPosesComponent(poses: poses.poses.map { pose in
                SceneReality.SkeletalPose(id: pose.id, joints: zip(pose.jointNames, pose.jointTransforms).map { ($0, Self.transform($1)) })
            }))
        }
        if let shaped = source.components[RealityKit.BlendShapeWeightsComponent.self] {
            var own = SceneReality.BlendShapeWeightsComponent(weightsMapping: SceneReality.BlendShapeWeightsMapping(meshResource: mesh))
            for (index, data) in zip(own.weightSet.indices, shaped.weightSet) where own.weightSet[index].weights.count == data.weights.count {
                own.weightSet[index].weights = SceneReality.BlendShapeWeights(Array(data.weights))
            }
            entity.components.set(own)
        }
    }

    #if canImport(ComputeGraph)
    @available(macOS 27, iOS 27, macCatalyst 27, visionOS 27, *)
    private mutating func copyDeformers(_ source: RealityKit.Entity, to entity: SceneReality.Entity) {
        guard let component = source.components[RealityKit.MeshDeformerComponent.self] else { return }
        var stacks: [SceneReality.MeshDeformationStack] = []
        for stack in component.deformations {
            var deformers: [any SceneReality.MeshDeformer] = [], targets: [SceneReality.MeshScope] = []
            for deformer in stack.deformers {
                switch deformer {
                case let skinning as RealityKit.SkinningDeformer:
                    deformers.append(SceneReality.SkinningDeformer(skinsTangentFrame: skinning.skinsTangentFrame))
                case is RealityKit.BlendShapeDeformer: deformers.append(SceneReality.BlendShapeDeformer())
                case is RealityKit.RenormalizingDeformer: deformers.append(SceneReality.RenormalizingDeformer())
                case is RealityKit.SubdivisionSurfaceDeformer: deformers.append(SceneReality.SubdivisionSurfaceDeformer())
                case is RealityKit.BoundingBoxCalculator: deformers.append(SceneReality.BoundingBoxCalculator())
                default: miss("a mesh deformer, \(type(of: deformer))")
                }
            }
            for target in stack.targets {
                if let scope = target.isAll ? .all : Self.mirrored(target, as: SceneReality.MeshScope.self) { targets.append(scope) }
                else { miss("which part a mesh deformer is for, \(target)") }
            }
            if !deformers.isEmpty, !targets.isEmpty { stacks.append(.init(deformers: deformers, targets: targets)) }
        }
        if !stacks.isEmpty, let made = try? SceneReality.MeshDeformerComponent(from: stacks) { entity.components.set(made) }
    }
    #endif

    private mutating func mesh(_ source: RealityKit.MeshResource) -> SceneReality.MeshResource? {
        if let known = meshes[ObjectIdentifier(source)] { return known }
        let from = source.contents
        var contents = SceneReality.MeshResource.Contents()
        for skeleton in from.skeletons {
            contents.skeletons.insert(.init(id: skeleton.id, joints: skeleton.joints.map {
                .init(name: $0.name, parentIndex: $0.parentIndex, inverseBindPoseMatrix: $0.inverseBindPoseMatrix,
                      restPoseTransform: Self.transform($0.restPoseTransform))
            }))
        }
        for model in from.models { contents.models.insert(.init(id: model.id, parts: model.parts.map { part($0) })) }
        for instance in from.instances { contents.instances.insert(.init(id: instance.id, model: instance.model, at: instance.transform)) }
        guard !contents.models.isEmpty, let made = try? SceneReality.MeshResource(from: contents) else { return nil }
        meshes[ObjectIdentifier(source)] = made
        return made
    }

    private mutating func part(_ source: RealityKit.MeshResource.Part) -> SceneReality.MeshResource.Part {
        var part = SceneReality.MeshResource.Part(id: source.id, materialIndex: source.materialIndex)
        let count = source.positions.count
        part.positions = .init(source.positions.elements)
        part.triangleIndices = source.triangleIndices.map { .init($0.elements) }
        /// A value for each vertex, or none: another rate has none of its own here.
        func perVertex<T>(_ buffer: RealityKit.MeshBuffer<T>?) -> [T]? { buffer.flatMap { $0.count == count ? $0.elements : nil } }
        part.normals = perVertex(source.normals).map { .init($0) }
        part.tangents = perVertex(source.tangents).map { .init($0) }
        part.bitangents = perVertex(source.bitangents).map { .init($0) }
        var sets: [(RealityKit.MeshBuffers.Semantic<SIMD2<Float>>, SceneReality.MeshBuffers.Semantic<SIMD2<Float>>)] = [
            (RealityKit.MeshBuffers.textureCoordinates, SceneReality.MeshBuffers.textureCoordinates),
        ]
        #if canImport(ComputeGraph)
        if #available(macOS 27, iOS 27, macCatalyst 27, visionOS 27, *) {
            sets += [
                (RealityKit.MeshBuffers.textureCoordinates1, SceneReality.MeshBuffers.textureCoordinates1),
                (RealityKit.MeshBuffers.textureCoordinates2, SceneReality.MeshBuffers.textureCoordinates2),
                (RealityKit.MeshBuffers.textureCoordinates3, SceneReality.MeshBuffers.textureCoordinates3),
                (RealityKit.MeshBuffers.textureCoordinates4, SceneReality.MeshBuffers.textureCoordinates4),
                (RealityKit.MeshBuffers.textureCoordinates5, SceneReality.MeshBuffers.textureCoordinates5),
                (RealityKit.MeshBuffers.textureCoordinates6, SceneReality.MeshBuffers.textureCoordinates6),
                (RealityKit.MeshBuffers.textureCoordinates7, SceneReality.MeshBuffers.textureCoordinates7),
            ]
        }
        #endif
        for (theirs, ours) in sets { part[ours] = perVertex(source[theirs]).map { .init($0) } }
        for name in source.blendShapeNames {
            part.setBlendShapeOffsets(named: name, buffer: perVertex(source.blendShapeOffsets(named: name)).map { .init($0) })
        }
        if let influences = source.jointInfluences?.influences.elements, count > 0, influences.count % count == 0 {
            part.skeletonID = source.skeletonID
            part.jointInfluences = .init(influences: .init(influences.map { .init(jointIndex: $0.jointIndex, weight: $0.weight) }),
                                         influencesPerVertex: influences.count / count)
        }
        return part
    }

    // MARK: Textures

    mutating func texture(_ source: RealityKit.MaterialParameters.Texture?) -> SceneReality.MaterialParameters.Texture? {
        guard let source, let resource = texture(source.resource) else { return nil }
        var texture = SceneReality.MaterialParameters.Texture(resource, sampler: source.sampler.access { .init($0) })
        texture.uvIndex = source.uvIndex
        texture.swizzle = source.swizzle
        return texture
    }

    mutating func texture(_ source: RealityKit.TextureResource) -> SceneReality.TextureResource? {
        if let known = textures[ObjectIdentifier(source)] { return known }
        let semantic: SceneReality.TextureResource.Semantic? = switch source.semantic {
        case .color: .color
        case .hdrColor: .hdrColor
        case .normal: .normal
        case .scalar: .scalar
        case .raw: .raw
        default: nil
        }
        guard let image = Self.image(of: source),
              let made = try? SceneReality.TextureResource(image: image, options: .init(semantic: semantic)) else {
            miss("a texture")
            return nil
        }
        textures[ObjectIdentifier(source)] = made
        return made
    }

    /// A texture's largest image, read back from the GPU. RealityKit keeps colours in Display P3 and SceneReality in
    /// sRGB; RealityKit's scalars are one channel, spread here over three.
    private static func image(of source: RealityKit.TextureResource) -> ImageBuffer? {
        guard let device = MTLCreateSystemDefaultDevice() else { return nil }
        let isWide = source.semantic == .hdrColor, isColor = isWide || source.semantic == .color
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: isWide ? .rgba32Float : isColor ? .rgba8Unorm_srgb : .rgba8Unorm,
            width: source.width, height: source.height, mipmapped: source.mipmapLevelCount > 1)
        descriptor.mipmapLevelCount = source.mipmapLevelCount
        descriptor.usage = [.shaderRead, .shaderWrite, .renderTarget]
        descriptor.storageMode = .shared
        guard let texture = device.makeTexture(descriptor: descriptor), (try? source.copy(to: texture)) != nil else { return nil }
        let count = source.width * source.height, region = MTLRegionMake2D(0, 0, source.width, source.height)
        if isWide {
            var pixels = [SIMD4<Float>](repeating: .zero, count: count)
            pixels.withUnsafeMutableBytes { texture.getBytes($0.baseAddress!, bytesPerRow: source.width * 16, from: region, mipmapLevel: 0) }
            for index in pixels.indices { pixels[index] = SIMD4(fromP3 * SIMD3(pixels[index].x, pixels[index].y, pixels[index].z), pixels[index].w) }
            return ImageBuffer(width: source.width, height: source.height, format: .rgba32Float, pixels: pixels.withUnsafeBytes { Array($0) })
        }
        var pixels = [SIMD4<UInt8>](repeating: .zero, count: count)
        pixels.withUnsafeMutableBytes { texture.getBytes($0.baseAddress!, bytesPerRow: source.width * 4, from: region, mipmapLevel: 0) }
        if isColor {
            let decoded = (0...255).map { step -> Float in
                let value = Float(step) / 255
                return value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
            }
            let encoded = (0...65535).map { step -> UInt8 in
                let value = Float(step) / 65535
                return UInt8(((value <= 0.0031308 ? value * 12.92 : 1.055 * pow(value, 1 / 2.4) - 0.055) * 255).rounded())
            }
            pixels.withUnsafeMutableBufferPointer { pixels in
                for index in pixels.indices {
                    let pixel = pixels[index]
                    let color = fromP3 * SIMD3(decoded[Int(pixel.x)], decoded[Int(pixel.y)], decoded[Int(pixel.z)])
                    let place = SIMD3<Int32>((color.clamped(lowerBound: .zero, upperBound: .one) * 65535).rounded(.toNearestOrEven))
                    pixels[index] = SIMD4(encoded[Int(place.x)], encoded[Int(place.y)], encoded[Int(place.z)], pixel.w)
                }
            }
        } else if source.pixelFormat == .r8Unorm {
            for index in pixels.indices { pixels[index] = SIMD4(pixels[index].x, pixels[index].x, pixels[index].x, 255) }
        }
        return ImageBuffer(width: source.width, height: source.height, format: .rgba8, pixels: pixels.withUnsafeBytes { Array($0) })
    }

    /// Linear Display P3 to linear sRGB.
    private static let fromP3 = simd_float3x3(rows: [[1.2249401, -0.2249404, 0], [-0.0420569, 1.0420571, 0], [-0.0196376, -0.0786361, 1.0982735]])

    // MARK: Collision

    /// Shapes, each as rays find it.
    mutating func shape(_ source: RealityKit.ShapeResource) -> SceneRealityPhysics.ShapeResource {
        if let known = shapes[ObjectIdentifier(source)] { return known }
        let (made, isWhole) = prober.shape(source)
        if !isWhole { miss("a collision shape in full") }
        shapes[ObjectIdentifier(source)] = made
        return made
    }
}
#endif

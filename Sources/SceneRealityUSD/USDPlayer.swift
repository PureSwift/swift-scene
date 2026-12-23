#if canImport(Metal)
public import Foundation
public import Metal
public import SceneReality
@_spi(SceneRealityEngine) import SceneReality
import SceneCore
import SceneFormats
import SceneUSD
@_spi(SceneRealityEngine) import SceneUSD
public import SceneUSDKit
@_spi(SceneRealityEngine) import SceneUSDKit
public import simd

/// Gives what a renderer needs to draw a USD stage, a frame at a time, as RealityKit's `USDPlayer`: the meshes, materials,
/// textures and deformations there are to begin with, then what's added, changed and removed as time goes on and the
/// stage is edited. Meshes are placed in metres with y up.
public final class USDPlayer {

    private struct KnownMesh {
        var id = MeshID()
        var mesh: USDStageMeshes.Mesh
        var materials: [MaterialID]
        var deformation: DeformationID?
    }

    private struct KnownMaterial {
        var id = MaterialID()
        var graph: ShaderGraph
        /// The files of its textures, by the arguments they're for.
        var textures: [String: String]
    }

    private static let defaultPaths = [false: "/__HdRKit__/defaultSurface/__noVertexColors__", true: "/__HdRKit__/defaultSurface/__useVertexColors__"]

    private let stage: SceneUSDKit.USDStage
    private let edits: StageEdits
    private var source: USDStageSource?
    private var evaluator: USDStageMeshes?
    private var time: Double?
    private var errors: [String] = []
    private var meshes: [String: KnownMesh] = [:]
    private var materials: [String: KnownMaterial] = [:]
    /// Each texture by its file, nil for those that can't be read.
    private var textures: [String: TextureID?] = [:]
    private var textureErrors: [String: String] = [:]

    public convenience init(stage: SceneUSDKit.USDStage) { self.init(playing: stage) }

    /// One for a kind of GPU. What it gives suits them all.
    public convenience init(stage: SceneUSDKit.USDStage, gpuFamily: MTLGPUFamily) { self.init(playing: stage) }

    private init(playing stage: SceneUSDKit.USDStage) {
        self.stage = stage
        edits = StageEdits(of: stage)
    }

    /// What changed since the last call, with the stage at a time code; nil when nothing did.
    public func update(timeCode: SceneUSDKit.USDStage.TimeCode) -> sending FrameUpdate? {
        let time = timeCode.value ?? -.greatestFiniteMagnitude, isEdited = edits.take() || self.time == nil
        guard isEdited || time != self.time else { return nil }
        self.time = time
        var frame = Frame()
        if isEdited {
            let source = USDStageSource(stage)
            self.source = source
            do {
                let stage = stage
                evaluator = USDStageMeshes(stage: try SceneUSD.USDStage(usda: source.usda)) { path in
                    let prim = stage.prim(at: USDLayer.Path(path))
                    return prim.isInstance ? prim.prototype.path.text : nil
                }
            } catch {
                evaluator = nil
                frame.errors.append("\(error)")
            }
        }
        let found = evaluator?.meshes(at: time) ?? ([], [])
        frame.errors += found.1
        if isEdited { updateMaterials(found.0, &frame) }
        updateMeshes(found.0, &frame)
        frame.errors += textureErrors.sorted { $0.key < $1.key }.map(\.value)
        defer { errors = frame.errors }
        guard !frame.isEmpty || frame.errors != errors else { return nil }
        return FrameUpdate(frame, at: timeCode)
    }

    // MARK: Materials

    private func updateMaterials(_ found: [USDStageMeshes.Mesh], _ frame: inout Frame) {
        guard let evaluator, let source else { return }
        var wanted: Set<String> = []
        for path in found.lazy.flatMap(\.geometry.materials) where wanted.insert(path).inserted {
            var files: [String: String] = [:]
            do {
                let graph = try ShaderGraph.player(of: path, in: evaluator.stage) { input, asset in
                    let file = source.assets[asset] ?? asset, name = "\(input)_\(Self.hash(file))"
                    files[name] = asset
                    return name
                }
                set(KnownMaterial(graph: graph, textures: files.mapValues { source.assets[$0] ?? $0 }), at: path, assets: files, &frame)
            } catch {
                frame.errors.append("Material \(path): \(error)")
                wanted.remove(path)
            }
        }
        // The default materials stay once they've been needed.
        for (path, material) in materials where !wanted.contains(path) && !Self.defaultPaths.values.contains(path) {
            frame.materialRemovals.append(material.id)
            materials[path] = nil
        }
        let used = Set(materials.values.flatMap(\.textures.values))
        for (file, texture) in textures where !used.contains(file) {
            if let texture { frame.textureRemovals.append(texture) }
            textures[file] = nil
            textureErrors[file] = nil
        }
    }

    /// Adds a material, or gives another in place of the one there if it isn't the same.
    private func set(_ material: KnownMaterial, at path: String, assets: [String: String], _ frame: inout Frame) {
        if let known = materials[path] {
            guard known.graph != material.graph || known.textures != material.textures else { return }
            frame.materialRemovals.append(known.id)
        }
        materials[path] = material
        var assigned: [String: TextureID] = [:]
        for (name, file) in material.textures {
            if textures[file] == nil { addTexture(file, asset: assets[name] ?? file, &frame) }
            assigned[name] = textures[file] ?? nil
        }
        frame.materialAdditions[material.id] = MaterialData(id: material.id, primPath: path, assignedTextures: assigned, shaderGraph: material.graph)
        frame.materialOrder.append(material.id)
    }

    private func addTexture(_ file: String, asset: String, _ frame: inout Frame) {
        let path = source?.authored[asset] ?? asset
        do {
            guard let bytes = try source?.read(asset) else { return }
            let texture = try TextureData(image: TextureImageLoader.decodeImage(bytes), assetPath: path)
            textures[file] = .some(texture.id)
            frame.textureAdditions[texture.id] = texture
            frame.textureOrder.append(texture.id)
        } catch {
            textures[file] = .some(nil)
            textureErrors[file] = "Texture \(path): \(error)"
        }
    }

    /// The same for a file in any run of a program.
    private static func hash(_ text: String) -> UInt64 {
        text.utf8.reduce(0xCBF2_9CE4_8422_2325) { ($0 ^ UInt64($1)) &* 0x100_0000_01B3 }
    }

    private func material(_ path: String?, isColored: Bool, _ frame: inout Frame) -> MaterialID? {
        if let path, let known = materials[path] { return known.id }
        guard let path = Self.defaultPaths[isColored] else { return nil }
        if let known = materials[path] { return known.id }
        guard let graph = try? ShaderGraph.playerDefault(usesVertexColors: isColored) else { return nil }
        set(KnownMaterial(graph: graph, textures: [:]), at: path, assets: [:], &frame)
        return materials[path]?.id
    }

    // MARK: Meshes

    private func updateMeshes(_ found: [USDStageMeshes.Mesh], _ frame: inout Frame) {
        let paths = Set(found.map(\.path))
        for (path, known) in meshes where !paths.contains(path) { remove(known, at: path, &frame) }
        for mesh in found {
            let geometry = mesh.geometry
            var assigned: [MaterialID] = [], places: [String?: Int] = [:]
            let parts = geometry.parts.map { part in
                let place: Int
                if let known = places[part.material] { place = known } else {
                    place = assigned.count
                    places[part.material] = place
                    if let id = material(part.material, isColored: geometry.colors != nil, &frame) { assigned.append(id) }
                }
                return LowLevelMesh.Part(indexOffset: part.indices.lowerBound * 4, indexCount: part.indices.count, topology: .triangle,
                                         materialIndex: place, bounds: geometry.bounds)
            }
            if let known = meshes[mesh.path], known.mesh.geometry.isLaidOutLike(geometry) {
                update(known, to: mesh, parts, assigned, &frame)
                continue
            }
            if let known = meshes[mesh.path] { remove(known, at: mesh.path, &frame) }
            let deformation = mesh.skin.map { add($0, &frame) }
            let known = KnownMesh(mesh: mesh, materials: assigned, deformation: deformation)
            meshes[mesh.path] = known
            frame.meshAdditions[known.id] = MeshData(
                id: known.id, primPath: mesh.path, descriptor: geometry.descriptor, parts: parts,
                indexData: geometry.indices.withUnsafeBytes { Data($0) }, vertexData: [geometry.vertexData],
                instanceTransforms: mesh.transforms, assignedMaterials: assigned, meshType: deformation.map { .deformable($0) } ?? .rigid)
            frame.meshOrder.append(known.id)
        }
    }

    private func remove(_ known: KnownMesh, at path: String, _ frame: inout Frame) {
        frame.meshRemovals.append(known.id)
        if let deformation = known.deformation { frame.deformationRemovals.append(deformation) }
        meshes[path] = nil
    }

    private func update(_ known: KnownMesh, to mesh: USDStageMeshes.Mesh, _ parts: [LowLevelMesh.Part], _ assigned: [MaterialID], _ frame: inout Frame) {
        let before = known.mesh, isReshaped = before.geometry != mesh.geometry
        let vertices = isReshaped ? mesh.geometry.vertexData : nil, wasVertices = isReshaped ? before.geometry.vertexData : nil
        var next = known
        next.mesh = mesh
        next.materials = assigned
        var type: MeshData.MeshType?
        if let skin = mesh.skin, let was = before.skin, let id = known.deformation, was.isLaidOutLike(skin) {
            if was != skin { frame.deformationUpdates[id] = DeformationData.Update(id: id, from: was, to: skin) }
        } else if before.skin != nil || mesh.skin != nil {
            if let old = known.deformation { frame.deformationRemovals.append(old) }
            next.deformation = mesh.skin.map { add($0, &frame) }
            type = next.deformation.map { .deformable($0) } ?? .rigid
        }
        meshes[mesh.path] = next
        let update = MeshData.Update(
            id: known.id, parts: before.geometry.bounds != mesh.geometry.bounds ? parts : nil, indexData: nil,
            vertexData: vertices != wasVertices ? vertices.map { [$0] } : nil,
            instanceTransforms: before.transforms != mesh.transforms ? mesh.transforms : nil,
            assignedMaterials: known.materials != assigned ? assigned : nil, meshType: type)
        if !update.isEmpty { frame.meshUpdates[known.id] = update }
    }

    private func add(_ skin: USDStageMeshes.Skin, _ frame: inout Frame) -> DeformationID {
        let data = DeformationData(skin)
        frame.deformationAdditions[data.id] = data
        return data.id
    }

    // MARK: Environments

    /// A picture of what's around, as a texture to light a stage with: its values as they are, in Display P3.
    public func importCustomIBLTexture(data: Data) throws -> TextureData {
        do {
            return try TextureData(environment: TextureImageLoader.decodeImage([UInt8](data)))
        } catch {
            throw USDRenderError("Failed to create texture data for IBL texture: \(error)")
        }
    }
}

// MARK: - What it gives

public extension USDPlayer {

    struct MeshID: Hashable, Sendable, CustomStringConvertible {
        private let id = UUID()
        init() {}
        public var description: String { id.uuidString }
    }

    struct MaterialID: Hashable, Sendable, CustomStringConvertible {
        private let id = UUID()
        init() {}
        public var description: String { id.uuidString }
    }

    struct TextureID: Hashable, Sendable, CustomStringConvertible {
        private let id = UUID()
        init() {}
        public var description: String { id.uuidString }
    }

    struct DeformationID: Hashable, Sendable, CustomStringConvertible {
        private let id = UUID()
        init() {}
        public var description: String { id.uuidString }
    }

    /// A mesh for a `LowLevelMesh`.
    struct MeshData: Sendable {
        public enum MeshType: Sendable {
            case rigid
            case deformable(DeformationID)
        }

        public let id: MeshID
        public let primPath: String
        public let descriptor: LowLevelMesh.Descriptor
        /// Its triangles of each material, by its place in `assignedMaterials`.
        public let parts: [LowLevelMesh.Part]
        public let indexData: Data
        /// The contents of each vertex buffer.
        public let vertexData: [Data]
        /// Where each instance of it is.
        public let instanceTransforms: [simd_float4x4]
        public let assignedMaterials: [MaterialID]
        public let meshType: MeshType

        /// What changed of one, nil for what didn't.
        public struct Update: Sendable {
            public let id: MeshID
            public let parts: [LowLevelMesh.Part]?
            public let indexData: Data?
            public let vertexData: [Data]?
            public let instanceTransforms: [simd_float4x4]?
            public let assignedMaterials: [MaterialID]?
            public let meshType: MeshType?

            var isEmpty: Bool {
                parts == nil && indexData == nil && vertexData == nil && instanceTransforms == nil && assignedMaterials == nil && meshType == nil
            }
        }
    }

    struct MaterialData: Sendable {
        public let id: MaterialID
        public let primPath: String
        /// The texture for each of the graph's arguments.
        public let assignedTextures: [String: TextureID]
        public let shaderGraph: ShaderGraph

        public struct Update: Sendable {
            public let id: MaterialID
            public let assignedTextures: [String: TextureID]?
        }
    }

    /// Where a level of a texture is in its data.
    struct TextureLevelInfo: Sendable {
        public let dataOffset: Int
        public let byteCountPerRow: Int
        public let byteCountPerImage: Int
    }

    /// A texture for a `LowLevelTexture`, from its top row.
    struct TextureData: Sendable {
        public let id: TextureID
        /// The file, as the stage has it.
        public let assetPath: String
        public let descriptor: LowLevelTexture.Descriptor
        public let layout: [TextureLevelInfo]
        public let data: Data
    }

    /// How a mesh is bent by joints, and by shapes it blends towards.
    struct DeformationData: Sendable {

        public struct SkinningData: Sendable {
            public let influencePerVertexCount: UInt8
            /// Where each joint takes the mesh from where it's bound.
            public let jointTransforms: [simd_float4x4]
            public let inverseBindPoses: [simd_float4x4]
            public let influenceJointIndices: [UInt32]
            public let influenceWeights: [Float]
            public let geometryBindTransform: simd_float4x4

            public struct Update: Sendable {
                public let jointTransforms: [simd_float4x4]?
                public let inverseBindPoses: [simd_float4x4]?
                public let influenceJointIndices: [UInt32]?
                public let influenceWeights: [Float]?
                public let geometryBindTransform: simd_float4x4?
            }
        }

        public struct BlendShapeData: Sendable {
            public let weights: [Float]
            /// How far each shape moves each vertex.
            public let positionOffsets: [[SIMD3<Float>]]

            public struct Update: Sendable {
                public let weights: [Float]?
                public let positionOffsets: [[SIMD3<Float>]]?
            }
        }

        /// What normals are worked out again from. RealityKit's player gives none, and neither does this.
        public struct RenormalizationData: Sendable {
            public let vertexIndicesPerTriangle: [UInt32]
            public let vertexAdjacencies: [UInt32]
            public let vertexAdjacencyEndIndices: [UInt32]

            public struct Update: Sendable {
                public let vertexIndicesPerTriangle: [UInt32]?
                public let vertexAdjacencies: [UInt32]?
                public let vertexAdjacencyEndIndices: [UInt32]?
            }
        }

        public let id: DeformationID
        public let skinning: SkinningData?
        public let blendShapes: BlendShapeData?
        public let renormalization: RenormalizationData?

        public struct Update: Sendable {
            public let id: DeformationID
            public let skinning: SkinningData.Update?
            public let blendShapes: BlendShapeData.Update?
            public let renormalization: RenormalizationData.Update?
        }
    }

    /// What there is to change since the last frame. Each thing's data is taken out by its ID, once.
    struct FrameUpdate: ~Copyable {
        public let timeCode: SceneUSDKit.USDStage.TimeCode
        public let meshAdditions: [MeshID]
        public let materialAdditions: [MaterialID]
        public let textureAdditions: [TextureID]
        public let deformationAdditions: [DeformationID]
        public let meshUpdates: [MeshID]
        public let materialUpdates: [MaterialID]
        public let deformationUpdates: [DeformationID]
        public let meshRemovals: [MeshID]
        public let materialRemovals: [MaterialID]
        public let textureRemovals: [TextureID]
        public let deformationRemovals: [DeformationID]
        /// What of the stage couldn't be read.
        public let errors: [USDRenderError]

        private var frame: Frame

        fileprivate init(_ frame: Frame, at timeCode: SceneUSDKit.USDStage.TimeCode) {
            self.timeCode = timeCode
            self.frame = frame
            meshAdditions = frame.meshOrder
            materialAdditions = frame.materialOrder
            textureAdditions = frame.textureOrder
            deformationAdditions = Array(frame.deformationAdditions.keys)
            meshUpdates = Array(frame.meshUpdates.keys)
            // A changed material is another, in place of the one removed.
            materialUpdates = []
            deformationUpdates = Array(frame.deformationUpdates.keys)
            meshRemovals = frame.meshRemovals
            materialRemovals = frame.materialRemovals
            textureRemovals = frame.textureRemovals
            deformationRemovals = frame.deformationRemovals
            errors = frame.errors.map(USDRenderError.init)
        }

        public mutating func takeMeshAddition(id: MeshID) -> MeshData? { frame.meshAdditions.removeValue(forKey: id) }
        public mutating func takeMeshUpdate(id: MeshID) -> MeshData.Update? { frame.meshUpdates.removeValue(forKey: id) }
        public mutating func takeMaterialAddition(id: MaterialID) -> MaterialData? { frame.materialAdditions.removeValue(forKey: id) }
        public mutating func takeMaterialUpdate(id: MaterialID) -> MaterialData.Update? { nil }
        public mutating func takeTextureAddition(id: TextureID) -> TextureData? { frame.textureAdditions.removeValue(forKey: id) }
        public mutating func takeDeformationAddition(id: DeformationID) -> DeformationData? { frame.deformationAdditions.removeValue(forKey: id) }
        public mutating func takeDeformationUpdate(id: DeformationID) -> DeformationData.Update? { frame.deformationUpdates.removeValue(forKey: id) }
    }
}

private extension USDPlayer {

    /// A frame's changes as they're gathered.
    struct Frame: Sendable {
        var meshOrder: [MeshID] = [], materialOrder: [MaterialID] = [], textureOrder: [TextureID] = []
        var meshAdditions: [MeshID: MeshData] = [:]
        var materialAdditions: [MaterialID: MaterialData] = [:]
        var textureAdditions: [TextureID: TextureData] = [:]
        var deformationAdditions: [DeformationID: DeformationData] = [:]
        var meshUpdates: [MeshID: MeshData.Update] = [:]
        var deformationUpdates: [DeformationID: DeformationData.Update] = [:]
        var meshRemovals: [MeshID] = [], materialRemovals: [MaterialID] = [], textureRemovals: [TextureID] = []
        var deformationRemovals: [DeformationID] = []
        var errors: [String] = []

        var isEmpty: Bool {
            meshAdditions.isEmpty && materialAdditions.isEmpty && textureAdditions.isEmpty && deformationAdditions.isEmpty && meshUpdates.isEmpty
                && deformationUpdates.isEmpty && meshRemovals.isEmpty && materialRemovals.isEmpty && textureRemovals.isEmpty && deformationRemovals.isEmpty
        }
    }
}

// MARK: - Layouts

private extension USDStageMeshes.Geometry {

    var bounds: BoundingBox {
        guard let first = positions.first else { return .empty }
        return positions.reduce(into: BoundingBox(min: first, max: first)) { box, point in
            box = BoundingBox(min: pointwiseMin(box.min, point), max: pointwiseMax(box.max, point))
        }
    }

    /// Whether every vertex has a colour of its own, as one alone may have.
    var isColoredByVertex: Bool { colors.map { $0.count == positions.count } ?? false }

    /// Whether one's vertices can take the place of the other's, for the same triangles.
    func isLaidOutLike(_ other: Self) -> Bool {
        positions.count == other.positions.count && indices == other.indices && parts == other.parts
            && (tangents == nil) == (other.tangents == nil) && (colors == nil) == (other.colors == nil) && isColoredByVertex == other.isColoredByVertex
    }

    /// What each vertex has, by name, each 16 bytes from the last; a colour for them all comes after the vertices.
    private var vectors: [(semantic: LowLevelMesh.VertexSemantic, format: MTLVertexFormat)] {
        var result: [(semantic: LowLevelMesh.VertexSemantic, format: MTLVertexFormat)] = []
        if tangents != nil { result.append((.bitangent, .float3)) }
        if isColoredByVertex { result.append((.color, .float4)) }
        result += [(.normal, .float3), (.position, .float3)]
        if tangents != nil { result += [(.tangent, .float3), (.uv0, .float2)] }
        return result
    }

    var descriptor: LowLevelMesh.Descriptor {
        var attributes = vectors.enumerated().map { LowLevelMesh.Attribute(semantic: $1.semantic, format: $1.format, layoutIndex: 0, offset: $0 * 16) }
        let stride = attributes.count * 16
        var layouts = [LowLevelMesh.Layout(bufferIndex: 0, bufferOffset: 0, bufferStride: stride)]
        if colors != nil, !isColoredByVertex {
            attributes.insert(.init(semantic: .color, format: .float4, layoutIndex: 1, offset: 0), at: 0)
            layouts.append(.init(bufferIndex: 0, bufferOffset: stride * positions.count, bufferStride: 16, stepFunction: .constant, stepRate: 0))
        }
        return .init(vertexCapacity: positions.count, vertexAttributes: attributes, vertexLayouts: layouts, indexCapacity: indices.count, indexType: .uint32)
    }

    var vertexData: Data {
        let vectors = vectors
        var values: [SIMD4<Float>] = []
        values.reserveCapacity(vectors.count * positions.count + 1)
        for index in positions.indices {
            for vector in vectors {
                switch vector.semantic {
                case .position: values.append(SIMD4(positions[index], 0))
                case .normal: values.append(SIMD4(normals[index], 0))
                case .tangent: values.append(SIMD4(tangents?[index] ?? .zero, 0))
                case .bitangent: values.append(SIMD4(bitangents[index], 0))
                case .color: values.append(colors?[index] ?? .one)
                default: values.append(SIMD4(coordinates[index].x, coordinates[index].y, 0, 0))
                }
            }
        }
        if !isColoredByVertex, let color = colors?.first { values.append(color) }
        return values.withUnsafeBytes { Data($0) }
    }
}

private extension USDStageMeshes.Skin {
    /// Whether one's values can take the place of the other's.
    func isLaidOutLike(_ other: Self) -> Bool {
        width == other.width && joints.count == other.joints.count && jointIndices.count == other.jointIndices.count
            && shapes.count == other.shapes.count
    }
}

private extension USDPlayer.DeformationData {
    init(_ skin: USDStageMeshes.Skin) {
        id = .init()
        // The transforms have the inverses in them already.
        skinning = skin.width == 0 ? nil : .init(
            influencePerVertexCount: UInt8(clamping: skin.width), jointTransforms: skin.joints,
            inverseBindPoses: skin.joints.map { _ in matrix_identity_float4x4 }, influenceJointIndices: skin.jointIndices,
            influenceWeights: skin.jointWeights, geometryBindTransform: skin.geometryBind)
        blendShapes = skin.shapes.isEmpty ? nil : .init(weights: skin.shapeWeights, positionOffsets: skin.shapes)
        renormalization = nil
    }
}

private extension USDPlayer.DeformationData.Update {
    init(id: USDPlayer.DeformationID, from old: USDStageMeshes.Skin, to new: USDStageMeshes.Skin) {
        self.id = id
        let moves = old.joints != new.joints, indices = old.jointIndices != new.jointIndices, weights = old.jointWeights != new.jointWeights
        let bind = old.geometryBind != new.geometryBind
        skinning = moves || indices || weights || bind ? .init(
            jointTransforms: moves ? new.joints : nil, inverseBindPoses: moves ? new.joints.map { _ in matrix_identity_float4x4 } : nil,
            influenceJointIndices: indices ? new.jointIndices : nil, influenceWeights: weights ? new.jointWeights : nil,
            geometryBindTransform: bind ? new.geometryBind : nil) : nil
        let blends = old.shapeWeights != new.shapeWeights, offsets = old.shapes != new.shapes
        blendShapes = blends || offsets ? .init(weights: blends ? new.shapeWeights : nil, positionOffsets: offsets ? new.shapes : nil) : nil
        renormalization = nil
    }
}

// MARK: - Textures

private extension USDPlayer.TextureData {

    /// An image with every smaller level: sRGB for one of bytes, else half precision.
    init(image: ImageBuffer, assetPath: String) throws {
        var width = image.width, height = image.height, layout: [USDPlayer.TextureLevelInfo] = [], data = Data()
        guard width > 0, height > 0 else { throw SceneFormatError.malformed("An empty image", offset: nil) }
        let isBytes = image.format != .rgba32Float
        var pixels = try Self.pixels(image)
        while true {
            let row = width * (isBytes ? 4 : 8)
            layout.append(.init(dataOffset: data.count, byteCountPerRow: row, byteCountPerImage: row * height))
            if isBytes {
                for pixel in pixels { for channel in 0..<4 { data.append(UInt8(clamping: Int((pixel[channel] * 255).rounded()))) } }
            } else { Self.append(pixels, to: &data) }
            guard width > 1 || height > 1 else { break }
            let next = (max(1, width / 2), max(1, height / 2))
            pixels = Self.smaller(pixels, (width, height), next)
            (width, height) = next
        }
        self.init(id: .init(), assetPath: assetPath, descriptor: .init(
            textureType: .type2D, pixelFormat: isBytes ? .rgba8Unorm_srgb : .rgba16Float, width: image.width, height: image.height, depth: 1,
            mipmapLevelCount: layout.count, arrayLength: 1, textureUsage: .shaderRead), layout: layout, data: data)
    }

    /// An image of what's around, its values taken as linear and given in Display P3.
    init(environment image: ImageBuffer) throws {
        let pixels = try Self.pixels(image).map { pixel in
            SIMD4(pixel.x * 0.822462 + pixel.y * 0.177538, pixel.x * 0.033194 + pixel.y * 0.966806,
                  pixel.x * 0.017083 + pixel.y * 0.072397 + pixel.z * 0.910520, pixel.w)
        }
        var data = Data()
        Self.append(pixels, to: &data)
        self.init(id: .init(), assetPath: "", descriptor: .init(
            textureType: .type2D, pixelFormat: .rgba16Float, width: image.width, height: image.height, depth: 1, mipmapLevelCount: 1, arrayLength: 1,
            textureUsage: .shaderRead), layout: [.init(dataOffset: 0, byteCountPerRow: image.width * 8, byteCountPerImage: data.count)], data: data)
    }

    private static func pixels(_ image: ImageBuffer) throws -> [SIMD4<Float>] {
        try (0..<image.height).flatMap { y in
            try (0..<image.width).map { x in
                let start = y * image.bytesPerRow + x * image.format.bytesPerPixel
                func byte(_ offset: Int) -> Float { Float(image.pixels[start + offset]) / 255 }
                switch image.format {
                case .rgba8: return SIMD4(byte(0), byte(1), byte(2), byte(3))
                case .bgra8: return SIMD4(byte(2), byte(1), byte(0), byte(3))
                case .argb8: return SIMD4(byte(1), byte(2), byte(3), byte(0))
                case .rgb8: return SIMD4(byte(0), byte(1), byte(2), 1)
                case .r8: return SIMD4(byte(0), byte(0), byte(0), 1)
                case .rgba32Float:
                    return image.pixels.withUnsafeBytes { bytes in
                        SIMD4((0..<4).map { bytes.loadUnaligned(fromByteOffset: start + $0 * 4, as: Float.self) })
                    }
                case .rgb555: throw SceneFormatError.unsupported("16-bit pixels")
                }
            }
        }
    }

    /// The next level: each pixel the average of those it takes the place of.
    private static func smaller(_ pixels: [SIMD4<Float>], _ size: (Int, Int), _ next: (Int, Int)) -> [SIMD4<Float>] {
        (0..<next.1).flatMap { y in
            (0..<next.0).map { x in
                var sum = SIMD4<Float>.zero, count: Float = 0
                for row in y * size.1 / next.1..<(y + 1) * size.1 / next.1 {
                    for column in x * size.0 / next.0..<(x + 1) * size.0 / next.0 {
                        sum += pixels[row * size.0 + column]
                        count += 1
                    }
                }
                return sum / count
            }
        }
    }

    private static func append(_ pixels: [SIMD4<Float>], to data: inout Data) {
        for pixel in pixels {
            for channel in 0..<4 { withUnsafeBytes(of: half(pixel[channel]).littleEndian) { data.append(contentsOf: $0) } }
        }
    }

    /// A number in half precision: `Float16` isn't on every Mac.
    private static func half(_ value: Float) -> UInt16 {
        let sign = UInt16(truncatingIfNeeded: value.bitPattern >> 16) & 0x8000, size = value.magnitude
        if value.isNaN { return sign | 0x7E00 }
        if size >= 65520 { return sign | 0x7C00 }
        if size < 0x1p-14 { return sign | UInt16((size * 0x1p24).rounded(.toNearestOrEven)) }
        // Rounding up may carry into the exponent, which is then the next one's, as it should be.
        let bits = size.bitPattern - (112 << 23), rest = bits & 0x1FFF, whole = bits >> 13
        return sign | UInt16(whole + (rest > 0x1000 || (rest == 0x1000 && whole & 1 == 1) ? 1 : 0))
    }
}
#endif

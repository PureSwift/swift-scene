#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif
import SceneCore
import SceneFormats
import SceneUSD

// Loading assets (`MDLAsset(url:vertexDescriptor:bufferAllocator:preserveTopology:error:)`). Each format is read by
// SceneFormats' parser into a document, the same one SceneGraph's decoders map, and mapped here to Model I/O's
// objects as Model I/O makes them (see Tests/SceneModelTests/Fixtures/README.md).

/// Finds the files an asset refers to, such as an OBJ file's material libraries (`MDLAssetResolver`).
public protocol ModelAssetResolver: AnyObject {
    func canResolve(name: String) -> Bool
    func resolve(name: String) -> URL?
}

/// Resolves names against the asset's own directory (`MDLRelativeAssetResolver`).
public final class RelativeAssetResolver: ModelAssetResolver {
    public let directory: URL

    public init(asset url: URL) {
        directory = url.deletingLastPathComponent()
    }

    public func canResolve(name: String) -> Bool { resolve(name: name) != nil }

    public func resolve(name: String) -> URL? {
        let url = name.hasPrefix("/") ? URL(fileURLWithPath: name) : directory.appendingPathComponent(name)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }
}

/// Resolves names against a directory path (`MDLPathAssetResolver`).
public final class PathAssetResolver: ModelAssetResolver {
    public var path: String

    public init(path: String) {
        self.path = path
    }

    public func canResolve(name: String) -> Bool { resolve(name: name) != nil }

    public func resolve(name: String) -> URL? {
        let url = URL(fileURLWithPath: path).appendingPathComponent(name)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }
}

/// Resolves names inside a bundle, which off Darwin is a directory or package path (`MDLBundleAssetResolver`).
public final class BundleAssetResolver: ModelAssetResolver {
    public var path: String

    public init(bundle path: String) {
        self.path = path
    }

    public func canResolve(name: String) -> Bool { resolve(name: name) != nil }

    public func resolve(name: String) -> URL? {
        for directory in [path, path + "/Contents/Resources", path + "/Resources"] {
            let url = URL(fileURLWithPath: directory).appendingPathComponent(name)
            if FileManager.default.fileExists(atPath: url.path) { return url }
        }
        return nil
    }
}

extension ModelAsset {

    /// Model I/O's import formats (`canImportFileExtension:`), case ignored. Alembic is on Model I/O's list; it reads
    /// here as unsupported.
    public static let importExtensions: Set<String> = ["obj", "ply", "stl", "usd", "usda", "usdc", "usdz", "abc"]
    /// Model I/O's export formats (`canExportFileExtension:`): not USDZ, which `MDLUtility` makes.
    public static let exportExtensions: Set<String> = ["obj", "ply", "stl", "usd", "usda", "usdc", "abc"]

    public static func canImport(fileExtension: String) -> Bool { importExtensions.contains(fileExtension.lowercased()) }
    public static func canExport(fileExtension: String) -> Bool { exportExtensions.contains(fileExtension.lowercased()) }

    /// Loads the file at `url`. Files it refers to come from `resolver`, by default the file's own directory.
    ///
    /// With a `vertexDescriptor`, each mesh's data is laid out as it says. With `preserveTopology`, polygons are kept
    /// rather than cut into triangles.
    public convenience init(url: URL, vertexDescriptor: VertexDescriptor? = nil,
                            bufferAllocator: (any ModelMeshBufferAllocator)? = nil, preserveTopology: Bool = false,
                            resolver: (any ModelAssetResolver)? = nil) throws(ModelIOError) {
        let data: [UInt8]
        do { data = [UInt8](try Data(contentsOf: url)) } catch { throw .notFound("Cannot read \(url.path): \(error)") }
        let resolver = resolver ?? RelativeAssetResolver(asset: url)
        try self.init(data: data, fileExtension: url.pathExtension, name: url.deletingPathExtension().lastPathComponent,
                      vertexDescriptor: vertexDescriptor, bufferAllocator: bufferAllocator,
                      preserveTopology: preserveTopology, resolver: resolver, source: url)
        self.url = url
        self.resolver = resolver
    }

    /// Loads a file's bytes, as if from a file named `name` with `fileExtension`.
    public convenience init(data: [UInt8], fileExtension: String, name: String, vertexDescriptor: VertexDescriptor? = nil,
                            bufferAllocator: (any ModelMeshBufferAllocator)? = nil, preserveTopology: Bool = false,
                            resolver: (any ModelAssetResolver)? = nil) throws(ModelIOError) {
        try self.init(data: data, fileExtension: fileExtension, name: name, vertexDescriptor: vertexDescriptor,
                      bufferAllocator: bufferAllocator, preserveTopology: preserveTopology, resolver: resolver, source: nil)
    }

    /// Loads a file's bytes; `source` is the file they came from, which names a package's textures.
    convenience init(data: [UInt8], fileExtension: String, name: String, vertexDescriptor: VertexDescriptor?,
                     bufferAllocator: (any ModelMeshBufferAllocator)?, preserveTopology: Bool,
                     resolver: (any ModelAssetResolver)?, source: URL?) throws(ModelIOError) {
        self.init(bufferAllocator: bufferAllocator)
        self.resolver = resolver
        let allocator = self.bufferAllocator
        let mesh: ModelMesh
        do {
            switch fileExtension.lowercased() {
            case "obj":
                mesh = try OBJImport(document: OBJDocument(data), resolver: resolver, allocator: allocator,
                                     preserveTopology: preserveTopology).mesh()
            case "ply": mesh = try PLYImport.mesh(PLYDocument(data), name: name, allocator: allocator)
            case "stl": mesh = try STLImport.mesh(STLDocument(data), name: name, allocator: allocator)
            case "usd", "usda", "usdc", "usdz":
                let stage: USDStage
                var package: USDImport.Package?
                if data.starts(with: [0x50, 0x4b, 3, 4]) {
                    let archive = try USDZArchive(data)
                    stage = try USDStage(archive: archive)
                    package = USDImport.Package(path: source?.path ?? name + ".usdz", archive: archive)
                    packages[package!.path] = archive
                } else {
                    stage = try USDStage(bytes: data) { path throws(SceneFormatError) in
                        guard let url = resolver?.resolve(name: path), let bytes = try? Data(contentsOf: url) else {
                            throw SceneFormatError.malformed("Cannot resolve \(path)", offset: nil)
                        }
                        return [UInt8](bytes)
                    }
                }
                var reader = USDImport(stage: stage, allocator: allocator, preserveTopology: preserveTopology, resolver: resolver,
                                       package: package)
                try reader.load(into: self)
                if let vertexDescriptor {
                    for mesh in childObjects(of: ModelMesh.self) { mesh.vertexDescriptor = vertexDescriptor }
                }
                return
            case "abc": throw ModelIOError.unsupported("Alembic")
            default: throw ModelIOError.unsupported("Importing .\(fileExtension)")
            }
        } catch let error as ModelIOError {
            throw error
        } catch {
            throw .malformed("\(error)")
        }
        if let vertexDescriptor { mesh.vertexDescriptor = vertexDescriptor }
        add(mesh)
    }
}

// MARK: - OBJ

/// Model I/O's OBJ loading: the whole file is one mesh, with a submesh for each group and material in the order they
/// first appear, named `<group>_<material>` (`MDL_OBJ` without a group), and the mesh named after its first submesh.
/// A vertex is each distinct position, texture coordinate and normal, in the order faces meet them. Faces without a
/// normal in a file with normals get (0, 1, 0); without a texture coordinate, (0, 0). A position's color becomes a
/// float4 color. Quads are cut into two triangles and larger polygons are dropped, unless the topology is kept: then
/// a submesh of triangles or quads only is that type, and a mixed one variable topology, each with its faces in a
/// topology. A material the libraries lack takes the last one found, and faces before any `usemtl` get a default
/// physically plausible material with no name.
struct OBJImport {
    let document: OBJDocument
    let resolver: (any ModelAssetResolver)?
    let allocator: any ModelMeshBufferAllocator
    let preserveTopology: Bool

    func mesh() -> ModelMesh {
        var libraries: [MTLDocument] = []
        for name in document.materialLibraries {
            guard let url = resolver?.resolve(name: name), let bytes = try? Data(contentsOf: url) else { continue }
            libraries.append(MTLDocument([UInt8](bytes)))
        }
        func library(_ name: String) -> MTLDocument.Material? {
            for library in libraries.reversed() { if let material = library.material(named: name) { return material } }
            return nil
        }

        // Vertices, in the order faces meet them.
        var vertexIndex: [OBJDocument.Corner: UInt32] = [:]
        var corners: [OBJDocument.Corner] = []
        func vertex(_ corner: OBJDocument.Corner) -> UInt32 {
            if let index = vertexIndex[corner] { return index }
            let index = UInt32(corners.count)
            vertexIndex[corner] = index
            corners.append(corner)
            return index
        }
        struct Run { var group: Int; var material: String?; var faces: [[UInt32]] = [] }
        var runs: [Run] = []
        for face in document.faces {
            let indices = face.corners.map(vertex)
            if let last = runs.indices.last, runs[last].group == face.group, runs[last].material == face.material {
                runs[last].faces.append(indices)
            } else if let existing = runs.firstIndex(where: { $0.group == face.group && $0.material == face.material }) {
                runs[existing].faces.append(indices)
            } else {
                runs.append(Run(group: face.group, material: face.material, faces: [indices]))
            }
        }

        var lastMaterial: ModelMaterial?
        var materials: [String: ModelMaterial] = [:]
        var submeshes: [ModelSubmesh] = []
        for run in runs {
            let group = document.groups[run.group].name ?? "MDL_OBJ"
            let name = run.material.map { "\(group)_\($0)" } ?? group
            var material: ModelMaterial?
            if let materialName = run.material {
                if let made = materials[materialName] {
                    material = made
                } else if let definition = library(materialName) {
                    let made = Self.material(definition)
                    materials[materialName] = made
                    material = made
                } else {
                    material = lastMaterial
                }
                lastMaterial = material ?? lastMaterial
            } else {
                // Faces before any `usemtl` get a default material with no name.
                material = ModelMaterial(name: "", scatteringFunction: PhysicallyPlausibleScatteringFunction())
            }
            let submesh: ModelSubmesh?
            if preserveTopology {
                let counts = Set(run.faces.map(\.count))
                let geometry: GeometryType = counts == [3] ? .triangles : counts == [4] ? .quads : .variableTopology
                submesh = ModelSubmesh(name: name, indices: run.faces.flatMap { $0 }, indexType: .uInt32,
                                       geometryType: geometry, material: material, allocator: allocator)
                let topology = ModelSubmeshTopology()
                topology.faceCount = run.faces.count
                topology.faceTopology = allocator.makeBuffer(bytes: run.faces.map { UInt8(clamping: $0.count) }, type: .index)
                submesh?.topology = topology
            } else {
                var triangles: [UInt32] = []
                for face in run.faces {
                    switch face.count {
                    case 3: triangles += face
                    case 4: triangles += [face[0], face[1], face[2], face[0], face[2], face[3]]
                    default: break
                    }
                }
                submesh = triangles.isEmpty ? nil
                    : ModelSubmesh(name: name, indices: triangles, indexType: .uInt32, geometryType: .triangles,
                                   material: material, allocator: allocator)
            }
            if let submesh { submeshes.append(submesh) }
        }

        // The attributes the file has: positions always; normals, colors and texture coordinates when given.
        let hasNormals = !document.normals.isEmpty
        let hasColors = corners.contains { document.colors[$0.position] != nil }
        let hasTextureCoordinates = !document.textureCoordinates.isEmpty
        var attributes: [(VertexAttribute, (OBJDocument.Corner) -> SIMD4<Float>)] = [
            (VertexAttribute(name: VertexAttributeName.position, format: .float3, offset: 0, bufferIndex: 0),
             { SIMD4(document.positions[$0.position], 1) }),
        ]
        if hasNormals {
            attributes.append((VertexAttribute(name: VertexAttributeName.normal, format: .float3, offset: 0, bufferIndex: 0),
                               { $0.normal >= 0 ? SIMD4(document.normals[$0.normal], 0) : SIMD4(0, 1, 0, 0) }))
        }
        if hasColors {
            attributes.append((VertexAttribute(name: VertexAttributeName.color, format: .float4, offset: 0, bufferIndex: 0),
                               { SIMD4(document.colors[$0.position] ?? SIMD3(repeating: 1), 1) }))
        }
        if hasTextureCoordinates {
            attributes.append((VertexAttribute(name: VertexAttributeName.textureCoordinate, format: .float2, offset: 0, bufferIndex: 0),
                               { corner in
                                   guard corner.textureCoordinate >= 0 else { return SIMD4(0, 0, 0, 1) }
                                   let uv = document.textureCoordinates[corner.textureCoordinate]
                                   return SIMD4(uv.x, uv.y, 0, 1)
                               }))
        }
        let mesh = Self.interleaved(attributes, corners, allocator: allocator, submeshes: submeshes)
        mesh.name = submeshes.first?.name ?? "MDL_OBJ"
        return mesh
    }

    /// One buffer of the attributes packed in order.
    static func interleaved<Vertex>(_ attributes: [(VertexAttribute, (Vertex) -> SIMD4<Float>)], _ vertices: [Vertex],
                                    allocator: any ModelMeshBufferAllocator, submeshes: [ModelSubmesh]) -> ModelMesh {
        var descriptor = VertexDescriptor()
        for (index, attribute) in attributes.enumerated() { descriptor.attributes[index] = attribute.0 }
        descriptor.setPackedOffsets()
        descriptor.setPackedStrides()
        let stride = descriptor.layouts[0].stride
        var bytes = [UInt8](repeating: 0, count: vertices.count * stride)
        bytes.withUnsafeMutableBytes { buffer in
            for (index, vertex) in vertices.enumerated() {
                for (slot, attribute) in attributes.enumerated() {
                    let placed = descriptor.attributes[slot]
                    placed.format.write(attribute.1(vertex), to: buffer.baseAddress! + index * stride + placed.offset)
                }
            }
        }
        return ModelMesh(vertexBuffer: allocator.makeBuffer(bytes: bytes, type: .vertex), vertexCount: vertices.count,
                         descriptor: descriptor, submeshes: submeshes)
    }

    /// An MTL material as Model I/O's loader makes it: physically plausible, with properties named as its loader
    /// names them, from `Kd`, `Ka` (as the emission), `Ks`, `Ni`, `Ns`, `d`, `bump` and `disp`.
    ///
    /// A texture map (`map_Kd`, `map_Ka`, `map_Ks`, `map_Ns`, `map_d`, `map_bump` or `bump`, `disp`) wins over its
    /// number, as the path's text with a sampler that repeats; the path is the statement's last word, after any
    /// options. `Ns`, `d`, bump and `disp` add properties after the others, in the order their keywords first appear.
    /// Keywords are matched by case, and others, such as `map_Ke` or `norm`, aren't read.
    static func material(_ definition: MTLDocument.Material) -> ModelMaterial {
        let material = ModelMaterial(name: definition.name, scatteringFunction: PhysicallyPlausibleScatteringFunction())
        func color(_ keyword: String) -> SIMD3<Float>? {
            guard let values = definition.statement(keyword)?.numbers(upTo: 3), !values.isEmpty else { return nil }
            return values.count >= 3 ? SIMD3(values[0], values[1], values[2]) : SIMD3(repeating: values[0])
        }
        func number(_ keyword: String) -> Float? { definition.statement(keyword)?.numbers(upTo: 1).first }
        func map(_ keywords: [String], _ name: String, _ semantic: MaterialSemantic) -> ModelMaterialProperty? {
            for keyword in keywords {
                guard let path = definition.statement(keyword)?.arguments.split(separator: " ").last.map(String.init) else { continue }
                return texture(name: name, semantic: semantic, path: path)
            }
            return nil
        }
        let specular = map(["map_Ks"], "specular", .specular)
            ?? color("Ks").map { ModelMaterialProperty(name: "specular", semantic: .specular, float3: $0) }
            ?? ModelMaterialProperty(name: "specular", semantic: .specular, float: 0)
        let baseColor = map(["map_Kd"], "baseColor", .baseColor)
            ?? color("Kd").map { ModelMaterialProperty(name: "baseColor", semantic: .baseColor, float3: $0) }
            ?? ModelMaterialProperty(name: "baseColor", semantic: .baseColor, color: SIMD4(1, 1, 1, 1))
        let emission = map(["map_Ka"], "emission", .emission)
            ?? color("Ka").map { ModelMaterialProperty(name: "emission", semantic: .emission, float3: $0) }
            ?? ModelMaterialProperty(name: "emission", semantic: .emission, color: SIMD4(0, 0, 0, 1))
        var properties = [
            ModelMaterialProperty(name: "subsurface", semantic: .subsurface, float: 0),
            ModelMaterialProperty(name: "metallic", semantic: .metallic, float: 0),
            specular,
            ModelMaterialProperty(name: "specularTint", semantic: .specularTint, float: 0),
            ModelMaterialProperty(name: "roughness", semantic: .roughness, float: 0.9),
            ModelMaterialProperty(name: "anisotropicMapRotation", semantic: .anisotropicRotation, float: 0),
            ModelMaterialProperty(name: "sheen", semantic: .sheen, float: 0.05),
            ModelMaterialProperty(name: "sheenTint", semantic: .sheenTint, float: 0),
            ModelMaterialProperty(name: "clearCoat", semantic: .clearcoat, float: 0),
            ModelMaterialProperty(name: "clearCoatGloss", semantic: .clearcoatGloss, float: 0),
            baseColor,
            emission,
            ModelMaterialProperty(name: "indexOfRefraction", semantic: .materialIndexOfRefraction, float: number("Ni") ?? 1),
            ModelMaterialProperty(name: "interfaceIndexOfRefraction", semantic: .interfaceIndexOfRefraction, float: 1),
            ModelMaterialProperty(name: "ao", semantic: .ambientOcclusion, float: 0),
            ModelMaterialProperty(name: "ambientOcclusionScale", semantic: .ambientOcclusionScale, float: 1),
        ]
        // The added properties, each from its texture map or its number, ordered by their first keyword.
        let added: [(keywords: Set<String>, make: () -> ModelMaterialProperty?)] = [
            (["Ns", "map_Ns"], {
                map(["map_Ns"], "specularExponent", .specularExponent)
                    ?? number("Ns").map { ModelMaterialProperty(name: "specularExponent", semantic: .specularExponent, float: $0) }
            }),
            (["d", "map_d"], {
                map(["map_d"], "opacity", .opacity) ?? number("d").map { ModelMaterialProperty(name: "opacity", semantic: .opacity, float: $0) }
            }),
            (["bump", "map_bump"], { map(["map_bump", "bump"], "bump", .tangentSpaceNormal) }),
            (["disp"], { map(["disp"], "displacement", .displacement) }),
        ]
        let ordered = added.compactMap { entry -> (Int, ModelMaterialProperty)? in
            guard let first = definition.statements.firstIndex(where: { entry.keywords.contains($0.keyword) }),
                  let property = entry.make() else { return nil }
            return (first, property)
        }
        properties += ordered.sorted { $0.0 < $1.0 }.map(\.1)
        material.setProperties(properties)
        return material
    }

    /// A property naming a texture file, with the repeating sampler Model I/O's MTL loader gives it.
    static func texture(name: String, semantic: MaterialSemantic, path: String) -> ModelMaterialProperty {
        let property = ModelMaterialProperty(name: name, semantic: semantic, string: path)
        var filter = ModelTextureFilter()
        filter.sWrapMode = .repeat
        filter.tWrapMode = .repeat
        property.textureSamplerValue = ModelTextureSampler(hardwareFilter: filter)
        property.type = .string
        return property
    }
}

// MARK: - PLY and STL

/// Model I/O's PLY loading: one mesh named after the file, of positions and, when the file has them, normals and
/// float3 colors (integers over 255); texture coordinates aren't read. One unnamed submesh of 32-bit triangles, a
/// quad `a b c d` cut as `a b c` and `d a c`, and a physically plausible material named `PLY Material`. Topology isn't
/// kept.
enum PLYImport {
    static func mesh(_ document: PLYDocument, name: String, allocator: any ModelMeshBufferAllocator) throws(ModelIOError) -> ModelMesh {
        guard let vertices = document.element(named: "vertex"), let xs = vertices.scalars("x"), let ys = vertices.scalars("y"),
              let zs = vertices.scalars("z") else { throw .malformed("A PLY file without vertex positions") }
        func column(_ names: [String]) -> [[Double]]? {
            let columns = names.compactMap { vertices.scalars($0) }
            return columns.count == names.count ? columns : nil
        }
        var attributes: [(VertexAttribute, (Int) -> SIMD4<Float>)] = [
            (VertexAttribute(name: VertexAttributeName.position, format: .float3, offset: 0, bufferIndex: 0),
             { SIMD4(Float(xs[$0]), Float(ys[$0]), Float(zs[$0]), 1) }),
        ]
        if let normals = column(["nx", "ny", "nz"]) {
            attributes.append((VertexAttribute(name: VertexAttributeName.normal, format: .float3, offset: 0, bufferIndex: 0),
                               { SIMD4(Float(normals[0][$0]), Float(normals[1][$0]), Float(normals[2][$0]), 0) }))
        }
        if let colors = column(["red", "green", "blue"]) {
            let scale: Float = vertices.properties.first { $0.name == "red" }.map { $0.type == .float || $0.type == .double ? 1 : 255 } ?? 255
            attributes.append((VertexAttribute(name: VertexAttributeName.color, format: .float3, offset: 0, bufferIndex: 0),
                               { SIMD4(Float(colors[0][$0]) / scale, Float(colors[1][$0]) / scale, Float(colors[2][$0]) / scale, 1) }))
        }
        var triangles: [UInt32] = []
        let faces = document.element(named: "face")
        for face in faces?.lists("vertex_indices") ?? faces?.lists("vertex_index") ?? [] {
            let corners = face.map { UInt32(clamping: Int($0)) }
            guard corners.count >= 3 else { continue }
            triangles += [corners[0], corners[1], corners[2]]
            for corner in 3..<max(corners.count, 3) { triangles += [corners[corner], corners[0], corners[corner - 1]] }
        }
        let material = ModelMaterial(name: "PLY Material", scatteringFunction: PhysicallyPlausibleScatteringFunction())
        let submesh = ModelSubmesh(name: "", indices: triangles, indexType: .uInt32, geometryType: .triangles,
                                   material: material, allocator: allocator)
        let mesh = OBJImport.interleaved(attributes, Array(0..<vertices.count), allocator: allocator, submeshes: [submesh])
        mesh.name = name
        return mesh
    }
}

/// Model I/O's STL loading: a vertex per facet corner with the facet's normal, one unnamed submesh of 16-bit
/// triangles (32-bit past 65,536 vertices), a physically plausible material named `STL material`, and the mesh named
/// after the solid, or a binary file's header.
enum STLImport {
    static func mesh(_ document: STLDocument, name: String, allocator: any ModelMeshBufferAllocator) -> ModelMesh {
        var vertices: [(SIMD3<Float>, SIMD3<Float>)] = []
        for facet in document.facets {
            for point in [facet.vertices.0, facet.vertices.1, facet.vertices.2] { vertices.append((point, facet.normal)) }
        }
        let attributes: [(VertexAttribute, ((SIMD3<Float>, SIMD3<Float>)) -> SIMD4<Float>)] = [
            (VertexAttribute(name: VertexAttributeName.position, format: .float3, offset: 0, bufferIndex: 0), { SIMD4($0.0, 1) }),
            (VertexAttribute(name: VertexAttributeName.normal, format: .float3, offset: 0, bufferIndex: 0), { SIMD4($0.1, 0) }),
        ]
        let material = ModelMaterial(name: "STL material", scatteringFunction: PhysicallyPlausibleScatteringFunction())
        let submesh = ModelSubmesh(name: "", indices: (0..<UInt32(vertices.count)).map { $0 },
                                   indexType: vertices.count > 65536 ? .uInt32 : .uInt16, geometryType: .triangles,
                                   material: material, allocator: allocator)
        let mesh = OBJImport.interleaved(attributes, vertices, allocator: allocator, submeshes: [submesh])
        mesh.name = document.name.isEmpty ? name : document.name
        return mesh
    }
}

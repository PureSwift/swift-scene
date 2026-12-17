import SceneCore
import SceneFormats
import SceneGraph

/// Exports the current visible scene pose as standalone USDA or a USDZ containing scene.usda.
/// Animation, physics and backgrounds are not serialized. Exports Preview Surface materials and packaged textures.
/// Inherited node opacity is baked into material alpha; fully transparent subtrees are omitted.
///
/// What USD can't hold exactly throws, unless `approximating`: then a camera without an aspect ratio gets a square
/// aperture, lights lose falloffs and attenuation UsdLux lacks, and textures on meshes without UV0 are left out.
/// Textures of a `.usda` layer are written beside it, under `textureDirectory` (`encodeFiles`).
public struct USDSceneEncoder: SceneAssetEncoder {
    public enum Encoding: Hashable, Sendable { case usda, usdz }
    public static let fileExtensions = ["usda", "usd", "usdz"]
    /// Fixed viewport width/height for cameras without an authored aspect ratio.
    public var cameraAspectRatio: Float?
    public var encoding: Encoding
    /// Explicitly discard materials, cameras, lights and opacity. Geometry keeps normals, tangents and UV0.
    public var geometryOnly: Bool
    /// Write what USD can't hold exactly as near as it can, instead of throwing.
    public var approximating: Bool
    /// Where a `.usda` layer's textures go, relative to it; nil refuses textures in `.usda`.
    public var textureDirectory: String?

    public init(encoding: Encoding = .usda, geometryOnly: Bool = false, cameraAspectRatio: Float? = nil,
                approximating: Bool = false, textureDirectory: String? = nil) {
        self.cameraAspectRatio = cameraAspectRatio
        self.encoding = encoding
        self.geometryOnly = geometryOnly
        self.approximating = approximating
        self.textureDirectory = textureDirectory
    }

    public func encode(_ scene: Scene) async throws(SceneFormatError) -> [UInt8] {
        try encodeScene(scene)
    }

    public func encodeScene(_ scene: Scene) throws(SceneFormatError) -> [UInt8] {
        let (bytes, resources) = try encodeFiles(scene)
        guard resources.isEmpty else { throw .unsupported("Textured USD export requires .usdz output") }
        return bytes
    }

    /// The layer (or package), and for a `.usda` layer the texture files it names, by path relative to it.
    public func encodeFiles(_ scene: Scene) throws(SceneFormatError) -> (bytes: [UInt8], resources: [(path: String, data: [UInt8])]) {
        let directory = encoding == .usdz ? "textures" : textureDirectory
        var writer = USDSceneWriter(geometryOnly: geometryOnly, packagesTextures: directory != nil,
                                    cameraAspectRatio: cameraAspectRatio ?? (approximating ? 1 : nil),
                                    approximating: approximating, textureDirectory: directory ?? "textures")
        writer.lines = ["#usda 1.0", "(", "    defaultPrim = \"Scene\"", "    metersPerUnit = 1", "    upAxis = \"Y\"", ")", ""]
        // Always author a valid default prim, including for an empty or entirely hidden scene.
        writer.line("def Xform \"Scene\"", depth: 0)
        writer.line("{", depth: 0)
        try writer.node(scene.rootNode, identifier: "Root", parentPath: "/Scene", depth: 1, opacity: 1)
        writer.line("}", depth: 0)
        let bytes = Array((writer.lines.joined(separator: "\n") + "\n").utf8)
        switch encoding {
        case .usda: return (bytes, writer.textures.map { ($0.path, Array($0.data)) })
        case .usdz: return (try USDZArchive(entries: [.init(path: "scene.usda", data: bytes)] + writer.textures).encoded(), [])
        }
    }

    /// Per-conversion registrations; .usd deliberately contains USDA text, never Crate bytes.
    public var fileEncoders: [String: SceneAssetConverter.Encoder] {
        let text = USDSceneEncoder(encoding: .usda, geometryOnly: geometryOnly, cameraAspectRatio: cameraAspectRatio, approximating: approximating)
        let package = USDSceneEncoder(encoding: .usdz, geometryOnly: geometryOnly, cameraAspectRatio: cameraAspectRatio, approximating: approximating)
        return ["usda": text.encodeScene, "usd": text.encodeScene, "usdz": package.encodeScene]
    }

    /// Per-conversion registrations that write a `.usda` or `.usd` layer's textures beside it, in `directory`.
    public func fileSetEncoders(textureDirectory directory: String) -> [String: SceneAssetConverter.FileSetEncoder] {
        let text = USDSceneEncoder(encoding: .usda, geometryOnly: geometryOnly, cameraAspectRatio: cameraAspectRatio,
                                   approximating: approximating, textureDirectory: directory)
        return ["usda": text.encodeFiles, "usd": text.encodeFiles]
    }
}

private struct USDSceneWriter {
    let geometryOnly: Bool
    let packagesTextures: Bool
    let cameraAspectRatio: Float?
    let approximating: Bool
    let textureDirectory: String
    var lines: [String] = []
    var textures: [USDZArchive.Entry] = []
    var imagePaths: [ImageBuffer: String] = [:]

    /// Children every node prim may have, which node and mesh names can't take.
    let reservedNames: Set<String> = ["Camera", "Light"]

    mutating func line(_ text: String, depth: Int) { lines.append(String(repeating: "    ", count: depth) + text) }

    mutating func node(_ node: Node, identifier: String, parentPath: String, depth: Int, opacity parentOpacity: Float) throws(SceneFormatError) {
        guard !node.isHidden else { return }
        // Leaves room for mesh tuples within the reader's combined nesting limit.
        guard depth < 26 else { throw .unsupported("USD export hierarchy exceeds 25 node levels") }
        guard node.opacity.isFinite, (0...1).contains(node.opacity) else { throw USDRead.invalid("Invalid node opacity") }
        let opacity = geometryOnly ? 1 : parentOpacity * node.opacity
        guard opacity > 0 else { return }
        let path = parentPath + "/" + identifier
        let matrix = node.transform
        guard matrix.columnMajorElements.allSatisfy({ $0.isFinite }),
              matrix[row: 3, column: 0] == 0, matrix[row: 3, column: 1] == 0, matrix[row: 3, column: 2] == 0, matrix[row: 3, column: 3] == 1 else {
            throw USDRead.invalid("USD export requires a finite affine transform")
        }
        line("def Xform \"\(identifier)\" (", depth: depth)
        if let name = node.name { line("displayName = \(try quoted(name))", depth: depth + 1) }
        line(")", depth: depth)
        line("{", depth: depth)
        // Engine columns are USD rows because USD matrices act on row vectors.
        let rows = (0..<4).map { c in tuple((0..<4).map { matrix[row: $0, column: c] }) }
        line("matrix4d xformOp:transform = (\(rows.joined(separator: ", ")))", depth: depth + 1)
        line("uniform token[] xformOpOrder = [\"xformOp:transform\"]", depth: depth + 1)
        if !geometryOnly, let camera = node.camera {
            line("def Camera \"Camera\" (", depth: depth + 1)
            if let name = camera.name { line("displayName = \(try quoted(name))", depth: depth + 2) }
            line(")", depth: depth + 1)
            line("{", depth: depth + 1)
            for attribute in try USDCamera.attributes(camera, aspect: cameraAspectRatio) {
                line(attribute, depth: depth + 2)
            }
            line("}", depth: depth + 1)
        }
        if !geometryOnly, let light = node.light {
            let (type, schemas, attributes) = try USDDistantLight.prim(light, approximating: approximating)
            line("def \(type) \"Light\" (", depth: depth + 1)
            if !schemas.isEmpty { line("apiSchemas = [\(schemas.map { "\"" + $0 + "\"" }.joined(separator: ", "))]", depth: depth + 2) }
            if let name = light.name { line("displayName = \(try quoted(name))", depth: depth + 2) }
            line(")", depth: depth + 1)
            line("{", depth: depth + 1)
            for attribute in attributes { line(attribute, depth: depth + 2) }
            line("}", depth: depth + 1)
        }
        if let geometry = node.geometry { try mesh(geometry, parentPath: path, depth: depth + 1, opacity: opacity) }
        // Children take their names where those are identifiers no sibling (or the node's own camera, light or mesh)
        // has, as RealityKit names entities after prims; others, stable `Node_N` names.
        var used = reservedNames.union(["Mesh"])
        if let geometry = node.geometry { used.formUnion(([geometry.name] + geometry.mesh.submeshes.map(\.name)).compactMap { $0 }) }
        let names = node.children.map(\.name)
        for (index, child) in node.children.enumerated() {
            var identifier = "Node_\(index)"
            if let name = child.name, USDALexer.isIdentifier(name), names.filter({ $0 == name }).count == 1, !used.contains(name) {
                identifier = name
            } else {
                while used.contains(identifier) || names.contains(identifier) { identifier += "_" }
            }
            used.insert(identifier)
            try self.node(child, identifier: identifier, parentPath: path, depth: depth + 1, opacity: opacity)
        }
        line("}", depth: depth)
    }

    mutating func mesh(_ geometry: Geometry, parentPath: String, depth: Int, opacity: Float) throws(SceneFormatError) {
        let mesh = geometry.mesh
        guard mesh.vertexCount >= 0, mesh.vertexCount <= Int(Int32.max) else { throw USDRead.invalid("Invalid USD vertex count") }
        if mesh.vertexCount == 0 {
            guard mesh.streams.allSatisfy({ $0.data.isEmpty }), (mesh.indices?.count ?? 0) == 0,
                  mesh.submeshes.allSatisfy({ $0.range.isEmpty }) else { throw USDRead.invalid("Invalid empty mesh") }
            return
        }
        var semantics: Set<VertexSemantic> = []
        for stream in mesh.streams {
            guard stream.componentCount > 0, stream.data.count % stream.componentCount == 0,
                  stream.data.count / stream.componentCount == mesh.vertexCount,
                  stream.data.allSatisfy({ $0.isFinite }), semantics.insert(stream.semantic).inserted else {
                throw USDRead.invalid("Invalid USD vertex stream")
            }
            switch stream.semantic {
            case .position, .normal:
                guard stream.componentCount == 3 else { throw USDRead.invalid("USD positions/normals require three components") }
            case .textureCoordinate(0):
                guard stream.componentCount == 2 else { throw USDRead.invalid("USD UV0 requires two components") }
            case .tangent:
                guard stream.componentCount == 4 else { throw USDRead.invalid("USD tangents require four components") }
            case .jointIndices, .jointWeights: break // The current deformed mesh is the static snapshot.
            default:
                guard geometryOnly else { throw .unsupported("USD vertex semantic \(stream.semantic); opt into geometryOnly") }
            }
        }
        guard semantics.contains(.position) else { throw USDRead.invalid("USD mesh requires positions") }
        let positions = mesh.positions
        let count = mesh.indices?.count ?? mesh.vertexCount
        // Match renderer behavior: no submeshes means no draw calls.
        var parts: [MeshPart] = []
        for (submeshIndex, submesh) in mesh.submeshes.enumerated() {
            guard submesh.range.lowerBound >= 0, submesh.range.upperBound <= count, submesh.materialIndex >= 0 else {
                throw USDRead.invalid("Invalid USD submesh range or material index")
            }
            guard submesh.primitive == .triangles || submesh.primitive == .triangleStrip else {
                throw .unsupported("USD export requires triangle meshes")
            }
            if submesh.range.isEmpty { continue }
            guard submesh.range.count >= 3, submesh.primitive != .triangles || submesh.range.count % 3 == 0 else {
                throw USDRead.invalid("Incomplete USD triangle primitive")
            }
            for i in submesh.range {
                guard (0..<mesh.vertexCount).contains(mesh.vertex(at: i)) else { throw USDRead.invalid("USD mesh index out of range") }
            }
            var material = geometry.material(forSubmesh: submeshIndex).descriptor
            if approximating, mesh.stream(.textureCoordinate(0)) == nil {
                // Without UV0 a texture can't be placed: keep the material's constants alone.
                for keyPath in [\MaterialDescriptor.diffuse, \.emission, \.metalness, \.roughness, \.normal, \.ambientOcclusion] {
                    if case .texture = material[keyPath: keyPath].contents {
                        material[keyPath: keyPath].contents = keyPath == \MaterialDescriptor.normal || keyPath == \MaterialDescriptor.ambientOcclusion
                            ? MaterialProperty().contents : .color(SIMD4(repeating: 1))
                    }
                }
            }
            var constants = material
            var texture: USDTextureExport?
            if !geometryOnly, case .texture = material.diffuse.contents {
                guard packagesTextures else { throw .unsupported("Textured USD export requires .usdz output") }
                if material.lightingModel == .unlit {
                    // A single Preview Surface texture cannot add independent emission to sampled base color.
                    switch material.emission.contents {
                    case .none: break
                    case .color(let value) where value.x == 0 && value.y == 0 && value.z == 0: break
                    case .scalar(let value) where value == 0: break
                    default: throw .unsupported("USDZ unlit diffuse texture with additional emission")
                    }
                }
                guard mesh.stream(.textureCoordinate(0)) != nil else { throw USDRead.invalid("USDZ textured mesh requires UV0") }
                var property = material.diffuse
                property.intensity = 1

                texture = try USDTextureExport(property)
                constants.diffuse = .color(SIMD4(repeating: 1))
                constants.diffuse.intensity = material.diffuse.intensity
            }
            var emissionTexture: USDTextureExport?
            if !geometryOnly, case .texture = material.emission.contents {
                guard packagesTextures else { throw .unsupported("Textured USD export requires .usdz output") }
                guard material.lightingModel != .unlit else { throw .unsupported("USDZ unlit texture export") }
                guard mesh.stream(.textureCoordinate(0)) != nil else { throw USDRead.invalid("USDZ textured mesh requires UV0") }
                emissionTexture = try USDTextureExport(material.emission)
                constants.emission = .color(SIMD4(repeating: 1))
            }
            var packedTexture: USDTextureExport?
            if !geometryOnly, case .texture = material.metalness.contents {
                guard packagesTextures else { throw .unsupported("Textured USD export requires .usdz output") }
                guard material.lightingModel == .physicallyBased, material.metalness == material.roughness else {
                    throw .unsupported("USDZ requires a shared packed metallic-roughness texture on a PBR material")
                }
                guard mesh.stream(.textureCoordinate(0)) != nil else { throw USDRead.invalid("USDZ textured mesh requires UV0") }
                packedTexture = try USDTextureExport(material.metalness)
                constants.metalness = .scalar(1)
                constants.roughness = .scalar(1)
            }
            var normalTexture: USDTextureExport?
            let normalStrength = material.normal.intensity
            if !geometryOnly, case .texture = material.normal.contents {
                guard packagesTextures else { throw .unsupported("Textured USD export requires .usdz output") }
                guard material.lightingModel != .unlit else { throw .unsupported("USDZ unlit normal maps") }
                guard mesh.stream(.textureCoordinate(0)) != nil else { throw USDRead.invalid("USDZ normal map requires UV0") }
                guard normalStrength >= 0, (normalStrength * 2).isFinite else { throw USDRead.invalid("Invalid normal strength") }
                var property = material.normal
                property.intensity = 1
                normalTexture = try USDTextureExport(property)
                constants.normal = MaterialProperty()
            }
            var occlusionTexture: USDTextureExport?
            let occlusionStrength = material.ambientOcclusion.intensity
            if !geometryOnly, case .texture = material.ambientOcclusion.contents {
                guard packagesTextures else { throw .unsupported("Textured USD export requires .usdz output") }
                guard material.lightingModel != .unlit else { throw .unsupported("USDZ unlit occlusion maps") }
                guard mesh.stream(.textureCoordinate(0)) != nil else { throw USDRead.invalid("USDZ occlusion map requires UV0") }
                guard occlusionStrength.isFinite, (0...1).contains(occlusionStrength) else { throw USDRead.invalid("Invalid occlusion strength") }
                var property = material.ambientOcclusion
                property.intensity = 1
                occlusionTexture = try USDTextureExport(property)
                constants.ambientOcclusion = MaterialProperty()
            }
            // Every mesh gets a material, the default one too: SceneKit draws it white, where USD leaves an unbound
            // mesh to the renderer's fallback.
            let preview = !geometryOnly ? try USDPreviewMaterial(constants, nodeOpacity: opacity) : nil
            var faces: [SIMD3<Int>] = []
            for triangle in mesh.triangles(in: submesh) {
                if triangle.x == triangle.y || triangle.y == triangle.z || triangle.z == triangle.x { continue }
                let normal = (positions[triangle.y] - positions[triangle.x]).cross(positions[triangle.z] - positions[triangle.x])
                guard normal.x.isFinite, normal.y.isFinite, normal.z.isFinite else { throw USDRead.invalid("USD triangle arithmetic overflow") }
                if normal.lengthSquared == 0 { continue }
                faces.append(triangle)
            }
            if faces.isEmpty { continue }
            // Submeshes with the same material share one subset and material, as SceneKit's elements do.
            if let index = parts.firstIndex(where: { $0.material == material }) {
                parts[index].faces += faces
                continue
            }
            parts.append(MeshPart(faces: faces, material: material, preview: preview, texture: texture, emissionTexture: emissionTexture,
                                  packedTexture: packedTexture, normalTexture: normalTexture, occlusionTexture: occlusionTexture,
                                  normalStrength: normalStrength, occlusionStrength: occlusionStrength, name: submesh.name))
        }
        guard !parts.isEmpty else { return }
        // A single-material mesh takes its submesh's name, else the geometry's; subsets take their submeshes'.
        let sourceName = parts.count == 1 ? parts[0].name ?? geometry.name : geometry.name
        let meshName = sourceName.flatMap { USDALexer.isIdentifier($0) && !reservedNames.contains($0) ? $0 : nil } ?? "Mesh"
        // `doubleSided` belongs to a whole USD mesh: materials that disagree on it get a mesh each.
        let groups = [parts.filter { !$0.material.isDoubleSided }, parts.filter { $0.material.isDoubleSided }].filter { !$0.isEmpty }
        for (index, group) in groups.enumerated() {
            try writeMesh(group, mesh: mesh, name: index == 0 ? meshName : meshName + "_\(index)",
                          displayName: index == 0 ? sourceName : nil, parentPath: parentPath, depth: depth)
        }
    }

    /// One USD mesh of a geometry's parts: the vertices their faces use, identical ones welded, and a subset per
    /// part when there are several.
    private mutating func writeMesh(_ parts: [MeshPart], mesh: MeshBuffer, name meshName: String, displayName sourceName: String?,
                                    parentPath: String, depth: Int) throws(SceneFormatError) {
        let positions = mesh.positions
        let normals = mesh.stream(.normal), uvs = mesh.stream(.textureCoordinate(0))
        let tangents = mesh.stream(.tangent)
        var remap: [Int: Int] = [:], welded: [[UInt32]: Int] = [:], vertices: [Int] = []
        for part in parts {
            for face in part.faces {
                for vertex in [face.x, face.y, face.z] where remap[vertex] == nil {
                    var key = [positions[vertex].x, positions[vertex].y, positions[vertex].z].map(\.bitPattern)
                    if let normals { key += normals.data[vertex * 3..<vertex * 3 + 3].map(\.bitPattern) }
                    if let uvs { key += uvs.data[vertex * 2..<vertex * 2 + 2].map(\.bitPattern) }
                    if let tangents { key += tangents.data[vertex * 4..<vertex * 4 + 4].map(\.bitPattern) }
                    if let existing = welded[key] { remap[vertex] = existing; continue }
                    welded[key] = vertices.count
                    remap[vertex] = vertices.count
                    vertices.append(vertex)
                }
            }
        }
        let meshPath = parentPath + "/" + meshName
        let materialPaths = parts.indices.map { meshPath + (parts.count == 1 ? "/Material" : "/Material_\($0)") }
        line("def Mesh \"\(meshName)\" (", depth: depth)
        if let name = sourceName, name != meshName { line("displayName = \(try quoted(name))", depth: depth + 1) }
        if parts.count == 1, parts[0].preview != nil { line("apiSchemas = [\"MaterialBindingAPI\"]", depth: depth + 1) }
        line(")", depth: depth)
        line("{", depth: depth)
        let indent = depth + 1
        line("uniform token subdivisionScheme = \"none\"", depth: indent)
        line("uniform token orientation = \"rightHanded\"", depth: indent)
        line("bool doubleSided = \(parts[0].material.isDoubleSided ? "true" : "false")", depth: indent)
        line("point3f[] points = [\(vertices.map { tuple([positions[$0].x, positions[$0].y, positions[$0].z]) }.joined(separator: ", "))]", depth: indent)
        let faceCount = parts.reduce(0) { $0 + $1.faces.count }
        line("int[] faceVertexCounts = [\(Array(repeating: "3", count: faceCount).joined(separator: ", "))]", depth: indent)
        let indices = parts.flatMap { $0.faces.flatMap { [remap[$0.x]!, remap[$0.y]!, remap[$0.z]!] } }
        line("int[] faceVertexIndices = [\(indices.map(String.init).joined(separator: ", "))]", depth: indent)
        if let normals {
            let values = vertices.map { tuple(Array(normals.data[$0 * 3..<$0 * 3 + 3])) }
            line("normal3f[] normals = [\(values.joined(separator: ", "))] (interpolation = \"vertex\")", depth: indent)
        }
        if let uvs {
            let values = vertices.map { tuple([uvs.data[$0 * 2], 1 - uvs.data[$0 * 2 + 1]]) }
            line("texCoord2f[] primvars:st = [\(values.joined(separator: ", "))] (interpolation = \"vertex\")", depth: indent)
        }
        if let tangents {
            // The frame's side in w, as the decoder reads it.
            let values = vertices.map { tuple(Array(tangents.data[$0 * 4..<$0 * 4 + 4])) }
            line("float4[] primvars:tangents = [\(values.joined(separator: ", "))] (interpolation = \"vertex\")", depth: indent)
        }
        if parts.count == 1 {
            if parts[0].preview != nil { line("rel material:binding = <\(materialPaths[0])>", depth: indent) }
        } else {
            line("uniform token subsetFamily:materialBind:familyType = \"partition\"", depth: indent)
            var start = 0
            var subsetNames = Set<String>()
            for (index, part) in parts.enumerated() {
                var subsetName = "Subset_\(index)"
                if let name = part.name, USDALexer.isIdentifier(name), !name.hasPrefix("Material_"), name != "Material",
                   !subsetNames.contains(name), parts.filter({ $0.name == name }).count == 1 { subsetName = name }
                subsetNames.insert(subsetName)
                line("def GeomSubset \"\(subsetName)\" (", depth: indent)
                if part.preview != nil { line("apiSchemas = [\"MaterialBindingAPI\"]", depth: indent + 1) }
                line(")", depth: indent)
                line("{", depth: indent)
                line("uniform token elementType = \"face\"", depth: indent + 1)
                line("uniform token familyName = \"materialBind\"", depth: indent + 1)
                line("int[] indices = [\((start..<start + part.faces.count).map(String.init).joined(separator: ", "))]", depth: indent + 1)
                if part.preview != nil { line("rel material:binding = <\(materialPaths[index])>", depth: indent + 1) }
                line("}", depth: indent)
                start += part.faces.count
            }
        }
        for (index, part) in parts.enumerated() {
            guard let preview = part.preview else { continue }
            try writeMaterial(part, preview: preview, path: materialPaths[index], depth: indent)
        }
        line("}", depth: depth)
    }

    /// A submesh's triangles and its Preview Surface material, with the textures it samples.
    private struct MeshPart {
        var faces: [SIMD3<Int>]
        let material: MaterialDescriptor
        let preview: USDPreviewMaterial?
        let texture, emissionTexture, packedTexture, normalTexture, occlusionTexture: USDTextureExport?
        let normalStrength, occlusionStrength: Float
        /// The first merged submesh's name.
        let name: String?
    }

    private mutating func writeMaterial(_ part: MeshPart, preview: USDPreviewMaterial, path materialPath: String, depth indent: Int) throws(SceneFormatError) {
        let material = part.material
        let (texture, emissionTexture, packedTexture, normalTexture, occlusionTexture) =
            (part.texture, part.emissionTexture, part.packedTexture, part.normalTexture, part.occlusionTexture)
        let (normalStrength, occlusionStrength) = (part.normalStrength, part.occlusionStrength)
        let name = String(materialPath.split(separator: "/").last!)
        line("def Material \"\(name)\" (", depth: indent)
        if let name = material.name { line("displayName = \(try quoted(name))", depth: indent + 1) }
        line(")", depth: indent)
        line("{", depth: indent)
        line("token outputs:surface.connect = <\(materialPath)/Shader.outputs:surface>", depth: indent + 1)
        line("def Shader \"Shader\"", depth: indent + 1)
        line("{", depth: indent + 1)
        let shaderDepth = indent + 2
        line("uniform token info:id = \"UsdPreviewSurface\"", depth: shaderDepth)
        if texture != nil, material.lightingModel != .unlit {
            line("color3f inputs:diffuseColor.connect = <\(materialPath)/DiffuseTexture.outputs:rgb>", depth: shaderDepth)
        } else {
            line("color3f inputs:diffuseColor = \(tuple([preview.diffuse.x, preview.diffuse.y, preview.diffuse.z]))", depth: shaderDepth)
        }
        if texture != nil, material.lightingModel == .unlit {
            line("color3f inputs:emissiveColor.connect = <\(materialPath)/DiffuseTexture.outputs:rgb>", depth: shaderDepth)
        } else if emissionTexture != nil {
            line("color3f inputs:emissiveColor.connect = <\(materialPath)/EmissionTexture.outputs:rgb>", depth: shaderDepth)
        } else {
            line("color3f inputs:emissiveColor = \(tuple([preview.emission.x, preview.emission.y, preview.emission.z]))", depth: shaderDepth)
        }
        if packedTexture != nil {
            line("float inputs:metallic.connect = <\(materialPath)/MetallicRoughnessTexture.outputs:b>", depth: shaderDepth)
            line("float inputs:roughness.connect = <\(materialPath)/MetallicRoughnessTexture.outputs:g>", depth: shaderDepth)
        } else {
            line("float inputs:metallic = \(preview.metallic)", depth: shaderDepth)
            line("float inputs:roughness = \(preview.roughness)", depth: shaderDepth)
        }
        if texture != nil, material.alphaMode != .opaque {
            line("float inputs:opacity.connect = <\(materialPath)/DiffuseTexture.outputs:a>", depth: shaderDepth)
        } else {
            line("float inputs:opacity = \(preview.opacity)", depth: shaderDepth)
        }
        line("float inputs:opacityThreshold = \(preview.opacityThreshold)", depth: shaderDepth)
        if normalTexture != nil {
            line("normal3f inputs:normal.connect = <\(materialPath)/NormalTexture.outputs:rgb>", depth: shaderDepth)
        }
        if occlusionTexture != nil {
            line("float inputs:occlusion.connect = <\(materialPath)/OcclusionTexture.outputs:r>", depth: shaderDepth)
        }
        if material.lightingModel == .unlit { line("float inputs:ior = 1", depth: shaderDepth) }
        line("token outputs:surface", depth: shaderDepth)
        line("}", depth: indent + 1)
        if let texture {
            let color = material.lightingModel == .unlit ? preview.emission : preview.diffuse
            try textureShaders(texture, name: "DiffuseTexture", scale: [color.x, color.y, color.z, preview.opacity],
                               writeUVReader: true, materialPath: materialPath, depth: indent + 1)
        }
        if let emissionTexture {
            try textureShaders(emissionTexture, name: "EmissionTexture", scale: [preview.emission.x, preview.emission.y, preview.emission.z, 1],
                               writeUVReader: texture == nil, materialPath: materialPath, depth: indent + 1)
        }
        if let packedTexture {
            try textureShaders(packedTexture, name: "MetallicRoughnessTexture", scale: [1, preview.roughness, preview.metallic, 1],
                               writeUVReader: texture == nil && emissionTexture == nil, materialPath: materialPath,
                               depth: indent + 1, colorSpace: "raw")
        }
        if let normalTexture {
            // Standard signed decoding: USD, glTF and the engine share +Y toward the image top.
            try textureShaders(normalTexture, name: "NormalTexture", scale: [2 * normalStrength, 2 * normalStrength, 2, 1],
                               writeUVReader: texture == nil && emissionTexture == nil && packedTexture == nil,
                               materialPath: materialPath, depth: indent + 1, colorSpace: "raw",
                               bias: [-normalStrength, -normalStrength, -1, 0])
        }
        if let occlusionTexture {
            // Match mix(1, red, strength) without altering shared ORM image pixels.
            try textureShaders(occlusionTexture, name: "OcclusionTexture", scale: [occlusionStrength, 1, 1, 1],
                               writeUVReader: texture == nil && emissionTexture == nil && packedTexture == nil && normalTexture == nil,
                               materialPath: materialPath, depth: indent + 1, colorSpace: "raw",
                               bias: [1 - occlusionStrength, 0, 0, 0])
        }
        line("}", depth: indent)
    }

    private mutating func textureShaders(_ texture: USDTextureExport, name: String, scale: [Float],
                                         writeUVReader: Bool, materialPath: String, depth: Int, colorSpace: String = "sRGB", bias: [Float]? = nil) throws(SceneFormatError) {
        let path: String
        if let existing = imagePaths[texture.image] { path = existing }
        else {
            path = textureDirectory + "/diffuse_\(textures.count).png"
            let bytes = try PNGEncoder.encode(texture.image)
            textures.append(.init(path: path, data: bytes))
            imagePaths[texture.image] = path
        }
        if writeUVReader {
            line("def Shader \"UVReader\"", depth: depth)
            line("{", depth: depth)
            line("uniform token info:id = \"UsdPrimvarReader_float2\"", depth: depth + 1)
            line("string inputs:varname = \"st\"", depth: depth + 1)
            line("float2 outputs:result", depth: depth + 1)
            line("}", depth: depth)
        }
        var uvSource = "UVReader"
        if texture.uvScale != SIMD2(repeating: 1) || texture.uvTranslation != .zero {
            uvSource = name + "Transform"
            line("def Shader \"\(uvSource)\"", depth: depth)
            line("{", depth: depth)
            line("uniform token info:id = \"UsdTransform2d\"", depth: depth + 1)
            line("float2 inputs:in.connect = <\(materialPath)/UVReader.outputs:result>", depth: depth + 1)
            line("float2 inputs:scale = \(tuple([texture.uvScale.x, texture.uvScale.y]))", depth: depth + 1)
            line("float2 inputs:translation = \(tuple([texture.uvTranslation.x, texture.uvTranslation.y]))", depth: depth + 1)
            line("float2 outputs:result", depth: depth + 1)
            line("}", depth: depth)
        }
        line("def Shader \"\(name)\"", depth: depth)
        line("{", depth: depth)
        line("uniform token info:id = \"UsdUVTexture\"", depth: depth + 1)
        line("asset inputs:file = @\(path)@", depth: depth + 1)
        line("token inputs:sourceColorSpace = \"\(colorSpace)\"", depth: depth + 1)
        line("float2 inputs:st.connect = <\(materialPath)/\(uvSource).outputs:result>", depth: depth + 1)
        line("token inputs:wrapS = \"\(texture.wrapS)\"", depth: depth + 1)
        line("token inputs:wrapT = \"\(texture.wrapT)\"", depth: depth + 1)
        if let minFilter = texture.minFilter { line("token inputs:minFilter = \"\(minFilter)\"", depth: depth + 1) }
        line("float4 inputs:scale = \(tuple(scale))", depth: depth + 1)
        if let bias { line("float4 inputs:bias = \(tuple(bias))", depth: depth + 1) }
        line("float3 outputs:rgb", depth: depth + 1)
        line("float outputs:a", depth: depth + 1)
        if colorSpace == "raw" {
            line("float outputs:r", depth: depth + 1)
            line("float outputs:g", depth: depth + 1)
            line("float outputs:b", depth: depth + 1)
        }
        line("}", depth: depth)
    }

    private func tuple(_ values: [Float]) -> String { "(" + values.map { String($0) }.joined(separator: ", ") + ")" }

    private func quoted(_ value: String) throws(SceneFormatError) -> String {
        var result = "\""
        for scalar in value.unicodeScalars {
            switch scalar.value {
            case 34: result += "\\\""
            case 92: result += "\\\\"
            case 10: result += "\\n"
            case 13: result += "\\r"
            case 9: result += "\\t"
            case 0..<32, 127: throw .unsupported("Control character in USD display name")
            default: result.unicodeScalars.append(scalar)
            }
        }
        return result + "\""
    }
}

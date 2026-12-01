#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif
import SceneCore
import SceneFormats
import SceneUSD

// Saving assets (`exportAssetToURL:`), each format as SceneFormats' document written out, laid out as Model I/O
// writes it. Meshes are written in their asset's space: each one's global transform is applied to its positions, but
// not its normals, as in Model I/O.

extension ModelAsset {

    /// Writes the asset in the format of `url`'s extension, with any files that go with it (an OBJ file's material
    /// library, a PLY file per submesh) beside it.
    public func export(to url: URL) throws(ModelIOError) {
        let files = try exportedFiles(named: url.deletingPathExtension().lastPathComponent, fileExtension: url.pathExtension)
        let directory = url.deletingLastPathComponent()
        for file in files {
            do { try Data(file.bytes).write(to: directory.appendingPathComponent(file.name)) } catch {
                throw .invalidArgument("Cannot write \(file.name): \(error)")
            }
        }
    }

    /// The files `export(to:)` writes for a file named `stem` with `fileExtension`: names and bytes.
    public func exportedFiles(named stem: String, fileExtension: String) throws(ModelIOError) -> [(name: String, bytes: [UInt8])] {
        let meshes = childObjects(of: ModelMesh.self).map { ($0, ModelTransform.globalTransform(of: $0, at: 0)) }
        switch fileExtension.lowercased() {
        case "obj":
            let (document, library) = OBJExport.documents(meshes, stem: stem)
            return [("\(stem).obj", document.serialized(smoothingOff: true)), ("\(stem).mtl", library.serialized())]
        case "ply":
            return PLYExport.files(meshes, stem: stem)
        case "stl":
            return [("\(stem).stl", STLExport.document(meshes, name: stem).serialized(binary: true))]
        case "usda":
            var export = USDExport(asset: self, stem: stem)
            do { return [("\(stem).\(fileExtension)", try export.layer().usda())] } catch { throw .malformed("\(error)") }
        case "usd", "usdc":
            var export = USDExport(asset: self, stem: stem)
            do { return [("\(stem).\(fileExtension)", try export.layer().crate())] } catch { throw .malformed("\(error)") }
        case "abc": throw .unsupported("Alembic")
        default: throw .unsupported("Exporting .\(fileExtension)")
        }
    }
}

/// A mesh's polygons as lists of indices, quads and variable topology kept.
private func polygons(_ submesh: ModelSubmesh) -> [[Int]] {
    ModelMesh.polygons(of: submesh)
}

private func transformed(_ mesh: ModelMesh, _ matrix: Matrix4x4) -> (positions: [SIMD3<Float>], normals: [SIMD3<Float>]?) {
    let positions = (mesh.attributeValues(named: VertexAttributeName.position) ?? []).map { matrix.transformPoint($0.xyz) }
    // Model I/O writes normals as they are, untransformed.
    let normals = mesh.attributeValues(named: VertexAttributeName.normal)?.map(\.xyz)
    return (positions, normals)
}

// MARK: - OBJ

/// Model I/O's OBJ export: `# Apple ModelIO OBJ File: <stem>` and `mtllib <stem>.mtl`, then for each submesh `g` and
/// its name, its distinct positions, normals and texture coordinates in the order its faces meet them, `usemtl`, its
/// faces and `s off`. Positions carry their colors when the mesh has them.
enum OBJExport {
    static func documents(_ meshes: [(ModelMesh, Matrix4x4)], stem: String) -> (OBJDocument, MTLDocument) {
        var document = OBJDocument()
        document.comments = ["Apple ModelIO OBJ File: \(stem)"]
        document.materialLibraries = ["\(stem).mtl"]
        document.groups = []
        var library = MTLDocument(comments: ["Apple ModelI/O MTL File: \(stem).mtl"])
        var written: Set<ObjectIdentifier> = []
        for (mesh, matrix) in meshes {
            let (positions, normals) = transformed(mesh, matrix)
            let coordinates = mesh.attributeValues(named: VertexAttributeName.textureCoordinate)
            let colors = mesh.attributeValues(named: VertexAttributeName.color)
            for submesh in mesh.submeshes {
                document.groups.append(OBJDocument.Group(name: submesh.name))
                let group = document.groups.count - 1
                var positionIndex: [SIMD3<Float>: Int] = [:], normalIndex: [SIMD3<Float>: Int] = [:]
                var coordinateIndex: [SIMD2<Float>: Int] = [:]
                for polygon in polygons(submesh) {
                    let corners = polygon.compactMap { vertex -> OBJDocument.Corner? in
                        guard vertex < positions.count else { return nil }
                        let p = positionIndex[positions[vertex]] ?? {
                            document.positions.append(positions[vertex])
                            document.colors.append(colors.map { $0[vertex].xyz })
                            positionIndex[positions[vertex]] = document.positions.count - 1
                            return document.positions.count - 1
                        }()
                        var n = -1, t = -1
                        if let normals, vertex < normals.count {
                            n = normalIndex[normals[vertex]] ?? {
                                document.normals.append(normals[vertex])
                                normalIndex[normals[vertex]] = document.normals.count - 1
                                return document.normals.count - 1
                            }()
                        }
                        if let coordinates, vertex < coordinates.count {
                            let uv = SIMD2(coordinates[vertex].x, coordinates[vertex].y)
                            t = coordinateIndex[uv] ?? {
                                document.textureCoordinates.append(uv)
                                coordinateIndex[uv] = document.textureCoordinates.count - 1
                                return document.textureCoordinates.count - 1
                            }()
                        }
                        return OBJDocument.Corner(position: p, textureCoordinate: t, normal: n)
                    }
                    document.faces.append(OBJDocument.Face(corners: corners, group: group, material: submesh.material?.name))
                }
                if let material = submesh.material, written.insert(ObjectIdentifier(material)).inserted {
                    library.materials.append(Self.material(material))
                }
            }
        }
        return (document, library)
    }

    /// A material's MTL statements in Model I/O's order: `Kd`, `Ka`, `Ks`, `d`, `ao`, `Ns`, then the physically
    /// plausible values by Model I/O's MTL names.
    static func material(_ material: ModelMaterial) -> MTLDocument.Material {
        func values(_ property: ModelMaterialProperty) -> String {
            switch property.type {
            case .color:
                let c = property.color ?? .zero
                return "\(c.x.gText) \(c.y.gText) \(c.z.gText)"
            case .float3, .float4:
                let v = property.float3Value
                return "\(v.x.gText) \(v.y.gText) \(v.z.gText)"
            case .string: return property.stringValue ?? ""
            default: return property.floatValue.gText
            }
        }
        var statements: [MTLDocument.Statement] = []
        func add(_ keyword: String, _ semantic: MaterialSemantic) {
            if let property = material.property(with: semantic) { statements.append(.init(keyword: keyword, arguments: values(property))) }
        }
        add("Kd", .baseColor)
        add("Ka", .emission)
        add("Ks", .specular)
        add("d", .opacity)
        add("ao", .ambientOcclusion)
        add("Ns", .specularExponent)
        for (keyword, semantic) in [("subsurface", MaterialSemantic.subsurface), ("metallic", .metallic),
                                    ("specularTint", .specularTint), ("roughness", .roughness),
                                    ("anisotropicRotation", .anisotropicRotation), ("sheen", .sheen), ("sheenTint", .sheenTint),
                                    ("clearCoat", .clearcoat), ("clearCoatGloss", .clearcoatGloss)] {
            add(keyword, semantic)
        }
        return MTLDocument.Material(name: material.name, statements: statements)
    }
}

// MARK: - PLY

/// Model I/O's PLY export: ASCII, a file per submesh (`<stem>_1.ply`, … when there's more than one), each with every
/// vertex of its mesh, as float positions and, for a mesh with colors, uchar red, green and blue, and its own
/// triangles. The first line is `ply ` with a trailing space and the comment names the mesh and submesh number.
enum PLYExport {
    static func files(_ meshes: [(ModelMesh, Matrix4x4)], stem: String) -> [(name: String, bytes: [UInt8])] {
        var documents: [(String, PLYDocument)] = []
        for (mesh, matrix) in meshes {
            let (positions, _) = transformed(mesh, matrix)
            let colors = mesh.attributeValues(named: VertexAttributeName.color)
            for (index, submesh) in mesh.submeshes.enumerated() {
                var properties = [PLYDocument.Property(name: "x", type: .float), PLYDocument.Property(name: "y", type: .float),
                                  PLYDocument.Property(name: "z", type: .float)]
                var columns: [PLYDocument.Column] = (0..<3).map { axis in .scalars(positions.map { Double($0[axis]) }) }
                if let colors {
                    for (axis, name) in ["red", "green", "blue"].enumerated() {
                        properties.append(PLYDocument.Property(name: name, type: .uchar))
                        columns.append(.scalars(colors.map { Double((min(max($0[axis], 0), 1) * 255).rounded()) }))
                    }
                }
                let triangles = (submesh.triangleIndices ?? []).map(Double.init)
                let faces = stride(from: 0, to: triangles.count - 2, by: 3).map { Array(triangles[$0..<$0 + 3]) }
                let document = PLYDocument(format: .ascii, comments: ["object: \(mesh.name)\(index + 1)"], elements: [
                    PLYDocument.Element(name: "vertex", count: positions.count, properties: properties, columns: columns),
                    PLYDocument.Element(name: "face", count: faces.count,
                                        properties: [PLYDocument.Property(name: "vertex_index", type: .int, countType: .uchar)],
                                        columns: [.lists(faces)]),
                ])
                documents.append((mesh.name, document))
            }
        }
        if documents.count == 1 { return [("\(stem).ply", documents[0].1.serialized(magic: "ply "))] }
        return documents.enumerated().map { ("\(stem)_\($0.offset + 1).ply", $0.element.1.serialized(magic: "ply ")) }
    }
}

// MARK: - STL

/// Model I/O's STL export: binary, the header the file's name padded with spaces, every triangle of every submesh
/// with a zero normal.
enum STLExport {
    static func document(_ meshes: [(ModelMesh, Matrix4x4)], name: String) -> STLDocument {
        var facets: [STLDocument.Facet] = []
        for (mesh, matrix) in meshes {
            let (positions, _) = transformed(mesh, matrix)
            for submesh in mesh.submeshes {
                let triangles = (submesh.triangleIndices ?? []).map(Int.init)
                for t in stride(from: 0, to: triangles.count - 2, by: 3)
                where triangles[t..<t + 3].allSatisfy({ $0 < positions.count }) {
                    facets.append(STLDocument.Facet(normal: .zero, vertices: (positions[triangles[t]], positions[triangles[t + 1]],
                                                                               positions[triangles[t + 2]])))
                }
            }
        }
        return STLDocument(name: name, facets: facets, isBinary: true)
    }
}

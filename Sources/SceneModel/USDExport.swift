#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif
import SceneCore
import SceneFormats
import SceneUSD

/// Model I/O's USD export, as a layer for SceneUSD's writer.
///
/// - The layer's default prim is an Xform named for the file, a `component` with its name as asset info, holding a
///   `Geom` scope with the objects and a `Materials` scope. The layer records Model I/O's creator string, the up
///   axis, and the time range when the asset has one.
/// - Objects with a transform are Xforms and those without, lights among them, Scopes. A transform is written as
///   `xformOp:transform`, sampled at its key times when it has more than one.
/// - A mesh with one submesh is a Mesh bound to its material, with its extent. A mesh with several is an Xform bound
///   to the last submesh's material, with a Mesh per submesh. A Mesh holds the vertices its faces use, in the order
///   they're first used, or every vertex when the submesh keeps its topology; and normals, texture coordinates and
///   colors as `vertex` primvars.
/// - Materials are Preview Surfaces with the diffuse and emissive colors and, for physically plausible ones,
///   clearcoat, metallic, opacity and roughness. Textures aren't written.
///
/// Model I/O orders each Mesh's vertices by a hash table's iteration, which this doesn't reproduce.
struct USDExport {
    let asset: ModelAsset
    let stem: String
    private let root: String
    private let timeCodesPerSecond: Double
    private var materials: [(material: ModelMaterial, name: String)] = []

    init(asset: ModelAsset, stem: String) {
        self.asset = asset
        self.stem = stem
        root = Self.identifier(stem)
        timeCodesPerSecond = asset.frameInterval > 0 ? 1 / asset.frameInterval : 24
    }

    mutating func layer() -> USDLayerWriter {
        var metadata: [String: USDValue] = [
            "customLayerData": .dictionary(["creator": USDTypedValue(typeName: "string", value: .string("Model IO export preview 1.10"))]),
            "defaultPrim": .string(root),
            "upAxis": .string(asset.upAxis.z > asset.upAxis.y ? "Z" : "Y"),
        ]
        if asset.endTime > asset.startTime {
            metadata["startTimeCode"] = Self.number(asset.startTime * timeCodesPerSecond)
            metadata["endTimeCode"] = Self.number(asset.endTime * timeCodesPerSecond)
            metadata["timeCodesPerSecond"] = Self.number(timeCodesPerSecond)
        }
        var geometry: [USDPrim] = []
        var names = Set<String>()
        for index in 0..<asset.count {
            guard let object = asset[index] else { continue }
            geometry.append(prim(object, parent: "/\(root)/Geom", names: &names))
        }
        var children = [Self.prim("Geom", parent: "/\(root)", type: "Scope", children: geometry)]
        if !materials.isEmpty {
            let path = "/\(root)/Materials"
            children.append(Self.prim("Materials", parent: "/\(root)", type: "Scope",
                                      children: materials.map { material($0.material, name: $0.name, parent: path) }))
        }
        let top = Self.prim(root, parent: "", type: "Xform", metadata: [
            "assetInfo": .dictionary(["name": USDTypedValue(typeName: "string", value: .string(stem))]),
            "kind": .string("component"),
        ], children: children)
        return USDLayerWriter(metadata: metadata, rootPrims: [top])
    }

    // MARK: Objects

    private mutating func prim(_ object: ModelObject, parent: String, names: inout Set<String>) -> USDPrim {
        let name = Self.unique(Self.identifier(object.name), in: &names)
        let path = parent + "/" + name
        var properties = object.transform.map(transformProperties) ?? []
        var metadata: [String: USDValue] = [:]
        var type = object.transform == nil ? "Scope" : "Xform"
        var children: [USDPrim] = []
        var childNames = Set<String>()
        if let mesh = object as? ModelMesh, !mesh.submeshes.isEmpty {
            metadata["apiSchemas"] = .array([.string("MaterialBindingAPI")])
            // Every submesh's material is written, though only the last is bound.
            for submesh in mesh.submeshes { _ = materialName(submesh) }
            if mesh.submeshes.count == 1 {
                type = "Mesh"
                properties += meshProperties(mesh, mesh.submeshes[0], extent: true)
                if let binding = binding(mesh.submeshes[0]) { properties.append(binding) }
            } else {
                type = "Xform"
                if let binding = binding(mesh.submeshes[mesh.submeshes.count - 1]) { properties.append(binding) }
                for submesh in mesh.submeshes {
                    let submeshName = Self.unique(Self.identifier(submesh.name), in: &childNames)
                    children.append(Self.prim(submeshName, parent: path, type: "Mesh",
                                              properties: meshProperties(mesh, submesh, extent: false)))
                }
            }
        } else if let camera = object as? ModelCamera {
            type = "Camera"
            properties += [
                Self.attribute("clippingRange", "float2", .tuple([Self.number(camera.nearVisibilityDistance),
                                                                  Self.number(camera.farVisibilityDistance)])),
                Self.attribute("focalLength", "float", Self.number(camera.focalLength)),
                Self.attribute("horizontalAperture", "float", Self.number(camera.sensorVerticalAperture * camera.sensorAspect)),
                Self.attribute("verticalAperture", "float", Self.number(camera.sensorVerticalAperture)),
            ]
        }
        for child in object.childList { children.append(prim(child, parent: path, names: &childNames)) }
        return Self.prim(name, parent: parent, type: type, metadata: metadata,
                         properties: properties.sorted { $0.name < $1.name }, children: children)
    }

    private func transformProperties(_ transform: any ModelTransformComponent) -> [USDProperty] {
        let keys = transform.keyTimes
        var property: USDProperty
        if keys.count > 1 {
            property = USDProperty(name: "xformOp:transform", kind: .attribute, typeName: "matrix4d", value: nil, metadata: [:],
                                   timeSamples: keys.map { time in
                                       USDTimeSample(time: Self.timeCode(time * timeCodesPerSecond),
                                                     value: Self.matrix(transform.localTransform(at: time)))
                                   })
        } else {
            property = Self.attribute("xformOp:transform", "matrix4d", Self.matrix(transform.localTransform(at: keys.first ?? 0)))
        }
        return [property, Self.attribute("xformOpOrder", "token[]", .array([.string("xformOp:transform")]), uniform: true)]
    }

    // MARK: Meshes

    private func meshProperties(_ mesh: ModelMesh, _ submesh: ModelSubmesh, extent: Bool) -> [USDProperty] {
        let faces = ModelMesh.polygons(of: submesh)
        var vertices: [Int]
        var indices: [Int]
        if submesh.topology != nil {
            vertices = Array(0..<mesh.vertexCount)
            indices = faces.flatMap { $0 }
        } else {
            vertices = []
            var numbers: [Int: Int] = [:]
            indices = faces.flatMap { $0 }.map { vertex in
                if let number = numbers[vertex] { return number }
                numbers[vertex] = vertices.count
                vertices.append(vertex)
                return vertices.count - 1
            }
        }
        func values(_ name: String) -> [SIMD4<Float>]? {
            guard let all = mesh.attributeValues(named: name) else { return nil }
            return vertices.map { all.indices.contains($0) ? all[$0] : .zero }
        }
        func tuples(_ list: [SIMD4<Float>], _ count: Int) -> USDValue {
            .array(list.map { v in .tuple((0..<count).map { Self.number(v[$0]) }) })
        }
        let vertexInterpolation: [String: USDValue] = ["interpolation": .string("vertex")]
        let positions = values(VertexAttributeName.position) ?? []
        var properties = [
            Self.attribute("faceVertexCounts", "int[]", .array(faces.map { .number(String($0.count)) })),
            Self.attribute("faceVertexIndices", "int[]", .array(indices.map { .number(String($0)) })),
            Self.attribute("points", "point3f[]", tuples(positions, 3)),
            Self.attribute("subdivisionScheme", "token", .string("none"), uniform: true),
        ]
        if extent {
            let bounds = mesh.boundingBox
            properties.append(Self.attribute("extent", "float3[]", .array([
                .tuple([Self.number(bounds.min.x), Self.number(bounds.min.y), Self.number(bounds.min.z)]),
                .tuple([Self.number(bounds.max.x), Self.number(bounds.max.y), Self.number(bounds.max.z)]),
            ])))
        }
        if let normals = values(VertexAttributeName.normal) {
            properties.append(Self.attribute("normals", "normal3f[]", tuples(normals, 3)))
        }
        if let coordinates = values(VertexAttributeName.textureCoordinate) {
            properties.append(Self.attribute("primvars:st", "float2[]", tuples(coordinates, 2), metadata: vertexInterpolation))
        }
        if let colors = values(VertexAttributeName.color) {
            properties.append(Self.attribute("primvars:displayColor", "color3f[]", tuples(colors, 3), metadata: vertexInterpolation))
        }
        return properties.sorted { $0.name < $1.name }
    }

    // MARK: Materials

    private mutating func materialName(_ submesh: ModelSubmesh) -> String? {
        guard let material = submesh.material else { return nil }
        if let known = materials.first(where: { $0.material === material }) { return known.name }
        // Model I/O numbers a repeated material name from 0, with no separator: `material`, `material0`.
        let base = Self.identifier(material.name)
        var name = base
        var number = 0
        while materials.contains(where: { $0.name == name }) {
            name = "\(base)\(number)"
            number += 1
        }
        materials.append((material, name))
        return name
    }

    private mutating func binding(_ submesh: ModelSubmesh) -> USDProperty? {
        guard let name = materialName(submesh) else { return nil }
        return USDProperty(name: "material:binding", kind: .relationship, typeName: nil, variability: .uniform,
                           value: .path("/\(root)/Materials/\(name)"), metadata: [:])
    }

    private func material(_ material: ModelMaterial, name: String, parent: String) -> USDPrim {
        let path = parent + "/" + name
        var inputs: [USDProperty] = []
        var textures: [USDPrim] = []
        /// A texture's file feeds an input through a UsdUVTexture reading the `st` primvar.
        func texture(_ name: String, file: String, color: Bool) {
            if textures.isEmpty {
                textures.append(Self.prim("uvReader_st", parent: path, type: "Shader", properties: [
                    Self.attribute("info:id", "token", .string("UsdPrimvarReader_float2"), uniform: true),
                    Self.attribute("inputs:varname", "token", .string("st")),
                    USDProperty(name: "outputs:result", kind: .attribute, typeName: "float2", value: nil, metadata: [:]),
                ]))
            }
            let shader = "\(name)_texture"
            let output = color ? "outputs:rgb" : "outputs:r"
            textures.append(Self.prim(shader, parent: path, type: "Shader", properties: [
                Self.attribute("info:id", "token", .string("UsdUVTexture"), uniform: true),
                Self.attribute("inputs:file", "asset", .asset(file)),
                USDProperty(name: "inputs:st.connect", kind: .attribute, typeName: "float2",
                            value: .path(path + "/uvReader_st.outputs:result"), metadata: [:]),
                Self.attribute("inputs:wrapS", "token", .string("repeat")),
                Self.attribute("inputs:wrapT", "token", .string("repeat")),
                USDProperty(name: output, kind: .attribute, typeName: color ? "float3" : "float", value: nil, metadata: [:]),
            ]))
            inputs.append(USDProperty(name: "inputs:\(name).connect", kind: .attribute, typeName: color ? "color3f" : "float",
                                      value: .path("\(path)/\(shader).\(output)"), metadata: [:]))
        }
        func input(_ name: String, _ property: ModelMaterialProperty?, color: Bool = false) {
            guard let property else { return }
            switch property.type {
            case .string, .url, .texture:
                let file = property.stringValue ?? property.urlValue?.lastPathComponent
                    ?? property.textureSamplerValue?.texture?.name
                if let file, !file.isEmpty { texture(name, file: file, color: color) }
            case .float: inputs.append(Self.attribute("inputs:" + name, "float", Self.number(property.floatValue)))
            case .float2:
                let v = property.float2Value
                inputs.append(Self.attribute("inputs:" + name, "float2", .tuple([Self.number(v.x), Self.number(v.y)])))
            case .float3:
                let v = property.float3Value
                inputs.append(Self.attribute("inputs:" + name, "float3", .tuple([Self.number(v.x), Self.number(v.y), Self.number(v.z)])))
            case .float4, .color:
                let v = property.type == .color ? property.color ?? property.float4Value : property.float4Value
                inputs.append(Self.attribute("inputs:" + name, "color4f", .tuple((0..<4).map { Self.number(v[$0]) })))
            default: break
            }
        }
        input("diffuseColor", material.property(with: .baseColor), color: true)
        input("emissiveColor", material.property(with: .emission), color: true)
        if let function = material.scatteringFunction as? PhysicallyPlausibleScatteringFunction {
            input("clearcoat", function.clearcoat)
            input("metallic", material.property(with: .metallic))
            input("roughness", material.property(with: .roughness))
            input("opacity", material.property(with: .opacity))
        }
        let shader = Self.prim("surfaceShader", parent: path, type: "Shader", properties: [
            Self.attribute("info:id", "token", .string("UsdPreviewSurface"), uniform: true),
        ] + inputs.sorted { $0.name < $1.name } + [
            USDProperty(name: "outputs:surface", kind: .attribute, typeName: "token", value: nil, metadata: [:]),
        ])
        return Self.prim(name, parent: parent, type: "Material", properties: [
            USDProperty(name: "outputs:surface.connect", kind: .attribute, typeName: "token",
                        value: .path(path + "/surfaceShader.outputs:surface"), metadata: [:]),
        ], children: [shader] + textures)
    }

    // MARK: Values

    static func prim(_ name: String, parent: String, type: String, metadata: [String: USDValue] = [:],
                     properties: [USDProperty] = [], children: [USDPrim] = []) -> USDPrim {
        USDPrim(name: name, path: parent + "/" + name, typeName: type, metadata: metadata, properties: properties, children: children)
    }

    static func attribute(_ name: String, _ type: String, _ value: USDValue, uniform: Bool = false,
                          metadata: [String: USDValue] = [:]) -> USDProperty {
        USDProperty(name: name, kind: .attribute, typeName: type, variability: uniform ? .uniform : .varying, value: value,
                    metadata: metadata)
    }

    static func number(_ value: Float) -> USDValue { .number(String(value)) }
    static func number(_ value: Double) -> USDValue { .number(String(value)) }

    static func timeCode(_ value: Double) -> Double {
        abs(value - value.rounded()) < 1e-9 ? value.rounded() : value
    }

    /// A matrix as USD's rows, which are this matrix's columns.
    static func matrix(_ matrix: Matrix4x4) -> USDValue {
        .tuple((0..<4).map { column in .tuple((0..<4).map { row in .number(String(Double(matrix[row: row, column: column]))) }) })
    }

    /// A valid prim name for `name`: other characters become underscores, and a leading digit gets one before it.
    static func identifier(_ name: String) -> String {
        var result = String(name.map { $0 == "_" || ($0.isASCII && ($0.isLetter || $0.isNumber)) ? $0 : "_" })
        if result.isEmpty || result.first!.isNumber { result = "_" + result }
        return result
    }

    static func unique(_ name: String, in names: inout Set<String>) -> String {
        var candidate = name
        var number = 1
        while names.contains(candidate) {
            candidate = "\(name)_\(number)"
            number += 1
        }
        names.insert(candidate)
        return candidate
    }
}

/// Model I/O's utilities (`MDLUtility`).
public enum ModelUtility {
    /// Packages a USD file as USDZ (`convertToUSDZ:writeToURL:`): its layer, saved as Crate, in a package as
    /// `<stem>.usdc`.
    public static func convertToUSDZ(_ source: URL, writeTo destination: URL) throws(ModelIOError) {
        let bytes: [UInt8]
        do { bytes = [UInt8](try Data(contentsOf: source)) } catch { throw .invalidArgument("Cannot read \(source.path): \(error)") }
        let package = try usdz(bytes, stem: source.deletingPathExtension().lastPathComponent,
                               directory: source.deletingLastPathComponent())
        do { try Data(package).write(to: destination) } catch { throw .invalidArgument("Cannot write \(destination.path): \(error)") }
    }

    /// The package `convertToUSDZ` writes for a USD layer's bytes. Layers the file composes are read from `directory`.
    public static func usdz(_ bytes: [UInt8], stem: String, directory: URL? = nil) throws(ModelIOError) -> [UInt8] {
        do {
            let stage = try USDStage(bytes: bytes) { path throws(SceneFormatError) in
                guard let directory, let data = try? Data(contentsOf: directory.appendingPathComponent(path)) else {
                    throw SceneFormatError.malformed("Cannot resolve \(path)", offset: nil)
                }
                return [UInt8](data)
            }
            let crate = try USDLayerWriter(stage: stage).crate()
            return try USDZArchive(entries: [USDZArchive.Entry(path: stem + ".usdc", data: crate)]).encoded()
        } catch {
            throw .malformed("\(error)")
        }
    }
}

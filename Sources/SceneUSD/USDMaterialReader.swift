import SceneCore
import SceneFormats

/// Resolves material bindings to Preview Surface constants and textures.
///
/// A gprim's material is the one UsdShade computes for the `preview` purpose: walking from the prim to the root,
/// the first binding found wins unless an ancestor's binding is `strongerThanDescendants`. At each prim, collection
/// bindings that include the gprim come before the direct binding. Preview bindings are looked for first, then
/// all-purpose ones. Connections are followed through node graph outputs and material and node graph interface
/// inputs to the shader outputs or values they resolve to.
///
/// Unless `strict`, inputs and graphs SceneGraph materials can't represent are left out (clearcoat, IOR, the
/// specular workflow, displacement, unsupported texture graphs), and a material with no universal surface output
/// is the default material. Strictly, each is an error.
struct USDMaterialReader {
    let stage: USDStage
    let archive: USDZArchive?
    var resourceLoader: SceneResourceLoader? = nil
    var strict = false
    private let cache = Cache()

    private final class Cache {
        var materials: [String: MaterialDescriptor?] = [:]
        var collections: [String: Collection] = [:]
    }

    init(stage: USDStage, archive: USDZArchive?, resourceLoader: SceneResourceLoader? = nil, strict: Bool = false) {
        self.stage = stage
        self.archive = archive
        self.resourceLoader = resourceLoader
        self.strict = strict
    }

    /// The material bound to the prim at `path`, or nil for none.
    func binding(on prim: USDPrim) throws(SceneFormatError) -> MaterialDescriptor? {
        guard let path = try boundMaterialPath(prim.path) else { return nil }
        if let cached = cache.materials[path] { return cached }
        let descriptor = try material(at: path)
        cache.materials[path] = descriptor
        return descriptor
    }

    /// The bound material's path, as `UsdShadeMaterialBindingAPI::ComputeBoundMaterial` finds it for `preview`.
    func boundMaterialPath(_ path: String) throws(SceneFormatError) -> String? {
        var chain: [USDPrim] = []
        var current = path
        while !current.isEmpty {
            if let prim = stage.prim(at: current) { chain.append(prim) }
            guard let slash = current.lastIndex(of: "/") else { break }
            current = String(current[..<slash])
        }
        for purpose in ["preview", ""] {
            var bound: String?
            for prim in chain {
                guard let (material, stronger) = try binding(at: prim, for: path, purpose: purpose) else { continue }
                if bound == nil || stronger { bound = material }
            }
            if let bound { return bound }
        }
        return nil
    }

    /// The binding `prim` authors for the prim at `path` and `purpose` (empty for all purposes): its material and
    /// whether it is stronger than descendants' bindings.
    private func binding(at prim: USDPrim, for path: String, purpose: String) throws(SceneFormatError) -> (String, Bool)? {
        func strength(_ binding: USDProperty) throws(SceneFormatError) -> Bool {
            guard let value = binding.metadata["bindMaterialAs"] else { return false }
            let token = try USDRead.string(value)
            guard ["strongerThanDescendants", "weakerThanDescendants", "fallbackStrength"].contains(token) else {
                throw USDRead.invalid("Invalid USD bindMaterialAs \(token)")
            }
            return token == "strongerThanDescendants"
        }
        func paths(_ value: USDValue?) -> [String] {
            switch value {
            case .path(let target)?: return [target]
            case .array(let items)?: return items.compactMap { if case .path(let target) = $0 { return target }; return nil }
            default: return []
            }
        }
        let collectionPrefix = "material:binding:collection:" + (purpose.isEmpty ? "" : purpose + ":")
        for property in prim.properties where property.kind == .relationship && property.name.hasPrefix(collectionPrefix) {
            // `material:binding:collection:NAME` binds for all purposes, `…:PURPOSE:NAME` for one.
            let rest = property.name.dropFirst(collectionPrefix.count)
            guard !rest.isEmpty, !rest.contains(":") else { continue }
            let targets = paths(property.value)
            guard targets.count == 2 else {
                if strict { throw USDRead.invalid("USD collection binding \(property.name) needs a collection and a material") }
                continue
            }
            if try collection(at: targets[0]).contains(path) { return (targets[1], try strength(property)) }
        }
        let name = purpose.isEmpty ? "material:binding" : "material:binding:" + purpose
        guard let direct = prim[property: name], direct.kind == .relationship else { return nil }
        let targets = paths(direct.value)
        guard targets.count == 1 else {
            if strict, !targets.isEmpty { throw .unsupported("USD binding requires exactly one target") }
            return nil
        }
        return (targets[0], try strength(direct))
    }

    /// A `UsdCollectionAPI` collection's rules.
    struct Collection {
        var includeRoot = false
        var explicitOnly = false
        var includes: [String] = []
        var excludes: [String] = []
        var nested: [Collection] = []

        func contains(_ path: String) -> Bool {
            if nested.contains(where: { $0.contains(path) }), !excludes.contains(where: { matches($0, path) }) { return true }
            // The deepest rule that applies decides.
            var best: (depth: Int, included: Bool)? = includeRoot ? (0, true) : nil
            for (rules, included) in [(includes, true), (excludes, false)] {
                for rule in rules where matches(rule, path) {
                    let depth = rule.split(separator: "/").count
                    if best == nil || depth > best!.depth || (depth == best!.depth && !included) { best = (depth, included) }
                }
            }
            return best?.included ?? false
        }

        private func matches(_ rule: String, _ path: String) -> Bool {
            rule == path || (!explicitOnly && (rule == "/" || path.hasPrefix(rule + "/")))
        }
    }

    func collection(at path: String, depth: Int = 0) throws(SceneFormatError) -> Collection {
        if let cached = cache.collections[path] { return cached }
        guard depth < 16 else { throw USDRead.invalid("USD collections include each other") }
        guard let separator = path.firstRange(of: ".collection:") else { throw USDRead.invalid("Invalid USD collection path \(path)") }
        let name = String(path[separator.upperBound...])
        guard let prim = stage.prim(at: String(path[..<separator.lowerBound])) else {
            throw USDRead.invalid("Missing USD collection \(path)")
        }
        let prefix = "collection:" + name + ":"
        var result = Collection()
        if prim[property: prefix + "membershipExpression"]?.value != nil { throw .unsupported("USD collection membership expressions") }
        if let value = try USDRead.attribute(prim, prefix + "includeRoot", types: ["bool"]) { result.includeRoot = try USDRead.boolean(value) }
        if let value = try USDRead.attribute(prim, prefix + "expansionRule", types: ["token"]) {
            let rule = try USDRead.string(value)
            guard ["explicitOnly", "expandPrims", "expandPrimsAndProperties"].contains(rule) else {
                throw USDRead.invalid("Invalid USD collection expansion rule \(rule)")
            }
            result.explicitOnly = rule == "explicitOnly"
        }
        func targets(_ name: String) -> [String] {
            switch prim[property: prefix + name]?.value {
            case .path(let target)?: return [target]
            case .array(let items)?: return items.compactMap { if case .path(let target) = $0 { return target }; return nil }
            default: return []
            }
        }
        for target in targets("includes") {
            if target.contains(".collection:") { result.nested.append(try collection(at: target, depth: depth + 1)) }
            else { result.includes.append(target) }
        }
        result.excludes = targets("excludes")
        cache.collections[path] = result
        return result
    }

    /// The material at `path` as a descriptor, or nil (the default material) for one this reader leaves out.
    private func material(at path: String) throws(SceneFormatError) -> MaterialDescriptor? {
        let material: USDPrim
        do { material = try activePrim(at: path, type: "Material") } catch {
            // A binding to something that isn't a material binds nothing, as in OpenUSD.
            if strict { throw error }
            return nil
        }
        if strict {
            // `ColorSpaceAPI` names the colour space of the material's values; it adds no interface.
            for property in material.properties where !["outputs:surface.connect", "colorSpace:name"].contains(property.name) {
                throw .unsupported("USD material interface or additional output: \(property.name)")
            }
        }
        // Render-context outputs (`outputs:mtlx:surface`, `outputs:ri:surface` …) and displacement are left out.
        guard let connection = try USDRead.attribute(material, "outputs:surface.connect", types: ["token"]) else {
            if strict { throw USDRead.invalid("USD material has no surface connection") }
            return nil
        }
        guard case .output(let shaderOutput) = try resolve(target(connection)) else {
            if strict { throw .unsupported("USD material surface output") }
            return nil
        }
        let suffix = ".outputs:surface"
        guard shaderOutput.hasSuffix(suffix) else { throw .unsupported("USD material surface output") }
        let shader = try activePrim(at: String(shaderOutput.dropLast(suffix.count)), type: "Shader")
        if !strict, try USDRead.attribute(shader, "info:id", types: ["token"]) != .string("UsdPreviewSurface") { return nil }
        var descriptor = try preview(shader)
        descriptor.name = try USDRead.string(material.metadata["displayName"] ?? .string(material.name))
        return descriptor
    }

    /// What a connection to `path` resolves to: a shader's output, a value an interface input holds, or nothing.
    enum Source: Equatable {
        case output(String)
        case value(USDProperty)
        case none
    }

    /// Follows a connection through node graph outputs and material and node graph inputs, as UsdShade resolves it.
    func resolve(_ path: String, depth: Int = 0) throws(SceneFormatError) -> Source {
        guard depth < 32 else { throw USDRead.invalid("USD shading connections form a cycle at \(path)") }
        guard let dot = path.lastIndex(of: "."), let slash = path.lastIndex(of: "/"), dot > slash else {
            throw USDRead.invalid("Invalid USD connection target \(path)")
        }
        let name = String(path[path.index(after: dot)...])
        guard let prim = stage.prim(at: String(path[..<dot])) else { throw USDRead.invalid("Missing USD connection target \(path)") }
        switch prim.typeName {
        case "Shader": return .output(path)
        case "Material", "NodeGraph":
            if let connection = prim[property: name + ".connect"]?.value, connection != .blocked {
                return try resolve(target(connection), depth: depth + 1)
            }
            if name.hasPrefix("inputs:"), let property = prim[property: name], let value = property.value, value != .blocked {
                return .value(property)
            }
            return .none
        default:
            throw USDRead.invalid("USD connection to a \(prim.typeName ?? "typeless") prim at \(path)")
        }
    }

    /// The shader with each connection resolved: to the shader output it reaches, or to the interface value it
    /// takes, or removed when it reaches neither.
    func resolved(_ shader: USDPrim) throws(SceneFormatError) -> USDPrim {
        var properties = shader.properties
        for property in shader.properties where property.name.hasSuffix(".connect") {
            guard let value = property.value, value != .blocked else { continue }
            let input = String(property.name.dropLast(".connect".count))
            let source = try resolve(target(value))
            if case .output(let path) = source, path == (try target(value)) { continue }
            properties.removeAll { $0.name == property.name }
            switch source {
            case .output(let path):
                properties.append(USDProperty(name: property.name, kind: .attribute, typeName: property.typeName,
                                              variability: property.variability, value: .path(path), metadata: property.metadata))
            case .value(let interface):
                let typeName = shader[property: input]?.typeName ?? property.typeName ?? interface.typeName
                properties.removeAll { $0.name == input }
                properties.append(USDProperty(name: input, kind: .attribute, typeName: typeName, value: interface.value))
            case .none:
                break
            }
        }
        return USDPrim(name: shader.name, path: shader.path, typeName: shader.typeName, metadata: shader.metadata,
                       properties: properties, children: [], specifier: shader.specifier)
    }

    func target(_ value: USDValue) throws(SceneFormatError) -> String {
        let single: USDValue
        if case .array(let values) = value {
            guard values.count == 1 else { throw .unsupported("USD binding requires exactly one target") }
            single = values[0]
        } else { single = value }
        guard case .path(let path) = single, path.hasPrefix("/"), !path.contains("..") else {
            throw .unsupported("USD material targets must be absolute paths")
        }
        return path
    }

    /// The prim at `path`, which must be of `type`, active, and not inside an instance; a shader comes with its
    /// connections resolved.
    func activePrim(at path: String, type: String) throws(SceneFormatError) -> USDPrim {
        var ancestor = ""
        for component in path.split(separator: "/") {
            ancestor += "/" + component
            guard let prim = stage.prim(at: ancestor) else { throw USDRead.invalid("Missing USD material target \(path)") }
            if let active = prim.metadata["active"], try !USDRead.boolean(active) {
                throw USDRead.invalid("Inactive USD material target \(path)")
            }
            // Instance proxies are composed here, so a material inside an instance is read like any other.
            if strict, let instanceable = prim.metadata["instanceable"], try USDRead.boolean(instanceable) {
                throw .unsupported("USD instanced material target")
            }
        }
        guard let prim = stage.prim(at: path), prim.typeName == type else {
            throw USDRead.invalid("USD material target must be a \(type)")
        }
        return type == "Shader" ? try resolved(prim) : prim
    }

    private func preview(_ shader: USDPrim) throws(SceneFormatError) -> MaterialDescriptor {
        guard try USDRead.attribute(shader, "info:id", types: ["token"]) == .string("UsdPreviewSurface") else {
            throw .unsupported("USD shader is not UsdPreviewSurface")
        }
        let allowed: Set<String> = ["info:id", "outputs:surface", "inputs:diffuseColor", "inputs:emissiveColor",
            "inputs:metallic", "inputs:roughness", "inputs:opacity", "inputs:opacityThreshold", "inputs:ior",
            "inputs:useSpecularWorkflow", "inputs:clearcoat", "inputs:displacement", "inputs:occlusion", "inputs:normal",
            "inputs:diffuseColor.connect", "inputs:opacity.connect", "inputs:emissiveColor.connect", "inputs:metallic.connect", "inputs:roughness.connect", "inputs:normal.connect", "inputs:occlusion.connect", "colorSpace:name"]
        if strict {
            for property in shader.properties where !allowed.contains(property.name) {
                throw .unsupported("USD shader input or connection: \(property.name); opt into geometryOnly")
            }
        }
        /// A texture, or nil when approximating and the reader can't represent its graph.
        func attempt<T>(_ body: () throws(SceneFormatError) -> T) throws(SceneFormatError) -> T? {
            do { return try body() } catch {
                if case .unsupported = error, !strict { return nil }
                throw error
            }
        }
        func scalar(_ name: String, _ fallback: Float, type: String = "float") throws(SceneFormatError) -> Float {
            guard let value = try USDRead.attribute(shader, "inputs:" + name, types: [type]) else { return fallback }
            return try USDRead.scalar(value)
        }
        func color(_ name: String, _ fallback: SIMD3<Float>, type: String = "color3f") throws(SceneFormatError) -> SIMD3<Float> {
            guard let value = try USDRead.attribute(shader, "inputs:" + name, types: [type]) else { return fallback }
            let values = try USDRead.tuple(value, count: 3)
            return SIMD3(values[0], values[1], values[2])
        }
        if strict {
            guard try scalar("useSpecularWorkflow", 0, type: "int") == 0,
                  try scalar("clearcoat", 0) == 0, try scalar("displacement", 0) == 0, try scalar("occlusion", 1) == 1,
                  try color("normal", SIMD3(0,0,1), type: "normal3f") == SIMD3(0,0,1) else {
                throw .unsupported("USD specular workflow, clearcoat, displacement, occlusion or normal input")
            }
        }
        var diffuse = try color("diffuseColor", SIMD3(repeating: 0.18))
        var emission = try color("emissiveColor", .zero)
        var metal = try scalar("metallic", 0), roughness = try scalar("roughness", 0.5)
        var opacity = try scalar("opacity", 1), threshold = try scalar("opacityThreshold", 0)
        let ior = try scalar("ior", 1.5)
        if !strict {
            diffuse = diffuse.replacing(with: 0, where: diffuse .< 0).replacing(with: 1, where: diffuse .> 1)
            emission = emission.replacing(with: 0, where: emission .< 0)
            (metal, roughness, opacity, threshold) = (min(max(metal, 0), 1), min(max(roughness, 0), 1),
                                                      min(max(opacity, 0), 1), min(max(threshold, 0), 1))
        }
        guard [diffuse.x, diffuse.y, diffuse.z, metal, roughness, opacity, threshold].allSatisfy({ (0...1).contains($0) }),
              [emission.x, emission.y, emission.z].allSatisfy({ $0 >= 0 }) else {
            throw USDRead.invalid("USD Preview Surface values outside supported range")
        }
        // Textures need IOR 1.5 only strictly.
        let textureIOR = strict ? ior : 1.5
        var result = MaterialDescriptor.physicallyBased(baseColor: SIMD4(diffuse.x, diffuse.y, diffuse.z, opacity),
                                                       metalness: metal, roughness: roughness)
        result.emission = .color(SIMD4(emission.x, emission.y, emission.z, 1))
        if ior == 1, diffuse == .zero, metal == 0 {
            // Recognize the exporter's emission-only approximation, retaining the visible color.
            result.lightingModel = .unlit
            result.diffuse = .color(SIMD4(emission.x, emission.y, emission.z, opacity))
            result.emission = .color(SIMD4(0,0,0,1))
        } else if ior != 1.5, strict { throw .unsupported("USD nondefault index of refraction") }
        result.alphaMode = threshold > 0 ? .mask(cutoff: threshold) : (opacity < 1 ? .blend : .opaque)
        let unlitTexture = result.lightingModel == .unlit && shader[property: "inputs:emissiveColor.connect"] != nil
        if unlitTexture, let texture = try attempt({ () throws(SceneFormatError) in try self.texture(shader, slot: .unlit, opacity: opacity) }) {
            result.diffuse = texture.property
            result.diffuseFactor = texture.factor
            if texture.usesAlpha, threshold == 0 { result.alphaMode = .blend }
        }
        if shader[property: "inputs:diffuseColor.connect"] != nil {
            guard textureIOR == 1.5 else { throw .unsupported("USD textured material IOR") }
            if let texture = try attempt({ () throws(SceneFormatError) in try self.texture(shader, slot: .diffuse, opacity: opacity) }) {
                result.diffuse = texture.property
                result.diffuseFactor = texture.factor
                if texture.usesAlpha, threshold == 0 { result.alphaMode = .blend }
            }
        } else if !unlitTexture, shader[property: "inputs:opacity.connect"] != nil, strict {
            throw .unsupported("USD opacity texture requires a shared diffuse texture")
        }
        if !unlitTexture, shader[property: "inputs:emissiveColor.connect"] != nil,
           let texture = try attempt({ () throws(SceneFormatError) in
               guard textureIOR == 1.5 else { throw .unsupported("USD textured material IOR") }
               return try self.texture(shader, slot: .emission)
           }) {
            result.emission = texture.property
            result.emissionFactor = SIMD3(texture.factor.x, texture.factor.y, texture.factor.z)
        }
        if shader[property: "inputs:metallic.connect"] != nil || shader[property: "inputs:roughness.connect"] != nil {
            _ = try attempt { () throws(SceneFormatError) in
                guard textureIOR == 1.5 else { throw .unsupported("USD textured material IOR") }
                guard let metallic = try USDRead.attribute(shader, "inputs:metallic.connect", types: ["float"]),
                      shader[property: "inputs:roughness.connect"] != nil else {
                    throw .unsupported("USD metallic and roughness textures must both be connected")
                }
                if try target(metallic).hasSuffix(".outputs:b") {
                    let packed = try self.texture(shader, slot: .metallicRoughness)
                    result.metalness = packed.property
                    result.roughness = packed.property
                    result.metalnessFactor = packed.factor.z
                    result.roughnessFactor = packed.factor.y
                } else {
                    let metal = try self.texture(shader, slot: .metallic), rough = try self.texture(shader, slot: .roughness)
                    let packed = try packMetallicRoughness(metallic: metal.property, roughness: rough.property)
                    result.metalness = packed
                    result.roughness = packed
                    result.metalnessFactor = metal.factor.x
                    result.roughnessFactor = rough.factor.x
                }
            }
        }
        if shader[property: "inputs:normal.connect"] != nil, let texture = try attempt({ () throws(SceneFormatError) in
            guard textureIOR == 1.5 else { throw .unsupported("USD textured material IOR") }
            return try self.texture(shader, slot: .normal)
        }) {
            result.normal = texture.property
        }
        if shader[property: "inputs:occlusion.connect"] != nil, let texture = try attempt({ () throws(SceneFormatError) in
            guard textureIOR == 1.5 else { throw .unsupported("USD textured material IOR") }
            return try self.texture(shader, slot: .occlusion)
        }) {
            result.ambientOcclusion = texture.property
        }

        return result
    }
}
